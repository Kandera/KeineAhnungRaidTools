-- luacheck: globals print
-- From the kill to the trade and the history, with nothing called by hand that
-- the addon has to call itself: only game events, clicks and the clock. A council
-- session opens by itself, and a waiting kill opens when the session before it ends.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local HELM, RING, MOUNT = 249401, 249402, 249403

local sim = F.NewRaid({
    "LootCouncilSession.lua", "LootHistory.lua", "LootCouncilWindows.lua", "LootCouncilTrade.lua",
    "LootCouncilComms.lua", "LootCouncilRelevance.lua", "LootCouncilLoot.lua", "LootCouncilVote.lua",
    "LootCouncilPanel.lua", "LootCouncilTest.lua", "LootHistoryRC.lua",
})
local by = sim.byName

local saved = {
    print = print,
    info = _G.GetTradePlayerItemInfo, click = _G.ClickTradeButton, cursor = _G.CursorHasItem,
    frame = _G.TradeFrame, link = _G.GetTradePlayerItemLink,
    pickup = _G.C_Container.PickupContainerItem,
    bags = KARTTEST.bags, times = KARTTEST.bagTradeTime, partner = KARTTEST.tradePartnerUnit,
    lockdown = C_ChatInfo.InChatMessagingLockdown, guild = KARTTEST.inGuildGroup,
    instance = KARTTEST.instance and KARTTEST.instance.instanceType,
}

-- Every chat line, with the client that printed it.
local lines = {}
print = function(...)
    local text = tostring((...))
    if RaidSim.active and text:find("KART:", 1, true) then
        lines[#lines + 1] = { who = RaidSim.active.name, text = text }
        return
    end
    return saved.print(...)
end

local function said(who, part)
    local n = 0
    for i = 1, #lines do
        if lines[i].who == who and lines[i].text:find(part, 1, true) then n = n + 1 end
    end
    return n
end

local filled, cursorLink = {}, nil
local tradeFrame = { shown = false, IsShown = function(self) return self.shown end }
_G.TradeFrame = tradeFrame
_G.GetTradePlayerItemInfo = function(slot) return filled[slot] and "Item" or nil end
_G.GetTradePlayerItemLink = function(slot) return filled[slot] end
_G.CursorHasItem = function() return cursorLink ~= nil end
_G.C_Container.PickupContainerItem = function(bag, slot)
    cursorLink = (KARTTEST.bags[bag] or {})[slot]
end
_G.ClickTradeButton = function(slot)
    filled[slot], cursorLink = cursorLink, nil
    KARTTEST.FireEvent("TRADE_PLAYER_ITEM_CHANGED", slot)
end

local function restore()
    print = saved.print
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = false
        RaidSim.As(client, function()
            client.KART.LCTrade.Hide()
            client.KART.LC.SyncBound()
        end)
        client.KART.LCLoot.Reset()
    end
    _G.GetTradePlayerItemInfo, _G.ClickTradeButton = saved.info, saved.click
    _G.CursorHasItem, _G.TradeFrame = saved.cursor, saved.frame
    _G.GetTradePlayerItemLink = saved.link
    _G.C_Container.PickupContainerItem = saved.pickup
    KARTTEST.bags, KARTTEST.bagTradeTime = saved.bags or {}, saved.times or {}
    KARTTEST.tradePartnerUnit = saved.partner
    KARTTEST.inGuildGroup = saved.guild
    KARTTEST.SetGroupIsRaid(true)
    if KARTTEST.instance then KARTTEST.instance.instanceType = saved.instance end
    KARTTEST.encounterDrops, KARTTEST.rolls, KARTTEST.lootRolls = {}, {}, {}
    C_ChatInfo.InChatMessagingLockdown = saved.lockdown
end

-- An event reaches every client, each as itself.
local function everyone(event, ...)
    local args = { ... }
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function() KARTTEST.FireEvent(event, unpack(args)) end)
    end
end

-- The addon messages the last step queued leave, and the windows settle.
local function settle(seconds) KARTTEST.AdvanceTime(seconds or 1) end

local function kill(enc, links, success)
    local rows = {}
    for i = 1, #links do rows[i] = { lootListID = i, itemHyperlink = links[i] } end
    KARTTEST.encounterDrops[enc] = rows
    local id = "e" .. enc .. "t" .. GetServerTime()
    everyone("ENCOUNTER_END", enc, "Boss", 16, 20, success or 1)
    return id
end

-- The roll on drop i ends: the game names its winner and tells every client.
local function won(enc, i, guid)
    KARTTEST.encounterDrops[enc][i].winner = { playerGUID = guid }
    everyone("LOOT_HISTORY_UPDATE_DROP", enc, i)
