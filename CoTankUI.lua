local addonName, KART = ...
local CT = KART.CT
local LSM = LibStub("LibSharedMedia-3.0", true)
local KAUI = LibStub("KAUI-1.0")
local KAUtil = LibStub("KAUtil-1.0")

-- Row chrome, aura strips, layout, and paint. CoTank.lua loads first and owns KART.CT.
-- The alert line reuses the strip helpers through CT. They are assigned here at file load.

local DEFAULT_HEALTH_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

-- ===== Row chrome -------------------------------------------------------------------------
local CT_LAYOUT_DEFAULTS = {
    point = "CENTER", relativePoint = "CENTER", x = 0, y = 200,
    width = 220, height = 36, scale = 1,
    absorbShow = true, healAbsorbShow = true,
    nameMaxLength = 12, healthText = "both", healthColor = "class",
    healthCustom = { r = 0.2, g = 0.8, b = 0.2 },
    healthHigh = { r = 0.2, g = 0.8, b = 0.2 },
    healthMid  = { r = 0.9, g = 0.8, b = 0.2 },
    healthLow  = { r = 0.8, g = 0.2, b = 0.2 },
    healthFill = "right",
    healthTexture = DEFAULT_HEALTH_TEXTURE,
    gradient = false,
    gradientFrom = { r = 0.2, g = 0.8, b = 0.2 },
    gradientTo = { r = 0.8, g = 0.2, b = 0.2 },
    healthAlpha = 1, trackAlpha = 0.4,
    bgColor = { r = 0.06, g = 0.07, b = 0.08 },
    bgAlpha = 0.92,
    borderSize = 1,
    borderColor = { r = 0, g = 0, b = 0 },
    absorbColor = { r = 0.4, g = 0.85, b = 0.85 },
    absorbAlpha = 0.7,
    healAbsorbColor = { r = 0.6, g = 0.2, b = 0.8 },
    healAbsorbAlpha = 0.7,
    rangeFade = true,
    rangeAlpha = 0.4,
    deadFade = 0.35,
    offlineFade = 0.35,
}

local NAME_STYLE_DEFAULTS = {
    show = true, size = 0, classColor = false, outline = "OUTLINE",
    anchor = "LEFT", x = 6, y = 0,
    color = { r = 1, g = 1, b = 1 },
}
local HEALTH_STYLE_DEFAULTS = {
    show = true, size = 0, classColor = false, outline = "OUTLINE",
    anchor = "RIGHT", x = -6, y = 0,
    color = { r = 1, g = 1, b = 1 },
}
local TARGET_BORDER_DEFAULTS = {
    show = false, size = 2,
    color = { r = 1, g = 0.85, b = 0.2 },
}

local function ColorRGB(c, fallback)
    c = c or fallback
    if not c then return 1, 1, 1 end
    return c.r or 1, c.g or 1, c.b or 1
end

local function Nested(ct, key, defaults)
    local t = ct and ct[key]
    if type(t) ~= "table" then return defaults end
    return t
end

local function CtSettings()
    local s = KART_Settings
    if not s or not s.ct then return nil end
    return s.ct
end

-- TauntCfg reads the same ct table.
CT.CtSettings = CtSettings

local function CtOrDefault(key)
    local ct = CtSettings()
    if ct and ct[key] ~= nil then return ct[key] end
    return CT_LAYOUT_DEFAULTS[key]
end

local function Lerp(a, b, t)
    return a + (b - a) * t
end

local function TruncateName(name, maxLen)
    if not name then return "" end
    maxLen = maxLen or 12
    if #name <= maxLen then return name end
    return name:sub(1, maxLen)
end

local function FormatHealthText(snap, ct)
    if CT.IsSecret(snap.health) or CT.IsSecret(snap.healthMax) then
        return ""
    end
    local health = snap.health or 0
    local max = snap.healthMax or 0
    local pct = max > 0 and math.floor(health / max * 100 + 0.5) or 0
    local mode = (ct and ct.healthText) or "both"
    if mode == "percent" then
        return pct .. "%"
    elseif mode == "current" then
        return tostring(math.floor(health + 0.5))
    elseif mode == "deficit" then
        local missing = math.max(0, math.floor((max - health) + 0.5))
        return tostring(missing)
    end
    return tostring(math.floor(health + 0.5)) .. " / " .. pct .. "%"
end

CT.FormatHealthText = FormatHealthText

local function HealthApis()
    return UnitHealthPercent and UnitHealth and UnitHealthMissing
        and AbbreviateNumbers
        and C_StringUtil and C_StringUtil.RoundToNearestString
        and CurveConstants and CurveConstants.ScaleTo100
end

-- Secret numbers cannot be divided. The unit APIs return strings the font
-- may take. The format string holds the slash and the percent sign.
function CT.ApplyHealthText(fs, snap, ct)
    if not fs or not snap then return end
    local unit = snap.unit
    if unit and HealthApis() and fs.SetFormattedText then
        local mode = (ct and ct.healthText) or "both"
        local ok = pcall(function()
            local pct = C_StringUtil.RoundToNearestString(
                UnitHealthPercent(unit, true, CurveConstants.ScaleTo100))
            if mode == "percent" then
                fs:SetFormattedText("%s%%", pct)
            elseif mode == "current" then
                fs:SetFormattedText("%s", AbbreviateNumbers(UnitHealth(unit, true)))
            elseif mode == "deficit" then
                fs:SetFormattedText("%s", AbbreviateNumbers(UnitHealthMissing(unit, true)))
            else
                fs:SetFormattedText("%s / %s%%", AbbreviateNumbers(UnitHealth(unit, true)), pct)
            end
        end)
        if ok then return end
    end
    if fs.SetText then fs:SetText(FormatHealthText(snap, ct)) end
end

local function HealthBarColor(snap, ct)
    local mode = (ct and ct.healthColor) or "class"
    if mode == "health" and (CT.IsSecret(snap.health) or CT.IsSecret(snap.healthMax)) then
        mode = "class"
    end
    if mode == "class" then
        local r, g, b = KAUtil.ClassColor(snap.classFile)
        if r then return r, g, b end
        return 0.5, 0.5, 0.5
    elseif mode == "custom" then
        local c = (ct and ct.healthCustom) or CT_LAYOUT_DEFAULTS.healthCustom
        return c.r, c.g, c.b
    end
    local health = snap.health or 0
    local max = snap.healthMax or 1
    if max <= 0 then max = 1 end
    local pct = health / max
    local low = (ct and ct.healthLow) or CT_LAYOUT_DEFAULTS.healthLow
    local mid = (ct and ct.healthMid) or CT_LAYOUT_DEFAULTS.healthMid
    local high = (ct and ct.healthHigh) or CT_LAYOUT_DEFAULTS.healthHigh
    if pct >= 0.5 then
        local t = (pct - 0.5) * 2
        return Lerp(mid.r, high.r, t), Lerp(mid.g, high.g, t), Lerp(mid.b, high.b, t)
    end
    local t = pct * 2
    return Lerp(low.r, mid.r, t), Lerp(low.g, mid.g, t), Lerp(low.b, mid.b, t)
