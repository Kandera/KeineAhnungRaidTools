local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")
local KAGS = LibStub("KAGS-1.0")
local KASC = LibStub("KASC-1.0")
local L = KART.L

-- Buff data, bag counts, and the roster scan. No frames.
-- The window is BuffCheckerWindow.lua. The KASC receivers are BuffCheckerComms.lua
-- and register at file load, whether or not this player's window is enabled.

KART.DurabilityCache = {} -- percent, short name. Missing still paints as 100.
-- Names whose percent came from a KART DUR reply. LibDurability must not overwrite those.
KART.DurabilityFromKart = {}

-- Zentrale Buff-Konfiguration für einfachere Wartung.
-- Reviewed 2026-07 (see docs/REVIEW-DECISIONS.md): name fallbacks kept on purpose —
-- flask (no Phiole branch, past Dragonflight; season spell ids are primary) and the bronze
-- fallback ("Bronze"). Do not re-flag these. Vantus matches on spellID with a name fallback
-- for future rune versions. Oil is matched by enchantID only — it has no name detection at all
-- any more, deliberately (see FillPlayerBuffStates in KART.ScanBuffRoster).
KART.BuffData = {
    { id = "int",    labelKey = "BC_LABEL_INT",    col = 2, icon = 135932,  class = "MAGE",    spells = {1459, 264760}, report = "buff", reportLabelKey = "BC_REPORT_INT" },
    { id = "sta",    labelKey = "BC_LABEL_STA",    col = 3, icon = 135987,  class = "PRIEST",  spells = {21562}, report = "buff", reportLabelKey = "BC_REPORT_STA" },
    { id = "motw",   labelKey = "BC_LABEL_MOTW",   col = 4, icon = 136078,  class = "DRUID",   spells = {1126, 384461}, report = "buff", reportLabelKey = "BC_REPORT_MOTW" },
    { id = "shout",  labelKey = "BC_LABEL_SHOUT",  col = 5, icon = 132333,  class = "WARRIOR", spells = {6673}, report = "buff", reportLabelKey = "BC_REPORT_SHOUT" },
    { id = "bronze", labelKey = "BC_LABEL_BRONZE", col = 6, icon = 4622448, class = "EVOKER",  spells = {364343, 381732}, nameMatch = "Bronze", report = "buff", reportLabelKey = "BC_REPORT_BRONZE" },
    { id = "sky",    labelKey = "BC_LABEL_SKY",    col = 7, icon = 4630367, class = "SHAMAN",  spells = {462854}, nameMatch = {"Skyfury", "Himmelszorn"}, report = "buff", reportLabelKey = "BC_REPORT_SKY" },
    { id = "food",   labelKey = "BC_LABEL_FOOD",   col = 8, icon = 134062,  spells = {1232585, 1233713}, isFood = true, report = "item", reportLabelKey = "BC_REPORT_FOOD", whisper = true },
    { id = "flask",  labelKey = "BC_LABEL_FLASK",  col = 9, icon = 7548903, isFlask = true,
      -- Midnight flask buffs. Same four types Northern Sky's ready-check box uses on this
      -- client (crit/mastery/haste/vers); fleeting and personal share the buff. Name
      -- fallback (Fläschchen/Phial/Flask) stays for an id that is not in the list yet.
      spells = {1235111, 1235108, 1235110, 1235057},
      report = "item", reportLabelKey = "BC_REPORT_FLASK", whisper = true },
    { id = "vantus", labelKey = "BC_LABEL_VANTUS", col = 10, icon = 5976918, spells = {1277389, 1303164}, nameMatch = "Vantus" },
    -- Column only: rune is not always a raid duty, so it is neither reported nor whispered.
    { id = "rune",   labelKey = "BC_LABEL_RUNE",   col = 11, icon = 4549099, spells = {453112, 1264426}, isRune = true },
    -- Item/aura IDs are the swap point after a live raid measurement. Healthstone is a bag
    -- item, not an aura: 5512 is the stone, 224464 the demonic one Northern Sky also counts.
    -- Soulstone is aura 20707 on the target, not warlock passive 231811.
    { id = "hs",     labelKey = "BC_LABEL_HS",     col = 12, icon = 538745,  isHealthstone = true, items = {5512, 224464}, class = "WARLOCK" },
    { id = "ss",     labelKey = "BC_LABEL_SS",     col = 13, icon = 136210,  spells = {20707}, class = "WARLOCK" },
    { id = "repair", labelKey = "BC_LABEL_REPAIR", col = 14, isRepair = true },
    -- All three lists hold enchantIDs, not spell ids: the weapon slot is read from
    -- GetWeaponEnchantInfo. Every id was taken from the game's own SpellItemEnchantment table
    -- (wago.tools DB2 export) and 8052 is confirmed against a live client. Temporary weapon enchants
    -- carry a Duration there, which is how each was classified.
    --   bestSpells  = top craft quality (Tier2) weapon consumables: the three enchanting oils plus
    --                 the three blacksmithing stones. All 7200s duration.
    --   offRankSpells = the SAME six at Tier1. Reported as the wrong rank, per the maintainer's rule
    --                 that only the best quality counts. The tiers have no fixed offset — Sharpened
    --                 is 7906/7905 but Weighted is 7907/7908 — so both were looked up, not derived.
    --   neutralSpells = shaman weapon imbues, which occupy this very slot and make an oil impossible.
    --                 Nothing to fix, so they must not be reported. Rogue poisons and the paladin's
    --                 Sacred Weapon are NOT here on purpose: neither is a weapon enchant any more,
    --                 they are player auras, so they never reach this check.
    -- bestSpells VERIFIED 2026-07-25 — all three of Midnight's weapon oils, each read off its own
    -- Wowhead spell page ("Enchant Item - Temporary: <name> (<id>)") and cross-checked against a live
    -- client, which reported 8052 while the player was using Thalassian Phoenix Oil:
    --   8052 Thalassian Phoenix Oil | 8054 Oil of Dawn | 8056 Smuggler's Enchanted Edge
    -- Temporary enchants carry their id on the spell itself, which is why these could be resolved at
    -- all — the permanent armour enchants can NOT (see GOOD_ENCHANTS in Libs/KAGS-1.0/KAGS-1.0.lua).
    --
    -- The commit that replaced the original {8052} claimed "8052/8051 are stale, both are ring
    -- enchantIDs in Midnight". That was false, and it is what broke oil detection: 8052 is the oil,
    -- 7997 is the ring enchant. 8052 had been right all along. Verify before deleting an id.
    --
    -- There is no neutralSpells list any more. It held guessed ids for the class mechanics that
    -- share the weapon slot (shaman imbues, rogue poisons, paladin armaments — the values were
    -- 8012, 8015, 8018, 8201, 8205, 8209, 7150, 7155, none of them verified) and existed only to
    -- keep those from being reported as a wrong-rank oil. rate() no longer reports ANY unrecognised
    -- enchant, so the list had stopped affecting the outcome. Reviving off-rank detection means
    -- verifying those ids first — the old numbers are recorded here purely as a starting point, not
    -- as fact.
    { id = "oil",    labelKey = "BC_LABEL_OIL",    col = 3, icon = 7548987, isOil = true,
      -- Tier2: Thalassian Phoenix Oil, Oil of Dawn, Smuggler's Enchanted Edge,
      --        Sharpened, Weighted, Razor Sharp
      bestSpells    = {8052, 8054, 8056, 7905, 7908, 7910},
      -- The same six at Tier1.
      offRankSpells = {8051, 8053, 8055, 7906, 7907, 7909},
      -- Flametongue and Windfury, both their old and current table entries.
      neutralSpells = {5400, 5401, 5872, 5875}, page = "advanced" },
    { id = "enchants",labelKey= "BC_LABEL_ENCHANTS",col= 4, isGearCheck = "enchants", page = "advanced" },
    { id = "gems",   labelKey = "BC_LABEL_GEMS",   col = 5, isGearCheck = "gems", page = "advanced" },
    { id = "addonRC",   labelKey = "BC_LABEL_RC",   col = 6, isAddonCheck = "RCLootCouncil",        page = "advanced" },
    { id = "addonNSRT", labelKey = "BC_LABEL_NSRT", col = 7, isAddonCheck = "NorthernSkyRaidTools", page = "advanced" },
    { id = "addonWU",   labelKey = "BC_LABEL_WU",   col = 8, isAddonCheck = "wowutils",             page = "advanced" }
}
-- ForeverBuffs.lua loads on both clients, so the function is always there on Forever.
if KART.IS_FOREVER and KART.ApplyForeverChecks then
    KART.ApplyForeverChecks(KART.BuffData)
