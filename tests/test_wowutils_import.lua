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

-- Notes paste replaces the previous evening. The old import button stacked pastes;
-- that button is gone, and ReplaceImportedText is what the Notes UI calls.
local function Block(encounterID, difficulty, name, players)
    return ("EncounterID:%s;Difficulty:%s;Name:%s\ninvitelist:%s;\n"):format(
        encounterID, difficulty, name, players)
end

local function FreshImportState()
    WU.bosses = {}
    WU.lastImportedText = nil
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

-- Notes paste merges: NSRT keeps the notes a paste does not mention, so the
-- library does too. A one-boss paste replaces that boss only (all its groups).
do
    FreshImportState()
    WU.ReplaceImportedText(Block(3470, "Mythic", "Nekzali", "A-Realm")
        .. Block(3429, "Mythic", "Altar", "B-Realm")
        .. Block(3492, "Mythic", "Ulatek", "C-Realm")
        .. Block(3492, "Mythic", "Ulatek", "D-Realm"))
    T.eq(#WU.bosses, 4, "an evening paste with two Ulatek groups")
    local n, status = WU.MergeImportedText(Block(3492, "Mythic", "Ulatek", "E-Realm F-Realm"))
    T.eq(status, "ok", "a one-boss paste merges")
    T.eq(n, 3, "merge reports the whole library")
    T.truthy(WU.IndexForEncounter(3470, "Mythic"), "Nekzali keeps its list")
    T.truthy(WU.IndexForEncounter(3429, "Mythic"), "Altar keeps its list")
    local u = WU.bosses[WU.IndexForEncounter(3492, "Mythic")]
    T.eq(u and #u.players, 2, "Ulatek is the new paste")
    T.eq(u and u.name, "Ulatek", "both old Ulatek groups are gone")
    local saved = env.KART_Settings.wuImportText or ""
    T.eq(saved:find("D-Realm", 1, true), nil, "the saved paste drops the replaced boss")
    T.eq(saved:find("A-Realm", 1, true) ~= nil, true, "and keeps the others")
    WU.MergeImportedText(Block(3492, "Heroic", "Ulatek", "G-Realm"))
    T.truthy(WU.IndexForEncounter(3492, "Mythic"), "another difficulty is another boss")
    T.truthy(WU.IndexForEncounter(3492, "Heroic"), "and is added")
end

-- A Notes row invite marks that boss for the tonight strip.
do
    FreshImportState()
    WU.ReplaceImportedText(Block(3470, "Mythic", "Nekzali", "A-Realm")
        .. Block(3492, "Mythic", "Ulatek", "B-Realm"))
    WU.activeBossIdx = nil
    local savedInvite, got = KART.InviteNameList, nil
    KART.InviteNameList = function(players) got = players end
    WU.InviteRoster({ encounterID = 3492, difficulty = "Mythic", name = "Ulatek", players = { "B-Realm" } })
    KART.InviteNameList = savedInvite
    T.eq(got and got[1], "B-Realm", "a row invite sends the row's roster")
    T.eq(WU.activeBossIdx, WU.IndexForEncounter(3492, "Mythic"), "the strip follows the invited row")
end

-- One NSRT note body as a roster.
do
    local body = "EncounterID:3492;Difficulty:Mythic;Name:Ulatek\n"
        .. "time:0;ph:1;tag:A;spellid:1;\ninvitelist:A-Realm, ,B-Realm\n"
    local r = WU.RosterFromText(body, 3492, "Mythic")
    T.eq(r and #r.players, 2, "comma list, empty slot dropped")
    T.eq(r and r.name, "Ulatek", "roster carries the note's name")
    T.is_nil(WU.RosterFromText(body, 3492, "Heroic"), "wrong difficulty is no roster")
    local tail = WU.RosterFromText("EncounterID:3492;Difficulty:Mythic;Name:U\n"
        .. "invitelist:A-Realm,B-Realm,C-Realm\ntime:0;text:x;\n", 3492, "Mythic")
    T.eq(tail and tail.players[3], "C-Realm", "the list ends at its line, not at the next ';'")
    local semi = WU.RosterFromText("EncounterID:3492;Difficulty:Mythic;Name:U\n"
        .. "invitelist:A-Realm;B-Realm;C-Realm\n", 3492, "Mythic")
    T.eq(semi and #semi.players, 3, "semicolons separate like NSRT's own reader")
    local spaced = WU.RosterFromText("EncounterID:3492;Difficulty:Mythic;Name:U\n"
        .. "invitelist:A-Realm B-Realm;\ntime:0;\n", 3492, "Mythic")
    T.eq(spaced and #spaced.players, 2, "a space list with a trailing ';' stays two names")
    T.is_nil(WU.RosterFromText("EncounterID:3492;Difficulty:Mythic;Name:U\ntime:0;\n", 3492, "Mythic"),
        "a note without invitelist is no roster")
end

do
    local n = Parse(
        "EncounterID:3379;Difficulty:Mythic;Name:Nymrissa\n"
        .. "invitelist:TeamA-Blackmoore;\n"
        .. "EncounterID:3379;Difficulty:Mythic;Name:Nymrissa\n"
        .. "invitelist:TeamB-Blackmoore;\n")
    T.eq(n, 2, "two rosters for the same boss stay two rows")
    T.eq(WU.bosses[1].name, "Nymrissa A", "first split is labeled A")
    T.eq(WU.bosses[2].name, "Nymrissa B", "second split is labeled B")
end