end

local healthCurve, healthCurveKey

local function StopKey(c)
    c = c or {}
    return tostring(c.r) .. ":" .. tostring(c.g) .. ":" .. tostring(c.b)
end

-- One curve per low/mid/high change. Evaluate is untainted-only, so the
-- curve is handed to UnitHealthPercent and never run on a secret number.
function CT.HealthColorCurve(ct)
    if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor
        and Enum and Enum.LuaCurveType) then
        return nil
    end
    local low = (ct and ct.healthLow) or CT_LAYOUT_DEFAULTS.healthLow
    local mid = (ct and ct.healthMid) or CT_LAYOUT_DEFAULTS.healthMid
    local high = (ct and ct.healthHigh) or CT_LAYOUT_DEFAULTS.healthHigh
    local key = StopKey(low) .. "|" .. StopKey(mid) .. "|" .. StopKey(high)
    if healthCurve and healthCurveKey == key then return healthCurve end
    local curve = C_CurveUtil.CreateColorCurve()
    if not curve or not curve.SetType or not curve.AddPoint then return nil end
    curve:SetType(Enum.LuaCurveType.Linear)
    local function point(x, c)
        curve:AddPoint(x, CreateColor(c.r or 1, c.g or 1, c.b or 1, 1))
    end
    point(0, low)
    point(0.5, mid)
    point(1, high)
    healthCurve = curve
    healthCurveKey = key
    return curve
end

-- UnitHealthPercent with a color curve is one color object or four components.
-- A lone number is a percent, not a color.
function CT.PaintCurveColor(bar, a, b, c, d)
    -- IsSecret before any nil compare: equality on a secret throws.
    if not bar or (not CT.IsSecret(a) and a == nil) then return false end
    if not CT.IsSecret(a) and type(a) == "table" and type(a.GetRGBA) == "function" then
        bar:SetStatusBarColor(a:GetRGBA())
        return true
    end
    if not CT.IsSecret(b) and b == nil then return false end
    local alpha = 1
    if CT.IsSecret(d) or d ~= nil then alpha = d end
    bar:SetStatusBarColor(a, b, c, alpha)
    return true
end

function CT.ApplyHealthBarColor(bar, snap, ct)
    if not bar or not snap then return end
    local mode = (ct and ct.healthColor) or "class"
    local unit = snap.unit
    local curve = mode == "health" and unit and CT.HealthColorCurve(ct)
    if curve and UnitHealthPercent then
        local ok, a, b, c, d = pcall(UnitHealthPercent, unit, true, curve)
        if ok and CT.PaintCurveColor(bar, a, b, c, d) then return end
    end
    local r, g, b = HealthBarColor(snap, ct)
    bar:SetStatusBarColor(r, g, b, 1)
end

local function EnsureFillTex(bar)
    if not bar.kartFillTex then
        bar.kartFillTex = bar:CreateTexture(nil, "ARTWORK")
        bar:SetStatusBarTexture(bar.kartFillTex)
    end
    return bar.kartFillTex
end

local function InitStatusBarFill(bar)
    local tex = EnsureFillTex(bar)
    tex:SetColorTexture(1, 1, 1, 1)
end

local function ResolveHealthTexturePath(ct)
    local key = (ct and ct.healthTexture) or CT_LAYOUT_DEFAULTS.healthTexture
    if type(key) == "string" and (key:find("\\") or key:find("/")) then
        return key
    end
    if LSM then
        local fetched = LSM:Fetch("statusbar", key)
        if fetched then return fetched end
    end
    return DEFAULT_HEALTH_TEXTURE
end

local function ApplyHealthGradient(bar, ct, fillAlpha)
    local tex = bar and bar.kartFillTex
    if not tex or not tex.SetGradient or not CreateColor then return false end
    local from = (ct and ct.gradientFrom) or CT_LAYOUT_DEFAULTS.gradientFrom
    local to = (ct and ct.gradientTo) or CT_LAYOUT_DEFAULTS.gradientTo
    local fr, fg, fb = ColorRGB(from)
    local tr, tg, tb = ColorRGB(to)
    local a = fillAlpha
    if a == nil then a = (ct and ct.healthAlpha) or CtOrDefault("healthAlpha") or 1 end
    local fill = (ct and ct.healthFill) or CtOrDefault("healthFill")
    local orient = (fill == "up" or fill == "down") and "VERTICAL" or "HORIZONTAL"
    return pcall(tex.SetGradient, tex, orient, CreateColor(fr, fg, fb, a), CreateColor(tr, tg, tb, a))
end

local function ApplyBarFillTexture(bar, ct, allowGradient)
    if not bar then return end
    local tex = EnsureFillTex(bar)
    local path = ResolveHealthTexturePath(ct)
    bar.kartGradientActive = false
    if allowGradient and ct and ct.gradient then
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        bar.kartGradientActive = ApplyHealthGradient(bar, ct, 1) and true or false
        if not bar.kartGradientActive then
            tex:SetTexture(path)
        end
    else
        tex:SetTexture(path)
    end
end

local function ApplyBarTextures(row, ct)
    ct = ct or CtSettings() or {}
    ApplyBarFillTexture(row.health, ct, true)
    ApplyBarFillTexture(row.absorbBar, ct, false)
end