end

-- label/reportLabel are resolved from keys so a locale change (applied after file load,
-- see KART.UI:RegisterLocaleRefresher) reaches the baked-at-load BuffData table too.
local function ResolveBuffDataLabels()
    for _, d in ipairs(KART.BuffData) do
        d.label = L[d.labelKey]
        if d.reportLabelKey then d.reportLabel = L[d.reportLabelKey] end
    end
end
ResolveBuffDataLabels()

-- Bag counts. Reads an id list so a live-raid swap is one table, not a second copy
-- in the comm responder. Presence, not charges: a live dump of GetItemCount(5512)
-- was 1, while includeUses (the third argument) can be 0 on that same item.
local function CountOwnItems(ids)
    local fn = C_Item and C_Item.GetItemCount
    if not fn or not ids then return 0 end
    local n = 0
    for i = 1, #ids do
        local ok, c = pcall(fn, ids[i])
        if ok and type(c) == "number" then n = n + c end
    end
    return n
end

function KART.CountOwnHealthstones()
    for _, buff in ipairs(KART.BuffData) do
        if buff.isHealthstone and buff.items then
            return CountOwnItems(buff.items)
        end
    end
    return 0
end

-- Fleeting cauldron items only — personal flasks/pots are a different id.
-- Flask ids: Northern Sky ReadyCheckConsumables (Max Fleeting + Fleeting; not Personal).
-- Potion ids: Wowhead / Ellesmere CDM for this season's Voidlight cauldron types.
-- Same swap rule as BuffData flask spells.
KART.FleetingFlaskItems = {
    245929, 245928, -- Shattered Sun
    245933, 245932, -- Magisters
    245931, 245930, -- Blood Knights
    245926, 245927, -- Thalassian Resistance
}
KART.FleetingPotionItems = {
    245898, 245897, -- Light's Potential
    245902, 245903, -- Recklessness
    245910, 245911, -- Draught of Rampant Abandon
    245917, 245916, -- Lightfused Mana
    245904,         -- Devoured Dreams
    245900, 245901, -- Zealotry
}

