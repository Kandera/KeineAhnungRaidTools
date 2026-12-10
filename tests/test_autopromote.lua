-- Auto-Promote: who gets assistant handed to them, and in what spelling.
--
-- This one acts on other people's raid. It had no test at all -- PromoteToAssistant was not even
-- defined in the harness until 2026-08-01, so calling KART.HandleAutoPromote would simply have
-- thrown. It also carries the scar of B15, where a name pasted from the WoWUtils export never
-- matched because the two sides spell a realm differently, and nobody was ever told.
--
-- GroupLogic.lua is loaded the way WoW loads it, like tests/test_groupinvite.lua does, because what
-- is under test spans two functions: UpdateCache builds the table, HandleAutoPromote reads it, and
-- the case-folding contract between them is exactly where this goes wrong.

local env = setmetatable({}, { __index = _G })
env.KART_Settings = {}
local KART = {}
env.KART = KART
do
    local chunk = assert(loadstring(assert(io.open("GroupLogic.lua", "r")):read("*a"), "@GroupLogic.lua"))
    setfenv(chunk, env)
    chunk("KeineAhnungRaidTools", KART)
    setfenv(KART.UpdateCache, env)
    setfenv(KART.HandleAutoPromote, env)
end

-- GroupLogic.lua is loaded on its own here, so the two readers Utils.lua owns are not in this KART
-- table. They exist because 12.1 can make UnitIsGroupLeader/Assistant return secret values for
-- another unit, which raise when used (docs/BACKLOG-12.1.md, P4); the real ones pcall and fall back
-- to the last answer they got. Nothing about auto-promote depends on that, so plain pass-throughs
-- are the honest stand-in. The secret-value guard lives in Utils.lua. This file does not load it.
KART.UnitLeads   = function(unit) return UnitIsGroupLeader(unit) end
KART.UnitAssists = function(unit) return UnitIsGroupAssistant(unit) end