local function AddEdgeSet(row, key, layer, texParent)
    local edges = {}
    texParent = texParent or row
    local function edge(p1, p2, w, h)
        local tex = texParent:CreateTexture(nil, layer)
        tex:SetColorTexture(0, 0, 0, 1)
        tex:SetPoint(p1, row, p1, 0, 0)
        tex:SetPoint(p2, row, p2, 0, 0)
        if w then tex:SetWidth(w) end
        if h then tex:SetHeight(h) end
        edges[#edges + 1] = { tex = tex, p1 = p1, p2 = p2, isWidth = w ~= nil }
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    row[key] = edges
end

local function StyleEdgeSet(edges, size, r, g, b, shown)
    if not edges then return end
    if size < 0 then size = 0 end
    for _, e in ipairs(edges) do
        e.tex:SetColorTexture(r, g, b, 1)
        if e.isWidth then e.tex:SetWidth(size) else e.tex:SetHeight(size) end
        if shown and size > 0 then e.tex:Show() else e.tex:Hide() end
    end
end

local function ApplyBarFill(bar, fill)
    if not bar then return end
    if fill == "up" or fill == "down" then
        if bar.SetOrientation then bar:SetOrientation("VERTICAL") end
        if bar.SetReverseFill then bar:SetReverseFill(fill == "down") end
    else
        if bar.SetOrientation then bar:SetOrientation("HORIZONTAL") end
        if bar.SetReverseFill then bar:SetReverseFill(fill == "left") end
    end
end

local function ContentFontPath()
    local ui = KART.UI
    if ui and type(ui.lastFont) == "string" and ui.lastFont ~= "" then
        return ui.lastFont
    end
    return "Fonts\\FRIZQT__.TTF"
end

-- The ask button uses the row's content font.
CT.ContentFontPath = ContentFontPath

local function ApplyLabel(fs, row, style, defaults, snap)
    if not fs then return end
    style = style or defaults
    if style.show == false then
        fs:Hide()
        return
    end
    fs:Show()
    local size = style.size or 0
    if size <= 0 then size = 12 end
    local outline = style.outline or "OUTLINE"
    if outline == "NONE" then outline = "" end
    if fs.SetFont then fs:SetFont(ContentFontPath(), size, outline) end
    local r, g, b
    if style.classColor and snap and snap.classFile then
        r, g, b = KAUtil.ClassColor(snap.classFile)
    end
    if not r then
        r, g, b = ColorRGB(style.color, defaults.color)
    end
    if fs.SetTextColor then fs:SetTextColor(r, g, b, 1) end
    local anchor = style.anchor or defaults.anchor or "LEFT"
    fs:ClearAllPoints()
    fs:SetPoint(anchor, row, anchor, style.x or defaults.x or 0, style.y or defaults.y or 0)
end

local function BuildRowChrome(row)
    if row.SetClipsChildren then row:SetClipsChildren(false) end

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.07, 0.08, 0.92)
    row.bg = bg

    AddEdgeSet(row, "borderEdges", "BORDER")

    -- Both absorb bars hang on the end of the health fill (PlaceAbsorbBars) and may be longer
    -- than the room left there. This frame cuts them at the row's edge.
    local clip = CreateFrame("Frame", nil, row)
    clip:SetPoint("TOPLEFT", row, "TOPLEFT", 1, -1)
    clip:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -1, 1)
    if clip.SetClipsChildren then clip:SetClipsChildren(true) end

    local absorbBar = CreateFrame("StatusBar", nil, clip)
    InitStatusBarFill(absorbBar)
    row.absorbBar = absorbBar

    local health = CreateFrame("StatusBar", nil, row)
    health:SetAllPoints(clip)
    -- On the clip frame, so the track lies under the shield and does not darken it.
    local healthBg = clip:CreateTexture(nil, "BACKGROUND")
    healthBg:SetAllPoints()
    InitStatusBarFill(health)
    row.health = health
    row.healthBg = healthBg
    if absorbBar.GetFrameLevel and health.SetFrameLevel then
        health:SetFrameLevel((absorbBar:GetFrameLevel() or 1) + 1)
    end

    local healAbsorbBar = CreateFrame("StatusBar", nil, clip)
    InitStatusBarFill(healAbsorbBar)
    if healAbsorbBar.SetFrameLevel then
        healAbsorbBar:SetFrameLevel((health:GetFrameLevel() or 1) + 1)
    end
    row.healAbsorbBar = healAbsorbBar

    local overlay = CreateFrame("Frame", nil, row)
    overlay:SetAllPoints()
    if overlay.SetFrameLevel then
        overlay:SetFrameLevel((health:GetFrameLevel() or 1) + 5)
    end
    if overlay.SetClipsChildren then overlay:SetClipsChildren(false) end
    row.overlay = overlay

    AddEdgeSet(row, "targetEdges", "OVERLAY", overlay)

    if row.SetClampedToScreen then row:SetClampedToScreen(true) end

    local nameText = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameText:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.nameText = nameText

    local healthText = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    healthText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.healthText = healthText
end

