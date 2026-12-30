local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")
local L = KART.L
local LSM = LibStub("LibSharedMedia-3.0", true)

-- Settings cards for the main window: raidlead, buff check, automation, appearance.
-- MainFrame.lua loads first and creates the panel hosts and KART.CreateTabTitle. These
-- cards build at file load, whether or not a tab is open. The frame, sidebar, scroll,
-- close button, and search stay in MainFrame.lua.

-- 5. Raidlead Panel Inhalt (Hier binden wir die RaidleadBar ein!)
-- Tab titles are fixed header-zone FontStrings (KART.CreateTabTitle), outside the scroll
-- region; every tab's first card starts uniformly at -12 inside the scroll child, which
-- itself begins just below the artwork's baked divider line.
KART.CreateTabTitle(2, "TAB_RAIDLEAD")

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
    name = "KART_RaidleadBarCheck", labelKey = "SET_RL_ACTIVATE",
    store = KART.SettingsStore, key = "showRaidleadBar", y = -20,
    onChanged = function()
        KART.UpdateRaidleadBarVisibility() -- Funktion aus RaidleadBar.lua
        KART.RefreshModuleChips()
    end,
    tooltipKey = "DESC_RL_ACTIVATE",
})
PinRlToggle(KART.CbActivate, -20)

-- Checkbox zum Sperren
KART.CbLock = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarLockCheck", labelKey = "SET_RL_LOCK",
    store = KART.SettingsStore, key = "lockRaidleadBar", y = -50,
    tooltipKey = "DESC_RL_LOCK",
})
PinRlToggle(KART.CbLock, -50)

-- Checkbox für Auto-Hide
KART.CbAutoHide = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarAutoHideCheck", labelKey = "SET_RL_AUTOHIDE",
    store = KART.SettingsStore, key = "autoHideRaidleadBar", y = -80,
    onChanged = function()
        KART.UpdateRaidleadBarVisibility() -- Funktion aus RaidleadBar.lua
    end,
    tooltipKey = "DESC_RL_AUTOHIDE",
})
PinRlToggle(KART.CbAutoHide, -80)

KART.CbAutoHideCombat = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarCombatHideCheck", labelKey = "SET_RL_AUTOHIDE_COMBAT",
    store = KART.SettingsStore, key = "autoHideRaidleadBarCombat", y = -110,
    onChanged = function()
        KART.UpdateRaidleadBarVisibility()
    end,
    tooltipKey = "DESC_RL_AUTOHIDE_COMBAT",
})
PinRlToggle(KART.CbAutoHideCombat, -110)

KART.CbRlBarYieldMap = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RaidleadBarYieldMapCheck", labelKey = "SET_RL_YIELD_MAP",
    store = KART.SettingsStore, key = "rlBarYieldToMap", y = -140,
    onChanged = function()
        if KART.ApplyRaidleadBarStrata then KART.ApplyRaidleadBarStrata() end
    end,
    tooltipKey = "DESC_RL_YIELD_MAP",
})
PinRlToggle(KART.CbRlBarYieldMap, -140)

-- Ready-check reason prompt. Sits on this tab because the ready check itself is a Raidlead Bar
-- button; the dialog it controls lives in Core.lua (KART.ShowReadyCheckReasonDialog). The label
-- is long in both locales, so it stays in the left column and wraps rather than stretching
-- the card back to a single unused-right column.
KART.CbRcReasonDialog = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_RcReasonDialogCheck", labelKey = "SET_RL_RC_REASON",
    store = KART.SettingsStore, key = "rcReasonDialog", y = -175,
    tooltipKey = "DESC_RL_RC_REASON",
})
PinRlToggle(KART.CbRcReasonDialog, -175)

KART.CbHideBlizzardRaidManager = KART.UI:CreateSettingsCheckbox(rlCard, {
    name = "KART_HideBlizzardRaidManagerCheck", labelKey = "SET_RL_HIDE_BLIZZARD",
    store = KART.SettingsStore, key = "hideBlizzardRaidManager", y = -210,
    onChanged = function()
        if KART.ApplyBlizzardRaidManagerVisibility then
            KART.ApplyBlizzardRaidManagerVisibility(not (KART.ShouldHideBlizzardRaidManager
                and KART.ShouldHideBlizzardRaidManager()))
        end
    end,
    tooltipKey = "DESC_RL_HIDE_BLIZZARD",
})
PinRlToggle(KART.CbHideBlizzardRaidManager, -210)

-- Pull-Timer Slider: the pull button (RaidleadBar.lua) reads pullTimerDuration
-- at click time, so no macrotext attribute needs updating here anymore.
KART.PullSlider = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_PullTimerSlider", labelKey = "SET_PULL_TIMER",
    min = 5, max = 30, store = KART.SettingsStore, key = "pullTimerDuration", y = -20,
    tooltipKey = "DESC_PULL_TIMER",
})
PinRlSlider(KART.PullSlider, -36)

-- The saved value is an index into KART.StrataLevels.
local function StrataItems()
    local items = {}
    for i = 1, #KART.StrataLevels do items[i] = { value = i, text = KART.L["STRATA_" .. i] } end
    return items