end

local function state(client) return client.KART.LC.State() end

local function current(client)
    local st = state(client)
    return st and not st.closed and st.sessionId or nil
end

local function onEveryClient(id, label)
    for _, client in ipairs(sim.clients) do
        T.eq(current(client), id, label .. ": session on " .. client.name)
        RaidSim.As(client, function()
            T.eq(client.KART.LCVote.IsShown() and true or false, id ~= nil,
                label .. ": vote window on " .. client.name)
        end)
    end
end

local function click(client, find)
    local ok
    RaidSim.As(client, function() ok = KARTTEST.Click(find(client.KART)) end)
    settle()
    return ok
end

local function dropKey(client, itemID)
    for key, drop in pairs(state(client).drops) do
        if drop.itemID == itemID then return key end
    end
    return nil
end

-- A raider answers, a council member votes and awards. All of it through the buttons.
local function decide(raider, council, itemID)
    local key = dropKey(council, itemID)
    for i = 1, 4 do
        local text
        RaidSim.As(raider, function()
            local card = raider.KART.LCVote.Cards(state(raider))[i]
            text = card and card.keys[1]
        end)
        if text == key then
            T.eq(click(raider, function(K) return K.LCVote.AnswerButton(i, 2) end), true, "the answer button")
        end
    end
    local row = state(council).answers[key] and state(council).answers[key][raider.guid]
    T.eq(row and row.index, 2, "the answer reaches the council")
    click(council, function(K) return K.LCPanel.DropButton(key) end)
    click(council, function(K) return K.LCPanel.CandidateRow(raider.guid) end)
    T.eq(click(council, function(K) return K.LCPanel.BallotButton() end), true, "the vote button")
    T.truthy(state(by.Bramor).ballots[key] and state(by.Bramor).ballots[key][council.guid],
        "the council vote reaches the lead")
    T.eq(click(council, function(K) return K.LCPanel.AwardButton() end), true, "the award button")
    local award = council.KART.LCSession.Award(state(council), key)
    T.eq(award and award.winnerGUID, raider.guid, "the award names the raider")
    return key
end

local function endClick(client)
    return click(client, function(K) return K.LCPanel.EndButton() end)
end

-- The end with something still unawarded asks once more.
local function endAnyway(client)
    RaidSim.As(client, function()
        KARTTEST.Click(client.KART.LCPanel.EndButton())
        KARTTEST.AcceptPopup("KART_LC_END_CONFIRM")
    end)
end

local function rowStatus(client, key)
    local out
    RaidSim.As(client, function() out = client.KART.LCTrade.RowStatus(key) end)
    return out
end

local function trade(lead, partner)
    KARTTEST.tradePartnerUnit = partner.unit
    tradeFrame.shown = true
    RaidSim.As(lead, function() KARTTEST.FireEvent("TRADE_SHOW") end)
    settle()
    RaidSim.As(lead, function()
        KARTTEST.FireEvent("TRADE_ACCEPT_UPDATE", 1, 1)
        KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
        KARTTEST.FireEvent("TRADE_CLOSED")
    end)
    filled, tradeFrame.shown = {}, false
    settle()
end

-- The council events of the last step in wire order, without the free ones.
local function wire()
    local out = {}
    for _, entry in ipairs(RaidSim.Sent(sim, "CL_")) do
        local env = by.Bramor.KART.LC.Decode(entry.msg)
        if env.kind == "CL_ENDED" or env.kind == "CL_OPENED" then
            out[#out + 1] = env.kind .. " " .. env.body.sessionId
        end
    end
    return table.concat(out, ", ")
end

local function rolls(link)
    KARTTEST.lootRolls = {}
    KARTTEST.rolls[902] = { link = link, canNeed = true, canGreed = true }
    everyone("START_LOOT_ROLL", 902, 0, nil)
    return #KARTTEST.lootRolls
end

-- The rolls of a kill nobody collects arm no reread of an earlier kill's list.
local function rollTimers()
    local before = #KARTTEST.timers
    RaidSim.As(by.Bramor, function() KARTTEST.FireEvent("START_LOOT_ROLL", 903, 60000, nil) end)
    return #KARTTEST.timers - before
end

local function waiting(client) return #client.KART.LCLoot.Queue() end

-- The lead hands the pen on through the menu of the panel.
local function handPen(name)
    click(by.Bramor, function(K) return K.LCPanel.PenButton() end)
    local ok
    RaidSim.As(by.Bramor, function() ok = KARTTEST.ClickMenu(name) end)
    settle()
    return ok
end

local function reload(client)
    RaidSim.As(client, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
        client.KART.LC.Reset()
        client.KART.LCLoot.Reset()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    end)
end

local function inHistory(client, key, winner)
    local store = client.env.KART_LootHistory
    for i = 1, #store do
        if store[i].id == key then return store[i].winner == winner end
    end
    return false
end

-- A clean council raid: the lead's own sheet, sent to everyone.
local function fresh()
    lines = {}
    KARTTEST.inGuildGroup = true
    KARTTEST.SetGroupIsRaid(true)
    KARTTEST.instance.instanceType = "raid"
    KARTTEST.encounterDrops, KARTTEST.lootRolls = {}, {}
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function()
            client.KART.LC.Reset()
            client.KART.LCLoot.Reset()
            client.KART.LCVote.Hide()
            client.KART.LCPanel.Hide()
            client.KART.LCTrade.Hide()
        end)
        client.env.KART_Settings.rcCouncilMembers = "Corvin"
        client.env.KART_Settings.lcAutoPass = true
    end
    local lead
    for _, client in ipairs(sim.clients) do if client.member.leader then lead = client end end
    RaidSim.As(lead, function()
        T.eq(lead.KART.LC.PublishSheet({ council = true }), true, "the lead sends the sheet")
    end)
    settle(6)
