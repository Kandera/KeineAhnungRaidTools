local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCTrade = KART.LCTrade or {}
local LCTrade = KART.LCTrade
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")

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

-- A test session keeps its copies on LCTest. Every other session reads the bags.
local function TestRows()
    local lc = KART.LC
    local state = lc and lc.State and lc.State()
    if type(state) ~= "table" or state.test ~= true then return nil end
    local test = KART.LCTest
    local rows = test and test.Copies and test.Copies()
    if type(rows) ~= "table" then return nil end
    return rows
end

local function BagTip(bag, slot)
    local rows = TestRows()
    if rows then
        local row = bag == 0 and rows[slot]
        if type(row) ~= "table" then return nil end
        return row.tip
    end
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    return C_TooltipInfo.GetBagItem(bag, slot) -- TooltipInfoDocumentation.lua:51
end

-- The seconds the game itself puts on its trade time line. Blizzard's documentation
-- names the line type (12.1) but not the field, so without either the text is read.
local function TypedSeconds(line)
    local kinds = Enum.TooltipDataLineType
    local wanted = kinds and kinds.TradeTimeRemaining
    if not wanted or type(line) ~= "table" or KAUtil.IsSecret(line.type) or line.type ~= wanted then
        return nil
    end
    local left = line.secondsLeft
    if KAUtil.IsSecret(left) or type(left) ~= "number" then return nil end
    return math.floor(left)
end

-- A number is the remaining seconds. false means the trade line was there and
-- the clock did not parse. nil means the line is absent.
function LCTrade.TradeReading(bag, slot)
    local data = BagTip(bag, slot)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for i = 1, #data.lines do
        local seconds = TypedSeconds(data.lines[i])
        if seconds then return seconds end
    end
    local pattern = TradePattern()
    if not pattern then return nil end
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
-- TRADE_* is registered only while kartCouncilActive is on. A missing clock
-- stays empty. Nothing here makes one up.
local TRADE_SLOTS = 6
local INSERT_TRIES, INSERT_PAUSE = 3, 0.5
local SNAP_HOLD = 2
local TRADE_EVENTS = {
    "TRADE_SHOW", "TRADE_CLOSED", "TRADE_REQUEST_CANCEL",
    "TRADE_PLAYER_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE",
    "UI_INFO_MESSAGE", "PLAYER_REGEN_DISABLED",
    "BAG_UPDATE_DELAYED",
}
local CARD_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
}

local tradeFrame, tradeTitle, tradeTicker, scroll, scrollChild
local cardPool, rowPool = {}, {}
local shownGroups, shownCards = {}, {}
local listenFrame, listening
local handed, seenSession = {}, nil
local activeTrade
local slotSnap, snapPartner, snapTimer = {}, nil, nil
local acceptLocked, acceptSnap, acceptPartner = false, nil, nil
local slotsLive = false
local tradeToken, cursorOwned = 0, false
local stagger, closeTimer = {}, nil
local anchored = false

local Build, Reveal

