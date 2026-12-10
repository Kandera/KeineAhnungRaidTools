local addonName, KART = ...
if KART.IS_FOREVER then return end

-- Passive trade reading. It only listens. It does not call a trade API,
-- write a Blizzard frame, or hook one. /kart probe trade off stops it.
KART.TradeProbe = KART.TradeProbe or {}
local Probe = KART.TradeProbe

local MAX_TRADES = 20
local MAX_ENTRIES = 60
local HANG_AFTER = 3

local KAUtil = LibStub and LibStub("KAUtil-1.0")

local watch = 0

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

local function Current()
    local list = Root().trade
    local session = list[#list]
    if session then return session end
    return Begin()
end

local function Now()
    if type(GetServerTime) ~= "function" then return nil end
    local ok, value = pcall(GetServerTime)
    if ok and type(value) == "number" then return value end
    return nil
end

local function Shown()
    if type(TradeFrame) ~= "table" or type(TradeFrame.IsShown) ~= "function" then
        return false
    end
    local ok, value = pcall(TradeFrame.IsShown, TradeFrame)
    return ok and value == true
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

local function AcceptSecure()
    local ask = issecurevariable
    if type(ask) ~= "function" or type(TradeFrame) ~= "table" then return nil, nil end
    local ok, secure, taint = pcall(ask, TradeFrame, "acceptState")
    if not ok then return nil, nil end
    local name = nil
    if type(taint) == "string" and not Secret(taint) then name = taint end
    return secure == true, name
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

local function Push(session, entry)
    local entries = session.entries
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

local function OnShow()
    watch = watch + 1
    Push(Begin(), Snapshot("TRADE_SHOW"))
end

local function OnClosed()
    local session = Current()
    ArmHang(session, Push(session, Snapshot("TRADE_CLOSED")))
end

local function OnPlain(event)
    Push(Current(), Snapshot(event))
end

local function StuckText(text)
    if type(text) ~= "string" then return false end
    local lower = text:lower()
    if lower:find("bereits im handel", 1, true) then return true end
    if lower:find("handelt bereits", 1, true) then return true end
    if lower:find("already trading", 1, true) then return true end
    return false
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
    Push(session, entry)
    if event == "UI_ERROR_MESSAGE" and StuckText(text) then NoteHang(session, entry) end
end

local function ArgName(value)
    if Secret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function OnBlocked(event, addon, fn)
    local entry = Snapshot(event)
    entry.addon = ArgName(addon)
    entry.fn = ArgName(fn)
    Push(Current(), entry)
end

local function OnEvent(_, event, a, b)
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

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", OnEvent)
local EVENTS = {
    "TRADE_SHOW",
    "TRADE_CLOSED",
    "TRADE_REQUEST_CANCEL",
    "TRADE_ACCEPT_UPDATE",
    "TRADE_PLAYER_ITEM_CHANGED",
    "TRADE_TARGET_ITEM_CHANGED",
    "UI_INFO_MESSAGE",
    "UI_ERROR_MESSAGE",
    "ADDON_ACTION_BLOCKED",
    "ADDON_ACTION_FORBIDDEN",
}
for i = 1, #EVENTS do frame:RegisterEvent(EVENTS[i]) end

function Probe.SetEnabled(on)
    if type(KART_Probe) ~= "table" then KART_Probe = {} end
    if on then KART_Probe.tradeOff = nil else KART_Probe.tradeOff = true end
    local L = KART.L
    if type(L) ~= "table" then return end
    if on then
        if type(L.PROBE_TRADE_ON) == "string" then print(L.PROBE_TRADE_ON) end
    elseif type(L.PROBE_TRADE_OFF) == "string" then
        print(L.PROBE_TRADE_OFF)
    end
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
    return false
end
