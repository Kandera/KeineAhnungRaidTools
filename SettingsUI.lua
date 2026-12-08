local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")
local KAUI = LibStub("KAUI-1.0")
local L = KART.L
local LSM = LibStub("LibSharedMedia-3.0", true)

-- Settings cards for the main window: raidlead, buff check, automation, appearance.
-- MainFrame.lua loads first and creates the panel hosts and KART.CreateTabTitle. These
-- cards build at file load, whether or not a tab is open. The frame, sidebar, scroll,
-- close button, and search stay in MainFrame.lua.

-- Every checkbox/slider below is built at file load time, before Core.lua's ADDON_LOADED handler
-- has created KART_Settings -- passing the table directly here would freeze each widget onto nil
-- forever. Passed as `store` instead of the table itself, so KAUI resolves the current global at
-- click/drag time rather than capturing it now (see ResolveStore in KAUI-1.0.lua).
local function SettingsStore() return KART_Settings end

-- 5. Raidlead Panel Inhalt (Hier binden wir die RaidleadBar ein!)
-- Tab titles are fixed header-zone FontStrings (KART.CreateTabTitle), outside the scroll
-- region; every tab's first card starts uniformly at -12 inside the scroll child, which
-- itself begins just below the artwork's baked divider line.
KART.CreateTabTitle(2, L.TAB_RAIDLEAD)

-- Card groups all Raidlead Bar settings into one visually distinct panel instead of leaving
-- checkboxes/slider floating directly on the tab background.
local rlCard = KART.UI:CreateCard(KART.RaidleadPanel)
rlCard:SetPoint("TOPLEFT", KART.RaidleadPanel, "TOPLEFT", 20, -12)
-- Toggles left, look sliders right: the old stacked cards left the right half of a 500-wide
-- card empty. Same two-column packing as the Buff-Checker card.
rlCard:SetSize(500, 280)

local function PinRlToggle(cb, y)
    cb:ClearAllPoints()
    cb:SetPoint("TOPLEFT", rlCard, "TOPLEFT", 20, y)
    cb.text:SetWidth(190)
    cb.text:SetJustifyH("LEFT")
end

local function PinRlSlider(s, y)
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", rlCard, "TOPLEFT", 260, y)
end

-- Checkbox zur Aktivierung
KART.CbActivate = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarCheck", label = L.SET_RL_ACTIVATE,
    store = SettingsStore, key = "showRaidleadBar", y = -20,
    onChanged = function()
        KART.UpdateRaidleadBarVisibility() -- Funktion aus RaidleadBar.lua
        KART.RefreshModuleChips()
    end,
    tooltip = L.DESC_RL_ACTIVATE,
})
PinRlToggle(KART.CbActivate, -20)

-- Checkbox zum Sperren
KART.CbLock = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarLockCheck", label = L.SET_RL_LOCK,
    store = SettingsStore, key = "lockRaidleadBar", y = -50,
    tooltip = L.DESC_RL_LOCK,
})
PinRlToggle(KART.CbLock, -50)

-- Checkbox für Auto-Hide
KART.CbAutoHide = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarAutoHideCheck", label = L.SET_RL_AUTOHIDE,
    store = SettingsStore, key = "autoHideRaidleadBar", y = -80,
    onChanged = function()
        KART.UpdateRaidleadBarVisibility() -- Funktion aus RaidleadBar.lua
    end,
    tooltip = L.DESC_RL_AUTOHIDE,
})
PinRlToggle(KART.CbAutoHide, -80)

KART.CbAutoHideCombat = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarCombatHideCheck", label = L.SET_RL_AUTOHIDE_COMBAT,
    store = SettingsStore, key = "autoHideRaidleadBarCombat", y = -110,
    onChanged = function()
        KART.UpdateRaidleadBarVisibility()
    end,
    tooltip = L.DESC_RL_AUTOHIDE_COMBAT,
})
PinRlToggle(KART.CbAutoHideCombat, -110)

KART.CbRlBarYieldMap = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarYieldMapCheck", label = L.SET_RL_YIELD_MAP,
    store = SettingsStore, key = "rlBarYieldToMap", y = -140,
    onChanged = function()
        if KART.ApplyRaidleadBarStrata then KART.ApplyRaidleadBarStrata() end
    end,
    tooltip = L.DESC_RL_YIELD_MAP,
})
PinRlToggle(KART.CbRlBarYieldMap, -140)

-- Ready-check reason prompt. Sits on this tab because the ready check itself is a Raidlead Bar
-- button; the dialog it controls lives in Core.lua (KART.ShowReadyCheckReasonDialog). The label
-- is long in both locales, so it stays in the left column and wraps rather than stretching
-- the card back to a single unused-right column.
KART.CbRcReasonDialog = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RcReasonDialogCheck", label = L.SET_RL_RC_REASON,
    store = SettingsStore, key = "rcReasonDialog", y = -175,
    tooltip = L.DESC_RL_RC_REASON,
})
PinRlToggle(KART.CbRcReasonDialog, -175)

KART.CbHideBlizzardRaidManager = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_HideBlizzardRaidManagerCheck", label = L.SET_RL_HIDE_BLIZZARD,
    store = SettingsStore, key = "hideBlizzardRaidManager", y = -210,
    onChanged = function()
        if KART.ApplyBlizzardRaidManagerVisibility then
            KART.ApplyBlizzardRaidManagerVisibility(not (KART.ShouldHideBlizzardRaidManager
                and KART.ShouldHideBlizzardRaidManager()))
        end
    end,
    tooltip = L.DESC_RL_HIDE_BLIZZARD,
})
PinRlToggle(KART.CbHideBlizzardRaidManager, -210)

-- Pull-Timer Slider: the pull button (RaidleadBar.lua) reads pullTimerDuration
-- at click time, so no macrotext attribute needs updating here anymore.
KART.PullSlider = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_PullTimerSlider", label = L.SET_PULL_TIMER,
    min = 5, max = 30, store = SettingsStore, key = "pullTimerDuration", y = -20,
    tooltip = L.DESC_PULL_TIMER,
})
PinRlSlider(KART.PullSlider, -36)

KART.SldRlBarStrata = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarStrataSlider", label = L.SET_RL_STRATA,
    min = 1, max = #KART.StrataLevels, store = SettingsStore, key = "rlBarFrameStrata", y = -64,
    tooltip = L.DESC_RL_STRATA,
    onChanged = function()
        if KART.ApplyRaidleadBarStrata then KART.ApplyRaidleadBarStrata() end
    end,
    valueIsText = true,
})
PinRlSlider(KART.SldRlBarStrata, -80)
local function UpdateRlBarStrataSliderText(self)
    self.valueText:SetText(KART.StrataSliderLabel(self:GetValue()))
end
KART.SldRlBarStrata:HookScript("OnValueChanged", UpdateRlBarStrataSliderText)
KART.SldRlBarStrata:HookScript("OnShow", UpdateRlBarStrataSliderText)

KART.SldRlBarScale = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarScaleSlider", label = L.SET_RL_SCALE,
    min = 50, max = 150, store = SettingsStore, key = "rlBarScale", y = -108,
    onChanged = function()
        if KART.ApplyRaidleadBarLook then KART.ApplyRaidleadBarLook() end
    end,
    tooltip = L.DESC_RL_SCALE,
})
PinRlSlider(KART.SldRlBarScale, -124)

KART.SldRlBarButtonSize = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarButtonSizeSlider", label = L.SET_RL_BUTTON_SIZE,
    min = 16, max = 32, store = SettingsStore, key = "rlBarButtonSize", y = -152,
    onChanged = function()
        if KART.ApplyRaidleadBarLook then KART.ApplyRaidleadBarLook() end
    end,
    tooltip = L.DESC_RL_BUTTON_SIZE,
})
PinRlSlider(KART.SldRlBarButtonSize, -168)

