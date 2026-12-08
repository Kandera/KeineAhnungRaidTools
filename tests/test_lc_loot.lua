-- luacheck: globals print
-- Stufe 4: the drop list, the group roll, and one pass answer.
-- Time moves only through KARTTEST.AdvanceTime. No visible frame.
-- The switch ships off. That case is first: no roll, no council event, no timer.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local ALRIC = "Player-1096-0A1B2C40"

local ENC = 3172
local WIPE = 3173
local EMPTY = 3174
local NILENC = 3175
local WIN = 3176
local QA = 3177
local QB = 3178
local EA = 3179
local EB = 3180

local PLATE = 248111
local RECIPE = 248222
local MOUNT = 248333
local BOE = 248444
local LATE = 248555
local OKAY = 248666

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilLoot.lua",
    "LootHistoryRC.lua",
})

local realPrint = print
local notices = {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    local text = table.concat(parts, "\t")
    if text:find("not auto-passing", 1, true) then
        notices[#notices + 1] = text
        return
    end
    return realPrint(...)
end

local function restore()
    print = realPrint
    if KARTTEST.instance then KARTTEST.instance.instanceType = "raid" end
    KARTTEST.inGuildGroup = nil
    KARTTEST.position = nil
    KARTTEST.containSpec = nil
    KARTTEST.encounterDrops = {}
    KARTTEST.rolls = {}
    KARTTEST.lootRolls = {}
    if bramor and bramor.member then bramor.member.offline = false end
    local late = KARTTEST.items and KARTTEST.items[LATE]
    if late then late.cached = true end
    if sim then
        for _, client in ipairs(sim.clients) do
            client.env.KART_Settings.kartCouncilActive = false
            client.env.KART_Settings.lcAutoPass = nil
            client.KART.LC.Reset()
            client.KART.LCLoot.Reset()
        end
    end
end

local function key(itemID, copy, enc, at)
    return "k" .. itemID .. "c" .. copy .. "e" .. enc .. "t" .. at
end

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
    end
end

local function sheet(distributor)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = distributor })
    end
end

local function refill()
    for _, client in ipairs(sim.clients) do
        if client.CTL then client.CTL.avail = client.CTL.BURST end
    end
end

local function reset()
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
        client.KART.LCLoot.Reset()
    end
    RaidSim.ClearLog(sim)
end

local function queued(id)
    local rows = merrit.KART.LCLoot.Queue()
    for i = 1, #rows do
        if rows[i].encounterID == id then return rows[i] end
    end
    return nil
end

local function nkeys(t)
    local n = 0
    if type(t) == "table" then
        for _ in pairs(t) do n = n + 1 end
    end
    return n
end

local function countKind(state, kind)
    local n = 0
    local log = state and state.log or {}
    for i = 1, #log do
        if log[i].kind == kind and not log[i].skipped then n = n + 1 end
    end
    return n
end

local function answer(client, dropKey, guid)
    local state = client.KART.LC.State()
    local rows = state and state.answers and state.answers[dropKey]
    return rows and rows[guid] or nil
end

local function encounter(client, id, success)
    local when
    RaidSim.As(client, function()
        when = GetServerTime()
        KARTTEST.FireEvent("ENCOUNTER_END", id, "Boss", 16, 20, success)
    end)
    return when
end

local function roll(client, id)
    RaidSim.As(client, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", id, 0, nil)
    end)
end

local function arm(id, link, canNeed, canGreed)
    KARTTEST.rolls[id] = { link = link, canNeed = canNeed, canGreed = canGreed }
    return id
end

