-- Passive trade reading. It records what the client already shows.
-- It does not call a trade function or write a Blizzard frame.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local HUNG = "KART: Handel hängt – Daten gespeichert (/reload sichert sie)"
local HELP = "KART: /kart probe trade off schaltet ab. /kart probe trade on schaltet an."
local GLOBALS = {
    "TradeFrame_OnHide",
    "TradeFrameCancelButton_OnClick",
    "HideUIPanel",
    "CloseTrade",
    "AcceptTrade",
    "CancelTradeAccept",
}

local function source()
    local handle = assert(io.open("TradeProbe.lua", "r"))
    local text = handle:read("*a")
    handle:close()
    return text
end

local function forbidden(text, name)
    T.eq(text:find(name, 1, true), nil, "the probe does not call " .. name)
end

local sim, bramor = F.NewRaid({ "LootCouncilProbe.lua" })
local frame
local shown = true
local lines = {}
local realPrint = print
local button = { GetName = function() return "TradeFrameTradeButton" end }
local cover = { GetDebugName = function() return "RCLootCouncilFrame" end }
local foci = { button }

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

local function hears(event)
    local n = 0
    for i = 1, #KARTTEST.eventFrames do
        local reg = KARTTEST.eventFrames[i]
        if reg.owner == "Bramor" and reg.event == event then n = n + 1 end
    end
    return n
end

local function probeFrame()
    for i = 1, #KARTTEST.eventFrames do
        local reg = KARTTEST.eventFrames[i]
        if reg.owner == "Bramor" and reg.event == "TRADE_UPDATE" then return reg.frame end
    end
    return nil
end

local function sample(elapsed)
    local pf = probeFrame()
    local handler = pf and pf:GetScript("OnUpdate")
    if not handler then return false end
    RaidSim.As(bramor, function() handler(pf, elapsed or 0.25) end)
    return true
end

local function hasFocus(session)
    local entries = session and session.entries
    if type(entries) ~= "table" then return false end
    for i = 1, #entries do
        if entries[i].event == "MOUSE_FOCUS" then return true end
    end
    return false
end

local preciseClock = _G.GetTimePreciseSec

local function globalsOk(entry, note)
    T.eq(type(entry.globals), "table", note .. " reads the trade functions")
    for i = 1, #GLOBALS do
        local name = GLOBALS[i]
        T.eq(type(entry.globals[name]), "table", note .. " reads " .. name)
    end
    T.eq(entry.globals.CloseTrade.secure, false, note .. " records an insecure trade close")
    T.eq(entry.globals.CloseTrade.taint, "RCLootCouncil", note .. " records the tainting addon")
    T.eq(entry.globals.HideUIPanel.secure, true, note .. " records a secure panel hide")
    T.eq(entry.globals.AcceptTrade.taint, "RCLootCouncil", note .. " records the accept taint")
    T.eq(entry.globals.CancelTradeAccept.secure, false, note .. " records the accept-cancel taint")
end