end
KART.BtnRlBarStrata = KART.UI:CreateChoiceButton(rlCard, {
    labelKey = "SET_RL_STRATA", tooltipKey = "DESC_RL_STRATA",
    items = StrataItems,
    get = function() return KART_Settings and KART_Settings.rlBarFrameStrata end,
    set = function(level)
        KART_Settings.rlBarFrameStrata = level
        if KART.ApplyRaidleadBarStrata then KART.ApplyRaidleadBarStrata() end
    end,
})
KART.BtnRlBarStrata:SetPoint("TOPLEFT", rlCard, "TOPLEFT", 260, -66)
KART.BtnRlBarStrata:SetSize(220, 22)

KART.SldRlBarScale = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarScaleSlider", labelKey = "SET_RL_SCALE",
    min = 50, max = 150, store = KART.SettingsStore, key = "rlBarScale", y = -108,
    onChanged = function()
        if KART.ApplyRaidleadBarLook then KART.ApplyRaidleadBarLook() end
    end,
    tooltipKey = "DESC_RL_SCALE",
})
PinRlSlider(KART.SldRlBarScale, -124)

KART.SldRlBarButtonSize = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarButtonSizeSlider", labelKey = "SET_RL_BUTTON_SIZE",
    min = 16, max = 32, store = KART.SettingsStore, key = "rlBarButtonSize", y = -152,
    onChanged = function()
        if KART.ApplyRaidleadBarLook then KART.ApplyRaidleadBarLook() end
    end,
    tooltipKey = "DESC_RL_BUTTON_SIZE",
})
PinRlSlider(KART.SldRlBarButtonSize, -168)

KART.SldRlBarAlpha = KART.UI:CreateSettingsSlider(rlCard, {
    name = "KART_RlBarAlphaSlider", labelKey = "SET_RL_ALPHA",
    min = 20, max = 100, store = KART.SettingsStore, key = "rlBarAlpha", y = -196,
    onChanged = function()
        if KART.ApplyRaidleadBarLook then KART.ApplyRaidleadBarLook() end
    end,
    tooltipKey = "DESC_RL_ALPHA",
})
PinRlSlider(KART.SldRlBarAlpha, -212)

-- Keybind card: heading sits above the card, same pattern as Auto Combat Log.
local kbTitle = KART.RaidleadPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
kbTitle:SetPoint("TOPLEFT", rlCard, "BOTTOMLEFT", 0, -18)
KART.UI:RegisterLabel(kbTitle, "LABEL_RL_KEYBINDS")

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

local kbRowLabels, kbRows = {}, {}
for i, action in ipairs(KART.KeybindActions) do
    local yOff = -20 - (i - 1) * 30

    local label = kbCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", kbCard, "TOPLEFT", 20, yOff)
    label:SetText(kbLabels[action.key])
    label:SetWidth(230)
    label:SetJustifyH("LEFT")
    KART.UI:RegisterLabel(label)
    kbRowLabels[action.key] = label

    -- KART_Settings doesn't exist yet at this point in addon load (see load-order note above) —
    -- use the static placeholder; Step 2 below syncs the real value once ADDON_LOADED fires.
    local btn = KART.UI:CreateModernButton(kbCard, L.KB_NOT_BOUND, L.DESC_KEYBINDS)
    KART.UI:BindLocale(btn, nil, "DESC_KEYBINDS")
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
    kbRows[label] = -yOff - 6 -- the button starts 6px higher; both belong to one row
end
KART.UI:FlowCard(rlCard)
KART.UI:FlowCard(kbCard, { rows = kbRows })
KART.TabStacks[2] = { 12, rlCard, 18, kbTitle, 10, kbCard, 24 }

-- 6. BuffChecker Panel Inhalt
KART.CreateTabTitle(3, "LABEL_BUFFCHECK_SETTINGS")

local bcCard = KART.UI:CreateCard(KART.BuffCheckPanel)
bcCard:SetPoint("TOPLEFT", KART.BuffCheckPanel, "TOPLEFT", 20, -12)
bcCard:SetSize(500, 160)