function KART.CountOwnFleetingFlasks()
    return CountOwnItems(KART.FleetingFlaskItems)
end

function KART.CountOwnFleetingPots()
    return CountOwnItems(KART.FleetingPotionItems)
end

-- Peers answer CONS:pots:flasks. Not Hello: KA_HELLO is versions/capabilities only.
-- Healthstone is the same pattern (REQ_HS on open), not a handshake field.
local lastConsRequest = -5
function KART.RequestFleetingCounts()
    if KART.IS_FOREVER then return end
    if not IsInGroup() then return end
    local now = GetTime()
    if now - lastConsRequest < 5 then return end
    lastConsRequest = now
    KASC:Send("REQ_CONS")
end

local CONS_MAX = 999

local function ClampCons(n)
    if n > CONS_MAX then return CONS_MAX end
    if n < 0 then return 0 end
    return n
end

local function OwnFleetingCounts()
    return ClampCons(KART.CountOwnFleetingPots()), ClampCons(KART.CountOwnFleetingFlasks())
end

-- CONS replies are registered in BuffCheckerComms.lua, which loads on its own.
-- The window file does not own this answer.
KART.OwnFleetingCounts = OwnFleetingCounts

-- Two unsigned integers. Values above CONS_MAX are clamped, not dropped, so a
-- hostile 10000 and a real stack of 20 land in the same cell instead of `? / ?`.
local function ParseConsPayload(payload)
    if type(payload) ~= "string" then return nil end
    local pots, flasks = payload:match("^(%d+):(%d+)$")
    pots, flasks = tonumber(pots), tonumber(flasks)
    if pots == nil or flasks == nil then return nil end
    return ClampCons(pots), ClampCons(flasks)
end

KART.ParseConsPayload = ParseConsPayload

local function BuildSlotNames()
    KART.SlotNames = {
        ["1"] = L.SLOT_HEAD,
        ["2"] = L.SLOT_NECK,
        ["3"] = L.SLOT_SHOULDER,
        ["5"] = L.SLOT_CHEST,
        ["7"] = L.SLOT_LEGS,
        ["8"] = L.SLOT_FEET,
        -- Blizzard INVSLOT ids: 6 = Waist, 9 = Wrist, 10 = Hands (slot 10 was previously labelled
        -- "Waist", so an empty gem socket in gloves reported the wrong item and the belt fell through
        -- to the "Slot %d" fallback). Sockets only appear on head/neck/waist/wrist/rings, but
        -- KAGS.CountMissingGear scans slots 1..17, so every slot it can report keeps a name.
        ["6"] = L.SLOT_WAIST,
        ["9"] = L.SLOT_WRIST,
        ["10"] = L.SLOT_HANDS,
        ["11"] = L.SLOT_FINGER .. " 1",
        ["12"] = L.SLOT_FINGER .. " 2",
        ["13"] = L.SLOT_TRINKET .. " 1",
        ["14"] = L.SLOT_TRINKET .. " 2",
        ["15"] = L.SLOT_BACK,
        ["16"] = L.SLOT_WEAPON,
        ["17"] = L.SLOT_OFFHAND,
    }
end
BuildSlotNames()

