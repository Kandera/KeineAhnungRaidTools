local addonName, KART = ...
local CT = KART.CT
local KASC = LibStub("KASC-1.0")

-- The taunt alert: its icon, its sound and the watcher. CoTank.lua and CoTankUI.lua load first.

-- ===== Taunt spells -----------------------------------------------------------------------
-- Patch-bound applied-aura IDs (GOOD_ENCHANTS class). Cast and aura both listed when they differ.
local TAUNT_SPELLS = {
    [355] = true,      -- Warrior: Taunt
    [1161] = true,     -- Warrior: Challenging Shout
    [56222] = true,    -- Death Knight: Dark Command
    [49576] = true,    -- Death Knight: Death Grip (cast)
    [51399] = true,    -- Death Knight: Death Grip (applied taunt)
    [62124] = true,    -- Paladin: Hand of Reckoning
    [115546] = true,   -- Monk: Provoke
    [6795] = true,     -- Druid: Growl
    [185245] = true,   -- Demon Hunter: Torment
    [2649] = true,      -- Pet: Growl
    [19577] = true,     -- Hunter: Intimidation (cast)
    [24394] = true,    -- Hunter: Intimidation (applied)
}
-- WoW Forever: vanilla taunts. No paladin, death knight, monk or demon hunter taunt there;
-- Mocking Blow and pet Growl carry one id per rank.
if KART.IS_FOREVER then
    TAUNT_SPELLS = {
        [355] = true,                                                   -- Warrior: Taunt
        [694] = true, [7400] = true, [7402] = true,                     -- Warrior: Mocking Blow
        [20559] = true, [20560] = true,
        [1161] = true,                                                  -- Warrior: Challenging Shout
        [6795] = true,                                                  -- Druid: Growl
        [5209] = true,                                                  -- Druid: Challenging Roar
        [2649] = true, [14916] = true, [14917] = true, [14918] = true,  -- Pet: Growl
        [14919] = true, [14920] = true, [14921] = true,
        [19577] = true, [24394] = true,                                 -- Hunter: Intimidation
    }
end

local function TauntCfg()
    local ct = CT.CtSettings()
    local t = ct and ct.taunt
    if type(t) ~= "table" then return nil end
    return t
end

local function PublicString(value)
    if CT.IsSecret(value) or value == nil then return "" end
    return value
end

function CT.IsOwnSource(unit)
    if not unit or CT.IsSecret(unit) then return true end
    -- UnitIsUnit is a secret boolean on tokens like targettarget in combat (12.1).
    -- Unknown is treated as own so we do not toast ourselves.
    if CT.SafeTruthy(UnitIsUnit(unit, "player"), true) then return true end
    if CT.SafeTruthy(UnitIsUnit(unit, "pet"), true) then return true end
    return false
end

-- Aura sourceUnit is often secret in combat. Unknown is not own: skipping
-- unknown would hide the co-tank's taunt, which is the whole alert.
local function IsDefinitelyOwn(unit)
    if not unit or CT.IsSecret(unit) then return false end
    if CT.SafeTruthy(UnitIsUnit(unit, "player"), false) then return true end
    if CT.SafeTruthy(UnitIsUnit(unit, "pet"), false) then return true end
    return false
end

function CT.AlertCasterLabel(sourceUnit)
    if not sourceUnit or CT.IsSecret(sourceUnit) then return nil end
    local name = PublicString(UnitName(sourceUnit))
    if name == "" then return nil end
    if CT.SafeTruthy(UnitIsPlayer(sourceUnit), false) then return name end
    local ownerGuid = UnitOwnerGUID and UnitOwnerGUID(sourceUnit)
    if not ownerGuid or CT.IsSecret(ownerGuid) then return nil end
    for _, u in ipairs(CT.GroupUnits()) do
        if UnitGUID(u) == ownerGuid then
            local ownerName = PublicString(UnitName(u))
            if ownerName == "" then return nil end
            return ownerName .. " (" .. name .. ")"
        end
    end
    return nil
end

function CT.IsTaunt(spellID)
    if CT.IsSecret(spellID) or spellID == nil then return false end
    return TAUNT_SPELLS[spellID] == true
end

-- ===== Taunt alert line ---------------------------------------------------------------------
local ALERT_LINE_DEFAULTS = {
    enabled = false,
    fontSize = 48,
    duration = 3,
    outline = true,
    testMode = false,
    hideOwn = true,
    sound = false,
    color = { r = 1, g = 0.82, b = 0 },
    point = "CENTER", relativePoint = "CENTER", x = 0, y = 160,
}