local ok, err = xpcall(function()
    local text = source()
    forbidden(text, "hooksecurefunc")
    forbidden(text, "CloseTrade(")
    forbidden(text, "AcceptTrade(")
    forbidden(text, "CancelTrade(")
    forbidden(text, "InitiateTrade")
    forbidden(text, "ClickTradeButton")
    forbidden(text, "PickupContainerItem")
    forbidden(text, "SetAttribute")
    T.truthy(text:find("issecurevariable", 1, true), "the probe reads whether acceptState is secure")
    T.truthy(text:find("GetMouseFoci", 1, true), "the probe reads the frame under the mouse")
    T.truthy(text:find("UnregisterEvent", 1, true), "off unregisters the events")
    T.truthy(text:find('RegisterEvent("ADDON_LOADED")', 1, true),
        "the probe binds after the addon has loaded")
    T.eq(text:find("if Watching() then Bind(true) end", 1, true), nil,
        "the file load does not bind before saved variables exist")
    T.truthy(text:find("IsForbidden", 1, true), "the probe skips a forbidden mouse frame")
    T.eq(text:find("nestedClose", 1, true), nil, "a nested close is not a sticky flag")
    T.truthy(text:find("GetTimePreciseSec", 1, true), "the probe measures a nested close with a precise clock")
    T.truthy(text:find("NEST_GAP", 1, true), "the nested window is one named gap")
    T.truthy(text:find("seenShown", 1, true), "a hang waits until the frame was seen shown")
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
        bramor.env.GetMouseFoci = function() return foci end
        bramor.env.issecurevariable = function(obj, key)
            if type(obj) == "string" and key == nil then
                if obj == "CloseTrade" or obj == "AcceptTrade" or obj == "CancelTradeAccept" then
                    return false, "RCLootCouncil"
                end
                return true
            end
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
    T.eq(bramor.KART.L.PROBE_TRADE_HELP, HELP, "the German help names both switches")
    T.eq(hears("TRADE_UPDATE"), 0, "the file load does not register a trade event")
    fire("ADDON_LOADED", "RCLootCouncil")
    T.eq(hears("TRADE_UPDATE"), 0, "another addon's load does not start the reading")
    fire("ADDON_LOADED", "KeineAhnungRaidTools")
    T.eq(hears("TRADE_UPDATE"), 1, "TRADE_UPDATE is part of the reading")

    shown = false
    fire("ADDON_ACTION_BLOCKED", "RCLootCouncil", "AcceptTrade")
    T.eq(bramor.env.KART_Probe, nil, "a block outside a trade is dropped")

    shown = true
    local old = { secret = true, line = "You may trade this item", secrets = 1 }
    bramor.env.KART_Probe = { trade = old }
    capture()
    fire("TRADE_SHOW")
    release()
    T.eq(bramor.env.KART_Probe.tradeLine, old, "an old tooltip reading moves to tradeLine")
    T.eq(old.line, "You may trade this item", "the moved reading stays intact")
    T.eq(frame.acceptState, 3, "a show does not write acceptState")
    local session = ring()[1]
    local entry = session.show
    T.eq(type(entry), "table", "a show keeps its own snapshot")
    T.eq(#session.entries, 0, "the show sits outside the entry cap")
    T.eq(entry.event, "TRADE_SHOW", "the snapshot is the show")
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
    globalsOk(entry, "the show")
    T.eq(#lines, 0, "an ordinary show stays quiet")

    fire("UI_INFO_MESSAGE", 1, "You cannot do that right now.")
    T.eq(#session.entries, 0, "a message that is not about a trade is skipped")

    fire("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "Trade complete.")
    entry = select(2, lastEntry())
    T.eq(entry.event, "UI_INFO_MESSAGE", "a trade-complete info is stored")
    T.eq(entry.code, _G.LE_GAME_ERR_TRADE_COMPLETE, "the info code is stored")
    T.eq(entry.hung, nil, "a completed trade is not a hang")
    T.eq(entry.globals, nil, "an ordinary entry does not read the trade functions")

    capture()
    fire("UI_ERROR_MESSAGE", 9, "Ihr handelt bereits")
    release()
    session, entry = lastEntry()
    T.eq(entry.event, "UI_ERROR_MESSAGE", "the already-trading error is stored")
    T.eq(entry.hung, true, "that error marks the entry")
    T.eq(session.hung, true, "that error marks the trade")
    T.eq(lines[#lines], HUNG, "the chat line names the stuck trade")
    globalsOk(entry, "the error hang")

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

    _G.LE_GAME_ERR_ALREADY_TRADING = 77
    fire("TRADE_SHOW")
    capture()
    fire("UI_ERROR_MESSAGE", 77, "You cannot do that right now.")
    release()
    entry = select(2, lastEntry())
    T.eq(entry.hung, true, "the already-trading code marks a hang without the text")
    T.eq(entry.code, 77, "the already-trading code is stored")
    T.eq(lines[#lines], HUNG, "the code hang says the trade is stuck")
    globalsOk(entry, "the code hang")

    fire("TRADE_SHOW")
    shown = true
    capture()
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(2.9)
    release()
    entry = select(2, lastEntry())
    T.eq(entry.event, "TRADE_CLOSED", "the close is stored")
    T.eq(entry.hung, nil, "two seconds is not yet a hang")
    T.eq(entry.globals, nil, "a close is not a hang yet")
    capture()
    KARTTEST.AdvanceTime(0.2)
    release()
    T.eq(entry.hung, true, "three seconds of a visible frame is a hang")
    T.eq(lines[#lines], HUNG, "the timer says the trade is stuck")
    globalsOk(entry, "the timer hang")

    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    local superseded = select(2, lastEntry())
    -- A tenth of a second is past the 0.05s window, so this show is the next trade.
    KARTTEST.AdvanceTime(0.1)
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(3)
    T.eq(superseded.hung, nil, "a new show cancels the hang timer")

    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    local earlier = select(2, lastEntry())
    fire("TRADE_CLOSED")
    local later = select(2, lastEntry())
    capture()
    KARTTEST.AdvanceTime(3)
    release()
    T.eq(earlier.hung, nil, "a later close replaces the hang timer")
    T.eq(later.hung, true, "the later close is the hang")
    T.eq(lines[#lines], HUNG, "one close prints one hang line")

    local count = #ring()
    fire("TRADE_SHOW")
    shown = true
    fire("TRADE_CLOSED")
    shown = false
    KARTTEST.AdvanceTime(3)
    session = ring()[#ring()]
    T.eq(session.hung, nil, "a frame that hides after a close is not a second hang")
    T.eq(#ring(), count + 1, "the next show is the next trade")

    shown = true
    fire("TRADE_SHOW")
    T.eq(sample(0.25), true, "the sampler is running")
    shown = false
    capture()
    T.eq(sample(0.25), true, "the sampler sees the hide")
    release()
    session = ring()[#ring()]
    T.eq(session.hung, nil, "the hide waits one second for a close")
    T.eq(#lines, 0, "the waiting hide stays quiet")
    capture()
    KARTTEST.AdvanceTime(1)
    T.eq(sample(0.25), true, "the sampler checks the hide again")
    release()
    entry = select(2, lastEntry())
    T.eq(entry.event, "HIDDEN", "a hide without a close is its own entry")
    T.eq(entry.hung, true, "a hide without a close is a hang")
    T.eq(session.hung, true, "that hang marks the trade")
    T.eq(lines[#lines], HUNG, "the silent hide says the trade is stuck")
    globalsOk(entry, "the silent hide")
    T.eq(session.show.event, "TRADE_SHOW", "the show snapshot survives the hide")

    shown = true
    fire("TRADE_SHOW")
    T.eq(sample(0.25), true, "the next trade samples while it is shown")
    shown = false
    T.eq(sample(0.25), true, "the next hide is noticed")
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(1)
    sample(0.25)
    session = ring()[#ring()]
    T.eq(session.hung, nil, "a close within one second is not a silent hide")

    -- HIDE_GRACE is 1. Half a second stays quiet, so a grace of 0 goes red.
    shown = true
    fire("TRADE_SHOW")
    T.eq(sample(0.25), true, "the grace trade samples while it is shown")
    shown = false
    T.eq(sample(0.25), true, "the grace trade notices the hide")
    session = ring()[#ring()]
    T.eq(session.hung, nil, "the first hidden sample is not a hang")
    capture()
    KARTTEST.AdvanceTime(0.5)
    T.eq(sample(0.25), true, "half a second is not the hide grace")
    release()
    T.eq(session.hung, nil, "half a second of hiding is not a hang")
    T.eq(#lines, 0, "half a second of hiding stays quiet")
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(3)
    T.eq(session.hung, nil, "a close after half a second is not a hang")

    -- The close has to arrive with no show on the books. An older trade would
    -- take the close as its own.
    bramor.env.KART_Probe.trade = {}
    local traded = #ring()
    shown = false
    capture()
    fire("TRADE_CLOSED")
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(3)
    release()
    T.eq(#ring(), traded + 1, "a close before the show still records one trade")
    session = ring()[#ring()]
    T.eq(session.blocked, true, "a close before the show is blocked")
    T.eq(session.hung, nil, "a blocked trade does not hang")
    entry = select(2, lastEntry())
    T.eq(entry.event, "TRADE_CLOSED", "the early close is stored")
    T.eq(entry.blocked, true, "the early close is marked blocked")
    T.eq(entry.hung, nil, "the early close is not a hang")
    T.eq(#lines, 0, "a blocked trade stays quiet")

    shown = true
    capture()
    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(3)
    release()
    session = ring()[#ring()]
    T.eq(session.blocked, true, "a close in the same moment as its show is blocked")
    T.eq(session.entries[#session.entries].blocked, true, "that close is marked blocked")
    T.eq(session.hung, true, "the normal order still hangs")
    T.eq(lines[#lines], HUNG, "the normal order still says the trade is stuck")

    shown = true
    fire("TRADE_SHOW")
    local finished = ring()[#ring()]
    shown = false
    fire("TRADE_CLOSED")
    local keptClose = finished.entries[#finished.entries]
    local keptEnd = finished.ended
    local keptSeen = finished.seen
    local priorShow = finished.show
    local keptCount = #finished.entries
    KARTTEST.AdvanceTime(2)
    capture()
    fire("TRADE_CLOSED")
    local moved = finished.entries[#finished.entries]
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    KARTTEST.AdvanceTime(1)
    sample(0.25)
    KARTTEST.AdvanceTime(1)
    sample(0.25)
    release()
    T.eq(session.blocked, true, "a nested close after an earlier trade is blocked")
    T.eq(session.hung, nil, "a nested close after an earlier trade does not hang")
    T.eq(session.entries[#session.entries], moved, "the nested close moves onto the new trade")
    T.eq(moved.blocked, true, "the moved close is marked blocked")
    T.eq(moved.event, "TRADE_CLOSED", "the moved entry is the close")
    T.eq(finished.ended, keptEnd, "the earlier trade keeps its end")
    T.eq(finished.seen, keptSeen, "the earlier trade keeps its last event")
    T.eq(finished.show, priorShow, "the earlier trade keeps its show")
    T.eq(#finished.entries, keptCount, "the earlier trade loses the nested close")
    T.eq(finished.entries[#finished.entries], keptClose, "the earlier close stays put")
    T.eq(finished.hung, nil, "the earlier trade is not marked by the nested close")
    T.eq(#lines, 0, "a nested close after an earlier trade stays quiet")

    shown = true
    capture()
    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(3)
    release()
    session = ring()[#ring()]
    T.eq(session.blocked, true, "a close in the same moment as its show is blocked after an earlier trade")
    T.eq(session.hung, true, "a show before the close still hangs after an earlier trade")
    T.eq(#finished.entries, keptCount, "the earlier trade is not rewritten")
    T.eq(finished.entries[#finished.entries], keptClose, "the earlier close is not moved")
    T.eq(finished.ended, keptEnd, "the earlier end is not rewritten")
    T.eq(lines[#lines], HUNG, "the normal order still says the trade is stuck")

    bramor.env.KART_Probe.trade = {}
    shown = false
    fire("TRADE_CLOSED")
    T.eq(ring()[#ring()].show, nil, "a close with no show does not invent one")
    KARTTEST.AdvanceTime(2)
    shown = true
    capture()
    fire("TRADE_SHOW")
    -- Past the nested window, so the assertion is about the old close alone.
    KARTTEST.AdvanceTime(0.2)
    fire("TRADE_CLOSED")
    KARTTEST.AdvanceTime(3)
    release()
    session = ring()[#ring()]
    T.eq(session.blocked, nil, "an old close does not block a later trade")
    T.eq(session.hung, true, "the later trade still hangs")
    T.eq(lines[#lines], HUNG, "the later trade still says it is stuck")

    shown = true
    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    fire("TRADE_CLOSED")
    local doubled = ring()[#ring()]
    local doubledCount = #doubled.entries
    local doubledClose = doubled.entries[doubledCount]
    KARTTEST.AdvanceTime(2)
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    T.eq(session.blocked, nil, "a later show is not blocked by a double close")
    T.eq(#doubled.entries, doubledCount, "both closes stay on the finished trade")
    T.eq(doubled.entries[doubledCount], doubledClose, "the second close stays put")

    bramor.env.KART_Probe.trade = {}
    shown = false
    capture()
    fire("TRADE_CLOSED")
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    T.eq(session.blocked, true, "a close before the show is blocked")
    T.eq(sample(0.25), true, "the sampler runs on a blocked trade")
    KARTTEST.AdvanceTime(1)
    T.eq(sample(0.25), true, "the sampler checks a blocked trade that stays hidden")
    release()
    T.eq(session.hung, nil, "a blocked trade that was never shown does not hang")
    T.eq(hasFocus(session), false, "a blocked trade that was never shown has no mouse frame")
    T.eq(#lines, 0, "a blocked trade that was never shown stays quiet")

    shown = true
    foci[1] = button
    fire("TRADE_UPDATE")
    T.eq(sample(0.25), true, "a trade update starts the sampler again")
    T.eq(hasFocus(session), true, "the re-shown trade records the mouse frame")
    shown = false
    T.eq(sample(0.25), true, "the re-shown trade notices the hide")
    capture()
    KARTTEST.AdvanceTime(1)
    T.eq(sample(0.25), true, "the re-shown trade checks the hide again")
    release()
    entry = select(2, lastEntry())
    T.eq(entry.event, "HIDDEN", "a blocked trade that hides after it was shown records the hide")
    T.eq(entry.hung, true, "a blocked trade that hides after it was shown hangs")
    T.eq(session.hung, true, "that hang marks the blocked trade")
    T.eq(lines[#lines], HUNG, "the re-shown trade says it is stuck")
    T.eq(hasFocus(session), true, "the mouse frame is still stored after the hang")

    shown = true
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.04)
    fire("TRADE_CLOSED")
    T.eq(ring()[#ring()].blocked, true, "a close within 0.05s of the show is blocked")

    KARTTEST.AdvanceTime(0.2)
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.2)
    fire("TRADE_CLOSED")
    session = ring()[#ring()]
    T.eq(session.blocked, nil, "a close 0.2s after the show is not blocked")
    entry = session.entries[#session.entries]
    KARTTEST.AdvanceTime(0.2)
    fire("TRADE_SHOW")
    T.eq(ring()[#ring()].blocked, nil, "a show 0.2s after a close is not blocked")
    T.eq(session.entries[#session.entries], entry, "a close 0.2s later stays on its trade")

    _G.GetTimePreciseSec = nil
    shown = true
    fire("TRADE_SHOW")
    KARTTEST.AdvanceTime(0.04)
    fire("TRADE_CLOSED")
    T.eq(ring()[#ring()].blocked, nil, "without a precise clock a later tick is not blocked")
    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    T.eq(ring()[#ring()].blocked, true, "without a precise clock the same tick is blocked")
    _G.GetTimePreciseSec = preciseClock
    KARTTEST.AdvanceTime(0.2)

    -- The show cancels the close's timer. The hang exists only when it is armed again.
    bramor.env.KART_Probe.trade = {}
    shown = true
    capture()
    fire("TRADE_CLOSED")
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    T.eq(session.blocked, true, "a close in the same moment stays blocked while the frame is up")
    KARTTEST.AdvanceTime(3)
    release()
    T.eq(session.hung, true, "three seconds of a visible blocked trade is a hang")
    T.eq(lines[#lines], HUNG, "a visible blocked trade says it is stuck")

    -- The close is this trade's own. Esc hides it later, with no second close.
    shown = true
    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    session = ring()[#ring()]
    T.eq(session.blocked, true, "a close in the same moment as its show is blocked")
    fire("TRADE_UPDATE")
    T.eq(sample(0.25), true, "the trade update samples the blocked trade")
    shown = false
    T.eq(sample(0.25), true, "escape hides the frame")
    T.eq(session.hung, nil, "escape waits one second")
    capture()
    KARTTEST.AdvanceTime(1)
    T.eq(sample(0.25), true, "the hide grace elapses without a close")
    release()
    entry = select(2, lastEntry())
    T.eq(entry.event, "HIDDEN", "escape without a close records the hide")
    T.eq(session.hung, true, "escape without a close hangs the trade")
    T.eq(lines[#lines], HUNG, "escape without a close says the trade is stuck")

    shown = true
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    local before = #session.entries
    T.eq(sample(0.1), true, "a short tick reaches the sampler")
    T.eq(#session.entries, before, "the sampler waits a quarter second")
    T.eq(sample(0.2), true, "the quarter second elapses")
    entry = select(2, lastEntry())
    T.eq(entry.event, "MOUSE_FOCUS", "a new frame under the mouse is stored")
    T.eq(entry.focus, "TradeFrameTradeButton", "the top focus is stored by name")
    T.eq(entry.globals, nil, "a mouse sample is not a hang")
    local focused = #session.entries
    T.eq(sample(0.25), true, "the same frame is sampled again")
    T.eq(#session.entries, focused, "the same frame is written once")
    foci[1] = cover
    T.eq(sample(0.25), true, "a changed frame is sampled")
    entry = select(2, lastEntry())
    T.eq(entry.focus, "RCLootCouncilFrame", "a nameless frame uses its debug name")
    local secretName = "SecretCover"
    KARTTEST.secretValues[secretName] = true
    foci[1] = { GetName = function() return secretName end }
    T.eq(sample(0.25), true, "a secret focus is sampled")
    KARTTEST.secretValues[secretName] = nil
    T.eq(#session.entries, focused + 1, "a secret focus name is not stored")
    foci[1] = {
        IsForbidden = function() return true end,
        GetName = function() return "ForbiddenFrame" end,
    }
    local guarded = #session.entries
    T.eq(sample(0.25), true, "a forbidden focus is sampled")
    T.eq(#session.entries, guarded, "a forbidden focus is not stored")
    foci[1] = {
        IsForbidden = function() error("forbidden blew up") end,
        GetName = function() return "BlewUp" end,
    }
    T.eq(sample(0.25), true, "a focus check that throws is sampled")
    T.eq(#session.entries, guarded, "a focus check that throws is not stored")
    foci[1] = { GetName = function() return "PlainFrame" end }
    T.eq(sample(0.25), true, "a focus without IsForbidden is sampled")
    entry = select(2, lastEntry())
    T.eq(entry.focus, "PlainFrame", "a focus without IsForbidden is stored")
    foci[1] = button

    fire("TRADE_UPDATE")
    entry = select(2, lastEntry())
    T.eq(entry.event, "TRADE_UPDATE", "a trade update is stored")
    T.eq(entry.shown, true, "the update records that the frame is shown")

    local prevShown = frame.IsShown
    frame.IsShown = function() return true end
    KARTTEST.secretValues[true] = true
    local ran, boom = pcall(function() fire("TRADE_UPDATE") end)
    KARTTEST.secretValues[true] = nil
    frame.IsShown = prevShown
    if not ran then error(boom) end
    entry = select(2, lastEntry())
    T.eq(entry.event, "TRADE_UPDATE", "a secret shown answer still stores the update")
    T.eq(entry.shown, false, "a secret shown answer is not stored as shown")

    shown = true
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    fire("TRADE_CLOSED")
    shown = false
    local blocked = #session.entries
    KARTTEST.AdvanceTime(10)
    fire("ADDON_ACTION_BLOCKED", "RCLootCouncil", "HideUIPanel")
    T.eq(#session.entries, blocked + 1, "a block within ten seconds stays")
    T.eq(session.entries[#session.entries].fn, "HideUIPanel", "the late block names the function")
    KARTTEST.AdvanceTime(0.1)
    fire("ADDON_ACTION_FORBIDDEN", "RCLootCouncil", "CloseTrade")
    T.eq(#session.entries, blocked + 1, "a block after ten seconds is dropped")

    shown = true
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    T.eq(session.ended, nil, "an open trade has not ended")
    shown = false
    local openBlocks = #session.entries
    KARTTEST.AdvanceTime(10)
    fire("ADDON_ACTION_BLOCKED", "RCLootCouncil", "HideUIPanel")
    T.eq(#session.entries, openBlocks + 1,
        "a block ten seconds after the last event stays without a close")
    KARTTEST.AdvanceTime(0.1)
    fire("ADDON_ACTION_FORBIDDEN", "RCLootCouncil", "CloseTrade")
    T.eq(#session.entries, openBlocks + 1,
        "a block after ten seconds is dropped without a close")

    shown = true
    fire("TRADE_SHOW")
    fire("TRADE_CLOSED")
    session = ring()[#ring()]
    session.seen = nil
    shown = false
    local aged = #session.entries
    fire("ADDON_ACTION_BLOCKED", "RCLootCouncil", "HideUIPanel")
    T.eq(#session.entries, aged + 1, "a saved row without a stamp uses the close time")
    KARTTEST.AdvanceTime(10.1)
    fire("ADDON_ACTION_FORBIDDEN", "RCLootCouncil", "CloseTrade")
    T.eq(#session.entries, aged + 1, "the close time still expires after ten seconds")

    shown = true
    fire("TRADE_SHOW")
    session = ring()[#ring()]
    T.eq(session.ended, nil, "the window is open when the client reloads")
    fire("ADDON_LOADED", "KeineAhnungRaidTools")
    T.eq(session.ended, "reload", "a reload closes an open trade")
    shown = false
    local reloaded = #session.entries
    fire("ADDON_ACTION_BLOCKED", "RCLootCouncil", "HideUIPanel")
    T.eq(#session.entries, reloaded + 1, "a block just after reload still belongs to the trade")
    KARTTEST.AdvanceTime(10.1)
    fire("ADDON_ACTION_FORBIDDEN", "RCLootCouncil", "CloseTrade")
    T.eq(#session.entries, reloaded + 1, "a reload does not keep blocks forever")

    local first = ring()[1]
    for _ = 1, 21 do fire("TRADE_SHOW") end
    T.eq(#ring(), 20, "the ring keeps twenty trades")
    T.eq(ring()[1] == first, false, "the oldest trade drops off")

    fire("TRADE_SHOW")
    local keptShow = ring()[#ring()].show
    for _ = 1, 61 do fire("TRADE_PLAYER_ITEM_CHANGED") end
    session = ring()[#ring()]
    T.eq(session.show, keptShow, "the show snapshot is never pushed out")
    T.eq(#session.entries, 60, "one trade keeps sixty entries")
    T.eq(session.entries[1].event, "TRADE_PLAYER_ITEM_CHANGED", "the oldest entry drops off")

    local kept = ring()
    capture()
    RaidSim.As(bramor, function() bramor.KART.LCProbe.Run() end)
    release()
    T.eq(bramor.env.KART_Probe.trade, kept, "the client reading keeps the trade ring")
    T.eq(type(bramor.env.KART_Probe.tradeLine), "table", "the tooltip reading has its own field")
    T.eq(lines[#lines], bramor.KART.L.PROBE_SAVED, "the client reading still says it saved")

    local probe = probeFrame()
    T.eq(type(probe:GetScript("OnUpdate")), "function", "a shown trade samples the mouse")
    capture()
    RaidSim.As(bramor, function()
        bramor.KART.TradeProbe.Command("probe trade off")
    end)
    release()
    T.eq(bramor.env.KART_Probe.tradeOff, true, "the slash turns the reading off")
    T.eq(lines[#lines], bramor.KART.L.PROBE_TRADE_OFF, "off says so")
    T.eq(hears("TRADE_UPDATE"), 0, "off drops the trade events")
    T.eq(probe:GetScript("OnUpdate"), nil, "off stops the sampler")
    local frozen = #ring()
    fire("TRADE_SHOW")
    T.eq(#ring(), frozen, "off records nothing")
    capture()
    RaidSim.As(bramor, function()
        bramor.KART.TradeProbe.Command("probe trade on")
    end)
    release()
    T.eq(bramor.env.KART_Probe.tradeOff, nil, "on clears the switch")
    T.eq(hears("TRADE_UPDATE"), 1, "on registers the trade events again")
    local beforeOn = ring()[#ring()]
    fire("TRADE_SHOW")
    T.eq(#ring(), frozen, "on still keeps twenty trades")
    T.eq(ring()[#ring()] == beforeOn, false, "on records again")

    local heard = #ring()
    capture()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.TradeProbe.Command("probe trade maybe"), true,
            "an unknown probe command is handled")
        T.eq(bramor.KART.TradeProbe.Command("probe"), false,
            "a plain probe stays the client reading")
    end)
    release()
    T.eq(lines[#lines], HELP, "an unknown probe command prints the help")
    T.eq(#ring(), heard, "the help does not open a trade")

    RaidSim.As(bramor, function() bramor.KART.LCProbe.Run() end)
    T.eq(bramor.env.KART_Probe.tradeOff, nil, "a client reading does not turn the trade reading off")

    capture()
    RaidSim.As(bramor, function()
        bramor.KART.TradeProbe.Command("probe trade off")
    end)
    release()
    T.eq(hears("TRADE_UPDATE"), 0, "off drops the trade events before a reload")
    RaidSim.As(bramor, function()
        local saved = bramor.env.KART_Probe
        bramor.env.KART_Probe = nil
        local chunk = assert(loadfile("TradeProbe.lua"))
        setfenv(chunk, bramor.env)
        chunk("KeineAhnungRaidTools", bramor.KART)
        T.eq(hears("TRADE_UPDATE"), 0, "loading does not register before saved variables exist")
        bramor.env.KART_Probe = saved
        saved.tradeOff = true
        KARTTEST.FireEvent("ADDON_LOADED", "KeineAhnungRaidTools")
    end)
    T.eq(hears("TRADE_UPDATE"), 0, "a reload with the reading off stays unregistered")
    T.eq(bramor.env.KART_Probe.tradeOff, true, "the reload keeps the reading off")
end, debug.traceback)

release()
shown = false
KARTTEST.secretValues[true] = nil
_G.GetTimePreciseSec = preciseClock
if sim and sim.Shutdown then sim:Shutdown() end
if not ok then error(err) end