-- Master switch: fully disables the Buff-Checker window/UI (saves CPU). The KART Sync responder
-- (oil/ilvl/gear) keeps answering regardless, so the raid leader still sees accurate data for you.
-- Labels must not cross into the neighboring column / past the card edge (FontStrings don't clip).
KART.CbBcModuleEnabled = KART.UI:CreateSettingsCheckbox(bcCard, {
    name = "KART_BcModuleEnabled", labelKey = "SET_BC_MODULE_ENABLED",
    store = KART.SettingsStore, key = "bcModuleEnabled", y = -20,
    tooltipKey = "DESC_BC_MODULE_ENABLED",
    onChanged = function() KART.RefreshModuleChips() end,
})
KART.CbBcModuleEnabled.text:SetWidth(190)
KART.CbBcModuleEnabled.text:SetJustifyH("LEFT")

KART.CbShowBuffCheck = KART.UI:CreateSettingsCheckbox(bcCard, {
    name = "KART_ShowBuffCheck", labelKey = "SET_BC_READYCHECK",
    store = KART.SettingsStore, key = "showBuffCheck", y = -50,
    tooltipKey = "DESC_BC_READYCHECK",
})
KART.CbShowBuffCheck.text:SetWidth(190)
KART.CbShowBuffCheck.text:SetJustifyH("LEFT")

KART.CbGrayOffline = KART.UI:CreateSettingsCheckbox(bcCard, {
    name = "KART_GrayOffline", labelKey = "SET_GRAY_OFFLINE",
    store = KART.SettingsStore, key = "grayOffline", y = -80,
    tooltipKey = "DESC_GRAY_OFFLINE",
})
KART.CbGrayOffline.text:SetWidth(190)
KART.CbGrayOffline.text:SetJustifyH("LEFT")

KART.BtnBuffPreview = KART.UI:LocaleButton(bcCard, "BTN_BUFF_PREVIEW")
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
    name = "KART_BuffCheckAlphaSlider", labelKey = "SET_BC_ALPHA",
    min = 0, max = 100, store = KART.SettingsStore, key = "buffCheckAlpha", y = -30,
    tooltipKey = "DESC_BC_ALPHA",
    onChanged = function() KART.UpdateStyles() end,
})
KART.SldBuffCheckAlpha:ClearAllPoints()
KART.SldBuffCheckAlpha:SetPoint("TOPLEFT", bcCard, "TOPLEFT", 260, -46)
KART.SldCombatDelay = KART.UI:CreateSettingsSlider(bcCard, {
    name = "KART_BuffCheckCombatDelaySlider", labelKey = "SET_BC_COMBAT_DELAY",
    min = 0, max = 30, store = KART.SettingsStore, key = "bcCombatDelay", y = -90,
    tooltipKey = "DESC_BC_COMBAT_DELAY",
})
KART.SldCombatDelay:ClearAllPoints()
KART.SldCombatDelay:SetPoint("TOPLEFT", bcCard, "TOPLEFT", 260, -106)
KART.UI:FlowCard(bcCard)
KART.TabStacks[3] = { 12, bcCard, 18 }

-- 7. Automation panel: promote/invite settings grouped into a card.
KART.CreateTabTitle(1, "TAB_PROMOTE")

local autoEnableCard = KART.UI:CreateCard(KART.PromotePanel)
autoEnableCard:SetPoint("TOPLEFT", KART.PromotePanel, "TOPLEFT", 20, -12)
autoEnableCard:SetSize(500, 50)
KART.CbAutoModule = KART.UI:CreateSettingsCheckbox(autoEnableCard, {
    name = "KART_AutoModuleEnabled", labelKey = "SET_AUTO_MODULE_ENABLED",
    store = KART.SettingsStore, key = "autoModuleEnabled", y = -20,
    tooltipKey = "DESC_AUTO_MODULE_ENABLED",
    onChanged = function() KART.RefreshModuleChips() end,
})
KART.CbAutoModule.text:SetWidth(430)
KART.CbAutoModule.text:SetJustifyH("LEFT")

local autoCard = KART.UI:CreateCard(KART.PromotePanel)
autoCard:SetPoint("TOPLEFT", autoEnableCard, "BOTTOMLEFT", 0, -12)
autoCard:SetSize(500, 250)

local promLabel = autoCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
promLabel:SetPoint("TOPLEFT", autoCard, "TOPLEFT", 20, -15)
promLabel:SetWidth(460)
promLabel:SetJustifyH("LEFT")
KART.UI:RegisterLabel(promLabel, "LABEL_PROMOTE_NAMES")

KART.PromoteEditBox = KART.UI:CreateStyledEditBox(autoCard, "KART_PromoteEditBox")
KART.PromoteEditBox:SetSize(460, 28)
KART.PromoteEditBox:SetPoint("TOPLEFT", promLabel, "BOTTOMLEFT", 0, -8)
KART.PromoteEditBox:SetScript("OnTextChanged", function(self)
    KART_Settings.promoteNames = self:GetText()
    KART.UpdateCache()
end) -- KART_Settings ist eine SavedVariable

local invLabel = autoCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
invLabel:SetPoint("TOPLEFT", KART.PromoteEditBox, "BOTTOMLEFT", 0, -14)
invLabel:SetWidth(460)
invLabel:SetJustifyH("LEFT")
KART.UI:RegisterLabel(invLabel, "LABEL_INVITE_KEYWORDS")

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
KART.UI:RegisterLabel(chanLabel, "SET_INVITE_CHANNELS")

local function CreateInviteChannelChip(parent, label, key, xOff)
    local btn = KART.UI:CreateToggleChip(parent, label)
    btn:SetSize(108, 22)
    btn:SetPoint("TOPLEFT", chanLabel, "BOTTOMLEFT", xOff, -8)
    btn.tooltipText = L["DESC_INVITE_CHANNEL_" .. key]
    function btn:Refresh()
        local ch = InviteChannels()
        if not ch then return end
        self:PaintChip(ch[key] == true)
    end
    btn:SetScript("OnClick", function()
        local ch = InviteChannels()
        if not ch then return end
        ch[key] = not ch[key]
        btn:Refresh()
    end)
    btn:Refresh()
    return btn
end

KART.InviteChannelChips = {
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_WHISPER, "WHISPER", 0),
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_BN, "BN", 114),
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_GUILD, "GUILD", 228),
    CreateInviteChannelChip(autoCard, L.SET_INVITE_CHANNEL_OFFICER, "OFFICER", 342),
}