local function AlertCfg()
    local t = TauntCfg()
    local a = t and t.alert
    if type(a) ~= "table" then return {} end
    return a
end

local function AlertOpt(key)
    local a = AlertCfg()
    if a[key] ~= nil then return a[key] end
    return ALERT_LINE_DEFAULTS[key]
end

local function AlertIconSize()
    local size = tonumber(AlertOpt("fontSize")) or ALERT_LINE_DEFAULTS.fontSize
    if size < 16 then size = 16 end
    if size > 96 then size = 96 end
    return size
end

local function AlertSpellTexture(spellID)
    local fallback = 132270
    if not spellID or CT.IsSecret(spellID) then return fallback end
    local fn = C_Spell and C_Spell.GetSpellTexture
    if not fn then return fallback end
    local ok, tex = pcall(fn, spellID)
    if ok and tex then return tex end
    return fallback
end

local function AlertPreviewing()
    if KART.IsEditModeActive and KART.IsEditModeActive() then return true end
    return AlertOpt("testMode") == true
end

local function CancelAlertLineTimer()
    if CT.alertLineTimer and CT.alertLineTimer.Cancel then
        CT.alertLineTimer:Cancel()
    end
    CT.alertLineTimer = nil
end

-- Park alert AuraContainers (module off / test mode). Frames cannot be destroyed.
local function HideAlertAuras(f)
    local strips = f and f.auras
    if not strips then return end
    for i = 1, #strips do
        local strip = strips[i]
        if strip.SetEnabled then pcall(strip.SetEnabled, strip, false) end
        if strip.Hide then pcall(strip.Hide, strip) end
    end
end

-- Module or alert off: events off, frame hidden, timer cancelled. Called from CT.Disable and
-- from RefreshAlertLine so both paths land on the same clean state.
function CT.HideAlertLine()
    CancelAlertLineTimer()
    CT.lastAlertAuraId = nil
    local f = CT.alertLine
    HideAlertAuras(f)
    if f then f:Hide() end
end

local function AlertLineSafeText(msg)
    if type(msg) ~= "string" then return "" end
    return msg:gsub("|", "||")
end

function CT.EnsureAlertLine()
    local f = CT.alertLine
    if f and f.GetWidth then return f end
    f = CreateFrame("Frame", "KART_TauntAlert", UIParent)
    f:SetSize(400, 32)
    if f.SetFrameStrata then f:SetFrameStrata("HIGH") end
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    local caster = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    caster:SetJustifyH("CENTER")
    f.caster = caster
    local verb = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    verb:SetJustifyH("CENTER")
    f.verb = verb
    local icon = f:CreateTexture(nil, "ARTWORK")
    f.icon = icon
    local target = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    target:SetJustifyH("CENTER")
    f.target = target
    -- A FontString has no pixels of its own. Without a region, EnableMouse still lets
    -- clicks fall through to the Edit Mode dim.
    local hit = f:CreateTexture(nil, "BACKGROUND")
    hit:SetAllPoints(f)
    if hit.SetColorTexture then hit:SetColorTexture(0, 0, 0, 0.01) end
    f.hit = hit
    f:SetScript("OnDragStart", function(self)
        if AlertPreviewing() and not InCombatLockdown() then
            self:StartMoving()
            if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        self:StopMovingOrSizing()
        local point, _, relativePoint, xOfs, yOfs = self:GetPoint()
        local t = TauntCfg()
        if not t then return end
        t.alert = t.alert or {}
        t.alert.point = point
        t.alert.relativePoint = relativePoint
        t.alert.x = xOfs
        t.alert.y = yOfs
    end)
    CT.alertLine = f
    if KART.RegisterEditModeFrame then
        KART.RegisterEditModeFrame(f, "EDIT_MODE_LABEL_TAUNT_ALERT")
    end
    return f
end

-- One AuraContainer per unit: SetUnit is singular, so target plus boss1-8.
local ALERT_AURA_UNITS = {
    "target",
    "boss1", "boss2", "boss3", "boss4",
    "boss5", "boss6", "boss7", "boss8",
}

function CT.AlertWatchUnits()
    return ALERT_AURA_UNITS
end

function CT.AlertHideOwn()
    return AlertOpt("hideOwn") ~= false
end

function CT.AlertAuraFilterString()
    -- HARMFUL on an enemy: includeSpellIDs is applied (identity gate).
    -- PLAYER would keep only the player's own taunt. !PLAYER drops it.
    if CT.AlertHideOwn() then
        return "HARMFUL|!PLAYER"
    end
    return "HARMFUL"
