-- The holder's untraded award stays on the trade list when the next session
-- opens, across a reload, until it is handed, taken back, or four hours old.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"
local ENC, ITEM = 3204, 249301
local LINK = "|cff0070dd|Hitem:249301::::::::80:250::11:1:1:::::|h[Plate]|h|r"
local TRADE = 14400

local sim, bramor, merrit = F.NewRaid({
    "LootCouncilSession.lua", "LootCouncilWindows.lua", "LootCouncilTrade.lua", "LootCouncilComms.lua", "LootCouncilLoot.lua",
})
local sinja = sim.byName.Sinja

local saved = {
    info = _G.GetTradePlayerItemInfo,
    click = _G.ClickTradeButton,
    cursor = _G.CursorHasItem,
    frame = _G.TradeFrame,
    err = _G.ERR_TRADE_COMPLETE,
    link = _G.GetTradePlayerItemLink,
    pickup = _G.C_Container.PickupContainerItem,
    bags = KARTTEST.bags,
    times = KARTTEST.bagTradeTime,
    partner = KARTTEST.tradePartnerUnit,
}

local filled, picks, cursor, cursorLink = {}, {}, false, nil
local tradeFrame = { shown = false }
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
    return nil
end
_G.ClickTradeButton = function(slot)
    if not cursor then return end
    filled[slot] = cursorLink or LINK
    cursor = false
    local owner = KARTTEST.frameOwner
    if RaidSim.active then KARTTEST.frameOwner = RaidSim.active.name end
    KARTTEST.FireEvent("TRADE_PLAYER_ITEM_CHANGED", slot)
    KARTTEST.frameOwner = owner
end
_G.CursorHasItem = function() return cursor end
_G.C_Container.PickupContainerItem = function(bag, slot)
    picks[#picks + 1] = { bag = bag, slot = slot }
    cursorLink = (KARTTEST.bags[bag] or {})[slot]
    cursor = true
end

local function restore()
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function() client.KART.LCTrade.Hide() end)
        client.env.KART_Settings.kartCouncilActive = false
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
    end
    _G.GetTradePlayerItemInfo = saved.info
    _G.ClickTradeButton = saved.click
    _G.CursorHasItem = saved.cursor
    _G.TradeFrame = saved.frame
    _G.ERR_TRADE_COMPLETE = saved.err
    _G.GetTradePlayerItemLink = saved.link
    _G.C_Container.PickupContainerItem = saved.pickup
    KARTTEST.bags = saved.bags or {}
    KARTTEST.bagTradeTime = saved.times or {}
    KARTTEST.tradePartnerUnit = saved.partner
end

local function drain()
    if not KARTTEST.PumpComms then return end
    for _ = 1, 80 do
        KARTTEST.now = (KARTTEST.now or 0) + 0.1
        if KARTTEST.PumpComms(0.1) then return end
    end
end

-- sessionId names an earlier session. Without it the event lands on the current one.
local function send(ev, sessionId)
    RaidSim.As(merrit, function()
        local st = merrit.KART.LC.State(sessionId)
        if ev.kind ~= "CL_OPENED" then
            ev.logNo = (st and st.logNo or 0) + 1
            ev.generation = st and st.generation or 1
            ev.sessionId = st and st.sessionId
        end
        local ok, why = merrit.KART.LC.Broadcast(ev)
        T.eq(ok, true, ev.kind .. " applies (" .. tostring(why) .. ")")
    end)
    drain()
end

local function give(key, winner)
    send({ kind = "CL_GIVEN", dropKey = key, winnerGUID = winner, holderGUID = BRAMOR, awardedBy = MERRIT })
    send({ kind = "CL_HELD", dropKey = key, playerGUID = BRAMOR, deadline = GetServerTime() + 4000 })
end

-- winners[i] gets copy i; false leaves that copy unawarded. Returns the drop keys in copy order.
local function open(id, at, winners)
    local list = {}
    for i = 1, #winners do list[i] = { itemID = ITEM, copy = i, link = LINK } end
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = id, encounter = ENC, killedAt = at,
        drops = list, raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    local keys = {}
    for i = 1, #winners do
        keys[i] = bramor.KART.LCSession.DropKey(ITEM, i, ENC, at)
        if winners[i] then give(keys[i], winners[i]) end
    end
    return keys
end

local function tradeRows()
    local byKey = {}
    RaidSim.As(bramor, function()
        for _, row in ipairs(bramor.KART.LCTrade.Shown().trade) do byKey[row.dropKey] = row end
    end)
    return byKey
