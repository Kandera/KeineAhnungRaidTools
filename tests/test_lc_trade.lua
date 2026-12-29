-- LC6d trade window. Groups, auto-insert, and the three-second close.
-- Geometry lives in tests/test_lc_geometry.lua.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"
local ENC, AT, ITEM = 3204, 5000, 249301
local LINK = "|cff0070dd|Hitem:249301::::::::80:250::11:1:1:::::|h[Plate]|h|r"

-- tests/test_lc_loot.lua used to nil this stub and leave every later secret
-- check false. The harness function has to still be here.
T.eq(type(_G.issecretvalue), "function", "the loot file put issecretvalue back")

local sim, bramor, merrit = F.NewRaid({
    "LootCouncilSession.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilComms.lua",
    "LootCouncilLoot.lua",
})
local sinja = sim.byName.Sinja

local saved = {
    info = _G.GetTradePlayerItemInfo,
    click = _G.ClickTradeButton,
    clear = _G.ClearCursor,
    cursor = _G.CursorHasItem,
    frame = _G.TradeFrame,
    name = _G.TradeFrameRecipientNameText,
    err = _G.ERR_TRADE_COMPLETE,
    link = _G.GetTradePlayerItemLink,
    pickup = _G.C_Container.PickupContainerItem,
    bags = KARTTEST.bags,
    times = KARTTEST.bagTradeTime,
    combat = KARTTEST.inCombat,
    partner = KARTTEST.tradePartnerUnit,
    range = KARTTEST.inRange,
}

local filled, picks, clicks, clears, cursor = {}, {}, {}, 0, false
local cursorLink
local tradeFrame

local function resetTrade()
    filled, picks, clicks, clears, cursor, cursorLink = {}, {}, {}, 0, false, nil
    tradeFrame.shown = false
    KARTTEST.tradePartnerUnit = nil
    KARTTEST.tradeSlotLag = nil
    KARTTEST.inCombat = false
    KARTTEST.bags = {}
    KARTTEST.bagTradeTime = {}
    KARTTEST.bagBound = nil
    _G.TradeFrameRecipientNameText = nil
end