-- In a raid every member is raid1..raidN and "player" is nobody until KARTTEST.activeUnit says
-- who we are -- so `me` is appended last and pointed at. Getting that wrong does not fail loudly: it
-- makes this client a non-member, HandleAutoPromote's first line returns, and every case below
-- "passes" by promoting nobody for the wrong reason.
--
-- `assist` is what UnitIsGroupAssistant answers, so "already an assistant" is expressible too.
local function Raid(others, me)
    KARTTEST.realm = "TarrenMill"
    KARTTEST.solo = {}
    local all = {}
    for _, m in ipairs(others) do all[#all + 1] = m end
    all[#all + 1] = me or { name = "Kandera", guid = "Player-1-A", leader = true }
    KARTTEST.SetRaid(all)
    KARTTEST.activeUnit = "raid" .. #all
    KARTTEST.ClearPromoted()
end

local function PromoteList(text)
    env.KART_Settings.promoteNames = text
    KART.UpdateCache()
end

local function Run()
    KART.HandleAutoPromote()
    return KARTTEST.promoted
end

-- The plain case ------------------------------------------------------------------------------------
do
    Raid({ { name = "Wuusch",  guid = "Player-1-B" },
           { name = "Narrath", guid = "Player-1-C" } })
    PromoteList("Wuusch")
    local out = Run()
    T.eq(#out, 1, "exactly one person is promoted")
    T.eq(out[1], "Wuusch", "and it is the one on the list")
end

do
    -- Case and spacing, the same contract the invite keywords have: the list is folded when it is
    -- built, so the lookup has to fold too or nothing on it ever matches.
    Raid({ { name = "Wuusch",  guid = "Player-1-B" } })
    PromoteList("  WUUSCH  ;  ")
    T.eq(Run()[1], "Wuusch", "case and surrounding spaces do not matter")
end

do
    Raid({ { name = "Wuusch",  guid = "Player-1-B" } })
    PromoteList("Narrath")
    T.eq(#Run(), 0, "somebody who is not on the list is left alone")
end

-- Authority -----------------------------------------------------------------------------------------
do
    -- Not the leader: promoting is not ours to do, and trying would be an error in the game.
    Raid({ { name = "Wuusch", guid = "Player-1-B", leader = true } },
          { name = "Kandera", guid = "Player-1-A" })
    PromoteList("Kandera;Wuusch")
    T.eq(#Run(), 0, "a member who does not lead promotes nobody")
end

do
    -- Already an assistant, and the leader themselves: neither needs promoting, and asking again
    -- every roster update would be noise on the server for no change.
    Raid({ { name = "Wuusch",  guid = "Player-1-B", assist = true },
           { name = "Narrath", guid = "Player-1-C" } })
    PromoteList("Kandera;Wuusch;Narrath")
    local out = Run()
    T.eq(#out, 1, "only the one who is neither leader nor assistant already")
    T.eq(out[1], "Narrath", "and that is who it is")
end

-- The realm, which is what B15 was ------------------------------------------------------------------
-- A name copied out of the WoWUtils export is realm-qualified and spells the realm NORMALIZED
-- ("TarrenMill"), while UnitName gives a cross-realm unit its DISPLAY realm ("Tarren Mill"). Both
-- spellings have to match the same person, or the entry silently never fires and nobody is told.
do
    Raid({ { name = "Wuusch",  guid = "Player-2-B", realm = "Tarren Mill" } })
    PromoteList("Wuusch-TarrenMill")
    local out = Run()
    T.eq(#out, 1, "a normalized realm in the list matches a display realm on the unit")
    T.eq(out[1], "Wuusch-Tarren Mill",
        "and the promote targets the real character, spelled the way the game spells it")
end

do
    Raid({ { name = "Wuusch",  guid = "Player-2-B", realm = "Tarren Mill" } })
    PromoteList("Wuusch-Tarren Mill")
    T.eq(Run()[1], "Wuusch-Tarren Mill", "and the display spelling in the list works too")
end

do
    -- The case the export actually produces most of: a realm-qualified name for somebody on YOUR
    -- OWN realm. UnitName answers "" for their realm -- that is how the game says "same realm as
    -- you" -- so the realm-qualified branch was skipped entirely and the entry matched nothing at
    -- all. Copy the list out of WoWUtils, which qualifies everybody, and most of it silently never
    -- fires. Same shape as B15 and the same silence.
    Raid({ { name = "Wuusch", guid = "Player-1-B" } })
    PromoteList("Wuusch-TarrenMill")
    T.eq(Run()[1], "Wuusch",
        "a realm-qualified entry for our own realm matches, and promotes by plain name")
end

do
    -- ...and it is still the REALM that decides: another realm's name must not promote our own
    -- namesake just because the realm field came back empty.
    Raid({ { name = "Wuusch", guid = "Player-1-B" } })
    PromoteList("Wuusch-Silvermoon")
    T.eq(#Run(), 0, "another realm's entry does not promote our own player of that name")
end

do
    -- A realm-qualified entry must not promote a DIFFERENT realm's namesake. This is the whole
    -- reason the entry is realm-qualified in the first place.
    Raid({ { name = "Wuusch",  guid = "Player-3-B", realm = "Silvermoon" } })
    PromoteList("Wuusch-TarrenMill")
    T.eq(#Run(), 0, "a namesake on another realm is not the person named")
end

do
    -- The other direction, and the only thing the canonical key UpdateCache stores is there for:
    -- the LIST carries a spelling the unit does not. Someone typing "Tarren Mill" out of habit for
    -- a realm the game calls "TarrenMill" is the ordinary way to land here, and neither spelling
    -- read off the unit alone can match it -- only a canonicalized key stored with the entry can.
    KARTTEST.realm = "Blackmoore"
    Raid({ { name = "Wuusch", guid = "Player-2-B", realm = "TarrenMill" } },
          { name = "Kandera", guid = "Player-1-A", realm = "Blackmoore", leader = true })
    KARTTEST.realm = "Blackmoore"
    PromoteList("Wuusch-Tarren Mill")
    T.eq(Run()[1], "Wuusch-TarrenMill",
        "a spelling only the list has still matches, through the key stored beside the entry")
end

-- The nickname --------------------------------------------------------------------------------------
-- A name in the promote list applies to every character sharing that Northern Sky nickname, not just
-- one alt. Matching is on the nickname; the promote still targets the real character.
do
    Raid({ { name = "Wuuschdk", guid = "Player-1-B", nickname = "Wuusch" } })
    KARTTEST.SetNSAPI(true)
    PromoteList("Wuusch")
    local out = Run()
    KARTTEST.SetNSAPI(false)
    T.eq(#out, 1, "an alt is promoted by the nickname its main is known by")
    T.eq(out[1], "Wuuschdk", "and the promote names the character, not the nickname")
end

do
    -- The same, for an alt on ANOTHER realm. B92 made the realm-qualified branch run for everybody
    -- rather than only for cross-realm units, so it now gets its turn before the nickname does --
    -- and it must still fall through when the list holds a nickname rather than a Name-Realm.
    KARTTEST.realm = "Blackmoore"
    Raid({ { name = "Wuuschpal", guid = "Player-2-B", realm = "Tarren Mill", nickname = "Wuusch" } },
          { name = "Kandera", guid = "Player-1-A", realm = "Blackmoore", leader = true })
    KARTTEST.realm = "Blackmoore"
    KARTTEST.SetNSAPI(true)
    PromoteList("Wuusch")
    local out = Run()
    KARTTEST.SetNSAPI(false)
    T.eq(#out, 1, "a cross-realm alt is still promoted by its nickname")
    T.eq(out[1], "Wuuschpal-Tarren Mill", "and targeted as the real character it is")
end

do
    -- ...and a nickname nobody in the raid carries promotes nobody, so the branch is a match and
    -- not a catch-all.
    Raid({ { name = "Wuuschdk", guid = "Player-1-B", nickname = "Wuusch" } })
    KARTTEST.SetNSAPI(true)
    PromoteList("Narrath")
    local out = Run()
    KARTTEST.SetNSAPI(false)
    T.eq(#out, 0, "a nickname nobody carries promotes nobody")
end

do
    Raid({ { name = "Wuusch", guid = "Player-1-B" } })
    PromoteList("Wuusch")
    env.KART_Settings.autoModuleEnabled = false
    local out = Run()
    env.KART_Settings.autoModuleEnabled = nil
    T.eq(#out, 0, "a disabled automation module promotes nobody")
end

-- Combat lockdown -----------------------------------------------------------------------------------
-- PromoteToAssistant is HasRestrictions (C_PartyInfo). Calling it while InCombatLockdown is
-- ADDON_ACTION_BLOCKED — the live stack is GROUP_ROSTER_UPDATE → HandleAutoPromoteThrottled's
-- 1s timer → HandleAutoPromote. Keyword invites already refuse in combat; this path did not.
do
    Raid({ { name = "Wuusch", guid = "Player-1-B" } })
    PromoteList("Wuusch")
    local prevCombat = KARTTEST.inCombat
    KARTTEST.inCombat = true
    local out = Run()
    KARTTEST.inCombat = prevCombat
    T.eq(#out, 0, "in combat nobody is promoted")
end

do
    -- Same roster, combat dropped: the PLAYER_REGEN_ENABLED retry (Core.lua) calls this again, and
    -- the person who joined mid-pull still gets assistant once it is legal.
    Raid({ { name = "Wuusch", guid = "Player-1-B" } })
    PromoteList("Wuusch")
    KARTTEST.inCombat = false
    T.eq(Run()[1], "Wuusch", "out of combat the same person is promoted")
end

do
    -- Live 12.1.7: C_PartyInfo.PromoteToAssistant (PartyInfoDocumentation.lua:504,
    -- HasRestrictions). The global is the fallback shim and is absent when
    -- loadDeprecationFallbacks is off.
    Raid({ { name = "Wuusch", guid = "Player-1-B" } })
    PromoteList("Wuusch")
    local seen = {}
    local prev = C_PartyInfo.PromoteToAssistant
    C_PartyInfo.PromoteToAssistant = function(name) seen[#seen + 1] = name end
    KART.HandleAutoPromote()
    C_PartyInfo.PromoteToAssistant = prev
    T.eq(#seen, 1, "promote uses C_PartyInfo.PromoteToAssistant when it exists")
    T.eq(seen[1], "Wuusch", "and names the same character")
    T.eq(#KARTTEST.promoted, 0, "and leaves the deprecated global alone")
end

-- Leave the shared roster the way this file found it: KARTTEST.activeUnit is global across every
-- test file, and a stray "raidN" here would make the next file's "player" somebody else entirely.
KARTTEST.activeUnit = nil