KART.SldRlBarAlpha = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarAlphaSlider", label = L.SET_RL_ALPHA,
    min = 20, max = 100, store = SettingsStore, key = "rlBarAlpha", y = -196,
    onChanged = function()
        if KART.ApplyRaidleadBarLook then KART.ApplyRaidleadBarLook() end
    end,
    tooltip = L.DESC_RL_ALPHA,
})
PinRlSlider(KART.SldRlBarAlpha, -212)

-- Keybind card: heading sits above the card, same pattern as Auto Combat Log.
local kbTitle = KART.RaidleadPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
kbTitle:SetPoint("TOPLEFT", rlCard, "BOTTOMLEFT", 0, -18)
kbTitle:SetText(L.LABEL_RL_KEYBINDS)
KART.UI:RegisterLabel(kbTitle)

local kbCard = KART.UI:CreateCard(KART.RaidleadPanel)
kbCard:SetPoint("TOPLEFT", kbTitle, "BOTTOMLEFT", 0, -10)
kbCard:SetSize(500, 148)

-- [actionKey] = its bind button. Read back by the locale refresher, by KART.SyncSettingsToUI (which
-- repaints every caption after a profile load) and by StartCapture, which updates the caption of a
-- DIFFERENT action when it takes that action's key away. One registry — don't add a second local one.
KART.KeybindButtons = {}
local kbLabels = {
    readyCheck = L.KB_READYCHECK,
    clearWorldMarkers = L.KB_CLEARWM,
    pullTimer = L.KB_PULLTIMER,
    buffCheckToggle = L.KB_BUFFCHECK,
}

-- Invisible key-listener used only while a bind-button is in capture mode; created once and
-- reused for whichever button is currently capturing (only one capture can be active at a time).
local kbListener = CreateFrame("Frame", nil, kbCard)
KART.KeybindListener = kbListener -- so the capture rules can be exercised from tests/test_mainframe.lua
kbListener:Hide()
kbListener:EnableKeyboard(true)
kbListener:SetPropagateKeyboardInput(false)

-- The bind button currently in capture mode, if any (only one capture is active at a time).
local kbActiveBtn

local function StopCapture(activeBtn)
    kbListener:Hide()
    kbListener:SetScript("OnKeyDown", nil)
    kbActiveBtn = nil
    if activeBtn then
        local current = KART_Settings and KART_Settings.keybinds and KART_Settings.keybinds[activeBtn.actionKey]
        activeBtn.text:SetText(current and current ~= "" and current or L.KB_NOT_BOUND)
    end
end

local function StartCapture(btn)
    -- Cancel any capture already in progress on a different button, so its caption doesn't stay
    -- stuck on "press a key".
    if kbActiveBtn and kbActiveBtn ~= btn then
        StopCapture(kbActiveBtn)
    end
    kbActiveBtn = btn
    btn.text:SetText(L.KB_PRESS_KEY)
    kbListener:Show()
    kbListener:SetScript("OnKeyDown", function(_, keyPressed)
        if keyPressed == "ESCAPE" then
            StopCapture(btn)
            return
        end
        -- Ignore bare modifier presses — wait for the actual key that completes the chord.
        if keyPressed == "LSHIFT" or keyPressed == "RSHIFT"
            or keyPressed == "LCTRL" or keyPressed == "RCTRL"
            or keyPressed == "LALT" or keyPressed == "RALT" then
            return
        end
        local binding = keyPressed
        if IsShiftKeyDown() then binding = "SHIFT-" .. binding end
        if IsControlKeyDown() then binding = "CTRL-" .. binding end
        if IsAltKeyDown() then binding = "ALT-" .. binding end
        -- Take the key off whoever else holds it, the way Blizzard's own keybind UI does. Two
        -- actions sharing a binding isn't something KART.ApplyKeybinds can honour: it sets one
        -- override per action in list order, so the later action simply won and the earlier button
        -- went on displaying a key that did nothing. Stealing it makes the settings tell the truth.
        for _, other in ipairs(KART.KeybindActions) do
            if other.key ~= btn.actionKey and KART_Settings.keybinds[other.key] == binding then
                KART_Settings.keybinds[other.key] = nil
                local otherBtn = KART.KeybindButtons[other.key]
                if otherBtn then otherBtn.text:SetText(L.KB_NOT_BOUND) end
            end
        end
        KART_Settings.keybinds[btn.actionKey] = binding
        KART.ApplyKeybinds()
        StopCapture(btn)
    end)
end

-- Cancel an in-progress capture when the panel hides (tab switch or window close) — otherwise the
-- key listener silently resumes on reopen and binds the next keypress the player makes.
kbCard:HookScript("OnHide", function()
    if kbActiveBtn then StopCapture(kbActiveBtn) end
end)

local kbRowLabels = {}
for i, action in ipairs(KART.KeybindActions) do
    local yOff = -20 - (i - 1) * 30

    local label = kbCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", kbCard, "TOPLEFT", 20, yOff)
    label:SetText(kbLabels[action.key])
    KART.UI:RegisterLabel(label)
    kbRowLabels[action.key] = label

    -- KART_Settings doesn't exist yet at this point in addon load (see load-order note above) —
    -- use the static placeholder; Step 2 below syncs the real value once ADDON_LOADED fires.
    local btn = KART.UI:CreateModernButton(kbCard, L.KB_NOT_BOUND, L.DESC_KEYBINDS)
    btn:SetPoint("TOPLEFT", kbCard, "TOPLEFT", 260, yOff + 6)
    btn:SetSize(150, 22)
    btn.actionKey = action.key
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", function(self, button)
        if InCombatLockdown() then
            self.text:SetText(L.KB_NOT_IN_COMBAT)
            C_Timer.After(1, function()
                local current = KART_Settings and KART_Settings.keybinds and KART_Settings.keybinds[self.actionKey]
                self.text:SetText(current and current ~= "" and current or L.KB_NOT_BOUND)
            end)
            return
        end
        if button == "RightButton" then
            KART_Settings.keybinds[self.actionKey] = nil
            KART.ApplyKeybinds()
            self.text:SetText(L.KB_NOT_BOUND)
        else
            StartCapture(self)
        end
    end)
    KART.KeybindButtons[action.key] = btn
end

-- 6. BuffChecker Panel Inhalt
KART.CreateTabTitle(3, L.LABEL_BUFFCHECK_SETTINGS)

local bcCard = KART.UI:CreateCard(KART.BuffCheckPanel)
bcCard:SetPoint("TOPLEFT", KART.BuffCheckPanel, "TOPLEFT", 20, -12)
bcCard:SetSize(500, 160)

