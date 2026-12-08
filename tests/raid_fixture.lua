-- The raid the multi-client tests run against.
--
-- Shared rather than copied: two copies of the roster would drift apart exactly where the
-- interesting failures live. The old item catalogue and the council verbs (Drop, Owes, the
-- vote-row helpers) described the built-in council. That code is not in this tree. A retail
-- council fixture, if it comes back, gets built for that council rather than revived from here.

if KARTTEST.raidFixture then return KARTTEST.raidFixture end

local RaidSim = dofile("tests/raidsim.lua")
local F = { RaidSim = RaidSim }

-- Real-length GUIDs on purpose: "Player-<realmID>-<8 hex>". A short stand-in hides a name
-- that no longer fits on the wire.
F.MEMBERS = {
    { name = "Bramor", realm = "TarrenMill", guid = "Player-1096-0A1B2C3D", class = "DEATHKNIGHT", leader = true, locale = "deDE" },
    { name = "Merrit", realm = "TarrenMill", guid = "Player-1096-0A1B2C3E", class = "DRUID",       locale = "deDE" },
    { name = "Corvin", realm = "TarrenMill", guid = "Player-1096-0A1B2C3F", class = "PALADIN",     locale = "enUS" },
    { name = "Alric",  realm = "TarrenMill", guid = "Player-1096-0A1B2C40", class = "MAGE",        locale = "enUS" },
    { name = "Sinja",  realm = "TarrenMill", guid = "Player-1096-0A1B2C41", class = "PRIEST",      locale = "deDE" },
}

-- Returns the sim, the raid leader (Bramor), one assistant-shaped member (Merrit) and one
-- plain raider (Alric). Callers use those three positions.
function F.NewRaid(extraFiles)
    -- A raid is normally all on one realm, so the client's own realm must match the fixture's.
    -- Otherwise every member reads as cross-realm and the same-realm half of every group check
    -- goes unexercised.
    KARTTEST.realm = "TarrenMill"
    KARTTEST.now = 1000
    KARTTEST.timers = {}
    KARTTEST.solo, KARTTEST.popups = {}, {}
    local sim = RaidSim.New(F.MEMBERS, extraFiles)
    RaidSim.Install(sim)
    return sim, sim.byName.Bramor, sim.byName.Merrit, sim.byName.Alric
end

KARTTEST.raidFixture = F
return F