KART.CbAutoRaid = KART.UI:CreateSettingsCheckbox(autoCard, {
    name = "KART_AutoRaidCheck", labelKey = "SET_AUTO_RAID",
    store = KART.SettingsStore, key = "autoConvertToRaid", y = -200,
    tooltipKey = "DESC_AUTO_RAID",
})
KART.CbAutoRaid:ClearAllPoints()
KART.CbAutoRaid:SetPoint("TOPLEFT", KART.InviteChannelChips[1], "BOTTOMLEFT", 0, -14)
KART.CbAutoRaid.text:SetWidth(430)
KART.CbAutoRaid.text:SetJustifyH("LEFT")
KART.UI:FlowCard(autoEnableCard)
KART.UI:FlowCard(autoCard, { chains = { [promLabel] = {
    8, KART.PromoteEditBox, 14, invLabel, 8, KART.InviteEditBox,
    14, chanLabel, 8, KART.InviteChannelChips[1], 14, KART.CbAutoRaid,
} } })

local guildCard = KART.UI:CreateCard(KART.PromotePanel)
guildCard:SetPoint("TOPLEFT", autoCard, "BOTTOMLEFT", 0, -12)
guildCard:SetSize(500, 190)
KART.GuildInviteCard = guildCard

local giLabel = guildCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
giLabel:SetPoint("TOPLEFT", guildCard, "TOPLEFT", 20, -15)
KART.UI:RegisterLabel(giLabel, "LABEL_GUILD_INVITE")
KART.GuildInviteLabel = giLabel

KART.GuildInviteHint = guildCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.GuildInviteHint:SetPoint("TOPLEFT", giLabel, "BOTTOMLEFT", 0, -10)
KART.GuildInviteHint:SetWidth(460)
KART.GuildInviteHint:SetJustifyH("LEFT")
KART.UI:RegisterLabel(KART.GuildInviteHint, "GI_HINT_NOT_GUILD")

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
    local btn = KART.UI:CreateToggleChip(parent, "")
    btn:SetSize(108, 22)
    function btn:Refresh()
        local ranks = InviteGuildRankSet()
        if not ranks or self.rankIndex == nil then return end
        self:PaintChip(ranks[self.rankIndex] == true)
    end
    btn:SetScript("OnClick", function()
        local ranks = InviteGuildRankSet()
        if not ranks or btn.rankIndex == nil then return end
        ranks[btn.rankIndex] = not ranks[btn.rankIndex]
        btn:Refresh()
    end)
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
        local big = (KART.UI.lastContentSize or 12) > 12
        host:SetHeight(big and math.max(8, KART.GuildInviteHint:GetStringHeight()) or 8)
        KART.UI:ReflowCard(KART.GuildInviteCard)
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
    KART.UI:ReflowCard(KART.GuildInviteCard)
end

KART.BtnGuildInvite = KART.UI:LocaleButton(guildCard, "BTN_GUILD_INVITE", "DESC_GUILD_INVITE")
KART.BtnGuildInvite:SetSize(130, 24)
KART.BtnGuildInvite:SetPoint("TOPLEFT", KART.GuildRankChipHost, "BOTTOMLEFT", 0, -12)
KART.BtnGuildInvite:SetScript("OnClick", function()
    if KART.InviteGuildRanks then KART.InviteGuildRanks() end
end)
KART.UI:FitButtonToLabel(KART.BtnGuildInvite)
KART.UI:FlowCard(guildCard, { chains = {
    [giLabel] = { 8, KART.GuildRankChipHost, 12, KART.BtnGuildInvite },
} })
KART.RefreshGuildRankChips()

-- Auto Combat Log card: content filters for AutoLog.lua. Widget callbacks re-evaluate
-- immediately so toggling a filter while already inside an instance takes effect without
-- re-zoning (including stopping an addon-owned log when the master switch goes off).
local alTitle = KART.PromotePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
alTitle:SetPoint("TOPLEFT", guildCard, "BOTTOMLEFT", 0, -18)
KART.UI:RegisterLabel(alTitle, "LABEL_AUTOLOG")

local alCard = KART.UI:CreateCard(KART.PromotePanel)
alCard:SetPoint("TOPLEFT", alTitle, "BOTTOMLEFT", 0, -10)
alCard:SetSize(500, 170)

local function AutoLogChanged()
    if KART.AutoLog then KART.AutoLog.Evaluate() end
end