local function expect(id, kind, unit, label)
    local row = KARTTEST.lootRolls[#KARTTEST.lootRolls]
    T.eq(row and row.rollID, id, label .. " roll")
    T.eq(row and row.rollType, kind, label .. " type")
    T.eq(row and row.by, unit, label .. " unit")
end

local function quiet(before, label)
    T.eq(#KARTTEST.lootRolls, before, label)
end

local function start()
    local ok
    refill()
    RaidSim.As(merrit, function()
        ok = merrit.KART.LCLoot.Start()
    end)
    return ok
end

local nextRoll = 0
local function rollId()
    nextRoll = nextRoll + 1
    return nextRoll
end

local ok, err = xpcall(function()
    local plate = KARTTEST.AddItem({
        id = PLATE, name = "Plate", classID = 4, subclassID = 4,
        bind = 1, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })
    local recipe = KARTTEST.AddItem({
        id = RECIPE, name = "Recipe", classID = 9, subclassID = 0,
        bind = 2, quality = 3, ilvl = 1,
    })
    local mount = KARTTEST.AddItem({
        id = MOUNT, name = "Mount", classID = 15, subclassID = 5,
        bind = 1, quality = 4, ilvl = 1,
    })
    local boe = KARTTEST.AddItem({
        id = BOE, name = "BoE", classID = 4, subclassID = 4,
        bind = 2, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })
    KARTTEST.AddItem({
        id = LATE, name = "Late", classID = 4, subclassID = 4,
        bind = 1, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })
    KARTTEST.AddItem({
        id = OKAY, name = "Okay", classID = 4, subclassID = 4,
        bind = 1, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })

    -- ===== Switch off -----------------------------------------------------------------
    T.eq(bramor.env.KART_Settings.kartCouncilActive, false, "the council ships off")
    KARTTEST.encounterDrops[ENC] = {
        { lootListID = 1, itemHyperlink = plate.link },
    }
    local offRoll = rollId()
    arm(offRoll, plate.link, true, true)
    KARTTEST.lootRolls = {}
    RaidSim.ClearLog(sim)
    local timers = #KARTTEST.timers
    encounter(bramor, ENC, 1)
    roll(bramor, offRoll)
    T.eq(#KARTTEST.lootRolls, 0, "the switch off does not roll")
    T.eq(#KARTTEST.timers, timers, "the switch off arms no timer")
    T.eq(#RaidSim.Sent(sim, "CL_"), 0, "the switch off sends no council event")
    T.eq(#bramor.KART.LCLoot.Queue(), 0, "the switch off queues nothing")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "the switch off leaves the distributor's queue empty")
    T.is_nil(bramor.KART.LC.State(), "the switch off opens no session")
    T.eq(#notices, 0, "the switch off prints no pass reason")

    -- ===== Opt in ---------------------------------------------------------------------
    flag(true)
    sheet(MERRIT)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.lcAutoPass = true
    end
    KARTTEST.inGuildGroup = true
    KARTTEST.containSpec = function(id, classID)
        if id == OKAY then return true end
        return classID == 6
    end

    -- ===== Numbering ------------------------------------------------------------------
    KARTTEST.encounterDrops[ENC] = {
        { lootListID = 1, itemHyperlink = plate.link },
        { lootListID = 2, itemHyperlink = mount.link },
        { lootListID = 3, itemHyperlink = plate.link },
        { lootListID = 4, itemHyperlink = recipe.link },
        { lootListID = 5, itemHyperlink = boe.link },
    }
    local killedAt = encounter(merrit, ENC, 1)
    local k1 = key(PLATE, 1, ENC, killedAt)
    local k2 = key(PLATE, 2, ENC, killedAt)
    local kr = key(RECIPE, 1, ENC, killedAt)
    local km = key(MOUNT, 1, ENC, killedAt)
    local kb = key(BOE, 1, ENC, killedAt)
    T.eq(merrit.KART.LCSession.DropKey(PLATE, 1, ENC, killedAt), k1,
        "DropKey is the plan's key")
    local q = merrit.KART.LCLoot.Queue()
    T.eq(#q, 1, "one kill is waiting")
    T.eq(q[1].encounterID, ENC, "the queued kill is this encounter")
    T.eq(q[1].killedAt, killedAt, "the queued kill uses the server clock")
    T.eq(#q[1].drops, 3, "two plates and the recipe are numbered")
    T.eq(q[1].drops[1], k1, "the first plate is copy 1")
    T.eq(q[1].drops[2], k2, "the second plate is copy 2")
    T.eq(q[1].drops[3], kr, "the recipe is a council drop")
    T.is_nil(merrit.KART.LC.State(), "the encounter does not open a session")

    KARTTEST.encounterDrops[WIPE] = {
        { lootListID = 1, itemHyperlink = plate.link },
    }
    encounter(merrit, WIPE, 0)
    T.is_nil(queued(WIPE), "a wipe queues nothing")
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "the kill is still the only queued encounter")

    -- ===== Rolls, no session ----------------------------------------------------------
    local holderNeed = rollId()
    local holderGreed = rollId()
    local holderNeither = rollId()
    local holderRecipe = rollId()
    local holderMount = rollId()
    local holderBoe = rollId()
    local holderNil = rollId()
    local merritPlate = rollId()
    local alricPlate = rollId()
    local alricRecipe = rollId()
    local alricMount = rollId()
    local alricBoe = rollId()
    local alricNil = rollId()
    arm(holderNeed, plate.link, true, true)
    arm(holderGreed, plate.link, false, true)
    arm(holderNeither, plate.link, false, false)
    arm(holderRecipe, recipe.link, true, true)
    arm(holderMount, mount.link, true, true)
    arm(holderBoe, boe.link, true, true)
    arm(holderNil, nil, true, true)
    arm(merritPlate, plate.link, true, true)
    arm(alricPlate, plate.link, true, true)
    arm(alricRecipe, recipe.link, true, true)
    arm(alricMount, mount.link, true, true)
    arm(alricBoe, boe.link, true, true)
    arm(alricNil, nil, true, true)

    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderNeed), true, "a cached plate can be taken")
    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderRecipe), true, "a boss recipe can be taken")
    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderMount), false, "a mount is not council loot")
    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderBoe), false, "a boe is not council loot")
    T.is_nil(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderNil), "a missing link is unknown")

    KARTTEST.lootRolls = {}
    RaidSim.ClearLog(sim)
    roll(bramor, holderNeed)
    expect(holderNeed, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs")
    roll(bramor, holderGreed)
    expect(holderGreed, LOOT_ROLL_TYPE_GREED, bramor.unit, "the holder greeds when need is refused")
    local held = #KARTTEST.lootRolls
    roll(bramor, holderNeither)
    quiet(held, "the holder does not pass when neither roll is offered")
    roll(bramor, holderRecipe)
    expect(holderRecipe, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs a recipe")
    held = #KARTTEST.lootRolls
    roll(bramor, holderMount)
    quiet(held, "the holder leaves a mount on the window")
    roll(bramor, holderBoe)
    quiet(held, "the holder leaves a boe on the window")
    roll(bramor, holderNil)
    quiet(held, "the holder does not roll an unknown item")

    roll(merrit, merritPlate)
    expect(merritPlate, LOOT_ROLL_TYPE_PASS, merrit.unit, "the distributor passes")
    roll(alric, alricPlate)
    expect(alricPlate, LOOT_ROLL_TYPE_PASS, alric.unit, "another raider passes")
    roll(alric, alricRecipe)
    expect(alricRecipe, LOOT_ROLL_TYPE_PASS, alric.unit, "a recipe follows the same pass rule")
    held = #KARTTEST.lootRolls
    roll(alric, alricMount)
    quiet(held, "a mount is not passed")
    roll(alric, alricBoe)
    quiet(held, "a boe is not passed")
    roll(alric, alricNil)
    quiet(held, "an unknown item is not passed")
    T.eq(#RaidSim.Sent(sim, "CL_"), 0, "a roll sends no council event before a session")
    T.is_nil(merrit.KART.LC.State(), "a roll does not open a session")
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "rolls leave the kill queued")

    -- ===== One reason line ------------------------------------------------------------
    alric.env.KART_Settings.lcAutoPass = false
    local said = #notices
    local quietRolls = #KARTTEST.lootRolls
    local skipA = rollId()
    local skipB = rollId()
    arm(skipA, plate.link, true, true)
    arm(skipB, plate.link, true, true)
    roll(alric, skipA)
    roll(alric, skipB)
    T.eq(#KARTTEST.lootRolls, quietRolls, "auto-pass off does not roll")
    T.eq(#notices, said + 1, "one reason line for the kill")
    T.eq(notices[#notices], "|cff00ff00KART:|r not auto-passing: auto-pass is off",
        "the line names auto-pass")
    KARTTEST.encounterDrops[WIPE + 50] = {
        { lootListID = 1, itemHyperlink = mount.link },
    }
    encounter(alric, WIPE + 50, 1)
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "a mount kill adds nothing behind the numbered one")
    T.eq(merrit.KART.LCLoot.Queue()[1].encounterID, ENC, "the numbered kill is still the queue")
    local skipC = rollId()
    arm(skipC, plate.link, true, true)
    roll(alric, skipC)
    T.eq(#notices, said + 2, "the next kill may say the reason once")
    T.eq(#KARTTEST.lootRolls, quietRolls, "the next kill still does not roll while auto-pass is off")
    alric.env.KART_Settings.lcAutoPass = true

    -- ===== Pass conditions ------------------------------------------------------------
    local function noRoll(label, fn)
        local before = #KARTTEST.lootRolls
        local id = rollId()
        arm(id, plate.link, true, true)
        fn()
        roll(alric, id)
        quiet(before, label)
    end
    KARTTEST.inGuildGroup = false
    noRoll("a group that is not a guild does not pass", function() end)
    KARTTEST.inGuildGroup = true
    bramor.member.offline = true
    noRoll("an offline holder is not passed for", function() end)
    bramor.member.offline = false
    KARTTEST.position = { [BRAMOR] = 111 }
    noRoll("a different map is not passed for", function() end)
    KARTTEST.position = nil
    KARTTEST.instance.instanceType = "none"
    noRoll("a client outside an instance does not pass", function() end)
    KARTTEST.instance.instanceType = "raid"

    -- ===== Open -----------------------------------------------------------------------
    local opened = #RaidSim.Sent(sim, "CL_OPENED")
    T.eq(start(), true, "the distributor starts the queued kill")
    local state = merrit.KART.LC.State()
    T.eq(state.sessionId, "e" .. ENC .. "t" .. killedAt, "the session id is the kill")
    T.eq(state.encounter, ENC, "the session names the encounter")
    T.eq(state.killedAt, killedAt, "the session names the kill clock")
    T.eq(state.writer, MERRIT, "the distributor writes")
    T.eq(nkeys(state.drops), 3, "the session has the three council drops")
    T.truthy(state.drops[k1], "copy 1 is in the session")
    T.truthy(state.drops[k2], "copy 2 is in the session")
    T.truthy(state.drops[kr], "the recipe is in the session")
    T.is_nil(state.drops[km], "a mount is not in the session")
    T.is_nil(state.drops[kb], "a boe is not in the session")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "the opened kill leaves the queue")
    T.eq(bramor.KART.LC.State().sessionId, state.sessionId, "the raid has the same session")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), opened + 1, "starting sends one open")

    local sessionId = state.sessionId
    local opens = #RaidSim.Sent(sim, "CL_OPENED")
    local gaps = 0
    for _, client in ipairs(sim.clients) do
        gaps = gaps + client.KART.LC.diag.gapRequested
    end
    local after = rollId()
    arm(after, plate.link, true, true)
    roll(alric, after)
    expect(after, LOOT_ROLL_TYPE_PASS, alric.unit, "a roll during the session still passes")
    T.eq(merrit.KART.LC.State().sessionId, sessionId, "a roll does not change the session")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), opens, "a roll does not open another session")
    local gapsAfter = 0
    for _, client in ipairs(sim.clients) do
        gapsAfter = gapsAfter + client.KART.LC.diag.gapRequested
    end
    T.eq(gapsAfter, gaps, "a roll does not ask for a gap")

    -- ===== Empty list, then the same kill clock ---------------------------------------
    RaidSim.ClearLog(sim)
    KARTTEST.encounterDrops[EMPTY] = {}
    local emptyAt = encounter(merrit, EMPTY, 1)
    T.is_nil(queued(EMPTY), "an empty list is not a kill yet")
    KARTTEST.encounterDrops[EMPTY] = {
        { lootListID = 1, itemHyperlink = plate.link },
    }
    KARTTEST.AdvanceTime(1)
    T.is_nil(queued(EMPTY), "one second is before the first reread")
    KARTTEST.AdvanceTime(1)
    local lateKill = queued(EMPTY)
    T.truthy(lateKill, "the two-second reread sees the list")
    T.eq(lateKill.killedAt, emptyAt, "a late list keeps the kill clock")
    T.eq(GetServerTime() == emptyAt, false, "the reread is not a new kill clock")
    T.eq(merrit.KART.LC.State().encounter, ENC, "the reread does not open a session")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), 0, "the reread sends no open")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 0, "the reread sends no hold before its own start")

    -- ===== Unknown until the item loads ----------------------------------------------
    reset()
    local lateItem = KARTTEST.items[LATE]
    local okayItem = KARTTEST.items[OKAY]
    lateItem.cached = true
    okayItem.cached = true
    KARTTEST.encounterDrops[NILENC] = {
        { lootListID = 1, itemHyperlink = lateItem.link },
        { lootListID = 2, itemHyperlink = okayItem.link },
    }
    local nilAt = encounter(merrit, NILENC, 1)
    T.eq(start(), true, "the unloaded-item session starts")
    local lateKey = key(LATE, 1, NILENC, nilAt)
    local okayKey = key(OKAY, 1, NILENC, nilAt)
    lateItem.cached = false
    local lateRoll = rollId()
    local holderLate = rollId()
    arm(lateRoll, lateItem.link, true, true)
    arm(holderLate, lateItem.link, true, true)
    T.is_nil(alric.KART.LCRelevance.CouncilCouldTakeRoll(lateRoll), "an uncached item is unknown")
    local marked = #KARTTEST.lootRolls
    RaidSim.ClearLog(sim)
    roll(alric, lateRoll)
    roll(bramor, holderLate)
    T.eq(#KARTTEST.lootRolls, marked, "an uncached item is not rolled")
    T.is_nil(answer(alric, lateKey, ALRIC), "an uncached item has no answer")
    T.is_nil(answer(merrit, lateKey, ALRIC), "the writer has no answer yet")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 0, "an uncached item sends no answer")
    RaidSim.As(alric, function()
        KARTTEST.CacheItem(LATE)
    end)
    T.eq(#KARTTEST.lootRolls, marked + 2, "the load decides both waiting rolls")
    T.eq(KARTTEST.lootRolls[marked + 1].rollID, lateRoll, "the raider's roll is the one that waited")
    T.eq(KARTTEST.lootRolls[marked + 1].rollType, LOOT_ROLL_TYPE_PASS, "the raider passes once the item loads")
    T.eq(KARTTEST.lootRolls[marked + 1].by, alric.unit, "the pass is the raider's")
    T.eq(KARTTEST.lootRolls[marked + 2].rollID, holderLate, "the holder's roll is the one that waited")
    T.eq(KARTTEST.lootRolls[marked + 2].rollType, LOOT_ROLL_TYPE_NEED, "the holder needs once the item loads")
    T.eq(KARTTEST.lootRolls[marked + 2].by, bramor.unit, "the need is the holder's")
    local alricRow = answer(alric, lateKey, ALRIC)
    T.eq(alricRow and alricRow.index, 1, "the pass answer uses index 1")
    T.eq(alricRow and alricRow.senderNo, 1, "the pass answer is sender 1")
    local heard = answer(merrit, lateKey, ALRIC)
    T.eq(heard and heard.index, 1, "the writer stores the pass index")
    T.eq(heard and heard.senderNo, 1, "the writer stores the pass sender")
    T.is_nil(answer(bramor, lateKey, BRAMOR), "the holder writes no automatic answer")
    local merritLate = rollId()
    arm(merritLate, lateItem.link, true, true)
    roll(merrit, merritLate)
    expect(merritLate, LOOT_ROLL_TYPE_PASS, merrit.unit, "the distributor passes the loaded plate")
    local merritRow = answer(merrit, lateKey, MERRIT)
    T.eq(merritRow and merritRow.index, 1, "the distributor's pass answer uses index 1")
    T.eq(merritRow and merritRow.senderNo, 1, "the distributor's pass answer is sender 1")
    T.eq(answer(alric, lateKey, MERRIT) and answer(alric, lateKey, MERRIT).index, 1,
        "the raid stores the distributor's pass")
    local okayRoll = rollId()
    arm(okayRoll, okayItem.link, true, true)
    roll(alric, okayRoll)
    expect(okayRoll, LOOT_ROLL_TYPE_PASS, alric.unit, "a usable item is still passed on the window")
    T.is_nil(answer(alric, okayKey, ALRIC), "a usable item gets no automatic answer")
    T.is_nil(answer(merrit, okayKey, ALRIC), "the writer stores no answer for a usable item")

    -- ===== Winner at +3, +8, +20 ------------------------------------------------------
    reset()
    local winner = {}
    KARTTEST.encounterDrops[WIN] = {
        { lootListID = 1, itemHyperlink = plate.link, winner = winner },
    }
    local winAt = encounter(merrit, WIN, 1)
    local winKey = key(PLATE, 1, WIN, winAt)
    T.eq(start(), true, "the winner session starts with no holder yet")
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey),
        "no hold before the history names one")
    RaidSim.ClearLog(sim)
    winner.playerGUID = BRAMOR
    KARTTEST.AdvanceTime(3)
    local heldRow = merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey)
    T.truthy(heldRow, "three seconds later the winner is held")
    T.eq(heldRow.playerGUID, BRAMOR, "the hold is the history winner")
    T.is_nil(heldRow.deadline, "a missing trade line leaves the deadline empty")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "one hold is in the log")
    local holdEv
    local winState = merrit.KART.LC.State()
    for i = 1, #winState.log do
        if winState.log[i].kind == "CL_HELD" then holdEv = winState.log[i] end
    end
    T.eq(holdEv and holdEv.logNo, 2, "the hold is log 2")
    T.eq(holdEv and holdEv.generation, 1, "the hold stays on generation 1")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 1, "one hold is on the wire")
    T.eq(bramor.KART.LCSession.Held(bramor.KART.LC.State(), winKey).playerGUID, BRAMOR,
        "the holder client sees the same winner")
    winner.playerGUID = ALRIC
    KARTTEST.AdvanceTime(5)
    T.eq(merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey).playerGUID, BRAMOR,
        "the eight-second reread does not replace the winner")
    KARTTEST.AdvanceTime(12)
    T.eq(merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey).playerGUID, BRAMOR,
        "the twenty-second reread does not replace the winner")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "later rereads do not write another hold")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 1, "later rereads do not send another hold")

    -- ===== Queue until the session ends ----------------------------------------------
    reset()
    KARTTEST.encounterDrops[QA] = {
        { lootListID = 1, itemHyperlink = plate.link },
    }
    local qaAt = encounter(merrit, QA, 1)
    T.eq(start(), true, "the first kill starts")
    local firstId = merrit.KART.LC.State().sessionId
    T.eq(firstId, "e" .. QA .. "t" .. qaAt, "the first session id is that kill")
    T.eq(merrit.KART.LC.State().killedAt, qaAt, "the first session keeps its clock")
    KARTTEST.encounterDrops[QB] = {
        { lootListID = 1, itemHyperlink = recipe.link },
    }
    RaidSim.ClearLog(sim)
    local qbAt = encounter(merrit, QB, 1)
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), 0, "the second kill does not open")
    T.eq(merrit.KART.LC.State().encounter, QA, "the open session stays the first kill")
    T.eq(merrit.KART.LC.State().sessionId, firstId, "the open session id stays")
    local waiting = merrit.KART.LCLoot.Queue()
    T.eq(#waiting, 1, "the second kill waits")
    T.eq(waiting[1].encounterID, QB, "the waiting kill is the second encounter")
    T.eq(waiting[1].killedAt, qbAt, "the waiting kill keeps its clock")
    T.eq(waiting[1].drops[1], key(RECIPE, 1, QB, qbAt), "the waiting kill keeps its drop")
    T.eq(start(), false, "a start while the session is open does nothing")
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "the refused start leaves the queue")
    local ended
    refill()
    RaidSim.As(merrit, function()
        local cur = merrit.KART.LC.State()
        ended = merrit.KART.LC.Broadcast({
            kind = "CL_ENDED",
            logNo = (cur.logNo or 0) + 1,
            generation = cur.generation,
            sessionId = cur.sessionId,
        })
    end)
    T.eq(ended, true, "the distributor ends the session")
    T.eq(merrit.KART.LC.State().closed, true, "the first session is closed")
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "ending does not start the next kill")
    T.eq(start(), true, "a start after the end takes the next kill")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "the next kill leaves the queue")
    local second = merrit.KART.LC.State()
    T.eq(second.sessionId, "e" .. QB .. "t" .. qbAt, "the next session id is the second kill")
    T.eq(second.sessionId == firstId, false, "the next session is not the first")
    T.eq(second.encounter, QB, "the next session is the second encounter")
    T.eq(second.killedAt, qbAt, "the next session keeps the second clock")
    T.truthy(second.drops[key(RECIPE, 1, QB, qbAt)], "the next session has the recipe")

    -- ===== Three hours ---------------------------------------------------------------
    reset()
    KARTTEST.encounterDrops[EA] = {
        { lootListID = 1, itemHyperlink = plate.link },
    }
    local eaAt = encounter(merrit, EA, 1)
    T.eq(start(), true, "the expiry session starts")
    local expiryId = merrit.KART.LC.State().sessionId
    KARTTEST.encounterDrops[EB] = {
        { lootListID = 1, itemHyperlink = plate.link },
    }
    encounter(merrit, EB, 1)
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "the second kill is waiting to expire")
    refill()
    KARTTEST.AdvanceTime(10801)
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "three hours drops the waiting kill")
    local still = merrit.KART.LC.State()
    T.eq(still.sessionId, expiryId, "the open session is still the first kill")
    T.eq(still.encounter, EA, "the open encounter did not change")
    T.eq(still.killedAt, eaAt, "the open clock did not change")
    T.eq(still.closed, false, "the open session did not end itself")
    T.eq(countKind(still, "CL_OPENED"), 1, "the wait did not open the second kill")

    for i = 1, #KARTTEST.lootRolls do
        local row = KARTTEST.lootRolls[i]
        if row.by == bramor.unit then
            local kept = row.rollType == LOOT_ROLL_TYPE_NEED or row.rollType == LOOT_ROLL_TYPE_GREED
            T.eq(kept, true, "the holder never passes")
        else
            T.eq(row.rollType, LOOT_ROLL_TYPE_PASS, "only the holder needs or greeds")
        end
    end
end, debug.traceback)

restore()
if not ok then error(err, 0) end