-- Master switch: fully disables the Buff-Checker window/UI (saves CPU). The KART Sync responder
-- (oil/ilvl/gear) keeps answering regardless, so the raid leader still sees accurate data for you.
-- Labels must not cross into the neighboring column / past the card edge (FontStrings don't clip).
KART.CbBcModuleEnabled = KART.UI:CreateSettingsCheckbox(bcCard, {
    name = "KART_BcModuleEnabled", label = L.SET_BC_MODULE_ENABLED,
    store = SettingsStore, key = "bcModuleEnabled", y = -20,
    tooltip = L.DESC_BC_MODULE_ENABLED,
    onChanged = function() KART.RefreshModuleChips() end,
})
KART.CbBcModuleEnabled.text:SetWidth(190)
KART.CbBcModuleEnabled.text:SetJustifyH("LEFT")

KART.CbShowBuffCheck = KART.UI:CreateSettingsCheckbox(bcCard, {
    name = "KART_ShowBuffCheck", label = L.SET_BC_READYCHECK,
    store = SettingsStore, key = "showBuffCheck", y = -50,
    tooltip = L.DESC_BC_READYCHECK,
})
KART.CbShowBuffCheck.text:SetWidth(190)
KART.CbShowBuffCheck.text:SetJustifyH("LEFT")

KART.CbGrayOffline = KART.UI:CreateSettingsCheckbox(bcCard, {
    name = "KART_GrayOffline", label = L.SET_GRAY_OFFLINE,
    store = SettingsStore, key = "grayOffline", y = -80,
    tooltip = L.DESC_GRAY_OFFLINE,
})

KART.BtnBuffPreview = KART.UI:CreateModernButton(bcCard, L.BTN_BUFF_PREVIEW)
KART.BtnBuffPreview:SetPoint("TOPLEFT", bcCard, "TOPLEFT", 20, -115)
KART.BtnBuffPreview:SetScript("OnClick", function()
    if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then
        KART.BuffCheckFrame:Hide()
    else
        KART.ShowBuffCheck()
        KART.UpdateBuffCheck(true)
    end
end)

KART.SldBuffCheckAlpha = KART.UI:CreateSettingsSlider(bcCard, {
    name = "KART_BuffCheckAlphaSlider", label = L.SET_BC_ALPHA,
    min = 0, max = 100, store = SettingsStore, key = "buffCheckAlpha", y = -30,
    tooltip = L.DESC_BC_ALPHA,
    onChanged = function() KART.UpdateStyles() end,
})
KART.SldBuffCheckAlpha:ClearAllPoints()
KART.SldBuffCheckAlpha:SetPoint("TOPLEFT", bcCard, "TOPLEFT", 260, -46)
KART.SldCombatDelay = KART.UI:CreateSettingsSlider(bcCard, {
    name = "KART_BuffCheckCombatDelaySlider", label = L.SET_BC_COMBAT_DELAY,
    min = 0, max = 30, store = SettingsStore, key = "bcCombatDelay", y = -90,
    tooltip = L.DESC_BC_COMBAT_DELAY,
})
KART.SldCombatDelay:ClearAllPoints()
KART.SldCombatDelay:SetPoint("TOPLEFT", bcCard, "TOPLEFT", 260, -106)

-- 7. Automation panel: promote/invite settings grouped into a card.
KART.CreateTabTitle(1, L.TAB_PROMOTE)

local autoEnableCard = KART.UI:CreateCard(KART.PromotePanel)
autoEnableCard:SetPoint("TOPLEFT", KART.PromotePanel, "TOPLEFT", 20, -12)
autoEnableCard:SetSize(500, 50)
KART.CbAutoModule = KART.UI:CreateSettingsCheckbox(autoEnableCard, {
    name = "KART_AutoModuleEnabled", label = L.SET_AUTO_MODULE_ENABLED,
    store = SettingsStore, key = "autoModuleEnabled", y = -20,
    tooltip = L.DESC_AUTO_MODULE_ENABLED,
    onChanged = function() KART.RefreshModuleChips() end,
})
KART.CbAutoModule.text:SetWidth(430)
KART.CbAutoModule.text:SetJustifyH("LEFT")

local autoCard = KART.UI:CreateCard(KART.PromotePanel)
autoCard:SetPoint("TOPLEFT", autoEnableCard, "BOTTOMLEFT", 0, -12)
autoCard:SetSize(500, 250)

local promLabel = autoCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
promLabel:SetPoint("TOPLEFT", autoCard, "TOPLEFT", 20, -15)
promLabel:SetText(L.LABEL_PROMOTE_NAMES)
KART.UI:RegisterLabel(promLabel)

KART.PromoteEditBox = KART.UI:CreateStyledEditBox(autoCard, "KART_PromoteEditBox")
KART.PromoteEditBox:SetSize(460, 28)
KART.PromoteEditBox:SetPoint("TOPLEFT", promLabel, "BOTTOMLEFT", 0, -8)
KART.PromoteEditBox:SetScript("OnTextChanged", function(self)
    KART_Settings.promoteNames = self:GetText()
    KART.UpdateCache()
end) -- KART_Settings ist eine SavedVariable

local invLabel = autoCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
invLabel:SetPoint("TOPLEFT", KART.PromoteEditBox, "BOTTOMLEFT", 0, -14)
invLabel:SetText(L.LABEL_INVITE_KEYWORDS)
KART.UI:RegisterLabel(invLabel)

KART.InviteEditBox = KART.UI:CreateStyledEditBox(autoCard, "KART_InviteEditBox")
KART.InviteEditBox:SetSize(460, 28)
KART.InviteEditBox:SetPoint("TOPLEFT", invLabel, "BOTTOMLEFT", 0, -8)
KART.InviteEditBox:SetScript("OnTextChanged", function(self)
    KART_Settings.inviteKeywords = self:GetText()
    KART.UpdateCache()
end)

-- SettingsUI.lua runs before Core.lua's ADDON_LOADED, which is when KART_Settings first exists.
-- Chip Refresh/OnClick must not index it at file-load time; SyncSettingsToUI paints them after.
local function InviteChannels()
    if not KART_Settings then return nil end
    KART_Settings.inviteChannels = KART_Settings.inviteChannels or {}
    return KART_Settings.inviteChannels
end

local chanLabel = autoCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
chanLabel:SetPoint("TOPLEFT", KART.InviteEditBox, "BOTTOMLEFT", 0, -14)
chanLabel:SetText(L.SET_INVITE_CHANNELS)
KART.UI:RegisterLabel(chanLabel)

local function CreateInviteChannelChip(parent, label, key, xOff)
    local btn = KART.UI:CreateModernButton(parent, label)
    btn:SetSize(108, 22)
    btn:SetPoint("TOPLEFT", chanLabel, "BOTTOMLEFT", xOff, -8)
    btn.tooltipText = L["DESC_INVITE_CHANNEL_" .. key]
    local function paint(on)
        local r, g, b = KART.UI:AccentColor()
        if on then
            btn:SetBackdropColor(r, g, b, 0.55)
            btn:SetBackdropBorderColor(r, g, b, 1)
            btn.text:SetTextColor(1, 1, 1)
        else
            btn:SetBackdropColor(0.08, 0.08, 0.08, 0.9)
            btn:SetBackdropBorderColor(0.22, 0.22, 0.22, 1)
            btn.text:SetTextColor(0.55, 0.55, 0.55)
        end
    end
    local function refresh()
        local ch = InviteChannels()
        if not ch then return end
        btn.chipOn = ch[key] == true
        paint(btn.chipOn)
    end
    btn:SetScript("OnClick", function()
        local ch = InviteChannels()
        if not ch then return end
        ch[key] = not ch[key]
        if key == "GUILD" then KART_Settings.inviteViaGuildChat = ch[key] end
        refresh()
    end)
    -- CreateModernButton's OnLeave always paints the resting gray, which would make an ON chip
    -- look off the moment the mouse leaves. Hover/leave keep the on/off fill and only lift it.
    btn:SetScript("OnEnter", function(self)
        local r, g, b = KART.UI:AccentColor()
        if self.chipOn then
            local lr, lg, lb = KAUI.Lighten(r, g, b, 0.12)
            self:SetBackdropColor(lr, lg, lb, 0.75)
        else
            self:SetBackdropColor(0.18, 0.18, 0.18, 1)
        end
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.text:GetText() or "", 1, 1, 1)
            GameTooltip:AddLine(self.tooltipText, nil, nil, nil, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        refresh()
    end)
    btn.Refresh = refresh
    refresh()
    return btn
end

KART.InviteChannelChips = {
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_WHISPER, "WHISPER", 0),
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_BN, "BN", 114),
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_GUILD, "GUILD", 228),
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_OFFICER, "OFFICER", 342),
}

KART.CbAutoRaid = KART.UI:CreateSettingsCheckbox(autoCard, {
    name = "KART_AutoRaidCheck", label = L.SET_AUTO_RAID,
    store = SettingsStore, key = "autoConvertToRaid", y = -200,
    tooltip = L.DESC_AUTO_RAID,
})
KART.CbAutoRaid:ClearAllPoints()
KART.CbAutoRaid:SetPoint("TOPLEFT", KART.InviteChannelChips[1], "BOTTOMLEFT", 0, -14)
KART.CbAutoRaid.text:SetWidth(430)
KART.CbAutoRaid.text:SetJustifyH("LEFT")