local function TradeText(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

-- string.format is Core/Lua/string.lua:69. math.floor is Core/Lua/math.lua:134.
-- An hour or more is "1h 59m": 1:59 read as two minutes. Under an hour is m:ss.
-- A negative span says so.
function LCTrade.FormatLeft(left)
    if type(left) ~= "number" then return nil end
    left = math.floor(left)
    if left < 0 then return TradeText("LC_TRADE_EXPIRED") end
    if left >= 3600 then
        return string.format("%dh %02dm", math.floor(left / 3600), math.floor((left % 3600) / 60))
    end
    return string.format("%d:%02d", math.floor(left / 60), left % 60)
end

-- math.floor is Core/Lua/math.lua:134. GetServerTime is
-- SystemTimeDocumentation.lua:14. A missing clock stays empty. Nothing here
-- makes one up.
local function Remaining(deadline)
    if type(deadline) ~= "number" then return nil end
    local now = GetServerTime()
    if type(now) ~= "number" then return nil end
    return math.floor(deadline - now)
end

-- A carried row brings its own drop. Every other row reads the session.
local function DropOf(state, row)
    if type(row) ~= "table" then return nil end
    if type(row.drop) == "table" then return row.drop end
    local drops = type(state) == "table" and state.drops or nil
    return type(drops) == "table" and drops[row.dropKey] or nil
end

local function ItemOf(state, row)
    local drop = DropOf(state, row)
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

local function FlagOn()
    return KART_Settings and KART_Settings.kartCouncilActive == true
end

local function InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown()
end

local function State()
    local lc = KART.LC
    if lc and lc.State then return lc.State() end
    return nil
end

-- A test session opens and fills this window the same way a live award does.
-- Bind stays on FlagOn, so the test does not register Blizzard's trade events.
local function TestSession(state)
    if type(state) ~= "table" then state = State() end
    if type(state) == "table" and state.test == true then return true end
    local test = KART.LCTest
    return test ~= nil and test.Driving ~= nil and test.Driving() == true
end

local function TradeOn(state)
    return FlagOn() or TestSession(state)
end

-- The holder's untraded awards of earlier sessions. A new session replaces
-- the live log, and the copy is still in the holder's bags. Only trade rows
-- move: the winner never hears of a handoff, and a notHeld row is not ours
-- to trade. Each entry ends when handed, when its own session takes the
-- award back, or four hours after its own kill. Local only, nothing is sent.
local carry = {}
local Carry = {}

local function RealSession(state)
    if type(state) ~= "table" or state.test == true then return false end
    local id = state.sessionId
    if type(id) ~= "string" or id == "" then return false end
    local test = KART.LCTest
    if test and test.Active and test.Active() == true and test.TestId and test.TestId() == id then
        return false
    end
    return true
end

function Carry.Entry(key)
    for i = 1, #carry do
        if carry[i].dropKey == key then return carry[i] end
    end
    return nil
end

-- Handed and expired entries leave. The rest of state's entries are read
-- again from its log, so a correction there moves or drops them.
function Carry.Read(state)
    local id = state.sessionId
    local now = GetServerTime()
    local kept = {}
    for i = 1, #carry do
        local entry = carry[i]
        if entry.sessionId ~= id and entry.handed ~= entry.winnerGUID
            and LCSession.TradeOpen(entry.killedAt, now) then
            kept[#kept + 1] = entry
        end
    end
    local done = type(state.tradeHanded) == "table" and state.tradeHanded or {}
    local skipped = type(state.tradeSkipped) == "table" and state.tradeSkipped or {}
    local rows = LCTrade.Rows(state, UnitGUID("player")).trade
    if LCSession.TradeOpen(state.killedAt, now) then
        for i = 1, #rows do
            local row = rows[i]
            local drop = state.drops and state.drops[row.dropKey]
            if done[row.dropKey] ~= row.winnerGUID and skipped[row.dropKey] ~= true
                and type(drop) == "table" and type(drop.itemID) == "number" then
                kept[#kept + 1] = {
                    dropKey = row.dropKey,
                    sessionId = id,
                    killedAt = state.killedAt,
                    itemID = drop.itemID,
                    link = type(drop.link) == "string" and drop.link or nil,
                    winnerGUID = row.winnerGUID,
                    holderGUID = row.holderGUID,
                    deadline = row.deadline,
                }
            end
        end
    end
    carry = kept
end

-- ApplyOrdered: a new session replaced before. A test is not the next
-- session, and a test is not carried either.
function LCTrade.CarryOn(before, after)
    if not RealSession(before) or not RealSession(after) then return end
    Carry.Read(before)
end

-- ApplyOrdered: an event landed on a session that is no longer current.
function LCTrade.CarryAgain(state)
    if not RealSession(state) or TestSession() then return end
    Carry.Read(state)
end

-- Persist reads this. Load hands the saved list back; nil empties the store.
function LCTrade.CarryExport()
    local out = {}
    for i = 1, #carry do
        local entry = carry[i]
        if entry.handed ~= entry.winnerGUID then
            local copy = {}
            for k, v in pairs(entry) do copy[k] = v end
            out[#out + 1] = copy
        end
    end
    return out
end

-- "Don't trade" on a carried row (Max, 2026-12-24). The award and the log
-- stay as they are: this only leaves the holder's own list. Its session, while
-- still in memory, keeps the key so a late event does not read it back in.
function Carry.Skip(key)
    local entry = Carry.Entry(key)
    if not entry then return false end
    local kept = {}
    for i = 1, #carry do
        if carry[i] ~= entry then kept[#kept + 1] = carry[i] end
    end
    carry = kept
    local lc = KART.LC
    local own = lc and lc.State and lc.State(entry.sessionId)
    if RealSession(own) then
        if type(own.tradeSkipped) ~= "table" then own.tradeSkipped = {} end
        own.tradeSkipped[key] = true
    end
    return true
end

function LCTrade.CarryInstall(list)
    carry = {}
    if type(list) ~= "table" then return end
    for i = 1, #list do
        local entry = list[i]
        if type(entry) == "table" and type(entry.dropKey) == "string" then
            local copy = {}
            for k, v in pairs(entry) do copy[k] = v end
            carry[#carry + 1] = copy
        end
    end
end

-- Expiry is checked on every read. A test session shows only its own rows:
-- its bag reads are the test copies. The drop key carries the kill, so a key
-- the current session lists is that session's copy, not a carried one.
function Carry.Rows(state)
    local out = {}
    if #carry == 0 or TestSession(state) then return out end
    local now = GetServerTime()
    local current = type(state) == "table" and state.sessionId or nil
    local drops = type(state) == "table" and type(state.drops) == "table" and state.drops or {}
    local kept = {}
    for i = 1, #carry do
        local entry = carry[i]
        if LCSession.TradeOpen(entry.killedAt, now) and drops[entry.dropKey] == nil then
            kept[#kept + 1] = entry
            if entry.sessionId ~= current then
                out[#out + 1] = {
                    dropKey = entry.dropKey,
                    winnerGUID = entry.winnerGUID,
                    holderGUID = entry.holderGUID,
                    deadline = entry.deadline,
                    drop = { itemID = entry.itemID, link = entry.link },
                    carried = true,
                }
            end
        end
    end
    carry = kept
    return out
end

-- LCTrade.Rows stays a pure read of one session. This is the list the window,
-- the counts, and the trade events use: carried rows first, then the session.
local function MyRows(state)
    local rows = LCTrade.Rows(state, UnitGUID("player"))
    local extra = Carry.Rows(state)
    if #extra == 0 then return rows end
    local seen = {}
    for i = 1, #rows.trade do seen[rows.trade[i].dropKey] = true end
    local trade = {}
    for i = 1, #extra do
        if not seen[extra[i].dropKey] then trade[#trade + 1] = extra[i] end
    end
    for i = 1, #rows.trade do trade[#trade + 1] = rows.trade[i] end
    rows.trade = trade
    return rows
end

function LCTrade.Shown()
    return MyRows(State())
end

local function Format(key, ...)
    local pattern = TradeText(key)
    local ok, text = pcall(string.format, pattern, ...)
    if ok and type(text) == "string" then return text end
    return pattern
end

local function RGB(color, fallback)
    if type(color) == "table" then
        return color[1] or fallback, color[2] or fallback, color[3] or fallback
    end
    return fallback, fallback, fallback
end

local function Point(widget, a, b, c, d, e)
    if not widget then return end
    widget:ClearAllPoints()
    widget:SetPoint(a, b, c, d, e)
end

local function PlayerKey(value)
    if type(value) ~= "string" or value:sub(1, 7) ~= "Player-" then return nil end
    return value
end

local function UnitOf(guid)
    local ident = KASC and KASC.Identity
    if not ident or not ident.FindUnitForKey then return nil end
    return ident.FindUnitForKey(guid)
end

local function LinkID(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
end

local function ClearStagger()
    for i = 1, #stagger do
        local timer = stagger[i]
        if timer and timer.Cancel then timer:Cancel() end
        stagger[i] = nil
    end
end

local function CancelClose()
    if closeTimer and closeTimer.Cancel then closeTimer:Cancel() end
    closeTimer = nil
end

local function ArmClose()
    -- The handoff button is disabled in a test, so this timer never starts.
    -- The window stays until the close button or the test stops.
    if TestSession() then return end
    CancelClose()
    -- C_Timer.NewTimer is UITimerDocumentation.lua:47. One shot, three seconds
    -- after the last handoff. The callback drops its own handle first so the
    -- hide that follows does not cancel a timer that already ran.
    closeTimer = C_Timer.NewTimer(3, function()
        closeTimer = nil
        if tradeTicker then tradeTicker:Cancel() end
        tradeTicker = nil
        if tradeFrame then tradeFrame:Hide() end
    end)
end

local function AbortInsert()
    tradeToken = tradeToken + 1
    ClearStagger()
    activeTrade = nil
    if cursorOwned then
        cursorOwned = false
        if type(ClearCursor) == "function" then pcall(ClearCursor) end
    end
end

local function DropAccept()
    acceptLocked = false
    acceptSnap = nil
    acceptPartner = nil
end

local function ClearSnap()
    slotSnap = {}
    snapPartner = nil
    DropAccept()
    if snapTimer and snapTimer.Cancel then snapTimer:Cancel() end
    snapTimer = nil
end

local function HoldSnap()
    if snapTimer and snapTimer.Cancel then snapTimer:Cancel() end
    snapTimer = C_Timer.NewTimer(SNAP_HOLD, function()
        snapTimer = nil
        slotSnap = {}
        snapPartner = nil
        DropAccept()
    end)
end

-- Who received the copy, by drop key. Not a plain mark: a correction, or a trade
-- with the wrong person, leaves the current winner still waiting for the item.
local function AdoptHanded(state)
    local saved = type(state) == "table" and state.tradeHanded or nil
    local out = {}
    if type(saved) ~= "table" then return out end
    for key, guid in pairs(saved) do
        if type(key) == "string" and key ~= "" then out[key] = guid end
    end
    return out
end

local function Handed(row)
    if not row.winnerGUID then return false end
    if handed[row.dropKey] == row.winnerGUID then return true end
    local entry = Carry.Entry(row.dropKey)
    return entry ~= nil and entry.handed == row.winnerGUID
end

-- A carried row keeps the mark on its entry and on its own session, when
-- that is still in memory. The current session's set is not its set.
local function RememberHanded(key, receiver)
    if type(key) ~= "string" or key == "" or not receiver then return end
    local entry = Carry.Entry(key)
    local state = State()
    if entry and not (type(state) == "table" and state.sessionId == entry.sessionId) then
        entry.handed = receiver
        local lc = KART.LC
        local own = lc and lc.State and lc.State(entry.sessionId)
        if RealSession(own) then
            if type(own.tradeHanded) ~= "table" then own.tradeHanded = {} end
            own.tradeHanded[key] = receiver
        end
        return
    end
    handed[key] = receiver
    if type(state) ~= "table" or state.test == true then return end
    if type(state.tradeHanded) ~= "table" then state.tradeHanded = {} end
    state.tradeHanded[key] = receiver
end

-- Bag slot and the tooltip's trade window, from the last full walk.
-- The one-second tick does not walk again while this is fresh.
local spots = {}
local spotsFresh = false

local function ForgetSpots()
    spotsFresh = false
end

function LCTrade.Spot(dropKey)
    local spot = spots[dropKey]
    if type(spot) ~= "table" then return nil end
    return spot.bag, spot.slot, spot.expires
end

local function NoteSession(state)
    local id = type(state) == "table" and state.sessionId or nil
    if type(id) ~= "string" or id == "" then id = nil end
    if id == seenSession then return end
    seenSession = id
    handed = AdoptHanded(state)
    activeTrade = nil
    ClearSnap()
    tradeToken = tradeToken + 1
    ClearStagger()
    CancelClose()
    ForgetSpots()
end

local function HasHanded()
    if next(handed) ~= nil then return true end
    for i = 1, #carry do
        if carry[i].handed then return true end
    end
    return false
end

local function Placed(key)
    return activeTrade and activeTrade.placed and activeTrade.placed[key] == true
end

-- C_Container.GetContainerItemInfo is ContainerDocumentation.lua:75.
-- ContainerItemInfo.isBound is ContainerDocumentation.lua:256.
-- false is not bound, so a BoE recipe with no trade-time line stays ready.
-- true, a secret, or no answer keeps the tooltip path. That path is the
-- only one that can still call the item bound.
local function BoundFlag(bag, slot)
    local ask = C_Container and C_Container.GetContainerItemInfo
    if type(ask) ~= "function" then return nil end
    local ok, info = pcall(ask, bag, slot)
    if not ok or type(info) ~= "table" then return nil end
    local flag = info.isBound
    if KAUtil.IsSecret(flag) then return nil end
    if flag == false then return false end
    if flag == true then return true end
    return nil
end

-- C_Item.IsBoundToAccountUntilEquip is ItemDocumentation.lua:434.
-- ItemLocation:CreateFromBagAndSlot is
-- Blizzard_ObjectAPI/Mainline/ItemLocation.lua.annotated.lua:9.
-- true is not tradable. false, a secret, a throw, or a missing API leaves
-- the bind flag in charge, so a BoE recipe is not locked by this check.
local function WarboundUntilEquip(bag, slot)
    local ask = C_Item and C_Item.IsBoundToAccountUntilEquip
    local create = ItemLocation and ItemLocation.CreateFromBagAndSlot
    if type(ask) ~= "function" or type(create) ~= "function" then return nil end
    local placed, where = pcall(create, ItemLocation, bag, slot)
    if not placed or where == nil then return nil end
    local ok, flag = pcall(ask, where)
    if not ok or KAUtil.IsSecret(flag) then return nil end
    if flag == true then return true end
    return false
end

-- A test session's copies are not the player's backpack. The row is soulbound
-- and has the whole trade window left, so the clock stays on.
local function BagKind(bag, slot)
    if TestRows() then return "ready", false, LCSession.TRADE_SECONDS end
    if WarboundUntilEquip(bag, slot) == true then return "bound", false, nil end
    if BoundFlag(bag, slot) == false then return "ready", true, nil end
    local reading = LCTrade.TradeReading(bag, slot)
    if reading == nil then return "bound", false, nil end
    return "ready", false, reading
end

-- An unbound recipe has no trade line and can be traded all the same.
function LCTrade.CanTrade(bag, slot)
    return (BagKind(bag, slot)) == "ready"
end

-- The drops of the session, also the ones nobody was awarded yet.
local function KnownDrops(state)
    return type(state) == "table" and state.drops or {}
end

-- The bag slot of every row, by drop key. Each pass runs over all rows before the next one.
local function LocateAll(state, rows)
    local loot = KART.LCLoot
    local used, found = {}, {}
    if not loot or not loot.FindBag then return found end
    local drops = KnownDrops(state)
    for p = 1, #loot.BAG_PASSES do
        for i = 1, #rows do
            local key, drop = rows[i].dropKey, DropOf(state, rows[i])
            if not found[key] and type(drop) == "table" then
                local bag, slot = loot.FindBag(drop.itemID, drop.link, used, drops, loot.BAG_PASSES[p])
                if bag then found[key] = { bag = bag, slot = slot } end
            end
        end
    end
    return found
end

-- The bag slots of the awards that still wait for their trade, keyed as in FindBag.
function LCTrade.WaitingSlots()
    local state = State()
    NoteSession(state)
    local rows, open, out = MyRows(state).trade, {}, {}
    for i = 1, #rows do
        if not Handed(rows[i]) then open[#open + 1] = rows[i] end
    end
    for _, at in pairs(LocateAll(state, open)) do out[at.bag * 1000 + at.slot] = true end
    return out
end

local function KeepSpot(key, bag, slot, reading)
    local expires
    if type(reading) == "number" then
        local now = GetServerTime()
        if type(now) == "number" then expires = now + reading end
    end
    spots[key] = { bag = bag, slot = slot, expires = expires }
end

local function ClassifyTrade(state, rows)
    local open, out = {}, {}
    spots = {}
    for i = 1, #rows do
        local row = rows[i]
        if Handed(row) then
            out[row.dropKey] = { kind = "handed" }
        elseif Placed(row.dropKey) then
            out[row.dropKey] = { kind = "trading" }
        else
            open[#open + 1] = row
        end
    end
    local found = LocateAll(state, open)
    for i = 1, #open do
        local key = open[i].dropKey
        local at = found[key]
        local bag, slot, kind, unbound, reading = nil, nil, "missing", false, nil
        if at then
            bag, slot = at.bag, at.slot
            kind, unbound, reading = BagKind(bag, slot)
        end
        KeepSpot(key, bag, slot, reading)
        out[key] = {
            kind = kind, bag = bag, slot = slot, unbound = unbound or nil,
        }
    end
    spotsFresh = true
    return out
end

function LCTrade.OpenCount()
    local state = State()
    local rows = MyRows(state)
    local n = #rows.notHeld
    for i = 1, #rows.trade do
        if not Handed(rows.trade[i]) then n = n + 1 end
    end
    return n
end

function LCTrade.RowStatus(dropKey)
    if type(dropKey) ~= "string" then return nil end
    local state = State()
    local rows = MyRows(state).trade
    local classed = ClassifyTrade(state, rows)
    local info = classed[dropKey]
    if info then return info.kind end
    return nil
end

function LCTrade.Active()
    return activeTrade
end

function LCTrade.Groups()
    return shownGroups
end

function LCTrade.Cards()
    return #shownGroups
end

function LCTrade.Listening()
    return listening == true
end

function LCTrade.Frame()
    return tradeFrame
end

local function ContentSize()
    local ui = KART.UI
    if ui and type(ui.lastContentSize) == "number" then return ui.lastContentSize end
    return 13
end

local function MinWidthFor(lineH, content)
    if lineH >= 18 or content >= 18 then return 320 end
    return 260
end

local function MetricsFrom(base, content)
    local lineH = base.lineH
    local badgeH = base.badgeH or math.max(20, lineH + 6)
    return {
        content = content,
        lineH = lineH,
        headerH = base.headerH,
        rowH = base.rowH,
        btnH = base.btnH,
        subH = base.subH,
        badgeH = badgeH,
        countH = badgeH,
        minW = MinWidthFor(lineH, content),
    }
end

local function MetricsAlone(content)
    local lineH = 13
    if tradeTitle and tradeTitle.GetStringHeight then
        local h = tradeTitle:GetStringHeight()
        if type(h) == "number" and h >= 1 then lineH = math.ceil(h) end
    end
    local badgeH = math.max(20, lineH + 6)
    return {
        content = content,
        lineH = lineH,
        headerH = math.max(34, lineH + 18),
        rowH = math.max(26, lineH + 8),
        btnH = math.max(24, lineH + 10),
        subH = math.max(11, lineH - 2),
        badgeH = badgeH,
        countH = badgeH,
        minW = MinWidthFor(lineH, content),
    }
end

local function Metrics()
    local windows = KART.LCWindows
    local base = windows and windows.Metrics and windows.Metrics()
    local content = ContentSize()
    if type(base) == "table" then return MetricsFrom(base, content) end
    return MetricsAlone(content)
end

local function Minimized()
    return KART_Settings ~= nil and KART_Settings.lcTradeMin == true
end

function LCTrade.Minimized()
    return Minimized()
end

local function Accent()
    local ui = KART.UI
    if ui and ui.AccentColor then
        local r, g, b = ui:AccentColor()
        if type(r) == "number" then return r, g, b end
    end
    return 1, 1, 1
end

local function StatusColor(kind)
    if kind == "handed" then return RGB(KART.SUCCESS, 0.4) end
    if kind == "bound" then return RGB(KART.DANGER, 0.5) end
    if kind == "missing" then return 0.55, 0.58, 0.62 end
    if kind == "trading" then return RGB(KART.WARNING, 0.8) end
    return Accent()
end

local function StatusKey(kind)
    if kind == "handed" then return "LC_TRADE_HANDED" end
    if kind == "trading" then return "LC_TRADE_IN" end
    if kind == "bound" then return "LC_TRADE_BOUND" end
    if kind == "missing" then return "LC_TRADE_MISSING" end
    return "LC_TRADE_READY"
end

local function TipFor(kind)
    if kind == "missing" then return TradeText("LC_TRADE_TIP_MISSING") end
    if kind == "bound" then return TradeText("LC_TRADE_TIP_BOUND") end
    return nil
end

local function ClockPaint(deadline)
    local left = Remaining(deadline)
    if type(left) ~= "number" then return "—", 0.75, 0.75, 0.75 end
    if left < 0 then
        local r, g, b = RGB(KART.DANGER, 0.5)
        return TradeText("LC_TRADE_SHORT"), r, g, b
    end
    local text = LCTrade.FormatLeft(left) or "—"
    if left >= 1200 then return text, 0.75, 0.75, 0.75 end
    if left >= 300 then
        local r, g, b = RGB(KART.WARNING, 0.8)
        return text, r, g, b
    end
    local r, g, b = RGB(KART.DANGER, 0.5)
    return text, r, g, b
end

local function BracketName(text)
    if type(text) ~= "string" then return "" end
    local name = text:match("%[(.-)%]")
    if type(name) == "string" and name ~= "" then return name end
    return text
end

-- Midnight links use |cnIQn: and carry no |cff colour. The item record is the
-- source; the colour code is only the fallback.
-- C_Item.GetItemQualityColor is ItemDocumentation.lua:333. A missing function
-- falls through to the plain quality colours, then to |cff.
local QUALITY_RGB = {
    [0] = { 0.62, 0.62, 0.62 },
    [1] = { 1, 1, 1 },
    [2] = { 0.12, 1, 0 },
    [3] = { 0, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.87 },
    [5] = { 1, 0.50, 0 },
    [6] = { 0.90, 0.80, 0.50 },
    [7] = { 0.00, 0.80, 1 },
}

local function QualityIndex(text)
    if C_Item and C_Item.GetItemInfo then
        local q = select(3, C_Item.GetItemInfo(text))
        if type(q) == "number" then return q end
    end
    if type(text) ~= "string" then return nil end
    local n = text:match("|cnIQ(%d+):")
    if n then return tonumber(n) end
    return nil
end

local function QualityColor(text)
    local q = QualityIndex(text)
    if type(q) == "number" then
        if C_Item and C_Item.GetItemQualityColor then
            local r, g, b = C_Item.GetItemQualityColor(q)
            if type(r) == "number" then return r, g, b end
        end
        local row = QUALITY_RGB[q]
        if row then return row[1], row[2], row[3] end
    end
    if type(text) ~= "string" then return 1, 1, 1 end
    local hex = text:match("|c[fF][fF](%x%x%x%x%x%x)")
    if not hex then return 1, 1, 1 end
    local r = tonumber(hex:sub(1, 2), 16)
    local g = tonumber(hex:sub(3, 4), 16)
    local b = tonumber(hex:sub(5, 6), 16)
    if not r or not g or not b then return 1, 1, 1 end
    return r / 255, g / 255, b / 255
end

local function ClassFile(guid)
    local unit = UnitOf(guid)
    if unit and UnitClass then
        local _, file = UnitClass(unit)
        if type(file) == "string" and file ~= "" then return file end
    end
    local test = KART.LCTest
    if test and test.ClassFile then
        local file = test.ClassFile(guid)
        if type(file) == "string" and file ~= "" then return file end
    end
    return nil
end

local function ClassColor(guid)
    local r, g, b = KAUtil.ClassColor(ClassFile(guid))
    if r then return r, g, b end
    return 1, 1, 1
end

local function InRange(unit)
    return type(CheckInteractDistance) == "function" and unit
        and CheckInteractDistance(unit, 2) == true
end

local function RangeColor(unit)
    if InCombat() then return RGB(KART.WARNING, 0.8) end
    if InRange(unit) then return RGB(KART.SUCCESS, 0.4) end
    return RGB(KART.DANGER, 0.5)
end

local function HookTip(widget)
    if not widget or widget._lcTip then return end
    widget._lcTip = true
    widget:EnableMouse(true)
    widget:SetScript("OnEnter", function(self)
        local tip = self.tooltipText
        if type(tip) ~= "string" or tip == "" or type(GameTooltip) ~= "table" then return end
        if GameTooltip.SetOwner then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
        -- GameTooltip:SetText is GameTooltip.lua:190. The last argument wraps.
        if GameTooltip.SetText then GameTooltip:SetText(tip, 1, 1, 1, nil, true) end
        if GameTooltip.Show then GameTooltip:Show() end
    end)
    widget:SetScript("OnLeave", function()
        if type(GameTooltip) == "table" and GameTooltip.Hide then GameTooltip:Hide() end
    end)
end

local function MakeBadge(parent)
    local windows = KART.LCWindows
    if windows and windows.CreateBadge then
        local badge = windows.CreateBadge(parent)
        HookTip(badge)
        return badge
    end
    local badge = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    local ui = KART.UI
    if ui and ui.SetPixelBackdrop then ui:SetPixelBackdrop(badge, CARD_BACKDROP) end
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge.text:SetPoint("CENTER")
    if ui and ui.RegisterLabel then ui:RegisterLabel(badge.text) end
    function badge:SetBadge(text, r, g, b, bgAlpha)
        self.text:SetText(text or "")
        self.text:SetTextColor(r or 1, g or 1, b or 1)
        local measured = KART.LCWindows and KART.LCWindows.TextWidth(self.text) or 0
        local w = (measured or 0) + 16
        if w < 40 then w = 40 end
        self:SetWidth(w)
        if self.SetBackdropColor then self:SetBackdropColor(r or 1, g or 1, b or 1, bgAlpha or 0.25) end
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(r or 1, g or 1, b or 1, 0.85) end
    end
    HookTip(badge)
    return badge
end

-- Same rules as LCWindows.ModifiedItemClick. This icon is built only when
-- that file did not load. IsModifiedClick is Core/Data/Wiki.lua:7314.
-- HandleModifiedItemClick is live ItemButtonTemplate.lua:372-404.
local function ClickModifiedItem(link)
    if type(link) ~= "string" or link == "" then return false end
    if type(IsModifiedClick) == "function" and type(HandleModifiedItemClick) == "function" then
        if IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")
            or IsModifiedClick("EXPANDITEM") then
            return HandleModifiedItemClick(link) and true or false
        end
        return false
    end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
        and type(ChatEdit_InsertLink) == "function" then
        ChatEdit_InsertLink(link)
        return true
    end
    return false
end

local function MakeIcon(parent, size)
    local windows = KART.LCWindows
    if windows and windows.CreateItemIcon then return windows.CreateItemIcon(parent, size) end
    local icon = CreateFrame("Frame", nil, parent)
    icon:SetSize(size, size)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints()
    local ui = KART.UI
    if ui and ui.CropSpellIcon then ui.CropSpellIcon(icon.tex) end
    function icon:SetItem(link)
        self.link = link
        local id = LinkID(link)
        if id and C_Item and C_Item.GetItemIconByID and self.tex.SetTexture then
            self.tex:SetTexture(C_Item.GetItemIconByID(id))
        end
    end
    icon:EnableMouse(true)
    icon:SetScript("OnEnter", function(self)
        if type(self.link) ~= "string" or type(GameTooltip) ~= "table" then return end
        if GameTooltip.SetOwner then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
        if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink(self.link) end
        if GameTooltip.Show then GameTooltip:Show() end
    end)
    icon:SetScript("OnLeave", function()
        if type(GameTooltip) == "table" and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    icon:SetScript("OnMouseUp", function(self)
        if type(self.link) ~= "string" then return end
        local shared = KART.LCWindows
        if shared and shared.ModifiedItemClick then
            shared.ModifiedItemClick(self.link)
            return
        end
        ClickModifiedItem(self.link)
    end)
    return icon
end

local function MakeScroll(parent)
    local ui = KART.UI
    if ui and ui.CreateScrollArea then
        return ui:CreateScrollArea(parent, nil, { trackWidth = 14, thumbWidth = 6, thumbHeight = 28, alpha = 0.6 })
    end
    local area = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", nil, area)
    child:SetSize(422, 1)
    area:SetScrollChild(child)
    local thumb = ui and ui.StripScrollbarTextures and ui:StripScrollbarTextures(area)
    if thumb and thumb.SetSize then thumb:SetSize(6, 28) end
    if ui and ui.RegisterAccentTexture then ui:RegisterAccentTexture(thumb, 0.6) end
    function area:UpdateScrollVisibility(contentHeight)
        child:SetHeight(math.max(contentHeight or 1, 1))
    end
    return area, child, thumb
end

local function RememberEscape(frame)
    if frame._lcEscape then return end
    frame._lcEscape = true
    if KART.RegisterEscapeFrame then
        KART.RegisterEscapeFrame(frame)
        return
    end
    local name = frame:GetName()
    if not name or type(UISpecialFrames) ~= "table" then return end
    tInsertUnique(UISpecialFrames, name)
end

local function SavePos(self)
    local x = self.GetLeft and self:GetLeft() or nil
    local y = self.GetTop and self:GetTop() or nil
    if type(x) ~= "number" or type(y) ~= "number" or not KART_Settings then return end
    KART_Settings.lcTradePos = { x = x, y = y }
end

local function Anchor()
    if anchored or not tradeFrame then return end
    anchored = true
    local pos = KART_Settings and KART_Settings.lcTradePos
    local x, y = pos and pos.x, pos and pos.y
    local ui = KART.UI
    if ui and ui.IsSavedPosOnScreen and ui.IsSavedPosOnScreen(x, y) then
        tradeFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
        return
    end
    tradeFrame:SetPoint("TOPLEFT", UIParent, "CENTER", -658, -116)
end

local lastBody = 0
local StartClock, StopClock, ExpireSpots

function StopClock()
    if not tradeTicker then return end
    tradeTicker:Cancel()
    tradeTicker = nil
end

function StartClock()
    StopClock()
    if not tradeFrame or not tradeFrame:IsShown() then return end
    -- C_Timer.NewTicker is UITimerDocumentation.lua:15. One second, and only
    -- while this window is on screen. Hide cancels it.
    -- BAG_UPDATE_DELAYED is Event.lua:141 and carries no payload. While the
    -- cache is fresh the tick only lays the window out again, so the hold
    -- clock moves and the bags stay unread. A saved trade window that has
    -- ended locks that row here, still without a bag walk.
    tradeTicker = C_Timer.NewTicker(1, function()
        if not tradeFrame or not tradeFrame:IsShown() then
            StopClock()
            return
        end
        if spotsFresh then
            if ExpireSpots then ExpireSpots() end
            LCTrade.Layout(LCTrade.token or 0)
        else
            LCTrade.Refresh()
        end
    end)
end

local function BeginTrade(guid)
    if TestSession() or InCombat() then return end
    local unit = UnitOf(guid)
    if not InRange(unit) or type(InitiateTrade) ~= "function" then return end
    pcall(InitiateTrade, unit)
end

local function HidePool(pool)
    for i = 1, #pool do pool[i]:Hide() end
end

local function NewRow()
    local row = CreateFrame("Frame", nil, scrollChild)
    local ui = KART.UI
    row.icon = MakeIcon(row, 20)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.clock = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.held = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.status = MakeBadge(row)
    if ui and ui.RegisterLabel then
        ui:RegisterLabel(row.name)
        ui:RegisterLabel(row.clock)
        ui:RegisterLabel(row.held)
    end
    row.name:SetWordWrap(false)
    row.name:SetJustifyH("LEFT")
    row.clock:SetWordWrap(false)
    row.clock:SetJustifyH("RIGHT")
    row.held:SetWordWrap(false)
    row.held:SetJustifyH("RIGHT")
    if row.name.SetMaxLines then row.name:SetMaxLines(1) end
    if row.clock.SetMaxLines then row.clock:SetMaxLines(1) end
    if row.held.SetMaxLines then row.held:SetMaxLines(1) end
    row.name._lcKind = "text"
    row.clock._lcKind = "text"
    row.held._lcKind = "text"
    local function menu(_, button)
        if button == "RightButton" then Carry.Menu(row) end
    end
    row:SetScript("OnMouseUp", menu)
    row.status:SetScript("OnMouseUp", menu)
    rowPool[#rowPool + 1] = row
    return row
end

local function TakeRow()
    for i = 1, #rowPool do
        if not rowPool[i]:IsShown() then return rowPool[i] end
    end
    return NewRow()
end

local function NewCard()
    local card = CreateFrame("Frame", nil, scrollChild, "BackdropTemplate")
    local ui = KART.UI
    if ui and ui.SetPixelBackdrop then ui:SetPixelBackdrop(card, CARD_BACKDROP) end
    if card.SetBackdropColor then card:SetBackdropColor(0.08, 0.08, 0.09, 0.92) end
    if card.SetBackdropBorderColor then card:SetBackdropBorderColor(0.18, 0.18, 0.22, 1) end
    card.name = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if ui and ui.RegisterLabel then ui:RegisterLabel(card.name) end
    card.name:SetWordWrap(false)
    card.name:SetJustifyH("LEFT")
    if card.name.SetMaxLines then card.name:SetMaxLines(1) end
    card.name._lcKind = "text"
    card.warn = card:CreateTexture(nil, "ARTWORK")
    card.warn:SetWidth(3)
    local wr, wg, wb = RGB(KART.WARNING, 0.8)
    if card.warn.SetColorTexture then card.warn:SetColorTexture(wr, wg, wb, 1) end
    if ui and ui.CreateModernButton then
        card.tradeBtn = ui:CreateModernButton(card, TradeText("LC_TRADE_REMIND"))
        card.tradeBtn.label = card.tradeBtn.text
        card.tradeBtn._lcKind = "button"
        if card.tradeBtn.text then card.tradeBtn.text._lcKind = "text" end
        card.tradeBtn:SetScript("OnClick", function(self)
            BeginTrade(self:GetParent().guid)
        end)
    end
    card.dot = card:CreateTexture(nil, "OVERLAY")
    card.dot:SetSize(8, 8)
    card.hint = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.hint._lcKind = "text"
    if card.hint.SetJustifyH then card.hint:SetJustifyH("LEFT") end
    if card.hint.SetWordWrap then card.hint:SetWordWrap(false) end
    if card.hint.SetMaxLines then card.hint:SetMaxLines(1) end
    if ui and ui.RegisterLabel then ui:RegisterLabel(card.hint) end
    cardPool[#cardPool + 1] = card
    return card
end

local function TakeCard()
    for i = 1, #cardPool do
        if not cardPool[i]:IsShown() then
            cardPool[i]:SetParent(scrollChild)
            return cardPool[i]
        end
    end
    return NewCard()
end

-- Kopf is the name band. Polster is the 8px under the last row. A hint
-- sits in its own band and is not part of that pad.
local function HeadBand(m)
    return math.max(26, m.lineH + 12)
end

local function CardHeight(group, m)
    local extra = 0
    if group.hint then extra = 4 + m.subH end
    return HeadBand(m) + #group.rows * m.rowH + 8 + extra
end

local function FillTradeRow(widget, row, info, m, state)
    local text = ItemOf(state, row)
    local st = info and info.kind or "ready"
    widget.held:Hide()
    widget.icon:SetSize(20, 20)
    if widget.icon.SetItem then widget.icon:SetItem(text) end
    Point(widget.icon, "LEFT", widget, "LEFT", 0, 0)
    local nr, ng, nb = QualityColor(text)
    widget.name:SetText(BracketName(text))
    widget.name:SetTextColor(nr, ng, nb)
    widget.name:SetHeight(m.lineH)
    widget.clock:SetHeight(m.lineH)
    local sr, sg, sb = StatusColor(st)
    widget.status.badgeH = m.badgeH
    widget.status:SetBadge(TradeText(StatusKey(st)), sr, sg, sb, 0.25)
    widget.status.tooltipText = TipFor(st)
    -- Only a carried row has the menu. A current row is still the council's
    -- to take back or correct.
    widget.carriedKey = row.carried and row.dropKey or nil
    if widget.EnableMouse then widget:EnableMouse(row.carried == true) end
    if row.carried then
        local hint = TradeText("LC_TRADE_SKIP_TIP")
        local tip = widget.status.tooltipText
        widget.status.tooltipText = tip and (tip .. "\n" .. hint) or hint
    end
    widget.status:Show()
    -- An unbound item has no trade window, so the hold deadline stays off it.
    local deadline = row.deadline
    if info and info.unbound then deadline = nil end
    local clock, cr, cg, cb = ClockPaint(deadline)
    widget.clock:SetText(clock)
    widget.clock:SetTextColor(cr, cg, cb)
    widget.clock:Show()
    Point(widget.status, "RIGHT", widget, "RIGHT", 0, 0)
    Point(widget.clock, "RIGHT", widget.status, "LEFT", -6, 0)
    local clockW = KART.LCWindows and KART.LCWindows.TextWidth(widget.clock) or 0
    widget.clock:SetWidth(math.max(52, clockW))
    widget.name:ClearAllPoints()
    widget.name:SetPoint("LEFT", widget.icon, "RIGHT", 6, 0)
    widget.name:SetPoint("RIGHT", widget.clock, "LEFT", -6, 0)
    if st == "handed" or st == "missing" then widget:SetAlpha(0.55) else widget:SetAlpha(1) end
end

local function FillNoteRow(widget, row, kind, state, m)
    local text = ItemOf(state, row)
    widget.carriedKey = nil
    if widget.EnableMouse then widget:EnableMouse(false) end
    widget.clock:Hide()
    widget.status:Hide()
    widget.icon:SetSize(20, 20)
    if widget.icon.SetItem then widget.icon:SetItem(text) end
    Point(widget.icon, "LEFT", widget, "LEFT", 0, 0)
    local nr, ng, nb = QualityColor(text)
    widget.name:SetText(BracketName(text))
    widget.name:SetTextColor(nr, ng, nb)
    widget.name:SetHeight(m.lineH)
    widget.held:SetHeight(m.lineH)
    widget:SetAlpha(1)
    if kind == "notHeld" then
        widget.held:SetText(Format("LC_TRADE_HELD_BY", NameOf(row.playerGUID)))
        widget.held:Show()
        Point(widget.held, "RIGHT", widget, "RIGHT", 0, 0)
        widget.held:SetWidth(180)
        widget.name:ClearAllPoints()
        widget.name:SetPoint("LEFT", widget.icon, "RIGHT", 6, 0)
        widget.name:SetPoint("RIGHT", widget.held, "LEFT", -6, 0)
        return
    end
    widget.held:SetText(TradeText("LC_TRADE_WAITING"))
    widget.held:SetTextColor(0.62, 0.64, 0.68)
    widget.held:Show()
    Point(widget.held, "RIGHT", widget, "RIGHT", 0, 0)
    widget.held:SetWidth(160)
    widget.name:ClearAllPoints()
    widget.name:SetPoint("LEFT", widget.icon, "RIGHT", 6, 0)
    widget.name:SetPoint("RIGHT", widget.held, "LEFT", -6, 0)
end

-- A winner card keeps its button so the header does not jump. With no ready
-- row left it is disabled: everything handed, or nothing in the bags still
-- has a trade timer. Owed cards stay clickable.
local function OfferOf(group, classed)
    if group.kind ~= "trade" then return "open" end
    local stuck = false
    for i = 1, #group.rows do
        local info = classed and classed[group.rows[i].dropKey]
        local kind = info and info.kind or "ready"
        if kind == "ready" then return "open" end
        if kind == "missing" or kind == "bound" then stuck = true end
    end
    if stuck then return "none" end
    return "done"
end

-- Trade tests boot without the shared chrome file. The button still has a
-- width then: the label measure is zero and the 64px floor stands.
local function RemindWidth(text)
    local windows = KART.LCWindows
    if not windows or not windows.TextWidth then return 0 end
    return windows.TextWidth(text) or 0
end

local function PlaceButton(card, group, classed, m)
    local btn = card.tradeBtn
    if not btn then return end
    if group.kind == "notHeld" then
        btn:Hide()
        card.dot:Hide()
        return
    end
    if btn.text then btn.text:SetText(TradeText("LC_TRADE_REMIND")) end
    local wide = 64
    if btn.text and btn.text.GetStringWidth then
        wide = math.max(64, RemindWidth(btn.text) + 16)
    end
    local head = HeadBand(m)
    btn:SetSize(1, math.max(18, m.btnH - 2))
    local ui = KART.UI
    if ui and ui.FitButtonToLabel then ui:FitButtonToLabel(btn, 16) end
    if (btn:GetWidth() or 0) < wide then btn:SetSize(wide, math.max(18, m.btnH - 2)) end
    Point(btn, "RIGHT", card, "TOPRIGHT", -8, -head / 2)
    -- A test can show the row. It cannot start Blizzard's trade.
    if TestSession() then
        btn.tooltipText = nil
        if btn.SetMotionScriptsWhileDisabled then btn:SetMotionScriptsWhileDisabled(true) end
        if btn.Disable then btn:Disable() end
        if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.35, 0.35, 0.35, 1) end
        btn:Show()
        card.dot:Hide()
        return
    end
    local offer = OfferOf(group, classed)
    if offer == "open" then
        btn.tooltipText = nil
        if btn.Enable then btn:Enable() end
        local rr, rg, rb = RangeColor(UnitOf(group.guid))
        if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(rr, rg, rb, 1) end
        btn:Show()
        Point(card.dot, "RIGHT", btn, "LEFT", -6, 0)
        if card.dot.SetColorTexture then card.dot:SetColorTexture(rr, rg, rb, 1) end
        card.dot:Show()
        return
    end
    local tip = offer == "none" and "LC_TRADE_TIP_NONE" or "LC_TRADE_TIP_ALL"
    btn.tooltipText = TradeText(tip)
    -- Button.lua:168. A disabled button does not run OnEnter unless asked.
    if btn.SetMotionScriptsWhileDisabled then btn:SetMotionScriptsWhileDisabled(true) end
    if btn.Disable then btn:Disable() end
    if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.35, 0.35, 0.35, 1) end
    btn:Show()
    card.dot:Hide()
end

local function FillCard(card, group, classed, state, m)
    card.guid = group.guid
    card.kind = group.kind
    card:SetWidth(422)
    card:SetHeight(CardHeight(group, m))
    if card.SetBackdropColor then card:SetBackdropColor(0.08, 0.08, 0.09, 0.92) end
    local title
    if group.kind == "owed" then
        title = Format("LC_TRADE_FROM", NameOf(group.guid))
    elseif group.kind == "notHeld" then
        title = TradeText("LC_TRADE_NOT_HELD")
    else
        title = NameOf(group.guid)
        if group.count > 1 then title = title .. " " .. Format("LC_TRADE_COUNT", group.count) end
    end
    card.name:SetText(title)
    if group.kind == "notHeld" then
        local wr, wg, wb = RGB(KART.WARNING, 0.8)
        card.name:SetTextColor(wr, wg, wb)
    else
        card.name:SetTextColor(ClassColor(group.guid))
    end
    PlaceButton(card, group, classed, m)
    local head = HeadBand(m)
    local mid = -head / 2
    card.name:ClearAllPoints()
    card.name:SetJustifyH("LEFT")
    card.name:SetPoint("LEFT", card, "TOPLEFT", 8, mid)
    card.name:SetHeight(m.lineH)
    if group.kind == "notHeld" or not card.tradeBtn or not card.tradeBtn:IsShown() then
        card.name:SetPoint("RIGHT", card, "TOPRIGHT", -8, mid)
    elseif card.dot and card.dot:IsShown() then
        card.name:SetPoint("RIGHT", card.dot, "LEFT", -6, 0)
    else
        card.name:SetPoint("RIGHT", card.tradeBtn, "LEFT", -6, 0)
    end
    if group.kind == "trade" then
        card.warn:Hide()
    else
        local er, eg, eb
        if group.kind == "owed" then
            er, eg, eb = Accent()
        else
            er, eg, eb = RGB(KART.WARNING, 0.8)
        end
        if card.warn.SetColorTexture then card.warn:SetColorTexture(er, eg, eb, 1) end
        card.warn:ClearAllPoints()
        card.warn:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
        card.warn:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 0, 0)
        card.warn:SetWidth(3)
        card.warn:Show()
    end
    local y = head
    for i = 1, #group.rows do
        local widget = TakeRow()
        widget:SetParent(card)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -y)
        widget:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -y)
        widget:SetHeight(m.rowH)
        if group.kind == "trade" then
            FillTradeRow(widget, group.rows[i], classed[group.rows[i].dropKey], m, state)
        else
            FillNoteRow(widget, group.rows[i], group.kind, state, m)
        end
        widget:Show()
        y = y + m.rowH
    end
    if group.hint then
        card.hint:SetText(Format("LC_TRADE_MORE", group.hint))
        card.hint:SetTextColor(0.7, 0.7, 0.7)
        card.hint:ClearAllPoints()
        card.hint:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 8)
        card.hint:SetSize(406, m.subH)
        card.hint:Show()
    else
        card.hint:Hide()
    end
    card:Show()
end

local function PushGroup(groups, index, guid, kind)
    local found = guid and index[guid]
    if found then return found end
    local group = { kind = kind, guid = guid, rows = {} }
    if guid then index[guid] = group end
    groups[#groups + 1] = group
    return group
end

local function HintOf(group, classed)
    if group.kind ~= "trade" then return nil end
    local n = 0
    for i = 1, #group.rows do
        local info = classed[group.rows[i].dropKey]
        local kind = info and info.kind
        if kind == "ready" or kind == "trading" then n = n + 1 end
    end
    if n > TRADE_SLOTS then return n - TRADE_SLOTS end
    return nil
end

local function BuildModel()
    local state = State()
    NoteSession(state)
    local rows = MyRows(state)
    local classed = ClassifyTrade(state, rows.trade)
    local groups, winners, holders = {}, {}, {}
    for i = 1, #rows.trade do
        local row = rows.trade[i]
        local group = PushGroup(groups, winners, row.winnerGUID, "trade")
        group.rows[#group.rows + 1] = row
    end
    if #rows.notHeld > 0 then
        local group = PushGroup(groups, {}, nil, "notHeld")
        group.rows = rows.notHeld
    end
    for i = 1, #rows.owed do
        local row = rows.owed[i]
        local group = PushGroup(groups, holders, row.holderGUID, "owed")
        group.rows[#group.rows + 1] = row
    end
    for i = 1, #groups do
        groups[i].count = #groups[i].rows
        groups[i].hint = HintOf(groups[i], classed)
    end
    return state, groups, classed
end

local function ShownText(widget)
    if not widget or not widget.IsShown or not widget:IsShown() then return nil end
    if not widget.GetText then return nil end
    return widget:GetText()
end

-- The painted rows. A minimised window hides the pool, so this is empty then.
function LCTrade.RowTexts()
    local out = {}
    for i = 1, #rowPool do
        local row = rowPool[i]
        if row:IsShown() then
            local badge = row.status
            local status
            if badge and badge.IsShown and badge:IsShown() and badge.text and badge.text.GetText then
                status = badge.text:GetText()
            end
            out[#out + 1] = {
                name = row.name and row.name.GetText and row.name:GetText() or nil,
                clock = ShownText(row.clock),
                held = ShownText(row.held),
                status = status,
            }
        end
    end
    return out
end

-- The painted row frames, for the right-click tests.
function LCTrade.RowFrames()
    local out = {}
    for i = 1, #rowPool do
        if rowPool[i]:IsShown() then out[#out + 1] = rowPool[i] end
    end
    return out
end

function LCTrade.TradeButton(i)
    local card = shownCards[i]
    return card and card.tradeBtn or nil
end

function LCTrade.CardFrame(i)
    return shownCards[i]
end

local shownModel = { groups = {}, classed = {}, state = nil }

-- The open window keeps the hold clock until the saved trade window ends.
-- That flip uses the stored deadline only. It does not read the bags.
function ExpireSpots()
    local now = GetServerTime()
    if type(now) ~= "number" then return end
    local classed = shownModel.classed
    if type(classed) ~= "table" then return end
    for key, spot in pairs(spots) do
        if type(spot) == "table" and type(spot.expires) == "number" and now >= spot.expires then
            local info = classed[key]
            if type(info) == "table" and info.kind == "ready" then
                info.kind = "bound"
                info.unbound = nil
            end
        end
    end
end

local function PlaceHeaderButtons(frame, headerH)
    local minBtn = frame.minBtn
    if minBtn then
        if minBtn.text then
            minBtn.text:SetText(Minimized() and "+" or "–")
        end
        local tip = Minimized() and "LC_TIP_RESTORE" or "LC_TIP_MIN"
        minBtn.tooltipText = TradeText(tip)
    end
    local windows = KART.LCWindows
    if windows and windows.PlaceHeaderButtons then
        windows.PlaceHeaderButtons(frame, headerH)
        return minBtn or frame.close
    end
    local mid = -headerH / 2
    local close = frame.close
    if close then
        close:ClearAllPoints()
        close:SetPoint("RIGHT", frame, "TOPRIGHT", -6, mid)
    end
    if not minBtn then return close end
    minBtn:ClearAllPoints()
    if close then
        minBtn:SetPoint("RIGHT", close, "LEFT", -2, 0)
    else
        minBtn:SetPoint("RIGHT", frame, "TOPRIGHT", -6, mid)
    end
    return minBtn
end

local function CountPaint()
    local open = LCTrade.OpenCount()
    if open > 0 then
        local r, g, b = Accent()
        return Format("LC_TRADE_OPEN", open), r, g, b
    end
    if HasHanded() then
        local r, g, b = RGB(KART.SUCCESS, 0.4)
        return TradeText("LC_TRADE_DONE"), r, g, b
    end
    return Format("LC_TRADE_OPEN", 0), 0.62, 0.64, 0.68
end

local function PlaceCountBadge(frame, anchor, mid, m)
    local badge = frame.countBadge
    if not badge or not badge.SetBadge then return nil end
    local text, r, g, b = CountPaint()
    badge.badgeH = m.countH
    badge:SetBadge(text, r, g, b, 0.25)
    badge:ClearAllPoints()
    if anchor then
        badge:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
    else
        badge:SetPoint("RIGHT", frame, "TOPRIGHT", -8, mid)
    end
    badge:Show()
    return badge
end

local function TitleLimit(frame, badge)
    local windows = KART.LCWindows
    local limit = windows and windows.TextWidth and windows.TextWidth(tradeTitle) or 0
    if not badge or not badge.GetLeft or not frame.GetLeft then return limit end
    local left, edge = frame:GetLeft(), badge:GetLeft()
    if type(left) ~= "number" or type(edge) ~= "number" then return limit end
    local room = edge - left - 14 - 6
    if room > 1 and limit > room then return room end
    return limit
end

local function PlaceTitle(frame, badge, mid, m)
    if not tradeTitle then return end
    tradeTitle:ClearAllPoints()
    tradeTitle:SetPoint("LEFT", frame, "TOPLEFT", 14, mid)
    if tradeTitle.SetMaxLines then tradeTitle:SetMaxLines(1) end
    if tradeTitle.SetWordWrap then tradeTitle:SetWordWrap(false) end
    local windows = KART.LCWindows
    if windows and windows.CapTitle and badge then
        windows.CapTitle(tradeTitle, badge, 6, m.lineH, 0)
    elseif windows and windows.FitText then
        windows.FitText(tradeTitle, TitleLimit(frame, badge), m.lineH)
    end
    tradeTitle:Show()
end

-- LootCouncilWindows.lua loads first (.toc), so MoveHeaderLine places and pins it.
local function PlaceHeaderLine(frame, m)
    local windows = KART.LCWindows
    if windows and windows.MoveHeaderLine then
        windows.MoveHeaderLine(frame, m.headerH)
    end
end

local function PlaceHeader(m)
    local frame = tradeFrame
    local mid = -m.headerH / 2
    local anchor = PlaceHeaderButtons(frame, m.headerH)
    local badge = PlaceCountBadge(frame, anchor, mid, m)
    PlaceTitle(frame, badge, mid, m)
    PlaceHeaderLine(frame, m)
end

local function PaintChrome(minimized)
    if not tradeFrame then return end
    local windows = KART.LCWindows
    if windows and windows.PaintBorder and tradeFrame._lcDressed then
        windows.PaintBorder(tradeFrame, minimized)
        return
    end
    if not tradeFrame.SetBackdropBorderColor then return end
    if minimized then
        local r, g, b = Accent()
        tradeFrame:SetBackdropBorderColor(r, g, b, 0.8)
    else
        tradeFrame:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
    end
end

local function PlaceEmpty(m)
    local note = tradeFrame and tradeFrame.emptyLabel
    if not note then return end
    note:ClearAllPoints()
    note:SetPoint("TOP", tradeFrame, "TOP", 0, -(m.headerH + 24))
    note:SetText(TradeText("LC_TRADE_EMPTY"))
    note:SetTextColor(0.62, 0.64, 0.68)
    local windows = KART.LCWindows
    if windows and windows.FitText then
        windows.FitText(note, windows.TextWidth(note), m.lineH)
    end
    note:Show()
end

local function PlaceCards(m)
    local groups = shownModel.groups or {}
    local classed = shownModel.classed
    local state = shownModel.state
    HidePool(cardPool)
    HidePool(rowPool)
    shownGroups, shownCards = {}, {}
    local y = 0
    for i = 1, #groups do
        local card = TakeCard()
        FillCard(card, groups[i], classed, state, m)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + (card:GetHeight() or 0)
        if i < #groups then y = y + 8 end
        shownCards[i] = card
        shownGroups[i] = {
            kind = groups[i].kind, guid = groups[i].guid,
            count = groups[i].count, hint = groups[i].hint,
        }
    end
    lastBody = y
    if scrollChild then
        -- The anchor is set once. Clearing it on every tick fights the
        -- client scroller (the scroll range is the window's job).
        if scroll and scrollChild.GetNumPoints and scrollChild:GetNumPoints() == 0 then
            scrollChild:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
        end
        scrollChild:SetSize(422, math.max(lastBody, 1))
    end
end

local function ScreenSpan()
    local w, h = 1365.3333333333, 768
    if UIParent and UIParent.GetWidth then
        local ww, hh = UIParent:GetWidth(), UIParent:GetHeight()
        if type(ww) == "number" and ww > 0 then w = ww end
        if type(hh) == "number" and hh > 0 then h = hh end
    end
    return w, h
end

-- The old 236 cap hid the third winner. Grow with the rows, and stop at
-- the screen minus the 16px margin on both ends. Past that, the scroll moves.
local function CapHeight(raw)
    local _, vh = ScreenSpan()
    local cap = vh - 32
    if cap < 110 then cap = 110 end
    if raw < 110 then raw = 110 end
    if raw > cap then return cap end
    return raw
end

-- The 16px gap stays until the player drags. KeepOnScreen may lift the
-- window, and a later grow still uses 16. OnDragStop stores lcTradePos;
-- from then on the window stays put and only returns when it would leave
-- the screen. The left edge stays, so the gap to the panel stays.
-- Overlapping the vote is the fallback when the rows no longer fit under it.
local function DesignAnchor()
    local vw, vh = ScreenSpan()
    local dx = tradeFrame and tradeFrame._lcDefX or -658
    local dy = tradeFrame and tradeFrame._lcDefY or -116
    return vw / 2 + dx, vh / 2 + dy, vw, vh
end

local function PlayerMoved()
    if tradeFrame and tradeFrame._lcDragged then return true end
    local pos = KART_Settings and KART_Settings.lcTradePos
    return type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number"
end

local function ScreenMargin()
    if PlayerMoved() then return 0 end
    return 16
end

local function KeepOnScreen()
    if not tradeFrame or Minimized() then return end
    local top = tradeFrame:GetTop()
    local height = tradeFrame:GetHeight()
    if type(top) ~= "number" or type(height) ~= "number" or height <= 0 then return end
    local left = tradeFrame:GetLeft()
    local _, _, vw, vh = DesignAnchor()
    if type(left) ~= "number" then
        left = vw / 2 + (tradeFrame._lcDefX or -658)
    end
    local margin = ScreenMargin()
    local bottom = top - height
    if bottom >= margin - 0.01 and top <= vh - margin + 0.01 then return end
    local newTop = top
    if bottom < margin then newTop = margin + height end
    if newTop > vh - margin then newTop = vh - margin end
    tradeFrame:ClearAllPoints()
    tradeFrame:SetPoint("TOPLEFT", UIParent, "CENTER", left - vw / 2, newTop - vh / 2)
end

local function PlaceBody(m)
    local minimized = Minimized()
    PaintChrome(minimized)
    -- A minimized bar stays shown. Taking its name out of UISpecialFrames
    -- lets the next Escape reach the game menu. An expanded window still closes.
    local windows = KART.LCWindows
    if windows and windows.SetEscape then windows.SetEscape(tradeFrame, not minimized) end
    if minimized then
        if scroll then scroll:Hide() end
        if tradeFrame.headerLine then tradeFrame.headerLine:Hide() end
        if tradeFrame.emptyLabel then tradeFrame.emptyLabel:Hide() end
        HidePool(cardPool)
        HidePool(rowPool)
        tradeFrame:SetSize(m.minW, m.headerH)
        return
    end
    if tradeFrame.headerLine then tradeFrame.headerLine:Show() end
    local groups = shownModel.groups or {}
    if #groups == 0 then
        if scroll then scroll:Hide() end
        HidePool(cardPool)
        HidePool(rowPool)
        shownGroups, shownCards = {}, {}
        lastBody = 0
        PlaceEmpty(m)
    else
        if tradeFrame.emptyLabel then tradeFrame.emptyLabel:Hide() end
        if scroll then
            scroll:ClearAllPoints()
            scroll:SetPoint("TOPLEFT", tradeFrame, "TOPLEFT", 12, -(m.headerH + 8))
            scroll:SetPoint("BOTTOMRIGHT", tradeFrame, "BOTTOMRIGHT", -12, 10)
            scroll:Show()
        end
        PlaceCards(m)
    end
    local raw = CapHeight(m.headerH + 8 + lastBody + 10)
    tradeFrame:SetSize(tradeFrame._lcWidth or 460, raw)
    KeepOnScreen()
    -- The bar reads the scroll height, which follows this size. Measuring
    -- before SetSize hides the bar on the way out of a minimize.
    if #groups > 0 and scroll and scroll.UpdateScrollVisibility then
        scroll:UpdateScrollVisibility(math.max(lastBody, 1))
    end
end

function LCTrade.Layout(token)
    LCTrade.token = token
    LCTrade.paints = (LCTrade.paints or 0) + 1
    if not tradeFrame then return end
    local m = Metrics()
    -- CapTitle reads the badge's left edge, so the frame already has the
    -- width this pass keeps. A minimize would otherwise cap on the old width.
    tradeFrame:SetWidth(Minimized() and m.minW or (tradeFrame._lcWidth or 460))
    PlaceHeader(m)
    PlaceBody(m)
end

function LCTrade.Refresh()
    if not tradeFrame then return end
    local state, groups, classed = BuildModel()
    shownModel.state = state
    shownModel.groups = groups
    shownModel.classed = classed
    LCTrade.Layout(LCTrade.token or 0)
end

function LCTrade.IsShown()
    return tradeFrame and tradeFrame:IsShown() or false
end

local function ShownRefresh()
    if LCTrade.IsShown() then LCTrade.Refresh() end
end

-- The row is pooled. A repaint before the click can hand it another drop, so
-- the key is read once, when the menu opens.
-- MenuUtil.CreateContextMenu as in LootCouncilPanel.lua OpenRowMenu.
function Carry.Menu(widget)
    local key = widget and widget.carriedKey
    if type(key) ~= "string" or not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(widget, function(_, root)
        root:CreateButton(TradeText("LC_TRADE_SKIP"), function()
            Carry.Skip(key)
            ShownRefresh()
        end)
    end)
end

local function EnsureChrome(ui)
    if tradeFrame.title then
        tradeTitle = tradeFrame.title
        if tradeTitle.SetText then tradeTitle:SetText(TradeText("LC_TRADE_TITLE")) end
    else
        tradeTitle = tradeFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        tradeFrame.title = tradeTitle
        tradeTitle:SetText(TradeText("LC_TRADE_TITLE"))
        if ui and ui.RegisterLabel then ui:RegisterLabel(tradeTitle, "LC_TRADE_TITLE") end
    end
    if not tradeFrame.close and ui and ui.CreateHeaderIconButton then
        tradeFrame.close = ui:CreateHeaderIconButton(tradeFrame, "×", function()
            LCTrade.Hide()
        end)
    elseif tradeFrame.close then
        tradeFrame.close:SetScript("OnClick", function() LCTrade.Hide() end)
    end
    tradeFrame.closeBtn = tradeFrame.close
    if not tradeFrame.minBtn and ui and ui.CreateHeaderIconButton then
        tradeFrame.minBtn = ui:CreateHeaderIconButton(tradeFrame, "–", function()
            LCTrade.ToggleMin()
        end)
    end
    if not tradeFrame.countBadge then
        tradeFrame.countBadge = MakeBadge(tradeFrame)
        tradeFrame.progressBadge = tradeFrame.countBadge
    end
    if not tradeFrame.emptyLabel then
        local note = tradeFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        note._lcKind = "text"
        if note.SetJustifyH then note:SetJustifyH("CENTER") end
        if ui and ui.RegisterLabel then ui:RegisterLabel(note, "LC_TRADE_EMPTY") end
        note:SetText(TradeText("LC_TRADE_EMPTY"))
        note:Hide()
        tradeFrame.emptyLabel = note
    end
    if not tradeFrame.headerLine and ui and ui.CreateHeaderLine then
        ui:CreateHeaderLine(tradeFrame, -34)
    end
    if not scroll then
        scroll, scrollChild = MakeScroll(tradeFrame)
        scroll._lcKind = "scroll"
        tradeFrame.scroll = scroll
        tradeFrame.scrollChild = scrollChild
    end
end

local function WireFrame()
    tradeFrame:SetScript("OnHide", function()
        StopClock()
        CancelClose()
    end)
    tradeFrame:SetScript("OnShow", function()
        if tradeFrame:IsShown() then StartClock() end
    end)
    tradeFrame:SetScript("OnDragStart", function(self)
        self._lcDragged = true
        self:StartMoving()
        if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
    end)
    tradeFrame:SetScript("OnDragStop", function(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        self:StopMovingOrSizing()
        SavePos(self)
    end)
    tradeFrame:SetScript("OnMouseUp", function(self)
        if Minimized() and not self._lcDragged then LCTrade.ToggleMin() end
        self._lcDragged = false
    end)
    tradeFrame:SetMovable(true)
    tradeFrame:EnableMouse(true)
    tradeFrame:SetClampedToScreen(true)
    tradeFrame:RegisterForDrag("LeftButton")
    RememberEscape(tradeFrame)
end

local function HookLife()
    tradeFrame:HookScript("OnHide", function()
        StopClock()
        CancelClose()
    end)
    tradeFrame:HookScript("OnShow", function()
        if tradeFrame:IsShown() then StartClock() end
    end)
end

function Build()
    if tradeFrame then return end
    tradeFrame = CreateFrame("Frame", "KART_LCTrade", UIParent, "BackdropTemplate")
    tradeFrame:SetSize(460, 110)
    local ui = KART.UI
    local windows = KART.LCWindows
    if windows and windows.Dress then
        tradeFrame._lcMinKey = "lcTradeMin"
        tradeFrame._lcPosKey = "lcTradePos"
        tradeFrame._lcDefX = -658
        tradeFrame._lcDefY = -116
        tradeFrame._lcMinW13 = 260
        tradeFrame._lcMinW20 = 320
        tradeFrame._lcWidth = 460
        tradeFrame._lcDesign = true
        tradeFrame._lcRelayout = function() LCTrade.Layout(LCTrade.token or 0) end
        windows.Dress(tradeFrame, { titleKey = "LC_TRADE_TITLE" })
        HookLife()
        RememberEscape(tradeFrame)
    else
        if ui and ui.ApplyPopupArtwork then ui:ApplyPopupArtwork(tradeFrame) end
        if ui and ui.RegisterStrataFrame then ui:RegisterStrataFrame(tradeFrame) end
        if ui and ui.AddShowFade then ui:AddShowFade(tradeFrame, 0.15) end
        WireFrame()
    end
    EnsureChrome(ui)
    if tradeFrame.GetNumPoints and tradeFrame:GetNumPoints() > 0 then
        anchored = true
    else
        Anchor()
    end
    tradeFrame:Hide()
end

function Reveal()
    Build()
    if tradeFrame:GetNumPoints() == 0 then
        local windows = KART.LCWindows
        if tradeFrame._lcDressed and windows and windows.PlaceDefault then
            windows.PlaceDefault(tradeFrame)
        else
            Anchor()
        end
    end
    LCTrade.Refresh()
    tradeFrame:Show()
    StartClock()
end

function LCTrade.ToggleMin()
    if not KART_Settings then return end
    KART_Settings.lcTradeMin = not Minimized()
    if LCTrade.IsShown() then LCTrade.Refresh() end
end

function LCTrade.Hide()
    CancelClose()
    StopClock()
    if tradeFrame then tradeFrame:Hide() end
end

function LCTrade.Show()
    Build()
    local windows = KART.LCWindows
    if tradeFrame._lcDressed and windows and windows.PlaceDefault then
        windows.PlaceDefault(tradeFrame)
    end
    Reveal()
    if windows and windows.Layout then
        windows.Layout()
    else
        LCTrade.Layout(LCTrade.token or 0)
    end
end

function LCTrade.Consider()
    local state = State()
    if KART.LCTest and KART.LCTest.Quiet and KART.LCTest.Quiet() then return end
    NoteSession(state)
    if not TradeOn(state) or not LCTrade.IsShown() then return end
    -- The first award already opened the window. Later rows have to land
    -- in it. The close timer is the only other job here.
    LCTrade.Refresh()
    if LCTrade.OpenCount() > 0 then
        CancelClose()
        return
    end
    if HasHanded() and not closeTimer then ArmClose() end
end

-- The session the event landed on. A late event of an earlier session reads
-- that session, not the current one.
local function EventState(ev)
    local lc = KART.LC
    local id = type(ev) == "table" and ev.sessionId or nil
    if type(id) == "string" and id ~= "" and lc and lc.State then
        local own = lc.State(id)
        if type(own) == "table" then return own end
    end
    return State()
end

-- A correction names the new winner and leaves the holder on the award.
local function NamedHolder(ev)
    if type(ev.holderGUID) == "string" then return ev.holderGUID end
    local state = EventState(ev)
    local award = state and LCSession.Award(state, ev.dropKey)
    return award and award.holderGUID
end

local function Concerns(ev)
    local me = PlayerKey(UnitGUID("player"))
    if not me or type(ev) ~= "table" then return false end
    -- Only the holder's trade rows carry. A late event opens nobody as winner.
    local late = EventState(ev) ~= State()
    -- A reason-only correction names no winner, so it opens nobody.
    if ev.kind == "CL_GIVEN" or (ev.kind == "CL_CORRECTED" and PlayerKey(ev.winnerGUID)) then
        if NamedHolder(ev) == me then return true end
        return not late and ev.winnerGUID == me
    end
    if ev.kind == "CL_HELD" then
        if ev.playerGUID == me then return true end
        -- The give can arrive first. The holder then has nothing to show
        -- until the hold names someone else, and that hold has to open too.
        local state = EventState(ev)
        local award = state and LCSession.Award(state, ev.dropKey)
        return type(award) == "table" and award.holderGUID == me
    end
    return false
end

local function AwardOpens(ev)
    local me = PlayerKey(UnitGUID("player"))
    -- The owed row does not count. The new winner still opens, the same way
    -- a give opens the person it names, as long as that person is not the holder.
    -- Concerns already keeps a late event of an earlier session off this branch.
    if (ev.kind == "CL_GIVEN" or ev.kind == "CL_CORRECTED")
        and ev.winnerGUID == me and ev.winnerGUID ~= NamedHolder(ev) then
        return true
    end
    return LCTrade.OpenCount() > 0
end

-- Called when a CL_GIVEN, CL_HELD, or CL_CORRECTED for this client is applied.
-- A closed window stays closed for every other event.
function LCTrade.OnAward(ev)
    if not Concerns(ev) then return end
    local state = State()
    if KART.LCTest and KART.LCTest.Quiet and KART.LCTest.Quiet() then return end
    NoteSession(state)
    if not TradeOn(state) or not AwardOpens(ev) then return end
    CancelClose()
    if LCTrade.IsShown() then
        LCTrade.Refresh()
    else
        Reveal()
    end
end

-- TRADE_SHOW inserts only while the council switch is on, a real session is
-- up, and this character still holds something for the person on the other
-- side of the Blizzard trade window. Slots 1..6. The enchant slot stays.
local function BlizzardTradeOpen()
    return type(TradeFrame) == "table" and TradeFrame.IsShown and TradeFrame:IsShown()
end

local function SessionLive(state)
    return type(state) == "table" and type(state.sessionId) == "string"
        and state.sessionId ~= "" and state.test ~= true
end

-- TradeFrame.lua:72 appends " (*)" when the partner is on another realm.
local function StripStar(text)
    if type(text) ~= "string" then return nil end
    local stripped = text:gsub("%s*%(%*%)%s*$", "")
    if stripped == "" then return nil end
    return stripped
end

local function PartnerGUID()
    local key = PlayerKey(KAUtil.ReadableString(UnitGUID("npc")))
    if key then return key end
    local box = TradeFrameRecipientNameText
    local text = box and box.GetText and box:GetText()
    text = StripStar(KAUtil.ReadableString(text))
    if not text then return nil end
    local ident = KASC and KASC.Identity
    if not ident or not ident.ResolvePlayer then return nil end
    return PlayerKey(ident.ResolvePlayer(text))
end

local function OpenFor(state, partner)
    local rows = MyRows(state).trade
    local n = 0
    for i = 1, #rows do
        local row = rows[i]
        if row.winnerGUID == partner and not Handed(row) then n = n + 1 end
    end
    return n
end

-- FindBag can return a different copy than the drop link (no link, or
-- another bonus list). PlaceOne compares the slot to the link stored here,
-- so the link has to be the one just read from that bag slot.
local function ReadBagLink(bag, slot)
    -- A test copy is not a slot the client can pick up. PlaceOne still checks
    -- the container API, so PickupContainerItem never sees that row.
    local rows = TestRows()
    if rows then
        local row = bag == 0 and rows[slot]
        local shown = type(row) == "table" and row.link or nil
        shown = KAUtil.ReadableString(shown)
        if type(shown) ~= "string" or shown == "" then return nil end
        return shown
    end
    local linkOf = C_Container and C_Container.GetContainerItemLink
    if type(linkOf) ~= "function" then return nil end
    local ok, link = pcall(linkOf, bag, slot)
    if not ok then return nil end
    link = KAUtil.ReadableString(link)
    if type(link) ~= "string" or link == "" then return nil end
    return link
end

local function QueueFor(state, partner)
    local rows = MyRows(state).trade
    local classed = ClassifyTrade(state, rows)
    local queue = {}
    for i = 1, #rows do
        local row = rows[i]
        local info = classed[row.dropKey]
        if row.winnerGUID == partner and info and info.kind == "ready" then
            local drop = DropOf(state, row)
            local link = ReadBagLink(info.bag, info.slot)
            if not link and type(drop) == "table" then link = drop.link end
            queue[#queue + 1] = {
                dropKey = row.dropKey,
                bag = info.bag,
                slot = info.slot,
                link = link,
            }
        end
    end
    return queue
end

local function SlotFree(slot)
    if type(GetTradePlayerItemInfo) ~= "function" then return false end
    local ok, name = pcall(GetTradePlayerItemInfo, slot)
    if not ok then return false end
    return name == nil
end

local function FreeSlots()
    local out = {}
    for slot = 1, TRADE_SLOTS do
        if SlotFree(slot) then out[#out + 1] = slot end
    end
    return out
end

-- A chat line about one item. A plain find of "%s". "%%s" is two percent signs, so it never
-- matches the slot and the line stays silent. A key with no slot must not reach format.
local function NoteItem(key, link)
    local line = TradeText(key)
    if type(line) ~= "string" or not line:find("%s", 1, true) then return end
    print("|cff00ff00KART:|r " .. string.format(line, tostring(link)))
end

local function PlaceOne(item, tradeSlot)
    if type(item) ~= "table" or not SlotFree(tradeSlot) then return false end
    local pickup = C_Container and C_Container.PickupContainerItem
    local linkOf = C_Container and C_Container.GetContainerItemLink
    if type(pickup) ~= "function" or type(ClickTradeButton) ~= "function" then return false end
    if type(linkOf) ~= "function" or not KAUtil.SameItem(linkOf(item.bag, item.slot), item.link) then
        return false
    end
    if type(CursorHasItem) == "function" and CursorHasItem() then return false end
    cursorOwned = true
    local okPick = pcall(pickup, item.bag, item.slot)
    local held = type(CursorHasItem) ~= "function" or CursorHasItem()
    if not okPick or not held then
        cursorOwned = false
        return false
    end
    -- The click is not the handoff. The slot event is. Clearing the cursor
    -- here pulls the item back when the server has not confirmed yet.
    if activeTrade then activeTrade.pending[tradeSlot] = item end
    local okClick = pcall(ClickTradeButton, tradeSlot)
    cursorOwned = false
    -- A click that threw leaves what KART picked up on the cursor.
    if not okClick and type(ClearCursor) == "function" then pcall(ClearCursor) end
    return okClick
end

-- The cursor is busy while the player carries something, or while the game has not let
-- go of the item before this one. Then the item waits a moment.
local function StepInsert(tok, item, slot, try)
    if tok ~= tradeToken or not activeTrade then return end
    if not BlizzardTradeOpen() or InCombat() then return end
    if PlaceOne(item, slot) then return end
    if try == INSERT_TRIES then
        -- Locked in the bag with an empty cursor: the player put it into the trade himself.
        local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
        if info and info.isLocked and not CursorHasItem() then return end
        NoteItem("LC_TRADE_NOT_PLACED", item.link)
        return
    end
    stagger[#stagger + 1] = C_Timer.NewTimer(INSERT_PAUSE, function()
        StepInsert(tok, item, slot, try + 1)
    end)
end

local function BeginInsert(partner, queue, slots, n)
    tradeToken = tradeToken + 1
    local tok = tradeToken
    activeTrade = { partner = partner, placed = {}, pending = {} }
    ClearStagger()
    for i = 1, n do
        local item, slot, delay = queue[i], slots[i], 0.05 + 0.1 * (i - 1)
        stagger[i] = C_Timer.NewTimer(delay, function()
            StepInsert(tok, item, slot, 1)
        end)
    end
end

local function OnTradeShow()
    ClearSnap()
    slotsLive = true
    if not FlagOn() then return end
    local state = State()
    NoteSession(state)
    -- A carried row needs no live session, only that no test is running.
    if not SessionLive(state) and (TestSession(state) or #carry == 0) then return end
    local partner = PartnerGUID()
    if partner then snapPartner = partner end
    if InCombat() then return end
    if not partner or OpenFor(state, partner) == 0 then return end
    local queue, slots = QueueFor(state, partner), FreeSlots()
    local n = #queue
    if #slots < n then n = #slots end
    if n == 0 then
        ShownRefresh()
        return
    end
    BeginInsert(partner, queue, slots, n)
end

-- GetTradePlayerItemLink is Wiki.lua:6808. A secret link is not stored.
-- pcall keeps a tainted read from escaping. Only the string is kept.
local function ReadSlotLink(slot)
    if type(GetTradePlayerItemLink) ~= "function" then return nil end
    local ok, link = pcall(GetTradePlayerItemLink, slot)
    if not ok then return nil end
    link = KAUtil.ReadableString(link)
    if type(link) ~= "string" or link == "" then return nil end
    return link
end

local function RememberSlots()
    for slot = 1, TRADE_SLOTS do
        slotSnap[slot] = ReadSlotLink(slot)
    end
    local partner = PartnerGUID()
    if partner then snapPartner = partner end
end

local function LinksFrom(source)
    local links = {}
    if type(source) ~= "table" then return links end
    for slot = 1, TRADE_SLOTS do
        if type(source[slot]) == "string" then links[#links + 1] = source[slot] end
    end
    return links
end

local function LockAccept()
    acceptSnap = {}
    for slot = 1, TRADE_SLOTS do
        acceptSnap[slot] = slotSnap[slot]
    end
    acceptPartner = snapPartner
    acceptLocked = true
end

-- TRADE_ACCEPT_UPDATE is playerAccepted, targetAccepted (Event.lua:1448).
-- A secret flag is not compared. Only a readable true or 1 counts.
local function Accepted(value)
    if KAUtil.IsSecret(value) then return false end
    return value == true or value == 1
end

local function ConfirmPending(slot)
    if not activeTrade or type(activeTrade.pending) ~= "table" then return end
    local item = activeTrade.pending[slot]
    if type(item) ~= "table" then return end
    if not KAUtil.SameItem(slotSnap[slot], item.link) then return end
    activeTrade.placed[item.dropKey] = true
    activeTrade.pending[slot] = nil
    ShownRefresh()
end

local function OnClosed()
    slotsLive = false
    AbortInsert()
    HoldSnap()
    ForgetSpots()
    ShownRefresh()
end

local function OnAbort()
    slotsLive = false
    ClearSnap()
    CancelClose()
    AbortInsert()
    ShownRefresh()
end

local function OnCombat()
    AbortInsert()
    ShownRefresh()
end

local function DropLink(state, row)
    local drop = DropOf(state, row)
    if type(drop) ~= "table" then return nil end
    return drop.link
end

-- FindBag may have put another variant into the trade, by the same rule: never one
-- that is the exact copy of another drop.
local function OtherVariant(state, row, link)
    local drop = DropOf(state, row)
    if type(drop) ~= "table" or drop.itemID ~= LinkID(link) then return false end
    for _, known in pairs(KnownDrops(state)) do
        if KAUtil.SameItem(link, known.link) then return false end
    end
    return true
end

-- The row a traded link belongs to. The partner's own row comes first. No partner
-- and two winners for one link is not a guess, and one winner without a partner is
-- taken for the receiver.
local function ClaimRow(state, rows, link, claimed, partner, noted, other)
    local matches = {}
    for i = 1, #rows do
        local row = rows[i]
        if not Handed(row) and not claimed[row.dropKey] then
            local fits
            if other then
                fits = partner and OtherVariant(state, row, link)
            else
                fits = KAUtil.SameItem(link, DropLink(state, row))
            end
            if fits then matches[#matches + 1] = row end
        end
    end
    if #matches == 0 then return nil end
    if not partner then
        local winner
        for i = 1, #matches do
            local guid = matches[i].winnerGUID
            if winner and guid ~= winner then
                if not noted[link] then
                    noted[link] = true
                    NoteItem("LC_TRADE_AMBIGUOUS", link)
                end
                return nil
            end
            if guid then winner = guid end
        end
        return matches[1]
    end
    local best
    for i = 1, #matches do
        local row = matches[i]
        if not best or (row.winnerGUID == partner and best.winnerGUID ~= partner) then
            best = row
        end
    end
    return best
end

local function FinishTrade()
    local source = slotSnap
    if acceptLocked then
        source = acceptSnap
    elseif #LinksFrom(slotSnap) == 0 and slotsLive then
        RememberSlots()
        source = slotSnap
    end
    local state = State()
    local rows = MyRows(state).trade
    local links = LinksFrom(source)
    local partner = acceptLocked and acceptPartner or snapPartner
    local claimed, noted = {}, {}
    local marked = 0
    -- Exact copies first, the same order as in the bags.
    for pass = 1, 2 do
        for i = 1, #links do
            local row = links[i] and ClaimRow(state, rows, links[i], claimed, partner, noted, pass == 2)
            if row then
                links[i] = false
                claimed[row.dropKey] = true
                RememberHanded(row.dropKey, partner or row.winnerGUID)
                marked = marked + 1
            end
        end
    end
    slotsLive = false
    ClearSnap()
    activeTrade = nil
    tradeToken = tradeToken + 1
    ClearStagger()
    ShownRefresh()
    if marked > 0 and LCTrade.OpenCount() == 0 then ArmClose() end
end

-- A secret message throws on ==. ReadableString returns nil for one.
-- LE_GAME_ERR_TRADE_COMPLETE is nil on a client that does not define it.
local function TradeComplete(errorType, message)
    local typeSecret = KAUtil.IsSecret(errorType)
    if not typeSecret and LE_GAME_ERR_TRADE_COMPLETE ~= nil
        and errorType == LE_GAME_ERR_TRADE_COMPLETE then
        return true
    end
    local msg = KAUtil.ReadableString(message)
    if type(ERR_TRADE_COMPLETE) == "string" and msg == ERR_TRADE_COMPLETE then
        return true
    end
    if typeSecret then return false end
    return KAUtil.ReadableString(errorType) == "ERR_TRADE_COMPLETE"
end

local function OnInfo(errorType, message)
    if TradeComplete(errorType, message) then FinishTrade() end
end

-- TRADE_REQUEST_CANCEL belongs to the request popup (FrameXML UIParent.lua:1651),
-- not to an open trade. It is registered and ignored.
local function OnTradeEvent(_, event, a, b)
    if event == "TRADE_SHOW" then
        OnTradeShow()
    elseif event == "TRADE_CLOSED" then
        OnClosed()
    elseif event == "PLAYER_REGEN_DISABLED" then
        OnCombat()
    elseif event == "TRADE_PLAYER_ITEM_CHANGED" then
        -- Completion empties the slots after both sides have accepted.
        -- That emptying is not a new offer, so the accept snapshot stays.
        if not acceptLocked then RememberSlots() end
        if type(a) == "number" then ConfirmPending(a) end
    elseif event == "TRADE_ACCEPT_UPDATE" then
        if KAUtil.IsSecret(a) or KAUtil.IsSecret(b) then return end
        if Accepted(a) and Accepted(b) then
            if not acceptLocked then
                RememberSlots()
                LockAccept()
            end
        else
            -- A slot change clears both accept flags before the next offer.
            DropAccept()
            RememberSlots()
        end
    elseif event == "UI_INFO_MESSAGE" then
        OnInfo(a, b)
    elseif event == "BAG_UPDATE_DELAYED" then
        ForgetSpots()
        if LCTrade.IsShown() then LCTrade.Refresh() end
    end
end

local function Bind()
    local on = FlagOn()
    if on == listening then return end
    listening = on
    if not on then
        OnAbort()
        if listenFrame then
            for i = 1, #TRADE_EVENTS do listenFrame:UnregisterEvent(TRADE_EVENTS[i]) end
        end
        return
    end
    if not listenFrame then
        listenFrame = CreateFrame("Frame")
        listenFrame:SetScript("OnEvent", OnTradeEvent)
    end
    for i = 1, #TRADE_EVENTS do listenFrame:RegisterEvent(TRADE_EVENTS[i]) end
end

function LCTrade.Bind()
    Bind()
end

function LCTrade.OnBound()
    Bind()
end

-- LCWindows.Listen is the visible registration. Consider only refreshes a
-- window that is already open. OnAward is what opens one. ApplyOrdered
-- calls it for an accepted CL_GIVEN, CL_HELD, or CL_CORRECTED. Registering
-- here and also wrapping the dispatcher would run Consider twice.
local windows = KART.LCWindows
if windows and windows.Listen then
    windows.Listen("trade", {
        OnOpen = LCTrade.Consider,
        RefreshShown = LCTrade.Consider,
    })
end