KART.UI:RegisterLocaleRefresher(function()
    ResolveBuffDataLabels()
    BuildSlotNames()
    -- Window is built lazily (after the refreshers ran), so headers/buttons pick the fresh
    -- labels up at creation. If it already exists, keep the report tooltip and the all-ok
    -- banner on the current language.
    local f = KART.BuffCheckFrame
    if f then
        if f.reportBtn then f.reportBtn.tooltipText = L.TIP_REPORT end
        if f.okBanner then f.okBanner:SetText(L.BC_ALL_CONSUMABLES_OK) end
        if f.hIlvl then f.hIlvl:SetText(L.BC_LABEL_ILVL) end
        if f.hCons then f.hCons:SetText(L.BC_LABEL_CONS) end
        if f.bagBtn then
            if f.bagBtn.text then f.bagBtn.text:SetText(L.BTN_BAG_CHECK) end
            f.bagBtn.tooltipText = L.TIP_BAG_CHECK
        end
    end
end)

-- Worst equipped slot, as a whole percent. GetInventoryItemDurability is Wiki.lua:5056
-- and has no secret annotation; a secret slot still refuses the whole reading, because
-- a minimum that skipped it would be a guess. Shirt and tabard return nothing and are
-- skipped. No durable item, or no API, returns nil and the column stays at 100.
function KART.OwnDurabilityPercent()
    if type(GetInventoryItemDurability) ~= "function" then return nil end
    local first = INVSLOT_FIRST_EQUIPPED or 1
    local last = INVSLOT_LAST_EQUIPPED or 19
    if type(first) ~= "number" or type(last) ~= "number" or last < first then return nil end
    local worst
    for slot = first, last do
        local cur, maxv = GetInventoryItemDurability(slot)
        if cur ~= nil or maxv ~= nil then
            if KAUtil.IsSecret(cur) or KAUtil.IsSecret(maxv) then return nil end
            if type(cur) == "number" and type(maxv) == "number" and maxv > 0 then
                local pct = math.floor(cur / maxv * 100)
                if pct < 0 then pct = 0 end
                if pct > 100 then pct = 100 end
                if not worst or pct < worst then worst = pct end
            end
        end
    end
    return worst
end

function KART.StoreDurability(shortName, percent, fromKart)
    if type(shortName) ~= "string" or shortName == "" or type(percent) ~= "number" then return end
    KART.DurabilityCache[shortName] = percent
    if fromKart then KART.DurabilityFromKart[shortName] = true end
    if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then
        KART.UpdateBuffCheckThrottled()
    end
end

-- KASC drops our own echo, so the sender writes their row here.
function KART.NoteOwnDurability()
    local pct = KART.OwnDurabilityPercent()
    if pct == nil then return nil end
    local name = UnitName("player")
    local shortName = type(name) == "string" and name:match("([^%-]+)") or nil
    if not shortName then return nil end
    KART.StoreDurability(shortName, pct, true)
    return pct
end

-- LibDurability (BigWigs, MRT, NSRT) is the fallback for a raider who does not run
-- KART. Its callback is percent, broken, sender. A KART answer already in the cache wins.
function KART.NoteLibDurability(percent, sender)
    if type(sender) ~= "string" or type(percent) ~= "number" then return end
    local shortName = sender:match("([^%-]+)")
    if not shortName or KART.DurabilityFromKart[shortName] then return end
    KART.StoreDurability(shortName, percent, false)
end

-- LibDurability is LibStub-only and may load after KART, so this is idempotent and
-- retried from the buff module's OnEnteringWorld hook.
function KART.RegisterLibDurability()
    if KART._durabilityRegistered then return end
    local LibDurability = LibStub and LibStub("LibDurability", true)
    if not (LibDurability and LibDurability.Register) then return end
    LibDurability:Register("KeineAhnungRaidTools", function(percent, _, sender)
        KART.NoteLibDurability(percent, sender)
    end)
    KART._durabilityRegistered = true
end
KART.RegisterLibDurability()

local lastDurRequest = -5
function KART.RequestDurability()
    KART.NoteOwnDurability()
    if not IsInGroup() then return end
    local now = GetTime()
    if now - lastDurRequest < 5 then return end
    lastDurRequest = now
    KASC:Send("REQ_DUR")
end

KART.BuffCheckMode = "default" -- Standardmodus: "default" oder "advanced"

