local addonName, KART = ...
if KART.IS_FOREVER then return end

-- Passive trade reading. It only listens. It does not call a trade API,
-- write a Blizzard frame, or hook one. /kart probe trade off stops it.
KART.TradeProbe = KART.TradeProbe or {}
local Probe = KART.TradeProbe

local MAX_TRADES = 20
local MAX_ENTRIES = 60
local HANG_AFTER = 3
local HIDE_GRACE = 1
local BLOCK_AFTER = 10
-- Four samples a second is the ceiling. A blocked trade stays sampled too,
-- until a close arrives after the frame was seen, or the hide grace ends
-- without the frame ever having been visible.
local SAMPLE_GAP = 0.25
-- A real next trade waits on the server. Fifty milliseconds is still this one.
local NEST_GAP = 0.05

local KAUtil = LibStub and LibStub("KAUtil-1.0")

local watch = 0
local accrued = 0
local lastFocus
-- The close RC fires from inside TRADE_SHOW, and the entry it wrote.
-- GetTimePreciseSec within NEST_GAP is that same moment. Without that
-- function, equal GetTime is the fallback. A later trade is a later moment.
local closeStamp
local closeEntry
local closeHost

local ERR_NAMES = {
    "ERR_TRADE_COMPLETE",
    "ERR_TRADE_CANCELLED",
    "ERR_TRADE_BAG_FULL",
    "ERR_TRADE_TARGET_BAG_FULL",
    "ERR_TRADE_MAX_COUNT_EXCEEDED",
    "ERR_TRADE_QUEST_ITEM",
    "ERR_TRADE_BOUND_ITEM",
    "ERR_TRADE_GROUND_ITEM",
    "ERR_TRADE_TARGET_DEAD",
    "ERR_TRADE_TOO_FAR",
    "ERR_TRADE_EQUIPPED_BAG",
    "ERR_ALREADY_TRADING",
    "ERR_TRADE_ALREADY",
}

local CODE_NAMES = {
    "LE_GAME_ERR_TRADE_COMPLETE",
    "LE_GAME_ERR_TRADE_CANCELLED",
    "LE_GAME_ERR_TRADE_BAG_FULL",
    "LE_GAME_ERR_TRADE_TARGET_BAG_FULL",
    "LE_GAME_ERR_TRADE_MAX_COUNT_EXCEEDED",
    "LE_GAME_ERR_TRADE_QUEST_ITEM",
    "LE_GAME_ERR_TRADE_BOUND_ITEM",
    "LE_GAME_ERR_TRADE_GROUND_ITEM",
    "LE_GAME_ERR_TRADE_TARGET_DEAD",
    "LE_GAME_ERR_TRADE_TOO_FAR",
    "LE_GAME_ERR_TRADE_EQUIPPED_BAG",
    "LE_GAME_ERR_ALREADY_TRADING",
}

-- Read with issecurevariable(name). The names stay strings. Nothing here calls them.
local GLOBAL_NAMES = {
    "TradeFrame_OnHide",
    "TradeFrameCancelButton_OnClick",
    "HideUIPanel",
    "CloseTrade",
    "AcceptTrade",
    "CancelTradeAccept",
}

local EVENTS = {
    "TRADE_SHOW",
    "TRADE_CLOSED",
    "TRADE_REQUEST_CANCEL",
    "TRADE_ACCEPT_UPDATE",
    "TRADE_PLAYER_ITEM_CHANGED",
    "TRADE_TARGET_ITEM_CHANGED",
    "TRADE_UPDATE",
    "UI_INFO_MESSAGE",
    "UI_ERROR_MESSAGE",
    "ADDON_ACTION_BLOCKED",
    "ADDON_ACTION_FORBIDDEN",
}

local function Secret(value)
    return KAUtil and KAUtil.IsSecret and KAUtil.IsSecret(value) or false
end

local function Same(a, b)
    if a == nil or b == nil or Secret(a) or Secret(b) then return false end
    local ok, eq = pcall(function() return a == b end)
    return ok and eq or false
end

local function Watching()
    return not (type(KART_Probe) == "table" and KART_Probe.tradeOff == true)
end