function CT.EnsureRow()
    if CT.row and CT.row.GetWidth then return CT.row end
    CT.row = nil

    local row = CreateFrame("Button", "KART_CoTankFrame", UIParent, "SecureUnitButtonTemplate")
    row:RegisterForClicks("LeftButtonUp")
    if not InCombatLockdown() then
        row:SetAttribute("type1", "target")
    end
    BuildRowChrome(row)

    row:SetMovable(true)
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function(self)
        local ct = CtSettings()
        local editMode = KART.IsEditModeActive and KART.IsEditModeActive()
        if ct and (not ct.locked or editMode) and not InCombatLockdown() then
            self._kartMoving = true
            self:StartMoving()
            if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
        end
    end)
    row:SetScript("OnDragStop", function(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        if not self._kartMoving then return end
        self._kartMoving = nil
        self:StopMovingOrSizing()
        local point, _, relativePoint, xOfs, yOfs = self:GetPoint()
        local s = KART_Settings
        if not s then return end
        s.ct = s.ct or {}
        s.ct.point = point
        s.ct.relativePoint = relativePoint
        s.ct.x = xOfs
        s.ct.y = yOfs
    end)

    row:SetScript("OnEvent", function(_, event, eventUnit)
        CT.OnUnitEvent(event, eventUnit)
    end)

    CT.row = row
    if KART.RegisterEditModeFrame then
        KART.RegisterEditModeFrame(row, "EDIT_MODE_LABEL_COTANK")
    end
    return row
end

-- The row is a secure button, so its move has to end before the lockdown. Core calls this
-- on PLAYER_REGEN_DISABLED, like KART.EndRaidleadBarDrag.
function CT.EndRowDrag()
    local row = CT.row
    if row and row._kartMoving then row:GetScript("OnDragStop")(row) end
end

function CT.EnsurePreviewRow()
    if CT.previewRow and CT.previewRow.GetWidth then return CT.previewRow end
    local slot = KART.CtPreviewSlot
    local row = CreateFrame("Frame", "KART_CoTankPreview", slot or UIParent)
    if row.EnableMouse then row:EnableMouse(false) end
    BuildRowChrome(row)
    CT.previewRow = row
    return row
end

-- ===== Aura strips -------------------------------------------------------------------------
local STRIP_DEFAULTS = {
    debuffs = { show = true, max = 8, size = 28, spacing = 6, perRow = 8,
                anchor = "TOPLEFT", growth = "right", x = 0, y = 4,
                borderSize = 1, borderColor = { r = 0, g = 0, b = 0 },
                swipe = true, countdown = true, countdownSize = 0,
                stacks = true, stacksSize = 0,
                hideLongDuration = false, hideFatigue = true },
    buffs   = { show = true, max = 6, size = 18, spacing = 1, perRow = 6,
                anchor = "BOTTOMRIGHT", growth = "left", x = 0, y = -4,
                borderSize = 1, borderColor = { r = 0, g = 0, b = 0 },
                swipe = true, countdown = true, countdownSize = 0,
                stacks = true, stacksSize = 0,
                hideLongDuration = true },
}

-- v1 shipped 22px / 1px gap. Factory profiles still on those numbers move to 28 / 4
-- at schema 2, then the factory 4px gap becomes 6px at schema 3. A custom size or
-- gap is left alone. Schema 4 only stamps the version so old profiles still land on 4.
function CT.MigrateProfile(ct)
    if type(ct) ~= "table" then return end
    local v = tonumber(ct.schemaVersion) or 1
    if v < 2 then
        local d = ct.debuffs
        if type(d) == "table" then
            if d.size == 22 then d.size = 28 end
            if d.spacing == 1 then d.spacing = 4 end
        end
        ct.schemaVersion = 2
        v = 2
    end
    if v < 3 then
        local d = ct.debuffs
        if type(d) == "table" and d.spacing == 4 then d.spacing = 6 end
        ct.schemaVersion = 3
        v = 3
    end
    if v < 4 then
        ct.schemaVersion = 4
    end
end

-- Bloodlust/Heroism downs and the Time Warp / Drums equivalents. Spell IDs are game facts,
-- not copied from another addon. Used when hideFatigue is on.
CT.FATIGUE_SPELL_IDS = {
    [57723] = true, -- Exhaustion (Heroism)
    [390435] = true, -- Exhaustion
    [57724] = true, -- Sated (Bloodlust)
    [80354] = true, -- Temporal Displacement (Time Warp)
    [95809] = true, -- Insanity (Drums)
    [264689] = true, -- Fatigued
    [160455] = true, -- Fatigued
}

-- Tank personal defensives and healer externals that land on the co-tank.
-- Per-patch maintenance, same class as GOOD_ENCHANTS: a new ID is drift, not a
-- code defect. Intentionally omitted: short armor stacks (Ironfur, Shield Block,
-- Demon Spikes, Bone Shield, Shuffle), self-hots (Rejuvenation, Enveloping Mist),
-- and absorbs that fire every few seconds (Power Word: Shield, Earth Shield).
CT.BUFF_SPELL_IDS = {
    -- Warrior
    [871]    = true, -- Shield Wall
    [12975]  = true, -- Last Stand
    [97463]  = true, -- Rallying Cry
    [23920]  = true, -- Spell Reflection
    [190456] = true, -- Ignore Pain
    [107574] = true, -- Avatar
    -- Paladin
    [31850]  = true, -- Ardent Defender
    [86659]  = true, -- Guardian of Ancient Kings
    [642]    = true, -- Divine Shield
    [498]    = true, -- Divine Protection
    [389539] = true, -- Sentinel
    [387174] = true, -- Eye of Tyr
    [204018] = true, -- Blessing of Spellwarding
    [1022]   = true, -- Blessing of Protection
    [6940]   = true, -- Blessing of Sacrifice
    [31821]  = true, -- Aura Mastery
    [148039] = true, -- Barrier of Faith
    -- Death Knight
    [48792]  = true, -- Icebound Fortitude
    [55233]  = true, -- Vampiric Blood
    [48707]  = true, -- Anti-Magic Shell
    [81256]  = true, -- Dancing Rune Weapon
    [219809] = true, -- Tombstone
    [49039]  = true, -- Lichborne
    [194679] = true, -- Rune Tap
    [145629] = true, -- Anti-Magic Zone
    [114556] = true, -- Purgatory
    [194844] = true, -- Bonestorm
    -- Demon Hunter
    [187827] = true, -- Metamorphosis
    [209426] = true, -- Darkness
    [209261] = true, -- Last Resort
    [263648] = true, -- Soul Barrier
    -- Monk
    [120954] = true, -- Fortifying Brew
    [243435] = true, -- Fortifying Brew
    [122278] = true, -- Dampen Harm
    [122783] = true, -- Diffuse Magic
    [322507] = true, -- Celestial Brew
    [132578] = true, -- Invoke Niuzao
    [115176] = true, -- Zen Meditation
    [116849] = true, -- Life Cocoon
    -- Druid
    [22812]  = true, -- Barkskin
    [61336]  = true, -- Survival Instincts
    [22842]  = true, -- Frenzied Regeneration
    [102558] = true, -- Incarnation: Guardian of Ursoc
    [200851] = true, -- Rage of the Sleeper
    [204066] = true, -- Lunar Beam
    [50334]  = true, -- Berserk
    [102342] = true, -- Ironbark
    [102351] = true, -- Cenarion Ward
    [102352] = true, -- Cenarion Ward (HoT)
    -- Priest
    [33206]  = true, -- Pain Suppression
    [47788]  = true, -- Guardian Spirit
    [81782]  = true, -- Power Word: Barrier
    [108968] = true, -- Void Shift
    -- Shaman
    [98007]  = true, -- Spirit Link Totem
    [325174] = true, -- Spirit Link Totem
    [201633] = true, -- Earthen Wall Totem
    [207498] = true, -- Ancestral Protection Totem
    [207495] = true, -- Ancestral Protection
    -- Evoker
    [357170] = true, -- Time Dilation
    [370537] = true, -- Stasis
    [370562] = true, -- Stasis
    [374227] = true, -- Zephyr
    [370888] = true, -- Twin Guardian
}

-- WoW Forever: the vanilla defensives, one id per rank. The retail ids above never occur
-- there, so they can stay in the table.
if KART.IS_FOREVER then
    for _, id in ipairs({
        871,                    -- Warrior: Shield Wall
        12976,                  -- Warrior: Last Stand (buff)
        642, 1020,              -- Paladin: Divine Shield
        498, 5573,              -- Paladin: Divine Protection
        1022, 5599, 10278,      -- Paladin: Blessing of Protection
        6940, 20729,            -- Paladin: Blessing of Sacrifice
        22812,                  -- Druid: Barkskin
        22842, 22895, 22896,    -- Druid: Frenzied Regeneration
        23725,                  -- Lifegiving Gem: Gift of Life
    }) do
        CT.BUFF_SPELL_IDS[id] = true
    end
end

-- AuraContainer candidateFilters for a strip. Debuffs can hide 5-minute+ auras and BL downs.
function CT.CandidateFilters(kind, cfg)
    local filters = {}
    if not cfg then return filters end
    -- maxDuration is the aura's base duration. Food, flask, Well Fed and raid
    -- buffs are ~1h; tank defensives are seconds. HELPFUL|PLAYER is the wrong
    -- cut: it would drop the co-tank's own Shield Wall.
    if kind == "debuffs" then
        -- NPC/boss auras only. Player-applied HARMFUL includes the Guardian
        -- Well-Honed Instincts ICD (90s cheat-death lockout), not raid debuffs.
        filters.isFromPlayerOrPlayerPet = false
        if cfg.hideLongDuration then
            filters.maxDuration = 300
        end
        if cfg.hideFatigue ~= false then
            filters.excludeSpellIDs = CT.FATIGUE_SPELL_IDS
        end
    elseif kind == "buffs" then
        filters.includeSpellIDs = CT.BUFF_SPELL_IDS
        if cfg.hideLongDuration ~= false then
            filters.maxDuration = 300
        end
    end
    return filters
end

local AURA_ENGINE_AVAILABLE

local function StripCfg(kind)
    local ct = CtSettings() or {}
    local cfg = ct[kind]
    local def = STRIP_DEFAULTS[kind]
    if not cfg then return def end
    local out = {}
    for k, v in pairs(def) do
        if cfg[k] ~= nil then out[k] = cfg[k] else out[k] = v end
    end
    for k, v in pairs(cfg) do
        if out[k] == nil then out[k] = v end
    end
    return out
end

local AURA_ADDON = "Blizzard_AuraContainer"
local AURA_TEMPLATE = "CustomAuraContainerTemplate"

-- The alert line builds its AuraContainers from the same template.
CT.AURA_TEMPLATE = AURA_TEMPLATE

-- BuffFrame's AuraContainerTemplate OnLoad is forbidden to addons. The Midnight
-- AuraContainer widget is legal with CustomAuraContainerTemplate after the
-- Blizzard_AuraContainer addon is loaded — that is the same path nameplates
-- and other addons use. A bare CreateFrame("AuraContainer") has no groups
-- and paints nothing.
local function EnsureAuraAddon()
    if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(AURA_ADDON) then
        return true
    end
    if C_AddOns and C_AddOns.LoadAddOn then
        local loaded = C_AddOns.LoadAddOn(AURA_ADDON)
        return loaded and true or false
    end
    return false
end

-- The alert line loads the same addon before it creates a container.
CT.EnsureAuraAddon = EnsureAuraAddon

local function AuraEngineFrame(frame)
    if not frame or not frame.AddAuraGroup then return false end
    if frame.GetObjectType then
        local ok, ty = pcall(frame.GetObjectType, frame)
        if ok and ty == "AuraContainer" then return true end
    end
    -- Templated widgets on some builds report as Frame; the addon load is the other proof.
    -- The harness answers every method via __index, so AddAuraGroup alone is not enough.
    return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(AURA_ADDON) and true or false
end

-- The alert line checks a container the same way the strips do.
CT.AuraEngineFrame = AuraEngineFrame

function CT.AuraEngineAvailable()
    if AURA_ENGINE_AVAILABLE ~= nil then return AURA_ENGINE_AVAILABLE end
    -- No template without the addon. Do not CreateFrame here: WoW cannot destroy frames, and
    -- Refresh calls this often. Leave uncached so a later LoadAddOn can still succeed.
    if not EnsureAuraAddon() then return false end
    local ok, frame = pcall(CreateFrame, "AuraContainer", nil, UIParent, AURA_TEMPLATE)
    local live = ok and AuraEngineFrame(frame)
    if frame and frame.Hide then pcall(frame.Hide, frame) end
    AURA_ENGINE_AVAILABLE = live and true or false
    return AURA_ENGINE_AVAILABLE
end

function CT.AuraEngineNoteText()
    local L = KART.L or {}
    if KART.IS_FOREVER then return L.SET_CT_AURA_ENGINE_FOREVER or "" end
    return L.SET_CT_AURA_ENGINE or ""
end

function CT.RefreshAuraEngineNote()
    local fs = KART.CtAuraEngineNote
    if not fs then return end
    local was = fs:IsShown()
    if CT.AuraEngineAvailable() then
        fs:Hide()
    else
        if fs.SetText then fs:SetText(CT.AuraEngineNoteText()) end
        fs:Show()
    end
    -- The preview card keeps room for the note only while it shows.
    if fs:IsShown() ~= was and KART.CtPreviewCard then KART.UI:ReflowCard(KART.CtPreviewCard) end
end

local function UseDummyStrips()
    return CT.Invented()
end

local function GrowthOffset(cfg, index)
    local size = cfg.size or 18
    local spacing = cfg.spacing or 0
    local perRow = cfg.perRow or cfg.max or 8
    if perRow < 1 then perRow = 1 end
    local col = (index - 1) % perRow
    local wrap = math.floor((index - 1) / perRow)
    local step = size + spacing
    local growth = cfg.growth or "right"
    if growth == "left" then return -col * step, -wrap * step end
    if growth == "up" then return wrap * step, col * step end
    if growth == "down" then return wrap * step, -col * step end
    return col * step, -wrap * step
end

local function AuraGroupLayout(cfg)
    local size = cfg.size or 18
    local spacing = cfg.spacing or 0
    return {
        elementWidth = size,
        elementHeight = size,
        elementSpacing = spacing,
        lineSpacing = spacing,
    }
end
CT.AuraGroupLayout = AuraGroupLayout

local function TryFrameCall(frame, names, ...)
    if not frame then return false end
    for i = 1, #names do
        local fn = frame[names[i]]
        if fn then
            local ok = pcall(fn, frame, ...)
            if ok then return true end
        end
    end
    return false
end

local function FlowDirectionToken(name)
    local au = _G.AnchorUtil
    local dirs = au and au.FlowDirection
    if not dirs then return name end
    if name == "LEFT" then return dirs.Left or name end
    if name == "RIGHT" then return dirs.Right or name end
    if name == "UP" then return dirs.Up or name end
    if name == "DOWN" then return dirs.Down or name end
    return name
end

-- Origin is the strip's own anchor (buffs: BOTTOMRIGHT). Growth left must
-- start there; a TOPLEFT/RIGHT default packs the icons LTR inside a
-- right-placed box, which reads as "growing the wrong way".
local function ApplyStripFlow(strip, cfg)
    local growth = cfg.growth or "right"
    local point = cfg.anchor or "TOPLEFT"
    local dirH, dirV, vertical = "RIGHT", "DOWN", false
    if growth == "left" then
        dirH, dirV = "LEFT", "DOWN"
    elseif growth == "up" then
        dirH, dirV, vertical = "RIGHT", "UP", true
    elseif growth == "down" then
        dirH, dirV, vertical = "RIGHT", "DOWN", true
    end
    local au = _G.AnchorUtil
    if au and au.FlowLayoutAxis and strip.SetFlowLayoutAxis then
        pcall(strip.SetFlowLayoutAxis, strip,
            vertical and au.FlowLayoutAxis.Vertical or au.FlowLayoutAxis.Horizontal)
    end
    TryFrameCall(strip, { "SetFlowLayoutAnchorPoint", "SetAuraLayoutAnchorPoint" }, point)
    local enumH, enumV = FlowDirectionToken(dirH), FlowDirectionToken(dirV)
    local growthNames = { "SetFlowLayoutGrowthDirection", "SetAuraLayoutGrowthDirection" }
    if not TryFrameCall(strip, growthNames, enumH, enumV) then
        TryFrameCall(strip, growthNames, dirH, dirV)
    end
    local perRow = cfg.perRow or cfg.max or 8
    if perRow < 1 then perRow = 1 end
    local size = cfg.size or 18
    local spacing = cfg.spacing or 0
    local line = perRow * size + math.max(0, perRow - 1) * spacing
    TryFrameCall(strip, {
        "SetFlowLayoutMaximumLineSize", "SetFlowLayoutMaximumLineSize",
        "SetAuraLayoutRowWidth",
    }, line)
end

-- The alert line flows icons the same way a strip does.
CT.ApplyStripFlow = ApplyStripFlow

local function PlaceStrip(strip, row, cfg)
    strip:ClearAllPoints()
    strip:SetPoint(cfg.anchor, row, cfg.anchor, cfg.x, cfg.y)
end

local function StripHost(row)
    return row.overlay or row
end

local function StripPixelSize(cfg)
    local max = cfg.max or 0
    if max < 1 then return 0, 0 end
    local size = cfg.size or 18
    local spacing = cfg.spacing or 0
    local perRow = cfg.perRow or max
    if perRow < 1 then perRow = 1 end
    local growth = cfg.growth or "right"
    local cols, rows
    if growth == "up" or growth == "down" then
        rows = math.min(max, perRow)
        cols = math.ceil(max / perRow)
    else
        cols = math.min(max, perRow)
        rows = math.ceil(max / perRow)
    end
    local w = cols * size + math.max(0, cols - 1) * spacing
    local h = rows * size + math.max(0, rows - 1) * spacing
    return w, h
end

local function BuildDummyStrip(row, key, cfg, r, g, b) -- luacheck: ignore 561
    local host = StripHost(row)
    local strip = row[key]
    if not strip or strip.isAuraEngine or (strip.GetParent and strip:GetParent() ~= host) then
        if strip then strip:Hide() end
        strip = CreateFrame("Frame", nil, host)
        row[key] = strip
    end
    strip.isAuraEngine = nil
    strip.dummyIcons = strip.dummyIcons or {}
    if host.SetClipsChildren then host:SetClipsChildren(false) end
    if strip.SetClipsChildren then strip:SetClipsChildren(false) end

    if cfg.show == false then
        strip:Hide()
        return strip
    end

    local w, h = StripPixelSize(cfg)
    strip:SetSize(w, h)
    PlaceStrip(strip, row, cfg)
    strip:Show()

    local max = cfg.max or 0
    if max < 0 then max = 0 end
    local borderSize = cfg.borderSize or 1
    if borderSize < 0 then borderSize = 0 end
    local br, bgc, bb = ColorRGB(cfg.borderColor, { r = 0, g = 0, b = 0 })
    for i = 1, max do
        local icon = strip.dummyIcons[i]
        if not icon then
            icon = CreateFrame("Frame", nil, strip)
            local border = icon:CreateTexture(nil, "BACKGROUND")
            border:SetAllPoints()
            icon.border = border
            local tex = icon:CreateTexture(nil, "ARTWORK")
            icon.tex = tex
            strip.dummyIcons[i] = icon
        end
        icon:SetSize(cfg.size, cfg.size)
        local ox, oy = GrowthOffset(cfg, i)
        icon:ClearAllPoints()
        icon:SetPoint(cfg.anchor, strip, cfg.anchor, ox, oy)
        icon.border:SetColorTexture(br, bgc, bb, borderSize > 0 and 1 or 0)
        icon.tex:ClearAllPoints()
        icon.tex:SetPoint("TOPLEFT", icon, "TOPLEFT", borderSize, -borderSize)
        icon.tex:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -borderSize, borderSize)
        icon.tex:SetColorTexture(r, g, b, 0.85)

        if not icon.cd then
            icon.cd = icon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            icon.cd:SetPoint("CENTER", icon, "CENTER", 0, 0)
        end
        if cfg.countdown ~= false then
            local cdSize = cfg.countdownSize or 0
            if cdSize <= 0 then cdSize = math.max(8, math.floor((cfg.size or 18) * 0.45)) end
            if icon.cd.SetFont then icon.cd:SetFont(ContentFontPath(), cdSize, "OUTLINE") end
            icon.cd:SetText("12")
            icon.cd:Show()
        else
            icon.cd:Hide()
        end

        if not icon.stack then
            icon.stack = icon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            icon.stack:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
        end
        if cfg.stacks ~= false then
            local stSize = cfg.stacksSize or 0
            if stSize <= 0 then stSize = math.max(8, math.floor((cfg.size or 18) * 0.4)) end
            if icon.stack.SetFont then icon.stack:SetFont(ContentFontPath(), stSize, "OUTLINE") end
            icon.stack:SetText("3")
            icon.stack:Show()
        else
            icon.stack:Hide()
        end

        icon:Show()
    end
    for i = max + 1, #strip.dummyIcons do
        strip.dummyIcons[i]:Hide()
    end
    return strip