-- Drops peer data for anyone no longer in the group.
--
-- All of these are keyed by SHORT NAME and were never cleared, which made them wrong in two
-- different ways. Data for someone who left lingered forever and was rendered exactly like fresh
-- data (B17); worse, if Bob-Silvermoon left and Bob-Ravencrest joined, the new Bob silently
-- inherited the old Bob's oil, gear, item level and durability. That is not the accepted
-- simultaneous-namesake case in REVIEW-DECISIONS.md, which is about two namesakes present at once.
--
-- Only departures are purged, not everything: wiping on every GROUP_ROSTER_UPDATE would blank the
-- window repeatedly while a raid fills up, and the data for people who are still here is still good.
function KART.PruneDepartedPeers()
    local present = {}
    for unit in KAUtil.EachGroupUnit() do
        local n = UnitName(unit)
        if n then present[n] = true end
    end
    -- Not ipairs: a nil cache (nobody has answered that question yet) would stop the walk
    -- and leave a later cache unpruned.
    local function prune(cache)
        if type(cache) ~= "table" then return end
        for name in pairs(cache) do
            if not present[name] then cache[name] = nil end
        end
    end
    prune(KART.OilCache)
    prune(KART.ILvlCache)
    prune(KART.GearCache)
    prune(KART.DurabilityCache)
    prune(KART.DurabilityFromKart)
    prune(KART.EnchantScan)
    prune(KART.HSCache)
    prune(KART.ConsCache)
end

-- ReadyCheck status -> its Blizzard ready-check icon; an unlisted/nil status hides the icon. Shared
-- by the live buff-check rows and the settings preview so both stay identical.
local READY_CHECK_ICONS = { ready = 136814, notready = 136813, waiting = 136815 }
function KART.SetReadyCheckIcon(icon, status)
    local tex = status and READY_CHECK_ICONS[status]
    if tex then
        icon:SetTexture(tex)
        icon:Show()
    else
        icon:Hide()
    end
end

-- Merges one player's result for a buff id into the group-wide cache, keeping the strongest signal
-- seen across the raid: best > expiring > wrong > unknown > present(true). "unknown" only comes from
-- the gear/oil checks; the plain buff/gem path never passes it, so those callers simply never take
-- that branch. Priority is deliberately identical to the two inlined copies this replaced.
local function MergeBuffState(id, stateToSet)
    local current = KART.BuffStatesCache[id]
    if stateToSet == "best" then
        KART.BuffStatesCache[id] = "best"
    elseif stateToSet == "expiring" and current ~= "best" then
        KART.BuffStatesCache[id] = "expiring"
    elseif stateToSet == "wrong" and current ~= "best" and current ~= "expiring" then
        KART.BuffStatesCache[id] = "wrong"
    elseif stateToSet == "unknown" and current ~= "best" and current ~= "expiring" and current ~= "wrong" then
        KART.BuffStatesCache[id] = "unknown"
    elseif stateToSet == true and current ~= "best" and current ~= "expiring" and current ~= "wrong" then
        KART.BuffStatesCache[id] = true
    end
end

-- Comparing aura.spellId can throw if the aura carries "secret" (private-aura) values, which
-- pcall safely catches. Hoisted out of the per-aura loop below (up to 40 players * 100 auras per
-- update) instead of being recreated as a closure on every single call.
-- Built for 12.1's secret aura values. A PROBE rather than a predicate, and the name stays as it is
-- because docs/BACKLOG-12.1.md's P3 entry refers to it by name -- do not rename it without editing that.
--
-- 12.x hands out private auras whose fields are SECRET: reading one is fine, COMPARING one raises. So
-- what this function is for is performing a comparison inside a pcall. The caller reads pcall's `ok` and
-- DISCARDS what this returns, which is correct and deliberate -- and it means the constant is arbitrary:
-- `== 0` tests nothing, any comparison against aura.spellId would do the same job.
--
-- Two ways to "tidy" this break the whole buff check silently, so both are named here. Reading pcall's
-- SECOND return (`local ok, safe = pcall(...)`) would then require spellId to actually be 0, and no aura
-- would ever match again. Removing the comparison because it looks pointless takes away the only thing
-- that throws, after which a secret aura reaches the match loop below.
--
-- What this does NOT cover is the index CALL itself. GetAuraDataByIndex is AllowedWhenUntainted and
-- Lua-errors while auras are secret (combat / encounter / M+ / PvP) if the addon is tainted. The
-- out-of-combat P3 measurement missed that; a live error on party units is what reopened it. The scan
-- below pcalls the index API and falls back to GetUnitAuraBySpellID (AllowedWhenTainted).
local function IsAuraSafe(aura)
    return aura.spellId == 0 and type(aura.name) == "string"
end

local HELPFUL_AURAS = "HELPFUL"

local function IndexAuraScanBlocked()
    local secrets = _G.C_Secrets
    return secrets and secrets.ShouldAurasBeSecret and secrets.ShouldAurasBeSecret() == true
end

