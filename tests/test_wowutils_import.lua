-- WoWUtils paste import: the export's invitelist is comma-separated.
--
-- A live Midnight paste looks like:
--   EncounterID:3379;Difficulty:Mythic;Name:Nymrissa
--   invitelist:Name-Realm,Name-Realm,...;
-- ParseImport captured the list correctly (stops at the trailing ";") and then
-- split it with %S+. Commas are not whitespace, so a line with no spaces became
-- one "player" and every boss showed "(1)".

local env = setmetatable({}, { __index = _G })
env.KART_Settings = {}
local KART = {
    UI = { RegisterStaticPopup = function() end },
    L = {},
}
env.KART = KART
local function load(path)
    local chunk = assert(loadstring(assert(io.open(path, "r"):read("*a")), "@" .. path))
    setfenv(chunk, env)
    chunk("KeineAhnungRaidTools", KART)
end
load("Invite.lua")
load("InviteActions.lua")

local WU = KART.WU

local function Parse(text)
    WU.bosses = {}
    WU.lastImportedText = nil
    return WU.ParseImport(text)
end

-- The live export: commas, no spaces, trailing ";" per invitelist -------------------------
do
    local n = Parse((
        "EncounterID:3379;Difficulty:Mythic;Name:Nymrissa\n"
        .. "invitelist:Kanderadk-Blackmoore,Shandelmonk-Mal'Ganis,Akurian-Blackrock,"
        .. "härrimonk-Blackrock,Níná-Blackhand,Sharin,Flixu;\n"
        .. "EncounterID:3380;Difficulty:Mythic;Name:Nek'zali\n"
        .. "invitelist:Heimdal-Blackmoore,Someone-Twisting Nether;\n"
    ))
    T.eq(n, 2, "two boss blocks parse")
    T.eq(#WU.bosses[1].players, 7, "comma-separated names are each a player, not one blob")
    T.eq(WU.bosses[1].players[1], "Kanderadk-Blackmoore", "first name is the first token")
    T.eq(WU.bosses[1].players[2], "Shandelmonk-Mal'Ganis", "apostrophe in the realm survives")
    T.eq(WU.bosses[1].players[4], "härrimonk-Blackrock", "umlaut names stay one token")
    T.eq(WU.bosses[1].players[6], "Sharin", "a name without a realm is still a player")
    T.eq(#WU.bosses[2].players, 2, "the next boss keeps its own list")
    T.eq(WU.bosses[2].players[2], "Someone-Twisting Nether",
        "a realm with a space is not split")
    T.eq(WU.bosses[1].players[7], "Flixu",
        "the first list does not swallow the next EncounterID")
end

-- Notes paste: timer lines sit between the header and invitelist.
do
    local n = Parse((
        "EncounterID:3379;Difficulty:Heroic;Name:Nymrissa\n"
        .. "time:4;ph:1;tag:Shoxxypump;spellid:370537;\n"
        .. "time:37;ph:1;tag:Holykopter;spellid:200183;\n"
        .. "invitelist:Kandypal-Blackmoore,Eriina-Frostwolf,Flixla;\n"
        .. "EncounterID:3470;Difficulty:Heroic;Name:Nek'zali\n"
        .. "invitelist:Kevrar-Blackrock,Holykopter-Blackmoore;\n"
    ))
    T.eq(n, 2, "timer lines do not hide the invitelist")
    T.eq(#WU.bosses[1].players, 3, "Nymrissa list is parsed after the timers")
    T.eq(WU.bosses[1].players[1], "Kandypal-Blackmoore", "first Nymrissa name")
    T.eq(WU.bosses[2].name, "Nek'zali", "second boss still parses")
    T.eq(#WU.bosses[2].players, 2, "Nek'zali keeps its own list")
end

-- Reloe header field order: Name before Difficulty.
do
    local n = Parse(
        "EncounterID:3470;Name:Nekzali;Difficulty:Mythic\n"
        .. "invitelist:Alpha-Blackmoore,Bravo-Thrall;\n"
    )
    T.eq(n, 1, "Name-before-Difficulty header still parses")
    T.eq(WU.bosses[1].encounterID, 3470, "encounter id")
    T.eq(WU.bosses[1].difficulty, "Mythic", "difficulty from a later field")
    T.eq(WU.bosses[1].name, "Nekzali", "name from an earlier field")
    T.eq(#WU.bosses[1].players, 2, "invitelist still splits")
end

-- A block with no invitelist is notes-only: skipped, later blocks still count.
do
    local n = Parse((
        "EncounterID:1;Difficulty:Heroic;Name:NoList\n"
        .. "time:0;ph:1;tag:X;spellid:1;\n"
        .. "EncounterID:2;Difficulty:Heroic;Name:HasList\n"
        .. "invitelist:Alpha-Blackmoore;\n"
    ))
    T.eq(n, 1, "a notes-only block does not count as an invite row")
    T.eq(WU.bosses[1].name, "HasList", "the block with an invitelist is kept")
end

-- Older space-separated pastes still import ------------------------------------------------
do
    local n = Parse(
        "EncounterID:1;Difficulty:Heroic;Name:Old Format\n"
        .. "invitelist:Alpha-Blackmoore Bravo-Thrall Charlie-Blackrock;\n"
    )
    T.eq(n, 1, "a space-separated invitelist still parses")
    T.eq(#WU.bosses[1].players, 3, "and still splits on whitespace when there are no commas")
    T.eq(WU.bosses[1].players[2], "Bravo-Thrall", "middle name is its own player")
end

-- The module chip disables invite/remove. Import is deliberately left alone.
do
    KART.L.WU_MODULE_DISABLED_MSG = "disabled"
    WU.bosses = { { name = "Nymrissa", players = { "Alric-TarrenMill" } } }
    KARTTEST.ClearInvites()
    env.KART_Settings.wuModuleEnabled = false
    WU.InviteBoss(1)
    T.eq(#KARTTEST.invited, 0, "a disabled wowutils module invites nobody")
    env.KART_Settings.wuModuleEnabled = nil
end

-- Sequential imports merge. The Import button used to wipe WU.bosses first, so a second
-- paste replaced Normal with Heroic instead of stacking, and a split roster for the same
-- boss+difficulty never became "Boss A"/"Boss B".
local function Block(encounterID, difficulty, name, players)
    return ("EncounterID:%s;Difficulty:%s;Name:%s\ninvitelist:%s;\n"):format(
        encounterID, difficulty, name, players)
end

local function FreshImportState()
    WU.bosses = {}
    WU.lastImportedText = nil
    WU.committedImportText = nil
    env.KART_Settings.wuImportText = ""
end

-- Notes import replaces the invite library instead of stacking.
do
    FreshImportState()
    WU.ReplaceImportedText(Block(3379, "Mythic", "Nymrissa", "TeamA-Blackmoore"))
    local n, status = WU.ReplaceImportedText(Block(3470, "Heroic", "Nekzali", "TeamB-Blackmoore"))
    T.eq(status, "ok", "a second notes paste imports")
    T.eq(n, 1, "replace reports the new list size")
    T.eq(#WU.bosses, 1, "the previous evening is not stacked")
    T.eq(WU.bosses[1].name, "Nekzali", "only the new paste remains")
    T.eq((env.KART_Settings.wuImportText or ""):find("Nymrissa", 1, true) ~= nil, false,
        "saved paste no longer holds the old evening")
    T.eq(WU.IndexForEncounter(3470, "Heroic"), 1, "IndexForEncounter finds the replaced row")
    T.eq(WU.IndexForEncounter(3379, "Mythic"), nil, "and the old encounter is gone")
end

do
    FreshImportState()
    local n, status = WU.ImportPastedText(Block(3379, "Normal", "Nymrissa", "Alpha-Blackmoore"))
    T.eq(status, "ok", "first paste imports")
    T.eq(n, 1, "first paste adds one boss")
    status = select(2, WU.ImportPastedText(Block(3379, "Heroic", "Nymrissa", "Alpha-Blackmoore")))
    T.eq(status, "ok", "second difficulty imports")
    T.eq(#WU.bosses, 2, "Normal stays when Heroic is imported next")
    T.eq(WU.bosses[1].difficulty, "Normal", "first row is still Normal")
    T.eq(WU.bosses[2].difficulty, "Heroic", "Heroic is appended")
    T.truthy((env.KART_Settings.wuImportText or ""):find("Normal", 1, true),
        "saved paste still contains the Normal export")
    T.truthy((env.KART_Settings.wuImportText or ""):find("Heroic", 1, true),
        "saved paste also contains the Heroic export")
end

do
    FreshImportState()
    WU.ImportPastedText(Block(3379, "Mythic", "Nymrissa", "TeamA-Blackmoore"))
    WU.ImportPastedText(Block(3379, "Mythic", "Nymrissa", "TeamB-Blackmoore"))
    T.eq(#WU.bosses, 2, "a second roster for the same boss+difficulty is kept")
    T.eq(WU.bosses[1].name, "Nymrissa A", "first split is labeled A")
    T.eq(WU.bosses[2].name, "Nymrissa B", "second split is labeled B")
end

do
    FreshImportState()
    local text = Block(1, "Heroic", "Old Format", "Alpha-Blackmoore")
    WU.ImportPastedText(text)
    local n, status = WU.ImportPastedText(text)
    T.eq(status, "same", "identical paste is not imported again")
    T.eq(#WU.bosses, 1, "identical paste does not duplicate the boss")
    T.eq(n, 1, "same-paste reports the bosses already loaded")
end

do
    FreshImportState()
    WU.ImportPastedText(Block(3379, "Mythic", "Nymrissa", "Alpha-Blackmoore"))
    local n, status = WU.ImportPastedText("this is not a wowutils export")
    T.eq(status, "error", "garbage paste is a parse error")
    T.eq(n, 0, "garbage paste adds nobody")
    T.eq(#WU.bosses, 1, "garbage paste leaves the previous list")
end

do
    -- OnTextChanged used to write the box into wuImportText on every keystroke, so a second
    -- paste erased the first export from SavedVariables before Import ran.
    FreshImportState()
    local normal = Block(3379, "Normal", "Nymrissa", "Alpha-Blackmoore")
    local heroic = Block(3379, "Heroic", "Nymrissa", "Bravo-Thrall")
    WU.ImportPastedText(normal)
    env.KART_Settings.wuImportText = heroic
    WU.ImportPastedText(heroic)
    T.eq(#WU.bosses, 2, "staging overwrite of wuImportText does not drop the first list")
    T.truthy((env.KART_Settings.wuImportText or ""):find("Normal", 1, true)
        and (env.KART_Settings.wuImportText or ""):find("Heroic", 1, true),
        "committed saved text holds both exports after a staging overwrite")
end