end

-- Live SetDurationText takes textFormatter. Breakpoints are minimums: a tenth
-- under 3s, whole seconds after that, minutes from 60. The client picks the
-- breakpoint. No Format method is documented.
local durationFormatter

function CT.AuraDurationOptions()
    if durationFormatter then return { textFormatter = durationFormatter } end
    local create = C_StringUtil and C_StringUtil.CreateNumericRuleFormatter
    if type(create) ~= "function" then return {} end
    local ok, formatter = pcall(create)
    -- Live NumericRuleFormatterAPI is ObjectType Userdata, not a table.
    local kind = type(formatter)
    if not ok or (kind ~= "userdata" and kind ~= "table")
        or type(formatter.AddBreakpoint) ~= "function" then
        return {}
    end
    local added = pcall(function()
        formatter:AddBreakpoint({ threshold = 0, step = 0.1, format = "%.1f" })
        formatter:AddBreakpoint({ threshold = 3, step = 1, format = "%.0f" })
        formatter:AddBreakpoint({
            threshold = 60, step = 1, format = "%d:%02d",
            components = { { div = 60 }, { mod = 60 } },
        })
    end)
    if not added then return {} end
    durationFormatter = formatter
    return { textFormatter = durationFormatter }
end

-- CustomAuraButtonTemplate ships no Icon region. The engine only paints after
-- initializeFrame registers a texture with SetIcon (and fonts a duration
-- FontString before SetDurationText). Skipping that callback is why a live
-- strip can exist, take a unit, and still show nothing.
local function SkinAuraButton(button, cfg)
    if not button then return end
    pcall(button.EnableMouse, button, false)

    local size = cfg.size or 18
    -- Flow layout uses elementWidth for spacing but does not size the button.
    button:SetSize(size, size)
    local borderSize = cfg.borderSize or 1
    if borderSize < 0 then borderSize = 0 end

    local icon = button:CreateTexture(nil, "ARTWORK")
    if borderSize > 0 then
        local br, bg, bb = ColorRGB(cfg.borderColor, { r = 0, g = 0, b = 0 })
        local edge = button:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints(button)
        edge:SetColorTexture(br, bg, bb, 1)
        icon:SetPoint("TOPLEFT", button, "TOPLEFT", borderSize, -borderSize)
        icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -borderSize, borderSize)
    else
        icon:SetAllPoints(button)
    end
    KAUI.CropSpellIcon(icon)
    if button.SetIcon then pcall(button.SetIcon, button, icon) end

    if cfg.swipe ~= false and button.SetDurationCooldown then
        local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
        cd:SetAllPoints(button)
        if cd.SetDrawEdge then cd:SetDrawEdge(false) end
        if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
        pcall(button.SetDurationCooldown, button, cd)
    end

    if cfg.countdown ~= false and button.SetDurationText then
        local fs = button:CreateFontString(nil, "OVERLAY")
        local cdSize = cfg.countdownSize or 0
        if cdSize <= 0 then cdSize = math.max(8, math.floor(size * 0.45)) end
        if fs.SetFont then fs:SetFont(ContentFontPath(), cdSize, "OUTLINE") end
        fs:SetPoint("CENTER", button, "CENTER", 0, 0)
        pcall(button.SetDurationText, button, fs, CT.AuraDurationOptions())
    end

    if cfg.stacks ~= false and button.SetApplicationCount then
        local fs = button:CreateFontString(nil, "OVERLAY")
        local stSize = cfg.stacksSize or 0
        if stSize <= 0 then stSize = math.max(8, math.floor(size * 0.4)) end
        if fs.SetFont then fs:SetFont(ContentFontPath(), stSize, "OUTLINE") end
        fs:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
        pcall(button.SetApplicationCount, button, fs, { minCount = 2 })
    end