end

local function status(key)
    local out
    RaidSim.As(bramor, function() out = bramor.KART.LCTrade.RowStatus(key) end)
    return out
end

local function savedCarry()
    local row = bramor.env.KART_LCSession and bramor.env.KART_LCSession.byGuid[BRAMOR]
    local out = {}
    for _, entry in ipairs(row and row.carry or {}) do out[entry.dropKey] = entry end
    return out
end

local function reload()
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
        bramor.KART.LC.Reset()
        bramor.KART.LCTrade.Consider()
        T.eq(#bramor.KART.LCTrade.CarryExport(), 0, "a reset leaves nothing carried in memory")
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        -- The load drops a saved distributor. Merrit still writes for the raid.
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the leader names the distributor again")
    end)
    drain()
end

local function tradeShown(client)
    local on = false
    RaidSim.As(client, function() on = client.KART.LCTrade.IsShown() and true or false end)
    return on
end

local function tradeWith(unit)
    KARTTEST.tradePartnerUnit = unit
    tradeFrame.shown = true
    local before = #picks
    RaidSim.As(bramor, function() KARTTEST.FireEvent("TRADE_SHOW") end)
    KARTTEST.AdvanceTime(0.2)
    return #picks - before
end

local function completeTrade()
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    end)
    filled = {}
    tradeFrame.shown = false
    RaidSim.As(bramor, function() KARTTEST.FireEvent("TRADE_CLOSED") end)
end

local function hideAll()
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function() client.KART.LCTrade.Hide() end)
    end
end