local guildCard = KART.UI:CreateCard(KART.PromotePanel)
guildCard:SetPoint("TOPLEFT", autoCard, "BOTTOMLEFT", 0, -12)
guildCard:SetSize(500, 190)
KART.GuildInviteCard = guildCard

local giLabel = guildCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
giLabel:SetPoint("TOPLEFT", guildCard, "TOPLEFT", 20, -15)
giLabel:SetText(L.LABEL_GUILD_INVITE)
KART.UI:RegisterLabel(giLabel)
KART.GuildInviteLabel = giLabel

KART.GuildInviteHint = guildCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.GuildInviteHint:SetPoint("TOPLEFT", giLabel, "BOTTOMLEFT", 0, -10)
KART.GuildInviteHint:SetWidth(460)
KART.GuildInviteHint:SetJustifyH("LEFT")
KART.GuildInviteHint:SetText(L.GI_HINT_NOT_GUILD)
KART.UI:RegisterLabel(KART.GuildInviteHint)

KART.GuildRankChipHost = CreateFrame("Frame", nil, guildCard)
KART.GuildRankChipHost:SetPoint("TOPLEFT", giLabel, "BOTTOMLEFT", 0, -8)
KART.GuildRankChipHost:SetSize(460, 84)
KART.GuildRankChips = {}

local function InviteGuildRankSet()
    if not KART_Settings then return nil end
    KART_Settings.inviteGuildRanks = KART_Settings.inviteGuildRanks or {}
    return KART_Settings.inviteGuildRanks
end

local function CreateGuildRankChip(parent)
    local btn = KART.UI:CreateModernButton(parent, "")
    btn:SetSize(108, 22)
    local function paint(on)
        local r, g, b = KART.UI:AccentColor()
        if on then
            btn:SetBackdropColor(r, g, b, 0.55)
            btn:SetBackdropBorderColor(r, g, b, 1)
            btn.text:SetTextColor(1, 1, 1)
        else
            btn:SetBackdropColor(0.08, 0.08, 0.08, 0.9)
            btn:SetBackdropBorderColor(0.22, 0.22, 0.22, 1)
            btn.text:SetTextColor(0.55, 0.55, 0.55)
        end
    end
    local function refresh()
        local ranks = InviteGuildRankSet()
        if not ranks or btn.rankIndex == nil then return end
        btn.chipOn = ranks[btn.rankIndex] == true
        paint(btn.chipOn)
    end
    btn:SetScript("OnClick", function()
        local ranks = InviteGuildRankSet()
        if not ranks or btn.rankIndex == nil then return end
        ranks[btn.rankIndex] = not ranks[btn.rankIndex]
        refresh()
    end)
    btn:SetScript("OnEnter", function(self)
        local r, g, b = KART.UI:AccentColor()
        if self.chipOn then
            local lr, lg, lb = KAUI.Lighten(r, g, b, 0.12)
            self:SetBackdropColor(lr, lg, lb, 0.75)
        else
            self:SetBackdropColor(0.18, 0.18, 0.18, 1)
        end
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.text:GetText() or "", 1, 1, 1)
            GameTooltip:AddLine(self.tooltipText, nil, nil, nil, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        refresh()
    end)
    btn.Refresh = refresh
    return btn
end

function KART.RefreshGuildRankChips()
    local host = KART.GuildRankChipHost
    if not host then return end
    local chips = KART.GuildRankChips
    local n = 0
    if IsInGuild() and GuildControlGetNumRanks then
        n = GuildControlGetNumRanks() or 0
    end
    for _, chip in ipairs(chips) do chip:Hide() end
    if n == 0 then
        if KART.GuildInviteHint then
            KART.GuildInviteHint:SetText(KART.L.GI_HINT_NOT_GUILD)
            KART.GuildInviteHint:Show()
        end
        host:SetHeight(8)
        if KART.BtnGuildInvite then KART.BtnGuildInvite:Disable() end
        return
    end
    if KART.GuildInviteHint then KART.GuildInviteHint:Hide() end
    if KART.BtnGuildInvite then KART.BtnGuildInvite:Enable() end
    local cols, w, h, gap = 4, 108, 22, 6
    local rows = math.ceil(n / cols)
    host:SetHeight(rows * (h + gap) - gap)
    for i = 1, n do
        local chip = chips[i]
        if not chip then
            chip = CreateGuildRankChip(host)
            chips[i] = chip
        end
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", host, "TOPLEFT", col * (w + gap), -row * (h + gap))
        chip.rankIndex = i - 1
        local rankName = GuildControlGetRankName(i) or ("#" .. i)
        chip.text:SetText((rankName:gsub("|", "||")))
        chip.tooltipText = KART.L.DESC_GUILD_INVITE
        chip:Show()
        chip:Refresh()
    end
end

KART.BtnGuildInvite = KART.UI:CreateModernButton(guildCard, L.BTN_GUILD_INVITE, L.DESC_GUILD_INVITE)
KART.BtnGuildInvite:SetSize(130, 24)
KART.BtnGuildInvite:SetPoint("TOPLEFT", KART.GuildRankChipHost, "BOTTOMLEFT", 0, -12)
KART.BtnGuildInvite:SetScript("OnClick", function()
    if KART.InviteGuildRanks then KART.InviteGuildRanks() end
end)
KART.UI:FitButtonToLabel(KART.BtnGuildInvite)
KART.RefreshGuildRankChips()

-- Auto Combat Log card: content filters for AutoLog.lua. Widget callbacks re-evaluate
-- immediately so toggling a filter while already inside an instance takes effect without
-- re-zoning (including stopping an addon-owned log when the master switch goes off).
local alTitle = KART.PromotePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
alTitle:SetPoint("TOPLEFT", guildCard, "BOTTOMLEFT", 0, -18)
alTitle:SetText(L.LABEL_AUTOLOG)
KART.UI:RegisterLabel(alTitle)

local alCard = KART.UI:CreateCard(KART.PromotePanel)
alCard:SetPoint("TOPLEFT", alTitle, "BOTTOMLEFT", 0, -10)
alCard:SetSize(500, 170)

local function AutoLogChanged()
    if KART.AutoLog then KART.AutoLog.Evaluate() end
end

KART.CbAlEnabled = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlEnabled", label = L.SET_AL_ENABLED,
    store = SettingsStore, key = "autoLogEnabled", y = -20,
    onChanged = AutoLogChanged, tooltip = L.DESC_AL_ENABLED,
})
KART.CbAlEnabled.text:SetWidth(430)
KART.CbAlEnabled.text:SetJustifyH("LEFT")
KART.CbAlRaidLFR = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidLFR", label = L.SET_AL_RAID_LFR,
    store = SettingsStore, key = "autoLogRaidLFR", y = -50,
    onChanged = AutoLogChanged,
})
KART.CbAlRaidNormal = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidNormal", label = KART.IS_FOREVER and L.SET_AL_RAIDS or L.SET_AL_RAID_NORMAL,
    store = SettingsStore, key = "autoLogRaidNormal", y = -80,
    onChanged = AutoLogChanged,
})
KART.CbAlRaidHeroic = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidHeroic", label = L.SET_AL_RAID_HEROIC,
    store = SettingsStore, key = "autoLogRaidHeroic", y = -110,
    onChanged = AutoLogChanged,
})
KART.CbAlRaidMythic = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidMythic", label = L.SET_AL_RAID_MYTHIC,
    store = SettingsStore, key = "autoLogRaidMythic", y = -140,
    onChanged = AutoLogChanged,
})
KART.CbAlMythicPlus = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlMythicPlus", label = L.SET_AL_MPLUS,
    store = SettingsStore, key = "autoLogMythicPlus", y = -50,
    onChanged = AutoLogChanged,
})
KART.CbAlMythicPlus:ClearAllPoints()
KART.CbAlMythicPlus:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -50)
KART.CbAlMythicPlus.text:SetWidth(192)
KART.CbAlMythicPlus.text:SetJustifyH("LEFT")
KART.SldAlMinKey = KART.UI:CreateSettingsSlider(alCard, {
    name = "KART_AlMinKeySlider", label = L.SET_AL_MIN_KEY,
    min = 2, max = 20, store = SettingsStore, key = "autoLogMinKey", y = -80,
    tooltip = L.DESC_AL_MIN_KEY,
})
KART.SldAlMinKey:HookScript("OnValueChanged", AutoLogChanged)
KART.SldAlMinKey:ClearAllPoints()
KART.SldAlMinKey:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -96)
KART.CbAlDungeons = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlDungeons", label = KART.IS_FOREVER and L.SET_AL_DUNGEONS_FOREVER or L.SET_AL_DUNGEONS,
    store = SettingsStore, key = "autoLogDungeons", y = -110,
    onChanged = AutoLogChanged,
})
KART.CbAlDungeons:ClearAllPoints()
KART.CbAlDungeons:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -110)
KART.CbAlDungeons.text:SetWidth(192)
KART.CbAlDungeons.text:SetJustifyH("LEFT")
KART.CbAlDelves = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlDelves", label = L.SET_AL_DELVES,
    store = SettingsStore, key = "autoLogDelves", y = -140,
    onChanged = AutoLogChanged,
})
KART.CbAlDelves:ClearAllPoints()
KART.CbAlDelves:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -140)
KART.CbAlDelves.text:SetWidth(192)
KART.CbAlDelves.text:SetJustifyH("LEFT")

