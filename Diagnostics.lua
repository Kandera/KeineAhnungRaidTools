local addonName, KART = ...
local KAGS = LibStub("KAGS-1.0")
local KASC = LibStub("KASC-1.0")
local KAUtil = LibStub("KAUtil-1.0")

-- Maintenance output for /kart ptr and /kart ench. Nothing here runs unless someone types it.

-- =====================================================================
--  /kart ptr -- what the client underneath actually does
-- =====================================================================
-- A maintenance tool in the same spirit as /kart ench: it prints facts about the CLIENT, so a new
-- game version is answered with measurements instead of with reading patch notes and guessing.
--
-- It exists because the alternative was four hand-typed /run probes per question, each of which has
-- to fit in 255 characters, on a PTR where the tester is solo and every round trip costs an evening.
-- Everything it asks is in docs/BACKLOG-12.1.md; the answers decide P1, P2 and P3, and narrow P4.
--
-- Every single read is pcall'd, including the ones that "cannot fail". That is the entire point: on a
-- client that returns secret values, the failure mode being measured IS an error, and a probe that
-- dies while asking answers nothing.
--
-- Deliberately not localized and not in /kart help: it is for whoever is porting the addon to a new
-- client, and it will be read next to the backlog file, in English.
local function probe(label, fn, ...)
    local ok, a, b = pcall(fn, ...)
    if not ok then return label .. " = ERROR (" .. tostring(a) .. ")" end
    if b ~= nil then return label .. " = " .. type(a) .. " " .. tostring(a) .. " / " .. tostring(b) end
    return label .. " = " .. type(a) .. " " .. tostring(a)
end

-- Whether a value can be USED, which is a different question from whether it can be read. A secret
-- reads back fine and raises on comparison, so this is the check that actually finds one.
local function comparable(value)
    local ok = pcall(function() return value == value end)
    return ok and "usable" or "SECRET (raises when compared)"
end

function KART.PrintClientProbe()
    print("|cff00ff00KART " .. (KART.Version or "?") .. "|r client probe -- see docs/BACKLOG-12.1.md")
    print("  interface = " .. tostring(select(4, GetBuildInfo())) .. "  build = " .. tostring((GetBuildInfo())))

    -- P1: the raidlead bar's secure buttons do nothing unless this is 1.
    print("  " .. probe("P1 ActionButtonUseKeyDown", C_CVar.GetCVar, "ActionButtonUseKeyDown"))

    -- P2: the whole oil column reads this one API.
    print("  P2 GetWeaponEnchantInfo = " .. type(GetWeaponEnchantInfo))
    if type(GetWeaponEnchantInfo) == "function" then
        print("  " .. probe("P2 -> mainhand", GetWeaponEnchantInfo))
    end

    -- P3: the buff checker walks auras by index and reads their fields.
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", 1, "HELPFUL")
    if not ok then
        print("  P3 GetAuraDataByIndex = ERROR (" .. tostring(aura) .. ")")
    elseif aura == nil then
        print("  P3 GetAuraDataByIndex = nil -- put any buff on yourself and run this again")
    else
        print("  P3 aura.name = " .. comparable(aura.name) .. "  aura.spellId = " .. comparable(aura.spellId))
    end

    -- P3 and P4 both come down to reading ANOTHER unit, and the player's own identity is never
    -- secret -- so the two lines above answer the easy half of P3 and the loop below is where both
    -- are actually decided. A solo login reaches neither, which the probe says rather than leaving
    -- the reader to notice the silence.
    --
    -- The other person needs nothing: no addon, no version, no settings. This client is the one
    -- asking, they are only the unit being asked about.
    print("  " .. probe("P4 UnitIsGroupLeader(player)", UnitIsGroupLeader, "player"))
    local checked = 0
    for unit in KAUtil.EachGroupUnit() do
        if not UnitIsUnit(unit, "player") and checked < 3 then
            checked = checked + 1
            local okL, leads = pcall(UnitIsGroupLeader, unit)
            local okC, class = pcall(UnitClass, unit)
            print("  P4 " .. unit .. " leader = " .. (okL and comparable(leads) or "ERROR")
                .. "  class = " .. (okC and comparable(class) or "ERROR"))

            -- P3's real question. The buff checker walks every group member's auras and compares
            -- their fields, so THIS is the read that decides whether that module works on 12.1 --
            -- and it is the one a solo login cannot make.
            local okA, other = pcall(C_UnitAuras.GetAuraDataByIndex, unit, 1, "HELPFUL")
            if not okA then
                print("  P3 " .. unit .. " aura = ERROR (" .. tostring(other) .. ")")
            elseif other == nil then
                print("  P3 " .. unit .. " aura = nil -- ask them to eat something and run this again")
            else
                print("  P3 " .. unit .. " aura.name = " .. comparable(other.name)
                    .. "  aura.spellId = " .. comparable(other.spellId))
            end
        end
    end
    if checked == 0 then
        print("  P3/P4 no other group member to ask -- both open questions are about ANOTHER unit,")
        print("        so a solo login cannot answer either. Two people on 12.1 is enough.")
    end
end