-- Second return is true when the client refused the index API (secret + tainted). nil aura with
-- false means "no aura at this index", the normal end of the scan.
local function ReadHelpfulAuraByIndex(unit, index)
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, index, HELPFUL_AURAS)
    if not ok then return nil, true end
    return aura, false
end

local function ReadAuraBySpellID(unit, spellID)
    local fn = C_UnitAuras.GetUnitAuraBySpellID
    if not fn then return nil end
    local ok, aura = pcall(fn, unit, spellID)
    if ok then return aura end
    return nil
end

-- Spell id, then the name fallbacks. An oil is not one of them: see the comment below.
local function AuraMatchesBuff(aura, buff)
    local match = false
    if buff.spells and type(aura.spellId) == "number" then
        for _, sid in ipairs(buff.spells) do
            if aura.spellId == sid then match = true end
        end
    end
    if buff.nameMatch then
        -- nameMatch may be a single string or a DE+EN list (spell-name fallback for
        -- when spellId detection misses) — match any of them.
        if type(buff.nameMatch) == "table" then
            for _, nm in ipairs(buff.nameMatch) do
                if aura.name:find(nm, 1, true) then match = true break end
            end
        elseif aura.name:find(buff.nameMatch, 1, true) then
            match = true
        end
    end
    if buff.isFood and not match and (aura.name:find("gesättigt", 1, true) or aura.name:find("Well Fed", 1, true)) then match = true end
    if buff.isFlask and (aura.name:find("Fläschchen", 1, true) or aura.name:find("Phial", 1, true) or aura.name:find("Flask", 1, true)) then match = true end
    if buff.alsoElixir and (aura.name:find("Elixir", 1, true) or aura.name:find("Elixier", 1, true)) then match = true end
    if buff.isRune and (aura.name:find("Augment", 1, true) or aura.name:find("Verstärkungsrune", 1, true)) then match = true end
    -- buff.isOil is deliberately absent from this loop. An oil is a temporary WEAPON
    -- enchant and never shows up as an aura at all, so the only thing this pass could
    -- ever do for it was match by name — and "oil"/"öl" as a bare substring also hits
    -- "Coil", "Turmoil", "Wölfe", "Höllen…". That fallback wrote "wrong", and
    -- MergeBuffState only lets "best" override "wrong", so one such aura pinned the
    -- column red with no way back: a shaman with a legitimate imbue rates 3 (-> true,
    -- blocked) and a raider without KART rates "unknown" (also blocked). Both
    -- authoritative paths already exist in the weapon-enchant pass below
    -- (GetWeaponEnchantInfo for us, KART.OilCache for everyone else), so this only
    -- ever produced false alarms. Do not re-add a name fallback here.
    return match
end

local function ApplyHelpfulAura(aura, buffDataCount, timeNow)
    local comparable = pcall(IsAuraSafe, aura)
    if not (comparable and aura.name) then return end

    for k = 1, buffDataCount do
        local buff = KART.BuffData[k]
        if AuraMatchesBuff(aura, buff) then
            -- Everything this loop can still match is a plain present/absent aura, so the
            -- only distinction left is whether it's about to run out. (There used to be a
            -- "best"/"wrong" state here too — that was the oil, which is rated by
            -- enchantID in the weapon pass below and no longer reaches this loop at all.)
            local expiring = false
            if aura.expirationTime and aura.expirationTime > 0 then
                local remaining = aura.expirationTime - timeNow
                expiring = remaining > 0 and remaining < 300
            end

            MergeBuffState(buff.id, expiring and "expiring" or true)
        end
    end
end

local function ScanHelpfulAurasBySpellID(unit, buffDataCount, timeNow)
    for k = 1, buffDataCount do
        local buff = KART.BuffData[k]
        if buff.spells then
            for _, sid in ipairs(buff.spells) do
                local aura = ReadAuraBySpellID(unit, sid)
                if aura then
                    ApplyHelpfulAura(aura, buffDataCount, timeNow)
                    break
                end
            end
        end
    end
end

-- Aura, oil and gear into BuffStatesCache for one unit. Caller wipes the cache first.
local function FillAuraStates(unit, buffDataCount, timeNow)
    local indexScanFailed = IndexAuraScanBlocked()
    if not indexScanFailed then
        for j = 1, 100 do
            local aura, blocked = ReadHelpfulAuraByIndex(unit, j)
            if blocked then
                indexScanFailed = true
                break
            end
            if not aura then break end
            ApplyHelpfulAura(aura, buffDataCount, timeNow)
        end
    end
    if indexScanFailed then
        ScanHelpfulAurasBySpellID(unit, buffDataCount, timeNow)
    end
end