-- WoW Forever: vanilla content has one raid difficulty and no keystones or delves, so the card
-- keeps two switches, Raids and Dungeons, side by side (see AutoLog.lua).
if KART.IS_FOREVER then
    for _, w in ipairs({ KART.CbAlRaidLFR, KART.CbAlRaidHeroic, KART.CbAlRaidMythic,
                         KART.CbAlMythicPlus, KART.SldAlMinKey, KART.CbAlDelves }) do
        w:Hide()
    end
    KART.CbAlDungeons:ClearAllPoints()
    KART.CbAlDungeons:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -50)
    alCard:SetSize(500, 80)
end

-- 8. Settings Panel Inhalt
KART.CreateTabTitle(4, L.LABEL_GENERAL_SETTINGS)

-- Card: window-level interface options
local ifCard = KART.UI:CreateCard(KART.SettingsPanel)
ifCard:SetPoint("TOPLEFT", KART.SettingsPanel, "TOPLEFT", 20, -12)
ifCard:SetSize(242, 215)

KART.CbMinimap = KART.UI:CreateSettingsCheckbox(ifCard, {
    name = "KART_MinimapCheck", label = L.SET_MINIMAP,
    store = SettingsStore, key = "showMinimapIcon", y = -20,
    onChanged = function()
        KART.UpdateMinimapButton()
    end,
    tooltip = L.DESC_MINIMAP,
})
KART.SldUiScale = KART.UI:CreateSettingsSlider(ifCard, {
    name = "KART_UiScaleSlider", label = L.SET_UI_SCALE,
    min = 50, max = 150, store = SettingsStore, key = "uiScale", y = -60,
    tooltip = L.DESC_UI_SCALE,
    onChanged = function() KART.UpdateStyles() end,
})
-- Applying SetScale live while dragging rescales the window under the cursor, which shifts the
-- cursor's position on the track and makes the thumb jump back and forth. UpdateStyles skips the
-- scale during the drag (checks isDragging, set by the factory); apply the final value on release.
-- This hook runs after the factory's own OnMouseUp hook, so isDragging is already false here.
KART.SldUiScale:HookScript("OnMouseUp", function() KART.UpdateStyles() end)
KART.SldBgAlpha = KART.UI:CreateSettingsSlider(ifCard, {
    name = "KART_BgAlphaSlider", label = L.SET_BG_ALPHA,
    min = 20, max = 100, store = SettingsStore, key = "bgAlpha", y = -105,
    tooltip = L.DESC_BG_ALPHA,
    onChanged = function() KART.UpdateStyles() end,
})

-- Window layer slider: value is an index into KART.StrataLevels, shown as the strata name
-- instead of the raw number (the factory's own handler writes the number first, this hook
-- overwrites it right after; OnShow covers the case where the initial SetValue doesn't fire
-- because the saved value equals the slider's current one).
KART.SldFrameStrata = KART.UI:CreateSettingsSlider(ifCard, {
    name = "KART_FrameStrataSlider", label = L.SET_FRAME_STRATA,
    min = 1, max = #KART.StrataLevels, store = SettingsStore, key = "frameStrata", y = -150,
    tooltip = L.DESC_FRAME_STRATA,
    onChanged = function() KART.UpdateStyles() end,
    valueIsText = true, -- shows the stratum NAME, so its value box stays read-only
})
local function UpdateStrataSliderText(self)
    self.valueText:SetText(KART.StrataSliderLabel(self:GetValue()))
end
KART.SldFrameStrata:HookScript("OnValueChanged", UpdateStrataSliderText)
KART.SldFrameStrata:HookScript("OnShow", UpdateStrataSliderText)

-- Card: text rendering
local txtCard = KART.UI:CreateCard(KART.SettingsPanel)
txtCard:SetPoint("TOPLEFT", ifCard, "TOPRIGHT", 16, 0)
txtCard:SetSize(242, 215)

KART.SldMenuSize = KART.UI:CreateSettingsSlider(txtCard, {
    name = "KART_MenuSizeSlider", label = L.LABEL_FONT_SIZE_MENU,
    min = 8, max = 20, store = SettingsStore, key = "menuFontSize", y = -20,
    tooltip = L.DESC_MENU_SIZE,
    onChanged = function() KART.UpdateStyles() end,
})
KART.SldContentSize = KART.UI:CreateSettingsSlider(txtCard, {
    name = "KART_ContentSizeSlider", label = L.LABEL_FONT_SIZE_CONTENT,
    min = 8, max = 20, store = SettingsStore, key = "contentFontSize", y = -65,
    tooltip = L.DESC_CONTENT_SIZE,
    onChanged = function() KART.UpdateStyles() end,
})

-- Schriftart Button
KART.BtnFont = KART.UI:CreateModernButton(txtCard, L.BTN_SELECT_FONT, L.DESC_SELECT_FONT)
KART.BtnFont:SetPoint("TOPLEFT", txtCard, "TOPLEFT", 20, -125)
KART.BtnFont:SetScript("OnClick", function(self)
    MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
        rootDescription:CreateTitle(L.BTN_SELECT_FONT)
        if LSM then
            local fonts = LSM:List("font")
            for _, name in ipairs(fonts) do
                rootDescription:CreateButton(name, function()
                    KART_Settings.fontName = name
                    KART.UpdateStyles()
                    self.text:SetText(L.BTN_FONT_PREFIX .. name)
                end)
            end
        else
            -- No LibSharedMedia: only the built-in default is available — make the entry actually
            -- apply it (set + restyle + relabel) instead of being a dead no-op button.
            rootDescription:CreateButton("Friz Quadrata", function()
                KART_Settings.fontName = "Friz Quadrata"
                KART.UpdateStyles()
                self.text:SetText(L.BTN_FONT_PREFIX .. "Friz Quadrata")
            end)
        end
    end)
end)

-- Sprache Button
KART.BtnLang = KART.UI:CreateModernButton(txtCard, L.BTN_LANGUAGE_PREFIX .. L.LANG_AUTO, L.DESC_LANGUAGE)
KART.BtnLang:SetPoint("TOPLEFT", KART.BtnFont, "BOTTOMLEFT", 0, -10)
KART.BtnLang:SetScript("OnClick", function(self)
    MenuUtil.CreateContextMenu(self, function(_, rootDescription)
        rootDescription:CreateTitle(L.LABEL_LANGUAGE)
        local options = {
            {name = L.LANG_AUTO, value = "Auto"},
            {name = L.LANG_EN, value = "enUS"},
            {name = L.LANG_DE, value = "deDE"}
        }
        for _, opt in ipairs(options) do
            rootDescription:CreateButton(opt.name, function()
                KART_Settings.language = opt.value
                ReloadUI()
            end)
        end
    end)
end)