-- The enchant's display NAME for `slot`, read off the item tooltip's "Enchanted: X" line.
--
-- This is the piece that makes the whole exercise verifiable. The item link carries only the numeric
-- id, and a bare number can't be checked against anything — which is how a table of invented ids got
-- shipped in the first place. The name can: it maps straight onto a published list of the tier's
-- enchants, so an id is only ever accepted once its name has been confirmed as one of them.
local function EnchantNameForSlot(slot)
    if not ENCHANTED_TOOLTIP then return nil end ---@diagnostic disable-line: undefined-global
    -- ENCHANTED_TOOLTIP is Blizzard's own localized "Enchanted: %s" template. Escaping it and then
    -- turning its %s into a capture keeps this working on a German client ("Verzaubert: %s") without
    -- hardcoding either language.
    local pattern = "^" .. ENCHANTED_TOOLTIP ---@diagnostic disable-line: undefined-global
        :gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
        :gsub("%%%%s", "(.+)")
    KART_GearScanTooltip:ClearLines()
    KART_GearScanTooltip:SetInventoryItem("player", slot)
    for i = 1, KART_GearScanTooltip:NumLines() do
        local fs = _G["KART_GearScanTooltipTextLeft" .. i]
        local text = fs and fs:GetText()
        local name = text and text:match(pattern)
        if name then return name end
    end
    return nil
end

function KART.PrintEnchantDump()
    print("|cff00ff00KART|r " .. KART.L.ENCH_DUMP_PERMANENT)
    for _, slot in ipairs(KAGS.ENCHANTABLE_SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        if not link then
            print(string.format("  slot %d: -", slot))
        else
            local enchant = link:match("item:%d+:(%d*):")
            local _, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
            print(string.format("  slot %d: enchant=%s  [%s]  equipLoc=%s  %s",
                slot,
                (enchant and enchant ~= "" and enchant ~= "0") and enchant or "NONE",
                EnchantNameForSlot(slot) or "?",
                tostring(equipLoc),
                C_Item.GetItemInfo(link) or "?"))
        end
    end

    local hasMH, mhExp, _, mhID, hasOH, ohExp, _, ohID = KAUtil.WeaponEnchantInfo()
    print("|cff00ff00KART|r " .. KART.L.ENCH_DUMP_TEMPORARY)
    print(string.format("  main hand: has=%s id=%s ms_left=%s needsOil=%s",
        tostring(hasMH), tostring(mhID), tostring(mhExp), tostring(KAGS.SlotNeedsOil(16))))
    print(string.format("  off hand:  has=%s id=%s ms_left=%s needsOil=%s",
        tostring(hasOH), tostring(ohID), tostring(ohExp), tostring(KAGS.SlotNeedsOil(17))))
end

-- Answers to a raid scan, keyed by short name so a repeated reply replaces rather than double-counts.
KART.EnchantScan = KART.EnchantScan or {}

-- Asks every KART user in the group for their enchant ids and prints the tally a few seconds later.
--
-- READ THIS BEFORE USING THE OUTPUT: the tally shows what the raid WEARS, which is not the same as
-- what is CORRECT. Pasting it into GOOD_ENCHANTS (Libs/KAGS-1.0/KAGS-1.0.lua) would bless whatever
-- outdated enchant someone happens to have — the list would then approve exactly the case the
-- check is meant to catch. There is no in-game API that ranks an enchantID, so correctness can
-- only come from outside the game.
--
-- What it is actually good for is spotting outliers by eye: when eighteen people share an id on a
-- slot and one person has a different one, that one is worth a look. A human reads that; the code
-- must not.
function KART.StartEnchantScan()
    if not IsInGroup() then
        print("|cffff0000KART:|r " .. KART.L.ENCH_SCAN_NOT_IN_GROUP)
        return
    end
    wipe(KART.EnchantScan)
    -- Our own answer: KASC drops our own message when it comes back (see Dispatch).
    KART.EnchantScan[UnitName("player") or "?"] = KAGS.GetOwnEnchantIDs()
    KASC:Send("REQ_ENCH")
    print("|cff00ff00KART:|r " .. KART.L.ENCH_SCAN_START)
    C_Timer.After(5, KART.PrintEnchantScan)
end

function KART.PrintEnchantScan()
    local perSlot, responders = {}, 0
    for _, ids in pairs(KART.EnchantScan) do
        responders = responders + 1
        for slot, id in pairs(ids) do
            perSlot[slot] = perSlot[slot] or {}
            perSlot[slot][id] = (perSlot[slot][id] or 0) + 1
        end
    end

    print("|cff00ff00KART|r " .. string.format(KART.L.ENCH_SCAN_RESULT, responders))
    local order = {}
    for _, s in ipairs(KAGS.ENCHANTABLE_SLOTS) do order[#order + 1] = s end
    order[#order + 1] = "oil"
    for _, slot in ipairs(order) do
        local counts = perSlot[slot]
        if counts then
            local list = {}
            for id, n in pairs(counts) do list[#list + 1] = { id = id, n = n } end
            -- Most-used first, so the common enchants read as the accepted set and any one-off
            -- (the likely outdated one) sits at the end.
            table.sort(list, function(a, b)
                if a.n ~= b.n then return a.n > b.n end
                return a.id < b.id
            end)
            local parts = {}
            for _, e in ipairs(list) do parts[#parts + 1] = e.id .. " (x" .. e.n .. ")" end
            print(string.format("  %s: %s", tostring(slot), table.concat(parts, ", ")))
        end
    end
end