-- The one-shot /kart probe stores a tooltip reading in this field. That
-- object is not the ring. A ring is a list of trades.
local function Measurement(trade)
    return type(trade) == "table"
        and (trade.secret ~= nil or trade.line ~= nil or trade.secrets ~= nil)
end

local function Root()
    if type(KART_Probe) ~= "table" then KART_Probe = {} end
    local trade = KART_Probe.trade
    if Measurement(trade) then
        if KART_Probe.tradeLine == nil then KART_Probe.tradeLine = trade end
        KART_Probe.trade = {}
    elseif type(trade) ~= "table" then
        KART_Probe.trade = {}
    end
    return KART_Probe
end

local function Trim(list, cap)
    while #list > cap do table.remove(list, 1) end
end

local function Begin()
    local list = Root().trade
    local session = { entries = {} }
    list[#list + 1] = session
    Trim(list, MAX_TRADES)
    return session
end

local function LastSession()
    if type(KART_Probe) ~= "table" then return nil end
    local trade = KART_Probe.trade
    if Measurement(trade) or type(trade) ~= "table" then return nil end
    return trade[#trade]
end

local function Current()
    local session = LastSession()
    if session then return session end
    return Begin()
end

local function Now()
    if type(GetServerTime) ~= "function" then return nil end
    local ok, value = pcall(GetServerTime)
    if ok and type(value) == "number" and not Secret(value) then return value end
    return nil
end

local function Clock()
    if type(GetTime) ~= "function" then return Now() end
    local ok, value = pcall(GetTime)
    if ok and type(value) == "number" and not Secret(value) then return value end
    return Now()
end

-- Nesting is a gap, not a frame counter. GetTime can stay still across frames.
local function Precise()
    if type(GetTimePreciseSec) ~= "function" then return Clock() end
    local ok, value = pcall(GetTimePreciseSec)
    if ok and type(value) == "number" and not Secret(value) then return value end
    return Clock()
end

local function Nested(thenAt, now)
    if type(GetTimePreciseSec) ~= "function" then
        return type(thenAt) == "number" and thenAt == now
    end
    if type(thenAt) ~= "number" or type(now) ~= "number" then return false end
    local gap = now - thenAt
    return gap >= 0 and gap <= NEST_GAP
end

local function Shown()
    if type(TradeFrame) ~= "table" or type(TradeFrame.IsShown) ~= "function" then
        return false
    end
    local ok, value = pcall(TradeFrame.IsShown, TradeFrame)
    if not ok or Secret(value) then return false end
    return value == true
end

local function AcceptState()
    if type(TradeFrame) ~= "table" then return nil end
    local value = TradeFrame.acceptState
    if Secret(value) or type(value) ~= "number" then return nil end
    return value
end

local function Enabled(button)
    if type(button) ~= "table" or type(button.IsEnabled) ~= "function" then return nil end
    local ok, value = pcall(button.IsEnabled, button)
    if not ok or Secret(value) then return nil end
    return value == true or value == 1
end

local function ReadSecure(a, b)
    local ask = issecurevariable
    if type(ask) ~= "function" then return nil, nil end
    local ok, secure, taint
    if b == nil then
        ok, secure, taint = pcall(ask, a)
    else
        ok, secure, taint = pcall(ask, a, b)
    end
    if not ok or Secret(secure) or type(secure) ~= "boolean" then return nil, nil end
    local name = nil
    if type(taint) == "string" and not Secret(taint) then name = taint end
    return secure, name
end

local function AcceptSecure()
    if type(TradeFrame) ~= "table" then return nil, nil end
    return ReadSecure(TradeFrame, "acceptState")
end

local function AttachGlobals(entry)
    local globals = {}
    for i = 1, #GLOBAL_NAMES do
        local name = GLOBAL_NAMES[i]
        local secure, taint = ReadSecure(name)
        globals[name] = { secure = secure, taint = taint }
    end
    entry.globals = globals
end

local function RCState()
    local voting, master, block
    local rc = RCLootCouncil
    if type(rc) ~= "table" then return nil, nil, nil end
    if type(rc.isMasterLooter) == "boolean" then master = rc.isMasterLooter end
    if type(rc.GetActiveModule) == "function" then
        local ok, frame = pcall(rc.GetActiveModule, rc, "votingframe")
        if ok and type(frame) == "table" and type(frame.IsActive) == "function" then
            local activeOk, active = pcall(frame.IsActive, frame)
            if activeOk and type(active) == "boolean" then voting = active end
        end
    end
    if type(rc.Getdb) == "function" then
        local ok, db = pcall(rc.Getdb, rc)
        if ok and type(db) == "table" and type(db.blockTradesInVoting) == "boolean" then
            block = db.blockTradesInVoting
        end
    end
    return voting, master, block
end

local function CouncilOn()
    return type(KART_Settings) == "table" and KART_Settings.kartCouncilActive == true
end

local function Snapshot(event)
    local secure, taint = AcceptSecure()
    local voting, master, block = RCState()
    return {
        t = Now(),
        event = event,
        shown = Shown(),
        acceptState = AcceptState(),
        enabled = Enabled(TradeFrameTradeButton),
        cancelEnabled = Enabled(TradeFrameCancelButton),
        secure = secure,
        taint = taint,
        voting = voting,
        masterLooter = master,
        blockTrades = block,
        council = CouncilOn(),
    }
end

local function Touch(session)
    if type(session) ~= "table" then return end
    local now = Clock()
    if type(now) == "number" then session.seen = now end
end

local function Push(session, entry)
    local entries = session.entries
    if type(entries) ~= "table" then
        entries = {}
        session.entries = entries
    end
    entries[#entries + 1] = entry
    Trim(entries, MAX_ENTRIES)
    return entries[#entries]
end

local function SayStuck()
    local L = KART.L
    if type(L) == "table" and type(L.PROBE_TRADE_HUNG) == "string" then
        print(L.PROBE_TRADE_HUNG)
    end
end

local function NoteHang(session, entry)
    AttachGlobals(entry)
    entry.hung = true
    session.hung = true
    if session.told then return end
    session.told = true
    SayStuck()
end

local function ArmHang(session, entry)
    if not Shown() then return end
    if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
    watch = watch + 1
    local token = watch
    C_Timer.After(HANG_AFTER, function()
        if token ~= watch or not Watching() or not Shown() then return end
        NoteHang(session, entry)
    end)
end

local frame = CreateFrame("Frame")

local function StopSample()
    accrued = 0
    frame:SetScript("OnUpdate", nil)
end

-- CanAccessObject in DebugObjectUtil.lua: a secure caller may look, and
-- IsForbidden stays inside pcall. A frame without the method is readable.
local function FocusAllowed(top)
    local ask = top.IsForbidden
    if type(ask) ~= "function" then return true end
    local ok, allowed = pcall(function()
        if type(issecure) == "function" and issecure() then return true end
        return not ask(top)
    end)
    if not ok or Secret(allowed) then return false end
    return allowed == true
end

local function FocusName()
    local ask = GetMouseFoci
    if type(ask) ~= "function" then return nil end
    local ok, foci = pcall(ask)
    if not ok or Secret(foci) or type(foci) ~= "table" then return nil end
    local top = foci[1]
    if Secret(top) or type(top) ~= "table" or not FocusAllowed(top) then return nil end
    local function read(method)
        local fn = top[method]
        if type(fn) ~= "function" then return nil end
        local good, value = pcall(fn, top)
        if not good or Secret(value) or type(value) ~= "string" or value == "" then return nil end
        return value
    end
    -- GetMouseFoci walks topmost first. The name is a frame, never a player.
    return read("GetName") or read("GetDebugName")
end

local function NoteFocus(session)
    local name = FocusName()
    if name == nil or name == lastFocus then return end
    lastFocus = name
    local entry = Snapshot("MOUSE_FOCUS")
    entry.focus = name
    Push(session, entry)
end

-- A hang needs the frame to have been visible once. A close only cancels
-- that hang when it arrives after that sighting. An unseen trade stops
-- after the grace instead of hanging, and the check stays after the grace
-- so deleting it still reaches the hang.
local function NoteHidden(session)
    if session.closedAfterShown then
        StopSample()
        return
    end
    local now = Clock()
    if session.hideAt == nil then
        session.hideAt = now or 0
        return
    end
    if type(now) ~= "number" or now - session.hideAt < HIDE_GRACE then return end
    if not session.seenShown then
        StopSample()
        return
    end
    local entry = Snapshot("HIDDEN")
    NoteHang(session, entry)
    Push(session, entry)
    session.ended = now
    StopSample()
end

local function OnSample(_, elapsed)
    if not Watching() then
        StopSample()
        return
    end
    local session = LastSession()
    if not session then
        StopSample()
        return
    end
    local step = type(elapsed) == "number" and elapsed or 0
    accrued = accrued + step
    if accrued < SAMPLE_GAP then return end
    accrued = 0
    if Shown() then
        session.seenShown = true
        session.hideAt = nil
        NoteFocus(session)
        return
    end
    NoteHidden(session)
end

local function StartSample()
    accrued = 0
    lastFocus = nil
    frame:SetScript("OnUpdate", OnSample)
end

local function Detach(session, entry)
    local entries = session and session.entries
    if type(entries) ~= "table" then return end
    for i = #entries, 1, -1 do
        if entries[i] == entry then
            table.remove(entries, i)
            return
        end
    end
end

local function DropEmpty(session)
    if type(session) ~= "table" or session.show ~= nil then return end
    local entries = session.entries
    if type(entries) == "table" and #entries > 0 then return end
    if type(KART_Probe) ~= "table" or type(KART_Probe.trade) ~= "table" then return end
    local list = KART_Probe.trade
    for i = #list, 1, -1 do
        if list[i] == session then
            table.remove(list, i)
            return
        end
    end
end

local function TakeNested(session, now)
    if closeEntry == nil or not Nested(closeStamp, now) then return nil end
    local host = closeHost
    local entry = closeEntry
    closeStamp, closeEntry, closeHost = nil, nil, nil
    Detach(host, entry)
    DropEmpty(host)
    entry.blocked = true
    session.blocked = true
    return Push(session, entry)
end

local function OnShow()
    watch = watch + 1
    local now = Precise()
    local session = Begin()
    local entry = Snapshot("TRADE_SHOW")
    AttachGlobals(entry)
    session.show = entry
    session.openedAt = now
    Touch(session)
    local moved = TakeNested(session, now)
    -- The show above cancelled the close's timer. Arm it again when that
    -- close belongs to this session and the frame is actually up.
    StartSample()
    if moved and Shown() then ArmHang(session, moved) end
end

local function OnClosed()
    local now = Precise()
    local session = LastSession()
    if type(session) ~= "table" or session.show == nil then
        session = Begin()
    end
    if session.ended == nil then
        session.ended = Clock()
        Touch(session)
    end
    local entry = Snapshot("TRADE_CLOSED")
    Push(session, entry)
    if session.show ~= nil and Nested(session.openedAt, now) then
        entry.blocked = true
        session.blocked = true
    end
    -- A close before the first sighting must not swallow a later hide.
    if session.seenShown then session.closedAfterShown = true end
    closeStamp = now
    closeEntry = entry
    closeHost = session
    ArmHang(session, entry)
end

local function OnPlain(event)
    local session = Current()
    Touch(session)
    Push(session, Snapshot(event))
    if event == "TRADE_UPDATE" and session.blocked and not session.closedAfterShown then
        StartSample()
    end
end

local function StuckText(text)
    if type(text) ~= "string" then return false end
    local lower = text:lower()
    if lower:find("bereits im handel", 1, true) then return true end
    if lower:find("handelt bereits", 1, true) then return true end
    if lower:find("already trading", 1, true) then return true end
    return false
end

local function AlreadyTrading(code, text)
    if StuckText(text) then return true end
    return Same(code, _G.LE_GAME_ERR_ALREADY_TRADING)
end

local function TradeCode(code)
    for i = 1, #CODE_NAMES do
        if Same(code, _G[CODE_NAMES[i]]) then return true end
    end
    return false
end

local function TradeText(text)
    if StuckText(text) then return true end
    if type(text) ~= "string" then return false end
    for i = 1, #ERR_NAMES do
        local known = _G[ERR_NAMES[i]]
        if type(known) == "string" and text == known then return true end
    end
    return false
end

local function TextOf(value)
    if Secret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function OnMessage(event, code, message)
    local text = TextOf(message)
    if not TradeCode(code) and not TradeText(text) then return end
    local entry = Snapshot(event)
    if type(code) == "number" and not Secret(code) then entry.code = code end
    entry.text = text
    local session = Current()
    Touch(session)
    Push(session, entry)
    if event == "UI_ERROR_MESSAGE" and AlreadyTrading(code, text) then
        NoteHang(session, entry)
    end
end

local function ArgName(value)
    if Secret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function BlockMark(session)
    if type(session.seen) == "number" then return session.seen end
    if type(session.ended) == "number" then return session.ended end
    return nil
end

local function AcceptBlocked(session)
    if Shown() then return true end
    if type(session) ~= "table" or session.show == nil then return false end
    local mark = BlockMark(session)
    local now = Clock()
    if type(mark) ~= "number" or type(now) ~= "number" then return false end
    return now - mark <= BLOCK_AFTER
end

local function OnBlocked(event, addon, fn)
    local session = LastSession()
    if not AcceptBlocked(session) then return end
    if not session then session = Begin() end
    local entry = Snapshot(event)
    entry.addon = ArgName(addon)
    entry.fn = ArgName(fn)
    Push(session, entry)
end

-- Assigned below. The handler runs only after the file has finished loading.
local Bind

local function CloseOpen()
    if type(KART_Probe) ~= "table" then return end
    local trade = KART_Probe.trade
    if Measurement(trade) or type(trade) ~= "table" then return end
    for i = 1, #trade do
        local session = trade[i]
        if type(session) == "table" and session.ended == nil then
            session.ended = "reload"
        end
    end
end

local function OnEvent(_, event, a, b)
    -- KART_Probe is still nil while this file loads. Sync after SavedVariables.
    -- ADDON_LOADED stays registered: turning the probe off must not drop it.
    if event == "ADDON_LOADED" then
        if a ~= addonName then return end
        CloseOpen()
        Bind(Watching())
        return
    end
    if not Watching() then return end
    if event == "TRADE_SHOW" then
        OnShow()
    elseif event == "TRADE_CLOSED" then
        OnClosed()
    elseif event == "UI_INFO_MESSAGE" or event == "UI_ERROR_MESSAGE" then
        OnMessage(event, a, b)
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        OnBlocked(event, a, b)
    else
        OnPlain(event)
    end
end

frame:SetScript("OnEvent", OnEvent)
frame:RegisterEvent("ADDON_LOADED")

Bind = function(on)
    if on then
        for i = 1, #EVENTS do frame:RegisterEvent(EVENTS[i]) end
    else
        for i = 1, #EVENTS do frame:UnregisterEvent(EVENTS[i]) end
        StopSample()
        watch = watch + 1
    end
end

local function SayToggle(on)
    local L = KART.L
    if type(L) ~= "table" then return end
    if on then
        if type(L.PROBE_TRADE_ON) == "string" then print(L.PROBE_TRADE_ON) end
    elseif type(L.PROBE_TRADE_OFF) == "string" then
        print(L.PROBE_TRADE_OFF)
    end
end

local function SayHelp()
    local L = KART.L
    if type(L) == "table" and type(L.PROBE_TRADE_HELP) == "string" then
        print(L.PROBE_TRADE_HELP)
    end
end

function Probe.SetEnabled(on)
    if type(KART_Probe) ~= "table" then KART_Probe = {} end
    if on then KART_Probe.tradeOff = nil else KART_Probe.tradeOff = true end
    Bind(on == true)
    SayToggle(on == true)
end

function Probe.Command(cmd)
    if cmd == "probe trade off" then
        Probe.SetEnabled(false)
        return true
    end
    if cmd == "probe trade on" then
        Probe.SetEnabled(true)
        return true
    end
    if type(cmd) == "string" and cmd:sub(1, 6) == "probe " then
        SayHelp()
        return true
    end
    return false
end