-- Card: accent, reset, and profiles on two filled rows. A full-width empty colour
-- card plus a tall profiles card wasted the middle of this tab; RC.BuildSettingsCard
-- still anchors under BtnProfile:GetParent(), so this stays that parent.
local colCard = KART.UI:CreateCard(KART.SettingsPanel)
colCard:SetPoint("TOPLEFT", ifCard, "BOTTOMLEFT", 0, -20)
colCard:SetSize(500, 88)
KART.SettingsColorCard = colCard

-- Color Buttons
KART.BtnAccentColor = KART.UI:CreateModernButton(colCard, L.BTN_ACCENT_COLOR, L.DESC_ACCENT_COLOR)
KART.BtnAccentColor:SetPoint("TOPLEFT", colCard, "TOPLEFT", 20, -16)
KART.BtnAccentColor:SetScript("OnClick", function()
    KART.UI:OpenColorPicker({
        store = KART_Settings, rKey = "accentR", gKey = "accentG", bKey = "accentB",
        onApply = KART.UpdateStyles,
    })
end)

-- Vorschau für Akzentfarbe
KART.ColorPreview = colCard:CreateTexture(nil, "OVERLAY")
KART.ColorPreview:SetSize(25, 25)
KART.ColorPreview:SetPoint("LEFT", KART.BtnAccentColor, "RIGHT", 10, 0)
KART.ColorPreview.bg = colCard:CreateTexture(nil, "BACKGROUND")
KART.ColorPreview.bg:SetPoint("TOPLEFT", KART.ColorPreview, "TOPLEFT", -1, 1)
KART.ColorPreview.bg:SetPoint("BOTTOMRIGHT", KART.ColorPreview, "BOTTOMRIGHT", 1, -1)
KART.ColorPreview.bg:SetColorTexture(0, 0, 0, 1)

-- Reset Button
KART.BtnReset = KART.UI:CreateModernButton(colCard, L.BTN_RESET, L.DESC_RESET)
KART.BtnReset:SetPoint("TOPRIGHT", colCard, "TOPRIGHT", -20, -16)
-- Confirmed, like every other destructive action in the addon (boss-list reset, profile delete):
-- this discards every setting, window position and keybind with no undo.
KART.UI:RegisterStaticPopup("KART_RESET_CONFIRM", {
    text = "Really reset all settings?", -- overwritten with KART.L.DESC_RESET before each Show below
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        -- Full wipe, not a per-key overwrite: keys without a Defaults entry (window positions,
        -- sizes) must reset too. Tables are deep-copied so KART.Defaults itself is never shared
        -- into (and later mutated through) KART_Settings.
        wipe(KART_Settings)
        for k, v in pairs(KART.Defaults) do
            KART_Settings[k] = type(v) == "table" and KAUtil.DeepCopy(v) or v
        end
        ReloadUI() -- Einfachste Methode um alle UI Werte zurückzusetzen
    end,
})
KART.BtnReset:SetScript("OnClick", function()
    StaticPopupDialogs["KART_RESET_CONFIRM"].text = KART.L.DESC_RESET
    StaticPopup_Show("KART_RESET_CONFIRM")
end)

KART.BtnProfile = KART.UI:CreateModernButton(colCard, L.PROFILE_LABEL_PREFIX .. L.PROFILE_NONE)
KART.BtnProfile:SetPoint("TOPLEFT", colCard, "TOPLEFT", 20, -50)
KART.BtnProfile:SetSize(176, 25)
KART.BtnProfile:SetScript("OnClick", function(self)
    MenuUtil.CreateContextMenu(self, function(_, rootDescription)
        rootDescription:CreateTitle(L.LABEL_PROFILES)
        local names = {}
        for name in pairs(KART_Profiles) do table.insert(names, name) end
        table.sort(names)
        if #names == 0 then
            local noneItem = rootDescription:CreateButton(L.PROFILE_NONE_SAVED, function() end)
            noneItem:SetEnabled(false)
        end
        for _, name in ipairs(names) do
            rootDescription:CreateButton(name, function()
                KART.LoadProfile(name)
            end)
        end
    end)
end)

KART.BtnProfileSaveNew = KART.UI:CreateModernButton(colCard, L.BTN_PROFILE_SAVE_NEW, L.DESC_PROFILE_SAVE_NEW)
KART.BtnProfileSaveNew:SetPoint("LEFT", KART.BtnProfile, "RIGHT", 6, 0)
KART.BtnProfileSaveNew:SetSize(118, 25)
KART.BtnProfileSaveNew:SetScript("OnClick", function()
    KART.ShowSaveProfileDialog()
end)

KART.BtnProfileSave = KART.UI:CreateModernButton(colCard, L.BTN_PROFILE_SAVE, L.DESC_PROFILE_SAVE)
KART.BtnProfileSave:SetPoint("LEFT", KART.BtnProfileSaveNew, "RIGHT", 6, 0)
KART.BtnProfileSave:SetSize(72, 25)
KART.BtnProfileSave:SetScript("OnClick", function()
    local name = KART_Settings.activeProfile
    if not name then return end
    KART.SaveProfile(name)
    KART.RefreshProfileButton()
end)

KART.BtnProfileDelete = KART.UI:CreateModernButton(colCard, L.BTN_PROFILE_DELETE, L.DESC_PROFILE_DELETE)
KART.BtnProfileDelete:SetPoint("LEFT", KART.BtnProfileSave, "RIGHT", 6, 0)
KART.BtnProfileDelete:SetSize(72, 25)
KART.BtnProfileDelete:SetScript("OnClick", function()
    local name = KART_Settings.activeProfile
    if not name then return end
    local dlg = StaticPopupDialogs["KART_PROFILE_DELETE_CONFIRM"]
    dlg.text = KART.L.PROFILE_DELETE_CONFIRM_TEXT
    dlg.button1, dlg.button2 = KART.L.BTN_YES, KART.L.BTN_NO
    StaticPopup_Show("KART_PROFILE_DELETE_CONFIRM", name, nil, { name = name })
end)

-- Raid-lead version check: a window for raiders whose RC / NSRT / WowUtils is behind yours.
-- Lives on Settings, not Buff Check — it is not a buff-checker control.
local addonVerCard = KART.UI:CreateCard(KART.SettingsPanel)
addonVerCard:SetPoint("TOPLEFT", colCard, "BOTTOMLEFT", 0, -20)
addonVerCard:SetSize(500, 72)
KART.AddonVersionCard = addonVerCard

KART.BtnAddonNag = KART.UI:CreateModernButton(addonVerCard, L.BTN_ADDON_NAG, L.DESC_ADDON_NAG)
KART.BtnAddonNag:SetPoint("TOPLEFT", addonVerCard, "TOPLEFT", 20, -14)
KART.BtnAddonNag:SetSize(240, 25)
KART.BtnAddonNag:SetScript("OnClick", function()
    if KART.BroadcastAddonNag then KART.BroadcastAddonNag() end
end)

KART.AddonVersionNote = addonVerCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.AddonVersionNote:SetPoint("TOPLEFT", KART.BtnAddonNag, "BOTTOMLEFT", 0, -8)
KART.AddonVersionNote:SetWidth(460)
KART.AddonVersionNote:SetJustifyH("LEFT")
KART.AddonVersionNote:SetWordWrap(true)
KART.AddonVersionNote:SetText(L.NOTE_ADDON_VERSIONS)
KART.UI:RegisterLabel(KART.AddonVersionNote)

