local addonName, KART = ...
local KAUI = LibStub("KAUI-1.0")
local L = KART.L

-- 1. Icon-Koordinaten für Raid-Marker (4x2 Grid)
local iconCoords = {
    {0, 0.25, 0, 0.25},       -- Stern (1)
    {0.25, 0.5, 0, 0.25},     -- Kreis (2)
    {0.5, 0.75, 0, 0.25},     -- Diamant (3)
    {0.75, 1, 0, 0.25},       -- Dreieck (4)
    {0, 0.25, 0.25, 0.5},     -- Mond (5)
    {0.25, 0.5, 0.25, 0.5},   -- Quadrat (6)
    {0.5, 0.75, 0.25, 0.5},   -- Kreuz (7)
    {0.75, 1, 0.25, 0.5},     -- Totenkopf (8)
}

-- Mapping für farblich passende Worldmarker
local tmToWmMap = {5, 6, 3, 2, 7, 1, 4, 8}

-- Reviewed 2026-07-24: NOT a bug. These are the canonical RAID TARGET icon colors (Star=Yellow …
-- Skull=White), indexed by the button's raid-target icon — they tint the button, they are not the
-- /wm world-marker palette. Confirmed correct; do not re-flag as a color mismatch.
local markerColors = {
    {1, 0.92, 0},   -- Yellow (Star)
    {1, 0.5, 0.1},  -- Orange (Circle)
    {0.8, 0.3, 0.9},-- Purple (Diamond)
    {0, 0.9, 0.1},  -- Green (Triangle)
    {0.75, 0.75, 0.85}, -- Silver (Moon)
    {0, 0.55, 1},   -- Blue (Square)
    {1, 0.1, 0.1},  -- Red (Cross)
    {0.95, 0.95, 0.95}, -- White (Skull)
}

-- 2. Lokale Hilfsfunktion für die Bar-Buttons
local rlRaidTargetButtons = {}
local rlWorldMarkerButtons = {}
local rlClearWmBtn, rlReadyBtn, rlBuffBtn

local function IconInset(buttonSize)
    return math.max(1, math.floor(2 * buttonSize / 22 + 0.5))
end

local function RepositionIcon(btn, buttonSize)
    if not btn.icon then return end
    local inset = IconInset(buttonSize)
    btn.icon:ClearAllPoints()
    btn.icon:SetPoint("TOPLEFT", inset, -inset)
    btn.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
end

function KART.RaidleadBarLayoutMetrics(buttonSize)
    buttonSize = tonumber(buttonSize) or 22
    local margin = 5
    local stride = buttonSize + 2
    local row1Y = -margin
    local row2Y = -(margin + buttonSize + 2)
    local clearWmX = margin + 8 * stride
    local colGap = math.floor(6 * buttonSize / 22 + 0.5)
    local readyX = clearWmX + buttonSize + colGap
    local buffX = readyX + buttonSize + 2
    local rightMargin = math.floor(4 * buttonSize / 22 + 0.5)
    return {
        buttonSize = buttonSize,
        stride = stride,
        margin = margin,
        row1Y = row1Y,
        row2Y = row2Y,
        markerX = function(i) return margin + (i - 1) * stride end,
        clearWmX = clearWmX,
        readyX = readyX,
        buffX = buffX,
        pullX = readyX,
        toolsX = buffX,
        barWidth = buffX + buttonSize + rightMargin,
        barHeight = margin + buttonSize + 2 + buttonSize + margin,
        markerDotSize = math.max(8, math.floor(12 * buttonSize / 22 + 0.5)),
    }
end

