local addonName, KART = ...
KART.CT = KART.CT or {}
local CT = KART.CT

-- Co-tank roster, snapshot, and the live row events.
-- The row chrome is CoTankUI.lua. Taunt ask and the alert watcher are CoTankTaunt.lua.
-- The no-aggro hint is CoTankAggro.lua.
-- CT_ASK is registered in CoTankTaunt.lua at file load, whether or not the settings tab is open.
-- The row event frame is created in CT.Enable, which Core calls after every file has loaded.

-- ===== Instance filter --------------------------------------------------------------------
-- Raid only: a 5-man does not have a second tank. Arenas and BGs stay off separately.
local INSTANCE_OK = { raid = true }

-- The ask button uses the same raid-only set.
CT.INSTANCE_OK = INSTANCE_OK

-- ===== Group iteration --------------------------------------------------------------------
local function GroupUnits()
    local out = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            out[#out + 1] = "raid" .. i
        end
    elseif IsInGroup() then
        out[#out + 1] = "player"
        for i = 1, GetNumSubgroupMembers() do
            out[#out + 1] = "party" .. i
        end
    end
    return out
end

-- The alert names a pet's owner from the same group list.
CT.GroupUnits = GroupUnits

-- ===== Tank test --------------------------------------------------------------------------
-- Retail reads the assigned role. On WoW Forever a raid often sets no roles, so the raid's
-- Main Tank mark counts as well. Both calls are guarded: neither is measured on that client.
function CT.IsTankUnit(unit)
    if UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) == "TANK" then return true end
    if KART.IS_FOREVER and GetPartyAssignment then
        local ok, mainTank = pcall(GetPartyAssignment, "MAINTANK", unit)
        return ok and CT.SafeTruthy(mainTank, false) or false
    end
    return false
end

-- ===== Co-tank picker ---------------------------------------------------------------------
function CT.PickCoTank()
    for _, unit in ipairs(GroupUnits()) do
        if CT.SafeTruthy(UnitExists(unit), false)
            and CT.IsTankUnit(unit)
            and not CT.SafeTruthy(UnitIsUnit(unit, "player"), true) then
            return unit
        end
    end
end

-- ===== Visibility -------------------------------------------------------------------------
function CT.Invented()
    local ct = KART_Settings and KART_Settings.ct
    return ct and ct.testMode and true or false
end

function CT.ShouldShow()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true then return false end
    local _, instanceType = IsInInstance()
    if instanceType == "arena" or instanceType == "pvp" then return false end
    if KART.IsEditModeActive and KART.IsEditModeActive() and not INSTANCE_OK[instanceType] then
        return true
    end
    local ct = s.ct
    if ct and ct.testMode then return true end
    if ct and ct.locked == false and not INSTANCE_OK[instanceType] then
        return true
    end
    if not CT.IsTankUnit("player") then return false end
    if ct and ct.onlyInGroup ~= false and not IsInGroup() then return false end
    if (not ct or ct.onlyInInstance ~= false) and not INSTANCE_OK[instanceType] then
        return false
    end
    return CT.PickCoTank() ~= nil
end

-- ===== Snapshot ---------------------------------------------------------------------------
function CT.BlankSnapshot(snap)
    snap.name = nil
    snap.classFile = nil
    snap.health = 0
    snap.healthMax = 0
    snap.absorb = 0
    snap.healAbsorb = 0
    snap.dead = false
    snap.offline = false
    snap.inRange = true
    snap.unit = nil
    return snap
end

function CT.SafeTruthy(value, fallback)
    if _G.issecretvalue and issecretvalue(value) then
        return fallback
    end
    return value and true or false
end

function CT.IsSecret(value)
    return _G.issecretvalue and issecretvalue(value) == true
end

function CT.FillLiveSnapshot(unit, snap)
    snap.name = UnitName(unit)
    local _, classFile = UnitClass(unit)
    snap.classFile = classFile
    snap.unit = unit
    snap.health = UnitHealth(unit)
    snap.healthMax = UnitHealthMax(unit)
    snap.absorb = UnitGetTotalAbsorbs(unit)
    snap.healAbsorb = UnitGetTotalHealAbsorbs(unit)
    snap.dead = UnitIsDeadOrGhost(unit) and true or false
    snap.offline = not UnitIsConnected(unit)
    snap.inRange = CT.ReadInRange(unit)
    return snap
end

-- CompactUnitFrame: out of range only when the client checked and the unit is not in it.
-- Unchecked or secret returns count as in range.
function CT.ReadInRange(unit)
    local inRange, checkedRange = UnitInRange(unit)
    if CT.SafeTruthy(checkedRange, false) and not CT.SafeTruthy(inRange, true) then
        return false
    end
    return true
end

function CT.FillTestSnapshot(snap)
    CT.BlankSnapshot(snap)
    snap.name = "Testtank"
    snap.classFile = "DEATHKNIGHT"
    snap.healthMax = 50000
    snap.health = 40000
    snap.absorb = 3000
    snap.inRange = true
    snap.dead = false
    local state = CT.previewState
    if state == "oor" then
        snap.inRange = false
    elseif state == "dead" then
        snap.dead = true
        snap.health = 0
    elseif state == "offline" then
        snap.offline = true
    end
    if CT.PreviewSecrets() then
        local wrap = _G.secretwrap
        if type(wrap) == "function" then
            snap.health = CT.WrapSecret(snap.health)
            snap.healthMax = CT.WrapSecret(snap.healthMax)
            snap.absorb = CT.WrapSecret(snap.absorb)
        end
    end
    return snap
end

function CT.PreviewSecrets()
    local read = CT.CtSettings
    local ct = read and read()
    return ct and ct.previewSecrets == true
end

function CT.WrapSecret(value)
    local wrap = _G.secretwrap
    if type(wrap) ~= "function" then return value end
    local ok, wrapped = pcall(wrap, value)
    if ok and (CT.IsSecret(wrapped) or wrapped ~= nil) then return wrapped end
    return value
end

-- A secret table, or one whose contents are secret (issecrettable, ketho
-- FrameScriptDocumentation.lua:92), is not indexed: that can throw. type() is
-- safe on a secret (Blizzard Dump.lua.annotated.lua:308 calls it first).
local function SecretTable(a)
    if type(a) ~= "table" then return false end
    if CT.IsSecret(a) then return true end
    local probe = _G.issecrettable
    return type(probe) == "function" and probe(a) == true
end

local function CurveProbeKind(a, b)
    if SecretTable(a) then return "secret color" end
    if not CT.IsSecret(a) and a == nil then return "none" end
    if CT.IsSecret(a) then
        if CT.IsSecret(b) or b ~= nil then return "four" end
        return "one"
    end
    if type(a) == "table" and type(a.GetRGBA) == "function" then return "color" end
    if CT.IsSecret(b) or b ~= nil then return "four" end
    return "one"
end

-- Maintenance reading for /kart cotank. Prints kinds, never a secret value.
function CT.ProbeSecrets()
    local lines = {}
    local function add(text) lines[#lines + 1] = text end
    local health = UnitHealth and UnitHealth("player")
    add("player health secret " .. tostring(CT.IsSecret(health)))
    local curve = CT.HealthColorCurve and CT.HealthColorCurve({
        healthLow = { r = 1, g = 0, b = 0 },
        healthMid = { r = 1, g = 1, b = 0 },
        healthHigh = { r = 0, g = 1, b = 0 },
    })
    if not curve or not UnitHealthPercent then
        add("curve api missing")
    else
        local ok, a, b = pcall(UnitHealthPercent, "player", true, curve)
        if not ok then
            add("curve error")
        else
            add("curve " .. CurveProbeKind(a, b))
        end
    end
    if type(_G.secretwrap) ~= "function" then
        add("wrap missing")
    else
        add("wrap secret " .. tostring(CT.IsSecret(CT.WrapSecret(1))))
    end
    local n = CT.tauntSoundIds and #CT.tauntSoundIds or 0
    add("taunt sounds " .. tostring(n))
    for i = 1, #lines do
        print("KART " .. lines[i])
    end
    return lines
end

function CT.SetPreviewState(state)
    if state ~= "oor" and state ~= "dead" and state ~= "offline" then
        state = "ok"
    end
    CT.previewState = state
    CT.Refresh()
end

-- ===== Secure unit attribute -----------------------------------------------------------
function CT.ApplySecureUnit(frame, unit)
    if InCombatLockdown() then
        CT.pendingUnit = unit
        return "deferred"
    end
    CT.pendingUnit = nil
    frame:SetAttribute("unit", unit)
    return "applied"
end

function CT.OnRegenEnabled()
    if InCombatLockdown() then return end
    if CT.row then
        CT.row:SetAttribute("type1", "target")
    end
    if CT.pendingUnit and CT.row then
        CT.ApplySecureUnit(CT.row, CT.pendingUnit)
    end
    if CT.pendingUnparent and CT.row then
        CT.row:SetParent(UIParent)
        CT.pendingUnparent = nil
    end
    if CT.pendingHost then
        CT.pendingHost = nil
        CT.HostPreview()
    elseif CT.pendingRelease then
        CT.pendingRelease = nil
        CT.ReleasePreview()
    end
    CT.Refresh()
    if CT.SyncTauntSounds then CT.SyncTauntSounds() end
end

-- ===== Live unit events ---------------------------------------------------------------
local ROW_UNIT_EVENTS = {
    "UNIT_HEALTH",
    "UNIT_MAXHEALTH",
    "UNIT_ABSORB_AMOUNT_CHANGED",
    "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
    "UNIT_CONNECTION",
    "UNIT_IN_RANGE_UPDATE",
}

function CT.EventUnitMatchesWatched(eventUnit)
    if not CT.watchedUnit or not eventUnit then return false end
    if CT.SafeTruthy(UnitIsUnit(eventUnit, CT.watchedUnit), false) then return true end
    if CT.SafeTruthy(UnitIsUnit(eventUnit, "player"), false)
        and CT.SafeTruthy(UnitIsUnit(CT.watchedUnit, "player"), false) then
        return true
    end
    return false
end

function CT.SyncRowUnitEvents(row, unit)
    if not row then
        CT.watchedUnit = nil
        return
    end
    CT.watchedUnit = unit
    for _, event in ipairs(ROW_UNIT_EVENTS) do
        row:UnregisterEvent(event)
    end
    if not unit then return end
    for _, event in ipairs(ROW_UNIT_EVENTS) do
        if row.RegisterUnitEvent then
            row:RegisterUnitEvent(event, unit)
        end
    end
end

function CT.OnUnitEvent(event, eventUnit)
    if not CT.ShouldShow() then return end
    if eventUnit and not CT.EventUnitMatchesWatched(eventUnit) then return end
    CT.snap = CT.snap or {}
    if CT.Invented() then
        CT.FillTestSnapshot(CT.snap)
    else
        local unit = CT.watchedUnit or CT.PickCoTank()
        if unit then
            CT.FillLiveSnapshot(unit, CT.snap)
        else
            CT.BlankSnapshot(CT.snap)
            CT.snap.name = "No tanks in the group"
            CT.snap.health, CT.snap.healthMax = 1, 1
            CT.snap.inRange = true
        end
    end
    CT.Paint(CT.snap)
end

-- ===== Event wiring -----------------------------------------------------------------------
local CT_EVENTS = {
    "GROUP_ROSTER_UPDATE",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_ROLES_ASSIGNED",
    "PLAYER_TARGET_CHANGED",
}

function CT.OnRoster()
    CT.Refresh()
    -- The taunt sound follows the group switch.
    if CT.SyncTauntSounds then CT.SyncTauntSounds() end
end

function CT.OnInstance()
    CT.Refresh()
    if CT.SyncTauntSounds then CT.SyncTauntSounds() end
end

-- CoTankAggro.lua owns the body. The stub keeps Refresh safe when that file is absent.
function CT.RefreshAggro() end

function CT.Refresh()
    local combat = InCombatLockdown()
    if not CT.ShouldShow() then
        if CT.row then
            if combat then
                CT.pendingHide = true
            else
                CT.pendingHide = nil
                CT.SyncRowUnitEvents(CT.row, nil)
                CT.row:Hide()
            end
        end
        CT.RefreshAskButton()
        CT.RefreshPreview()
        CT.RefreshSwapLine()
        CT.RefreshAlertLine()
        CT.RefreshAggro()
        return
    end
    CT.pendingHide = nil
    if combat and not CT.row then
        CT.RefreshPreview()
        CT.RefreshAlertLine()
        CT.RefreshAggro()
        return
    end
    local row = CT.EnsureRow()
    local invented = CT.Invented()
    local unit = invented and nil or CT.PickCoTank()

    if not combat then
        row:Show()
        CT.ApplyLayout()
    end
    CT.SyncStripUnits(row, unit)

    CT.SyncRowUnitEvents(row, unit)

    CT.snap = CT.snap or {}
    CT.BlankSnapshot(CT.snap)
    if invented or (not unit and KART.IsEditModeActive and KART.IsEditModeActive()) then
        CT.FillTestSnapshot(CT.snap)
    elseif unit then
        CT.FillLiveSnapshot(unit, CT.snap)
    else
        CT.snap.name = "No tanks in the group"
        CT.snap.health, CT.snap.healthMax = 1, 1
        CT.snap.inRange = true
    end
    CT.Paint(CT.snap)
    CT.ApplySecureUnit(row, unit)
    if not combat then
        row:Show()
    end
    CT.RefreshAskButton()
    CT.RefreshPreview()
    CT.RefreshSwapLine()
    CT.RefreshAlertLine()
    CT.RefreshAggro()
    if KART.IsEditModeActive and KART.IsEditModeActive() and KART.RefreshEditModeChrome then
        KART.RefreshEditModeChrome()
    end
end

function CT.RefreshPreview()
    if not CT.hosted then return end
    if not KART_Settings or KART_Settings.ctModuleEnabled ~= true then
        if CT.previewRow then CT.previewRow:Hide() end
        return
    end
    local row = CT.EnsurePreviewRow()
    CT.LayoutRow(row, true)
    local snap = CT.BlankSnapshot({})
    CT.FillTestSnapshot(snap)
    CT.Paint(snap, row)
    row:Show()
end

function CT.HostPreview()
    if not KART_Settings or KART_Settings.ctModuleEnabled ~= true then
        CT.ReleasePreview()
        return
    end
    CT.pendingRelease = nil
    CT.pendingHost = nil
    CT.hosted = true
    CT.Refresh()
end

function CT.ReleasePreview()
    CT.pendingHost = nil
    CT.pendingRelease = nil
    CT.hosted = nil
    if CT.previewRow then
        CT.previewRow:Hide()
    end
    CT.Refresh()
end

function CT.OnSettingsTab(open)
    if open then
        CT.HostPreview()
    else
        CT.ReleasePreview()
    end
    if CT.UpdateFlyoutVisibility then CT.UpdateFlyoutVisibility() end
end

function CT.Disable()
    local combat = InCombatLockdown()
    CT.pendingHost = nil
    CT.pendingRelease = nil
    if combat then
        CT.pendingUnparent = true
        CT.hosted = nil
    else
        CT.hosted = nil
        CT.pendingUnparent = nil
        CT.pendingHide = nil
    end
    if CT.events then
        for _, event in ipairs(CT_EVENTS) do
            CT.events:UnregisterEvent(event)
        end
        CT.events:UnregisterEvent("UNIT_AURA")
        CT.events:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        CT.events:UnregisterEvent("PLAYER_REGEN_ENABLED")
    end
    if CT.row then
        CT.SyncRowUnitEvents(CT.row, nil)
        if not combat then
            CT.row:SetParent(UIParent)
            CT.row:Hide()
        else
            CT.pendingHide = true
        end
    end
    CT.watchedUnit = nil
    CT.pendingUnit = nil
    if CT.previewRow then
        CT.previewRow:Hide()
    end
    if CT.askBtn then
        CT.askBtn:Hide()
    end
    CT.HideAlertLine()
    if CT.ClearTauntSounds then CT.ClearTauntSounds() end
    CT.RefreshAggro()
end

function CT.SyncWidgets() -- luacheck: ignore 561
    if CT.SyncRootWidgets then CT.SyncRootWidgets() end
    local ct = KART_Settings and KART_Settings.ct
    if not ct then
        CT.Enable()
        return
    end

    local function setSlider(widget, value)
        if widget and widget.SetValue and value ~= nil then widget:SetValue(value) end
    end
    local function setChecked(widget, value)
        if widget and widget.SetChecked then widget:SetChecked(value) end
    end

    setChecked(KART.CbCtTestMode, ct.testMode)
    setChecked(KART.CbCtPreviewSecrets, ct.previewSecrets == true)
    setChecked(KART.CbCtLock, ct.locked)
    setChecked(KART.CbCtOnlyGroup, ct.onlyInGroup ~= false)
    setChecked(KART.CbCtOnlyInstance, ct.onlyInInstance ~= false)
    setSlider(KART.SldCtWidth, ct.width)
    setSlider(KART.SldCtHeight, ct.height)
    setSlider(KART.SldCtScale, (ct.scale or 1) * 100)
    setSlider(KART.SldCtRangeFade, (ct.rangeAlpha or 0.4) * 100)
    setSlider(KART.SldCtNameMax, ct.nameMaxLength)
    setChecked(KART.CbCtAbsorb, ct.absorbShow)
    setChecked(KART.CbCtHealAbsorb, ct.healAbsorbShow)
    setSlider(KART.SldCtHealthAlpha, (ct.healthAlpha or 1) * 100)
    setSlider(KART.SldCtTrackAlpha, (ct.trackAlpha or 0.4) * 100)
    setChecked(KART.CbCtGradient, ct.gradient == true)
    setSlider(KART.SldCtBgAlpha, (ct.bgAlpha or 0.92) * 100)
    setSlider(KART.SldCtBorderSize, ct.borderSize)
    setSlider(KART.SldCtAbsorbAlpha, (ct.absorbAlpha or 0.7) * 100)
    setSlider(KART.SldCtHealAbsorbAlpha, (ct.healAbsorbAlpha or 0.7) * 100)
    setChecked(KART.CbCtRangeFadeOn, ct.rangeFade ~= false)
    setSlider(KART.SldCtDeadFade, (ct.deadFade or 0.35) * 100)
    setSlider(KART.SldCtOfflineFade, (ct.offlineFade or 0.35) * 100)

    local tb = ct.targetBorder
    if tb then
        setChecked(KART.CbCtTargetBorder, tb.show)
        setSlider(KART.SldCtTargetBorderSize, tb.size)
    end

    local function syncStyle(w, st)
        if not w or not st then return end
        setChecked(w.show, st.show ~= false)
        setSlider(w.size, st.size)
        setChecked(w.classCb, st.classColor)
        setSlider(w.nudgeX, st.x)
        setSlider(w.nudgeY, st.y)
        if w.refreshOutline then w.refreshOutline() end
        if w.refreshAnchor then w.refreshAnchor() end
    end
    syncStyle(KART.CtNameTextWidgets, ct.nameStyle)
    syncStyle(KART.CtHealthTextWidgets, ct.healthStyle)

    local function syncStripExtra(extra, cfg)
        if not extra or not cfg then return end
        setSlider(extra.perRow, cfg.perRow)
        setSlider(extra.border, cfg.borderSize)
        setSlider(extra.nudgeX, cfg.x)
        setSlider(extra.nudgeY, cfg.y)
        setChecked(extra.swipe, cfg.swipe ~= false)
        setChecked(extra.countdown, cfg.countdown ~= false)
        setSlider(extra.cdSize, cfg.countdownSize)
        setChecked(extra.stacks, cfg.stacks ~= false)
        setSlider(extra.stSize, cfg.stacksSize)
    end
    syncStripExtra(KART.CtDebuffExtra, ct.debuffs)
    syncStripExtra(KART.CtBuffExtra, ct.buffs)

    local debuffs = ct.debuffs
    if debuffs then
        setChecked(KART.CbCtDebuffShow, debuffs.show)
        setChecked(KART.CbCtHideLongDuration, debuffs.hideLongDuration == true)
        setChecked(KART.CbCtHideFatigue, debuffs.hideFatigue ~= false)
        setSlider(KART.SldCtDebuffMax, debuffs.max)
        setSlider(KART.SldCtDebuffSize, debuffs.size)
        setSlider(KART.SldCtDebuffSpacing, debuffs.spacing)
    end

    local buffs = ct.buffs
    if buffs then
        setChecked(KART.CbCtBuffShow, buffs.show)
        setChecked(KART.CbCtHideLongBuffs, buffs.hideLongDuration ~= false)
        setSlider(KART.SldCtBuffMax, buffs.max)
        setSlider(KART.SldCtBuffSize, buffs.size)
        setSlider(KART.SldCtBuffSpacing, buffs.spacing)
    end

    local taunt = ct.taunt
    if taunt then
        setChecked(KART.CbCtTauntButton, taunt.button)
        setChecked(KART.CbCtTauntBtnLock, taunt.locked ~= false)
        setChecked(KART.CbCtTauntBtnGroup, taunt.buttonOnlyInGroup ~= false)
        setChecked(KART.CbCtTauntBtnRaid, taunt.buttonOnlyInRaid)
        setSlider(KART.SldCtTauntSize, taunt.size)
        if KART.EbCtTauntAsk and KART.EbCtTauntAsk.SetText then
            KART.EbCtTauntAsk:SetText(taunt.ask or "%n, please taunt!")
        end
        local a = taunt.alert or {}
        setSlider(KART.SldCtAlertFontSize, a.fontSize or 48)
        setChecked(KART.CbCtAlertEnabled, a.enabled == true)
        setChecked(KART.CbCtAlertHideOwn, a.hideOwn ~= false)
        setChecked(KART.CbCtAlertSound, a.sound == true)
        setChecked(KART.CbCtAlertTest, a.testMode == true)
        local sl = taunt.swapLine or {}
        setSlider(KART.SldCtSwapDuration, sl.duration or 3)
        setSlider(KART.SldCtSwapFontSize, sl.fontSize or 24)
        setChecked(KART.CbCtSwapEnabled, sl.enabled ~= false)
        setChecked(KART.CbCtSwapTest, sl.testMode == true)
        setChecked(KART.CbCtSwapOutline, sl.outline ~= false)
        if KART.BtnCtSwapFont and KART.BtnCtSwapFont.text then
            local fontName = sl.fontName or (KART_Settings and KART_Settings.fontName) or "Friz Quadrata"
            KART.BtnCtSwapFont.text:SetText((KART.L and KART.L.BTN_FONT_PREFIX or "Font: ") .. fontName)
        end
        if KART.RefreshSwapSoundChips then KART.RefreshSwapSoundChips() end
        if KART.CtSwapColorPreview and sl.color then
            local c = sl.color
            KART.CtSwapColorPreview:SetColorTexture(c.r or 1, c.g or 0.82, c.b or 0, 1)
        end
    end

    local aggro = ct.aggro or {}
    setChecked(KART.CbCtAggroEnabled, aggro.enabled == true)
    setSlider(KART.SldCtAggroSize, aggro.fontSize or 32)

    if KART.RefreshCtGradientSwatches then KART.RefreshCtGradientSwatches() end
    CT.Enable()
end

function CT.Enable()
    if KART_Settings.ctModuleEnabled ~= true then
        CT.Disable()
        return
    end
    if not CT.events then
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function(_, event, ...)
            if event == "PLAYER_REGEN_ENABLED" then
                CT.OnRegenEnabled()
            elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" then
                CT.OnRoster()
            elseif event == "PLAYER_ENTERING_WORLD" then
                CT.OnInstance()
            elseif event == "PLAYER_TARGET_CHANGED" then
                CT.Refresh()
            elseif event == "UNIT_AURA" then
                CT.OnUnitAura(...)
            elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
                CT.OnSpellcastSucceeded(...)
            end
        end)
        CT.events = f
    end
    for _, event in ipairs(CT_EVENTS) do
        CT.events:RegisterEvent(event)
    end
    CT.RefreshAlertWatcher()
    CT.Refresh()
    CT.RefreshAuraEngineNote()
end
