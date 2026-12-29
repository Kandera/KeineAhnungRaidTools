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
    "LootCouncilComms.lua", "LootCouncilRelevance.lua", "LootCouncilLoot.lua",
    "LootCouncilBags.lua", "LootCouncilVote.lua",
    "LootCouncilTier.lua", "LootCouncilPanel.lua", "LootCouncilTest.lua", "LootHistoryRC.lua",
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
    cursorLink = _G.C_Container.GetContainerItemLink(bag, slot)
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
    KARTTEST.tradePartnerUnit, KARTTEST.bagsOf = saved.partner, nil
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
    for i = 1, #links do rows[i] = { lootListKey = i, itemHyperlink = links[i] } end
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
-- item is an item id, or the drop key when an item dropped more than once.
local function decide(raider, council, item)
    local key = type(item) == "string" and item or dropKey(council, item)
    for i = 1, 6 do
        -- Two variants of one item share a card.
        local mine = false
        RaidSim.As(raider, function()
            local card = raider.KART.LCVote.Cards(state(raider))[i]
            for _, k in ipairs(card and card.keys or {}) do mine = mine or k == key end
        end)
        if mine then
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

-- byHand is a link the lead puts in himself. Returns what lay in the trade.
local function trade(lead, partner, byHand)
    KARTTEST.tradePartnerUnit = partner.unit
    tradeFrame.shown = true
    RaidSim.As(lead, function() KARTTEST.FireEvent("TRADE_SHOW") end)
    settle()
    if byHand then
        filled[#filled + 1] = byHand
        RaidSim.As(lead, function() KARTTEST.FireEvent("TRADE_PLAYER_ITEM_CHANGED", #filled) end)
    end
    local given = filled
    RaidSim.As(lead, function()
        KARTTEST.FireEvent("TRADE_ACCEPT_UPDATE", 1, 1)
        KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
        KARTTEST.FireEvent("TRADE_CLOSED")
    end)
    filled, tradeFrame.shown = {}, false
    settle()
    return given
end

-- What lies in one client's bags. The game tells only him.
local function carries(client, ...)
    KARTTEST.bagsOf = KARTTEST.bagsOf or {}
    KARTTEST.bagsOf[client.guid] = { [0] = { ... } }
    RaidSim.As(client, function() KARTTEST.FireEvent("BAG_UPDATE_DELAYED") end)
    settle(2)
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
    T.eq(#KARTTEST.lootRolls, 0, "no roll inside the event, Blizzard's frame comes first")
    settle(0.05)
    return #KARTTEST.lootRolls
end

-- The rolls of a kill nobody collects arm no reread of an earlier kill's list.
local function rollTimers()
    local before = #KARTTEST.timers
    RaidSim.As(by.Bramor, function() KARTTEST.FireEvent("START_LOOT_ROLL", 903, 60000, nil) end)
    settle(0.05)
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

-- ===== From the loot list to the right hands =============================================
-- The link of the loot list and the link in the bags differ in uniqueID, linkLevel and
-- specialization. bonus is the variant.
local function variant(link, bonus, inBag)
    link = link:gsub(":14:8:11946,", ":14:8:" .. bonus .. ",")
    if inBag then link = link:gsub("::80:268:", ":" .. inBag .. ":81:270:") end
    return link
end

-- What the history and the export say about an award, and which windows a reload and a
-- finished trade leave.
local function AfterAward(ring, helm)
    local bramor, corvin, sinja, merrit = by.Bramor, by.Corvin, by.Sinja, by.Merrit
    local function shown(client, module)
        local out
        RaidSim.As(client, function() out = client.KART[module].IsShown() and true or false end)
        return out
    end
    local function row(client, key)
        for _, entry in ipairs(client.env.KART_LootHistory) do if entry.id == key then return entry end end
    end
    local function away(client)
        reload(client)
        RaidSim.As(client, function()
            for _, module in ipairs({ "LCVote", "LCPanel", "LCTrade" }) do client.KART[module].Hide() end
        end)
        settle(5)
    end
    KARTTEST.bagTradeTime = { [ring] = 3600, [helm] = 3600 }
    fresh()
    KARTTEST.bagsOf = {}
    kill(3450, { ring, helm })
    settle(3)
    won(3450, 1, BRAMOR)
    won(3450, 2, BRAMOR)
    settle(2)

    away(merrit)
    T.eq(shown(merrit, "LCVote"), true, "a reload with an open answer brings the vote window back")
    T.eq(shown(merrit, "LCPanel"), false, "but no council window to a raider")
    T.eq(shown(merrit, "LCTrade"), false, "and no trade window without an award")
    away(corvin)
    T.eq(shown(corvin, "LCPanel"), true, "the council gets its window back")

    local ringKey = decide(sinja, corvin, RING)
    local helmKey = decide(sinja, corvin, HELM)
    for _, client in ipairs({ bramor, sinja, corvin }) do
        local entry = row(client, ringKey)
        T.eq(entry.boss, "Boss", "the row names the boss on " .. client.name)
        T.eq(entry.difficultyID, 16, "and the difficulty")
        T.eq(entry.instance, KARTTEST.instance.name, "and the raid")
        T.truthy(entry.class, "and the winner's class")
        T.truthy(entry.owner:find("^Bramor%-"), "and who held the item, with the realm")
        T.eq(entry.votes, 1, "and the council's votes")
    end

    away(corvin)
    T.eq(shown(corvin, "LCPanel"), false, "nothing is left for the council, so its window stays away")
    carries(bramor, ring, helm)
    away(bramor)
    T.eq(shown(bramor, "LCPanel"), true, "the lead still has to end the session")
    T.eq(shown(bramor, "LCTrade"), true, "the lead still has something to hand over after a reload")
    T.eq(shown(sinja, "LCTrade"), true, "the winner is told where the items are")

    -- Sinja's own client sees the trade end. First only the ring arrives.
    local function receive(...)
        KARTTEST.tradePartnerUnit = bramor.unit
        tradeFrame.shown = true
        RaidSim.As(sinja, function() KARTTEST.FireEvent("TRADE_SHOW") end)
        RaidSim.As(sinja, function()
            KARTTEST.FireEvent("TRADE_ACCEPT_UPDATE", 1, 1)
            KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
            KARTTEST.FireEvent("TRADE_CLOSED")
        end)
        tradeFrame.shown = false
        carries(sinja, ...)
        settle(5)
    end
    receive(ring)
    T.eq(shown(sinja, "LCTrade"), true, "one of two items came, the winner's window stays")
    receive(ring, helm)
    T.eq(shown(sinja, "LCTrade"), false, "everything came, the winner's window closes by itself")
    away(sinja)
    T.eq(shown(sinja, "LCTrade"), false, "and a reload does not bring it back")
    T.eq(shown(sinja, "LCVote"), false, "nor the vote window once everything is answered")

    -- The winner leaves. The full name was stored with the award.
    local name = row(bramor, helmKey).player
    T.truthy(name:find("^Sinja%-"), "the stored name has the realm")
    KARTTEST.guidBlackout = KARTTEST.guidBlackout or {}
    KARTTEST.guidBlackout[sinja.unit] = true
    RaidSim.As(bramor, function()
        for _, entry in ipairs(bramor.KART.LH.VisibleRows()) do
            if entry.id == helmKey then T.eq(entry.player, name, "the export keeps the name of a raider who left") end
        end
    end)
    KARTTEST.guidBlackout[sinja.unit] = nil
end

-- One winner, two copies of an item, two trades. And a window whose only row went away.
local function TwoCopies(ring, helm)
    local bramor, corvin, sinja, alric = by.Bramor, by.Corvin, by.Sinja, by.Alric
    local function shown(client)
        local out
        RaidSim.As(client, function() out = client.KART.LCTrade.IsShown() and true or false end)
        return out
    end
    local function handOver(...)
        KARTTEST.tradePartnerUnit = bramor.unit
        tradeFrame.shown = true
        RaidSim.As(sinja, function() KARTTEST.FireEvent("TRADE_SHOW") end)
        RaidSim.As(sinja, function()
            KARTTEST.FireEvent("TRADE_ACCEPT_UPDATE", 1, 1)
            KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
            KARTTEST.FireEvent("TRADE_CLOSED")
        end)
        tradeFrame.shown = false
        carries(sinja, ...)
        settle(8)
    end
    KARTTEST.bagTradeTime = { [ring] = 3600, [helm] = 3600 }
    fresh()
    KARTTEST.bagsOf = {}
    kill(3460, { ring, ring })
    settle(3)
    won(3460, 1, BRAMOR)
    won(3460, 2, BRAMOR)
    settle(2)
    local keys = {}
    for key in pairs(state(corvin).drops) do keys[#keys + 1] = key end
    T.eq(#keys, 2, "two copies are two drops")
    for i = 1, 2 do decide(sinja, corvin, keys[i]) end
    T.eq(shown(sinja), true, "the winner waits for two copies")
    handOver(ring)
    T.eq(shown(sinja), true, "the first copy does not count for the second one")
    handOver(ring)
    T.eq(shown(sinja), true, "nor does a later trade that brings something else")
    carries(sinja)
    handOver(ring)
    T.eq(shown(sinja), false, "the second copy counts, also with the first one already worn")

    fresh()
    KARTTEST.bagsOf = {}
    kill(3461, { helm })
    settle(3)
    won(3461, 1, BRAMOR)
    settle(2)
    decide(alric, corvin, HELM)
    T.eq(shown(alric), true, "the winner's window is open")
    RaidSim.As(corvin, function()
        KARTTEST.Click(corvin.KART.LCPanel.CandidateRow(alric.guid), "RightButton")
        T.eq(KARTTEST.ClickMenu(corvin.KART.L.LC_MENU_TAKE), true, "the award is taken back")
    end)
    settle(5)
    T.eq(shown(alric), false, "a window without any row closes by itself")

    -- The next boss's list starts at the top.
    local scroll = alric.KART.LCVote.Window().scroll
    scroll:SetVerticalScroll(50)
    RaidSim.As(alric, function() alric.KART.LCVote.Refresh() end)
    T.eq(scroll._lcTopFor, current(alric), "the loot window remembers whose list it scrolled")
    endAnyway(bramor)
    settle()
    kill(3462, { ring })
    settle(3)
    scroll:SetVerticalScroll(50)
    scroll._lcTopFor = "the session before"
    RaidSim.As(alric, function() alric.KART.LCVote.Refresh() end)
    T.eq(scroll:GetVerticalScroll(), 0, "another session starts at the top")
end

local function HandOver(ring, helm)
    local bramor, corvin, alric, sinja, merrit = by.Bramor, by.Corvin, by.Alric, by.Sinja, by.Merrit
    local function held(client, key) return client.KART.LCSession.Held(state(client), key) end
    local function holder(client, key) local h = held(client, key) return h and h.playerGUID end
    local function award(client, key) return client.KART.LCSession.Award(state(client), key) end
    local function keyOf(link)
        for key, drop in pairs(state(bramor).drops) do if drop.link == link then return key end end
    end
    local function menu(key, person, label)
        click(corvin, function(K) return K.LCPanel.DropButton(key) end)
        RaidSim.As(corvin, function()
            KARTTEST.Click(corvin.KART.LCPanel.CandidateRow(person.guid), "RightButton")
            T.eq(KARTTEST.ClickMenu(label), true, "the menu entry " .. label)
        end)
        settle()
    end
    local function spot(key)
        local bag, slot
        RaidSim.As(bramor, function()
            bramor.KART.LCTrade.RowStatus(key)
            bag, slot = bramor.KART.LCTrade.Spot(key)
        end)
        return bag and bag * 100 + slot
    end
    local plain, heroic = variant(ring, 1), variant(ring, 2)
    local plainBag, heroicBag, oldBag = variant(ring, 1, 5001), variant(ring, 2, 5002), variant(ring, 1, 4000)
    KARTTEST.bagTradeTime = { [plainBag] = 3600, [heroicBag] = 3600, [oldBag] = "bound",
        [variant(ring, 3, 5003)] = 3600, [helm] = 3600 }

    -- ===== Two variants, an old bound copy, a wrong trade and a correction
    fresh()
    KARTTEST.bagsOf = {}
    carries(bramor, oldBag)
    kill(3401, { plain, heroic })
    settle(3)
    local a, b = keyOf(plain), keyOf(heroic)
    won(3401, 1, BRAMOR)
    won(3401, 2, BRAMOR)
    settle(2)
    T.is_nil(held(alric, a).deadline, "the old bound copy gives no trade time")
    decide(sinja, corvin, a)
    carries(bramor, heroicBag)
    T.eq(rowStatus(bramor, a), "missing", "a missing copy does not take the variant of another drop")
    T.is_nil(held(alric, a).deadline, "nor its trade time")
    trade(bramor, sinja, heroicBag)
    T.eq(rowStatus(bramor, a), "missing", "and that variant does not tick it off")
    decide(alric, corvin, b)
    carries(bramor)
    trade(bramor, alric, helm)
    carries(bramor, heroicBag)
    T.eq(rowStatus(bramor, a), "missing", "one bag copy serves one row")
    T.eq(rowStatus(bramor, b), "ready", "and the row it belongs to is ready, whatever else he was handed")
    carries(bramor, oldBag, plainBag, heroicBag)
    for _, client in ipairs(sim.clients) do
        T.eq(held(client, a).deadline and held(client, a).deadline > GetServerTime() + 3500, true,
            client.name .. " knows the trade time")
    end
    T.eq(rowStatus(bramor, a), "ready", "the tradable copy counts, not the old one")
    T.eq(spot(a), 2, "it is the second slot")
    T.eq(spot(b), 3, "and the other variant the third")
    T.eq(trade(bramor, alric)[1], heroicBag, "his trade gets his variant")
    carries(bramor, oldBag, plainBag)
    T.eq(rowStatus(bramor, b), "handed", "a link with another uniqueID still ticks off the row")
    T.eq(rowStatus(bramor, a), "ready", "and only his")

    trade(bramor, corvin, plainBag)
    carries(bramor)
    settle(5)
    T.eq(rowStatus(bramor, a), "missing", "a trade with someone else does not tick off the winner")
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LCTrade.OpenCount(), 1, "his row stays open")
        T.eq(bramor.KART.LCTrade.IsShown(), true, "and so does the window")
    end)
    menu(a, corvin, "Correct to Corvin")
    T.eq(rowStatus(bramor, a), "handed", "a correction to the one who has it is handed over")
    menu(a, sinja, "Correct to Sinja")
    T.eq(rowStatus(bramor, a), "missing", "a correction after the trade is open again")
    menu(a, sinja, "Take the award back")
    T.is_nil(rowStatus(bramor, a), "a withdrawn award has no row")
    decide(sinja, corvin, a)
    carries(bramor, plainBag)
    T.eq(rowStatus(bramor, a), "ready", "the ring is back in the lead's bags")
    reload(bramor)
    settle(10)
    T.eq(rowStatus(bramor, a), "ready", "a reload does not tick it off")
    T.eq(rowStatus(bramor, b), "handed", "and keeps what was handed over")
    T.eq(trade(bramor, sinja)[1], plainBag, "the new winner gets it")
    carries(bramor)
    T.eq(rowStatus(bramor, a), "handed", "now it is with the winner")
    T.eq(inHistory(alric, a, "Sinja"), true, "the history names the last winner")
    T.eq(inHistory(alric, b, "Alric"), true, "and the other one")
    endClick(bramor)

    -- Only a variant that no drop has: the loot link may differ in a way nobody measured.
    fresh()
    carries(bramor)
    kill(3402, { plain })
    settle(3)
    carries(bramor, oldBag, variant(ring, 3, 5003))
    local odd = decide(alric, corvin, RING)
    T.is_nil(held(alric, odd), "alone it does not name a holder")
    won(3402, 1, BRAMOR)
    settle(2)
    T.truthy(held(alric, odd).deadline, "it still tells its trade time")
    T.eq(trade(bramor, sinja, variant(ring, 3, 5003))[1] ~= nil, true, "a stranger to that drop")
    T.eq(rowStatus(bramor, odd), "ready", "does not tick it off")
    T.eq(trade(bramor, alric)[1], variant(ring, 3, 5003), "it is handed over")
    carries(bramor)
    T.eq(rowStatus(bramor, odd), "handed", "and ticked off")
    -- Its award moves to the next session. The one there is another kill's.
    menu(odd, corvin, "Correct to Corvin")
    kill(3403, { heroic })
    settle(3)
    endClick(bramor)
    settle(3)
    T.eq(rowStatus(bramor, odd), "missing", "the corrected award is carried as open")
    -- A carried row and one of the session, for one person, and a wrong trade before.
    local later = decide(corvin, corvin, RING)
    trade(bramor, sinja, plainBag)
    T.eq(rowStatus(bramor, odd), "missing", "a wrong trade does not tick off a carried row")
    won(3403, 1, BRAMOR)
    carries(bramor, plainBag)
    trade(bramor, corvin)
    T.eq(rowStatus(bramor, odd), "handed", "the carried row is handed over")
    carries(bramor)
    T.eq(rowStatus(bramor, later), "missing", "and the session's row is not ticked off with it")

    -- ===== The pen, and then the lead, change before the roll ends
    fresh()
    carries(bramor)
    kill(3404, { plain, heroic })
    settle(3)
    a, b = keyOf(plain), keyOf(heroic)
    T.eq(handPen("Corvin"), true, "the pen goes to the officer")
    local readers = {}
    local getSorted = C_LootHistory.GetSortedDropsForEncounter
    C_LootHistory.GetSortedDropsForEncounter = function(...)
        readers[RaidSim.active.name] = true
        return getSorted(...)
    end
    RaidSim.ClearLog(sim)
    KARTTEST.encounterDrops[3404][1].winner = { playerGUID = BRAMOR }
    everyone("LOOT_HISTORY_UPDATE_ENCOUNTER", 3404)
    settle()
    local sent = RaidSim.Sent(sim, "CL_HELD")
    T.eq(#sent == 1 and sent[1].from, "Corvin", "only the one with the pen writes the hold")
    T.eq(state(bramor).logNo, state(corvin).logNo, "and the lead's log is the same as his")
    T.eq(holder(bramor, a), BRAMOR, "with the same holder")
    C_LootHistory.GetSortedDropsForEncounter = getSorted
    T.eq(holder(alric, a), BRAMOR, "the officer's client reads the roll")
    T.eq(readers.Corvin, true, "he reads the list")
    T.is_nil(readers.Alric, "and a raider does not")
    RaidSim.Promote(sim, "Merrit")
    everyone("PARTY_LEADER_CHANGED")
    won(3404, 2, BRAMOR)
    settle()
    T.eq(holder(merrit, b), BRAMOR, "and the next one after a lead change")
    carries(bramor, plainBag, heroicBag)
    T.truthy(held(alric, a).deadline, "the old lead reports the trade time to the officer")
    decide(alric, corvin, b)
    T.eq(award(alric, b).holderGUID, BRAMOR, "the award names who has it, not the new lead")
    T.eq(rowStatus(bramor, b), "ready", "so the old lead can trade it")
    RaidSim.As(merrit, function()
        T.eq(#merrit.KART.LCTrade.Shown().notHeld + #merrit.KART.LCTrade.Shown().trade, 0,
            "and the new lead owes nothing")
    end)
    RaidSim.Promote(sim, "Bramor")

    -- The old lead keeps the pen and reads on.
    fresh()
    carries(bramor)
    kill(3405, { plain })
    settle(3)
    RaidSim.Promote(sim, "Merrit")
    won(3405, 1, BRAMOR)
    settle()
    T.eq(holder(alric, dropKey(alric, RING)), BRAMOR, "a roll that ends after the lead change is read")
    RaidSim.Promote(sim, "Bramor")

    -- The roll ends unseen while the pen is handed on. The next writer reads once.
    fresh()
    kill(3406, { plain })
    settle(3)
    KARTTEST.encounterDrops[3406][1].winner = { playerGUID = BRAMOR }
    handPen("Corvin")
    T.eq(holder(alric, dropKey(alric, RING)), BRAMOR, "the new writer reads the list")

    -- A waiting kill whose roll ended while someone else led.
    fresh()
    kill(3407, { helm })
    settle(3)
    kill(3408, { plain })
    settle(3)
    RaidSim.Promote(sim, "Merrit")
    won(3408, 1, BRAMOR)
    settle(25)
    RaidSim.Promote(sim, "Bramor")
    endAnyway(bramor)
    settle(2)
    T.eq(holder(alric, dropKey(alric, RING)), BRAMOR, "the open reads what the queue missed")

    -- The same boss died again: its list says nothing about the open session.
    fresh()
    kill(3409, { plain })
    settle(3)
    settle(30)
    kill(3409, { plain })
    won(3409, 1, sinja.guid)
    settle(30)
    T.is_nil(holder(alric, dropKey(alric, RING)), "the later kill's winner is not this one's")

    -- ===== Nobody reads the roll result. The bags know.
    fresh()
    carries(bramor)
    kill(3410, { plain, heroic })
    settle(3)
    a, b = keyOf(plain), keyOf(heroic)
    reload(bramor)
    KARTTEST.encounterDrops[3410] = nil
    settle(25)
    T.is_nil(held(alric, a), "after a reload the list is gone")
    carries(bramor, oldBag, variant(ring, 3, 5003))
    T.is_nil(held(alric, a), "neither the old copy nor another variant is this drop")
    carries(sinja, plainBag)
    T.is_nil(held(alric, a), "a raider's bags are not asked")
    RaidSim.ClearLog(sim)
    carries(bramor, plainBag, heroicBag)
    T.eq(holder(alric, a), BRAMOR, "the lead's bags name the holder")
    T.eq(holder(alric, b), BRAMOR, "of both")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 2, "one message per drop")
    T.eq(#RaidSim.Sent(sim, "CL_REPORT"), 0, "the writer does not report to himself")
    carries(bramor, plainBag, heroicBag, oldBag)
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 2, "and none again")

    -- The copies are there before the session opens, and the chat is locked.
    fresh()
    carries(bramor)
    kill(3411, { plain })
    settle(3)
    local locked = true
    C_ChatInfo.InChatMessagingLockdown = function() return locked end
    RaidSim.ClearLog(sim)
    carries(bramor, plainBag)
    settle(20)
    T.is_nil(held(bramor, dropKey(bramor, RING)), "nothing is reported under the chat lock")
    T.eq(#RaidSim.Sent(sim, "CL_"), 0, "or sent")
    locked = false
    everyone("ENCOUNTER_END", 9999, "Trash", 16, 20, 0)
    settle(2)
    T.eq(holder(alric, dropKey(alric, RING)), BRAMOR, "the end of the lock reports it")
    T.truthy(held(alric, dropKey(alric, RING)).deadline, "with its trade time")
    -- The same with the pen at an officer.
    fresh()
    carries(bramor)
    kill(3416, { plain })
    settle(3)
    handPen("Corvin")
    locked = true
    RaidSim.ClearLog(sim)
    carries(bramor, plainBag)
    settle(20)
    T.eq(#RaidSim.Sent(sim, "CL_"), 0, "the lead sends the officer nothing under the chat lock")
    locked = false
    everyone("ENCOUNTER_END", 9999, "Trash", 16, 20, 0)
    settle(2)
    T.eq(#RaidSim.Sent(sim, "CL_REPORT"), 1, "but once after it")
    T.truthy(held(alric, dropKey(alric, RING)).deadline, "and the raid knows the trade time")
    endAnyway(corvin)
    kill(3412, { heroic })
    carries(bramor, plainBag, heroicBag)
    settle(3)
    T.eq(holder(alric, dropKey(alric, RING)), BRAMOR, "a copy from before the open is reported at the open")

    -- The items came during a reload, so no bag event follows it.
    fresh()
    carries(bramor)
    kill(3415, { plain })
    settle(3)
    handPen("Corvin")
    KARTTEST.encounterDrops[3415] = nil
    KARTTEST.bagsOf[bramor.guid] = { [0] = { plainBag } }
    reload(bramor)
    settle(15)
    T.eq(holder(alric, dropKey(alric, RING)), BRAMOR, "the reload reads the bags once")

    -- An officer has the pen. An unbound copy has no trade time to wait for.
    fresh()
    carries(bramor)
    kill(3413, { plain, helm, heroic })
    settle(3)
    handPen("Corvin")
    won(3413, 2, sinja.guid)
    settle()
    RaidSim.ClearLog(sim)
    local free = variant(ring, 2, 5004)
    KARTTEST.bagBound = { [0] = { [3] = false } }
    carries(bramor, plainBag, helm, free)
    carries(bramor, plainBag, helm, free)
    T.eq(holder(alric, keyOf(plain)), BRAMOR, "a report reaches the officer")
    T.eq(holder(alric, keyOf(heroic)), BRAMOR, "an unbound copy counts as tradable")
    T.eq(holder(alric, keyOf(helm)), sinja.guid, "the winner of the roll stays the holder")
    T.eq(#RaidSim.Sent(sim, "CL_REPORT"), 2, "one message for each of the lead's drops")
    KARTTEST.bagBound = nil
    carries(bramor, plainBag)
    RaidSim.ClearLog(sim)
    reload(bramor)
    settle(15)
    T.eq(#RaidSim.Sent(sim, "CL_REPORT"), 0, "what the log knows is not sent again after a reload")

    -- Two equal drops and one copy: the roll list has to say which one it is.
    fresh()
    carries(bramor)
    kill(3414, { plain, plain })
    settle(3)
    carries(bramor, plainBag)
    local st = state(alric)
    for key in pairs(st.drops) do T.is_nil(held(alric, key), "one copy of two equal drops is no answer") end
    carries(bramor, plainBag, plainBag)
    for key in pairs(st.drops) do T.eq(holder(alric, key), BRAMOR, "both copies are") end

    -- One of the two is known to be his, so his one copy is that one. The other roll still runs.
    fresh()
    carries(bramor)
    kill(3417, { plain, plain })
    settle(3)
    won(3417, 1, BRAMOR)
    settle(2)
    local first, second
    for key in pairs(state(alric).drops) do
        if held(alric, key) then first = key else second = key end
    end
    carries(bramor, plainBag)
    T.is_nil(held(alric, second), "the copy of a drop he holds is not the other drop")
    -- That copy went to its winner. The next one in the bags is the other drop.
    RaidSim.As(bramor, function() state(bramor).tradeHanded = { [first] = sinja.guid } end)
    carries(bramor)
    carries(bramor, plainBag)
    T.eq(holder(alric, second), BRAMOR, "after the first is handed over, a copy is the second")

    fresh()
    carries(bramor)
    kill(3418, { plain, plain })
    settle(3)
    won(3418, 1, BRAMOR)
    carries(bramor, plainBag)
    won(3418, 2, sinja.guid)
    settle(2)
    local holders = {}
    for key in pairs(state(alric).drops) do holders[holder(alric, key) or "none"] = true end
    T.deep_eq(holders, { [BRAMOR] = true, [sinja.guid] = true }, "each roll names its own holder")
    KARTTEST.bagsOf = nil
end

-- Two equal drops keep their own winners when the list is sorted anew.
local function ListKeys(ring)
    local bramor, sinja = by.Bramor, by.Sinja
    -- The rows of both reads, and whose the first copy is after the second.
    local function firstHolder(enc, old, new)
        fresh()
        kill(enc, { ring, ring })
        KARTTEST.encounterDrops[enc] = old
        settle(3)
        KARTTEST.encounterDrops[enc] = new
        everyone("LOOT_HISTORY_UPDATE_DROP", enc, 7)
        settle()
        local st, out = state(bramor), {}
        for _, drop in pairs(st.drops) do
            local hold = bramor.KART.LCSession.Held(st, drop.key)
            out[drop.copy] = hold and hold.playerGUID or "none"
        end
        return out
    end
    local function row(field, id, guid)
        return { itemHyperlink = ring, [field] = id, winner = guid and { playerGUID = guid } }
    end
    for i, field in ipairs({ "lootListKey", "lootListID" }) do
        T.deep_eq(firstHolder(3430 + i, { row(field, 7), row(field, 8) },
            { row(field, 8, sinja.guid), row(field, 7, BRAMOR) }),
            { BRAMOR, sinja.guid }, field .. " names the copy")
    end
    T.deep_eq(firstHolder(3433, { row("lootListKey", 7), row("lootListKey", 7) },
        { row("lootListKey", 7, BRAMOR), row("lootListKey", 7, sinja.guid) }),
        { BRAMOR, sinja.guid }, "two copies with one key are told apart by their order")
end

-- Blizzard says no to a raid with too many guests. Half of it from the guild is enough.
local function HalfGuild(helm)
    local bramor = by.Bramor
    local function guildmates(n)
        for i, client in ipairs(sim.clients) do client.member.guild = i <= n end
    end
    fresh()
    KARTTEST.inGuildGroup = false
    guildmates(3)
    local own = kill(3440, { helm })
    T.eq(rolls(helm), 5, "three of five from the guild: everyone rolls")
    for _, roll in ipairs(KARTTEST.lootRolls) do
        T.eq(roll.rollType, roll.by == bramor.unit and LOOT_ROLL_TYPE_NEED or LOOT_ROLL_TYPE_PASS,
            "the lead needs and the others pass, " .. roll.by)
    end
    settle(3)
    onEveryClient(own, "three of five from the guild")
    -- One more guest makes it three of six.
    local raid = KARTTEST.SnapshotRoster()
    raid.roster.raid6 = { name = "Gast", guid = "Player-1096-0BEEF006", class = "MAGE" }
    KARTTEST.RestoreRoster({ roster = raid.roster, isRaid = true, count = 6 })
    T.eq(rolls(helm), 5, "exactly half is enough")
    raid.roster.raid6 = nil
    KARTTEST.RestoreRoster(raid)

    fresh()
    KARTTEST.inGuildGroup = false
    guildmates(2)
    kill(3441, { helm })
    T.eq(rolls(helm), 0, "two of five: nobody rolls for the lead")
    settle(30)
    onEveryClient(nil, "two of five from the guild")
    T.eq(said("Bramor", "Keine Council-Session"), 1, "and the lead hears why")

    -- The yes stays with the kill when guests come before the list is there.
    fresh()
    KARTTEST.inGuildGroup = false
    guildmates(3)
    local kept = kill(3442, {})
    guildmates(0)
    KARTTEST.encounterDrops[3442] = { { lootListKey = 1, itemHyperlink = helm } }
    settle(8)
    T.eq(#bramor.KART.LCLoot.Queue() + (current(bramor) == kept and 1 or 0), 1, "a yes stays with its kill")
    guildmates(0)
end

-- Six drops go to three raiders, are traded and end in the history.
local function DealOut(keys, links, tag)
    local bramor, corvin = by.Bramor, by.Corvin
    local receiver = {}
    local raiders = { by.Alric, by.Sinja, by.Merrit }
    for i, key in ipairs(keys) do
        receiver[key] = raiders[(i - 1) % 3 + 1]
        decide(receiver[key], corvin, key)
    end
    local left = { unpack(links) }
    for _, raider in ipairs(raiders) do
        local given = trade(bramor, raider)
        T.eq(#given, 2, tag .. ": two items go to " .. raider.name)
        for _, link in ipairs(given) do
            for i = #left, 1, -1 do
                if left[i] == link then table.remove(left, i) break end
            end
        end
        carries(bramor, unpack(left))
    end
    T.eq(#left, 0, tag .. ": nothing stays behind")
    for _, key in ipairs(keys) do
        T.eq(rowStatus(bramor, key), "handed", tag .. ": handed over")
    end
    T.eq(endClick(bramor), true, tag .. ": the lead ends it without a question")
    onEveryClient(nil, tag .. ", ended")
    for _, key in ipairs(keys) do
        T.eq(inHistory(corvin, key, receiver[key].name), true, tag .. ": in the history")
    end
end

-- The timing of real mythic kills: every roll starts in one second, 1 to 6 s after the
-- kill, up to six at once with two equal items, and the bags fill about 2 s later.
local function MythicKill(ring, helm)
    local bramor, corvin = by.Bramor, by.Corvin
    local function plate(id, slot)
        return KARTTEST.AddItem({ id = id, name = "Item " .. id, classID = 4, subclassID = 1, equipLoc = slot,
            bind = 1, quality = 4, ilvl = 200,
            link = "|cffa335ee|Hitem:" .. id .. "::::::::80:268::14:8:11946,11964|h[Item " .. id .. "]|h|r" }).link
    end
    local links = { helm, plate(249411, "INVTYPE_WAIST"), ring, plate(249412, "INVTYPE_WRIST"), ring,
        plate(249413, "INVTYPE_FEET") }
    KARTTEST.bagTradeTime = {}
    for _, link in ipairs(links) do KARTTEST.bagTradeTime[link] = 7200 end

    for _, delay in ipairs({ 1, 6 }) do
        local enc = 3490 + delay
        local tag = "rolls " .. delay .. " s after the kill"
        fresh()
        carries(bramor)
        KARTTEST.encounterDrops[enc] = {}
        local id = "e" .. enc .. "t" .. GetServerTime()
        everyone("ENCOUNTER_END", enc, "Boss", 16, 20, 1)
        settle(delay)
        for i, link in ipairs(links) do
            KARTTEST.encounterDrops[enc][i] = { lootListKey = i, itemHyperlink = link }
            KARTTEST.rolls[910 + i] = { link = link, canNeed = true, canGreed = true }
            everyone("START_LOOT_ROLL", 910 + i, 60000, i)
        end
        settle(1)
        local need, pass = 0, 0
        for _, roll in ipairs(KARTTEST.lootRolls) do
            if roll.rollType == LOOT_ROLL_TYPE_PASS then pass = pass + 1
            elseif roll.by == bramor.unit then need = need + 1 end
        end
        T.eq(need, 6, tag .. ": the lead rolls on all six")
        T.eq(pass, 24, tag .. ": everyone else passes on all six")
        for i = 1, 6 do won(enc, i, BRAMOR) end
        settle(2)
        carries(bramor, unpack(links))
        settle(3)
        onEveryClient(id, tag)
        -- The game lets one message a second through: twelve for six holders and their times.
        settle(12)

        local keys = {}
        for key, drop in pairs(state(corvin).drops) do
            keys[#keys + 1] = key
            local hold = corvin.KART.LCSession.Held(state(corvin), key)
            T.eq(hold and hold.playerGUID, BRAMOR, tag .. ": the lead holds " .. drop.link)
            T.eq(hold and type(hold.deadline), "number", tag .. ": with its trade time")
        end
        T.eq(#keys, 6, tag .. ": six drops")
        table.sort(keys)
        -- What follows no longer depends on the kill's timing, so one run is enough.
        if delay == 6 then DealOut(keys, links, tag) end
    end
    KARTTEST.bagsOf = nil
end

-- /kart loot: the session for whatever has none, from the raid leader's bags.
local function BagLoot(ring, helm, mount)
    local bramor, corvin, alric, sinja = by.Bramor, by.Corvin, by.Alric, by.Sinja
    local boe = KARTTEST.AddItem({ id = 249404, name = "Boe", classID = 4, subclassID = 1, bind = 2,
        equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200 }).link
    local ringTwo, old = variant(ring, 2), variant(ring, 4)
    KARTTEST.bagTradeTime = { [ring] = 3600, [ringTwo] = 3600, [helm] = 3600, [mount] = 3600,
        [boe] = 3600, [old] = "bound" }
    local function loot(client)
        RaidSim.As(client, function() client.env.SlashCmdList.KART("loot") end)
        settle()
    end
    local function window(client)
        local w = client.KART.LCBags.Window()
        return w and w:IsShown() and w or nil
    end
    local function listed()
        local out = {}
        for i = 1, 20 do
            local row = bramor.KART.LCBags.Row(i)
            if row and row:IsShown() then out[i] = row.icon.link end
        end
        return out
    end
    local function openIt() return click(bramor, function(K) return K.LCBags.Window().openBtn end) end

    fresh()
    carries(bramor)
    loot(bramor)
    T.eq(said("Bramor", "Kein handelbares Council-Item"), 1, "empty bags are one line")
    T.is_nil(window(bramor), "and no window")
    carries(bramor, mount, ring, old, boe, ringTwo, helm, ring)
    loot(alric)
    T.eq(said("Alric", "/kart loot is for the raid leader"), 1, "a raider is refused")

    -- Neither the guild nor the instance matters: he asks for it himself.
    KARTTEST.inGuildGroup = false
    loot(bramor)
    T.truthy(window(bramor), "the window shows")
    T.deep_eq(listed(), { ring, ringTwo, helm, ring },
        "no mount, nothing bound, nothing that is not council loot")
    click(bramor, function(K) return K.LCBags.Row(2) end)
    click(bramor, function(K) return K.LCBags.Row(3) end)
    click(bramor, function(K) return K.LCBags.Row(3) end)
    T.is_nil(current(bramor), "nothing is open before the button")
    local atOnce
    RaidSim.As(bramor, function()
        KARTTEST.Click(bramor.KART.LCBags.Window().openBtn)
        local st = bramor.KART.LC.State()
        atOnce = st and bramor.KART.LCSession.Held(st, next(st.drops))
    end)
    settle()
    T.eq(atOnce and atOnce.playerGUID, BRAMOR, "the lead is the holder from the start")
    T.is_nil(window(bramor), "closes the window")
    settle(2)
    local id = "e0t" .. state(bramor).killedAt
    onEveryClient(id, "/kart loot")
    local st = state(alric)
    local copies = 0
    for key, drop in pairs(st.drops) do
        copies = copies + 1
        T.truthy(drop.link ~= ringTwo, "the deselected item stays out")
        local hold = alric.KART.LCSession.Held(st, key)
        T.eq(hold and hold.playerGUID, BRAMOR, "the raid knows who holds it")
        T.eq(hold and type(hold.deadline), "number", "and its trade time")
        T.truthy(alric.KART.LCSession.Lots(st)[key][alric.guid], "and it has its numbers")
    end
    T.eq(copies, 3, "two equal rings and a helm")

    loot(bramor)
    T.is_nil(window(bramor), "an open session refuses the next")
    T.eq(said("Bramor", "Eine Council-Session ist noch offen"), 1, "with one line")

    -- One ring is awarded, traded later. The rest gets its next chance.
    local key = decide(sinja, corvin, RING)
    decide(alric, corvin, HELM)
    trade(bramor, alric)
    carries(bramor, ring, ringTwo, ring, helm)
    endAnyway(bramor)
    settle()
    loot(bramor)
    T.deep_eq(listed(), { ringTwo, ring, helm },
        "what waits for its trade is left out, a copy of a handed item is not")
    -- The kill's own session is still on its way.
    RaidSim.As(bramor, function() bramor.KART.LCBags.Window():Hide() end)
    KARTTEST.inGuildGroup = true
    local soon = kill(3451, { helm })
    loot(bramor)
    T.is_nil(window(bramor), "right after a kill the command waits for its session")
    T.eq(said("Bramor", "öffnet sich gleich von selbst"), 1, "and says so")
    settle(3)
    T.eq(current(bramor), soon, "which opens by itself")
    endAnyway(bramor)
    settle()
    loot(bramor)
    T.truthy(window(bramor), "after it the command works again")
    -- A kill comes in between.
    local boss = kill(3450, { helm })
    settle(3)
    openIt()
    T.eq(current(bramor), boss, "a session that opened meanwhile stays")
    T.eq(said("Bramor", "Eine Council-Session ist noch offen"), 2, "and the lead hears why")
    endAnyway(bramor)
    settle()
    T.eq(rowStatus(bramor, key), "ready", "the first ring still waits")
    loot(bramor)
    T.deep_eq(listed(), { ringTwo, ring, helm }, "and is left out after the next session too")

    local locked = true
    C_ChatInfo.InChatMessagingLockdown = function() return locked end
    openIt()
    T.is_nil(current(bramor), "nothing opens under the chat lock")
    T.eq(said("Bramor", "Der Chat ist durch den Kampf gesperrt"), 1, "with one line")
    locked = false
    settle(5)
    T.is_nil(current(bramor), "and nothing opens later by itself")

    loot(bramor)
    local broadcast = bramor.KART.LC.Broadcast
    bramor.KART.LC.Broadcast = function() return false, "sheet" end
    openIt()
    bramor.KART.LC.Broadcast = broadcast
    T.eq(said("Bramor", "Die Session ist nicht aufgegangen (sheet)"), 1, "a failed open is told")

    loot(bramor)
    for i = 1, 3 do click(bramor, function(K) return K.LCBags.Row(i) end) end
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LCBags.Window().openBtn:IsEnabled(), false, "with nothing chosen there is nothing to open")
        bramor.KART.LCBags.Window():Hide()
    end)
    bramor.env.KART_Settings.kartCouncilActive = false
    loot(bramor)
    T.eq(said("Bramor", "Das Council ist aus"), 1, "with the council off it says so")
    bramor.env.KART_Settings.kartCouncilActive = true
    KARTTEST.SetGroupIsRaid(false)
    loot(bramor)
    T.eq(said("Bramor", "/kart loot ist für den Raidlead"), 1, "and outside a raid")
    KARTTEST.SetGroupIsRaid(true)
    KARTTEST.bagsOf = nil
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
    KARTTEST.encounterDrops[3323] = { { lootListKey = 1, itemHyperlink = helm } }
    KARTTEST.encounterDrops[3324] = { { lootListKey = 1, itemHyperlink = ring } }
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
            out[i] = { lootListKey = i, itemHyperlink = (select(i, ...)) }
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
        grown[i] = { lootListKey = i, itemHyperlink = i % 6 == 0 and helm or mount }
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
    KARTTEST.encounterDrops[3342] = { { lootListKey = 3, itemHyperlink = helm }, { lootListKey = 4, itemHyperlink = ring } }
    settle(8)
    onEveryClient(again_, "the new list")
    T.eq(drops(), 2, "with the new drops")
    endAnyway(bramor)
    settle()
    -- Old rows beside new ones, and an id that is used again.
    KARTTEST.encounterDrops[3342] = {
        { lootListKey = 3, itemHyperlink = helm, startTime = 10 },
        { lootListKey = 4, itemHyperlink = ring, startTime = 10 },
        { lootListKey = 5, itemHyperlink = ring, startTime = 10 },
    }
    everyone("ENCOUNTER_START", 3342, "Boss", 16, 20)
    kill(3342, {})
    KARTTEST.encounterDrops[3342] = {
        { lootListKey = 3, itemHyperlink = helm, startTime = 10 },
        { lootListKey = 4, itemHyperlink = helm, startTime = 10 },
        { lootListKey = 5, itemHyperlink = ring, startTime = 99 },
        { lootListKey = 6, itemHyperlink = helm, startTime = 99 },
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
    for i, blank in ipairs({ { startTime = 5 }, { lootListKey = 1 }, { lootListKey = 1, startTime = 0 },
        { lootListKey = 1, startTime = SECRET_START } }) do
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
    local list = { { lootListKey = 1, itemHyperlink = helm } }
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
    RaidSim.ClearLog(sim)
    RaidSim.As(bramor, function()
        bramor.KART.LCTest.Command("test")
        T.eq(bramor.KART.LCTest.Active(), true, "the solo test runs")
        settle(2)
        for key in pairs(state(bramor).drops) do
            T.eq(bramor.KART.LCSession.Held(state(bramor), key).deadline, GetServerTime() - 2 + 14400,
                "its copies keep the test's time, the bags are not read")
        end
        T.eq(#RaidSim.Sent(sim, "CL_"), 0, "its copies are not sent")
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
    settle(12)
    onEveryClient(stored, "the reload opens the kill that waited")
    won(3320, 1, BRAMOR)
    settle()
    T.truthy(bramor.KART.LCSession.Held(state(bramor), dropKey(bramor, RING)), "and it hears its winner")

    AfterAward(ring, helm)
    TwoCopies(ring, helm)
    HandOver(ring, helm)
    ListKeys(ring)
    HalfGuild(helm)
    BagLoot(ring, helm, mount)
    MythicKill(ring, helm)
end, debug.traceback)
restore()
T.eq(ok, true, ok and "opening" or err)