local function install()
    tradeFrame = { shown = false }
    function tradeFrame:IsShown() return self.shown end
    _G.TradeFrame = tradeFrame
    _G.ERR_TRADE_COMPLETE = "Trade complete."
    _G.GetTradePlayerItemInfo = function(slot)
        if filled[slot] then return "Item" end
        return nil
    end
    _G.GetTradePlayerItemLink = function(slot)
        local value = filled[slot]
        if type(value) == "string" then return value end
        if value then return LINK end
        return nil
    end
    _G.ClickTradeButton = function(slot)
        clicks[#clicks + 1] = slot
        if KARTTEST.tradeSlotLag then return end
        if cursor then
            filled[slot] = cursorLink or LINK
            cursor = false
            -- AdvanceTime restores the client but not the frame owner, so the
            -- slot event would miss the trade listener that client registered.
            local owner = KARTTEST.frameOwner
            if RaidSim.active then KARTTEST.frameOwner = RaidSim.active.name end
            KARTTEST.FireEvent("TRADE_PLAYER_ITEM_CHANGED", slot)
            KARTTEST.frameOwner = owner
        end
    end
    _G.CursorHasItem = function() return cursor end
    _G.ClearCursor = function()
        clears = clears + 1
        cursor = false
    end
    _G.C_Container.PickupContainerItem = function(bag, slot)
        picks[#picks + 1] = { bag = bag, slot = slot }
        cursorLink = (KARTTEST.bags[bag] or {})[slot]
        cursor = true
    end
    KARTTEST.inRange = KARTTEST.inRange or {}
    KARTTEST.inRange.raid5 = true
end

local function restore()
    if sim then
        for _, client in ipairs(sim.clients) do
            RaidSim.As(client, function()
                if client.KART.LCTrade and client.KART.LCTrade.Hide then
                    client.KART.LCTrade.Hide()
                end
            end)
            if client.env.KART_Settings then
                client.env.KART_Settings.kartCouncilActive = false
                client.env.KART_Settings.lcTradeMin = nil
            end
            RaidSim.As(client, function()
                if client.KART.LC and client.KART.LC.SyncBound then
                    client.KART.LC.SyncBound()
                end
            end)
        end
    end
    _G.GetTradePlayerItemInfo = saved.info
    _G.ClickTradeButton = saved.click
    _G.ClearCursor = saved.clear
    _G.CursorHasItem = saved.cursor
    _G.TradeFrame = saved.frame
    _G.TradeFrameRecipientNameText = saved.name
    _G.ERR_TRADE_COMPLETE = saved.err
    _G.GetTradePlayerItemLink = saved.link
    _G.C_Container.PickupContainerItem = saved.pickup
    KARTTEST.tradeSlotLag = nil
    KARTTEST.bags = saved.bags or {}
    KARTTEST.bagTradeTime = saved.times or {}
    KARTTEST.bagBound = nil
    KARTTEST.inCombat = saved.combat
    KARTTEST.tradePartnerUnit = saved.partner
    KARTTEST.inRange = saved.range or {}
end

install()

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
    end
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

local function send(ev)
    RaidSim.As(merrit, function()
        local st = merrit.KART.LC.State()
        if ev.kind ~= "CL_OPENED" then
            ev.logNo = (st and st.logNo or 0) + 1
            ev.generation = st and st.generation or 1
            ev.sessionId = st and st.sessionId
        end
        local ok, why = merrit.KART.LC.Broadcast(ev)
        T.eq(ok, true, ev.kind .. " applies (" .. tostring(why) .. ")")
    end)
end

local function drops(n)
    local list = {}
    for i = 1, n do
        list[i] = { itemID = ITEM, copy = i, link = LINK }
    end
    return list
end

local function keyOf(copy)
    return bramor.KART.LCSession.DropKey(ITEM, copy, ENC, AT)
end

local function drain()
    if not KARTTEST.PumpComms then return end
    for _ = 1, 80 do
        KARTTEST.now = (KARTTEST.now or 0) + 0.1
        if KARTTEST.PumpComms(0.1) then return end
    end
end

local function openSession(id, n)
    refill()
    send({
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = id,
        encounter = ENC,
        killedAt = AT,
        drops = drops(n),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT,
        sheetHash = "1:" .. MERRIT,
    })
    for i = 1, n do
        send({
            kind = "CL_GIVEN",
            dropKey = keyOf(i),
            winnerGUID = SINJA,
            holderGUID = BRAMOR,
            awardedBy = MERRIT,
        })
        send({
            kind = "CL_HELD",
            dropKey = keyOf(i),
            playerGUID = BRAMOR,
            deadline = GetServerTime() + 4000,
        })
    end
    drain()
end

local function fillBags(n, state)
    local slots = {}
    for i = 1, n do slots[i] = LINK end
    KARTTEST.bags[0] = slots
    KARTTEST.bagTradeTime[LINK] = state or 3600
end

local function asBramor(fn)
    RaidSim.As(bramor, fn)
end

local function fire(event, a, b)
    asBramor(function() KARTTEST.FireEvent(event, a, b) end)
end

local function hideTrades()
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function() client.KART.LCTrade.Hide() end)
    end
end

local function tradeShown(client)
    local on = false
    RaidSim.As(client, function()
        on = client.KART.LCTrade.IsShown() and true or false
    end)
    return on
end

local function headerH()
    local frame = bramor.KART.LCTrade.Frame()
    local h = frame.title:GetStringHeight()
    return math.max(34, math.ceil(h) + 18)
end

local ok, err = xpcall(function()
    flag(true)
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the leader publishes the sheet")
    end)

    asBramor(function() bramor.KART.LCTrade.Show() end)
    local frame = bramor.KART.LCTrade.Frame()
    T.eq(frame:GetWidth(), 460, "an empty trade window is 460 wide")
    T.eq(frame:GetHeight(), 110, "an empty trade window keeps the 110 minimum")
    local where, rel, point, x, y = frame:GetPoint(1)
    T.eq(where, "TOPLEFT", "the trade window's own point is its top left")
    T.eq(point, "CENTER", "the trade window anchors on the parent center")
    T.eq(rel, _G.UIParent, "the trade window anchors to UIParent")
    T.eq(x, -658, "the trade window sits at x -658")
    T.eq(y, -116, "the trade window sits at y -116")
    T.eq(frame:IsMovable(), true, "the trade window moves")
    T.eq(frame:IsClampedToScreen(), true, "the trade window stays on screen")
    local listed = false
    for i = 1, #UISpecialFrames do
        if UISpecialFrames[i] == "KART_LCTrade" then listed = true end
    end
    T.eq(listed, true, "escape can close the trade window")
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    resetTrade()
    openSession("trade-one", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function()
        bramor.KART.LCTrade.Show()
        T.eq(bramor.KART.LCTrade.Cards(), 1, "one winner is one card")
        local row = bramor.KART.LCTrade.RowTexts()[1]
        T.eq(row and row.name, "Plate", "the row shows the item name")
        T.eq(row.status, bramor.KART.L.LC_TRADE_READY, "the row says it is ready")
        local btn = bramor.KART.LCTrade.TradeButton(1)
        T.eq(btn:IsEnabled(), true, "a ready card can start a trade")
        local n = #KARTTEST.initiatedTrades
        btn:Click()
        T.eq(#KARTTEST.initiatedTrades, n + 1, "the button asks that unit to trade")
        T.eq(KARTTEST.initiatedTrades[#KARTTEST.initiatedTrades], "raid5",
            "the button trades with the winner")
    end)
    local before = #picks
    fire("TRADE_SHOW")
    T.eq(#picks, before, "the bag walk waits for the stagger")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, before + 1, "one ready item is picked up")
    T.eq(#clicks, 1, "one ready item is clicked into the trade")
    T.eq(clicks[1], 1, "the first free trade slot is used")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "trading", "a placed item is in trade")
        local active = bramor.KART.LCTrade.Active()
        T.eq(active and active.partner, SINJA, "the insert names the winner")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), false,
            "an in-trade card disables the button until something is ready again")
    end)

    fire("TRADE_CLOSED")
    asBramor(function()
        T.is_nil(bramor.KART.LCTrade.Active(), "closing the trade drops the active insert")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "a close before the complete message is not a handoff")
    end)
    fire("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed",
            "the complete message after a close still hands the item over")
        T.eq(bramor.KART.LCTrade.OpenCount(), 0, "a handed item is no longer open")
        local btn = bramor.KART.LCTrade.TradeButton(1)
        T.eq(btn:IsEnabled(), false, "a handed card disables its button")
        T.eq(btn.tooltipText, bramor.KART.L.LC_TRADE_TIP_ALL, "the disabled button says so")
        local motioned
        btn.SetMotionScriptsWhileDisabled = function(_, on) motioned = on end
        bramor.KART.LCTrade.Refresh()
        T.eq(motioned, true, "a disabled trade button still receives its tooltip")
        T.eq(btn:GetParent().dot:IsShown(), false, "the range dot hides once nothing is ready")
        T.eq(bramor.KART.LCTrade.IsShown(), true, "the window stays up for the three seconds")
    end)
    KARTTEST.AdvanceTime(3)
    asBramor(function()
        T.eq(bramor.KART.LCTrade.IsShown(), false, "three seconds after the last handoff it closes")
    end)

    -- × leaves the bar while a handoff of this character is open.
    local function tradeIs(client)
        if not tradeShown(client) then return "closed" end
        return client.KART.LCTrade.Frame():GetHeight() <= headerH() + 0.5 and "bar" or "full"
    end
    local function closeTrade(client)
        RaidSim.As(client, function() client.KART.LCTrade.Frame().close:Click() end)
    end
    resetTrade()
    hideTrades()
    openSession("trade-x", 1)
    fillBags(1)
    T.eq(tradeIs(bramor), "full", "the award opens the holder's window full")
    T.eq(tradeIs(sinja), "full", "the award opens the winner's window full")
    T.eq(frame.close.tooltipText, bramor.KART.L.LC_TIP_MIN, "× says it minimizes")
    closeTrade(bramor)
    closeTrade(sinja)
    T.eq(tradeIs(bramor), "bar", "× leaves the bar while a handoff is open")
    T.eq(tradeIs(sinja), "bar", "× leaves the bar for a winner while the item is still to come")
    T.eq(sinja.KART.LCTrade.Frame().countBadge.text:GetText(),
        string.format(sinja.KART.L.LC_TRADE_OPEN, 1), "and the badge counts it")
    closeTrade(sinja)
    T.eq(tradeIs(sinja), "closed", "× on that bar closes it")
    T.eq(bramor.env.KART_Settings.lcTradeMin ~= true, true, "× does not save the trade minimize")
    T.eq(frame:GetWidth(), 260, "the bar that × left has the bar's width")
    T.eq(frame.minBtn.text:GetText(), "+", "the bar that × left offers to open")
    T.eq(frame.close.tooltipText, bramor.KART.L.BTN_CLOSE, "× on the bar says close")
    KARTTEST.AdvanceTime(1)
    T.eq(tradeIs(bramor), "bar", "the clock tick keeps the bar")
    asBramor(function() frame.minBtn:Click() end)
    T.eq(tradeIs(bramor), "full", "the plus opens the bar that × left")
    closeTrade(bramor)
    -- What /kart council calls. The panel file with the slash is not loaded here.
    asBramor(function() bramor.KART.LCTrade.Show() end)
    T.eq(tradeIs(bramor), "full", "an open request opens the bar that × left")
    closeTrade(bramor)
    send({ kind = "CL_ENDED" })
    drain()
    KARTTEST.AdvanceTime(0.3)
    T.eq(tradeIs(bramor), "bar", "the bar outlives the session while a handoff is open")
    closeTrade(bramor)
    T.eq(tradeIs(bramor), "closed", "× on the bar closes the trade window")
    asBramor(function() bramor.KART.LCTrade.Show() end)
    T.eq(tradeIs(bramor), "full", "the next open shows the trade window full")
    closeTrade(bramor)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    fire("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    KARTTEST.AdvanceTime(3)
    T.eq(tradeIs(bramor), "closed", "the last handoff takes the bar away")
    asBramor(function() bramor.KART.LCTrade.Show() end)
    closeTrade(bramor)
    T.eq(tradeIs(bramor), "closed", "× closes once everything is handed over")

    -- An award that reopens a window closed from the bar shows it full.
    resetTrade()
    openSession("trade-x-again", 1)
    closeTrade(bramor)
    closeTrade(bramor)
    T.eq(tradeIs(bramor), "closed", "the second × closes the window")
    send({ kind = "CL_CORRECTED", dropKey = keyOf(1), winnerGUID = ALRIC })
    drain()
    T.eq(tradeIs(bramor), "full", "the next award opens the window full")
    -- Taking the only award back leaves nothing to hand over.
    closeTrade(bramor)
    T.eq(tradeIs(bramor), "bar", "× leaves the bar again")
    send({ kind = "CL_TAKEN_BACK", dropKey = keyOf(1) })
    drain()
    KARTTEST.AdvanceTime(0.3)
    T.eq(tradeIs(bramor), "closed", "taking the last award back takes the bar away")

    resetTrade()
    openSession("trade-then-close", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    fire("UI_INFO_MESSAGE", "ERR_TRADE_COMPLETE", _G.ERR_TRADE_COMPLETE)
    fire("TRADE_CLOSED")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed",
            "a close after the complete message leaves the item handed")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    resetTrade()
    openSession("trade-cancel", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    fire("TRADE_SHOW")
    local picksAt = #picks
    fire("TRADE_REQUEST_CANCEL")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt + 1, "a request cancel is the popup and does not drop the insert")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "trading",
            "the insert still lands after a request cancel")
    end)

    resetTrade()
    openSession("trade-combat", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    KARTTEST.inCombat = true
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "combat does not pick up an item")
    KARTTEST.inCombat = false
    fire("TRADE_SHOW")
    fire("PLAYER_REGEN_DISABLED")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "losing regen aborts an insert that has not placed yet")

    resetTrade()
    openSession("trade-other", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid4"
    tradeFrame.shown = true
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "a partner who is not the winner does not take a bag slot")

    resetTrade()
    openSession("trade-name", 1)
    fillBags(1)
    _G.TradeFrameRecipientNameText = {
        GetText = function() return "Sinja-TarrenMill" end,
    }
    tradeFrame.shown = true
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt + 1, "the recipient name resolves when the npc guid is missing")
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    resetTrade()
    openSession("trade-test", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LC.State().test = true end)
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "a test session does not insert")
    asBramor(function() bramor.KART.LC.State().test = nil end)

    flag(false)
    T.eq(bramor.KART.LCTrade.Listening(), false, "the council switch off drops the trade events")
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "a trade while the council is off inserts nothing")
    flag(true)

    resetTrade()
    openSession("trade-two", 2)
    fillBags(2)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.4)
    T.eq(#clicks, 2, "two copies use two trade slots")
    T.eq(clicks[1] ~= clicks[2], true, "the two copies do not share a slot")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.Cards(), 1, "two drops for one winner are one card")
        local group = bramor.KART.LCTrade.Groups()[1]
        T.eq(group and group.count, 2, "the card counts both items")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "trading", "the first copy is in trade")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(2)), "trading", "the second copy is in trade")
        local row = bramor.KART.LCTrade.RowTexts()[1]
        T.eq(row and row.name, "Plate", "the row shows the item name")
        T.eq(row.status, bramor.KART.L.LC_TRADE_IN, "the row says it is in trade")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    resetTrade()
    openSession("trade-miss", 1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "a missing bag item is not picked up")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "missing", "no bag hit is missing")
        local btn = bramor.KART.LCTrade.TradeButton(1)
        T.eq(btn:IsEnabled(), false, "a missing card disables its button")
        T.eq(btn.tooltipText, bramor.KART.L.LC_TRADE_TIP_NONE,
            "the disabled button says nothing in the bags can be traded")
    end)

    resetTrade()
    openSession("trade-bound", 1)
    fillBags(1, "bound")
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    picksAt = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, picksAt, "a bound copy is not picked up")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "bound", "a copy with no trade line is bound")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), false,
            "a bound card disables its button")
    end)

    -- A BoE recipe has no BIND_TRADE_TIME_REMAINING line. isBound false is what
    -- keeps it tradable. KARTTEST.bagBound is the container stub's option:
    -- unset stays nil, "missing" is a table with no isBound field.
    local RECIPE_ID = 194017
    local RECIPE = "|cffffffff|Hitem:194017::::::::80:250::11:1:1:::::|h[Recipe: Test Feast]|h|r"
    local secretBound = { kind = "isBound" }
    local function recipeSession(id, bound, trade)
        resetTrade()
        refill()
        local key = bramor.KART.LCSession.DropKey(RECIPE_ID, 1, ENC, AT)
        send({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = id,
            encounter = ENC,
            killedAt = AT,
            drops = { { itemID = RECIPE_ID, copy = 1, link = RECIPE } },
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT,
            sheetHash = "1:" .. MERRIT,
        })
        send({
            kind = "CL_GIVEN",
            dropKey = key,
            winnerGUID = SINJA,
            holderGUID = BRAMOR,
            awardedBy = MERRIT,
        })
        send({
            kind = "CL_HELD",
            dropKey = key,
            playerGUID = BRAMOR,
            deadline = GetServerTime() + 4000,
        })
        drain()
        KARTTEST.bags[0] = { RECIPE }
        if bound ~= nil then KARTTEST.bagBound = { [0] = { [1] = bound } } end
        if trade ~= nil then KARTTEST.bagTradeTime[RECIPE] = trade end
        return key
    end
    local function showRecipe()
        KARTTEST.tradePartnerUnit = "raid5"
        tradeFrame.shown = true
        asBramor(function() bramor.KART.LCTrade.Show() end)
    end
    local function recipeRow()
        return bramor.KART.LCTrade.RowTexts()[1]
    end
    local recipeKey = recipeSession("trade-recipe", false)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "ready",
            "an unbound recipe with no trade line is ready")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), true,
            "an unbound recipe keeps the trade button")
        T.eq(recipeRow() and recipeRow().clock, "—", "an unbound recipe draws no trade clock")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    recipeKey = recipeSession("trade-recipe-bound", true)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "bound",
            "a bound item with no trade line stays bound")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), false,
            "a bound item still disables the trade button")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    recipeKey = recipeSession("trade-recipe-window", true, 1800)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "ready",
            "a bound item with a trade line stays ready")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), true,
            "a bound item with a trade line keeps the trade button")
        local clock = recipeRow() and recipeRow().clock
        T.eq(type(clock) == "string" and clock ~= "—", true,
            "a bound item with a trade line keeps the hold clock")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    KARTTEST.secretValues[secretBound] = true
    recipeKey = recipeSession("trade-recipe-secret", secretBound)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "bound",
            "a secret bind flag with no trade line stays bound")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), false,
            "a secret bind flag still disables the trade button")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    recipeKey = recipeSession("trade-recipe-secret-line", secretBound, 1800)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "ready",
            "a secret bind flag with a trade line stays ready")
        local clock = recipeRow() and recipeRow().clock
        T.eq(type(clock) == "string" and clock ~= "—", true,
            "a secret bind flag does not paint the unbound dash")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)
    KARTTEST.secretValues[secretBound] = nil

    recipeKey = recipeSession("trade-recipe-missing", "missing")
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "bound",
            "a container row with no isBound field and no trade line stays bound")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    recipeKey = recipeSession("trade-recipe-missing-line", "missing", 1800)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "ready",
            "a missing isBound field keeps the trade line")
        local clock = recipeRow() and recipeRow().clock
        T.eq(type(clock) == "string" and clock ~= "—", true,
            "a missing isBound field does not paint the unbound dash")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    recipeKey = recipeSession("trade-recipe-noinfo")
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "bound",
            "no container answer and no trade line stays bound")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    resetTrade()
    openSession("trade-scan", 1)
    KARTTEST.AdvanceTime(0.5) -- the refresh of the open itself
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    local linkCalls = 0
    local linkWas = _G.C_Container.GetContainerItemLink
    _G.C_Container.GetContainerItemLink = function(bag, slot)
        linkCalls = linkCalls + 1
        return linkWas(bag, slot)
    end
    asBramor(function() bramor.KART.LCTrade.Show() end)
    local scanned = linkCalls
    T.eq(scanned > 0, true, "opening the trade window walks the bags once")
    asBramor(function()
        local bag, slot, expires = bramor.KART.LCTrade.Spot(keyOf(1))
        T.eq(bag, 0, "the cached bag is the backpack")
        T.eq(slot, 1, "the cached slot is the first one")
        T.eq(type(expires), "number", "the cached trade window is a deadline")
    end)
    KARTTEST.AdvanceTime(1)
    T.eq(linkCalls, scanned, "the trade tick does not walk the bags again")
    fire("BAG_UPDATE_DELAYED")
    T.eq(linkCalls > scanned, true, "a bag update walks the bags again")
    asBramor(function() bramor.KART.LCTrade.Hide() end)
    local hidden = linkCalls
    fire("BAG_UPDATE_DELAYED")
    T.eq(linkCalls, hidden, "a hidden trade window does not walk the bags")
    _G.C_Container.GetContainerItemLink = linkWas

    -- A test session's copies are not the player's backpack. The container
    -- says unbound, which would paint a dash. The session still answers a
    -- fixed soulbound-with-window and never asks the container.
    resetTrade()
    openSession("trade-fixed-window", 1)
    fillBags(1)
    KARTTEST.bagBound = { [0] = { [1] = false } }
    KARTTEST.bagTradeTime[LINK] = nil
    local infoCalls = 0
    local infoWas = _G.C_Container.GetContainerItemInfo
    _G.C_Container.GetContainerItemInfo = function(bag, slot)
        infoCalls = infoCalls + 1
        return infoWas(bag, slot)
    end
    local testWas = bramor.KART.LCTest
    bramor.KART.LCTest = {
        Copies = function()
            return { { link = LINK, tip = { lines = {} } } }
        end,
    }
    asBramor(function() bramor.KART.LC.State().test = true end)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    asBramor(function()
        T.eq(infoCalls, 0, "a test session does not read the backpack")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "a test copy stays ready")
        local row = bramor.KART.LCTrade.RowTexts()[1]
        local clock = row and row.clock
        T.eq(type(clock) == "string" and clock ~= "—", true,
            "a test copy keeps a trade clock")
        T.eq(row and row.status, bramor.KART.L.LC_TRADE_READY,
            "a test copy says it is ready")
        local _, _, expires = bramor.KART.LCTrade.Spot(keyOf(1))
        T.eq(expires, GetServerTime() + 14400, "a test copy uses the fixed trade window")
        -- 1:59 read as two minutes. Hours and minutes carry their unit.
        local left = bramor.KART.LCTrade.FormatLeft
        T.eq(left(7199), "1h 59m", "an hour and more names its units")
        T.eq(left(3600), "1h 00m", "a full hour")
        T.eq(left(3599), "59:59", "under an hour is minutes and seconds")
    end)
    asBramor(function()
        bramor.KART.LCTrade.Hide()
        bramor.KART.LC.State().test = nil
    end)
    bramor.KART.LCTest = testWas
    _G.C_Container.GetContainerItemInfo = infoWas
    KARTTEST.bagBound = nil

    -- The open window locks the row when the saved trade window ends.
    -- AdvanceTime moves GetServerTime. The tick must not walk the bags.
    resetTrade()
    openSession("trade-expire", 1)
    KARTTEST.AdvanceTime(0.5) -- the refresh of the open itself
    fillBags(1, 3)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    linkCalls = 0
    _G.C_Container.GetContainerItemLink = function(bag, slot)
        linkCalls = linkCalls + 1
        return linkWas(bag, slot)
    end
    infoCalls = 0
    _G.C_Container.GetContainerItemInfo = function(bag, slot)
        infoCalls = infoCalls + 1
        return infoWas(bag, slot)
    end
    asBramor(function() bramor.KART.LCTrade.Show() end)
    scanned = linkCalls
    local infoAt = infoCalls
    asBramor(function()
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), true,
            "a fresh trade window leaves the button on")
        T.eq(bramor.KART.LCTrade.RowTexts()[1].status, bramor.KART.L.LC_TRADE_READY,
            "a fresh trade window says ready")
    end)
    KARTTEST.AdvanceTime(1)
    T.eq(linkCalls, scanned, "a tick before the window ends does not walk links")
    T.eq(infoCalls, infoAt, "a tick before the window ends does not read bind")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), true,
            "a tick before the window ends leaves the button on")
    end)
    KARTTEST.AdvanceTime(2)
    T.eq(linkCalls, scanned, "the ended window does not walk the bags")
    T.eq(infoCalls, infoAt, "the ended window does not read the container")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), false,
            "an ended trade window turns the button off")
        T.eq(bramor.KART.LCTrade.RowTexts()[1].status, bramor.KART.L.LC_TRADE_BOUND,
            "an ended trade window says the item is not tradable")
    end)
    _G.C_Container.GetContainerItemLink = linkWas
    _G.C_Container.GetContainerItemInfo = infoWas
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    -- Warbound until equipped is not tradable, even when isBound is false.
    -- A recipe is not that, so a false answer stays ready. C_Item is
    -- ItemDocumentation.lua:434. ItemLocation:CreateFromBagAndSlot is
    -- Blizzard_ObjectAPI/Mainline/ItemLocation.lua.annotated.lua:9.
    local warWas = _G.C_Item.IsBoundToAccountUntilEquip
    local locWas = _G.ItemLocation
    local warAnswer = true
    _G.ItemLocation = {
        CreateFromBagAndSlot = function(_, bag, slot)
            return { bag = bag, slot = slot }
        end,
    }
    _G.C_Item.IsBoundToAccountUntilEquip = function()
        return warAnswer
    end
    recipeKey = recipeSession("trade-warbound", false)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "bound",
            "warbound until equipped is not tradable")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), false,
            "warbound until equipped turns the trade button off")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)
    warAnswer = false
    recipeKey = recipeSession("trade-warbound-recipe", false)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "ready",
            "a recipe is not warbound until equipped")
        T.eq(bramor.KART.LCTrade.TradeButton(1):IsEnabled(), true,
            "a recipe keeps the trade button")
        T.eq(bramor.KART.LCTrade.RowTexts()[1].clock, "—",
            "a recipe still draws no trade clock")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)
    local secretWar = { kind = "warbound" }
    KARTTEST.secretValues[secretWar] = true
    warAnswer = secretWar
    recipeKey = recipeSession("trade-warbound-secret", false)
    showRecipe()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(recipeKey), "ready",
            "a secret warbound answer does not lock a recipe")
        T.eq(bramor.KART.LCTrade.RowTexts()[1].clock, "—",
            "a secret warbound answer keeps the unbound dash")
    end)
    asBramor(function() bramor.KART.LCTrade.Hide() end)
    KARTTEST.secretValues[secretWar] = nil
    _G.C_Item.IsBoundToAccountUntilEquip = warWas
    _G.ItemLocation = locWas

    -- A rebound chat-link key has to insert without shift.
    resetTrade()
    openSession("trade-chatlink", 1)
    fillBags(1)
    asBramor(function() bramor.KART.LCTrade.Show() end)
    local handled, inserted = {}, {}
    local savedClick = {
        mod = _G.IsModifiedClick,
        handle = _G.HandleModifiedItemClick,
        insert = _G.ChatEdit_InsertLink,
        shift = KARTTEST.modifiers.shift,
    }
    KARTTEST.modifiers.shift = false
    _G.IsModifiedClick = function(action) return action == "CHATLINK" end
    _G.HandleModifiedItemClick = function(link)
        handled[#handled + 1] = link
        return true
    end
    _G.ChatEdit_InsertLink = function(link)
        inserted[#inserted + 1] = link
    end
    local icon
    asBramor(function()
        local function walk(node)
            if not node or not node.GetNumChildren then return nil end
            for i = 1, node:GetNumChildren() do
                local child = select(i, node:GetChildren())
                if child.GetScript and child:GetScript("OnClick") and type(child.link) == "string" then
                    return child
                end
                local found = walk(child)
                if found then return found end
            end
            return nil
        end
        icon = walk(bramor.KART.LCTrade.CardFrame(1))
    end)
    T.truthy(icon, "the trade icon accepts a click")
    icon:GetScript("OnClick")(icon)
    T.eq(handled[1], LINK, "a rebound chat-link click inserts from the trade icon")
    T.eq(#inserted, 0, "a rebound chat-link click does not use the shift alias")
    _G.IsModifiedClick = savedClick.mod
    _G.HandleModifiedItemClick = savedClick.handle
    _G.ChatEdit_InsertLink = savedClick.insert
    KARTTEST.modifiers.shift = savedClick.shift
    asBramor(function() bramor.KART.LCTrade.Hide() end)

    resetTrade()
    openSession("trade-cursor", 1)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    KARTTEST.tradeSlotLag = true
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    local cleared = clears
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(clears, cleared, "a cursor that stays put is not cleared")
    T.eq(cursor, true, "the lagged slot leaves the item on the cursor")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "a lagged click is not in trade yet")
    end)
    KARTTEST.tradeSlotLag = nil
    filled[1] = LINK
    cursor = false
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "trading",
            "the slot event is what marks the item in trade")
    end)

    -- ===== An item that does not get in at once ========================================
    local function insertCase()
        local said, wasPrint, wasClick = {}, bramor.env.print, _G.ClickTradeButton
        bramor.env.print = function(text) said[#said + 1] = text end
        local function open(name, n)
            resetTrade()
            refill()
            openSession(name, n)
            fillBags(n)
            KARTTEST.tradePartnerUnit = "raid5"
            tradeFrame.shown = true
            said = {}
        end
        open("trade-busy", 1)
        cursor, cleared = true, clears
        fire("TRADE_SHOW")
        KARTTEST.AdvanceTime(0.3)
        T.eq(#picks, 0, "a cursor that carries something else is left alone")
        cursor = false
        KARTTEST.AdvanceTime(2)
        T.eq(#clicks, 1, "the item goes in once the cursor is free")
        T.eq(#said, 0, "and nothing is said")

        open("trade-stuck", 1)
        cursor = true
        fire("TRADE_SHOW")
        KARTTEST.AdvanceTime(10)
        T.eq(#picks, 0, "a cursor that stays busy is never used")
        T.eq(clears, cleared, "or cleared")
        T.eq(#said, 1, "one line says so")
        T.truthy(said[1] and said[1]:find("[Plate]", 1, true), "and names the item")

        open("trade-taken", 1)
        fire("TRADE_SHOW")
        filled[1] = "|cff00ff00|Hitem:1::|h[Own]|h|r"
        KARTTEST.AdvanceTime(10)
        T.eq(#picks, 0, "a slot the player filled himself is not swapped")
        T.eq(#said, 1, "and the line names what is left out")

        -- The game locks the bag slot of an item that lies in the trade.
        open("trade-by-hand", 1)
        fire("TRADE_SHOW")
        filled[1] = LINK
        local readInfo = _G.C_Container.GetContainerItemInfo
        _G.C_Container.GetContainerItemInfo = function() return { isBound = true, isLocked = true } end
        KARTTEST.AdvanceTime(10)
        _G.C_Container.GetContainerItemInfo = readInfo
        T.eq(#picks, 0, "an item the player put in himself is not picked up")
        T.eq(#said, 0, "and not reported as missing")

        -- The game lets go of the first item late, so the second one finds a busy cursor.
        open("trade-lag-two", 2)
        KARTTEST.tradeSlotLag = true
        fire("TRADE_SHOW")
        KARTTEST.AdvanceTime(0.3)
        KARTTEST.tradeSlotLag, filled[1], cursor = nil, LINK, false
        fire("TRADE_PLAYER_ITEM_CHANGED", 1)
        KARTTEST.AdvanceTime(2)
        T.deep_eq(clicks, { 1, 2 }, "both items are put in, each once")
        T.eq(#said, 0, "without a line")

        open("trade-closed", 1)
        cursor = true
        fire("TRADE_SHOW")
        KARTTEST.AdvanceTime(0.3)
        tradeFrame.shown = false
        fire("TRADE_CLOSED")
        KARTTEST.AdvanceTime(10)
        T.eq(#said, 0, "a trade that closed meanwhile is not reported")

        open("trade-throw", 1)
        cleared = clears
        _G.ClickTradeButton = function() error("no") end
        fire("TRADE_SHOW")
        KARTTEST.AdvanceTime(0.2)
        T.eq(clears, cleared + 1, "an item KART picked up does not stay on the cursor")
        _G.ClickTradeButton = wasClick
        KARTTEST.AdvanceTime(2)
        T.eq(#clicks, 1, "and the next try puts it in")
        bramor.env.print = wasPrint
    end
    insertCase()

    -- ===== The trade time from the typed tooltip line ===================================
    local function typedLine()
        local wasTip, wasEnum = C_TooltipInfo.GetBagItem, Enum.TooltipDataLineType
        local line
        C_TooltipInfo.GetBagItem = function() return { lines = { { leftText = "Plate" }, line } } end
        local function reading(row)
            line = row
            local out
            asBramor(function() out = bramor.KART.LCTrade.TradeReading(0, 1) end)
            return out
        end
        local text = _G.BIND_TRADE_TIME_REMAINING:gsub("%%s", "2 " .. "hours")
        local byText = reading({ leftText = text })
        T.truthy(byText ~= nil, "the text alone is read")
        T.eq(reading({ type = 36, secondsLeft = 90, leftText = text }), byText, "a client without the line type reads the text")
        _G.Enum.TooltipDataLineType = { TradeTimeRemaining = 36 }
        T.eq(reading({ type = 36, secondsLeft = 1234.7, leftText = "?" }), 1234, "the line's own seconds are used")
        T.eq(reading({ type = 36, leftText = text }), byText, "without them the text is read")
        T.is_nil(reading({ type = 35, secondsLeft = 90, leftText = "?" }), "another line's seconds are not the trade time")
        KARTTEST.secretValues[90210] = true
        T.eq(reading({ type = 36, secondsLeft = 90210, leftText = text }), byText, "a secret number is not read")
        KARTTEST.secretValues[90210], KARTTEST.secretValues[36] = nil, true
        T.is_nil(reading({ type = 36, secondsLeft = 5, leftText = "?" }), "a secret line type is not compared")
        KARTTEST.secretValues[36] = nil
        C_TooltipInfo.GetBagItem, _G.Enum.TooltipDataLineType = wasTip, wasEnum
    end
    typedLine()

    resetTrade()
    openSession("trade-seven", 7)
    fillBags(7)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    local clickAt = #clicks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(1)
    T.eq(#clicks - clickAt, 6, "only six trade slots are filled")
    asBramor(function()
        local group = bramor.KART.LCTrade.Groups()[1]
        T.eq(group and group.hint, 1, "the seventh item waits for the next trade")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(7)), "ready", "the seventh item stays ready")
    end)

    asBramor(function()
        bramor.KART.LCTrade.ToggleMin()
        T.eq(bramor.KART.LCTrade.Minimized(), true, "the button minimises")
        local box = bramor.KART.LCTrade.Frame()
        T.eq(box:GetWidth(), 260, "font 13 minimises to 260")
        T.eq(box:GetHeight(), headerH(), "a minimised window is exactly the header")
        T.eq(#bramor.KART.LCTrade.RowTexts(), 0, "a minimised window hides its rows")
        bramor.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
        })
        bramor.KART.LCTrade.Refresh()
        T.eq(box:GetWidth(), 320, "font 20 minimises to 320")
        T.eq(box:GetHeight(), headerH(), "font 20 still uses the measured header")
        T.eq(#bramor.KART.LCTrade.RowTexts(), 0, "a restyle keeps the rows hidden")
        bramor.KART.LCTrade.ToggleMin()
        T.eq(bramor.KART.LCTrade.Minimized(), false, "the button restores")
        T.eq(box:GetWidth(), 460, "restoring brings the 460 width back")
        local restored = bramor.KART.LCTrade.RowTexts()[1]
        T.eq(restored and restored.name, "Plate", "restoring shows the item name")
        local track = box.scroll and box.scroll.track
        -- Seven rows fit on a normal screen, so the window grows and the bar stays off.
        -- A short screen is what turns the same list into a scroll.
        T.eq(box:GetHeight() <= UIParent:GetHeight() - 32 + 0.5, true,
            "a restored list stays within the screen")
        T.eq(track and track.IsShown and track:IsShown(), false,
            "seven items fit, so the bar stays hidden")
        local savedScale = KARTTEST.uiScale
        KARTTEST.uiScale = 4
        bramor.KART.LCTrade.Refresh()
        T.eq(box:GetHeight() <= UIParent:GetHeight() - 32 + 0.5, true,
            "a short screen caps the window")
        T.eq(track and track:IsShown(), true,
            "a list past the screen shows the scroll bar")
        KARTTEST.uiScale = savedScale
        bramor.KART.LCTrade.Refresh()
    end)

    asBramor(function()
        bramor.KART.LCTrade.Hide()
        bramor.KART.LCTrade.Consider()
        T.eq(bramor.KART.LCTrade.IsShown(), false,
            "a closed window stays closed until the next own award")
        bramor.KART.LCTrade.OnAward({
            kind = "CL_ANSWER", dropKey = keyOf(1), playerGUID = ALRIC,
        })
        T.eq(bramor.KART.LCTrade.IsShown(), false, "another raider's answer does not open it")
        bramor.KART.LCTrade.OnAward({
            kind = "CL_GIVEN", dropKey = keyOf(1), holderGUID = MERRIT, winnerGUID = ALRIC,
        })
        T.eq(bramor.KART.LCTrade.IsShown(), false, "someone else's award does not open it")
        bramor.KART.LCTrade.OnAward({
            kind = "CL_GIVEN", dropKey = keyOf(1), holderGUID = BRAMOR, winnerGUID = SINJA,
        })
        T.eq(bramor.KART.LCTrade.IsShown(), true, "the holder's own award opens it")
        local awarded = bramor.KART.LCTrade.RowTexts()[1]
        T.eq(awarded and awarded.name, "Plate", "the holder's own award fills the row")
        bramor.KART.LCTrade.Hide()
        bramor.env.KART_Settings.kartCouncilActive = false
        bramor.KART.LCTrade.OnAward({
            kind = "CL_GIVEN", dropKey = keyOf(1), holderGUID = BRAMOR, winnerGUID = SINJA,
        })
        T.eq(bramor.KART.LCTrade.IsShown(), false,
            "a live award with the switch off stays closed")
        bramor.env.KART_Settings.kartCouncilActive = true
    end)

    RaidSim.As(sinja, function()
        sinja.KART.LCTrade.Show()
        local row = sinja.KART.LCTrade.RowTexts()[1]
        local card = sinja.KART.LCTrade.CardFrame(1)
        local title = card and card.name:GetText() or ""
        T.eq(sinja.KART.LCTrade.OpenCount(), 0, "a waiting line does not count as open")
        T.eq(row and row.held, sinja.KART.L.LC_TRADE_WAITING, "the winner's row waits for the handoff")
        T.eq(row.name, "Plate", "the winner's row shows the item name")
        T.eq(title:find("Bramor", 1, true) ~= nil, true, "the debt names the holder")
        T.eq(sinja.KART.LCTrade.Cards() >= 1, true, "the winner sees a card")
        sinja.KART.LCTrade.Hide()
    end)

    local function complete()
        fire("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    end

    local function showTrade()
        KARTTEST.tradePartnerUnit = "raid5"
        tradeFrame.shown = true
        asBramor(function() bramor.KART.LCTrade.Show() end)
        fire("TRADE_SHOW")
        KARTTEST.AdvanceTime(0.2)
    end

    resetTrade()
    openSession("trade-abort", 1)
    fillBags(1)
    showTrade()
    fire("TRADE_CLOSED")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "a close without a complete message hands nothing over")
    end)
    fire("TRADE_REQUEST_CANCEL")
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed",
            "a request cancel between close and complete still hands the item over")
    end)

    resetTrade()
    openSession("trade-foreign", 1)
    fillBags(1)
    showTrade()
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(2.1)
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "a later trade's complete message does not hand the old item over")
    end)
    KARTTEST.tradePartnerUnit = "raid4"
    tradeFrame.shown = true
    filled[1] = nil
    fire("TRADE_SHOW")
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "opening another trade clears the old slots before that complete")
    end)

    resetTrade()
    openSession("trade-removed", 1)
    fillBags(1)
    showTrade()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "trading", "the slot event put it in trade")
    end)
    filled[1] = nil
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "taking the item back out before accept is not a handoff")
    end)

    resetTrade()
    openSession("trade-manual", 1)
    fillBags(1)
    KARTTEST.inCombat = true
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    local manualPicks = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, manualPicks, "combat does not insert on its own")
    filled[1] = LINK
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed",
            "a hand trade in combat is handed over when it completes")
    end)

    resetTrade()
    openSession("trade-secret", 1)
    fillBags(1)
    showTrade()
    local secret = setmetatable({}, { __eq = function() error("secret compare") end })
    KARTTEST.secretValues[secret] = true
    fire("UI_INFO_MESSAGE", secret, secret)
    KARTTEST.secretValues[secret] = nil
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "trading",
            "a secret complete message does not hand the item over")
    end)

    resetTrade()
    refill()
    local owedAt = GetServerTime()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-owed",
        encounter = ENC, killedAt = owedAt, drops = drops(2),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = bramor.KART.LCSession.DropKey(ITEM, 1, ENC, owedAt),
        winnerGUID = SINJA, holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = bramor.KART.LCSession.DropKey(ITEM, 1, ENC, owedAt),
        playerGUID = BRAMOR, deadline = GetServerTime() + 4000,
    })
    send({
        kind = "CL_GIVEN", dropKey = bramor.KART.LCSession.DropKey(ITEM, 2, ENC, owedAt),
        winnerGUID = BRAMOR, holderGUID = MERRIT, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = bramor.KART.LCSession.DropKey(ITEM, 2, ENC, owedAt),
        playerGUID = MERRIT, deadline = GetServerTime() + 4000,
    })
    drain()
    fillBags(1)
    asBramor(function()
        T.eq(bramor.KART.LCTrade.OpenCount(), 1, "the owed line is not an open handoff")
        bramor.KART.LCTrade.Show()
    end)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.OpenCount(), 0, "an owed line does not keep the handoff open")
        T.eq(bramor.KART.LCTrade.IsShown(), true, "the window waits out the three seconds")
    end)
    KARTTEST.AdvanceTime(3)
    asBramor(function()
        T.eq(bramor.KART.LCTrade.IsShown(), false, "an owed line does not block the three-second close")
    end)

    resetTrade()
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-copies",
        encounter = ENC, killedAt = AT, drops = drops(2),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(1), winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = keyOf(1), playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(2), winnerGUID = ALRIC,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = keyOf(2), playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    drain()
    fillBags(2)
    showTrade()
    T.eq(#clicks, 1, "the first winner takes one copy")
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed", "the first copy is handed over")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(2)), "ready",
            "the second copy keeps its own bag slot")
    end)
    filled = {}
    KARTTEST.tradePartnerUnit = "raid4"
    local second = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, second + 1, "the second winner is inserted from the remaining copy")

    resetTrade()
    openSession("trade-seventh", 7)
    fillBags(7)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(1)
    complete()
    filled = {}
    local seventh = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, seventh + 1, "the second trade inserts the seventh item")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(7)), "trading", "the seventh item is the one inserted")
    end)

    resetTrade()
    openSession("trade-star", 1)
    fillBags(1)
    _G.TradeFrameRecipientNameText = {
        GetText = function() return "Sinja-TarrenMill (*)" end,
    }
    tradeFrame.shown = true
    local starPicks = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, starPicks + 1, "a cross-realm star on the name still resolves")

    resetTrade()
    local reloadAt = GetServerTime()
    local reloadKey = bramor.KART.LCSession.DropKey(ITEM, 1, ENC, reloadAt)
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-reload",
        encounter = ENC, killedAt = reloadAt, drops = drops(1),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = reloadKey, winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = reloadKey, playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    drain()
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    complete()
    asBramor(function()
        local kept = bramor.KART.LC.State().tradeHanded
        T.eq(type(kept), "table", "the handoff is stored on the session")
        T.eq(kept[reloadKey], SINJA, "the stored handoff names the receiver")
        KARTTEST.FireEvent("PLAYER_LOGOUT")
    end)
    local stored = bramor.env.KART_LCSession.byGuid[BRAMOR]
    T.eq(stored and stored.session and stored.session.tradeHanded[reloadKey], SINJA,
        "logout keeps the handoff")
    asBramor(function()
        bramor.KART.LC.Reset()
        bramor.KART.LCTrade.Consider()
        T.is_nil(bramor.KART.LCTrade.RowStatus(reloadKey), "reset drops the in-memory handoff")
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    end)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    local reloadPicks = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, reloadPicks, "the next trade with that winner inserts nothing")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(reloadKey), "handed",
            "the reloaded handoff is still handed over")
    end)

    -- Reset drops the live log the way a new chunk has none. Consider drops
    -- the trade locals the way a new chunk does. Entering the world loads
    -- the saved row and clears a saved distributor, so the raid leader is
    -- the writer. A Merrit open after only Bramor reloaded is the harness:
    -- Merrit still believes he holds the pen. Reloading every client and
    -- letting the leader open is the real next session.
    local function reloadClient(client)
        RaidSim.As(client, function()
            KARTTEST.FireEvent("PLAYER_LOGOUT")
            client.KART.LC.Reset()
            client.KART.LCTrade.Consider()
            KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        end)
    end
    for _, client in ipairs(sim.clients) do
        if client ~= bramor then reloadClient(client) end
    end
    local function sendAs(client, ev)
        RaidSim.As(client, function()
            local st = client.KART.LC.State()
            if ev.kind ~= "CL_OPENED" then
                ev.logNo = (st and st.logNo or 0) + 1
                ev.generation = st and st.generation or 1
                ev.sessionId = st and st.sessionId
            end
            local ok, why = client.KART.LC.Broadcast(ev)
            T.eq(ok, true, ev.kind .. " applies (" .. tostring(why) .. ")")
        end)
    end
    local nextAt = GetServerTime()
    local nextKey = bramor.KART.LCSession.DropKey(ITEM, 2, ENC, nextAt)
    refill()
    sendAs(bramor, {
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-after-reload",
        encounter = ENC, killedAt = nextAt,
        drops = { { itemID = ITEM, copy = 2, link = LINK } },
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = BRAMOR, sheetHash = "1:" .. BRAMOR,
    })
    sendAs(bramor, {
        kind = "CL_GIVEN", dropKey = nextKey, winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = BRAMOR,
    })
    sendAs(bramor, {
        kind = "CL_HELD", dropKey = nextKey, playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    drain()
    fillBags(1)
    asBramor(function()
        T.eq(bramor.KART.LC.State().sessionId, "trade-after-reload",
            "the next session replaces the one restored from the reload")
        T.eq(bramor.KART.LCTrade.RowStatus(nextKey), "ready",
            "the next copy is not the handed row from before the reload")
        T.is_nil(bramor.KART.LCTrade.RowStatus(reloadKey),
            "the restored session is no longer the live one")
    end)
    T.eq(merrit.KART.LC.State().sessionId, "trade-after-reload",
        "a reloaded peer takes the leader's next session")
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the leader names the distributor again")
    end)
    drain()

    local alric = sim.byName.Alric
    local corvin = sim.byName.Corvin
    local otherLink = "|cff0070dd|Hitem:249301::::::::80:250::11:1:9:::::|h[Other]|h|r"

    resetTrade()
    hideTrades()
    openSession("trade-wire", 1)
    -- The next copy above is never traded, so it carried into this session.
    -- The scenarios below reuse one kill time and expect only their own rows.
    asBramor(function() bramor.KART.LCTrade.CarryInstall(nil) end)
    T.eq(tradeShown(bramor), true, "an applied hold opens the holder")
    T.eq(tradeShown(sinja), true, "an applied award opens the winner")
    T.eq(tradeShown(merrit), false, "the distributor stays closed")

    hideTrades()
    RaidSim.As(alric, function()
        T.eq(alric.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyOf(1),
            index = 2,
            senderNo = 1,
            playerGUID = ALRIC,
        }), true, "an answer applies through comms")
    end)
    drain()
    T.eq(tradeShown(bramor), false, "an answer leaves a closed window closed")
    T.eq(tradeShown(sinja), false, "an answer leaves the winner closed")
    asBramor(function()
        local row = bramor.KART.LC.State().answers[keyOf(1)][ALRIC]
        T.eq(row and row.index, 2, "the answer reached the holder")
    end)

    hideTrades()
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-stranger",
        encounter = ENC, killedAt = AT, drops = drops(1),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(1), winnerGUID = CORVIN,
        holderGUID = ALRIC, awardedBy = MERRIT,
    })
    drain()
    T.eq(tradeShown(bramor), false, "someone else's award leaves a closed window closed")
    T.eq(tradeShown(sinja), false, "someone else's award leaves the other winner closed")
    T.eq(tradeShown(corvin), true, "the winner of that award opens")

    hideTrades()
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-give-first",
        encounter = ENC, killedAt = AT, drops = drops(1),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(1), winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    drain()
    T.eq(tradeShown(bramor), false, "the holder stays closed until the copy is held")
    T.eq(tradeShown(sinja), true, "the winner opens on the give")
    send({
        kind = "CL_HELD", dropKey = keyOf(1), playerGUID = MERRIT,
        deadline = GetServerTime() + 4000,
    })
    drain()
    T.eq(tradeShown(bramor), true, "a hold by someone else opens the named holder")

    hideTrades()
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-hold-first",
        encounter = ENC, killedAt = AT, drops = drops(1),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = keyOf(1), playerGUID = MERRIT,
        deadline = GetServerTime() + 4000,
    })
    drain()
    T.eq(tradeShown(bramor), false, "a hold before the award opens nobody")
    T.eq(tradeShown(sinja), false, "a hold before the award leaves the winner closed")
    send({
        kind = "CL_GIVEN", dropKey = keyOf(1), winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    drain()
    T.eq(tradeShown(bramor), true, "the award after someone else's hold opens the holder")
    T.eq(tradeShown(sinja), true, "that award opens the winner")

    hideTrades()
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-corrected",
        encounter = ENC, killedAt = AT, drops = drops(1),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(1), winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = keyOf(1), playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    drain()
    hideTrades()
    T.eq(tradeShown(bramor), false, "the holder is closed before the correction")
    T.eq(tradeShown(sinja), false, "the first winner is closed before the correction")
    T.eq(tradeShown(corvin), false, "the next winner is closed before the correction")
    send({
        kind = "CL_CORRECTED", dropKey = keyOf(1), winnerGUID = CORVIN,
    })
    drain()
    T.eq(tradeShown(corvin), true, "a correction opens the new winner")
    T.eq(tradeShown(bramor), true, "a correction opens the holder")
    T.eq(tradeShown(sinja), false, "a correction leaves the previous winner closed")

    resetTrade()
    openSession("trade-fallback", 1)
    asBramor(function()
        bramor.KART.LC.State().drops[keyOf(1)].link = otherLink
    end)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    local fallbackPicks = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, fallbackPicks + 1, "a different bonus id still inserts the bag copy")

    resetTrade()
    openSession("trade-nolink", 1)
    asBramor(function()
        bramor.KART.LC.State().drops[keyOf(1)].link = nil
    end)
    fillBags(1)
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    asBramor(function() bramor.KART.LCTrade.Show() end)
    fallbackPicks = #picks
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, fallbackPicks + 1, "a drop with no link still inserts the bag copy")

    resetTrade()
    openSession("trade-accept-snap", 1)
    fillBags(1)
    showTrade()
    fire("TRADE_ACCEPT_UPDATE", true, true)
    filled[1] = nil
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed",
            "emptying the slots after both sides accept still hands the item over")
    end)

    resetTrade()
    openSession("trade-accept-cleared", 1)
    fillBags(1)
    showTrade()
    fire("TRADE_ACCEPT_UPDATE", true, true)
    fire("TRADE_ACCEPT_UPDATE", false, false)
    filled[1] = nil
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    complete()
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "a cleared accept followed by an empty slot is not a handoff")
    end)

    resetTrade()
    openSession("trade-one-quiet", 1)
    fillBags(1)
    tradeFrame.shown = true
    filled[1] = LINK
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    local quiet = {}
    local prevPrint = bramor.env.print
    bramor.env.print = function(msg) quiet[#quiet + 1] = tostring(msg) end
    complete()
    bramor.env.print = prevPrint
    T.eq(#quiet, 0, "one winner needs no chat line")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "handed",
            "one matching winner is handed over without a partner name")
    end)

    resetTrade()
    refill()
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "trade-ambiguous",
        encounter = ENC, killedAt = AT, drops = drops(2),
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(1), winnerGUID = SINJA,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = keyOf(1), playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    send({
        kind = "CL_GIVEN", dropKey = keyOf(2), winnerGUID = ALRIC,
        holderGUID = BRAMOR, awardedBy = MERRIT,
    })
    send({
        kind = "CL_HELD", dropKey = keyOf(2), playerGUID = BRAMOR,
        deadline = GetServerTime() + 4000,
    })
    drain()
    fillBags(2)
    tradeFrame.shown = true
    filled[1] = LINK
    fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    local warned = {}
    prevPrint = bramor.env.print
    bramor.env.print = function(msg) warned[#warned + 1] = tostring(msg) end
    complete()
    bramor.env.print = prevPrint
    local expect = string.format(bramor.KART.L.LC_TRADE_AMBIGUOUS, LINK)
    T.eq(#warned, 1, "one refused link is one chat line")
    T.eq(warned[1], "|cff00ff00KART:|r " .. expect, "the chat line names the link")
    asBramor(function()
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(1)), "ready",
            "an unreadable partner marks neither copy")
        T.eq(bramor.KART.LCTrade.RowStatus(keyOf(2)), "ready",
            "the other winner's copy stays ready too")
    end)
end, debug.traceback)

restore()
if not ok then error(err, 0) end