end

local ok, err = xpcall(function()
    local bramor, corvin, alric, sinja = by.Bramor, by.Corvin, by.Alric, by.Sinja
    local function item(id, name, class, sub, loc)
        return KARTTEST.AddItem({ id = id, name = name, classID = class, subclassID = sub,
            bind = 1, equipLoc = loc, quality = 4, ilvl = 200 }).link
    end
    local helm = item(HELM, "Helm", 4, 1, "INVTYPE_HEAD")
    local ring = item(RING, "Ring", 4, 0, "INVTYPE_FINGER")
    local mount = item(MOUNT, "Mount", 15, 5, "")
    KARTTEST.bagTradeTime = { [helm] = 3600, [ring] = 3600 }

    -- ===== Two bosses, the second dies during the first session ==========================
    fresh()
    local heard = {}
    alric.KART.LCWindows.Listen("probe", {
        OnOpen = function() heard[#heard + 1] = "open" end,
        OnEnd = function() heard[#heard + 1] = "end" end,
    })
    local one = kill(3301, { helm, mount })
    KARTTEST.rolls[901] = { link = helm, canNeed = true, canGreed = true }
    everyone("START_LOOT_ROLL", 901, 0, nil)
    settle(3)
    onEveryClient(one, "boss 1")
    for _, client in ipairs(sim.clients) do
        local kind
        for _, roll in ipairs(KARTTEST.lootRolls) do if roll.by == client.unit then kind = roll.rollType end end
        T.eq(kind, client == bramor and LOOT_ROLL_TYPE_NEED or LOOT_ROLL_TYPE_PASS, client.name .. " rolls")
    end
    won(3301, 1, BRAMOR)
    KARTTEST.bags = { [0] = { helm } }
    settle()
    local keyOne = decide(alric, corvin, HELM)
    T.eq(corvin.KART.LCSession.Held(state(corvin), keyOne).playerGUID, BRAMOR, "the raid knows who holds it")

    local two = kill(3302, { ring })
    settle(3)
    T.eq(said("Bramor", "Der nächste Kill öffnet sich"), 1, "the lead hears that boss 2 waits")
    onEveryClient(one, "boss 2 dies during session 1")
    won(3302, 1, BRAMOR)
    KARTTEST.bags = { [0] = { helm, ring } }
    settle()

    RaidSim.ClearLog(sim)
    T.eq(endClick(bramor), true, "the lead ends session 1")
    T.eq(wire(), "CL_ENDED " .. one .. ", CL_OPENED " .. two, "the end leaves before the next open")
    onEveryClient(two, "boss 2")
    T.eq(table.concat(heard, ","), "open,end,open", "the windows leave session 1 before they show session 2")
    alric.KART.LCWindows.Listen("probe", {})
    for _, client in ipairs(sim.clients) do
        T.eq(client.KART.LC.State(one).closed, true, "session 1 is closed on " .. client.name)
    end
    local keyTwo = decide(sinja, corvin, RING)
    T.eq(corvin.KART.LCSession.Held(state(corvin), keyTwo).playerGUID, BRAMOR, "and who holds the second")

    local three = kill(3321, { helm })
    settle(3)
    T.eq(said("Bramor", "Der nächste Kill öffnet sich"), 2, "a new wait is told again")

    T.eq(rowStatus(bramor, keyOne), "ready", "boss 1 still waits for its trade")
    T.eq(rowStatus(bramor, keyTwo), "ready", "boss 2 waits for its trade")
    trade(bramor, alric)
    T.eq(rowStatus(bramor, keyOne), "handed", "boss 1 is handed over")
    KARTTEST.bags = { [0] = { ring } }
    trade(bramor, sinja)
    T.eq(rowStatus(bramor, keyTwo), "handed", "boss 2 is handed over")
    T.eq(endClick(bramor), true, "the lead ends session 2")
    onEveryClient(three, "boss 3")
    endAnyway(bramor)
    settle()
    onEveryClient(nil, "after boss 3")
    for _, client in ipairs(sim.clients) do
        T.eq(inHistory(client, keyOne, "Alric"), true, "boss 1 is in the history of " .. client.name)
        T.eq(inHistory(client, keyTwo, "Sinja"), true, "boss 2 is in the history of " .. client.name)
    end

    -- ===== The chat lock around a kill ==================================================
    fresh()
    local locked = true
    C_ChatInfo.InChatMessagingLockdown = function() return locked end
    local held = kill(3303, { helm })
    settle(3)
    T.is_nil(current(bramor), "nothing opens under the lock")
    T.eq(waiting(bramor), 1, "the kill waits")
    settle(25)
    local armed = #KARTTEST.timers
    everyone("GROUP_ROSTER_UPDATE")
    settle(1.2)
    everyone("PARTY_LEADER_CHANGED")
    settle(1.2)
    T.eq(#KARTTEST.timers, armed, "every way to the lock shares one retry")
    T.is_nil(current(bramor), "a long lock keeps it waiting")
    locked = false
    settle(3)
    onEveryClient(held, "a lock that ends without an event")
    -- The lead ends session 1 during the next pull.
    local after = kill(3304, { ring })
    settle(3)
    locked = true
    RaidSim.ClearLog(sim)
    endAnyway(bramor)
    settle(5)
    T.eq(current(alric), held, "the end waits out the next pull")
    T.is_nil(current(bramor), "and the next kill with it")
    locked = false
    settle(3)
    T.eq(wire(), "CL_ENDED " .. held .. ", CL_OPENED " .. after, "the held end still leaves first")
    onEveryClient(after, "the end of the pull, without an event")

    -- The lead reloads before the lock ends.
    fresh()
    locked = true
    local relocked = kill(3344, { helm })
    settle(3)
    reload(bramor)
    settle(30)
    T.is_nil(current(alric), "still locked after the reload")
    T.eq(#KARTTEST.timers, armed, "with one retry again")
    locked = false
    settle(10)
    onEveryClient(relocked, "the kill outlives a reload under the lock")

    -- The council goes off and on while the retry waits.
    fresh()
    locked = true
    local switched = kill(3345, { helm })
    settle(2)
    bramor.env.KART_Settings.kartCouncilActive = false
    settle(3)
    bramor.env.KART_Settings.kartCouncilActive = true
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    locked = false
    settle(3)
    T.eq(current(bramor), switched, "the retry is not lost with the switch")

    -- An open and its own end in one burst leave the vote window closed.
    fresh()
    kill(3305, { helm })
    settle(2)
    T.truthy(current(bramor), "it opened just now")
    RaidSim.As(alric, function()
        T.eq(alric.KART.LCVote.IsShown() and true or false, false, "and no window is up yet")
    end)
    endAnyway(bramor)
    settle()
    onEveryClient(nil, "opened and ended at once")

    -- Two kills while the game still shows no list for either.
    fresh()
    local early = kill(3323, {})
    settle()
    local late = kill(3324, {})
    onEveryClient(nil, "two kills without a list yet")
    KARTTEST.encounterDrops[3323] = { { lootListID = 1, itemHyperlink = helm } }
    KARTTEST.encounterDrops[3324] = { { lootListID = 1, itemHyperlink = ring } }
    settle(9)
    onEveryClient(early, "the first of two quick kills")
    T.eq(waiting(bramor), 1, "the second one waits")
    decide(alric, corvin, HELM)
    endClick(bramor)
    onEveryClient(late, "the second of two quick kills")

    -- ===== A list that is still growing ================================================
    local function rows(...)
        local out = {}
        for i = 1, select("#", ...) do
            out[i] = { lootListID = i, itemHyperlink = (select(i, ...)) }
        end
        return out
    end
    local function drops() return #(state(bramor) and state(bramor).log[1].drops or {}) end

    fresh()
    local slow = kill(3340, { mount })
    settle(1)
    KARTTEST.encounterDrops[3340] = rows(mount, helm)
    settle(3)
    KARTTEST.encounterDrops[3340] = rows(mount, helm, ring)
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3340)
    settle(1)
    onEveryClient(nil, "the list grew since the last read")
    settle(8)
    onEveryClient(slow, "the list stands still")
    T.eq(drops(), 2, "with everything that dropped")
    won(3340, 3, BRAMOR)
    settle()
    T.truthy(bramor.KART.LCSession.Held(state(bramor), dropKey(bramor, RING)), "a winner still arrives later")

    -- A list that never stands still opens at the last read with what is there.
    fresh()
    local restless = kill(3341, {})
    local grown = {}
    for i = 1, 26 do
        grown[i] = { lootListID = i, itemHyperlink = i % 6 == 0 and helm or mount }
        KARTTEST.encounterDrops[3341] = grown
        settle(1)
    end
    T.eq(current(bramor), restless, "the last read opens it")
    T.eq(drops(), 4, "with the rows of that read")

    -- The boss again on another difficulty: the list is the earlier kill's at first.
    fresh()
    local function started(at)
        for _, row in ipairs(KARTTEST.encounterDrops[3342]) do row.startTime = at end
    end
    kill(3342, { helm, mount })
    settle(3)
    endAnyway(bramor)
    settle()
    started(5)
    everyone("ENCOUNTER_START", 3342, "Boss", 16, 20)
    local again_ = kill(3342, { helm, mount })
    started(5)
    settle(6)
    T.is_nil(current(bramor), "the earlier kill's list opens nothing")
    KARTTEST.encounterDrops[3342] = { { lootListID = 3, itemHyperlink = helm }, { lootListID = 4, itemHyperlink = ring } }
    settle(8)
    onEveryClient(again_, "the new list")
    T.eq(drops(), 2, "with the new drops")
    endAnyway(bramor)
    settle()
    -- Old rows beside new ones, and an id that is used again.
    KARTTEST.encounterDrops[3342] = {
        { lootListID = 3, itemHyperlink = helm, startTime = 10 },
        { lootListID = 4, itemHyperlink = ring, startTime = 10 },
        { lootListID = 5, itemHyperlink = ring, startTime = 10 },
    }
    everyone("ENCOUNTER_START", 3342, "Boss", 16, 20)
    kill(3342, {})
    KARTTEST.encounterDrops[3342] = {
        { lootListID = 3, itemHyperlink = helm, startTime = 10 },
        { lootListID = 4, itemHyperlink = helm, startTime = 10 },
        { lootListID = 5, itemHyperlink = ring, startTime = 99 },
        { lootListID = 6, itemHyperlink = helm, startTime = 99 },
    }
    settle(8)
    T.eq(drops(), 3, "only the row that is the same in every field stays out")
    T.is_nil((function()
        for _, drop in ipairs(state(bramor).log[1].drops) do
            if drop.lootListID == 3 then return true end
        end
    end)(), "and that is the old one")
    -- A row that cannot be told apart counts as new: no id, no start, a start of 0, a secret start.
    local SECRET_START = 777001
    KARTTEST.secretValues[SECRET_START] = true
    for i, blank in ipairs({ { startTime = 5 }, { lootListID = 1 }, { lootListID = 1, startTime = 0 },
        { lootListID = 1, startTime = SECRET_START } }) do
        fresh()
        local enc = 3352 + i
        blank.itemHyperlink = helm
        KARTTEST.encounterDrops[enc] = { blank }
        everyone("ENCOUNTER_START", enc, "Boss", 16, 20)
        local blind = kill(enc, {})
        KARTTEST.encounterDrops[enc] = { blank }
        settle(6)
        T.eq(current(bramor), blind, "a list without a readable identity still opens, case " .. i)
    end
    KARTTEST.secretValues[SECRET_START] = nil

    -- ===== Kills that open nothing ======================================================
    fresh()
    kill(3306, { helm }, 0)
    settle(3)
    onEveryClient(nil, "a wipe")
    kill(3307, { mount })
    settle(30)
    onEveryClient(nil, "a kill without council loot")

    KARTTEST.SetGroupIsRaid(false)
    kill(3308, { helm })
    KARTTEST.SetUnit("party1", bramor.member)
    T.eq(rolls(helm), 0, "in a five-man nobody rolls for the raid leader")
    KARTTEST.SetUnit("party1", nil)
    T.eq(rollTimers(), 0, "a five-man kill's rolls arm no reread")
    settle()
    KARTTEST.SetGroupIsRaid(true)
    everyone("GROUP_ROSTER_UPDATE")
    settle(30)
    onEveryClient(nil, "a five-man kill")
    T.eq(waiting(bramor), 0, "a five-man kill does not wait either")

    kill(3310, { mount })
    settle(3)
    KARTTEST.inGuildGroup = false
    kill(3309, { helm })
    -- The same boss again: the game still sends history for it.
    kill(3310, { helm })
    T.eq(rolls(helm), 0, "outside the guild nobody rolls for the raid leader")
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3310)
    settle(30)
    T.eq(rollTimers(), 0, "nor do the rolls of a skipped kill")
    KARTTEST.inGuildGroup = true
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3309)
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3310)
    settle(30)
    onEveryClient(nil, "a kill outside the guild")
    T.eq(waiting(bramor), 0, "a kill outside the guild does not wait either")
    T.eq(said("Bramor", "Keine Council-Session für diesen Kill"), 2, "the lead hears why for each kill")
    T.eq(said("Alric", "No council session"), 0, "and nobody else hears about it")

    -- The guild answer comes from the server and can lag behind the kill.
    for _, gap in ipairs({ 1, 20 }) do
        fresh()
        KARTTEST.inGuildGroup = false
        local lagged = kill(3330, { helm })
        settle(gap)
        KARTTEST.inGuildGroup = true
        settle(8)
        onEveryClient(lagged, "the guild answer comes " .. gap .. " s after the kill")
        T.eq(said("Bramor", "Keine Council-Session"), 0, "and nothing is reported skipped")
    end
    -- A yes from the next group is not an answer for that kill.
    fresh()
    KARTTEST.inGuildGroup = false
    kill(3360, { helm })
    settle(5)
    KARTTEST.inGuildGroup = true
    KARTTEST.instance.instanceType = "none"
    everyone("GROUP_ROSTER_UPDATE")
    settle(30)
    onEveryClient(nil, "a foreign kill after leaving for the guild raid")
    T.eq(waiting(bramor), 0, "and it does not wait")
    -- And a yes at the kill is enough, whatever the next answer is.
    fresh()
    local list = { { lootListID = 1, itemHyperlink = helm } }
    kill(3332, {})
    KARTTEST.inGuildGroup = false
    KARTTEST.encounterDrops[3332] = list
    settle(30)
    T.eq(waiting(bramor), 1, "a kill of the guild raid stays")
    KARTTEST.inGuildGroup = true
    kill(3351, {})
    settle(30)
    T.eq(said("Bramor", "Keine Council-Session"), 0, "and is not reported skipped, nor one without a list")

    -- Two quick kills, the first one's list comes last. A late event of the second
    -- must not queue it again once its session is over.
    fresh()
    local listLast = kill(3361, {})
    settle(1)
    local quick = kill(3362, { ring })
    settle(3)
    T.eq(current(bramor), quick, "the kill with a list opens first")
    endAnyway(bramor)
    KARTTEST.encounterDrops[3361] = list
    settle(8)
    T.eq(current(bramor), listLast, "then the slow one")
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3362)
    won(3362, 1, BRAMOR)
    settle(8)
    T.eq(waiting(bramor), 0, "a kill that had its session is not queued again")

    -- The same boss outside the guild while the raid's session is still open: the
    -- game's list belongs to the later kill, by event and by timer.
    fresh()
    local ours = kill(3331, { helm })
    settle(3)
    local ourKey = dropKey(bramor, HELM)
    KARTTEST.inGuildGroup = false
    kill(3331, { helm })
    settle(1)
    won(3331, 1, alric.guid)
    settle(25)
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3331)
    won(3331, 1, alric.guid)
    settle(2)
    T.eq(current(bramor), ours, "the raid's session is still open")
    T.is_nil(bramor.KART.LCSession.Held(state(bramor), ourKey), "a skipped kill names no holder in it")
    -- The boss again in the guild raid: its own winner counts again.
    KARTTEST.inGuildGroup = true
    local fresher = kill(3331, { ring })
    settle(5)
    endAnyway(bramor)
    settle(3)
    won(3331, 1, BRAMOR)
    settle()
    T.eq(current(bramor), fresher, "the next kill of that boss opens")
    T.truthy(bramor.KART.LCSession.Held(state(bramor), dropKey(bramor, RING)), "and hears its winner")
    -- Killed while someone else leads, then the lead comes back.
    fresh()
    kill(3331, { helm })
    settle(3)
    RaidSim.Promote(sim, "Merrit")
    kill(3331, { helm })
    RaidSim.Promote(sim, "Bramor")
    won(3331, 1, alric.guid)
    settle(25)
    T.is_nil(bramor.KART.LCSession.Held(state(bramor), dropKey(bramor, HELM)),
        "a kill under another lead names no holder either")

    -- Killed twice by the guild raid: the first session's own rereads stop.
    fresh()
    kill(3331, { helm })
    settle(3)
    kill(3331, { helm })
    KARTTEST.encounterDrops[3331][1].winner = { playerGUID = alric.guid }
    -- Another boss in between does not bring the old session back to this list.
    kill(3356, { ring })
    settle(25)
    won(3331, 1, alric.guid)
    settle()
    T.is_nil(bramor.KART.LCSession.Held(state(bramor), dropKey(bramor, HELM)),
        "the second kill's winner is not the first one's")
    -- A guild raid outside an instance collects nothing.
    fresh()
    KARTTEST.instance.instanceType = "none"
    kill(3350, { helm })
    settle(30)
    onEveryClient(nil, "a kill outside an instance")
    T.eq(waiting(bramor), 0, "and it does not wait")

    -- ===== A kill that waits, and the group changes =====================================
    fresh()
    kill(3311, { helm })
    settle(3)
    local second = kill(3312, { ring })
    settle(3)
    KARTTEST.inGuildGroup = false
    decide(alric, corvin, HELM)
    endClick(bramor)
    T.is_nil(current(bramor), "inside a foreign raid the waiting kill stays closed")
    T.eq(said("Bramor", "Ein Kill wartet auf seine Council-Session: diese Gruppe"), 1, "the lead hears why")
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    T.eq(said("Bramor", "Ein Kill wartet"), 1, "a retry does not repeat it")
    KARTTEST.SetGroupIsRaid(false)
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    T.is_nil(current(bramor), "nor does it open in a five-man")
    T.eq(said("Bramor", "Ein Kill wartet"), 2, "another reason is told")
    KARTTEST.SetGroupIsRaid(true)
    KARTTEST.instance.instanceType = "none"
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    onEveryClient(second, "the raid is back together outside")

    -- The guild answer turns while the kill waits, and nothing else changes.
    fresh()
    kill(3346, { helm })
    settle(3)
    local guildAgain = kill(3347, { ring })
    settle(3)
    KARTTEST.inGuildGroup = false
    endAnyway(bramor)
    settle(2)
    T.is_nil(current(bramor), "the guild answer is a no when the kill may open")
    KARTTEST.inGuildGroup = true
    everyone("GUILD_PARTY_STATE_UPDATED", true)
    settle(2)
    onEveryClient(guildAgain, "the guild answer is back")

    -- ===== The writer leaves ============================================================
    fresh()
    local orphan = kill(3313, { helm })
    settle(3)
    won(3313, 1, BRAMOR)
    KARTTEST.bags = { [0] = { helm } }
    local owed = decide(alric, corvin, HELM)
    T.eq(handPen("Corvin"), true, "the pen goes to the officer")
    T.eq(state(alric).writer, corvin.guid, "the officer writes")
    local behind = kill(3314, { ring })
    settle(3)
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    onEveryClient(orphan, "an officer who is here keeps the pen")
    T.eq(said("Bramor", "Lead: Corvin"), 1, "the lead hears whose session it is")
    KARTTEST.guidBlackout[corvin.unit] = true
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    KARTTEST.guidBlackout[corvin.unit] = nil
    onEveryClient(orphan, "an officer on a loading screen keeps the pen")
    RaidSim.Leave(sim, "Corvin")
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    onEveryClient(behind, "the officer left")
    T.eq(rowStatus(bramor, owed), "ready", "the old session's trade row survives")
    click(bramor, function(K) return K.LCPanel.PenButton() end)
    T.truthy(KARTTEST.MenuEntry("Alric"), "the pen menu offers who is here")
    T.is_nil(KARTTEST.MenuEntry("Corvin"), "and not who left")
    T.eq(state(bramor).raid[corvin.guid], true, "who was at that kill")
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LCPanel.Hand(corvin.guid), false, "a menu left open cannot hand it to him")
    end)
    -- He comes back and ends the session he still has. The raid is past it.
    RaidSim.Join(sim, corvin)
    endClick(corvin)
    T.eq(alric.KART.LC.State(orphan).closed, true, "his end arrives")
    RaidSim.As(alric, function()
        T.eq(alric.KART.LCVote.IsShown(), true, "the end of an older session leaves the vote window open")
    end)

    -- An officer's end opens the kill that waits on the lead's client.
    fresh()
    kill(3315, { helm })
    settle(3)
    local next_ = kill(3316, { ring })
    settle(3)
    decide(alric, corvin, HELM)
    handPen("Corvin")
    T.eq(endClick(corvin), true, "the officer ends the session")
    onEveryClient(next_, "an officer's end")

    -- ===== The raid lead changes while a kill waits =====================================
    fresh()
    kill(3317, { helm })
    settle(3)
    local kept = kill(3318, { ring })
    settle(3)
    decide(alric, corvin, HELM)
    RaidSim.Promote(sim, "Merrit")
    T.eq(endClick(bramor), true, "the old lead ends his session")
    T.is_nil(current(alric), "the old lead cannot open the next one")
    T.eq(said("Bramor", "der Raidlead ist Merrit. Der Kill öffnet sich"), 1, "he hears why")
    T.eq(said("Bramor", "nicht aufgegangen"), 0, "and does not even try")

    -- A solo test in between neither opens the kill nor says a word about it.
    KARTTEST.solo[bramor.unit] = true
    local before = #lines
    RaidSim.As(bramor, function()
        bramor.KART.LCTest.Command("test")
        T.eq(bramor.KART.LCTest.Active(), true, "the solo test runs")
        bramor.KART.LCPanel.Show()
        KARTTEST.Click(bramor.KART.LCPanel.PenButton())
        T.eq(KARTTEST.ClickMenu("KartRaider01"), true, "the test's raiders stay in the pen menu")
        T.eq(state(bramor).writer ~= bramor.guid, true, "and one of them can take the pen")
        bramor.KART.LCTest.Command("stop")
        bramor.KART.LCTest.Command("test")
        bramor.KART.LCPanel.Show()
        local beforeEnd = #lines
        KARTTEST.Click(bramor.KART.LCPanel.EndButton())
        KARTTEST.AcceptPopup("KART_LC_END_CONFIRM")
        T.eq(state(bramor).closed, true, "the end button ends the test's session")
        T.eq(#lines - beforeEnd, 0, "and says nothing about the kill")
        bramor.KART.LCTest.Command("stop")
    end)
    KARTTEST.solo[bramor.unit] = nil
    T.eq(waiting(bramor), 1, "the kill still waits after the solo test")
    for i = before + 1, #lines do
        T.is_nil(lines[i].text:find("Kill wartet", 1, true), "the test says nothing about the kill")
    end

    RaidSim.Promote(sim, "Bramor")
    everyone("PARTY_LEADER_CHANGED")
    settle(2)
    onEveryClient(kept, "the lead is back")

    -- ===== The open itself fails =======================================================
    fresh()
    local broadcast = bramor.KART.LC.Broadcast
    bramor.KART.LC.Broadcast = function() return false, "sheet" end
    local again = kill(3322, { helm })
    settle(3)
    bramor.KART.LC.Broadcast = broadcast
    T.eq(said("Bramor", "nicht aufgegangen (sheet)"), 1, "a failed open is told")
    lines = {}
    KARTTEST.guidBlackout[bramor.unit] = true
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    KARTTEST.guidBlackout[bramor.unit] = nil
    T.eq(#lines, 0, "a roster without a readable leader says nothing")
    T.eq(waiting(bramor), 1, "and keeps the kill")
    everyone("GROUP_ROSTER_UPDATE")
    settle(2)
    onEveryClient(again, "the next roster event")

    -- A name goes into the chat line as text, never as a code.
    fresh()
    local comms = bramor.KART.LC
    local personName, leaderName = comms.PersonName, comms.LeaderName
    comms.PersonName = function() return "Cor|cffvin" end
    comms.LeaderName = function() return "Mer|cffrit" end
    kill(3348, { helm })
    settle(3)
    kill(3349, { ring })
    settle(3)
    T.eq(said("Bramor", "Lead: Cor||cffvin"), 1, "the writer's name is escaped")
    RaidSim.Promote(sim, "Merrit")
    endAnyway(bramor)
    settle()
    T.eq(said("Bramor", "Raidlead ist Mer||cffrit."), 1, "the leader's name is escaped")
    RaidSim.Promote(sim, "Bramor")
    comms.PersonName, comms.LeaderName = personName, leaderName

    -- ===== A reload of the lead =========================================================
    fresh()
    local open = kill(3319, { helm })
    settle(3)
    local stored = kill(3320, { ring })
    settle(3)
    reload(bramor)
    settle(4)
    T.eq(current(bramor), open, "the open session is back and still in front")
    T.eq(waiting(bramor), 1, "the kill still waits")
    RaidSim.Promote(sim, "Merrit")
    RaidSim.As(bramor, function()
        bramor.KART.LCWindows.Open()
        KARTTEST.Click(bramor.KART.LCPanel.EndButton())
        KARTTEST.AcceptPopup("KART_LC_END_CONFIRM")
    end)
    settle()
    RaidSim.Promote(sim, "Bramor")
    reload(bramor)
    T.is_nil(current(bramor), "the load itself opens nothing, the roster may be missing")
    -- ChatThrottleLib sends slowly for five seconds after a loading screen.
    settle(10)
    onEveryClient(stored, "the reload opens the kill that waited")
    won(3320, 1, BRAMOR)
    settle()
    T.truthy(bramor.KART.LCSession.Held(state(bramor), dropKey(bramor, RING)), "and it hears its winner")
end, debug.traceback)
restore()
T.eq(ok, true, ok and "opening" or err)
