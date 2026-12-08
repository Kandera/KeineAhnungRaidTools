local addonName, KART = ...
local KAUI = LibStub("KAUI-1.0")
local L = KART.L

-- Keybinds and the tools panel. RaidleadBar.lua loads first and owns the bar.
-- The combat guard stays inside ApplyKeybinds: override bindings cannot be
-- changed in combat, so a mid-pull reload only flags KART.keybindsPending.
local rlBar = KART.RaidleadBar
local CreateBarButton = KART.CreateRaidleadBarButton
local initMetrics = KART.RaidleadBarLayoutMetrics(22)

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

-- The bar file registers its tooltip refresher first. This one only updates the panel.
KART.UI:RegisterLocaleRefresher(function()
    RefreshToolsPanel()
end)
