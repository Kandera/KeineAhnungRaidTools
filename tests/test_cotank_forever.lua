-- CoTank on WoW Forever: the Main Tank mark stands in for a missing role, and the taunt
-- and defensive lists are the vanilla ones. Retail keeps its own lists (test_cotank.lua).

local savedRoster = KARTTEST.SnapshotRoster()
local savedActive, savedInstance = KARTTEST.activeUnit, KARTTEST.instance

local function LoadCoTank(forever)
    local env = setmetatable({}, { __index = _G })
    env.KART_Settings = {}
    local kart = { L = {}, IS_FOREVER = forever or nil }
    env.KART = kart
    function kart.IsEditModeActive() return false end
    for _, path in ipairs({ "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua" }) do
        local f = assert(io.open(path, "r"))
        local chunk = assert(loadstring(f:read("*a"), "@" .. path))
        f:close()
        setfenv(chunk, env)
        chunk("KeineAhnungRaidTools", kart)
    end
    return kart.CT, env, kart
end

local function RaidNoRoles(env)
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", class = "WARRIOR", classFile = "WARRIOR" },
        { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB", class = "DRUID", classFile = "DRUID" },
        { name = "Third", realm = KARTTEST.realm, guid = "Player-1-CCCC", class = "MAGE", classFile = "MAGE" },
    })
    KARTTEST.activeUnit = "raid1"
    env.KART_Settings = { ctModuleEnabled = true, ct = { testMode = false } }
    KARTTEST.instance = { name = "Somewhere", instanceType = "raid", difficultyID = 9, difficultyName = "Raid" }
end

local mainTanks = { raid1 = true, player = true, raid2 = true }
local function MarkMainTanks(env)
    env.GetPartyAssignment = function(kind, unit)
        return kind == "MAINTANK" and mainTanks[unit] == true
    end
end

-- Forever: Main Tank marks count when nobody has a role.
do
    local CT, env = LoadCoTank(true)
    RaidNoRoles(env)
    T.eq(CT.PickCoTank(), nil, "Forever without roles or marks finds no co-tank")
    T.eq(CT.ShouldShow(), false, "and stays hidden")
    MarkMainTanks(env)
    T.eq(CT.IsTankUnit("raid3"), false, "an unmarked raider is no tank")
    T.eq(CT.PickCoTank(), "raid2", "Forever takes the other Main Tank as co-tank")
    T.eq(CT.ShouldShow(), true, "and shows the row for a marked tank")
    env.GetPartyAssignment = function() error("no such API") end
    T.eq(CT.IsTankUnit("raid2"), false, "a failing GetPartyAssignment reads as no tank")
    env.GetPartyAssignment = nil
    T.eq(CT.IsTankUnit("raid2"), false, "a missing GetPartyAssignment reads as no tank")
end

-- Retail ignores the Main Tank mark: the role alone decides, as before.
do
    local CT, env = LoadCoTank(false)
    RaidNoRoles(env)
    MarkMainTanks(env)
    T.eq(CT.PickCoTank(), nil, "retail does not read the Main Tank mark")
    T.eq(CT.ShouldShow(), false, "retail without a tank role stays hidden")
end

-- Taunts and defensives.
do
    local CT = LoadCoTank(true)
    T.eq(CT.IsTaunt(355), true, "Forever: Warrior Taunt")
    T.eq(CT.IsTaunt(20560), true, "Forever: top Mocking Blow rank")
    T.eq(CT.IsTaunt(5209), true, "Forever: Challenging Roar")
    T.eq(CT.IsTaunt(14921), true, "Forever: top pet Growl rank")
    T.eq(CT.IsTaunt(62124), false, "Forever: no paladin taunt")
    T.eq(CT.IsTaunt(56222), false, "Forever: no death knight taunt")
    T.truthy(CT.BUFF_SPELL_IDS[12976], "Forever: Last Stand buff is a defensive")
    T.truthy(CT.BUFF_SPELL_IDS[10278], "Forever: top Blessing of Protection rank")
    T.truthy(CT.BUFF_SPELL_IDS[871], "Forever: Shield Wall")
end
do
    local CT = LoadCoTank(false)
    T.eq(CT.IsTaunt(62124), true, "retail keeps Hand of Reckoning")
    T.eq(CT.IsTaunt(20560), false, "retail does not take vanilla Mocking Blow")
    T.eq(CT.BUFF_SPELL_IDS[10278], nil, "retail defensives are unchanged")
end

-- Engine note names the reason that fits the client.
do
    local CT, _, kart = LoadCoTank(true)
    kart.L = { SET_CT_AURA_ENGINE = "retail", SET_CT_AURA_ENGINE_FOREVER = "forever" }
    T.eq(CT.AuraEngineNoteText(), "forever", "Forever does not ask for client 12.1")
    kart.IS_FOREVER = nil
    T.eq(CT.AuraEngineNoteText(), "retail", "retail keeps its note")
end

KARTTEST.RestoreRoster(savedRoster)
KARTTEST.activeUnit, KARTTEST.instance = savedActive, savedInstance