local function ApplyOilState(unit, shortName, buff)
    local rank, isExpiring, rated, hasData = nil, false, false, true

    local function inList(list, id)
        if not list then return false end
        for _, v in ipairs(list) do
            if v == id then return true end
        end
        return false
    end

    local function rate(enchantID, expTime)
        rated = true
        local r = 1
        if buff.presenceOnly then
            r = KART.ForeverWeaponRank(enchantID)
            if r == 3 and expTime and expTime > 0 and expTime < 300000 then
                isExpiring = true
            end
        elseif enchantID and enchantID > 0 then
            if inList(buff.bestSpells, enchantID) then r = 4
            elseif inList(buff.offRankSpells, enchantID) then r = 2
            else r = 3 end
            if r == 4 and expTime and expTime > 0 and expTime < 300000 then
                isExpiring = true
            end
        end
        if not rank or r < rank then rank = r end
    end

    if UnitIsUnit(unit, "player") then
        local hasMH, mhExp, _, mhID, hasOH, ohExp, _, ohID = KAUtil.WeaponEnchantInfo()
        if KAGS.SlotNeedsOil(16) then rate(hasMH and mhID or 0, mhExp) end
        if KAGS.SlotNeedsOil(17) then rate(hasOH and ohID or 0, ohExp) end
    else
        local o = KART.OilCache and shortName and KART.OilCache[shortName]
        hasData = o ~= nil
        if o then
            if o.mh ~= "n" then rate(o.mh, 300000) end
            if o.oh ~= "n" then rate(o.oh, 300000) end
        end
    end

    local stateToSet
    if not hasData then
        stateToSet = "unknown"
    elseif not rated then
        stateToSet = true
    elseif rank == 4 then
        stateToSet = isExpiring and "expiring" or "best"
    elseif rank == 3 then
        stateToSet = (buff.presenceOnly and isExpiring) and "expiring" or true
    elseif rank == 2 then
        stateToSet = "wrong"
    end
    if stateToSet then MergeBuffState(buff.id, stateToSet) end
end

local function ApplyHealthstoneState(unit, shortName, buff)
    if UnitIsUnit(unit, "player") then
        if KART.CountOwnHealthstones() > 0 then MergeBuffState(buff.id, true) end
    else
        local cached = shortName and KART.HSCache and KART.HSCache[shortName]
        if cached == nil then
            MergeBuffState(buff.id, "unknown")
        elseif cached then
            MergeBuffState(buff.id, true)
        end
    end
end

local function ApplyGearAndAddon(unit, shortName, buffDataCount)
    local playerMissingEnchants, playerMissingGems
    for k = 1, buffDataCount do
        local buff = KART.BuffData[k]
        if buff.isGearCheck then
            if UnitIsUnit(unit, "player") then
                if not playerMissingEnchants then playerMissingEnchants, playerMissingGems = KAGS.CountMissingGear() end
                KART.BuffStatesCache[buff.id] = (buff.isGearCheck == "enchants") and playerMissingEnchants or playerMissingGems
            else
                if KART.GearCache and shortName and KART.GearCache[shortName] then
                    KART.BuffStatesCache[buff.id] = KART.GearCache[shortName][buff.isGearCheck]
                else
                    KART.BuffStatesCache[buff.id] = "unknown"
                end
            end
        end
        if buff.isAddonCheck then
            local mine = KART.NeighborVersion(buff.isAddonCheck)
            local hasHello, theirs
            if UnitIsUnit(unit, "player") then
                hasHello, theirs = true, mine
            else
                hasHello = shortName and KART.PlayerVersions and KART.PlayerVersions[shortName] ~= nil
                theirs = shortName and KART.PlayerAddonVersions and KART.PlayerAddonVersions[shortName]
                    and KART.PlayerAddonVersions[shortName][buff.isAddonCheck]
            end
            KART.BuffStatesCache[buff.id] = KART.AddonCellStatus(theirs, mine, hasHello)
        end
    end
end

local function FillPlayerBuffStates(unit, shortName, buffDataCount, timeNow)
    FillAuraStates(unit, buffDataCount, timeNow)
    for k = 1, buffDataCount do
        local buff = KART.BuffData[k]
        if buff.isOil then ApplyOilState(unit, shortName, buff) end
        if buff.isHealthstone then ApplyHealthstoneState(unit, shortName, buff) end
    end
    ApplyGearAndAddon(unit, shortName, buffDataCount)
end

local function NoteMissingBuffs(nameStr, shortName)
    for _, buff in ipairs(KART.BuffData) do
        local has = KART.BuffStatesCache[buff.id]
        if buff.isRepair then has = (shortName and KART.DurabilityCache[shortName]) or 100 end
        local isMissing = not buff.isGearCheck and not buff.isRepair and not buff.isAddonCheck
            and (not has or has == "wrong")
        if isMissing and (buff.report or buff.whisper) and buff.page ~= "advanced" then
            if not buff.class or KART.ClassCache[buff.class] then
                table.insert(KART.MissingBuffs[buff.id], nameStr)
            end
        end
    end