end

-- The alert line skins its one icon with the strip button.
CT.SkinAuraButton = SkinAuraButton

local function BuildLiveStrip(row, key, cfg, filter)
    local host = StripHost(row)
    local strip = row[key]
    if not strip or not strip.isAuraEngine or not strip._auraTemplate
        or not strip.AddAuraGroup
        or (strip.GetParent and strip:GetParent() ~= host) then
        if strip then strip:Hide() end
        EnsureAuraAddon()
        local ok, frame = pcall(CreateFrame, "AuraContainer", nil, host, AURA_TEMPLATE)
        if not ok or not AuraEngineFrame(frame) then return end
        strip = frame
        strip.isAuraEngine = true
        strip._auraTemplate = true
        row[key] = strip
        pcall(strip.EnableMouse, strip, false)
    end

    if host.SetClipsChildren then host:SetClipsChildren(false) end
    if strip.SetClipsChildren then strip:SetClipsChildren(false) end

    if cfg.show == false then
        strip:Hide()
        if strip.SetEnabled then pcall(strip.SetEnabled, strip, false) end
        return strip
    end

    local w, h = StripPixelSize(cfg)
    strip:SetSize(w, h)
    PlaceStrip(strip, row, cfg)
    pcall(ApplyStripFlow, strip, cfg)
    if strip.SetEnabled then pcall(strip.SetEnabled, strip, true) end
    strip:Show()

    local filters = CT.CandidateFilters(key, cfg)

    if not strip._auraGroupAdded then
        local sortMethod, sortDirection
        local methods, dirs = _G.AuraContainerSortMethod, _G.AuraContainerSortDirection
        if type(methods) == "table" then
            sortMethod = methods.Default or methods.AuraInstanceIDOnly or methods.ExpirationOnly
        end
        if type(dirs) == "table" then
            sortDirection = dirs.Normal
        end
        local added = pcall(function()
            strip:AddAuraGroup("main", filter, {
                maxFrameCount = cfg.max,
                sortMethod = sortMethod,
                sortDirection = sortDirection,
                layout = AuraGroupLayout(cfg),
                initializeFrame = function(button)
                    pcall(SkinAuraButton, button, cfg)
                end,
            })
        end)
        if added then strip._auraGroupAdded = true end
    end

    pcall(function()
        if strip.SetAuraGroupMaxFrameCount then
            strip:SetAuraGroupMaxFrameCount("main", cfg.max)
        end
        if strip.SetAuraGroupLayout then
            strip:SetAuraGroupLayout("main", AuraGroupLayout(cfg))
        end
        if strip.SetAuraGroupCandidateFilters then
            strip:SetAuraGroupCandidateFilters("main", filters)
        end
    end)

    -- Groups must exist before SetUnit: otherwise UNIT_AURA is never registered.
    local unit = CT.PickCoTank()
    if unit and strip.SetUnit then
        pcall(function() strip:SetUnit(unit) end)
    end
    if strip.UpdateAllAuras then pcall(strip.UpdateAllAuras, strip) end
    return strip
