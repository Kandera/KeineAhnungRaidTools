-- luacheck: globals print
-- One evening against the council. Twenty clients. The play loop is the clock.
-- Wipes stage nothing. KART takes the best offered type. Everyone else passes.
-- The log does not carry the server's buttons. Plate and the class-locked cleaver
-- are read from the answers: a matching class stays open, a mismatch passes.

local RaidSim = dofile("tests/raidsim.lua")
local evening = dofile("tests/fixtures/lc7a_evening.lua")

local LEADER_GUID = "Player-1096-0A1B2C3D"
local FILES = {
    "LootCouncilSession.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilLoot.lua",
}
local SPECIAL = {
    [268208] = { classID = 2, subclassID = 1, equipLoc = "INVTYPE_WEAPON" },
    [268235] = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_ROBE" },
    [268216] = { classID = 4, subclassID = 4, equipLoc = "INVTYPE_WAIST" },
}

local sim, leader, peer, order
local expect = {}

local function members()
    local list = {
        { name = "Bramor", realm = "TarrenMill", guid = LEADER_GUID, class = "DEATHKNIGHT", leader = true, locale = "deDE" },
        { name = "Merrit", realm = "TarrenMill", guid = "Player-1096-0A1B2C3E", class = "DRUID", locale = "deDE" },
        { name = "Corvin", realm = "TarrenMill", guid = "Player-1096-0A1B2C3F", class = "PALADIN", locale = "enUS" },
        { name = "Alric", realm = "TarrenMill", guid = "Player-1096-0A1B2C40", class = "MAGE", locale = "enUS" },
        { name = "Sinja", realm = "TarrenMill", guid = "Player-1096-0A1B2C41", class = "PRIEST", locale = "deDE" },
    }
    for i = 1, 15 do
        list[#list + 1] = {
            name = string.format("KartRaider%02d", i),
            realm = "TarrenMill",
            guid = "Player-1096-0A1B2C" .. string.format("%02X", i),
            class = "DEATHKNIGHT",
            locale = "enUS",
        }
    end
    return list
end

local function nkeys(t)
    local n = 0
    if type(t) == "table" then
        for _ in pairs(t) do n = n + 1 end
    end
    return n
end

local function answerIndex(state, itemID, guid)
    local drops = state and state.drops or {}
    for key, drop in pairs(drops) do
        if type(drop) == "table" and drop.itemID == itemID then
            local row = state.answers and state.answers[key] and state.answers[key][guid]
            if row and row.index == 1 then return 1 end
            if row then return row.index end
        end
    end
    return nil
end

local function hasItem(state, itemID)
    local drops = state and state.drops
    if type(drops) ~= "table" then return false end
    for _, drop in pairs(drops) do
        if type(drop) == "table" and drop.itemID == itemID then return true end
    end
    return false
end

local function hasColour(state)
    local drops = state and state.drops
    if type(drops) ~= "table" then return false end
    for _, drop in pairs(drops) do
        if type(drop) == "table" and type(drop.link) == "string"
            and drop.link:find("|cnIQ4:", 1, true) then
            return true
        end
    end
    return false
end

local function idList(state)
    local list = {}
    local drops = state and state.drops or {}
    for _, drop in pairs(drops) do
        if type(drop) == "table" then list[#list + 1] = drop.itemID or 0 end
    end
    table.sort(list)
    return table.concat(list, ",")
end

local function refill()
    for _, client in ipairs(sim.clients) do
        local ctl = client.CTL
        if ctl then
            ctl.HardThrottlingBeginTime = -math.huge
            ctl.avail = ctl.BURST
            ctl.bQueueing = false
            if ctl.Frame then ctl.Frame:Hide() end
            if ctl.Prio then
                for _, prio in pairs(ctl.Prio) do
                    prio.ByName = {}
                    prio.avail = 0
                    if prio.Ring then prio.Ring.pos = nil end
                    if prio.Blocked then prio.Blocked.pos = nil end
                end
            end
        end
    end
end

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        client.env.KART_Settings.lcAutoPass = true
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
        end)
    end
end

local function seed(link)
    local id = tonumber(link:match("item:(%d+)"))
    if not id or (KARTTEST.items and KARTTEST.items[id]) then return end
    local spec = SPECIAL[id] or { classID = 4, subclassID = 4, equipLoc = "INVTYPE_CHEST" }
    KARTTEST.AddItem({
        id = id,
        name = link:match("%[(.-)%]") or "Item",
        link = link,
        classID = spec.classID,
        subclassID = spec.subclassID,
        equipLoc = spec.equipLoc,
        bind = 1,
        quality = 4,
        ilvl = 200,
    })
end

local function encounter(boss)
    local when
    RaidSim.As(leader, function()
        when = GetServerTime()
        KARTTEST.FireEvent("ENCOUNTER_END", boss.id, boss.name, 16, 20, boss.success)
    end)
    -- The second read finds the same list and stages the kill.
    KARTTEST.AdvanceTime(2)
    return when