KART.CbAlEnabled = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlEnabled", labelKey = "SET_AL_ENABLED",
    store = KART.SettingsStore, key = "autoLogEnabled", y = -20,
    onChanged = AutoLogChanged, tooltipKey = "DESC_AL_ENABLED",
})
KART.CbAlEnabled.text:SetWidth(430)
KART.CbAlEnabled.text:SetJustifyH("LEFT")
KART.CbAlRaidLFR = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidLFR", labelKey = "SET_AL_RAID_LFR",
    store = KART.SettingsStore, key = "autoLogRaidLFR", y = -50,
    onChanged = AutoLogChanged,
})
KART.CbAlRaidNormal = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidNormal", label = KART.IS_FOREVER and L.SET_AL_RAIDS or L.SET_AL_RAID_NORMAL,
    store = KART.SettingsStore, key = "autoLogRaidNormal", y = -80,
    onChanged = AutoLogChanged,
})
KART.CbAlRaidHeroic = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidHeroic", labelKey = "SET_AL_RAID_HEROIC",
    store = KART.SettingsStore, key = "autoLogRaidHeroic", y = -110,
    onChanged = AutoLogChanged,
})
KART.CbAlRaidMythic = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlRaidMythic", labelKey = "SET_AL_RAID_MYTHIC",
    store = KART.SettingsStore, key = "autoLogRaidMythic", y = -140,
    onChanged = AutoLogChanged,
})
KART.CbAlMythicPlus = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlMythicPlus", labelKey = "SET_AL_MPLUS",
    store = KART.SettingsStore, key = "autoLogMythicPlus", y = -50,
    onChanged = AutoLogChanged,
})
KART.CbAlMythicPlus:ClearAllPoints()
KART.CbAlMythicPlus:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -50)
KART.CbAlMythicPlus.text:SetWidth(192)
KART.CbAlMythicPlus.text:SetJustifyH("LEFT")
KART.SldAlMinKey = KART.UI:CreateSettingsSlider(alCard, {
    name = "KART_AlMinKeySlider", labelKey = "SET_AL_MIN_KEY",
    min = 2, max = 20, store = KART.SettingsStore, key = "autoLogMinKey", y = -80,
    tooltipKey = "DESC_AL_MIN_KEY",
})
KART.SldAlMinKey:HookScript("OnValueChanged", AutoLogChanged)
KART.SldAlMinKey:ClearAllPoints()
KART.SldAlMinKey:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -96)
KART.CbAlDungeons = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlDungeons", label = KART.IS_FOREVER and L.SET_AL_DUNGEONS_FOREVER or L.SET_AL_DUNGEONS,
    store = KART.SettingsStore, key = "autoLogDungeons", y = -110,
    onChanged = AutoLogChanged,
})
KART.CbAlDungeons:ClearAllPoints()
KART.CbAlDungeons:SetPoint("TOPLEFT", alCard, "TOPLEFT", 260, -110)
KART.CbAlDungeons.text:SetWidth(192)
KART.CbAlDungeons.text:SetJustifyH("LEFT")
KART.CbAlDelves = KART.UI:CreateSettingsCheckbox(alCard, {
    name = "KART_AlDelves", labelKey = "SET_AL_DELVES",
    store = KART.SettingsStore, key = "autoLogDelves", y = -140,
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
for _, cb in ipairs({ KART.CbAlRaidLFR, KART.CbAlRaidNormal, KART.CbAlRaidHeroic, KART.CbAlRaidMythic }) do
    cb.text:SetWidth(190)
    cb.text:SetJustifyH("LEFT")
end
KART.UI:FlowCard(alCard)
KART.TabStacks[1] = {
    12, autoEnableCard, 12, autoCard, 12, guildCard, 18, alTitle, 10, alCard, 24,
}

-- 8. Settings Panel Inhalt
KART.CreateTabTitle(4, "LABEL_GENERAL_SETTINGS")

-- Card: window-level interface options
local ifCard = KART.UI:CreateCard(KART.SettingsPanel)
ifCard:SetPoint("TOPLEFT", KART.SettingsPanel, "TOPLEFT", 20, -12)
ifCard:SetSize(242, 188)
KART.SettingsInterfaceCard = ifCard

KART.CbMinimap = KART.UI:CreateSettingsCheckbox(ifCard, {
    name = "KART_MinimapCheck", labelKey = "SET_MINIMAP",
    store = KART.SettingsStore, key = "showMinimapIcon", y = -20,
    onChanged = function()
        KART.UpdateMinimapButton()
    end,
    tooltipKey = "DESC_MINIMAP",
})
KART.CbMinimap.text:SetWidth(172)
KART.CbMinimap.text:SetJustifyH("LEFT")
KART.SldUiScale = KART.UI:CreateSettingsSlider(ifCard, {
    name = "KART_UiScaleSlider", labelKey = "SET_UI_SCALE",
    min = 50, max = 150, store = KART.SettingsStore, key = "uiScale", y = -60,
    tooltipKey = "DESC_UI_SCALE",
    onChanged = function() KART.UpdateStyles() end,
})
-- Applying SetScale live while dragging rescales the window under the cursor, which shifts the
-- cursor's position on the track and makes the thumb jump back and forth. UpdateStyles skips the
-- scale during the drag (checks isDragging, set by the factory); apply the final value on release.
-- This hook runs after the factory's own OnMouseUp hook, so isDragging is already false here.
KART.SldUiScale:HookScript("OnMouseUp", function() KART.UpdateStyles() end)
KART.SldBgAlpha = KART.UI:CreateSettingsSlider(ifCard, {
    name = "KART_BgAlphaSlider", labelKey = "SET_BG_ALPHA",
    min = 20, max = 100, store = KART.SettingsStore, key = "bgAlpha", y = -105,
    tooltipKey = "DESC_BG_ALPHA",
    onChanged = function() KART.UpdateStyles() end,
})

KART.BtnFrameStrata = KART.UI:CreateChoiceButton(ifCard, {
    labelKey = "SET_FRAME_STRATA", tooltipKey = "DESC_FRAME_STRATA",
    items = StrataItems,
    get = function() return KART_Settings and KART_Settings.frameStrata end,
    set = function(level)
        KART_Settings.frameStrata = level
        KART.UpdateStyles()
    end,
})
KART.BtnFrameStrata:SetPoint("TOPLEFT", ifCard, "TOPLEFT", 20, -150)
KART.BtnFrameStrata:SetSize(202, 25)

-- Card: text rendering
local txtCard = KART.UI:CreateCard(KART.SettingsPanel)
txtCard:SetPoint("TOPLEFT", ifCard, "TOPRIGHT", 16, 0)
txtCard:SetSize(242, 188)
KART.SettingsTextCard = txtCard

KART.SldMenuSize = KART.UI:CreateSettingsSlider(txtCard, {
    name = "KART_MenuSizeSlider", labelKey = "LABEL_FONT_SIZE_MENU",
    min = 8, max = 20, store = KART.SettingsStore, key = "menuFontSize", y = -20,
    tooltipKey = "DESC_MENU_SIZE",
    onChanged = function() KART.UpdateStyles() end,
})
KART.SldContentSize = KART.UI:CreateSettingsSlider(txtCard, {
    name = "KART_ContentSizeSlider", labelKey = "LABEL_FONT_SIZE_CONTENT",
    min = 8, max = 20, store = KART.SettingsStore, key = "contentFontSize", y = -65,
    tooltipKey = "DESC_CONTENT_SIZE",
    onChanged = function() KART.UpdateStyles() end,
})

-- Font and language. Without LibSharedMedia only the built-in font is there.
function KART.FontItems()
    local items = {}
    for i, name in ipairs(LSM and LSM:List("font") or { "Friz Quadrata" }) do
        items[i] = { value = name, text = name }
    end
    return items
end
-- The font that is drawn: LibSharedMedia answers a name it does not know with its default, and the
-- built-in "Friz Quadrata" is "Friz Quadrata TT" there.
function KART.FontInUse(name)
    if LSM and not LSM:IsValid("font", name) then return LSM:GetDefault("font") or name end
    return name
end
-- A font pack that loads after KART registers its fonts when the styles are already applied, and the
-- windows would keep the default font until a setting changes. Called once from ADDON_LOADED.
function KART.WatchFonts()
    if not LSM then return end
    LSM.RegisterCallback(KART, "LibSharedMedia_Registered", function(_, kind, name)
        if kind == "font" and name == KART_Settings.fontName then C_Timer.After(0, KART.UpdateStyles) end
    end)
end
KART.BtnFont = KART.UI:CreateChoiceButton(txtCard, {
    labelKey = "LABEL_FONT", tooltipKey = "DESC_SELECT_FONT",
    items = KART.FontItems,
    get = function() return KART_Settings and KART.FontInUse(KART_Settings.fontName or "Friz Quadrata") end,
    set = function(name)
        KART_Settings.fontName = name
        KART.UpdateStyles()
    end,
})
KART.BtnFont:SetPoint("TOPLEFT", txtCard, "TOPLEFT", 20, -115)
KART.BtnFont:SetSize(202, 25)

KART.BtnLang = KART.UI:CreateChoiceButton(txtCard, {
    labelKey = "LABEL_LANGUAGE", tooltipKey = "DESC_LANGUAGE",
    items = function()
        return {
            { value = "Auto", text = KART.L.LANG_AUTO },
            { value = "enUS", text = KART.L.LANG_EN },
            { value = "deDE", text = KART.L.LANG_DE },
        }
    end,
    get = function() return KART_Settings and (KART_Settings.language or "Auto") end,
    set = function(language)
        if language == (KART_Settings.language or "Auto") then return end
        KART_Settings.language = language
        ReloadUI()
    end,
})
KART.BtnLang:SetPoint("TOPLEFT", txtCard, "TOPLEFT", 20, -150)
KART.BtnLang:SetSize(202, 25)

KART.UI:AddCardHeading(ifCard, "LABEL_SET_WINDOW")
KART.UI:AddCardHeading(txtCard, "LABEL_SET_TEXT")
-- Two halves of one row: they end level, and the next card hangs off the left one.
KART.UI:FlowCard(ifCard)
KART.UI:FlowCard(txtCard, { after = function()
    local h = math.max(ifCard:GetHeight(), txtCard:GetHeight())
    ifCard:SetHeight(h)
    txtCard:SetHeight(h)
end })

-- Card: accent, reset, and profiles on two filled rows. A full-width empty colour
-- card plus a tall profiles card wasted the middle of this tab.
local colCard = KART.UI:CreateCard(KART.SettingsPanel)
colCard:SetPoint("TOPLEFT", ifCard, "BOTTOMLEFT", 0, -12)
colCard:SetSize(500, 88)
KART.SettingsColorCard = colCard

-- Color Buttons
KART.BtnAccentColor = KART.UI:CreateColorButton(colCard, "BTN_ACCENT_COLOR", "DESC_ACCENT_COLOR", function()
    local r, g, b = KART.UI:AccentColor()
    return { r = r, g = g, b = b }
end)
KART.BtnAccentColor:SetSize(176, 25)
KART.BtnAccentColor:SetPoint("TOPLEFT", colCard, "TOPLEFT", 20, -16)
KART.BtnAccentColor:SetScript("OnClick", function()
    KART.UI:OpenColorPicker({
        store = KART_Settings, rKey = "accentR", gKey = "accentG", bKey = "accentB",
        onApply = KART.UpdateStyles,
    })
end)

-- Reset Button
KART.BtnReset = KART.UI:LocaleButton(colCard, "BTN_RESET", "DESC_RESET")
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
        -- The council switch and its sheet are raid state, not settings. Keep the values this
        -- character already had. Writing them back does not turn the council on.
        local prevCouncil = KART_Settings.kartCouncilActive
        local prevSheet = KART_Settings.lcSheet
        if type(prevSheet) == "table" then prevSheet = KAUtil.DeepCopy(prevSheet) end
        wipe(KART_Settings)
        for k, v in pairs(KART.Defaults) do
            KART_Settings[k] = type(v) == "table" and KAUtil.DeepCopy(v) or v
        end
        KART_Settings.kartCouncilActive = prevCouncil and true or false
        if type(prevSheet) == "table" then
            KART_Settings.lcSheet = prevSheet
        else
            KART_Settings.lcSheet = nil
        end
        ReloadUI() -- Einfachste Methode um alle UI Werte zurückzusetzen
    end,
})
KART.BtnReset:SetScript("OnClick", function()
    StaticPopupDialogs["KART_RESET_CONFIRM"].text = KART.L.DESC_RESET
    StaticPopup_Show("KART_RESET_CONFIRM")
end)

