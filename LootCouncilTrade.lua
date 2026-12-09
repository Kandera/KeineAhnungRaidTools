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
