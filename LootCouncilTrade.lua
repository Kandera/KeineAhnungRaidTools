local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCTrade = KART.LCTrade or {}
local LCTrade = KART.LCTrade
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")

-- Who still trades, who is owed, and who is holding the wrong copy.
-- Pure read of CL_GIVEN, CL_HELD, and one bag tooltip. No frame, no timer,
-- no locale string.
-- The award winner and the physical winner are different people:
-- CL_GIVEN names the council winner and the item holder, CL_HELD names
-- winner.playerGUID, the character who looted the copy.

local function DropOrder(state)
    local order = {}
    local seen
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.kind == "CL_OPENED" and type(ev.drops) == "table" then
            order = {}
            seen = {}
            for d = 1, #ev.drops do
                local drop = ev.drops[d]
                if type(drop) == "table" then
                    local key
                    if type(drop.itemID) == "number" and type(drop.copy) == "number" and LCSession.DropKey then
                        key = LCSession.DropKey(drop.itemID, drop.copy, ev.encounter, ev.killedAt)
                    end
                    if type(key) ~= "string" then key = drop.dropKey end
                    if type(key) == "string" and key ~= "" and not seen[key] then
                        seen[key] = true
                        order[#order + 1] = key
                    end
                end
            end
        end
    end
    return order
end

-- nil when this client has nothing to show for the drop.
local function Classify(state, dropKey, myGUID)
    local award = LCSession.Award(state, dropKey)
    if not award then return nil end
    if award.winnerGUID == award.holderGUID then return nil end
    if myGUID == award.winnerGUID then
        return "owed", {
            dropKey = dropKey,
            holderGUID = award.holderGUID,
            winnerGUID = award.winnerGUID,
        }
    end
    if myGUID ~= award.holderGUID then return nil end
    local held = LCSession.Held(state, dropKey)
    if not held then return nil end
    if held.playerGUID == myGUID then
        return "trade", {
            dropKey = dropKey,
            winnerGUID = award.winnerGUID,
            holderGUID = award.holderGUID,
            deadline = held.deadline,
        }
    end
    return "notHeld", {
        dropKey = dropKey,
        holderGUID = award.holderGUID,
        playerGUID = held.playerGUID,
    }
end

function LCTrade.Rows(state, myGUID)
    local out = { trade = {}, owed = {}, notHeld = {} }
    if type(state) ~= "table" or type(myGUID) ~= "string" then return out end
    if not LCSession or not LCSession.Award then return out end
    local order = DropOrder(state)
    for i = 1, #order do
        local kind, row = Classify(state, order[i], myGUID)
        if kind then
            local list = out[kind]
            list[#list + 1] = row
        end
    end
    return out
end

-- INT_SPELL_DURATION_HOURS, _MIN and _SEC are not in the annotation tree.
-- Unbelegt. The words are whatever this client uses, read each call.
local function DurationUnits()
    local map = {}
    local function add(fmt, seconds)
        if type(fmt) ~= "string" then return end
        local singular, plural = fmt:match("|4([^:]+):([^;]+);")
        if singular then
            map[singular:lower()] = seconds
            if plural then map[plural:lower()] = seconds end
            return
        end
        local word = fmt:gsub("%%d", ""):gsub("%s", "")
        if word ~= "" then map[word:lower()] = seconds end
    end
    add(INT_SPELL_DURATION_HOURS, 3600)
    add(INT_SPELL_DURATION_MIN, 60)
    add(INT_SPELL_DURATION_SEC, 1)
    return map
end

-- string.gmatch is string.lua:90. string.lower is string.lua:124.
-- A partial clock is not a sum of the pieces that did match. false means the
-- whole clock did not parse, which the report stores as the kill plus four hours.
local function ClockSeconds(text)
    if type(text) ~= "string" then return nil end
    local units = DurationUnits()
    local total, matched = 0, false
    local rest = text
    while rest ~= "" do
        local count, word, tail = rest:match("^%s*(%d+)%s*([^%d%s]+)(.*)$")
        if not count then break end
        local seconds = units[word:lower()]
        if not seconds then return false end
        total = total + tonumber(count) * seconds
        matched = true
        rest = tail or ""
    end
    if not matched or rest:find("%S") then return false end
    return total
end

-- The insertion is lifted out before the rest is escaped. A positional %1$s
-- would otherwise be read as a back-reference. \1 is not a pattern character.
local function TradePattern()
    if type(BIND_TRADE_TIME_REMAINING) ~= "string" then return nil end
    return BIND_TRADE_TIME_REMAINING
        :gsub("%%%d+%$s", "\1")
        :gsub("%%s", "\1")
        :gsub("([%^%$%(%)%.%[%]%*%+%-%?%%])", "%%%1")
        :gsub("\1", "(.+)")
end

-- A number is the remaining seconds. false means the trade line was there and
-- the clock did not parse. nil means the line is absent.
function LCTrade.TradeReading(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    local pattern = TradePattern()
    if not pattern then return nil end
    local data = C_TooltipInfo.GetBagItem(bag, slot) -- TooltipInfoDocumentation.lua:51
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local failed = false
    for i = 1, #data.lines do
        local line = data.lines[i]
        local text = type(line) == "table" and line.leftText or nil
        if KAUtil.IsSecret(text) then return nil end
        if type(text) == "string" then
            local clock = text:match(pattern)
            if clock then
                local seconds = ClockSeconds(clock)
                if type(seconds) == "number" then return seconds end
                failed = true
            end
        end
    end
    if failed then return false end
    return nil
end

-- The window draws LCTrade.Rows. While it is visible it ticks once a second.
-- It does not watch TRADE_*. A missing clock stays empty. Nothing here writes 7200.
local tradeFrame, tradeTitle, tradeTicker
local tradeLines = {}

local function TradeText(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

-- string.format is Core/Lua/string.lua:69. math.floor is Core/Lua/math.lua:134.
-- An hour or more is h:mm. Under an hour is m:ss. A negative span says so.
function LCTrade.FormatLeft(left)
    if type(left) ~= "number" then return nil end
    left = math.floor(left)
    if left < 0 then return TradeText("LC_TRADE_EXPIRED") end
    if left >= 3600 then
        return string.format("%d:%02d", math.floor(left / 3600), math.floor((left % 3600) / 60))
    end
    return string.format("%d:%02d", math.floor(left / 60), left % 60)
end

-- math.floor is Core/Lua/math.lua:134. GetServerTime is
-- SystemTimeDocumentation.lua:14. The line prints h:mm or m:ss.
-- A missing clock stays empty. Nothing here writes 7200.
local function Remaining(deadline)
    if type(deadline) ~= "number" then return nil end
    local now = GetServerTime()
    if type(now) ~= "number" then return nil end
    return math.floor(deadline - now)
end

local function ItemOf(state, dropKey)
    local drop = state and state.drops and state.drops[dropKey]
    local lc = KART.LC
    if lc and lc.ItemText then return lc.ItemText(drop) end
    return ""
end

local function NameOf(guid)
    local lc = KART.LC
    local name = lc and lc.PersonName and lc.PersonName(guid) or ""
    if name == "" then name = type(guid) == "string" and guid or "" end
    return (name:gsub("|", "||"))
end

local function LineFor(state, kind, row)
    local item = ItemOf(state, row.dropKey)
    if kind == "owed" then
        return TradeText("LC_TRADE_OWED") .. " " .. NameOf(row.holderGUID) .. " " .. item
    end
    if kind == "notHeld" then
        return TradeText("LC_TRADE_NOT_HELD") .. " " .. item
    end
    local left = Remaining(row.deadline)
    local clock = ""
    if type(left) == "number" then
        local shown = LCTrade.FormatLeft(left)
        if type(shown) == "string" and shown ~= "" then clock = " " .. shown end
    end
    return TradeText("LC_TRADE_REMIND") .. clock .. " " .. item
end

function LCTrade.Shown()
    local LC = KART.LC
    local state = LC and LC.State and LC.State() or nil
    return LCTrade.Rows(state, UnitGUID("player"))
end

local function TakeTradeLine(i)
    local line = tradeLines[i]
    if line then return line end
    line = tradeFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if KART.UI and KART.UI.RegisterLabel then KART.UI:RegisterLabel(line) end
    tradeLines[i] = line
    return line
end

function LCTrade.Refresh()
    if not tradeFrame then return end
    local lc = KART.LC
    local state = lc and lc.State and lc.State() or nil
    local rows = LCTrade.Shown()
    local painted = {}
    local function add(kind, list)
        for i = 1, #list do
            painted[#painted + 1] = LineFor(state, kind, list[i])
        end
    end
    add("trade", rows.trade)
    add("owed", rows.owed)
    add("notHeld", rows.notHeld)
    for i = 1, #painted do
        local line = TakeTradeLine(i)
        line:SetText(painted[i])
        line:Show()
    end
    for i = #painted + 1, #tradeLines do
        tradeLines[i]:Hide()
        tradeLines[i]:SetText("")
    end
    LCTrade.Layout(LCTrade.token or 0)
end

function LCTrade.LineText(i)
    local line = tradeLines[i]
    if not line or not line:IsShown() then return nil end
    return line:GetText()
end

local function TradeHeight(widget, fallback)
    local h = widget and widget.GetStringHeight and widget:GetStringHeight()
    if type(h) ~= "number" or h < 1 then return fallback end
    return h
end

function LCTrade.Layout(token)
    LCTrade.token = token
    LCTrade.paints = (LCTrade.paints or 0) + 1
    if not tradeFrame then return end
    local y = 8
    local base = TradeHeight(tradeTitle, 12)
    tradeTitle:ClearAllPoints()
    tradeTitle:SetPoint("TOPLEFT", tradeFrame, "TOPLEFT", 8, -y)
    tradeTitle:SetHeight(base)
    y = y + base + 4
    for i = 1, #tradeLines do
        local line = tradeLines[i]
        if line:IsShown() then
            local h = TradeHeight(line, base)
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", tradeFrame, "TOPLEFT", 8, -y)
            line:SetHeight(h)
            y = y + h + 4
        end
    end
    tradeFrame:SetHeight(y + 8)
end

function LCTrade.IsShown()
    return tradeFrame and tradeFrame:IsShown() or false
end

local function StopClock()
    if not tradeTicker then return end
    tradeTicker:Cancel()
    tradeTicker = nil
end

local function StartClock()
    StopClock()
    if not tradeFrame or not tradeFrame:IsShown() then return end
    -- C_Timer.NewTicker is UITimerDocumentation.lua:15. One second, and only
    -- while this window is on screen. Hide cancels it.
    tradeTicker = C_Timer.NewTicker(1, function()
        if not tradeFrame or not tradeFrame:IsShown() then
            StopClock()
            return
        end
        LCTrade.Refresh()
    end)
end

function LCTrade.Hide()
    StopClock()
    if tradeFrame then tradeFrame:Hide() end
end

function LCTrade.Show()
    if not tradeFrame then
        tradeFrame = CreateFrame("Frame", "KART_LCTrade", UIParent, "BackdropTemplate")
        tradeFrame:SetSize(420, 80)
        tradeFrame:SetPoint("CENTER", -40, -40)
        if KART.LCWindows and KART.LCWindows.Dress then KART.LCWindows.Dress(tradeFrame) end
        tradeTitle = tradeFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        tradeTitle:SetText(TradeText("LC_TRADE_TITLE"))
        if KART.UI and KART.UI.RegisterHeading then
            KART.UI:RegisterHeading(tradeTitle, "LC_TRADE_TITLE")
        end
        tradeFrame.title = tradeTitle
        tradeFrame:SetScript("OnHide", function() StopClock() end)
        tradeFrame:Hide()
    end
    LCTrade.Refresh()
    tradeFrame:Show()
    StartClock()
    if KART.LCWindows and KART.LCWindows.Layout then
        KART.LCWindows.Layout()
    else
        LCTrade.Layout(0)
    end
end