end

function CT.AlertAuraFilters()
    local ids = {}
    for id in pairs(TAUNT_SPELLS) do
        ids[id] = true
    end
    return { includeSpellIDs = ids, excludeSpellIDs = {} }
end

local function AlertStripCfg()
    local size = AlertIconSize()
    return {
        size = size, spacing = 0, swipe = false, countdown = false, stacks = false,
        max = 1, perRow = 1, anchor = "CENTER",
    }
end

local function AlertUnitExists(unit)
    if not unit then return false end
    local ok, exists = pcall(UnitExists, unit)
    if not ok or CT.IsSecret(exists) then return true end
    return exists == true
end

-- NSRT AuraTracking path: CustomAuraContainer, group before SetUnit, spell-ID
-- map on AddAuraGroup. Blizzard paints; Lua never reads the caster.
local function EnsureAlertAuras()
    local f = CT.EnsureAlertLine()
    if f.auras then return f.auras end
    if InCombatLockdown() then return nil end
    if not CT.EnsureAuraAddon() then return nil end
    if f.SetClipsChildren then f:SetClipsChildren(false) end
    local methods, dirs = _G.AuraContainerSortMethod, _G.AuraContainerSortDirection
    local sortMethod, sortDirection
    if type(methods) == "table" then
        sortMethod = methods.Default or methods.AuraInstanceIDOnly or methods.ExpirationOnly
    end
    if type(dirs) == "table" then
        sortDirection = dirs.Normal
    end
    local cfg = AlertStripCfg()
    local filters = CT.AlertAuraFilters()
    local out = {}
    for i = 1, #ALERT_AURA_UNITS do
        local unit = ALERT_AURA_UNITS[i]
        local ok, strip = pcall(CreateFrame, "AuraContainer", nil, f, CT.AURA_TEMPLATE)
        if ok and CT.AuraEngineFrame(strip) then
            strip.isAuraEngine = true
            pcall(strip.EnableMouse, strip, false)
            if strip.SetClipsChildren then strip:SetClipsChildren(false) end
            local added = pcall(function()
                strip:AddAuraGroup("taunt", CT.AlertAuraFilterString(), {
                    maxFrameCount = 1,
                    sortMethod = sortMethod,
                    sortDirection = sortDirection,
                    candidateFilters = filters,
                    layout = CT.AuraGroupLayout(cfg),
                    initializeFrame = function(button)
                        pcall(CT.SkinAuraButton, button, AlertStripCfg())
                    end,
                })
            end)
            if added then
                strip._alertUnit = unit
                out[#out + 1] = strip
            end
        end
    end
    if #out == 0 then return nil end
    f.auras = out
    return out
end

local function PlaceAlertAura(show)
    local f = CT.alertLine
    local strips = f and f.auras
    if show then strips = EnsureAlertAuras() end
    if not strips then return end
    if not show then
        HideAlertAuras(f)
        return
    end
    local cfg = AlertStripCfg()
    local size = cfg.size
    local filters = CT.AlertAuraFilters()
    local layout = CT.AuraGroupLayout(cfg)
    local filterString = CT.AlertAuraFilterString()
    for i = 1, #strips do
        local strip = strips[i]
        local unit = strip._alertUnit
        local live = AlertUnitExists(unit)
        strip:SetSize(size, size)
        strip:ClearAllPoints()
        strip:SetPoint("CENTER", f, "CENTER")
        pcall(CT.ApplyStripFlow, strip, cfg)
        if strip.SetAuraGroupFilterString then
            pcall(strip.SetAuraGroupFilterString, strip, "taunt", filterString)
        end
        if strip.SetAuraGroupLayout then
            pcall(strip.SetAuraGroupLayout, strip, "taunt", layout)
        end
        if strip.SetAuraGroupCandidateFilters then
            pcall(strip.SetAuraGroupCandidateFilters, strip, "taunt", filters)
        end
        if strip.SetAuraGroupMaxFrameCount then
            pcall(strip.SetAuraGroupMaxFrameCount, strip, "taunt", 1)
            -- Leftover groups from the two-group hideOwn build. Frames cannot be
            -- destroyed; park them so they cannot paint non-taunt HARMFUL auras.
            pcall(strip.SetAuraGroupMaxFrameCount, strip, "tauntAll", 0)
            pcall(strip.SetAuraGroupMaxFrameCount, strip, "tauntOthers", 0)
        end
        if live and strip.SetUnit then
            pcall(strip.SetUnit, strip, unit)
        end
        if strip.SetEnabled then pcall(strip.SetEnabled, strip, live) end
        if live then
            strip:Show()
            if strip.UpdateAllAuras then pcall(strip.UpdateAllAuras, strip) end
        else
            strip:Hide()
        end
    end
end

local function AlertUsesEngine()
    local f = CT.alertLine
    return f and f.auras and #f.auras > 0
end

local function SetAlertChromeShown(f, shown)
    local vis = shown and "Show" or "Hide"
    if f.caster then f.caster[vis](f.caster) end
    if f.verb then f.verb[vis](f.verb) end
    if f.icon then f.icon[vis](f.icon) end
    if f.target then f.target[vis](f.target) end
end

function CT.StyleAlertLine()
    local f = CT.EnsureAlertLine()
    local size = AlertIconSize()
    f.icon:SetSize(size, size)

    f:SetSize(size, size)

    f.caster:ClearAllPoints()
    f.caster:SetPoint("CENTER", f, "CENTER")
    f.verb:ClearAllPoints()
    f.verb:SetPoint("CENTER", f, "CENTER")
    f.icon:ClearAllPoints()
    f.icon:SetPoint("CENTER", f, "CENTER")
    f.target:ClearAllPoints()
    f.target:SetPoint("CENTER", f, "CENTER")

    local point = AlertOpt("point")
    local rel = AlertOpt("relativePoint")
    local x = AlertOpt("x")
    local y = AlertOpt("y")
    f:ClearAllPoints()
    f:SetPoint(point or "CENTER", UIParent, rel or "CENTER", x or 0, y or 160)
    local edit = AlertPreviewing()
    f:EnableMouse(edit and true or false)
    if f.hit then
        if edit then f.hit:Show() else f.hit:Hide() end
    end
    return f
end

function CT.RefreshAlertLine()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true or AlertOpt("enabled") == false then
        -- Module off hides even in Edit Mode, so it never falls through to the preview below.
        CT.HideAlertLine()
        return
    end
    local preview = AlertPreviewing()
    local named = CT.alertLineTimer ~= nil
    local f = CT.StyleAlertLine()
    if preview then
        CancelAlertLineTimer()
        HideAlertAuras(f)
        SetAlertChromeShown(f, false)
        local size = AlertIconSize()
        f.icon:SetTexture(AlertSpellTexture(355))
        f.icon:SetSize(size, size)
        f.icon:ClearAllPoints()
        f.icon:SetPoint("CENTER", f, "CENTER")
        f.icon:Show()
        f:SetSize(size, size)
        f:Show()
        if KART.IsEditModeActive and KART.IsEditModeActive() and KART.RefreshEditModeChrome then
            KART.RefreshEditModeChrome()
        end
        return
    end
    if not CT.ShouldShowAlert() then
        CT.HideAlertLine()
        return
    end
    -- Live: AuraContainer paints only includeSpellIDs taunts. No name line.
    SetAlertChromeShown(f, false)
    local strips = EnsureAlertAuras()
    if strips then
        f:Show()
        PlaceAlertAura(true)
        return
    end
    local liveSpell = CT.FindAlertTauntSpell()
    if liveSpell then
        f.icon:SetTexture(AlertSpellTexture(liveSpell))
        f.icon:Show()
        f:Show()
        return
    end
    if named then
        f.icon:Show()
        f:Show()
        return
    end
    f:Hide()
end

function CT.ShowAlertLine(casterLabel, spellID, targetName)
    if AlertOpt("enabled") == false then
        CancelAlertLineTimer()
        if CT.alertLine then CT.alertLine:Hide() end
        return
    end
    if AlertPreviewing() then
        CT.RefreshAlertLine()
        return
    end
    if AlertUsesEngine() then return end
    local f = CT.StyleAlertLine()
    local verb = (KART.L and KART.L.CT_TAUNT_ALERT_VERB) or "Taunted"
    f.caster:SetText(AlertLineSafeText(casterLabel))
    f.verb:SetText(verb)
    f.icon:SetTexture(AlertSpellTexture(spellID))
    f.target:SetText(AlertLineSafeText(targetName))
    CT.StyleAlertLine()
    HideAlertAuras(f)
    SetAlertChromeShown(f, false)
    f.icon:Show()
    f:Show()
    if AlertPreviewing() then return end
    -- The engine registration already plays when it accepted the ids.
    -- This covers Forever and a client without AddAuraSound.
    local registered = CT.tauntSoundIds and #CT.tauntSoundIds > 0
    if AlertOpt("sound") == true and PlaySound and not registered then
        local kit = _G.SOUNDKIT
        PlaySound((kit and kit.RAID_WARNING) or 8959)
    end
    CancelAlertLineTimer()
    local dur = ALERT_LINE_DEFAULTS.duration
    if C_Timer and C_Timer.NewTimer then
        CT.alertLineTimer = C_Timer.NewTimer(dur, function()
            CT.alertLineTimer = nil
            if AlertPreviewing() then return end
            CT.RefreshAlertLine()
        end)
    end
end

-- ===== Taunt alert watcher -------------------------------------------------------------
-- Live icon: AuraContainer on target and boss1-8 (NS aura-list path).
-- UNIT_AURA / spellcast fill the Texture only when the engine is missing.
local ALERT_UNITS = {}
for i = 1, #ALERT_AURA_UNITS do
    ALERT_UNITS[ALERT_AURA_UNITS[i]] = true
end

-- Icon (Lua and engine) and sound share this gate.
function CT.ShouldShowAlert()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true then return false end
    if AlertOpt("enabled") ~= true then return false end
    return CT.InRaid()
end

local function AlertDestName(casterUnit)
    local tokens = { "target", "boss1", "boss2", "boss3", "boss4", "boss5", "boss6", "boss7", "boss8" }
    if casterUnit and not CT.IsSecret(casterUnit) then
        tokens[1] = casterUnit .. "target"
        tokens[#tokens + 1] = "target"
    end
    for i = 1, #tokens do
        local n = PublicString(UnitName(tokens[i]))
        if n ~= "" then return n end
    end
    return ""
end

local function ConsiderAlertAura(unit, aura)
    if not aura or CT.IsSecret(aura) then return end
    if not CT.IsTaunt(aura.spellId) then return end
    if CT.AlertHideOwn() and IsDefinitelyOwn(aura.sourceUnit) then return end
    -- Names are often secret in combat; the icon does not need them.
    local casterLabel = CT.AlertCasterLabel(aura.sourceUnit) or ""
    local targetName = PublicString(UnitName(unit))
    local id = aura.auraInstanceID
    if not CT.IsSecret(id) and id ~= nil and id == CT.lastAlertAuraId then return end
    if not CT.IsSecret(id) then CT.lastAlertAuraId = id end
    CT.ShowAlertLine(casterLabel, aura.spellId, targetName)
end

function CT.FindAlertTauntSpell()
    local fn = C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID
    if not fn then return nil end
    for i = 1, #ALERT_AURA_UNITS do
        local unit = ALERT_AURA_UNITS[i]
        for spellID in pairs(TAUNT_SPELLS) do
            local ok, aura = pcall(fn, unit, spellID)
            if ok and (CT.IsSecret(aura) or aura ~= nil) then
                local source
                if type(aura) == "table" and not CT.IsSecret(aura) then
                    local okSource, value = pcall(function() return aura.sourceUnit end)
                    if okSource then source = value end
                end
                if not (CT.AlertHideOwn() and IsDefinitelyOwn(source)) then
                    return spellID, source, unit
                end
            end
        end
    end
    return nil
end

function CT.OnUnitAura(unit, updateInfo)
    if not ALERT_UNITS[unit] then return end
    if not CT.ShouldShowAlert() then return end
    if AlertUsesEngine() then return end
    -- 12.1: addedAuras is a secret table in combat; ipairs throws ("got secret").
    -- Full updates omit addedAuras — still scan known taunt IDs.
    if updateInfo and not CT.IsSecret(updateInfo) then
        local added = updateInfo.addedAuras
        if type(added) == "table" and not CT.IsSecret(added) then
            pcall(function()
                for _, aura in ipairs(added) do
                    ConsiderAlertAura(unit, aura)
                end
            end)
        end
    end
    if CT.alertLine and CT.alertLine:IsShown() then return end
    local spellID, source, foundUnit = CT.FindAlertTauntSpell()
    if spellID then
        CT.ShowAlertLine(CT.AlertCasterLabel(source) or "", spellID, PublicString(UnitName(foundUnit or unit)))
    end
end

function CT.OnSpellcastSucceeded(unit, _, spellID)
    if AlertUsesEngine() then return end
    if CT.IsSecret(spellID) or not CT.IsTaunt(spellID) then return end
    if CT.AlertHideOwn() and CT.IsOwnSource(unit) then return end
    if not CT.ShouldShowAlert() then return end
    local casterLabel = CT.AlertCasterLabel(unit) or ""
    CT.ShowAlertLine(casterLabel, spellID, AlertDestName(unit))
end

-- Taunt debuffs sit on the enemy. Same tokens as the alert icon.
-- throttle 0: a swap is two taunts close together. The API allows 0 to 5 and
-- rejects anything else. Playback stops after five seconds on its own.
-- AddAuraSound has HasRestrictions (live UnitAuraDocumentation). KART holds it
-- in combat and while the KASC lock (encounter, challenge mode) is up, and
-- catches up at regen or when the lock lifts.
local TAUNT_SOUND_THROTTLE = 0
-- soundFileID is a file, not a sound kit. SOUNDKIT.RAID_WARNING is kit 8959.
-- wago.tools SoundKitEntry, build 12.1.7.71401, one row: ID 9400,
-- SoundKitID 8959, FileDataID 567397.
-- https://wago.tools/db2/SoundKitEntry?build=12.1.7.71401&filter[SoundKitID]=exact:8959
local TAUNT_SOUND_FILE = 567397

-- Same gate as the icon: module, alert switch, raid.
function CT.TauntSoundWanted()
    if not CT.ShouldShowAlert() then return false end
    return AlertOpt("sound") == true
end

function CT.ClearTauntSounds()
    local remove = C_UnitAuras and C_UnitAuras.RemoveAuraSound
    local ids = CT.tauntSoundIds
    local left = {}
    if ids and remove then
        for i = 1, #ids do
            local ok = pcall(remove, ids[i])
            if not ok then left[#left + 1] = ids[i] end
        end
    end
    if #left > 0 then
        -- The key goes too: "on" with leftover ids would skip every rebuild.
        CT.tauntSoundIds = left
        CT.tauntSoundKey = nil
        CT.pendingTauntSounds = true
        return
    end
    CT.tauntSoundIds = nil
    CT.tauntSoundKey = nil
    CT.pendingTauntSounds = nil
end

-- A refused remove keeps its id and the retry flag. No new set goes on top of
-- it, so a stuck id cannot double the sound.
function CT.SyncTauntSounds()
    if not CT.TauntSoundWanted() then
        CT.ClearTauntSounds()
        return
    end
    if CT.tauntSoundKey == "on" and CT.tauntSoundIds and #CT.tauntSoundIds > 0 then
        return
    end
    if InCombatLockdown() or (KASC and KASC.CommsRestricted and KASC.CommsRestricted()) then
        CT.pendingTauntSounds = true
        return
    end
    CT.ClearTauntSounds()
    if CT.tauntSoundIds then return end
    local add = C_UnitAuras and C_UnitAuras.AddAuraSound
    local triggers = Enum and Enum.UnitAuraSoundTrigger
    local trigger = triggers and triggers.Added
    if not add or trigger == nil then return end
    local ids = {}
    local units = CT.AlertWatchUnits()
    for i = 1, #units do
        local unit = units[i]
        for spellID, on in pairs(TAUNT_SPELLS) do
            if on then
                local ok, id = pcall(add, trigger, {
                    unitToken = unit,
                    spellID = spellID,
                    soundFileID = TAUNT_SOUND_FILE,
                    throttleSeconds = TAUNT_SOUND_THROTTLE,
                })
                if ok and type(id) == "number" then
                    ids[#ids + 1] = id
                end
            end
        end
    end
    if #ids == 0 then return end
    CT.tauntSoundIds = ids
    CT.tauntSoundKey = "on"
end

-- One listener per KASC. The newest load answers, so a test reload does not
-- stack listeners. Only a held registration syncs here.
if KASC and KASC.WhenChatOpens then
    local first = KASC._kartCtTauntSound == nil
    KASC._kartCtTauntSound = CT
    if first then
        KASC:WhenChatOpens(function()
            local ct = KASC._kartCtTauntSound
            if ct and ct.pendingTauntSounds and ct.SyncTauntSounds then ct.SyncTauntSounds() end
        end)
    end
end

function CT.RefreshAlertWatcher()
    if CT.events then
        local s = KART_Settings
        if s and s.ctModuleEnabled == true then
            CT.events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
            if AlertOpt("enabled") == true then
                CT.events:RegisterEvent("UNIT_AURA")
            else
                CT.events:UnregisterEvent("UNIT_AURA")
            end
        else
            CT.events:UnregisterEvent("UNIT_AURA")
            CT.events:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        end
    end
    CT.SyncTauntSounds()
end