-- Re-applies widgets in this file from KART_Settings after load and profile switch.
-- Core.lua fans out here; a missing settingsMap line leaves the checkbox showing off.
function KART.SyncMainFrameWidgets() -- luacheck: ignore 561
    local settingsMap = {}
    if KART.InviteEditBox then settingsMap[KART.InviteEditBox] = "inviteKeywords" end
    if KART.PromoteEditBox then settingsMap[KART.PromoteEditBox] = "promoteNames" end
    if KART.CbActivate then settingsMap[KART.CbActivate] = "showRaidleadBar" end
    if KART.CbLock then settingsMap[KART.CbLock] = "lockRaidleadBar" end
    if KART.CbAutoHide then settingsMap[KART.CbAutoHide] = "autoHideRaidleadBar" end
    if KART.CbAutoHideCombat then settingsMap[KART.CbAutoHideCombat] = "autoHideRaidleadBarCombat" end
    if KART.CbRcReasonDialog then settingsMap[KART.CbRcReasonDialog] = "rcReasonDialog" end
    if KART.PullSlider then settingsMap[KART.PullSlider] = "pullTimerDuration" end
    if KART.CbBcModuleEnabled then settingsMap[KART.CbBcModuleEnabled] = "bcModuleEnabled" end
    if KART.CbAutoModule then settingsMap[KART.CbAutoModule] = "autoModuleEnabled" end
    if KART.CbShowBuffCheck then settingsMap[KART.CbShowBuffCheck] = "showBuffCheck" end
    if KART.SldBuffCheckAlpha then settingsMap[KART.SldBuffCheckAlpha] = "buffCheckAlpha" end
    if KART.SldCombatDelay then settingsMap[KART.SldCombatDelay] = "bcCombatDelay" end
    if KART.CbGrayOffline then settingsMap[KART.CbGrayOffline] = "grayOffline" end
    if KART.CbMinimap then settingsMap[KART.CbMinimap] = "showMinimapIcon" end
    if KART.CbAutoRaid then settingsMap[KART.CbAutoRaid] = "autoConvertToRaid" end
    if KART.CbAlEnabled then settingsMap[KART.CbAlEnabled] = "autoLogEnabled" end
    if KART.CbAlRaidLFR then settingsMap[KART.CbAlRaidLFR] = "autoLogRaidLFR" end
    if KART.CbAlRaidNormal then settingsMap[KART.CbAlRaidNormal] = "autoLogRaidNormal" end
    if KART.CbAlRaidHeroic then settingsMap[KART.CbAlRaidHeroic] = "autoLogRaidHeroic" end
    if KART.CbAlRaidMythic then settingsMap[KART.CbAlRaidMythic] = "autoLogRaidMythic" end
    if KART.CbAlMythicPlus then settingsMap[KART.CbAlMythicPlus] = "autoLogMythicPlus" end
    if KART.SldAlMinKey then settingsMap[KART.SldAlMinKey] = "autoLogMinKey" end
    if KART.CbAlDungeons then settingsMap[KART.CbAlDungeons] = "autoLogDungeons" end
    if KART.CbAlDelves then settingsMap[KART.CbAlDelves] = "autoLogDelves" end
    if KART.SldUiScale then settingsMap[KART.SldUiScale] = "uiScale" end
    if KART.SldMenuSize then settingsMap[KART.SldMenuSize] = "menuFontSize" end
    if KART.SldContentSize then settingsMap[KART.SldContentSize] = "contentFontSize" end
    if KART.SldBgAlpha then settingsMap[KART.SldBgAlpha] = "bgAlpha" end
    if KART.SldFrameStrata then settingsMap[KART.SldFrameStrata] = "frameStrata" end
    if KART.SldRlBarStrata then settingsMap[KART.SldRlBarStrata] = "rlBarFrameStrata" end
    if KART.CbRlBarYieldMap then settingsMap[KART.CbRlBarYieldMap] = "rlBarYieldToMap" end
    if KART.CbHideBlizzardRaidManager then settingsMap[KART.CbHideBlizzardRaidManager] = "hideBlizzardRaidManager" end
    if KART.SldRlBarScale then settingsMap[KART.SldRlBarScale] = "rlBarScale" end
    if KART.SldRlBarButtonSize then settingsMap[KART.SldRlBarButtonSize] = "rlBarButtonSize" end
    if KART.SldRlBarAlpha then settingsMap[KART.SldRlBarAlpha] = "rlBarAlpha" end
    KART.ApplySettingsMap(settingsMap)
    if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end

    if KART.BtnFont then KART.BtnFont.text:SetText(KART.L.BTN_FONT_PREFIX .. (KART_Settings.fontName or "Standard")) end

    if KART.BtnLang then
        local langText = KART.L.LANG_AUTO
        if KART_Settings.language == "enUS" then langText = KART.L.LANG_EN
        elseif KART_Settings.language == "deDE" then langText = KART.L.LANG_DE end
        KART.BtnLang.text:SetText(KART.L.BTN_LANGUAGE_PREFIX .. langText)
    end

    if KART.KeybindButtons then
        for key, btn in pairs(KART.KeybindButtons) do
            local bound = KART_Settings.keybinds and KART_Settings.keybinds[key]
            btn.text:SetText(bound and bound ~= "" and bound or KART.L.KB_NOT_BOUND)
        end
    end
end