end

local function PlayerItemStats(unit, shortName)
    local ilvl, ilvlKnown
    if UnitIsUnit(unit, "player") then
        ilvl = select(2, GetAverageItemLevel())
        ilvlKnown = true
    else
        ilvl = shortName and KART.ILvlCache and KART.ILvlCache[shortName]
        ilvlKnown = ilvl ~= nil
    end
    local consPots, consFlasks, consKnown
    if UnitIsUnit(unit, "player") then
        consPots, consFlasks = OwnFleetingCounts()
        consKnown = true
    else
        local cached = shortName and KART.ConsCache and KART.ConsCache[shortName]
        if cached then
            consPots, consFlasks, consKnown = cached.pots, cached.flasks, true
        end
    end
    return ilvl, ilvlKnown, consPots, consFlasks, consKnown
end

local function RecordPlayer(unit, buffDataCount, timeNow, players)
    local nameStr = UnitName(unit) or UNKNOWN ---@diagnostic disable-line: undefined-global
    local shortName = nameStr:match("([^%-]+)")
    local _, class = UnitClass(unit)

    wipe(KART.BuffStatesCache)
    FillPlayerBuffStates(unit, shortName, buffDataCount, timeNow)
    if class then
        for _, buff in ipairs(KART.BuffData) do
            if buff.skip and buff.skip[class] then
                KART.BuffStatesCache[buff.id] = "na"
            end
        end
    end

    NoteMissingBuffs(nameStr, shortName)

    local states = {}
    for id, st in pairs(KART.BuffStatesCache) do states[id] = st end

    local rcStatus = GetReadyCheckStatus(unit)
        or (KART.ReadyCheckStatus and shortName and KART.ReadyCheckStatus[shortName])
    local reason = shortName and KART.ReadyCheckReasons and KART.ReadyCheckReasons[shortName]
    local ilvl, ilvlKnown, consPots, consFlasks, consKnown = PlayerItemStats(unit, shortName)

    players[#players + 1] = {
        unit = unit,
        name = nameStr,
        shortName = shortName,
        class = class,
        connected = UnitIsConnected(unit),
        rcStatus = rcStatus,
        reason = reason,
        ilvl = ilvl,
        ilvlKnown = ilvlKnown,
        consPots = consPots,
        consFlasks = consFlasks,
        consKnown = consKnown,
        repair = (shortName and KART.DurabilityCache[shortName]) or 100,
        states = states,
    }
end

-- Roster snapshot: per-player buff states and MissingBuffs. No frames. Paint and the
-- tonight strip both read this so flask/food cannot disagree. Preview rows do not scan.
function KART.ScanBuffRoster()
    KART.MissingBuffs = KART.MissingBuffs or {}
    KART.ClassCache = KART.ClassCache or {}
    wipe(KART.ClassCache)

    for _, buff in ipairs(KART.BuffData) do
        if buff.report or buff.whisper then
            KART.MissingBuffs[buff.id] = KART.MissingBuffs[buff.id] or {}
            wipe(KART.MissingBuffs[buff.id])
        end
    end

    local buffDataCount = #KART.BuffData
    local timeNow = GetTime()
    local players = {}

    for unit in KAUtil.EachGroupUnit() do
        local _, class = UnitClass(unit)
        if class then KART.ClassCache[class] = true end
    end

    KART.BuffStatesCache = KART.BuffStatesCache or {}

    for unit in KAUtil.EachGroupUnit() do
        RecordPlayer(unit, buffDataCount, timeNow, players)
    end

    local snap = { players = players }
    KART.BuffRosterSnapshot = snap
    return snap
end

-- People in the group missing flask or food. Independent of the Buff Check window: the main
-- window's tonight strip has to answer this without opening that frame. One person missing both
-- still counts as one. Uses the same scan as the window so the number cannot disagree.
function KART.CountMissingFlaskFood()
    if not IsInGroup() then return 0 end
    KART.ScanBuffRoster()
    return KART.CountListedFlaskFood()
end

-- The same count from the last scan. The window has just scanned when it asks.
function KART.CountListedFlaskFood()
    local seen, n = {}, 0
    for _, id in ipairs({ "flask", "food" }) do
        for _, name in ipairs(KART.MissingBuffs and KART.MissingBuffs[id] or {}) do
            if not seen[name] then
                seen[name] = true
                n = n + 1
            end
        end
    end
    return n
end
