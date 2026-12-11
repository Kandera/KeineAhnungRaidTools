local addonName, KART = ...
local KASC = LibStub("KASC-1.0")

-- Replies for OIL, ILVL, ENCH, GEAR, HS, REQ_HS, CONS, REQ_CONS, DUR, and REQ_DUR.
-- Registered here at file load, not when the buff-check window opens. This file
-- stays loaded without BuffCheckerWindow.lua; otherwise the check is deaf for the raid.
-- ENCH only fills KART.EnchantScan for the /kart ench tally.

-- =====================================================================
--  Addon-message receivers -- the OIL/ILVL/GEAR/ENCH replies to KASC's REQ_* responders
-- =====================================================================

-- Whether s is a well-formed missing-slot list as KAGS.CountMissingGear produces them: "0", or one
-- or more comma-separated entries, each an inventory slot number optionally suffixed with "w" for
-- "wrong enchant". Used to reject a malformed GEAR reply before it reaches the cache (see the GEAR
-- handler below). Entries are validated one at a time because Lua patterns can't quantify a group,
-- so a single anchored "^%d+w?(,%d+w?)*$" would silently match nothing at all.
local function IsSlotList(s)
    if s == "" then return false end
    if s:find(",,") or s:find("^,") or s:find(",$") then return false end -- no empty entries
    for entry in s:gmatch("[^,]+") do
        if not entry:match("^%d+w?$") then return false end
    end
    return true
end

-- One hand of an OIL payload: an enchantID, "0" for a weapon carrying nothing, or "n" for a hand that
-- takes no oil at all (see the REQ_OIL responder). Returns nil for anything else, so a malformed or
-- hostile reply is dropped instead of reaching the cache.
local function ParseOilField(s)
    if not s then return nil end
    if s == "n" then return "n" end
    if s:match("^%d+$") then return tonumber(s) end
    return nil
end

KASC:RegisterMessage("OIL", { payload = true, group = true }, function(payload, ctx)
    local mhStr, ohStr = payload:match("^([^:]+):([^:]+)$")
    local mh, oh = ParseOilField(mhStr), ParseOilField(ohStr)
    if mh and oh then
        KART.OilCache = KART.OilCache or {}
        KART.OilCache[ctx.shortName] = { mh = mh, oh = oh }
        if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then KART.UpdateBuffCheckThrottled() end
    end
end)

KASC:RegisterMessage("ILVL", { payload = true, group = true }, function(payload, ctx)
    local ilvl = tonumber(payload)
    if ilvl then
        KART.ILvlCache = KART.ILvlCache or {}
        KART.ILvlCache[ctx.shortName] = ilvl
        if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then KART.UpdateBuffCheckThrottled() end
    end
end)

KASC:RegisterMessage("ENCH", { payload = true, group = true }, function(payload, ctx)
    -- Reply to REQ_ENCH: "slot=id" pairs, plus "oil=id" for the temporary weapon enchant. Purely
    -- a maintenance tally (KART.PrintEnchantScan) — nothing renders it, so the only rule is that
    -- one malformed entry drops the whole message rather than poisoning the counts.
    local ids = {}
    for entry in payload:gmatch("[^,]+") do
        local k, v = entry:match("^(%w+)=(%d+)$")
        if not k then return end
        if k == "oil" then
            ids.oil = v
        elseif k:match("^%d+$") then
            ids[tonumber(k)] = v
        else
            return
        end
    end
    KART.EnchantScan = KART.EnchantScan or {}
    KART.EnchantScan[ctx.shortName] = ids
end)

KASC:RegisterMessage("GEAR", { payload = true, group = true }, function(payload, ctx)
    local e, g = payload:match("^([^:]+):([^:]+)")
    -- Validate the shape before caching. Both fields are slot lists — "0" for "nothing missing",
    -- otherwise comma-separated inventory slot NUMBERS, optionally "w"-suffixed for a wrong
    -- enchant (see KAGS.CountMissingGear) — but the
    -- captures above accept any colon-free text. BuffChecker renders an unrecognized slot through
    -- string.format(BC_SLOT_FALLBACK, s), whose "%d" throws a Lua error on non-numeric input, so a
    -- broken or hostile client could make the Advanced-view tooltip error on every hover. Rejecting
    -- the whole message is also what keeps a bogus "-5 missing" count out of the cache.
    if e and g and IsSlotList(e) and IsSlotList(g) then
        KART.GearCache = KART.GearCache or {}
        KART.GearCache[ctx.shortName] = { enchants = e, gems = g }
        if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then KART.UpdateBuffCheckThrottled() end
    end
end)

-- Healthstone is a bag item. Peers answer HS:1 / HS:0; anything else is dropped.
KASC:RegisterMessage("HS", { payload = true, group = true }, function(payload, ctx)
    if payload ~= "0" and payload ~= "1" then return end
    KART.HSCache = KART.HSCache or {}
    KART.HSCache[ctx.shortName] = payload == "1"
    if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then KART.UpdateBuffCheckThrottled() end
end)

local lastHsAnswer = -5
KASC:RegisterMessage("REQ_HS", { group = true }, function()
    local now = GetTime()
    if now - lastHsAnswer < 5 then return end
    lastHsAnswer = now
    if not IsInGroup() then return end
    local n = KART.CountOwnHealthstones and KART.CountOwnHealthstones() or 0
    KASC:Send("HS:" .. ((n > 0) and "1" or "0"))
end)

-- Fleeting pot/flask bag counts. Peers answer CONS:pots:flasks; anything else is dropped.
KASC:RegisterMessage("CONS", { payload = true, group = true }, function(payload, ctx)
    local pots, flasks = KART.ParseConsPayload(payload)
    if pots == nil then return end
    KART.ConsCache = KART.ConsCache or {}
    KART.ConsCache[ctx.shortName] = { pots = pots, flasks = flasks }
    if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then KART.UpdateBuffCheckThrottled() end
end)

-- Whole percent, 0 to 100. The worst equipped slot. LibDurability stays the fallback.
KASC:RegisterMessage("DUR", { payload = true, group = true }, function(payload, ctx)
    if type(payload) ~= "string" or not payload:match("^%d+$") then return end
    local pct = tonumber(payload)
    if pct == nil or pct > 100 then return end
    KART.StoreDurability(ctx.shortName, pct, true)
end)

local lastDurAnswer = -5
KASC:RegisterMessage("REQ_DUR", { group = true }, function()
    local now = GetTime()
    if now - lastDurAnswer < 5 then return end
    lastDurAnswer = now
    if not IsInGroup() then return end
    local pct = KART.NoteOwnDurability()
    if pct == nil then return end
    KASC:Send("DUR:" .. pct)
end)

local lastConsAnswer = -5
KASC:RegisterMessage("REQ_CONS", { group = true }, function()
    local now = GetTime()
    if now - lastConsAnswer < 5 then return end
    lastConsAnswer = now
    if not IsInGroup() then return end
    local pots, flasks = KART.OwnFleetingCounts()
    KASC:Send("CONS:" .. pots .. ":" .. flasks)
end)