end

function CT.BuildStrips(row, dummy)
    if not row then return end
    if dummy == nil then dummy = UseDummyStrips() end
    local debuffCfg = StripCfg("debuffs")
    local buffCfg = StripCfg("buffs")
    if dummy then
        BuildDummyStrip(row, "debuffs", debuffCfg, 0.85, 0.25, 0.25)
        BuildDummyStrip(row, "buffs", buffCfg, 0.25, 0.75, 0.35)
    elseif CT.AuraEngineAvailable() then
        BuildLiveStrip(row, "debuffs", debuffCfg, "HARMFUL")
        BuildLiveStrip(row, "buffs", buffCfg, "HELPFUL")
    else
        local function hide(key)
            local strip = row[key]
            if not strip then return end
            if strip.dummyIcons then
                for i = 1, #strip.dummyIcons do
                    strip.dummyIcons[i]:Hide()
                end
            end
            strip:Hide()
        end
        hide("debuffs")
        hide("buffs")
    end
end

function CT.SyncStripUnits(row, unit)
    if not row then return end
    for _, key in ipairs({ "debuffs", "buffs" }) do
        local strip = row[key]
        if strip and strip.isAuraEngine and strip.SetUnit then
            pcall(function() strip:SetUnit(unit) end)
        end
    end
end

-- ===== Layout -----------------------------------------------------------------------------
-- The two corners at the end of the health fill, then the two at its start.
local FILL_CORNERS = {
    right = { "TOPRIGHT", "BOTTOMRIGHT", "TOPLEFT", "BOTTOMLEFT", back = "left" },
    left = { "TOPLEFT", "BOTTOMLEFT", "TOPRIGHT", "BOTTOMRIGHT", back = "right" },
    up = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", back = "down" },
    down = { "BOTTOMLEFT", "BOTTOMRIGHT", "TOPLEFT", "TOPRIGHT", back = "up" },
}