-- Re-applies the settings-card text in this file from KART.L once the saved language is
-- known (see KART.UI:RegisterLocaleRefresher in Utils.lua). Dynamic texts (BtnFont/BtnLang
-- labels, keybind button captions, strata slider value) are handled by KART.SyncMainFrameWidgets.
KART.UI:RegisterLocaleRefresher(function()
    local L = KART.L

    KART.TabTitles[1]:SetText(L.TAB_PROMOTE)
    KART.TabTitles[2]:SetText(L.TAB_RAIDLEAD)
    KART.TabTitles[3]:SetText(L.LABEL_BUFFCHECK_SETTINGS)
    KART.TabTitles[4]:SetText(L.LABEL_GENERAL_SETTINGS)

    -- Raidlead tab
    KART.CbActivate.text:SetText(L.SET_RL_ACTIVATE)   KART.CbActivate.tooltipText = L.DESC_RL_ACTIVATE
    KART.CbLock.text:SetText(L.SET_RL_LOCK)           KART.CbLock.tooltipText = L.DESC_RL_LOCK
    KART.CbAutoHide.text:SetText(L.SET_RL_AUTOHIDE)   KART.CbAutoHide.tooltipText = L.DESC_RL_AUTOHIDE
    KART.CbAutoHideCombat.text:SetText(L.SET_RL_AUTOHIDE_COMBAT)
    KART.CbAutoHideCombat.tooltipText = L.DESC_RL_AUTOHIDE_COMBAT
    KART.CbRcReasonDialog.text:SetText(L.SET_RL_RC_REASON)
    KART.CbRcReasonDialog.tooltipText = L.DESC_RL_RC_REASON
    if KART.CbHideBlizzardRaidManager then
        KART.CbHideBlizzardRaidManager.text:SetText(L.SET_RL_HIDE_BLIZZARD)
        KART.CbHideBlizzardRaidManager.tooltipText = L.DESC_RL_HIDE_BLIZZARD
    end
    KART.PullSlider.title:SetText(L.SET_PULL_TIMER)   KART.PullSlider.tooltipText = L.DESC_PULL_TIMER
    KART.SldRlBarStrata.title:SetText(L.SET_RL_STRATA) KART.SldRlBarStrata.tooltipText = L.DESC_RL_STRATA
    KART.CbRlBarYieldMap.text:SetText(L.SET_RL_YIELD_MAP)
    KART.CbRlBarYieldMap.tooltipText = L.DESC_RL_YIELD_MAP
    if KART.SldRlBarScale then
        KART.SldRlBarScale.title:SetText(L.SET_RL_SCALE)
        KART.SldRlBarScale.tooltipText = L.DESC_RL_SCALE
    end
    if KART.SldRlBarButtonSize then
        KART.SldRlBarButtonSize.title:SetText(L.SET_RL_BUTTON_SIZE)
        KART.SldRlBarButtonSize.tooltipText = L.DESC_RL_BUTTON_SIZE
    end
    if KART.SldRlBarAlpha then
        KART.SldRlBarAlpha.title:SetText(L.SET_RL_ALPHA)
        KART.SldRlBarAlpha.tooltipText = L.DESC_RL_ALPHA
    end
    kbTitle:SetText(L.LABEL_RL_KEYBINDS)
    local kbKeyByAction = {
        readyCheck = "KB_READYCHECK", clearWorldMarkers = "KB_CLEARWM",
        pullTimer = "KB_PULLTIMER", buffCheckToggle = "KB_BUFFCHECK",
    }
    for actionKey, label in pairs(kbRowLabels) do
        label:SetText(L[kbKeyByAction[actionKey]])
    end
    for _, btn in pairs(KART.KeybindButtons) do
        btn.tooltipText = L.DESC_KEYBINDS
    end

    -- BuffCheck tab
    KART.CbBcModuleEnabled.text:SetText(L.SET_BC_MODULE_ENABLED)  KART.CbBcModuleEnabled.tooltipText = L.DESC_BC_MODULE_ENABLED
    KART.CbShowBuffCheck.text:SetText(L.SET_BC_READYCHECK)        KART.CbShowBuffCheck.tooltipText = L.DESC_BC_READYCHECK
    KART.CbGrayOffline.text:SetText(L.SET_GRAY_OFFLINE)           KART.CbGrayOffline.tooltipText = L.DESC_GRAY_OFFLINE
    KART.BtnBuffPreview.text:SetText(L.BTN_BUFF_PREVIEW)
    KART.SldBuffCheckAlpha.title:SetText(L.SET_BC_ALPHA)          KART.SldBuffCheckAlpha.tooltipText = L.DESC_BC_ALPHA
    KART.SldCombatDelay.title:SetText(L.SET_BC_COMBAT_DELAY)      KART.SldCombatDelay.tooltipText = L.DESC_BC_COMBAT_DELAY


    -- Automation tab
    KART.CbAutoModule.text:SetText(L.SET_AUTO_MODULE_ENABLED)
    KART.CbAutoModule.tooltipText = L.DESC_AUTO_MODULE_ENABLED
    promLabel:SetText(L.LABEL_PROMOTE_NAMES)
    invLabel:SetText(L.LABEL_INVITE_KEYWORDS)
    chanLabel:SetText(L.SET_INVITE_CHANNELS)
    if KART.InviteChannelChips then
        local chipLabels = {
            WHISPER = L.SET_INVITE_CHANNEL_WHISPER,
            BN = L.SET_INVITE_CHANNEL_BN,
            GUILD = L.SET_INVITE_CHANNEL_GUILD,
            OFFICER = L.SET_INVITE_CHANNEL_OFFICER,
        }
        local chipKeys = { "WHISPER", "BN", "GUILD", "OFFICER" }
        for i, chip in ipairs(KART.InviteChannelChips) do
            local key = chipKeys[i]
            chip.text:SetText(chipLabels[key])
            chip.tooltipText = L["DESC_INVITE_CHANNEL_" .. key]
        end
    end
    KART.CbAutoRaid.text:SetText(L.SET_AUTO_RAID)                 KART.CbAutoRaid.tooltipText = L.DESC_AUTO_RAID
    if KART.GuildInviteLabel then KART.GuildInviteLabel:SetText(L.LABEL_GUILD_INVITE) end
    if KART.GuildInviteHint then KART.GuildInviteHint:SetText(L.GI_HINT_NOT_GUILD) end
    if KART.BtnGuildInvite then
        KART.BtnGuildInvite.text:SetText(L.BTN_GUILD_INVITE)
        KART.BtnGuildInvite.tooltipText = L.DESC_GUILD_INVITE
        KART.UI:FitButtonToLabel(KART.BtnGuildInvite)
    end
    if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end
    alTitle:SetText(L.LABEL_AUTOLOG)
    KART.CbAlEnabled.text:SetText(L.SET_AL_ENABLED)               KART.CbAlEnabled.tooltipText = L.DESC_AL_ENABLED
    KART.CbAlRaidLFR.text:SetText(L.SET_AL_RAID_LFR)
    KART.CbAlRaidNormal.text:SetText(KART.IS_FOREVER and L.SET_AL_RAIDS or L.SET_AL_RAID_NORMAL)
    KART.CbAlRaidHeroic.text:SetText(L.SET_AL_RAID_HEROIC)
    KART.CbAlRaidMythic.text:SetText(L.SET_AL_RAID_MYTHIC)
    KART.CbAlMythicPlus.text:SetText(L.SET_AL_MPLUS)
    KART.CbAlDungeons.text:SetText(KART.IS_FOREVER and L.SET_AL_DUNGEONS_FOREVER or L.SET_AL_DUNGEONS)
    KART.CbAlDelves.text:SetText(L.SET_AL_DELVES)
    KART.SldAlMinKey.title:SetText(L.SET_AL_MIN_KEY)              KART.SldAlMinKey.tooltipText = L.DESC_AL_MIN_KEY

    -- Settings tab
    KART.CbMinimap.text:SetText(L.SET_MINIMAP)                    KART.CbMinimap.tooltipText = L.DESC_MINIMAP
    KART.SldUiScale.title:SetText(L.SET_UI_SCALE)                 KART.SldUiScale.tooltipText = L.DESC_UI_SCALE
    KART.SldBgAlpha.title:SetText(L.SET_BG_ALPHA)                 KART.SldBgAlpha.tooltipText = L.DESC_BG_ALPHA
    KART.SldFrameStrata.title:SetText(L.SET_FRAME_STRATA)         KART.SldFrameStrata.tooltipText = L.DESC_FRAME_STRATA
    KART.SldMenuSize.title:SetText(L.LABEL_FONT_SIZE_MENU)        KART.SldMenuSize.tooltipText = L.DESC_MENU_SIZE
    KART.SldContentSize.title:SetText(L.LABEL_FONT_SIZE_CONTENT)  KART.SldContentSize.tooltipText = L.DESC_CONTENT_SIZE
    KART.BtnFont.tooltipText = L.DESC_SELECT_FONT
    KART.BtnLang.tooltipText = L.DESC_LANGUAGE
    KART.BtnAccentColor.text:SetText(L.BTN_ACCENT_COLOR)          KART.BtnAccentColor.tooltipText = L.DESC_ACCENT_COLOR
    KART.BtnReset.text:SetText(L.BTN_RESET)                       KART.BtnReset.tooltipText = L.DESC_RESET
    KART.BtnProfileSaveNew.text:SetText(L.BTN_PROFILE_SAVE_NEW)   KART.BtnProfileSaveNew.tooltipText = L.DESC_PROFILE_SAVE_NEW
    KART.BtnProfileSave.text:SetText(L.BTN_PROFILE_SAVE)          KART.BtnProfileSave.tooltipText = L.DESC_PROFILE_SAVE
    KART.BtnProfileDelete.text:SetText(L.BTN_PROFILE_DELETE)      KART.BtnProfileDelete.tooltipText = L.DESC_PROFILE_DELETE
    if KART.BtnAddonNag then
        KART.BtnAddonNag.text:SetText(L.BTN_ADDON_NAG)
        KART.BtnAddonNag.tooltipText = L.DESC_ADDON_NAG
    end
    if KART.AddonVersionNote then KART.AddonVersionNote:SetText(L.NOTE_ADDON_VERSIONS) end
end)

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
if KART.RegisterModule then
    KART.RegisterModule("settings", {
        SyncWidgets = KART.SyncMainFrameWidgets,
        OnStyleUpdate = function()
            if KART.ColorPreview and KART_Settings then
                local r, g, b = KART_Settings.accentR/100, KART_Settings.accentG/100, KART_Settings.accentB/100
                KART.ColorPreview:SetColorTexture(r, g, b, 1)
            end
            if KART.InviteChannelChips then
                for _, chip in ipairs(KART.InviteChannelChips) do chip:Refresh() end
            end
        end,
    })
end
