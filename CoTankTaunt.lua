local addonName, KART = ...
local CT = KART.CT
local KASC = LibStub("KASC-1.0")
local KAUtil = LibStub("KAUtil-1.0")

-- Taunt ask, swap line, alert line, and the alert watcher.
-- CT_ASK is registered here at file load, not when the settings tab opens. The module
-- can be off and the watcher still receives the ask. CoTank.lua and CoTankUI.lua load first.

-- ===== Taunt ask / swap line -----------------------------------------------------------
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
local CLASS_TAUNT = {
    WARRIOR = 355,
    DEATHKNIGHT = 56222,
    PALADIN = 62124,
    MONK = 115546,
    DRUID = 6795,
    DEMONHUNTER = 185245,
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
    CLASS_TAUNT = { WARRIOR = 355, DRUID = 6795 }
end
local TAUNT_DEFAULT_ASK = "%n, please taunt!"
local TAUNT_MACRO_NAME = "KART Ask Taunt"
local ASK_BUTTON_DEFAULTS = {
    size = 44, locked = true,
    point = "CENTER", relativePoint = "CENTER", x = 80, y = 200,
}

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

function CT.FormatTauntMessage(template, vars)
    template = template or ""
    if template == "" then return "" end
    local function sub(s, key, value)
        value = tostring(value or ""):gsub("%%", "%%%%")
        return (s:gsub("%%" .. key, value))
    end
    vars = vars or {}
    local out = template
    out = sub(out, "t", vars.t)
    out = sub(out, "s", vars.s)
    out = sub(out, "n", vars.n)
    return out
end

local function WhisperDest(unit)
    if not unit then return nil end
    local name, realm = UnitName(unit)
    name = PublicString(name)
    if name == "" then return nil end
    realm = PublicString(realm)
    if realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

local function FillTauntVars(spellID, cotank)
    local spellName = ""
    if spellID and not CT.IsSecret(spellID) and C_Spell and C_Spell.GetSpellName then
        spellName = PublicString(C_Spell.GetSpellName(spellID))
    end
    return {
        t = PublicString(UnitName("target")),
        s = spellName,
        n = cotank and PublicString(UnitName(cotank)) or "",
    }
end

function CT.SendTauntChat(msg, cotank)
    if not msg or msg == "" then return end
    local t = TauntCfg()
    local ch = (t and t.channels) or {}
    if ch.WHISPER then
        local dest = WhisperDest(cotank)
        if dest then
            KAUtil.SendChat(msg, "WHISPER", nil, dest)
        end
    end
    if ch.GROUP and IsInGroup() then
        KAUtil.SendChat(msg, IsInRaid() and "RAID" or "PARTY")
    end
    if ch.RAID_WARNING and IsInRaid()
        and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        KAUtil.SendChat(msg, "RAID_WARNING")
    end
    if ch.SAY then
        KAUtil.SendChat(msg, "SAY")
    end
    if ch.YELL then
        KAUtil.SendChat(msg, "YELL")
    end
end

function CT.Ask()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true then return end
    local cotank = CT.PickCoTank()
    if not cotank then return end
    -- Blizzard holds chat and addon messages during a boss fight and a key. An ask that waits
    -- for the end is worth nothing, so say it instead of sending late.
    if KASC.CommsRestricted() then
        print("|cff00ff00KART:|r " .. KART.L.MSG_CT_TAUNT_LOCKED)
        return
    end
    local t = TauntCfg() or {}
    local template = t.ask
    if not template or template == "" then template = TAUNT_DEFAULT_ASK end
    local msg = CT.FormatTauntMessage(template, FillTauntVars(nil, cotank))
    CT.SendTauntChat(msg, cotank)
    local dest = WhisperDest(cotank)
    if dest and KASC and KASC.Send then
        KASC:Send("CT_ASK:" .. msg, "WHISPER", dest, { prio = "ALERT" })
    end
end

local SWAP_LINE_DEFAULTS = {
    enabled = true,
    fontSize = 24,
    duration = 3,
    outline = true,
    sound = "off",
    testMode = false,
    color = { r = 1, g = 0.82, b = 0 },
    point = "CENTER", relativePoint = "CENTER", x = 0, y = 120,
}

local function SwapLineCfg()
    local t = TauntCfg()
    local s = t and t.swapLine
    if type(s) ~= "table" then return {} end
    return s
end

local function SwapLineOpt(key)
    local s = SwapLineCfg()
    if s[key] ~= nil then return s[key] end
    return SWAP_LINE_DEFAULTS[key]
end

local function SwapLinePreviewing()
    if KART.IsEditModeActive and KART.IsEditModeActive() then return true end
    return SwapLineOpt("testMode") == true
end

local function SwapLineSampleText()
    local t = TauntCfg() or {}
    local template = t.ask
    if not template or template == "" then template = TAUNT_DEFAULT_ASK end
    local n = ""
    if UnitName then n = PublicString(UnitName("player")) end
    if n == "" then n = "Tank" end
    return CT.FormatTauntMessage(template, { t = "Boss", s = "Taunt", n = n })
end

local function CancelSwapLineTimer()
    if CT.swapLineTimer and CT.swapLineTimer.Cancel then
        CT.swapLineTimer:Cancel()
    end
    CT.swapLineTimer = nil
end

local function SwapLineColor()
    local c = SwapLineOpt("color")
    if type(c) ~= "table" then c = SWAP_LINE_DEFAULTS.color end
    return c.r or 1, c.g or 0.82, c.b or 0
end

function CT.EnsureSwapLine()
    local f = CT.swapLine
    if f and f.GetWidth then return f end
    f = CreateFrame("Frame", "KART_TauntSwapLine", UIParent)
    f:SetSize(400, 32)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    local text = f:CreateFontString(nil, "OVERLAY")
    text:SetPoint("CENTER")
    text:SetJustifyH("CENTER")
    f.text = text
    -- A FontString has no pixels of its own. Without a region, EnableMouse still lets
    -- clicks fall through to the Edit Mode dim.
    local hit = f:CreateTexture(nil, "BACKGROUND")
    hit:SetAllPoints(f)
    if hit.SetColorTexture then hit:SetColorTexture(0, 0, 0, 0.01) end
    f.hit = hit
    f:SetScript("OnDragStart", function(self)
        if SwapLinePreviewing() and not InCombatLockdown() then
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
        t.swapLine = t.swapLine or {}
        t.swapLine.point = point
        t.swapLine.relativePoint = relativePoint
        t.swapLine.x = xOfs
        t.swapLine.y = yOfs
    end)
    CT.swapLine = f
    if KART.RegisterEditModeFrame then
        KART.RegisterEditModeFrame(f, "EDIT_MODE_LABEL_TAUNT_SWAP")
    end
    return f
end

function CT.StyleSwapLine()
    local f = CT.EnsureSwapLine()
    local size = tonumber(SwapLineOpt("fontSize")) or SWAP_LINE_DEFAULTS.fontSize
    if size < 12 then size = 12 end
    if size > 48 then size = 48 end
    local outline = SwapLineOpt("outline")
    if outline == nil then outline = true end
    local flags = outline ~= false and "OUTLINE" or ""
    local cfg = SwapLineCfg()
    local fontName = cfg.fontName
    if not fontName and KART_Settings then fontName = KART_Settings.fontName end
    local path = "Fonts\\FRIZQT__.TTF"
    local ui = KART.UI
    if ui and ui.GetFontPath then
        path = ui:GetFontPath(fontName) or path
    end
    if f.text.SetFont then f.text:SetFont(path, size, flags) end
    f.text:SetTextColor(SwapLineColor())
    local w = 200
    if f.text.GetStringWidth then
        w = math.max(200, (f.text:GetStringWidth() or 0) + 16)
    end
    f:SetSize(w, size + 8)
    local point = SwapLineOpt("point")
    local rel = SwapLineOpt("relativePoint")
    local x = SwapLineOpt("x")
    local y = SwapLineOpt("y")
    f:ClearAllPoints()
    f:SetPoint(point or "CENTER", UIParent, rel or "CENTER", x or 0, y or 120)
    local edit = SwapLinePreviewing()
    f:EnableMouse(edit and true or false)
    if f.hit then
        if edit then f.hit:Show() else f.hit:Hide() end
    end
    return f
end

local function SwapLineSafeText(msg)
    if type(msg) ~= "string" then return "" end
    return msg:gsub("|", "||")
end

function CT.RefreshSwapLine()
    if SwapLineOpt("enabled") == false then
        CancelSwapLineTimer()
        if CT.swapLine then CT.swapLine:Hide() end
        return
    end
    local preview = SwapLinePreviewing()
    if not preview and not (CT.swapLine and CT.swapLine:IsShown() and CT.swapLineTimer) then
        if CT.swapLine then CT.swapLine:Hide() end
        return
    end
    local f = CT.StyleSwapLine()
    if preview then
        CancelSwapLineTimer()
        f.text:SetText(SwapLineSafeText(SwapLineSampleText()))
        CT.StyleSwapLine()
        f:Show()
        if KART.IsEditModeActive and KART.IsEditModeActive() and KART.RefreshEditModeChrome then
            KART.RefreshEditModeChrome()
        end
    end
end

-- VoiceChatDocumentation.lua.annotated.lua:817-829. SpeakText is AllowedWhenTainted.
-- The line is the CT_ASK payload, a plain addon-message string.
-- TTSSettingsDocumentation.lua.annotated.lua:65-96. Voice, rate and volume are the
-- player's own text-to-speech settings. A missing API says nothing.
-- SpeakText reads XML TTS tags on Windows (:820), so < and > are dropped: a name or
-- a typed line must not turn into markup. overlap false queues each call behind the
-- last; a burst of asks would read old lines long after the swap. One spoken line
-- takes about 3 s, so at most one line starts per 3 s and the rest stay on screen only.
local SPEAK_GAP = 3
local lastSpokenAt
local function SpeakSwapLine(text)
    local voice = C_VoiceChat
    if not voice or not voice.SpeakText then return end
    if type(text) ~= "string" then return end
    text = text:gsub("[<>]", "")
    if not text:find("%S") then return end
    local now = GetTime()
    if lastSpokenAt and now - lastSpokenAt < SPEAK_GAP then return end
    local tts = C_TTSSettings
    local kinds = Enum and Enum.TtsVoiceType
    if not tts or not tts.GetVoiceOptionID or not tts.GetSpeechRate or not tts.GetSpeechVolume then
        return
    end
    if not kinds or kinds.Standard == nil then return end
    local voiceID = tts.GetVoiceOptionID(kinds.Standard)
    local rate = tts.GetSpeechRate()
    local volume = tts.GetSpeechVolume()
    if type(voiceID) ~= "number" or type(rate) ~= "number" or type(volume) ~= "number" then
        return
    end
    lastSpokenAt = now
    voice.SpeakText(voiceID, text, rate, volume, false)
end

function CT.ShowSwapLine(msg)
    if type(msg) ~= "string" or msg == "" then return end
    if SwapLineOpt("enabled") == false then
        CancelSwapLineTimer()
        if CT.swapLine then CT.swapLine:Hide() end
        return
    end
    local f = CT.StyleSwapLine()
    f.text:SetText(SwapLineSafeText(msg))
    CT.StyleSwapLine()
    f:Show()
    local sound = SwapLineOpt("sound")
    local kit = SOUNDKIT
    if sound == "warning" then
        PlaySound((kit and kit.RAID_WARNING) or 8959)
    elseif sound == "ready" then
        PlaySound((kit and kit.READY_CHECK) or 8960)
    elseif sound == "speech" then
        SpeakSwapLine(msg)
    end
    if SwapLinePreviewing() then return end
    CancelSwapLineTimer()
    local dur = tonumber(SwapLineOpt("duration")) or SWAP_LINE_DEFAULTS.duration
    if dur < 1 then dur = 1 end
    if dur > 10 then dur = 10 end
    if C_Timer and C_Timer.NewTimer then
        CT.swapLineTimer = C_Timer.NewTimer(dur, function()
            CT.swapLineTimer = nil
            if SwapLinePreviewing() then return end
            if CT.swapLine then CT.swapLine:Hide() end
        end)
    end
end

if KASC and not KASC._kartCtAsk then
    KASC._kartCtAsk = true
    -- Reviewed 2026-08: every group member, Co-Tank module off included. See REVIEW-DECISIONS.md.
    KASC:RegisterMessage("CT_ASK", { payload = true, group = true }, function(payload)
        if CT.ShowSwapLine then CT.ShowSwapLine(payload) end
    end)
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
        -- Module off hides even in Edit Mode: unlike CT_ASK, the alert has no reason to
        -- survive module-off, so it never falls through to the preview branch below.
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

-- Icon (Lua and engine) and sound share this gate. The group and instance
-- switches are the Co-Tank tab's, the same ones the row reads.
function CT.ShouldShowAlert()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true then return false end
    if AlertOpt("enabled") ~= true then return false end
    local _, instanceType = IsInInstance()
    if instanceType == "arena" or instanceType == "pvp" then return false end
    local ct = s.ct
    if ct and ct.onlyInGroup ~= false and not IsInGroup() then return false end
    if (not ct or ct.onlyInInstance ~= false) and not CT.INSTANCE_OK[instanceType] then
        return false
    end
    return true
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

-- Same gate as the icon: module, alert switch, no arena or battleground.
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

function CT.TauntIcon()
    local _, classFile = UnitClass("player")
    local spellID = CLASS_TAUNT[classFile] or 355
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(spellID)
    end
    return 132270
end

function CT.CreateAskMacro()
    if InCombatLockdown() then return "combat" end
    -- The addon table is no global, so /run cannot reach it. The slash command can.
    local body = "/kart taunt"
    local icon = CT.TauntIcon()
    local idx = GetMacroIndexByName and GetMacroIndexByName(TAUNT_MACRO_NAME)
    if idx and idx > 0 then
        local ok = pcall(EditMacro, idx, TAUNT_MACRO_NAME, icon, body)
        return ok and "edited" or "failed"
    end
    local ok = pcall(CreateMacro, TAUNT_MACRO_NAME, icon, body)
    return ok and "created" or "failed"
end

function CT.ShouldShowAskButton()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true then return false end
    local t = s.ct and s.ct.taunt
    if not t or t.button ~= true then return false end
    local _, instanceType = IsInInstance()
    if instanceType == "arena" or instanceType == "pvp" then return false end
    if KART.IsEditModeActive and KART.IsEditModeActive() and not CT.INSTANCE_OK[instanceType] then
        return true
    end
    if t.locked == false and not CT.INSTANCE_OK[instanceType] then return true end
    if s.ct and s.ct.testMode then return true end
    if t.buttonOnlyInGroup ~= false and not IsInGroup() then return false end
    if t.buttonOnlyInRaid == true and not IsInRaid() then return false end
    return CT.PickCoTank() ~= nil
end

local function AskButtonLabel()
    local L = KART.L
    if L and type(L.BTN_CT_TAKE_IT) == "string" and L.BTN_CT_TAKE_IT ~= "" then
        return L.BTN_CT_TAKE_IT
    end
    return "Take it"
end

local function StyleAskButton(btn)
    if not btn or btn.text then return end
    if btn.icon then btn.icon:Hide() end
    if btn.bg then btn.bg:Hide() end
    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        btn:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
        local r, g, b = 0.79, 0.64, 0.15
        local ui = KART.UI
        if ui and ui.AccentColor then
            r, g, b = ui:AccentColor()
        end
        btn:SetBackdropBorderColor(r, g, b, 1)
    end
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    btn.text = text
    local ui = KART.UI
    if ui and ui.RegisterButtonText then
        ui:RegisterButtonText(text)
    end
end

function CT.EnsureAskButton()
    local btn = CT.askBtn
    if not (btn and btn.GetWidth) then
        CT.askBtn = nil
        btn = CreateFrame("Button", "KART_CoTankAskButton", UIParent, "BackdropTemplate")
        btn:EnableMouse(true)
        btn:SetMovable(true)
        btn:RegisterForDrag("LeftButton")
        btn:RegisterForClicks("LeftButtonUp")
        if btn.SetClampedToScreen then btn:SetClampedToScreen(true) end
        local bg = btn:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.06, 0.07, 0.08, 0.92)
        btn.bg = bg
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
        icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
        btn.icon = icon
        btn:SetScript("OnClick", function()
            CT.Ask()
        end)
        btn:SetScript("OnDragStart", function(self)
            local t = TauntCfg()
            local editMode = KART.IsEditModeActive and KART.IsEditModeActive()
            if t and (t.locked == false or editMode) and not InCombatLockdown() then
                self:StartMoving()
                if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
            end
        end)
        btn:SetScript("OnDragStop", function(self)
            if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
            self:StopMovingOrSizing()
            local point, _, relativePoint, xOfs, yOfs = self:GetPoint()
            local s = KART_Settings
            if not s then return end
            s.ct = s.ct or {}
            s.ct.taunt = s.ct.taunt or {}
            s.ct.taunt.point = point
            s.ct.taunt.relativePoint = relativePoint
            s.ct.taunt.x = xOfs
            s.ct.taunt.y = yOfs
        end)
        CT.askBtn = btn
        if KART.RegisterEditModeFrame then
            KART.RegisterEditModeFrame(btn, "EDIT_MODE_LABEL_TAUNT")
        end
    end
    StyleAskButton(btn)
    return btn
end

function CT.RefreshAskButton()
    if not CT.ShouldShowAskButton() then
        if CT.askBtn then CT.askBtn:Hide() end
        return
    end
    local btn = CT.EnsureAskButton()
    local t = TauntCfg() or {}
    local size = t.size or ASK_BUTTON_DEFAULTS.size
    if btn.text then
        local ui = KART.UI
        local fontSize = (ui and ui.lastContentSize) or 12
        if btn.text.SetFont then btn.text:SetFont(CT.ContentFontPath(), fontSize, "") end
        btn.text:SetText(AskButtonLabel())
    end
    if btn.icon then btn.icon:Hide() end
    local width = size
    if btn.text and btn.text.GetStringWidth then
        width = math.max(size, (btn.text:GetStringWidth() or 0) + 16)
    end
    btn:SetSize(width, size)
    btn:ClearAllPoints()
    btn:SetPoint(
        t.point or ASK_BUTTON_DEFAULTS.point,
        UIParent,
        t.relativePoint or ASK_BUTTON_DEFAULTS.relativePoint,
        t.x or ASK_BUTTON_DEFAULTS.x,
        t.y or ASK_BUTTON_DEFAULTS.y
    )
    btn:Show()
end