-- Health and both absorbs are secret on a live unit (UnitDocumentation.lua, SecretReturns), so
-- nothing here may add them up. The shield starts where the health fill ends, the heal absorb
-- runs back into it, and each bar takes its own value.
local function PlaceAbsorbBars(row, fill, width, height)
    local c = FILL_CORNERS[fill] or FILL_CORNERS.right
    local tex = row.health.kartFillTex
    row.absorbBar:SetSize(width, height)
    row.absorbBar:ClearAllPoints()
    row.absorbBar:SetPoint(c[3], tex, c[1])
    row.absorbBar:SetPoint(c[4], tex, c[2])
    ApplyBarFill(row.absorbBar, fill)
    row.healAbsorbBar:SetSize(width, height)
    row.healAbsorbBar:ClearAllPoints()
    row.healAbsorbBar:SetPoint(c[1], tex, c[1])
    row.healAbsorbBar:SetPoint(c[2], tex, c[2])
    ApplyBarFill(row.healAbsorbBar, c.back)
end

local function LayoutRow(row, preview)
    local ct = CtSettings()
    if not ct then return end

    local width, height = ct.width or CtOrDefault("width"), ct.height or CtOrDefault("height")
    row:SetSize(width, height)
    row:SetScale(ct.scale or CtOrDefault("scale"))
    row:ClearAllPoints()
    if preview and KART.CtPreviewSlot then
        row:SetPoint("CENTER", KART.CtPreviewSlot, "CENTER", 0, 0)
    else
        row:SetPoint(
            ct.point or CtOrDefault("point"),
            UIParent,
            ct.relativePoint or CtOrDefault("relativePoint"),
            ct.x or CtOrDefault("x"),
            ct.y or CtOrDefault("y")
        )
    end

    local fill = ct.healthFill or CtOrDefault("healthFill")
    ApplyBarFill(row.health, fill)
    PlaceAbsorbBars(row, fill, width - 2, height - 2)

    local br, bgc, bb = ColorRGB(ct.borderColor, CT_LAYOUT_DEFAULTS.borderColor)
    StyleEdgeSet(row.borderEdges, ct.borderSize or CtOrDefault("borderSize"), br, bgc, bb, true)

    if row.bg then
        local bgr, bgg, bgb = ColorRGB(ct.bgColor, CT_LAYOUT_DEFAULTS.bgColor)
        row.bg:SetColorTexture(bgr, bgg, bgb, ct.bgAlpha or CtOrDefault("bgAlpha"))
    end

    row.absorbBar:SetShown(ct.absorbShow ~= false)
    row.healAbsorbBar:SetShown(ct.healAbsorbShow ~= false)

    ApplyBarTextures(row, ct)
    CT.BuildStrips(row, preview and true or nil)
end

-- The settings preview lays out through this. The preview host lives with the events.
CT.LayoutRow = LayoutRow

function CT.ApplyLayout()
    if CT.row and not InCombatLockdown() then
        LayoutRow(CT.row, false)
    end
    if CT.previewRow and CT.hosted then
        LayoutRow(CT.previewRow, true)
    end
end

-- ===== Paint ------------------------------------------------------------------------------
function CT.BarPass(value)
    if CT.IsSecret(value) then return value end
    return value or 0
end

local function BarCeiling(max)
    if CT.IsSecret(max) then return max end
    max = max or 0
    if max <= 0 then return 1 end
    return max
end

function CT.Paint(snap, row) -- luacheck: ignore 561
    row = row or CT.row
    if not row or not snap then return end
    local ct = CtSettings() or {}

    local max = BarCeiling(snap.healthMax)
    local health = CT.BarPass(snap.health)

    if row.health then
        row.health:SetMinMaxValues(0, max)
        row.health:SetValue(health)
        -- Frame opacity lives on row:SetAlpha (RowAlpha). Vertex alpha stays 1 so
        -- the fill is not dimmed twice, and auras/border inherit the row.
        if ct.gradient and ApplyHealthGradient(row.health, ct, 1) then
            row.health.kartGradientActive = true
        else
            row.health.kartGradientActive = false
            CT.ApplyHealthBarColor(row.health, snap, ct)
        end
        if row.healthBg then
            local trackAlpha = ct.trackAlpha or CtOrDefault("trackAlpha")
            row.healthBg:SetColorTexture(0, 0, 0, trackAlpha)
        end
    end

    if row.absorbBar then
        row.absorbBar:SetMinMaxValues(0, max)
        row.absorbBar:SetValue(CT.BarPass(snap.absorb))
        local ar, ag, ab = ColorRGB(ct.absorbColor, CT_LAYOUT_DEFAULTS.absorbColor)
        row.absorbBar:SetStatusBarColor(ar, ag, ab, ct.absorbAlpha or CtOrDefault("absorbAlpha"))
    end

    if row.healAbsorbBar then
        row.healAbsorbBar:SetMinMaxValues(0, max)
        row.healAbsorbBar:SetValue(CT.BarPass(snap.healAbsorb))
        local hr, hg, hb = ColorRGB(ct.healAbsorbColor, CT_LAYOUT_DEFAULTS.healAbsorbColor)
        row.healAbsorbBar:SetStatusBarColor(hr, hg, hb, ct.healAbsorbAlpha or CtOrDefault("healAbsorbAlpha"))
    end

    local nameStyle = Nested(ct, "nameStyle", NAME_STYLE_DEFAULTS)
    local healthStyle = Nested(ct, "healthStyle", HEALTH_STYLE_DEFAULTS)
    if row.nameText then
        row.nameText:SetText(TruncateName(snap.name, ct.nameMaxLength or CtOrDefault("nameMaxLength")))
        ApplyLabel(row.nameText, row, nameStyle, NAME_STYLE_DEFAULTS, snap)
    end
    if row.healthText then
        CT.ApplyHealthText(row.healthText, snap, ct)
        ApplyLabel(row.healthText, row, healthStyle, HEALTH_STYLE_DEFAULTS, snap)
    end

    local tb = Nested(ct, "targetBorder", TARGET_BORDER_DEFAULTS)
    -- Preview and test mode cannot target Testtank, so they demo the border whenever it is on.
    local demo = row == CT.previewRow or CT.Invented()
    local targeted = tb.show and (demo or (CT.watchedUnit
        and CT.SafeTruthy(UnitIsUnit("target", CT.watchedUnit), false)))
    local tr, tg, tbcol = ColorRGB(tb.color, TARGET_BORDER_DEFAULTS.color)
    StyleEdgeSet(row.targetEdges, tb.size or TARGET_BORDER_DEFAULTS.size, tr, tg, tbcol, targeted and true or false)

    row:SetAlpha(CT.RowAlpha(snap, ct))
end

-- ===== Row fade ---------------------------------------------------------------------------
function CT.RowAlpha(snap, ct)
    local frame = (ct and ct.healthAlpha) or 1
    local fade = 1
    if snap.dead then
        fade = (ct and ct.deadFade) or 0.35
    elseif snap.offline then
        fade = (ct and ct.offlineFade) or 0.35
    elseif (not ct or ct.rangeFade ~= false) and not snap.inRange then
        fade = (ct and ct.rangeAlpha) or 0.4
    end
    return frame * fade
end
