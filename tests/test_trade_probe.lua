-- Passive trade reading. It records what the client already shows.
-- It does not call a trade function or write a Blizzard frame.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local HUNG = "KART: Handel hängt – Daten gespeichert (/reload sichert sie)"

local function source()
    local handle = assert(io.open("TradeProbe.lua", "r"))
    local text = handle:read("*a")
    handle:close()
    return text
end

local function forbidden(text, name)
    T.eq(text:find(name, 1, true), nil, "the probe does not use " .. name)
end

local sim, bramor = F.NewRaid({ "LootCouncilProbe.lua" })
local frame
local shown = true
local lines = {}
local realPrint = print

local function capture()
    lines = {}
    _G.print = function(...)
        lines[#lines + 1] = tostring((...))
    end
end

local function release()
    _G.print = realPrint
end

local function fire(event, a, b)
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent(event, a, b)
    end)
end

local function ring()
    local store = bramor.env.KART_Probe
    return type(store) == "table" and store.trade or nil
end

local function lastEntry()
    local list = ring()
    local session = list and list[#list]
    local entries = session and session.entries
    return session, entries and entries[#entries]
end

local ok, err = xpcall(function()
    local text = source()
    forbidden(text, "hooksecurefunc")
    forbidden(text, "CloseTrade")
    forbidden(text, "AcceptTrade")
    forbidden(text, "CancelTrade")
    forbidden(text, "InitiateTrade")
    forbidden(text, "ClickTradeButton")
    forbidden(text, "PickupContainerItem")
    forbidden(text, "SetAttribute")
    T.truthy(text:find("issecurevariable", 1, true), "the probe reads whether acceptState is secure")
    local coreHandle = assert(io.open("Core.lua", "r"))
    local core = coreHandle:read("*a")
    coreHandle:close()
    local panelHandle = assert(io.open("LootCouncilPanel.lua", "r"))
    local panel = panelHandle:read("*a")
    panelHandle:close()
    T.truthy(core:find("TradeProbe.Command", 1, true), "the slash handler asks the trade probe")
    T.truthy(panel:find("TradeProbe.Command", 1, true), "the sim slash asks the trade probe")

    RaidSim.As(bramor, function()
        frame = CreateFrame("Frame")
        function frame:IsShown() return shown end
        frame.acceptState = 3
        bramor.env.TradeFrame = frame
        bramor.env.TradeFrameTradeButton = { IsEnabled = function() return false end }
        bramor.env.TradeFrameCancelButton = { IsEnabled = function() return nil end }
        bramor.env.issecurevariable = function(obj, key)
            T.eq(obj, frame, "the secure check reads the trade frame")
            T.eq(key, "acceptState", "the secure check reads acceptState")
            return true, "KART"
        end
        bramor.env.RCLootCouncil = {
            isMasterLooter = true,
            Getdb = function() return { blockTradesInVoting = true } end,
            GetActiveModule = function(_, name)
                if name ~= "votingframe" then return nil end
                return { IsActive = function() return true end }
            end,
        }
        bramor.env.KART_Settings.kartCouncilActive = false
        bramor.env.KART_Probe = nil
    end)

    T.eq(bramor.KART.L.PROBE_TRADE_HUNG, HUNG, "the German line is the stuck-trade sentence")

    capture()
    fire("TRADE_SHOW")
    release()
    T.eq(frame.acceptState, 3, "a show does not write acceptState")
    local session, entry = lastEntry()
    T.eq(type(session), "table", "a show opens a trade")
    T.eq(entry.event, "TRADE_SHOW", "the first entry is the show")
    T.eq(entry.shown, true, "the frame is shown")
    T.eq(entry.acceptState, 3, "the entry stores acceptState")
    T.eq(entry.enabled, false, "the trade button is disabled")
    T.eq(entry.cancelEnabled, false, "a nil enabled answer is off")
    T.eq(entry.secure, true, "acceptState is secure")
    T.eq(entry.taint, "KART", "the taint name is stored")
    T.eq(entry.voting, true, "the voting frame is active")
    T.eq(entry.masterLooter, true, "this client is the master looter")
    T.eq(entry.blockTrades, true, "block trades in voting is on")
    T.eq(entry.council, false, "the council switch is off")
    T.eq(#lines, 0, "an ordinary show stays quiet")

    fire("UI_INFO_MESSAGE", 1, "You cannot do that right now.")
    T.eq(#ring()[1].entries, 1, "a message that is not about a trade is skipped")

    fire("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    entry = select(2, lastEntry())
    T.eq(entry.event, "UI_INFO_MESSAGE", "a trade-complete info is stored")
    T.eq(entry.code, _G.LE_GAME_ERR_TRADE_COMPLETE, "the info code is stored")
    T.eq(entry.hung, nil, "a completed trade is not a hang")

    capture()
    fire("UI_ERROR_MESSAGE", 9, "Ihr handelt bereits")
    release()
    session, entry = lastEntry()
    T.eq(entry.event, "UI_ERROR_MESSAGE", "the already-trading error is stored")
    T.eq(entry.hung, true, "that error marks the entry")
    T.eq(session.hung, true, "that error marks the trade")
    T.eq(lines[#lines], HUNG, "the chat line names the stuck trade")

    capture()
    fire("UI_ERROR_MESSAGE", 9, "Ihr seid bereits im Handel")
    release()
    T.eq(#lines, 0, "a second hang in the same trade does not print again")
    entry = select(2, lastEntry())
    T.eq(entry.hung, true, "the second phrase is marked too")

    fire("ADDON_ACTION_BLOCKED", "RCLootCouncil", "AcceptTrade")
    entry = select(2, lastEntry())
    T.eq(entry.event, "ADDON_ACTION_BLOCKED", "a blocked action is stored")
    T.eq(entry.addon, "RCLootCouncil", "the blocked addon is stored")
    T.eq(entry.fn, "AcceptTrade", "the blocked function is stored")
    T.eq(frame.acceptState, 3, "recording a block does not write acceptState")

    fire("TRADE_SHOW")
    shown = true
    capture()
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(2.9)
    release()
    entry = select(2, lastEntry())
    T.eq(entry.event, "TRADE_CLOSED", "the close is stored")
    T.eq(entry.hung, nil, "two seconds is not yet a hang")
    capture()
    KARTTEST.AdvanceTime(0.2)
    release()
    entry = select(2, lastEntry())
    T.eq(entry.hung, true, "three seconds of a visible frame is a hang")
    T.eq(lines[#lines], HUNG, "the timer says the trade is stuck")

    local count = #ring()
    fire("TRADE_SHOW")
    shown = true
    fire("TRADE_CLOSED")
    shown = false
    KARTTEST.AdvanceTime(3)
    session = ring()[#ring()]
    T.eq(session.hung, nil, "a frame that hides is not a hang")
    T.eq(#ring(), count + 1, "the next show is the next trade")

    local first = ring()[1]
    for n = 1, 21 do fire("TRADE_SHOW") end
    T.eq(#ring(), 20, "the ring keeps twenty trades")
    T.eq(ring()[1] == first, false, "the oldest trade drops off")

    fire("TRADE_SHOW")
    for n = 1, 61 do fire("TRADE_PLAYER_ITEM_CHANGED", n) end
    session = ring()[#ring()]
    T.eq(#session.entries, 60, "one trade keeps sixty entries")
    T.eq(session.entries[1].event, "TRADE_PLAYER_ITEM_CHANGED", "the show drops off after sixty")

    local kept = ring()
    capture()
    RaidSim.As(bramor, function() bramor.KART.LCProbe.Run() end)
    release()
    T.eq(bramor.env.KART_Probe.trade, kept, "the client reading keeps the trade ring")
    T.eq(type(bramor.env.KART_Probe.tradeLine), "table", "the tooltip reading has its own field")
    T.eq(lines[#lines], bramor.KART.L.PROBE_SAVED, "the client reading still says it saved")

    capture()
    RaidSim.As(bramor, function()
        bramor.KART.TradeProbe.Command("probe trade off")
    end)
    release()
    T.eq(bramor.env.KART_Probe.tradeOff, true, "the slash turns the reading off")
    T.eq(lines[#lines], bramor.KART.L.PROBE_TRADE_OFF, "off says so")
    local frozen = #ring()
    fire("TRADE_SHOW")
    T.eq(#ring(), frozen, "off records nothing")
    capture()
    RaidSim.As(bramor, function()
        bramor.KART.TradeProbe.Command("probe trade on")
    end)
    release()
    T.eq(bramor.env.KART_Probe.tradeOff, nil, "on clears the switch")
    local before = ring()[#ring()]
    fire("TRADE_SHOW")
    T.eq(#ring(), frozen, "on still keeps twenty trades")
    T.eq(ring()[#ring()] == before, false, "on records again")

    RaidSim.As(bramor, function() bramor.KART.LCProbe.Run() end)
    T.eq(bramor.env.KART_Probe.tradeOff, nil, "a client reading does not turn the trade reading off")
end, debug.traceback)

release()
shown = false
if sim and sim.Shutdown then sim:Shutdown() end
if not ok then error(err) end