end

local function rollAll(roll)
    KARTTEST.rolls[roll.id] = {
        link = roll.link,
        canNeed = roll.roll == 1,
        canGreed = roll.roll ~= 4,
        canTransmog = roll.roll == 4,
    }
    for i = 1, #order do
        local client = order[i]
        RaidSim.As(client, function()
            KARTTEST.FireEvent("START_LOOT_ROLL", roll.id, 0, nil)
        end)
        local want = LOOT_ROLL_TYPE_PASS
        if client == leader then want = roll.roll end
        expect[#expect + 1] = want
    end
end

-- The kill opened its session by itself.
local function opened(boss, when)
    local state = leader.KART.LC.State()
    return state ~= nil and not state.closed and state.sessionId == "e" .. boss.id .. "t" .. when
end

local function finish()
    local ok
    refill()
    RaidSim.As(leader, function()
        local cur = leader.KART.LC.State()
        ok = leader.KART.LC.Broadcast({
            kind = "CL_ENDED",
            logNo = (cur.logNo or 0) + 1,
            generation = cur.generation,
            sessionId = cur.sessionId,
        })
    end)
    return ok
end

local function sameDrops(label)
    local mine = leader.KART.LC.State()
    local theirs = peer.KART.LC.State()
    T.eq(theirs and theirs.sessionId, mine and mine.sessionId, label .. " session")
    T.eq(idList(theirs), idList(mine), label .. " drops")
end

local prevGuild = KARTTEST.inGuildGroup
local prevClassNames = LOCALIZED_CLASS_NAMES_MALE
local prevAllowed

local ok, err = xpcall(function()
    local bosses, kills, wipes, rollN = #evening, 0, 0, 0
    local types = { [1] = 0, [2] = 0, [4] = 0 }
    for i = 1, #evening do
        local boss = evening[i]
        if boss.success == 1 then kills = kills + 1 else wipes = wipes + 1 end
        for r = 1, #boss.rolls do
            rollN = rollN + 1
            local roll = boss.rolls[r]
            types[roll.roll] = (types[roll.roll] or 0) + 1
            seed(roll.link)
        end
    end
    T.eq(bosses, 13, "thirteen encounters")
    T.eq(kills, 4, "four kills")
    T.eq(wipes, 9, "nine wipes")
    T.eq(rollN, 22, "twenty-two rolls")
    T.eq(types[1], 8, "eight need rolls")
    T.eq(types[2], 4, "four greed rolls")
    T.eq(types[4], 10, "ten transmog rolls")
    prevAllowed = KARTTEST.items[268208] and KARTTEST.items[268208].classesAllowed
    if KARTTEST.items[268208] then
        KARTTEST.items[268208].classesAllowed = { "Death Knight", "Paladin" }
    end
    _G.LOCALIZED_CLASS_NAMES_MALE = {
        WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter",
        ROGUE = "Rogue", PRIEST = "Priest", DEATHKNIGHT = "Death Knight",
        SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", MONK = "Monk",
        DRUID = "Druid", DEMONHUNTER = "Demon Hunter", EVOKER = "Evoker",
    }

    KARTTEST.realm = "TarrenMill"
    KARTTEST.now = 1000
    KARTTEST.timers = {}
    KARTTEST.solo = {}
    KARTTEST.popups = {}
    KARTTEST.restrictions = {}
    KARTTEST.rolls = {}
    KARTTEST.lootRolls = {}
    KARTTEST.encounterDrops = {}
    KARTTEST.inGuildGroup = true
    sim = RaidSim.New(members(), FILES)
    RaidSim.Install(sim)
    T.eq(#sim.clients, 20, "twenty clients")
    leader = sim.byName.Bramor
    peer = sim.byName.Merrit
    order = { leader }
    for i = 1, #sim.clients do
        if sim.clients[i] ~= leader then order[#order + 1] = sim.clients[i] end
    end
    flag(true)

    local started = os.clock()
    local sessions = 0
    local first = true
    local firstId
    for i = 1, #evening do
        local boss = evening[i]
        KARTTEST.AdvanceTime(1)
        if boss.success ~= 1 then
            local before = #leader.KART.LCLoot.Queue()
            local rollsBefore = #KARTTEST.lootRolls
            encounter(boss)
            T.eq(#leader.KART.LCLoot.Queue(), before, boss.name .. " wipe queues nothing")
            T.eq(#KARTTEST.lootRolls, rollsBefore, boss.name .. " wipe rolls nothing")
        else
            local rows = {}
            for r = 1, #boss.rolls do
                local roll = boss.rolls[r]
                rows[r] = { lootListID = roll.id, itemHyperlink = roll.link }
                rollAll(roll)
            end
            KARTTEST.encounterDrops[boss.id] = rows
            refill()
            if first then
                RaidSim.As(leader, function()
                    leader.KASC:OnRestrictionChanged(1, 2)
                end)
                RaidSim.ClearLog(sim)
            end
            local when = encounter(boss)
            T.eq(#leader.KART.LCLoot.Queue(), 0, boss.name .. " does not wait")
            if first then
                T.eq(opened(boss, when), true, boss.name .. " opens while comms are held")
                T.eq(#sim.log, 0, "the open does not leave while comms are held")
                T.is_nil(peer.KART.LC.State(), "a peer has no session while comms are held")
                T.truthy(leader.KART.LC.State(), "the leader has the session while comms are held")
                refill()
                RaidSim.As(leader, function()
                    leader.KASC:OnRestrictionChanged(1, 0)
                end)
                firstId = leader.KART.LC.State().sessionId
                first = false
            else
                T.eq(opened(boss, when), true, boss.name .. " opens")
            end
            local state = leader.KART.LC.State()
            T.eq(state.sessionId, "e" .. boss.id .. "t" .. when, boss.name .. " session id")
            T.eq(nkeys(state.drops), #boss.rolls, boss.name .. " drop count")
            T.eq(hasColour(state), true, boss.name .. " keeps the item colour")
            sameDrops(boss.name)
            T.eq(finish(), true, boss.name .. " ends")
            T.eq(leader.KART.LC.State().closed, true, boss.name .. " is closed")
            sessions = sessions + 1
        end
    end
    local elapsed = os.clock() - started
    print(string.format("lc7a replay %.4fs", elapsed))
    T.eq(sessions, 4, "four sessions opened")
    T.eq(#leader.KART.LCLoot.Queue(), 0, "nothing is left queued")
    T.eq(#KARTTEST.lootRolls, #expect, "one roll row per client per item")
    local mismatches = 0
    for i = 1, #expect do
        local row = KARTTEST.lootRolls[i]
        if not row or row.rollType ~= expect[i] then mismatches = mismatches + 1 end
    end
    T.eq(mismatches, 0, "KART takes the best offered type and everyone else passes")
    local leaderRolls = { [1] = 0, [2] = 0, [4] = 0 }
    for i = 1, #KARTTEST.lootRolls do
        local row = KARTTEST.lootRolls[i]
        if row.by == leader.unit and leaderRolls[row.rollType] then
            leaderRolls[row.rollType] = leaderRolls[row.rollType] + 1
        end
    end
    T.eq(leaderRolls[1], 8, "the holder needed eight")
    T.eq(leaderRolls[2], 4, "the holder greeded four")
    T.eq(leaderRolls[4], 10, "the holder took transmog ten times")
    local kept = leader.KART.LC.State(firstId)
    T.eq(hasItem(kept, 268208), true, "the cleaver is in the opened session")
    T.eq(hasItem(kept, 268216), true, "the cincture is in the opened session")
    T.eq(hasItem(peer.KART.LC.State(firstId), 268208), true, "a peer has the cleaver")
    local dk = leader.guid
    local druid = sim.byName.Merrit.guid
    local paladin = sim.byName.Corvin.guid
    local mage = sim.byName.Alric.guid
    local priest = sim.byName.Sinja.guid
    T.is_nil(answerIndex(kept, 268216, dk), "a death knight leaves the plate cincture open")
    T.is_nil(answerIndex(kept, 268216, paladin), "a paladin leaves the plate cincture open")
    T.eq(answerIndex(kept, 268216, mage), 1, "a mage auto-passes the plate cincture")
    T.eq(answerIndex(kept, 268216, priest), 1, "a priest auto-passes the plate cincture")
    T.eq(answerIndex(kept, 268216, druid), 1, "a druid auto-passes the plate cincture")
    T.is_nil(answerIndex(kept, 268208, dk), "a death knight leaves the cleaver open")
    T.is_nil(answerIndex(kept, 268208, paladin), "a paladin leaves the cleaver open")
    T.eq(answerIndex(kept, 268208, mage), 1, "a mage auto-passes the class-locked cleaver")
    T.eq(answerIndex(kept, 268208, priest), 1, "a priest auto-passes the class-locked cleaver")
    T.eq(elapsed < 1.5, true, "the replay loop stays under 1.5 s")
end, debug.traceback)

if sim then
    flag(false)
    for _, client in ipairs(sim.clients) do
        if client.KART.LC and client.KART.LC.Reset then client.KART.LC.Reset() end
        if client.KART.LCLoot and client.KART.LCLoot.Reset then client.KART.LCLoot.Reset() end
    end
end
KARTTEST.inGuildGroup = prevGuild
_G.LOCALIZED_CLASS_NAMES_MALE = prevClassNames
if KARTTEST.items and KARTTEST.items[268208] then
    KARTTEST.items[268208].classesAllowed = prevAllowed
end
KARTTEST.rolls = {}
KARTTEST.lootRolls = {}
KARTTEST.encounterDrops = {}
KARTTEST.restrictions = {}
KARTTEST.timers = {}
if not ok then error(err, 0) end