local function CreateBarButton(parent, x, y, width, height, func, texture, texCoords, text, macrotext, tooltipText, name)
    local b = CreateFrame("Button", name, parent, "SecureActionButtonTemplate, BackdropTemplate")
    b:SetSize(width or 22, height or 22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetFrameLevel(parent:GetFrameLevel() + 5)
    KART.UI:SetPixelBackdrop(b, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    b:SetBackdropColor(0.1, 0.1, 0.1, 0.8)
    b:SetBackdropBorderColor(0, 0, 0, 1)
    KART.UI:ApplyRoundedMask(b, KAUI.CORNER_RADIUS_SM)

    if texture then
        b.icon = b:CreateTexture(nil, "OVERLAY")
        b.icon:SetTexture(texture)
        b.icon:SetPoint("TOPLEFT", 2, -2)
        b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        if texCoords then
            b.icon:SetTexCoord(unpack(texCoords))
        elseif type(texture) == "number" or (type(texture) == "string" and texture:find("ICONS", 1, true)) then
            KAUI.CropSpellIcon(b.icon)
        end
    end

    if text then
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("CENTER")
        b.text:SetText(text)
    end

    if macrotext then
        b:SetAttribute("type", "macro")
        b:SetAttribute("macrotext", macrotext)
        -- BOTH transitions, and exactly one of them ever acts. Blizzard gates a secure click in
        -- SecureTemplates.lua: `clickAction = (down and useOnKeyDown) or (not down and not
        -- useOnKeyDown)`, and for a button an addon created, `useOnKeyDown` comes down to the
        -- ActionButtonUseKeyDown CVar. With that CVar at 0 the only registered transition is the one
        -- the gate refuses, so the button hovers, holds correct attributes, and does nothing.
        --
        -- Measured on the 12.1 PTR, 2026-08-06: the whole bar dead -- 8 raid markers, 8 world
        -- markers, Clear World Markers, Ready Check -- with the CVar never touched by the player.
        -- Not a 12.1 break: this has been latent for as long as the down-only line existed, and every
        -- player who ever changed that option had a dead bar. Nobody reported it, which says how few
        -- of them there are.
        --
        -- The comment this replaces claimed "Down-only matches retail's default behavior", and that
        -- sentence is what made the bug look deliberate. Registering both does NOT bring back the
        -- double fire it was written against: the gate passes exactly one transition whatever the
        -- CVar says. Keybinds follow along -- SetOverrideBindingClick reaches the same gate.
        b:RegisterForClicks("AnyUp", "AnyDown")
    else
        -- Plain (non-secure) buttons fire on Down only, matching the secure macro buttons above and
        -- the key-down transition a keybind delivers via SetOverrideBindingClick — so a bound key
        -- triggers them reliably. (Was AnyUp+AnyDown with a down-guard in each handler to dodge the
        -- resulting double-fire; AnyDown removes both the double-fire and the keybind asymmetry.)
        b:RegisterForClicks("AnyDown")
        b:SetScript("OnClick", func)
    end
    -- Hover color now derives from the user's accent color (same KART.UI:AccentColor +
    -- Darken pattern as KART.UI:CreateModernButton) instead of a hard-coded blue, so this toolbar
    -- matches the rest of the modernized UI's hover feedback. Darken() returns only r, g, b (no
    -- alpha), so capture into locals and pass an explicit alpha to SetBackdropColor.
    b.tooltipText = tooltipText
    b:SetScript("OnEnter", function(self)
        local r, g, bl = KART.UI:AccentColor()
        local dr, dg, db = KAUI.Darken(r, g, bl, 0.35)
        self:SetBackdropColor(dr, dg, db, 1)
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:SetText(self.tooltipText, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropColor(0.1, 0.1, 0.1, 0.8)
        GameTooltip:Hide()
    end)
    return b
end

-- 3. Frame Erstellung (Raidlead Bar)
local rlBar = CreateFrame("Frame", "KART_RaidleadBar", UIParent, "BackdropTemplate")
KART.RaidleadBar = rlBar
rlBar:SetPoint("TOP", UIParent, "TOP", 0, -50)
-- Start hidden and let KART.UpdateRaidleadBarVisibility decide. A frame is shown by default, and
-- that function early-returns while in combat — so a /reload mid-pull (common) would otherwise
-- leave the toolbar stuck on screen at its hard-coded default position, ignoring both the
-- "show bar" setting and the saved position, until combat ends.
rlBar:Hide()
rlBar:SetMovable(true)
-- Same reasoning as the Buff-Check window: the bar saves point/relativePoint/offset, so let WoW keep
-- it on screen rather than restoring a position saved at a bigger resolution into the void.
rlBar:SetClampedToScreen(true)
rlBar:EnableMouse(true)
rlBar:RegisterForDrag("LeftButton")
if rlBar.SetToplevel then rlBar:SetToplevel(true) end

rlBar:SetScript("OnDragStart", function(self)
    if not KART_Settings.lockRaidleadBar or KART.IsEditModeActive() then self:StartMoving() end
end) -- KART_Settings ist eine SavedVariable und daher global zugänglich
rlBar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relativePoint, xOfs, yOfs = self:GetPoint()
    KART_Settings.rlBarPoint = point
    KART_Settings.rlBarRelativePoint = relativePoint
    KART_Settings.rlBarX = xOfs
    KART_Settings.rlBarY = yOfs
end)