KART.BtnProfile = KART.UI:CreateChoiceButton(colCard, {
    labelKey = "LABEL_PROFILE",
    items = function()
        local items = {}
        for name in pairs(KART_Profiles) do items[#items + 1] = { value = name, text = name } end
        table.sort(items, function(a, b) return a.value < b.value end)
        return items
    end,
    get = function() return KART_Settings and (KART_Settings.activeProfile or false) end,
    -- No profile chosen yet, or its table is not loaded at file load.
    textOf = function(name) return name or KART.L.PROFILE_NONE end,
    set = function(name) KART.LoadProfile(name) end,
    emptyText = function() return KART.L.PROFILE_NONE_SAVED end,
})
KART.BtnProfile:SetPoint("TOPLEFT", colCard, "TOPLEFT", 20, -50)
KART.BtnProfile:SetSize(176, 25)

KART.BtnProfileSaveNew = KART.UI:LocaleButton(colCard, "BTN_PROFILE_SAVE_NEW", "DESC_PROFILE_SAVE_NEW")
KART.BtnProfileSaveNew:SetPoint("LEFT", KART.BtnProfile, "RIGHT", 6, 0)
KART.BtnProfileSaveNew:SetSize(118, 25)
KART.BtnProfileSaveNew:SetScript("OnClick", function()
    KART.ShowSaveProfileDialog()
end)

KART.BtnProfileSave = KART.UI:LocaleButton(colCard, "BTN_PROFILE_SAVE", "DESC_PROFILE_SAVE")
KART.BtnProfileSave:SetPoint("LEFT", KART.BtnProfileSaveNew, "RIGHT", 6, 0)
KART.BtnProfileSave:SetSize(72, 25)
KART.BtnProfileSave:SetScript("OnClick", function()
    local name = KART_Settings.activeProfile
    if not name then return end
    KART.SaveProfile(name)
    KART.RefreshProfileButton()
end)

KART.BtnProfileDelete = KART.UI:LocaleButton(colCard, "BTN_PROFILE_DELETE", "DESC_PROFILE_DELETE")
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

-- Card: the lead's version check and the break pictures. The check opens a window for raiders whose
-- RC / NSRT / WowUtils is behind yours. It is not a buff-checker control.
local raidCard = KART.UI:CreateCard(KART.SettingsPanel)
raidCard:SetPoint("TOPLEFT", colCard, "BOTTOMLEFT", 0, -12)
raidCard:SetSize(500, 72)
KART.SettingsRaidCard = raidCard

KART.CbBreakShowImages = KART.UI:CreateSettingsCheckbox(raidCard, {
    name = "KART_BreakShowImages", labelKey = "SET_BREAK_IMAGES", tooltipKey = "DESC_BREAK_IMAGES",
    store = KART.SettingsStore, key = "breakShowImages", y = -17,
})
KART.CbBreakShowImages.text:SetWidth(190)
KART.CbBreakShowImages.text:SetJustifyH("LEFT")

KART.BtnAddonNag = KART.UI:LocaleButton(raidCard, "BTN_ADDON_NAG", "DESC_ADDON_NAG")
KART.BtnAddonNag:SetPoint("TOPLEFT", raidCard, "TOPLEFT", 260, -14)
KART.BtnAddonNag:SetSize(220, 25)
KART.UI:KeepTextFit(KART.BtnAddonNag, 8, 8)
KART.BtnAddonNag:SetScript("OnClick", function()
    if KART.BroadcastAddonNag then KART.BroadcastAddonNag() end
end)

KART.AddonVersionNote = raidCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.AddonVersionNote:SetPoint("TOPLEFT", raidCard, "TOPLEFT", 20, -48)
KART.AddonVersionNote:SetWidth(460)
KART.AddonVersionNote:SetJustifyH("LEFT")
KART.AddonVersionNote:SetWordWrap(true)
KART.UI:RegisterLabel(KART.AddonVersionNote, "NOTE_ADDON_VERSIONS")
KART.UI:FlowCard(raidCard)
KART.TabStacks[4] = { 12, ifCard, 12, colCard, 12, raidCard, 24 }

-- Re-applies widgets in this file from KART_Settings after load and profile switch.
-- Core.lua fans out here; a missing settingsMap line leaves the checkbox showing off.
function KART.SyncMainFrameWidgets()
    local settingsMap = {}
    -- Edit boxes stay written out. A checkbox or slider here is store[key] with no conversion.
    -- The co-tank scale slider is not one of these: it stores a fraction and lives in CT.SyncWidgets.
    if KART.InviteEditBox then settingsMap[KART.InviteEditBox] = "inviteKeywords" end
    if KART.PromoteEditBox then settingsMap[KART.PromoteEditBox] = "promoteNames" end
    local oneToOne = {
        { KART.CbActivate, "showRaidleadBar" },
        { KART.CbLock, "lockRaidleadBar" },
        { KART.CbAutoHide, "autoHideRaidleadBar" },
        { KART.CbAutoHideCombat, "autoHideRaidleadBarCombat" },
        { KART.CbRcReasonDialog, "rcReasonDialog" },
        { KART.PullSlider, "pullTimerDuration" },
        { KART.CbBcModuleEnabled, "bcModuleEnabled" },
        { KART.CbAutoModule, "autoModuleEnabled" },
        { KART.CbShowBuffCheck, "showBuffCheck" },
        { KART.SldBuffCheckAlpha, "buffCheckAlpha" },
        { KART.SldCombatDelay, "bcCombatDelay" },
        { KART.CbGrayOffline, "grayOffline" },
        { KART.CbMinimap, "showMinimapIcon" },
        { KART.CbBreakShowImages, "breakShowImages" },
        { KART.CbAutoRaid, "autoConvertToRaid" },
        { KART.CbAlEnabled, "autoLogEnabled" },
        { KART.CbAlRaidLFR, "autoLogRaidLFR" },
        { KART.CbAlRaidNormal, "autoLogRaidNormal" },
        { KART.CbAlRaidHeroic, "autoLogRaidHeroic" },
        { KART.CbAlRaidMythic, "autoLogRaidMythic" },
        { KART.CbAlMythicPlus, "autoLogMythicPlus" },
        { KART.SldAlMinKey, "autoLogMinKey" },
        { KART.CbAlDungeons, "autoLogDungeons" },
        { KART.CbAlDelves, "autoLogDelves" },
        { KART.SldUiScale, "uiScale" },
        { KART.SldMenuSize, "menuFontSize" },
        { KART.SldContentSize, "contentFontSize" },
        { KART.SldBgAlpha, "bgAlpha" },
        { KART.CbRlBarYieldMap, "rlBarYieldToMap" },
        { KART.CbHideBlizzardRaidManager, "hideBlizzardRaidManager" },
        { KART.SldRlBarScale, "rlBarScale" },
        { KART.SldRlBarButtonSize, "rlBarButtonSize" },
        { KART.SldRlBarAlpha, "rlBarAlpha" },
    }
    for i = 1, #oneToOne do
        local widget = oneToOne[i][1]
        if widget then settingsMap[widget] = oneToOne[i][2] end
    end
    KART.ApplySettingsMap(settingsMap)
    if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end

    KART.UI:RefreshChoices()

    if KART.KeybindButtons then
        for key, btn in pairs(KART.KeybindButtons) do
            local bound = KART_Settings.keybinds and KART_Settings.keybinds[key]
            btn.text:SetText(bound and bound ~= "" and bound or KART.L.KB_NOT_BOUND)
        end
    end
end

-- Re-applies the texts that are not a single locale key: keybind row captions, invite chips,
-- and the two forever labels that pick a different key. Everything else is labelKey/tooltipKey.
-- Dynamic texts (menu buttons, keybind button captions) stay
-- with KART.SyncMainFrameWidgets.
KART.UI:RegisterLocaleRefresher(function()
    local L = KART.L
    local kbKeyByAction = {
        readyCheck = "KB_READYCHECK", clearWorldMarkers = "KB_CLEARWM",
        pullTimer = "KB_PULLTIMER", buffCheckToggle = "KB_BUFFCHECK",
    }
    for actionKey, label in pairs(kbRowLabels) do
        label:SetText(L[kbKeyByAction[actionKey]])
    end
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
    KART.CbAlRaidNormal.text:SetText(KART.IS_FOREVER and L.SET_AL_RAIDS or L.SET_AL_RAID_NORMAL)
    KART.CbAlDungeons.text:SetText(KART.IS_FOREVER and L.SET_AL_DUNGEONS_FOREVER or L.SET_AL_DUNGEONS)
    if KART.BtnGuildInvite then KART.UI:FitButtonToLabel(KART.BtnGuildInvite) end
    if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end
end)

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
if KART.RegisterModule then
    KART.RegisterModule("settings", {
        SyncWidgets = KART.SyncMainFrameWidgets,
        OnStyleUpdate = function()
            -- The guild hint wraps in the new font, and the button hangs below it.
            if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end
            if KART.InviteChannelChips then
                for _, chip in ipairs(KART.InviteChannelChips) do chip:Refresh() end
            end
        end,
    })
end