local started = os.clock()
local ok, err = xpcall(function()
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = true
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
    end
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true, "sheet")
    end)
    drain()
    KARTTEST.bags = { [0] = { LINK, LINK, LINK } }
    KARTTEST.bagTradeTime = { [LINK] = 3600 }

    -- Session A: copy 1 to Sinja, copies 2 and 3 to Corvin, all held by Bramor.
    -- Copy 4 is not awarded yet.
    local atA = GetServerTime()
    local keysA = open("carry-A", atA, { SINJA, CORVIN, CORVIN, false })
    local keyA, keyA2, keyA3, keyA4 = keysA[1], keysA[2], keysA[3], keysA[4]
    T.truthy(tradeRows()[keyA], "award A is on the holder's trade list")
    RaidSim.As(sinja, function()
        T.eq(#sinja.KART.LCTrade.Shown().owed, 1, "the winner sees the owed row in its own session")
    end)
    KARTTEST.AdvanceTime(600)
    local atB = GetServerTime()
    local keysB = open("carry-B", atB, { ALRIC, false })
    local keyB, keyB2 = keysB[1], keysB[2]
    local rows = tradeRows()
    T.truthy(rows[keyB], "award B is on the trade list")
    T.truthy(rows[keyA], "untraded award A stays after session B opened")
    T.truthy(rows[keyA2], "untraded award A2 stays after session B opened")
    T.eq(rows[keyA] and rows[keyA].winnerGUID, SINJA, "the carried row keeps its winner")
    T.eq(status(keyA), "ready", "the carried copy is found in the bags")
    RaidSim.As(sinja, function()
        T.eq(#sinja.KART.LCTrade.Shown().owed, 0, "the winner's owed row is not carried")
        T.eq(#sinja.KART.LCTrade.CarryExport(), 0, "the winner carries nothing")
    end)

    -- A is still open. A correction there after B opened moves the carried row, a take-back drops it.
    -- A late event of A opens the holder for its carried rows. The winner's
    -- owed row is not carried, so it opens nobody as winner.
    local alric, corvin = sim.byName.Alric, sim.byName.Corvin
    hideAll()
    send({ kind = "CL_CORRECTED", dropKey = keyA2, winnerGUID = ALRIC }, "carry-A")
    T.eq(tradeRows()[keyA2] and tradeRows()[keyA2].winnerGUID, ALRIC, "a correction in A moves the carried row")
    T.eq(tradeShown(bramor), true, "a late correction in A opens the holder")
    T.eq(tradeShown(alric), false, "a late correction in A does not open the new winner")
    hideAll()
    send({ kind = "CL_GIVEN", dropKey = keyA4, winnerGUID = CORVIN, holderGUID = BRAMOR, awardedBy = MERRIT },
        "carry-A")
    T.eq(tradeShown(bramor), true, "a late give in A opens the holder, who still has carried rows")
    T.eq(tradeShown(corvin), false, "a late give in A does not open its winner")

    -- Entscheidung: an open carried row counts like an open row of the session.
    -- A give in B opens the holder before the hold, the same as inside one session.
    hideAll()
    send({ kind = "CL_GIVEN", dropKey = keyB2, winnerGUID = CORVIN, holderGUID = BRAMOR, awardedBy = MERRIT })
    T.eq(tradeShown(bramor), true, "a give before the hold opens the holder while a carried row is open")
    T.eq(tradeShown(corvin), true, "that give opens its winner in the current session")
    hideAll()

    send({ kind = "CL_CORRECTED", dropKey = keyA2, winnerGUID = BRAMOR }, "carry-A")
    T.is_nil(tradeRows()[keyA2], "giving the copy to the holder in A drops the carried row")
    T.truthy(tradeRows()[keyA3], "award A3 is carried")
    send({ kind = "CL_TAKEN_BACK", dropKey = keyA3 }, "carry-A")
    T.is_nil(tradeRows()[keyA3], "taking the award back in A drops the carried row")
    send({ kind = "CL_ENDED" }, "carry-A")
    T.truthy(tradeRows()[keyA], "ending A leaves its untraded award carried")

    reload()
    T.truthy(savedCarry()[keyA], "the saved row carries award A")
    T.is_nil(savedCarry()[keyB], "the saved session is not carried twice")
    rows = tradeRows()
    T.truthy(rows[keyB], "award B is back after a reload")
    T.truthy(rows[keyA], "award A is back after a reload")
    T.is_nil(rows[keyA2], "the taken-back row stays gone after a reload")
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        trade.Show()
        local names = {}
        for _, row in ipairs(trade.RowTexts()) do names[#names + 1] = row.name end
        T.eq(#names, 2, "the window paints the carried row and the current one")
        T.eq(names[1] == names[2] and type(names[1]) == "string" and names[1]:find("Plate", 1, true) ~= nil, true,
            "the carried row paints its item name from its own link")
    end)

    -- Trading the carried row with Sinja.
    hideAll()
    KARTTEST.tradePartnerUnit = "raid5"
    tradeFrame.shown = true
    local before = #picks
    RaidSim.As(bramor, function() KARTTEST.FireEvent("TRADE_SHOW") end)
    KARTTEST.AdvanceTime(0.2)
    T.eq(#picks, before + 1, "TRADE_SHOW with the carried winner inserts the carried copy")
    T.eq(filled[1], LINK, "the copy sits in the first trade slot")
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    end)
    filled = {}
    tradeFrame.shown = false
    RaidSim.As(bramor, function() KARTTEST.FireEvent("TRADE_CLOSED") end)
    T.eq(status(keyA), "handed", "a completed trade marks the carried row handed")
    T.eq(status(keyB), "ready", "the current row is untouched")
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.State().tradeHanded == nil
            or bramor.KART.LC.State().tradeHanded[keyA] == nil, true,
            "the current session's handed set does not take the carried key")
    end)

    reload()
    T.is_nil(savedCarry()[keyA], "a handed row is not saved")
    T.is_nil(status(keyA), "the handed row stays gone after a reload")

    -- Session C: B is ended first, the usual order. B carries, A stays gone.
    hideAll()
    send({ kind = "CL_ENDED" })
    KARTTEST.AdvanceTime(600)
    local atC = GetServerTime()
    local keyC = open("carry-C", atC, { CORVIN })[1]
    rows = tradeRows()
    T.is_nil(rows[keyA], "the handed row stays gone after a third session")
    T.truthy(rows[keyB], "untraded award B carries into session C")
    T.truthy(rows[keyC], "award C is on the list")

    -- B expires four hours after its own kill, without a reload. C is still inside.
    hideAll()
    KARTTEST.AdvanceTime(atB + TRADE - GetServerTime())
    rows = tradeRows()
    T.is_nil(rows[keyB], "award B leaves four hours after its own kill")
    T.truthy(rows[keyC], "award C is still inside its window")
    RaidSim.As(bramor, function()
        T.eq(#bramor.KART.LCTrade.CarryExport(), 0, "the expired entry left the store")
    end)

    -- A test session is never carried, and is not the next session either.
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        local real = bramor.KART.LC.State()
        local fake = {}
        for k, v in pairs(real) do fake[k] = v end
        fake.test = true
        trade.CarryOn(fake, { sessionId = "carry-next", killedAt = GetServerTime() })
        T.eq(#trade.CarryExport(), 0, "a test session is not carried")
        trade.CarryOn(real, fake)
        T.eq(#trade.CarryExport(), 0, "a real session parked under a test is not carried")
        trade.CarryOn(real, { sessionId = "carry-next", killedAt = GetServerTime() })
        T.eq(#trade.CarryExport(), 1, "the same real session carries into a real next one")
        local current = trade.Shown().trade
        T.eq(#current, 1, "a carried row of the current session is not listed twice")
        trade.CarryInstall(nil)
    end)

    -- Handed while its own session is still in memory: a late event of that
    -- session reads it again and must not bring the row back.
    hideAll()
    local keyD = open("carry-D", GetServerTime(), { SINJA })[1]
    KARTTEST.AdvanceTime(600)
    open("carry-E", GetServerTime(), { ALRIC })
    T.truthy(tradeRows()[keyD], "award D is carried into E")
    T.eq(tradeWith("raid5"), 1, "trading Sinja inserts the carried D copy")
    completeTrade()
    T.eq(status(keyD), "handed", "the carried D row is handed")
    send({ kind = "CL_ENDED" }, "carry-D")
    -- The re-read drops handed entries, so the row leaves instead of coming back ready.
    T.is_nil(status(keyD), "a late event of D does not bring the handed row back")
    reload()
    T.is_nil(savedCarry()[keyD], "the handed D row is not saved")
    T.is_nil(status(keyD), "the handed D row stays gone after a reload")

    -- "Don't trade" (Max, 2026-12-24): right-click a carried row to leave it
    -- off this holder's list. A current row has no menu.
    hideAll()
    local keyF = open("carry-F", GetServerTime(), { SINJA })[1]
    KARTTEST.AdvanceTime(600)
    local keyG = open("carry-G", GetServerTime(), { CORVIN })[1]
    local skipLabel = bramor.KART.L.LC_TRADE_SKIP
    T.eq(type(skipLabel) == "string" and skipLabel ~= "LC_TRADE_SKIP", true, "the menu label is localised")
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        trade.Show()
        local carriedRow, currentRow
        for _, w in ipairs(trade.RowFrames()) do
            if w.carriedKey == keyF then carriedRow = w elseif w.carriedKey == nil then currentRow = w end
        end
        T.truthy(carriedRow, "the carried F row is painted with its key")
        T.truthy(currentRow, "the current G row is painted without a carried key")
        T.eq(type(carriedRow.status.tooltipText) == "string"
            and carriedRow.status.tooltipText:find(bramor.KART.L.LC_TRADE_SKIP_TIP, 1, true) ~= nil, true,
            "the carried row's tooltip names the right-click")
        KARTTEST.lastMenu = nil
        currentRow:GetScript("OnMouseUp")(currentRow, "RightButton")
        T.is_nil(KARTTEST.lastMenu, "a current row opens no menu")
        carriedRow:GetScript("OnMouseUp")(carriedRow, "RightButton")
        T.truthy(KARTTEST.lastMenu, "a carried row opens the menu")
        -- A repaint hands the pooled frame another drop while the menu is open.
        carriedRow.carriedKey = keyG
        T.eq(KARTTEST.ClickMenu(skipLabel), true, "the menu has Don't trade")
    end)
    local rowsF = tradeRows()
    T.is_nil(rowsF[keyF], "Don't trade removes the row the menu opened on")
    T.truthy(rowsF[keyG], "the row painted after the click is untouched")
    T.eq(tradeWith("raid5"), 0, "TRADE_SHOW does not insert a removed row")
    tradeFrame.shown = false
    RaidSim.As(bramor, function() KARTTEST.FireEvent("TRADE_CLOSED") end)
    send({ kind = "CL_ENDED" }, "carry-F")
    T.is_nil(tradeRows()[keyF], "a late event of F does not bring the removed row back")
    hideAll()
    send({ kind = "CL_ENDED" })
    KARTTEST.AdvanceTime(600)
    local keyH = open("carry-H", GetServerTime(), { false })[1]
    T.is_nil(tradeRows()[keyF], "the removed row stays gone after a third session")
    T.truthy(tradeRows()[keyG], "G carries into H")
    -- A note row repainted into a frame that held a carried row has no menu.
    RaidSim.As(bramor, function() bramor.KART.LCTrade.Show() end)
    send({ kind = "CL_GIVEN", dropKey = keyH, winnerGUID = SINJA, holderGUID = BRAMOR, awardedBy = MERRIT })
    send({ kind = "CL_HELD", dropKey = keyH, playerGUID = MERRIT, deadline = GetServerTime() + 4000 })
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        trade.Refresh()
        -- E is still carried from the D/E scenario, so G is the second frame.
        local frames = trade.RowFrames()
        local second = frames[2]
        T.eq(second and second.carriedKey, keyG, "the carried G row is the second frame")
        second:GetScript("OnMouseUp")(second, "RightButton")
        T.eq(KARTTEST.ClickMenu(skipLabel), true, "Don't trade on G")
        trade.Refresh()
        frames = trade.RowFrames()
        T.eq(#frames, 2, "E and the note row are left")
        T.eq(frames[2] == second, true, "the note row reuses G's frame")
        T.is_nil(second.carriedKey, "the note row in that frame has no carried key")
    end)
    reload()
    T.is_nil(savedCarry()[keyF], "the removed row is not saved")
    T.is_nil(tradeRows()[keyF], "the removed row stays gone after a reload")

    -- Guard: a carried row with no live session still trades. A test stop
    -- with nothing parked leaves this state.
    hideAll()
    RaidSim.As(bramor, function()
        bramor.KART.LC.Reset()
        bramor.KART.LCTrade.CarryInstall({ {
            dropKey = "carry-orphan", sessionId = "carry-gone", killedAt = GetServerTime(),
            itemID = ITEM, link = LINK, winnerGUID = SINJA, holderGUID = BRAMOR,
        } })
        T.is_nil(bramor.KART.LC.State(), "no session is live")
    end)
    T.eq(tradeWith("raid5"), 1, "TRADE_SHOW with no live session inserts the carried copy")
    completeTrade()
    T.eq(status("carry-orphan"), "handed", "the trade marks it handed")
    RaidSim.As(bramor, function() bramor.KART.LC.Reset() end)

    -- A carried copy given to the wrong person stays owed, also when its session is read again.
    hideAll()
    local keyW = open("wrong-A", GetServerTime(), { SINJA })[1]
    KARTTEST.AdvanceTime(600)
    open("wrong-B", GetServerTime(), { false })
    T.eq(tradeWith("raid3"), 0, "Corvin is owed nothing")
    RaidSim.As(bramor, function()
        _G.C_Container.PickupContainerItem(0, 1)
        _G.ClickTradeButton(1)
    end)
    completeTrade()
    T.eq(status(keyW), "ready", "a wrong trade leaves the carried row open")
    RaidSim.As(bramor, function()
        T.eq((bramor.KART.LC.State("wrong-A").tradeHanded or {})[keyW], CORVIN, "its session knows who has it")
    end)
    send({ kind = "CL_ENDED" }, "wrong-A")
    T.eq(status(keyW), "ready", "and so does a late event of its session")
    tradeWith("raid5")
    completeTrade()
    T.eq(status(keyW), "handed", "the right trade closes it")
    KARTTEST.AdvanceTime(600)
    open("wrong-C", GetServerTime(), { false })
    T.is_nil(status(keyW), "and the next session does not list it")

    -- The bar that × left does not outlive its session: the next award opens full.
    local function isBar()
        local bar
        RaidSim.As(bramor, function() bar = bramor.KART.LCTrade.Minimized() end)
        return bar
    end
    local function clickClose()
        RaidSim.As(bramor, function() bramor.KART.LCTrade.Frame().close:Click() end)
    end
    hideAll()
    open("bar-A", GetServerTime(), { SINJA })
    clickClose()
    T.eq(tradeShown(bramor) and isBar(), true, "× leaves the bar over an open handoff")
    KARTTEST.AdvanceTime(600)
    local keysBar = open("bar-B", GetServerTime(), { false, false })
    T.eq(isBar(), true, "a new session without an award leaves the bar")
    give(keysBar[1], ALRIC)
    T.eq(tradeShown(bramor) and not isBar(), true, "the first award of the next session opens it full")
    clickClose()
    give(keysBar[2], CORVIN)
    T.eq(isBar(), true, "a second award of the same session leaves the bar")
end, debug.traceback)

local spent = os.clock() - started
print(string.format("lc-trade-carry %.4fs", spent))
T.truthy(spent < 5, "the carry test stays under five seconds")
restore()
if not ok then error(err, 0) end