KART.UI:SetPixelBackdrop(rlBar, {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
if KART.RegisterEditModeFrame then
    KART.RegisterEditModeFrame(rlBar, "EDIT_MODE_LABEL_RAIDLEAD")
end
KART.UI:ApplyRoundedMask(rlBar, KAUI.CORNER_RADIUS_LG)

function KART.ApplyRaidleadBarLook()
    if InCombatLockdown() then return end
    local s = KART_Settings or {}
    local metrics = KART.RaidleadBarLayoutMetrics(s.rlBarButtonSize or 22)
    local size = metrics.buttonSize

    rlBar:SetSize(metrics.barWidth, metrics.barHeight)
    rlBar:SetScale((s.rlBarScale or 100) / 100)
    rlBar:SetAlpha(math.max(0.2, (s.rlBarAlpha or 100) / 100))
    rlBar:SetBackdropColor(0, 0, 0, math.max(0.1, (s.rlBarBgAlpha or 80) / 100))
    rlBar:SetBackdropBorderColor(0, 0, 0, 1)

    for i, btn in ipairs(rlRaidTargetButtons) do
        btn:SetSize(size, size)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", rlBar, "TOPLEFT", metrics.markerX(i), metrics.row1Y)
        RepositionIcon(btn, size)
    end
    for i, btn in ipairs(rlWorldMarkerButtons) do
        btn:SetSize(size, size)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", rlBar, "TOPLEFT", metrics.markerX(i), metrics.row2Y)
        if btn.marker then btn.marker:SetSize(metrics.markerDotSize, metrics.markerDotSize) end
    end
    local function place(btn, x, y)
        if not btn then return end
        btn:SetSize(size, size)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", rlBar, "TOPLEFT", x, y)
        RepositionIcon(btn, size)
    end
    place(rlClearWmBtn, metrics.clearWmX, metrics.row2Y)
    place(rlReadyBtn, metrics.readyX, metrics.row1Y)
    place(rlBuffBtn, metrics.buffX, metrics.row1Y)
    place(KART.PullBtn, metrics.pullX, metrics.row2Y)
    place(KART.RlToolsBtn, metrics.toolsX, metrics.row2Y)
end

-- Own stratum, not the window-layer slider. Sharing RegisterStrataFrame made the toolbar follow
-- every KART window, which is how it sat on the map. Map canvas is MEDIUM+toplevel, so HIGH/MEDIUM
-- still covers it: with rlBarYieldToMap, drop to LOW while the map is open.
--
-- Hide() on the secure marker buttons is combat-locked. SetFrameStrata is also protected on this
-- bar (SecureActionButtonTemplate children). A WorldMapFrame OnShow hook runs inside Blizzard's
-- ShowUIPanel, so calling SetFrameStrata there is ADDON_ACTION_BLOCKED. Combat skips; Core.lua's
-- PLAYER_REGEN_ENABLED reapplies via UpdateRaidleadBarVisibility.
function KART.ApplyRaidleadBarStrata()
    if InCombatLockdown() then return end
    if KART.IsEditModeActive and KART.IsEditModeActive() then
        rlBar:SetFrameStrata("FULLSCREEN")
        return
    end
    local map = WorldMapFrame
    local yield = KART_Settings and KART_Settings.rlBarYieldToMap
    if yield and map and map.IsShown and map:IsShown() then
        rlBar:SetFrameStrata("LOW")
        return
    end
    local levels = KART.StrataLevels
    local idx = KART_Settings and KART_Settings.rlBarFrameStrata or 4
    if type(idx) ~= "number" or not levels or idx < 1 or idx > #levels then idx = 4 end
    rlBar:SetFrameStrata(levels[idx])
end

local function ScheduleRaidleadBarStrata()
    C_Timer.After(0, KART.ApplyRaidleadBarStrata)
end

local mapHooked
local function HookWorldMap()
    local map = WorldMapFrame
    if mapHooked or not map or not map.HookScript then return end
    mapHooked = true
    map:HookScript("OnShow", ScheduleRaidleadBarStrata)
    map:HookScript("OnHide", ScheduleRaidleadBarStrata)
    KART.ApplyRaidleadBarStrata()
end

KART.ApplyRaidleadBarStrata()

-- 4. Sichtbarkeits-Funktion (im KART Table für Core.lua)
function KART.UpdateRaidleadBarVisibility()
    HookWorldMap()
    if InCombatLockdown() then return end -- Blockiert UI-Änderungen während des Kampfes

    if not (KART_Settings and KART_Settings.showRaidleadBar) then
        UnregisterStateDriver(rlBar, "visibility")
        rlBar:Hide()
        KART.ApplyKeybinds()
        KART.ApplyRaidleadBarStrata()
        if KART.RlToolsPanel then KART.RlToolsPanel:Hide() end
        KART.ApplyBlizzardRaidManagerVisibility(true)
        return
    end

    KART.ApplyRaidleadBarLook()

    rlBar:ClearAllPoints()
    rlBar:SetPoint(KART_Settings.rlBarPoint or "TOP", UIParent, KART_Settings.rlBarRelativePoint or "TOP", KART_Settings.rlBarX or 0, KART_Settings.rlBarY or -50)

    if KART.IsEditModeActive() then
        UnregisterStateDriver(rlBar, "visibility")
        rlBar:Show()
        KART.ApplyKeybinds()
        KART.ApplyRaidleadBarStrata()
        if KART.RefreshEditModeChrome then KART.RefreshEditModeChrome() end
        KART.ApplyBlizzardRaidManagerVisibility(not KART.ShouldHideBlizzardRaidManager())
        return
    end

    -- Combat hide cannot be a Lua Hide(): the marker buttons are SecureActionButtonTemplate.
    -- RegisterStateDriver is set out of combat and the client then hides the bar on pull.
    local hideCombat = KART_Settings.autoHideRaidleadBarCombat
    local hideSolo = KART_Settings.autoHideRaidleadBar
    if hideCombat then
        if hideSolo then
            RegisterStateDriver(rlBar, "visibility", "[combat]hide;[group]show;hide")
        else
            RegisterStateDriver(rlBar, "visibility", "[combat]hide;show")
        end
    else
        UnregisterStateDriver(rlBar, "visibility")
        if hideSolo and not IsInGroup() then
            rlBar:Hide()
        else
            rlBar:Show()
        end
    end
    -- Keep the override bindings in step with visibility: ApplyKeybinds sets them when the bar is
    -- shown and clears them when it isn't, so a hidden bar never leaves a key hijacked.
    KART.ApplyKeybinds()
    KART.ApplyRaidleadBarStrata()
    if not rlBar:IsShown() and KART.RlToolsPanel then
        KART.RlToolsPanel:Hide()
    end
    KART.ApplyBlizzardRaidManagerVisibility(not KART.ShouldHideBlizzardRaidManager())
end

-- Applies every stored keybind as an override click-binding on its target button. Override
-- bindings work for both secure (Ready Check, Clear World Markers) and plain OnClick buttons
-- (Pull Timer, Buff-Checker Toggle) via the same call, and survive combat lockdown once set —
-- only the act of calling SetOverrideBindingClick itself is restricted while in combat, so this
-- must only run out of combat (mirrors KART.UpdateRaidleadBarVisibility's own guard).
function KART.ApplyKeybinds()
    -- A hidden or disabled bar must not keep its keys hijacked: the bindings are override bindings,
    -- so they outrank the player's normal keybinds for the whole session even though the buttons
    -- they click are gone from the screen. Drop them whenever the bar isn't actually shown, and
    -- re-apply from KART.UpdateRaidleadBarVisibility when it comes back.
    if not (KART_Settings and KART_Settings.showRaidleadBar) or not rlBar:IsShown() then
        if not InCombatLockdown() then ClearOverrideBindings(rlBar) end
        return
    end
    if InCombatLockdown() then
        -- Logging in / reloading mid-combat (common in raids) would otherwise silently drop the
        -- keybinds until the next manual bind change. Flag it so the PLAYER_REGEN_ENABLED handler
        -- (Core.lua) re-applies them the moment combat ends.
        KART.keybindsPending = true
        return
    end
    KART.keybindsPending = nil
    ClearOverrideBindings(rlBar)
    local binds = KART_Settings and KART_Settings.keybinds
    if not binds then return end
    for _, action in ipairs(KART.KeybindActions) do
        local key = binds[action.key]
        if key and key ~= "" then
            SetOverrideBindingClick(rlBar, false, key, action.button, "LeftButton")
        end
    end
end

-- 5. Buttons initialisieren
local initMetrics = KART.RaidleadBarLayoutMetrics(22)
-- Zeile 1: Raid Target Marker. Left-click places; right-click clears the target's mark.
for i = 1, 8 do
    local macro = ("/target [@target,noexists,btn:1] player\n/tm [btn:1] %d\n/tm [btn:2] 0"):format(i)
    rlRaidTargetButtons[i] = CreateBarButton(rlBar, initMetrics.markerX(i), initMetrics.row1Y, 22, 22, nil, "Interface\\TargetingFrame\\UI-RaidTargetingIcons", iconCoords[i], nil, macro)
end

-- Zeile 2: World Marker. Left-click places; right-click clears that same marker.
for i = 1, 8 do
    local wmID = tmToWmMap[i]
    local macro = ("/wm [btn:1] %d\n/cwm [btn:2] %d"):format(wmID, wmID)
    local b = CreateBarButton(rlBar, initMetrics.markerX(i), initMetrics.row2Y, 22, 22, nil, nil, nil, nil, macro)
    local color = markerColors[i]
    b.marker = b:CreateTexture(nil, "OVERLAY")
    b.marker:SetColorTexture(color[1], color[2], color[3], 0.9)
    b.marker:SetSize(initMetrics.markerDotSize, initMetrics.markerDotSize)
    b.marker:SetPoint("CENTER")
    rlWorldMarkerButtons[i] = b
end

-- Clear each world marker by number: "/cwm all" only works on English clients
-- because the "all" keyword is localized (e.g. "alle" on German clients), and
-- ClearRaidMarker() is protected, so it must stay a secure macro.
local clearWmMacro = {}
for i = 1, 8 do clearWmMacro[i] = "/cwm " .. i end
rlClearWmBtn = CreateBarButton(rlBar, initMetrics.clearWmX, initMetrics.row2Y, 22, 22, nil, "Interface\\Buttons\\UI-GroupLoot-Pass-Up", nil, nil, table.concat(clearWmMacro, "\n"), L.RL_CLEAR_WM, "KART_RL_ClearWorldMarkersBtn")
rlReadyBtn = CreateBarButton(rlBar, initMetrics.readyX, initMetrics.row1Y, 22, 22, nil, "Interface\\RAIDFRAME\\ReadyCheck-Ready", nil, nil, "/readycheck", L.RL_READYCHECK, "KART_RL_ReadyCheckBtn")

-- Buff-Checker Toggle Button
rlBuffBtn = CreateBarButton(rlBar, initMetrics.buffX, initMetrics.row1Y, 22, 22, function()
    if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then
        KART.BuffCheckFrame:Hide()
    else
        KART.ShowBuffCheck()
    end
end, 135932, nil, nil, nil, L.RL_BUFFCHECK, "KART_RL_BuffCheckToggleBtn") -- Icon: Arkane Brillanz (Buffs)

-- Start the countdown via C_PartyInfo.DoCountdown instead of a "/pull" macro:
-- "/pull" only exists when BigWigs/DBM is installed, while DoCountdown drives the
-- native Blizzard countdown (which those addons display too). Reading the duration
-- at click time also removes the need to rewrite a macrotext attribute on settings
-- changes (which was blocked during combat lockdown). Right-click cancels.
KART.PullBtn = CreateBarButton(rlBar, initMetrics.pullX, initMetrics.row2Y, 22, 22, function(_, button)
    if not (C_PartyInfo and C_PartyInfo.DoCountdown) then return end
    if button == "RightButton" then
        C_PartyInfo.DoCountdown(0)
    else
        C_PartyInfo.DoCountdown(KART_Settings and KART_Settings.pullTimerDuration or 10)
    end
end, "Interface\\ICONS\\Spell_Haste_Duration_01", nil, L.RL_PULL_LABEL, nil, L.RL_PULL_TIMER, "KART_RL_PullTimerBtn")

function KART.ShouldHideBlizzardRaidManager()
    local s = KART_Settings
    return s and s.showRaidleadBar == true and s.hideBlizzardRaidManager == true
end

function KART.ApplyBlizzardRaidManagerVisibility(restore)
    local mgr = _G.CompactRaidFrameManager
    if not mgr then return end
    if InCombatLockdown() then return end
    if KART.ShouldHideBlizzardRaidManager() then
        mgr:Hide()
        return
    end
    if restore and _G.CompactRaidFrameManager_UpdateShown and not KART._restoringCRFM then
        KART._restoringCRFM = true
        CompactRaidFrameManager_UpdateShown()
        KART._restoringCRFM = nil
    end
end

if type(hooksecurefunc) == "function" and _G.CompactRaidFrameManager_UpdateShown then
    hooksecurefunc("CompactRaidFrameManager_UpdateShown", function()
        if KART._restoringCRFM then return end
        KART.ApplyBlizzardRaidManagerVisibility()
    end)
end

local function RestrictPingsLabel()
    local Lx = KART.L
    local get = C_PartyInfo and C_PartyInfo.GetRestrictPings
    local cur = get and get()
    local enum = _G.Enum and _G.Enum.RestrictPingsTo
    if enum then
        if cur == enum.Lead then return Lx.RL_RESTRICT_PINGS_LEAD end
        if cur == enum.Assist then return Lx.RL_RESTRICT_PINGS_ASSIST end
        if cur == enum.TankHealer then return Lx.RL_RESTRICT_PINGS_TANKHEAL end
    end
    return Lx.RL_RESTRICT_PINGS
end

local function RefreshToolsPanel()
    local panel = KART.RlToolsPanel
    if not panel then return end
    local Lx = KART.L
    if KART.RlRolePollBtn and KART.RlRolePollBtn.text then
        KART.RlRolePollBtn.text:SetText(Lx.RL_ROLE_POLL)
    end
    if KART.RlConvertBtn and KART.RlConvertBtn.text then
        if IsInRaid() then
            KART.RlConvertBtn.text:SetText(Lx.RL_CONVERT_PARTY)
        else
            KART.RlConvertBtn.text:SetText(Lx.RL_CONVERT_RAID)
        end
        if KART.UI.FitButtonToLabel then KART.UI:FitButtonToLabel(KART.RlConvertBtn) end
    end
    if KART.RlRestrictPingsBtn and KART.RlRestrictPingsBtn.text then
        KART.RlRestrictPingsBtn.text:SetText(RestrictPingsLabel())
        if KART.UI.FitButtonToLabel then KART.UI:FitButtonToLabel(KART.RlRestrictPingsBtn) end
    end
end

local toolsPanel = CreateFrame("Frame", "KART_RlToolsPanel", UIParent, "BackdropTemplate")
KART.RlToolsPanel = toolsPanel
toolsPanel:SetSize(210, 118)
toolsPanel:SetFrameStrata("DIALOG")
toolsPanel:EnableMouse(true)
toolsPanel:Hide()
KART.UI:SetPixelBackdrop(toolsPanel, {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
toolsPanel:SetBackdropColor(0.06, 0.06, 0.06, 0.95)
toolsPanel:SetBackdropBorderColor(0.22, 0.22, 0.22, 1)
KART.UI:ApplyRoundedMask(toolsPanel, KAUI.CORNER_RADIUS_LG)

local function MakeToolsRow(label, y, onClick)
    local btn = KART.UI:CreateModernButton(toolsPanel, label)
    btn:SetPoint("TOPLEFT", toolsPanel, "TOPLEFT", 12, y)
    btn:SetSize(186, 22)
    btn:SetScript("OnClick", onClick)
    return btn
end

KART.RlRolePollBtn = MakeToolsRow(L.RL_ROLE_POLL, -12, function()
    if InitiateRolePoll then InitiateRolePoll() end
end)

KART.RlConvertBtn = MakeToolsRow(L.RL_CONVERT_RAID, -42, function()
    if not C_PartyInfo then return end
    if IsInRaid() then
        if C_PartyInfo.ConvertToParty then C_PartyInfo.ConvertToParty() end
    else
        if C_PartyInfo.ConvertToRaid then C_PartyInfo.ConvertToRaid() end
    end
    RefreshToolsPanel()
end)

KART.RlRestrictPingsBtn = MakeToolsRow(L.RL_RESTRICT_PINGS, -72, function(self)
    if not (MenuUtil and MenuUtil.CreateContextMenu and C_PartyInfo and C_PartyInfo.SetRestrictPings) then
        return
    end
    local enum = _G.Enum and _G.Enum.RestrictPingsTo
    if not enum then return end
    MenuUtil.CreateContextMenu(self, function(_, rootDescription)
        local Lx = KART.L
        local function selected(v)
            return C_PartyInfo.GetRestrictPings() == v
        end
        local function choose(v)
            C_PartyInfo.SetRestrictPings(v)
            RefreshToolsPanel()
        end
        rootDescription:CreateRadio(Lx.RL_RESTRICT_PINGS_NONE, selected, choose, enum.None)
        rootDescription:CreateRadio(Lx.RL_RESTRICT_PINGS_LEAD, selected, choose, enum.Lead)
        rootDescription:CreateRadio(Lx.RL_RESTRICT_PINGS_ASSIST, selected, choose, enum.Assist)
        rootDescription:CreateRadio(Lx.RL_RESTRICT_PINGS_TANKHEAL, selected, choose, enum.TankHealer)
    end)
end)

KART.RlToolsBtn = CreateBarButton(rlBar, initMetrics.toolsX, initMetrics.row2Y, 22, 22, function()
    if toolsPanel:IsShown() then
        toolsPanel:Hide()
        return
    end
    RefreshToolsPanel()
    toolsPanel:ClearAllPoints()
    toolsPanel:SetPoint("TOPLEFT", KART.RlToolsBtn, "BOTTOMLEFT", 0, -4)
    toolsPanel:Show()
end, "Interface\\Buttons\\UI-OptionsButton", nil, nil, nil, L.RL_TOOLS, "KART_RL_ToolsBtn")

KART.ApplyRaidleadBarLook()

-- Bar buttons are created at file load with the pre-locale (English) tooltip strings;
-- re-point them at the selected language once it's known.
KART.UI:RegisterLocaleRefresher(function()
    local tips = {
        KART_RL_ClearWorldMarkersBtn = KART.L.RL_CLEAR_WM,
        KART_RL_ReadyCheckBtn        = KART.L.RL_READYCHECK,
        KART_RL_BuffCheckToggleBtn   = KART.L.RL_BUFFCHECK,
        KART_RL_PullTimerBtn         = KART.L.RL_PULL_TIMER,
        KART_RL_ToolsBtn             = KART.L.RL_TOOLS,
    }
    for btnName, tip in pairs(tips) do
        local btn = _G[btnName]
        if btn then btn.tooltipText = tip end
    end
    if KART.PullBtn and KART.PullBtn.text then KART.PullBtn.text:SetText(KART.L.RL_PULL_LABEL) end
    RefreshToolsPanel()
end)