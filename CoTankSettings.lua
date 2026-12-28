-- Co-Tank settings tab and Look/Text/Auras flyout. Same module as CoTank.lua (KART.CT).
-- CoTankUI.lua and CoTankTaunt.lua load before this file. AuraEngineNoteText is defined in CoTankUI.lua.
local addonName, KART = ...
local LSM = LibStub("LibSharedMedia-3.0", true)
KART.CT = KART.CT or {}
local CT = KART.CT
local L = KART.L

local function CtStore() KART_Settings.ct = KART_Settings.ct or {}; return KART_Settings.ct end
local function CtDebuffs() local ct = CtStore(); ct.debuffs = ct.debuffs or {}; return ct.debuffs end
local function CtBuffs() local ct = CtStore(); ct.buffs = ct.buffs or {}; return ct.buffs end
local function CtNameStyle() local ct = CtStore(); ct.nameStyle = ct.nameStyle or {}; return ct.nameStyle end
local function CtHealthStyle() local ct = CtStore(); ct.healthStyle = ct.healthStyle or {}; return ct.healthStyle end
local function CtTargetBorder() local ct = CtStore(); ct.targetBorder = ct.targetBorder or {}; return ct.targetBorder end

local function CtRefresh()
    if CT.Refresh then CT.Refresh() end
end
local function CtEnable()
    if CT.Enable then CT.Enable() end
    if KART.CurrentTab == 6 and KART.MainFrame and KART.MainFrame:IsShown()
        and CT.OnSettingsTab then
        CT.OnSettingsTab(true)
    elseif CT.UpdateFlyoutVisibility then
        CT.UpdateFlyoutVisibility()
    end
    if KART.RefreshModuleChips then KART.RefreshModuleChips() end
end
local function CtLayoutChanged()
    if CT.ApplyLayout then CT.ApplyLayout() end
    CtRefresh()
    if CT.RefreshGradientSwatches then CT.RefreshGradientSwatches() end
end

local function CtPickColor(tbl, after)
    if not tbl then return end
    local store = {
        r = math.floor(((tbl.r or 1) * 100) + 0.5),
        g = math.floor(((tbl.g or 1) * 100) + 0.5),
        b = math.floor(((tbl.b or 1) * 100) + 0.5),
    }
    KART.UI:OpenColorPicker({
        store = store, rKey = "r", gKey = "g", bKey = "b",
        onApply = function()
            tbl.r = store.r / 100
            tbl.g = store.g / 100
            tbl.b = store.b / 100
            if after then after() end
        end,
    })
end


local ctPreviewCard = KART.UI:CreateCard(KART.CoTankPanel)
ctPreviewCard:SetPoint("TOPLEFT", KART.CoTankPanel, "TOPLEFT", 20, -12)
ctPreviewCard:SetSize(500, 286)
local ctPreviewTitle = ctPreviewCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
ctPreviewTitle:SetPoint("TOPLEFT", ctPreviewCard, "TOPLEFT", 16, -12)
KART.UI:RegisterLabel(ctPreviewTitle, "LABEL_CT_PREVIEW")
KART.CtPreviewSlot = CreateFrame("Frame", nil, ctPreviewCard)
KART.CtPreviewSlot:SetPoint("TOPLEFT", ctPreviewCard, "TOPLEFT", 16, -36)
KART.CtPreviewSlot:SetPoint("BOTTOMRIGHT", ctPreviewCard, "BOTTOMRIGHT", -16, 90)
if KART.CtPreviewSlot.SetClipsChildren then
    KART.CtPreviewSlot:SetClipsChildren(false)
end
KART.CtAuraEngineNote = ctPreviewCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.CtAuraEngineNote:SetPoint("BOTTOMLEFT", ctPreviewCard, "BOTTOMLEFT", 16, 10)
KART.CtAuraEngineNote:SetWidth(468)
KART.CtAuraEngineNote:SetJustifyH("LEFT")
KART.CtAuraEngineNote:SetText(KART.CT.AuraEngineNoteText())
KART.UI:RegisterLabel(KART.CtAuraEngineNote)

KART.CbCtPreviewSecrets = KART.UI:CreateSettingsCheckbox(ctPreviewCard, {
    name = "KART_CtPreviewSecrets", labelKey = "SET_CT_PREVIEW_SECRETS",
    tooltipKey = "DESC_CT_PREVIEW_SECRETS",
    store = CtStore, key = "previewSecrets", y = -20,
    onChanged = CtRefresh,
})
KART.CbCtPreviewSecrets:ClearAllPoints()
KART.CbCtPreviewSecrets:SetPoint("BOTTOMLEFT", ctPreviewCard, "BOTTOMLEFT", 12, 32)
KART.CbCtPreviewSecrets.text:SetWidth(430)
KART.CbCtPreviewSecrets.text:SetJustifyH("LEFT")
-- The note and the switch stand on the bottom edge. The slot keeps its height: the card grows by
-- what the two need beyond the default size.
KART.CtPreviewCard = ctPreviewCard
KART.UI:FlowCard(ctPreviewCard, { after = function(card, big)
    local up, over = 0, 0
    if big then
        over = math.max(0, (KART.CbCtPreviewSecrets.text:GetStringHeight() - 16) / 2)
        -- Hidden while the aura engine is there, which is the normal case.
        local note = KART.CtAuraEngineNote
        local noteHeight = note:IsShown() and note:GetStringHeight() + 4 or 0
        up = math.max(0, 10 + noteHeight + over - 32)
    end
    KART.CbCtPreviewSecrets:ClearAllPoints()
    KART.CbCtPreviewSecrets:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 32 + up)
    KART.CtPreviewSlot:ClearAllPoints()
    KART.CtPreviewSlot:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -36)
    KART.CtPreviewSlot:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, 90 + up + over)
    card:SetHeight(286 + up + over)
end })
-- Forever has no secret values to preview.
if KART.IS_FOREVER then KART.CbCtPreviewSecrets:Hide() end

local ctModCard = KART.UI:CreateCard(KART.CoTankPanel)
ctModCard:SetPoint("TOPLEFT", ctPreviewCard, "BOTTOMLEFT", 0, -20)
ctModCard:SetSize(500, 110)

KART.CbCtModuleEnabled = KART.UI:CreateSettingsCheckbox(ctModCard, {
    name = "KART_CtModuleEnabled", labelKey = "SET_CT_MODULE_ENABLED",
    store = KART.SettingsStore, key = "ctModuleEnabled", y = -20,
    tooltipKey = "DESC_CT_MODULE_ENABLED",
    onChanged = CtEnable,
})
KART.CbCtModuleEnabled.text:SetWidth(190)
KART.CbCtModuleEnabled.text:SetJustifyH("LEFT")

-- X on the flyout only hides it; this is the way back in while the tab stays open.
KART.BtnCtSettings = KART.UI:LocaleButton(ctModCard, "TAB_SETTINGS")
KART.BtnCtSettings:SetSize(120, 22)
KART.BtnCtSettings:SetPoint("TOPLEFT", ctModCard, "TOPLEFT", 260, -18)
KART.BtnCtSettings:SetScript("OnClick", function()
    if not KART.CtFlyout then return end
    if not (KART_Settings and KART_Settings.ctModuleEnabled) then return end
    if CT.UpdateFlyoutAnchor then CT.UpdateFlyoutAnchor() end
    KART.CtFlyout:Show()
end)

KART.CbCtTestMode = KART.UI:CreateSettingsCheckbox(ctModCard, {
    name = "KART_CtTestMode", labelKey = "SET_CT_TESTMODE",
    store = CtStore, key = "testMode", y = -50,
    tooltipKey = "DESC_CT_TESTMODE",
    onChanged = CtRefresh,
})
KART.CbCtTestMode:ClearAllPoints()
KART.CbCtTestMode:SetPoint("TOPLEFT", ctModCard, "TOPLEFT", 260, -50)
KART.CbCtTestMode.text:SetWidth(190)
KART.CbCtTestMode.text:SetJustifyH("LEFT")

KART.CbCtLock = KART.UI:CreateSettingsCheckbox(ctModCard, {
    name = "KART_CtLock", labelKey = "SET_CT_LOCK",
    store = CtStore, key = "locked", y = -50,
    tooltipKey = "DESC_CT_LOCK",
    onChanged = CtRefresh,
})
KART.CbCtLock.text:SetWidth(190)
KART.CbCtLock.text:SetJustifyH("LEFT")

KART.CbCtOnlyGroup = KART.UI:CreateSettingsCheckbox(ctModCard, {
    name = "KART_CtOnlyGroup", labelKey = "SET_CT_ONLY_GROUP",
    store = CtStore, key = "onlyInGroup", y = -80,
    tooltipKey = "DESC_CT_ONLY_GROUP",
    onChanged = CtRefresh,
})
KART.CbCtOnlyGroup:ClearAllPoints()
KART.CbCtOnlyGroup:SetPoint("TOPLEFT", ctModCard, "TOPLEFT", 260, -80)
KART.CbCtOnlyGroup.text:SetWidth(190)
KART.CbCtOnlyGroup.text:SetJustifyH("LEFT")

KART.CbCtOnlyInstance = KART.UI:CreateSettingsCheckbox(ctModCard, {
    name = "KART_CtOnlyInstance", labelKey = "SET_CT_ONLY_INSTANCE",
    store = CtStore, key = "onlyInInstance", y = -80,
    tooltipKey = "DESC_CT_ONLY_INSTANCE",
    onChanged = CtRefresh,
})
KART.CbCtOnlyInstance.text:SetWidth(220)
KART.CbCtOnlyInstance.text:SetJustifyH("LEFT")

local ctRowCard = KART.UI:CreateCard(KART.CoTankPanel)
ctRowCard:SetPoint("TOPLEFT", ctModCard, "BOTTOMLEFT", 0, -20)
ctRowCard:SetSize(500, 120)

KART.SldCtWidth = KART.UI:CreateSettingsSlider(ctRowCard, {
    name = "KART_CtWidthSlider", labelKey = "SET_CT_WIDTH",
    min = 100, max = 400, store = CtStore, key = "width", y = -20,
    onChanged = CtLayoutChanged,
})
KART.SldCtHeight = KART.UI:CreateSettingsSlider(ctRowCard, {
    name = "KART_CtHeightSlider", labelKey = "SET_CT_HEIGHT",
    min = 20, max = 80, store = CtStore, key = "height", y = -20,
    onChanged = CtLayoutChanged,
})
KART.SldCtHeight:ClearAllPoints()
KART.SldCtHeight:SetPoint("TOPLEFT", ctRowCard, "TOPLEFT", 260, -36)
KART.SldCtScale = KART.UI:CreateSettingsSlider(ctRowCard, {
    name = "KART_CtScaleSlider", labelKey = "SET_CT_SCALE",
    min = 50, max = 200, store = CtStore, key = "scale", y = -70,
    onChanged = function()
        CtStore().scale = KART.SldCtScale:GetValue() / 100
        CtLayoutChanged()
    end,
})

local CT_HEALTH_COLOR_L = {
    class = function() return L.CT_HEALTH_COLOR_CLASS end,
    custom = function() return L.CT_HEALTH_COLOR_CUSTOM end,
    health = function() return L.CT_HEALTH_COLOR_HEALTH end,
}
local CT_HEALTH_TEXT_L = {
    percent = function() return L.CT_HEALTH_TEXT_PERCENT end,
    current = function() return L.CT_HEALTH_TEXT_CURRENT end,
    both = function() return L.CT_HEALTH_TEXT_BOTH end,
    deficit = function() return L.CT_HEALTH_TEXT_DEFICIT end,
}
local CT_ANCHOR_L = {
    TOPLEFT = function() return L.CT_ANCHOR_TOPLEFT end,
    TOPRIGHT = function() return L.CT_ANCHOR_TOPRIGHT end,
    BOTTOMLEFT = function() return L.CT_ANCHOR_BOTTOMLEFT end,
    BOTTOMRIGHT = function() return L.CT_ANCHOR_BOTTOMRIGHT end,
}
local CT_GROWTH_L = {
    right = function() return L.CT_GROWTH_RIGHT end,
    left = function() return L.CT_GROWTH_LEFT end,
    up = function() return L.CT_GROWTH_UP end,
    down = function() return L.CT_GROWTH_DOWN end,
}
local CT_ANCHOR_OPTS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
local CT_GROWTH_OPTS = { "right", "left", "up", "down" }

local function RefreshCtHealthColorBtn()
    if not KART_Settings then return end
    local mode = CtStore().healthColor or "class"
    local labelFn = CT_HEALTH_COLOR_L[mode]
    KART.BtnCtHealthColor.text:SetText(L.SET_CT_HEALTH_COLOR .. ": " .. (labelFn and labelFn() or mode))
end
local function RefreshCtHealthTextBtn()
    if not KART_Settings then return end
    local mode = CtStore().healthText or "both"
    local labelFn = CT_HEALTH_TEXT_L[mode]
    KART.BtnCtHealthText.text:SetText(L.SET_CT_HEALTH_TEXT .. ": " .. (labelFn and labelFn() or mode))
end
local function RefreshCtStripEnumBtn(btn, title, storeFn, key, labelMap, default)
    if not KART_Settings then return end
    local mode = storeFn()[key] or default
    local labelFn = labelMap[mode]
    btn.text:SetText(title .. ": " .. (labelFn and labelFn() or mode))
end
local function RefreshCtDebuffAnchorBtn()
    RefreshCtStripEnumBtn(KART.BtnCtDebuffAnchor, L.SET_CT_AURA_ANCHOR, CtDebuffs, "anchor", CT_ANCHOR_L, "TOPLEFT")
end
local function RefreshCtDebuffGrowthBtn()
    RefreshCtStripEnumBtn(KART.BtnCtDebuffGrowth, L.SET_CT_AURA_GROWTH, CtDebuffs, "growth", CT_GROWTH_L, "right")
end
local function RefreshCtBuffAnchorBtn()
    RefreshCtStripEnumBtn(KART.BtnCtBuffAnchor, L.SET_CT_AURA_ANCHOR, CtBuffs, "anchor", CT_ANCHOR_L, "BOTTOMRIGHT")
end
local function RefreshCtBuffGrowthBtn()
    RefreshCtStripEnumBtn(KART.BtnCtBuffGrowth, L.SET_CT_AURA_GROWTH, CtBuffs, "growth", CT_GROWTH_L, "left")
end

-- Co-Tank settings flyout (Look / Text / Auras), parented to UIParent beside the main window.
local ctFlyout = CreateFrame("Frame", "KART_CtFlyout", UIParent, "BackdropTemplate")
ctFlyout:SetSize(580, 700)
KART.UI:ApplyPopupArtwork(ctFlyout)
KART.UI:ApplyPopupChrome(ctFlyout, { title = L.TAB_COTANK })
KART.UI:RegisterStrataFrame(ctFlyout)
ctFlyout:SetClampedToScreen(true)
ctFlyout:SetMovable(true)
ctFlyout:EnableMouse(true)
ctFlyout:RegisterForDrag("LeftButton")
ctFlyout:SetScript("OnDragStart", function(self)
    self:StartMoving()
    if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
end)
ctFlyout:SetScript("OnDragStop", function(self)
    if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
    self:StopMovingOrSizing()
    self.userPlaced = true
end)
ctFlyout:Hide()
KART.CtFlyout = ctFlyout

function CT.UpdateFlyoutAnchor()
    if not KART.CtFlyout or not KART.MainFrame then return end
    if KART.CtFlyout.userPlaced then return end
    KART.CtFlyout:ClearAllPoints()
    KART.CtFlyout:SetPoint("TOPLEFT", KART.MainFrame, "TOPRIGHT", 8, -64)
end

function CT.UpdateFlyoutVisibility()
    if not KART.CtFlyout then return end
    local show = KART.CurrentTab == 6
        and KART.MainFrame and KART.MainFrame:IsShown()
        and KART_Settings and KART_Settings.ctModuleEnabled
    if show then
        CT.UpdateFlyoutAnchor()
        KART.CtFlyout:Show()
    else
        KART.CtFlyout:Hide()
    end
end

local ctFlyTabBar = CreateFrame("Frame", nil, ctFlyout)
ctFlyTabBar:SetPoint("TOPLEFT", ctFlyout, "TOPLEFT", 12, -36)
ctFlyTabBar:SetPoint("TOPRIGHT", ctFlyout, "TOPRIGHT", -12, -36)
ctFlyTabBar:SetHeight(28)
ctFlyTabBar:EnableMouse(true)
ctFlyTabBar:RegisterForDrag("LeftButton")
ctFlyTabBar:SetScript("OnDragStart", function(self)
    ctFlyout:StartMoving()
    if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self, nil, ctFlyout) end
end)
ctFlyTabBar:SetScript("OnDragStop", function(self)
    if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
    ctFlyout:StopMovingOrSizing()
    ctFlyout.userPlaced = true
end)

local ctFlyScroll = CreateFrame("ScrollFrame", "KART_CtFlyoutScroll", ctFlyout, "UIPanelScrollFrameTemplate")
ctFlyScroll:SetPoint("TOPLEFT", ctFlyout, "TOPLEFT", 12, -68)
ctFlyScroll:SetPoint("BOTTOMRIGHT", ctFlyout, "BOTTOMRIGHT", -28, 12)
local ctFlyChild = CreateFrame("Frame", nil, ctFlyScroll)
ctFlyScroll:SetScrollChild(ctFlyChild)
local ctFlyThumb = KART.UI:StripScrollbarTextures(ctFlyScroll)
if ctFlyThumb then ctFlyThumb:SetSize(8, 30) end
KART.UI:RegisterAccentTexture(ctFlyThumb, 0.6)
local ctFlyBar = _G["KART_CtFlyoutScrollScrollBar"]
if ctFlyBar then
    ctFlyBar:ClearAllPoints()
    ctFlyBar:SetPoint("TOPLEFT", ctFlyScroll, "TOPRIGHT", 6, -2)
    ctFlyBar:SetPoint("BOTTOMLEFT", ctFlyScroll, "BOTTOMRIGHT", 6, 2)
end
ctFlyScroll.scrollBarHideable = true

local ctFlyLook = CreateFrame("Frame", nil, ctFlyChild)
local ctFlyText = CreateFrame("Frame", nil, ctFlyChild)
local ctFlyAuras = CreateFrame("Frame", nil, ctFlyChild)
ctFlyLook:SetAllPoints()
ctFlyText:SetAllPoints()
ctFlyAuras:SetAllPoints()
ctFlyText:Hide()
ctFlyAuras:Hide()
KART.CtFlyoutPanels = { ctFlyLook, ctFlyText, ctFlyAuras }

local CT_FLYOUT_HEIGHTS = { 860, 490, 980 }
local ctFlyoutStacks = {} -- filled once the cards exist
local ctFlyoutTab = 1
local function UpdateCtFlyoutScrollRange(tabIndex)
    ctFlyoutTab = tabIndex
    local h = CT_FLYOUT_HEIGHTS[tabIndex] or 750
    if ctFlyoutStacks[tabIndex] then
        h = math.max(h, KART.UI:StackHeight(ctFlyoutStacks[tabIndex]))
    end
    ctFlyChild:SetSize(516, math.max(h, ctFlyScroll:GetHeight()))
    local maxScroll = math.max(0, ctFlyChild:GetHeight() - ctFlyScroll:GetHeight())
    if ctFlyScroll:GetVerticalScroll() > maxScroll then
        ctFlyScroll:SetVerticalScroll(maxScroll)
    end
end

function KART.ShowCtFlyoutTab(tabIndex)
    for i, panel in ipairs(KART.CtFlyoutPanels) do
        panel:SetShown(i == tabIndex)
    end
    if KART.CtFlyoutTabButtons then
        for i, btn in ipairs(KART.CtFlyoutTabButtons) do
            local active = i == tabIndex
            btn.text:SetTextColor(active and 1 or 0.75, active and 1 or 0.75, active and 1 or 0.75)
        end
    end
    UpdateCtFlyoutScrollRange(tabIndex)
end

KART.CtFlyoutTabButtons = {}
local function AddCtFlyoutTab(index, labelKey, xOff)
    local btn = KART.UI:LocaleButton(ctFlyTabBar, labelKey)
    btn:SetSize(160, 24)
    btn:SetPoint("TOPLEFT", ctFlyTabBar, "TOPLEFT", xOff, 0)
    btn:SetScript("OnClick", function() KART.ShowCtFlyoutTab(index) end)
    KART.CtFlyoutTabButtons[index] = btn
    return btn
end
AddCtFlyoutTab(1, "TAB_CT_LOOK", 0)
AddCtFlyoutTab(2, "TAB_CT_TEXT", 168)
AddCtFlyoutTab(3, "TAB_CT_AURAS", 336)
KART.ShowCtFlyoutTab(1)

if KART.MainFrame and KART.MainFrame.clickArea then
    KART.MainFrame.clickArea:HookScript("OnDragStop", function()
        if CT.UpdateFlyoutAnchor then CT.UpdateFlyoutAnchor() end
    end)
end

local CT_FILL_L = {
    right = function() return L.CT_FILL_RIGHT end,
    left = function() return L.CT_FILL_LEFT end,
    up = function() return L.CT_FILL_UP end,
    down = function() return L.CT_FILL_DOWN end,
}
local CT_FILL_OPTS = { "right", "left", "up", "down" }
local CT_OUTLINE_L = {
    NONE = function() return L.CT_OUTLINE_NONE end,
    OUTLINE = function() return L.CT_OUTLINE_OUTLINE end,
    THICKOUTLINE = function() return L.CT_OUTLINE_THICK end,
}
local CT_OUTLINE_OPTS = { "NONE", "OUTLINE", "THICKOUTLINE" }
local CT_TEXT_ANCHOR_OPTS = { "LEFT", "RIGHT", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "CENTER" }

local function RefreshCtFillBtn()
    if not KART_Settings then return end
    local mode = CtStore().healthFill or "right"
    local labelFn = CT_FILL_L[mode]
    KART.BtnCtHealthFill.text:SetText(L.SET_CT_HEALTH_FILL .. ": " .. (labelFn and labelFn() or mode))
end

local function CtTextureLabel(key)
    key = key or CtStore().healthTexture
    if not key then return L.CT_TEXTURE_SMOOTH end
    if key:find("WHITE8X8", 1, true) then return L.CT_TEXTURE_FLAT end
    if key:find("UI%-StatusBar", 1, true) then return L.CT_TEXTURE_SMOOTH end
    return key:match("[^\\]+$") or key
end

local function RefreshCtTextureBtn()
    if not KART_Settings or not KART.BtnCtHealthTexture then return end
    KART.BtnCtHealthTexture.text:SetText(L.SET_CT_HEALTH_TEXTURE .. ": " .. CtTextureLabel())
end

-- Title plus a list of options. labelOf is nil when the option string is the label.
-- The title is read on click, so a locale refresh still reaches the open menu.
local function BindOptionMenu(btn, titleFn, opts, labelOf, storeFn, key, refreshFn, onChanged)
    btn:SetScript("OnClick", function(self)
        MenuUtil.CreateContextMenu(self, function(_, rootDescription)
            rootDescription:CreateTitle(titleFn())
            for _, opt in ipairs(opts) do
                local label = labelOf and labelOf(opt) or opt
                rootDescription:CreateButton(label, function()
                    storeFn()[key] = opt
                    refreshFn()
                    onChanged()
                end)
            end
        end)
    end)
end

local ctLookCard = KART.UI:CreateCard(ctFlyLook)
ctLookCard:SetPoint("TOPLEFT", ctFlyLook, "TOPLEFT", 12, -12)
ctLookCard:SetSize(500, 540)

KART.BtnCtHealthFill = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEALTH_FILL", "DESC_CT_HEALTH_FILL")
KART.BtnCtHealthFill:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -20)
KART.BtnCtHealthFill:SetSize(220, 22)
BindOptionMenu(KART.BtnCtHealthFill, function() return L.SET_CT_HEALTH_FILL end, CT_FILL_OPTS,
    function(opt) return CT_FILL_L[opt]() end, CtStore, "healthFill", RefreshCtFillBtn, CtLayoutChanged)

KART.BtnCtHealthTexture = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEALTH_TEXTURE", "DESC_CT_HEALTH_TEXTURE")
KART.BtnCtHealthTexture:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -20)
KART.BtnCtHealthTexture:SetSize(220, 22)
KART.BtnCtHealthTexture:SetScript("OnClick", function(self)
    MenuUtil.CreateContextMenu(self, function(_, rootDescription)
        rootDescription:CreateTitle(L.SET_CT_HEALTH_TEXTURE)
        if LSM then
            local textures = LSM:List("statusbar")
            for _, name in ipairs(textures) do
                rootDescription:CreateButton(name, function()
                    CtStore().healthTexture = name
                    RefreshCtTextureBtn()
                    CtLayoutChanged()
                end)
            end
        else
            rootDescription:CreateButton(L.CT_TEXTURE_SMOOTH, function()
                CtStore().healthTexture = "Interface\\TargetingFrame\\UI-StatusBar"
                RefreshCtTextureBtn()
                CtLayoutChanged()
            end)
            rootDescription:CreateButton(L.CT_TEXTURE_FLAT, function()
                CtStore().healthTexture = "Interface\\Buttons\\WHITE8X8"
                RefreshCtTextureBtn()
                CtLayoutChanged()
            end)
        end
    end)
end)

KART.SldCtHealthAlpha = KART.UI:CreateSettingsSlider(ctLookCard, {
    name = "KART_CtHealthAlphaSlider", labelKey = "SET_CT_HEALTH_ALPHA",
    min = 10, max = 100, store = CtStore, key = "healthAlpha", y = -60,
    onChanged = function()
        CtStore().healthAlpha = KART.SldCtHealthAlpha:GetValue() / 100
        CtLayoutChanged()
    end,
})
KART.SldCtTrackAlpha = KART.UI:CreateSettingsSlider(ctLookCard, {
    name = "KART_CtTrackAlphaSlider", labelKey = "SET_CT_TRACK_ALPHA",
    min = 0, max = 100, store = CtStore, key = "trackAlpha", y = -60,
    onChanged = function()
        CtStore().trackAlpha = KART.SldCtTrackAlpha:GetValue() / 100
        CtLayoutChanged()
    end,
})
KART.SldCtTrackAlpha:ClearAllPoints()
KART.SldCtTrackAlpha:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -76)

KART.BtnCtCustomColor = KART.UI:LocaleButton(ctLookCard, "SET_CT_CUSTOM_COLOR")
KART.BtnCtCustomColor:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -110)
KART.BtnCtCustomColor:SetSize(220, 22)
KART.BtnCtCustomColor:SetScript("OnClick", function()
    CtPickColor(CtStore().healthCustom, CtLayoutChanged)
end)
KART.BtnCtBgColor = KART.UI:LocaleButton(ctLookCard, "SET_CT_BG_COLOR")
KART.BtnCtBgColor:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -110)
KART.BtnCtBgColor:SetSize(220, 22)
KART.BtnCtBgColor:SetScript("OnClick", function()
    CtPickColor(CtStore().bgColor, CtLayoutChanged)
end)

KART.BtnCtHealthHigh = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEALTH_HIGH")
KART.BtnCtHealthHigh:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -142)
KART.BtnCtHealthHigh:SetSize(220, 22)
KART.BtnCtHealthHigh:SetScript("OnClick", function()
    CtPickColor(CtStore().healthHigh, CtLayoutChanged)
end)
KART.BtnCtHealthMid = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEALTH_MID")
KART.BtnCtHealthMid:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -142)
KART.BtnCtHealthMid:SetSize(220, 22)
KART.BtnCtHealthMid:SetScript("OnClick", function()
    CtPickColor(CtStore().healthMid, CtLayoutChanged)
end)
KART.BtnCtHealthLow = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEALTH_LOW")
KART.BtnCtHealthLow:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -174)
KART.BtnCtHealthLow:SetSize(220, 22)
KART.BtnCtHealthLow:SetScript("OnClick", function()
    CtPickColor(CtStore().healthLow, CtLayoutChanged)
end)

KART.BtnCtHealthColor = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEALTH_COLOR", "DESC_CT_HEALTH_COLOR")
KART.BtnCtHealthColor:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -174)
KART.BtnCtHealthColor:SetSize(220, 22)
BindOptionMenu(KART.BtnCtHealthColor, function() return L.SET_CT_HEALTH_COLOR end, { "class", "custom", "health" },
    function(opt) return CT_HEALTH_COLOR_L[opt]() end, CtStore, "healthColor", RefreshCtHealthColorBtn, CtRefresh)

KART.SldCtBgAlpha = KART.UI:CreateSettingsSlider(ctLookCard, {
    name = "KART_CtBgAlphaSlider", labelKey = "SET_CT_BG_ALPHA",
    min = 10, max = 100, store = CtStore, key = "bgAlpha", y = -210,
    onChanged = function()
        CtStore().bgAlpha = KART.SldCtBgAlpha:GetValue() / 100
        CtLayoutChanged()
    end,
})
KART.SldCtBorderSize = KART.UI:CreateSettingsSlider(ctLookCard, {
    name = "KART_CtBorderSizeSlider", labelKey = "SET_CT_BORDER_SIZE",
    min = 0, max = 4, store = CtStore, key = "borderSize", y = -210,
    onChanged = CtLayoutChanged,
})
KART.SldCtBorderSize:ClearAllPoints()
KART.SldCtBorderSize:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -226)

KART.BtnCtBorderColor = KART.UI:LocaleButton(ctLookCard, "SET_CT_BORDER_COLOR")
KART.BtnCtBorderColor:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -260)
KART.BtnCtBorderColor:SetSize(220, 22)
KART.BtnCtBorderColor:SetScript("OnClick", function()
    CtPickColor(CtStore().borderColor, CtLayoutChanged)
end)

KART.CbCtAbsorb = KART.UI:CreateSettingsCheckbox(ctLookCard, {
    name = "KART_CtAbsorb", labelKey = "SET_CT_ABSORB",
    store = CtStore, key = "absorbShow", y = -292,
    onChanged = CtRefresh,
})
KART.CbCtAbsorb.text:SetWidth(430)
KART.CbCtAbsorb.text:SetJustifyH("LEFT")
KART.CbCtHealAbsorb = KART.UI:CreateSettingsCheckbox(ctLookCard, {
    name = "KART_CtHealAbsorb", labelKey = "SET_CT_HEAL_ABSORB",
    store = CtStore, key = "healAbsorbShow", y = -318,
    onChanged = CtRefresh,
})
KART.CbCtHealAbsorb.text:SetWidth(430)
KART.CbCtHealAbsorb.text:SetJustifyH("LEFT")

KART.BtnCtAbsorbColor = KART.UI:LocaleButton(ctLookCard, "SET_CT_ABSORB_COLOR")
KART.BtnCtAbsorbColor:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -350)
KART.BtnCtAbsorbColor:SetSize(220, 22)
KART.BtnCtAbsorbColor:SetScript("OnClick", function()
    CtPickColor(CtStore().absorbColor, CtLayoutChanged)
end)
KART.SldCtAbsorbAlpha = KART.UI:CreateSettingsSlider(ctLookCard, {
    name = "KART_CtAbsorbAlphaSlider", labelKey = "SET_CT_ABSORB_ALPHA",
    min = 10, max = 100, store = CtStore, key = "absorbAlpha", y = -350,
    onChanged = function()
        CtStore().absorbAlpha = KART.SldCtAbsorbAlpha:GetValue() / 100
        CtLayoutChanged()
    end,
})
KART.SldCtAbsorbAlpha:ClearAllPoints()
KART.SldCtAbsorbAlpha:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -366)

KART.BtnCtHealAbsorbColor = KART.UI:LocaleButton(ctLookCard, "SET_CT_HEAL_ABSORB_COLOR")
KART.BtnCtHealAbsorbColor:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -408)
KART.BtnCtHealAbsorbColor:SetSize(220, 22)
KART.BtnCtHealAbsorbColor:SetScript("OnClick", function()
    CtPickColor(CtStore().healAbsorbColor, CtLayoutChanged)
end)
KART.SldCtHealAbsorbAlpha = KART.UI:CreateSettingsSlider(ctLookCard, {
    name = "KART_CtHealAbsorbAlphaSlider", labelKey = "SET_CT_HEAL_ABSORB_ALPHA",
    min = 10, max = 100, store = CtStore, key = "healAbsorbAlpha", y = -408,
    onChanged = function()
        CtStore().healAbsorbAlpha = KART.SldCtHealAbsorbAlpha:GetValue() / 100
        CtLayoutChanged()
    end,
})
KART.SldCtHealAbsorbAlpha:ClearAllPoints()
KART.SldCtHealAbsorbAlpha:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -424)

KART.CbCtGradient = KART.UI:CreateSettingsCheckbox(ctLookCard, {
    name = "KART_CtGradient", labelKey = "SET_CT_GRADIENT", tooltipKey = "DESC_CT_GRADIENT",
    store = CtStore, key = "gradient", y = -456,
    onChanged = CtLayoutChanged,
})

KART.BtnCtGradientFrom = KART.UI:LocaleButton(ctLookCard, "SET_CT_GRADIENT_FROM")
KART.BtnCtGradientFrom:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 20, -488)
KART.BtnCtGradientFrom:SetSize(220, 22)
KART.UI:AttachColorSwatch(KART.BtnCtGradientFrom)
KART.BtnCtGradientFrom:SetScript("OnClick", function()
    CtPickColor(CtStore().gradientFrom, CtLayoutChanged)
end)
KART.BtnCtGradientTo = KART.UI:LocaleButton(ctLookCard, "SET_CT_GRADIENT_TO")
KART.BtnCtGradientTo:SetPoint("TOPLEFT", ctLookCard, "TOPLEFT", 260, -488)
KART.BtnCtGradientTo:SetSize(220, 22)
KART.UI:AttachColorSwatch(KART.BtnCtGradientTo)
KART.BtnCtGradientTo:SetScript("OnClick", function()
    CtPickColor(CtStore().gradientTo, CtLayoutChanged)
end)

function CT.RefreshGradientSwatches()
    if not KART_Settings or not KART.UI.PaintColorSwatch then return end
    local ct = CtStore()
    KART.UI:PaintColorSwatch(KART.BtnCtGradientFrom, ct.gradientFrom)
    KART.UI:PaintColorSwatch(KART.BtnCtGradientTo, ct.gradientTo)
end

local function CtBuildTextBlock(card, y0, titleKey, storeFn, prefix)
    local titleFS = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    titleFS:SetPoint("TOPLEFT", card, "TOPLEFT", 20, y0)
    KART.UI:RegisterLabel(titleFS, titleKey)

    local show = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_Ct" .. prefix .. "Show", labelKey = "SET_CT_TEXT_SHOW",
        store = storeFn, key = "show", y = y0 - 24,
        onChanged = CtLayoutChanged,
    })
    local size = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "Size", labelKey = "SET_CT_TEXT_SIZE",
        min = 0, max = 32, store = storeFn, key = "size", y = y0 - 24,
        onChanged = CtLayoutChanged,
    })
    size:ClearAllPoints()
    size:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 40)

    local colorBtn = KART.UI:LocaleButton(card, "SET_CT_TEXT_COLOR")
    colorBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 20, y0 - 80)
    colorBtn:SetSize(220, 22)
    colorBtn:SetScript("OnClick", function()
        local st = storeFn()
        st.color = st.color or { r = 1, g = 1, b = 1 }
        CtPickColor(st.color, CtLayoutChanged)
    end)
    local classCb = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_Ct" .. prefix .. "Class", labelKey = "SET_CT_TEXT_CLASS",
        store = storeFn, key = "classColor", y = y0 - 80,
        onChanged = CtLayoutChanged,
    })
    classCb:ClearAllPoints()
    classCb:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 80)

    local outlineBtn = KART.UI:LocaleButton(card, "SET_CT_TEXT_OUTLINE")
    outlineBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 20, y0 - 112)
    outlineBtn:SetSize(220, 22)
    local function refreshOutline()
        local mode = storeFn().outline or "OUTLINE"
        local labelFn = CT_OUTLINE_L[mode]
        outlineBtn.text:SetText(L.SET_CT_TEXT_OUTLINE .. ": " .. (labelFn and labelFn() or mode))
    end
    BindOptionMenu(outlineBtn, function() return L.SET_CT_TEXT_OUTLINE end, CT_OUTLINE_OPTS,
        function(opt) return CT_OUTLINE_L[opt]() end, storeFn, "outline", refreshOutline, CtLayoutChanged)

    local anchorBtn = KART.UI:LocaleButton(card, "SET_CT_TEXT_ANCHOR")
    anchorBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 112)
    anchorBtn:SetSize(220, 22)
    local function refreshAnchor()
        local mode = storeFn().anchor or "LEFT"
        anchorBtn.text:SetText(L.SET_CT_TEXT_ANCHOR .. ": " .. mode)
    end
    BindOptionMenu(anchorBtn, function() return L.SET_CT_TEXT_ANCHOR end, CT_TEXT_ANCHOR_OPTS,
        nil, storeFn, "anchor", refreshAnchor, CtLayoutChanged)

    local nudgeX = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "NudgeX", labelKey = "SET_CT_TEXT_NUDGE_X",
        min = -40, max = 40, store = storeFn, key = "x", y = y0 - 150,
        onChanged = CtLayoutChanged,
    })
    local nudgeY = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "NudgeY", labelKey = "SET_CT_TEXT_NUDGE_Y",
        min = -40, max = 40, store = storeFn, key = "y", y = y0 - 150,
        onChanged = CtLayoutChanged,
    })
    nudgeY:ClearAllPoints()
    nudgeY:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 166)

    return {
        show = show, size = size, colorBtn = colorBtn, classCb = classCb,
        outlineBtn = outlineBtn, refreshOutline = refreshOutline,
        anchorBtn = anchorBtn, refreshAnchor = refreshAnchor,
        nudgeX = nudgeX, nudgeY = nudgeY, titleFS = titleFS,
    }
end

local ctFadeCard = KART.UI:CreateCard(ctFlyLook)
ctFadeCard:SetPoint("TOPLEFT", ctLookCard, "BOTTOMLEFT", 0, -20)
ctFadeCard:SetSize(500, 280)

local ctTextCard = KART.UI:CreateCard(ctFlyText)
ctTextCard:SetPoint("TOPLEFT", ctFlyText, "TOPLEFT", 12, -12)
ctTextCard:SetSize(500, 490)

KART.BtnCtHealthText = KART.UI:LocaleButton(ctTextCard, "SET_CT_HEALTH_TEXT", "DESC_CT_HEALTH_TEXT")
KART.BtnCtHealthText:SetPoint("TOPLEFT", ctTextCard, "TOPLEFT", 20, -20)
KART.BtnCtHealthText:SetSize(220, 22)
BindOptionMenu(KART.BtnCtHealthText, function() return L.SET_CT_HEALTH_TEXT end,
    { "percent", "current", "both", "deficit" },
    function(opt) return CT_HEALTH_TEXT_L[opt]() end, CtStore, "healthText", RefreshCtHealthTextBtn, CtRefresh)

KART.SldCtNameMax = KART.UI:CreateSettingsSlider(ctTextCard, {
    name = "KART_CtNameMaxSlider", labelKey = "SET_CT_NAME_MAX",
    min = 4, max = 24, store = CtStore, key = "nameMaxLength", y = -20,
    onChanged = CtRefresh,
})
KART.SldCtNameMax:ClearAllPoints()
KART.SldCtNameMax:SetPoint("TOPLEFT", ctTextCard, "TOPLEFT", 260, -36)

KART.CtNameTextWidgets = CtBuildTextBlock(ctTextCard, -70, "LABEL_CT_NAME_TEXT", CtNameStyle, "Name")
KART.CtHealthTextWidgets = CtBuildTextBlock(ctTextCard, -276, "LABEL_CT_HEALTH_TEXT", CtHealthStyle, "Hp")

KART.CbCtRangeFadeOn = KART.UI:CreateSettingsCheckbox(ctFadeCard, {
    name = "KART_CtRangeFadeOn", labelKey = "SET_CT_RANGE_FADE_ON",
    store = CtStore, key = "rangeFade", y = -20,
    onChanged = CtRefresh,
})
KART.SldCtRangeFade = KART.UI:CreateSettingsSlider(ctFadeCard, {
    name = "KART_CtRangeFadeSlider", labelKey = "SET_CT_RANGE_FADE",
    min = 10, max = 100, store = CtStore, key = "rangeAlpha", y = -20,
    onChanged = function()
        CtStore().rangeAlpha = KART.SldCtRangeFade:GetValue() / 100
        CtLayoutChanged()
    end,
})
KART.SldCtRangeFade:ClearAllPoints()
KART.SldCtRangeFade:SetPoint("TOPLEFT", ctFadeCard, "TOPLEFT", 260, -36)
KART.SldCtDeadFade = KART.UI:CreateSettingsSlider(ctFadeCard, {
    name = "KART_CtDeadFadeSlider", labelKey = "SET_CT_DEAD_FADE",
    min = 10, max = 100, store = CtStore, key = "deadFade", y = -60,
    onChanged = function()
        CtStore().deadFade = KART.SldCtDeadFade:GetValue() / 100
        CtRefresh()
    end,
})
KART.SldCtOfflineFade = KART.UI:CreateSettingsSlider(ctFadeCard, {
    name = "KART_CtOfflineFadeSlider", labelKey = "SET_CT_OFFLINE_FADE",
    min = 10, max = 100, store = CtStore, key = "offlineFade", y = -60,
    onChanged = function()
        CtStore().offlineFade = KART.SldCtOfflineFade:GetValue() / 100
        CtRefresh()
    end,
})
KART.SldCtOfflineFade:ClearAllPoints()
KART.SldCtOfflineFade:SetPoint("TOPLEFT", ctFadeCard, "TOPLEFT", 260, -76)

KART.CbCtTargetBorder = KART.UI:CreateSettingsCheckbox(ctFadeCard, {
    name = "KART_CtTargetBorder", labelKey = "SET_CT_TARGET_BORDER",
    store = CtTargetBorder, key = "show", y = -110,
    tooltipKey = "DESC_CT_TARGET_BORDER",
    onChanged = CtRefresh,
})
KART.SldCtTargetBorderSize = KART.UI:CreateSettingsSlider(ctFadeCard, {
    name = "KART_CtTargetBorderSize", labelKey = "SET_CT_TARGET_BORDER_SIZE",
    min = 1, max = 6, store = CtTargetBorder, key = "size", y = -150,
    onChanged = CtLayoutChanged,
})
KART.BtnCtTargetBorderColor = KART.UI:LocaleButton(ctFadeCard, "SET_CT_TARGET_BORDER_COLOR")
KART.BtnCtTargetBorderColor:SetPoint("TOPLEFT", ctFadeCard, "TOPLEFT", 260, -166)
KART.BtnCtTargetBorderColor:SetSize(220, 22)
KART.BtnCtTargetBorderColor:SetScript("OnClick", function()
    local tb = CtTargetBorder()
    tb.color = tb.color or { r = 1, g = 0.85, b = 0.2 }
    CtPickColor(tb.color, CtLayoutChanged)
end)

local ctPreviewAsLabel = ctFadeCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
ctPreviewAsLabel:SetPoint("TOPLEFT", ctFadeCard, "TOPLEFT", 20, -200)
KART.UI:RegisterLabel(ctPreviewAsLabel, "SET_CT_PREVIEW_AS")

local ctPreviewStateHost = CreateFrame("Frame", nil, ctFadeCard)
ctPreviewStateHost:SetPoint("TOPLEFT", ctPreviewAsLabel, "BOTTOMLEFT", 0, -8)
ctPreviewStateHost:SetSize(460, 48)

local function CtPreviewStateIs(key)
    local state = KART.CT and KART.CT.previewState or "ok"
    if state ~= "oor" and state ~= "dead" and state ~= "offline" then
        state = "ok"
    end
    return state == key
end

local function RefreshCtPreviewStateChips()
    if not KART.CtPreviewStateChips then return end
    for _, chip in ipairs(KART.CtPreviewStateChips) do
        chip:PaintChip(CtPreviewStateIs(chip.stateKey))
    end
end

local function CreateCtPreviewStateChip(labelKey, key)
    local btn = KART.UI:CreateToggleChip(ctPreviewStateHost, KART.UI:LocaleString(labelKey) or "")
    KART.UI:BindLocale(btn, labelKey)
    btn:SetHeight(22)
    btn.stateKey = key
    function btn:Refresh()
        self:PaintChip(CtPreviewStateIs(key))
    end
    btn:SetScript("OnClick", function()
        if KART.CT and KART.CT.SetPreviewState then
            KART.CT.SetPreviewState(key)
        end
        RefreshCtPreviewStateChips()
    end)
    btn:Refresh()
    return btn
end

KART.CtPreviewStateChips = {
    CreateCtPreviewStateChip("SET_CT_PREVIEW_OK", "ok"),
    CreateCtPreviewStateChip("SET_CT_PREVIEW_OOR", "oor"),
    CreateCtPreviewStateChip("SET_CT_PREVIEW_DEAD", "dead"),
    CreateCtPreviewStateChip("SET_CT_PREVIEW_OFFLINE", "offline"),
}

function KART.LayoutCtPreviewStateChips()
    local chips = KART.CtPreviewStateChips
    if not chips then return end
    local gap, maxW, h = 4, 460, 22
    local cols = 2
    local w = math.floor((maxW - gap * (cols - 1)) / cols)
    local font = KART.UI.lastFont or "Fonts\\FRIZQT__.TTF"
    for i, chip in ipairs(chips) do
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        chip:SetSize(w, h)
        chip.text:SetFont(font, 9, "")
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", ctPreviewStateHost, "TOPLEFT", col * (w + gap), -row * (h + gap))
    end
    ctPreviewStateHost:SetHeight(h * 2 + gap)
end
KART.LayoutCtPreviewStateChips()

local function CtBuildAuraHeader(anchorFrame, anchorPoint, ax, ay, titleKey, storeFn, prefix, cardH, sizeMax, refreshAnchor, refreshGrowth)
    local title = ctFlyAuras:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", anchorFrame, anchorPoint, ax, ay)
    KART.UI:RegisterHeading(title, titleKey)

    local card = KART.UI:CreateCard(ctFlyAuras)
    card:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    card:SetSize(500, cardH)

    local show = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_Ct" .. prefix .. "Show", labelKey = "SET_CT_AURA_SHOW",
        store = storeFn, key = "show", y = -48,
        onChanged = CtRefresh,
    })
    local maxSlider = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "MaxSlider", labelKey = "SET_CT_AURA_MAX",
        min = 1, max = 16, store = storeFn, key = "max", y = -48,
        onChanged = CtLayoutChanged,
    })
    maxSlider:ClearAllPoints()
    maxSlider:SetPoint("TOPLEFT", card, "TOPLEFT", 260, -64)

    local size = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "SizeSlider", labelKey = "SET_CT_AURA_SIZE",
        min = 12, max = sizeMax, store = storeFn, key = "size", y = -88,
        onChanged = CtLayoutChanged,
    })
    local spacing = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "SpacingSlider", labelKey = "SET_CT_AURA_SPACING",
        min = 0, max = 8, store = storeFn, key = "spacing", y = -88,
        onChanged = CtLayoutChanged,
    })
    spacing:ClearAllPoints()
    spacing:SetPoint("TOPLEFT", card, "TOPLEFT", 260, -104)

    local anchorBtn = KART.UI:LocaleButton(card, "SET_CT_AURA_ANCHOR", "DESC_CT_AURA_ANCHOR")
    anchorBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -128)
    anchorBtn:SetSize(220, 22)
    BindOptionMenu(anchorBtn, function() return L.SET_CT_AURA_ANCHOR end, CT_ANCHOR_OPTS,
        function(opt) return CT_ANCHOR_L[opt]() end, storeFn, "anchor", refreshAnchor, CtLayoutChanged)

    local growthBtn = KART.UI:LocaleButton(card, "SET_CT_AURA_GROWTH", "DESC_CT_AURA_GROWTH")
    growthBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 260, -128)
    growthBtn:SetSize(220, 22)
    BindOptionMenu(growthBtn, function() return L.SET_CT_AURA_GROWTH end, CT_GROWTH_OPTS,
        function(opt) return CT_GROWTH_L[opt]() end, storeFn, "growth", refreshGrowth, CtLayoutChanged)

    show.text:SetWidth(190)
    show.text:SetJustifyH("LEFT")
    return title, card, show, maxSlider, size, spacing, anchorBtn, growthBtn
end

local ctDebuffTitle, ctDebuffCard
ctDebuffTitle, ctDebuffCard, KART.CbCtDebuffShow, KART.SldCtDebuffMax, KART.SldCtDebuffSize,
    KART.SldCtDebuffSpacing, KART.BtnCtDebuffAnchor, KART.BtnCtDebuffGrowth =
    CtBuildAuraHeader(ctFlyAuras, "TOPLEFT", 12, -12, "LABEL_CT_DEBUFFS", CtDebuffs, "Debuff", 430, 100,
        RefreshCtDebuffAnchorBtn, RefreshCtDebuffGrowthBtn)
KART.CtDebuffCard = ctDebuffCard

KART.CbCtHideLongDuration = KART.UI:CreateSettingsCheckbox(ctDebuffCard, {
    name = "KART_CtHideLongDuration", labelKey = "SET_CT_HIDE_LONG_DURATION",
    tooltipKey = "DESC_CT_HIDE_LONG_DURATION",
    store = CtDebuffs, key = "hideLongDuration", y = -360,
    onChanged = CtLayoutChanged,
})
KART.CbCtHideLongDuration.text:SetWidth(430)
KART.CbCtHideLongDuration.text:SetJustifyH("LEFT")
KART.CbCtHideFatigue = KART.UI:CreateSettingsCheckbox(ctDebuffCard, {
    name = "KART_CtHideFatigue", labelKey = "SET_CT_HIDE_FATIGUE",
    tooltipKey = "DESC_CT_HIDE_FATIGUE",
    store = CtDebuffs, key = "hideFatigue", y = -388,
    onChanged = CtLayoutChanged,
})
KART.CbCtHideFatigue.text:SetWidth(430)
KART.CbCtHideFatigue.text:SetJustifyH("LEFT")
-- Vanilla has no Bloodlust, so there is nothing to hide.
if KART.IS_FOREVER then KART.CbCtHideFatigue:Hide() end

local ctBuffTitle, ctBuffCard
ctBuffTitle, ctBuffCard, KART.CbCtBuffShow, KART.SldCtBuffMax, KART.SldCtBuffSize,
    KART.SldCtBuffSpacing, KART.BtnCtBuffAnchor, KART.BtnCtBuffGrowth =
    CtBuildAuraHeader(ctDebuffCard, "BOTTOMLEFT", 0, -18, "LABEL_CT_BUFFS", CtBuffs, "Buff", 450, 40,
        RefreshCtBuffAnchorBtn, RefreshCtBuffGrowthBtn)
KART.CtBuffCard = ctBuffCard

local function CtAddStripExtras(card, storeFn, prefix, y0)
    local perRow = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "PerRow", labelKey = "SET_CT_AURA_PER_ROW",
        min = 1, max = 20, store = storeFn, key = "perRow", y = y0,
        onChanged = CtLayoutChanged,
    })
    local border = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "Border", labelKey = "SET_CT_AURA_BORDER",
        min = 0, max = 4, store = storeFn, key = "borderSize", y = y0,
        onChanged = CtLayoutChanged,
    })
    border:ClearAllPoints()
    border:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 16)

    local nudgeX = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "NudgeX", labelKey = "SET_CT_AURA_NUDGE_X",
        min = -60, max = 60, store = storeFn, key = "x", y = y0 - 40,
        onChanged = CtLayoutChanged,
    })
    local nudgeY = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "NudgeY", labelKey = "SET_CT_AURA_NUDGE_Y",
        min = -60, max = 60, store = storeFn, key = "y", y = y0 - 40,
        onChanged = CtLayoutChanged,
    })
    nudgeY:ClearAllPoints()
    nudgeY:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 56)

    local borderColor = KART.UI:LocaleButton(card, "SET_CT_AURA_BORDER_COLOR")
    borderColor:SetPoint("TOPLEFT", card, "TOPLEFT", 20, y0 - 90)
    borderColor:SetSize(220, 22)
    borderColor:SetScript("OnClick", function()
        local st = storeFn()
        st.borderColor = st.borderColor or { r = 0, g = 0, b = 0 }
        CtPickColor(st.borderColor, CtLayoutChanged)
    end)

    local swipe = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_Ct" .. prefix .. "Swipe", labelKey = "SET_CT_AURA_SWIPE",
        store = storeFn, key = "swipe", y = y0 - 90,
        onChanged = CtLayoutChanged,
    })
    swipe:ClearAllPoints()
    swipe:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 90)

    local countdown = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_Ct" .. prefix .. "Countdown", labelKey = "SET_CT_AURA_COUNTDOWN",
        store = storeFn, key = "countdown", y = y0 - 120,
        onChanged = CtLayoutChanged,
    })
    local cdSize = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "CdSize", labelKey = "SET_CT_AURA_COUNTDOWN_SIZE",
        min = 0, max = 24, store = storeFn, key = "countdownSize", y = y0 - 120,
        onChanged = CtLayoutChanged,
    })
    cdSize:ClearAllPoints()
    cdSize:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 136)

    local stacks = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_Ct" .. prefix .. "Stacks", labelKey = "SET_CT_AURA_STACKS",
        store = storeFn, key = "stacks", y = y0 - 160,
        onChanged = CtLayoutChanged,
    })
    local stSize = KART.UI:CreateSettingsSlider(card, {
        name = "KART_Ct" .. prefix .. "StSize", labelKey = "SET_CT_AURA_STACKS_SIZE",
        min = 0, max = 24, store = storeFn, key = "stacksSize", y = y0 - 160,
        onChanged = CtLayoutChanged,
    })
    stSize:ClearAllPoints()
    stSize:SetPoint("TOPLEFT", card, "TOPLEFT", 260, y0 - 176)

    return {
        perRow = perRow, border = border, nudgeX = nudgeX, nudgeY = nudgeY,
        borderColor = borderColor, swipe = swipe, countdown = countdown,
        cdSize = cdSize, stacks = stacks, stSize = stSize,
    }
end

KART.CtDebuffExtra = CtAddStripExtras(ctDebuffCard, CtDebuffs, "DebuffEx", -158)
KART.CtBuffExtra = CtAddStripExtras(ctBuffCard, CtBuffs, "BuffEx", -158)

KART.CbCtHideLongBuffs = KART.UI:CreateSettingsCheckbox(ctBuffCard, {
    name = "KART_CtHideLongBuffs", labelKey = "SET_CT_HIDE_LONG_DURATION",
    tooltipKey = "DESC_CT_HIDE_LONG_BUFFS",
    store = CtBuffs, key = "hideLongDuration", y = -360,
    onChanged = CtLayoutChanged,
})
KART.CbCtHideLongBuffs.text:SetWidth(430)
KART.CbCtHideLongBuffs.text:SetJustifyH("LEFT")

local ctAuraChromeNote = ctBuffCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
ctAuraChromeNote:SetPoint("BOTTOMLEFT", ctBuffCard, "BOTTOMLEFT", 20, 12)
ctAuraChromeNote:SetWidth(460)
ctAuraChromeNote:SetJustifyH("LEFT")
ctAuraChromeNote:SetWordWrap(true)
KART.UI:RegisterLabel(ctAuraChromeNote, "SET_CT_AURA_DUMMY_CHROME")

for _, cb in ipairs({ KART.CbCtGradient, KART.CbCtTargetBorder }) do
    cb.text:SetWidth(430)
    cb.text:SetJustifyH("LEFT")
end
KART.CbCtRangeFadeOn.text:SetWidth(190)
KART.CbCtRangeFadeOn.text:SetJustifyH("LEFT")
for _, w in ipairs({ KART.CtNameTextWidgets, KART.CtHealthTextWidgets }) do
    w.show.text:SetWidth(190)
    w.show.text:SetJustifyH("LEFT")
    w.classCb.text:SetWidth(192)
    w.classCb.text:SetJustifyH("LEFT")
end
for _, w in ipairs({ KART.CtDebuffExtra, KART.CtBuffExtra }) do
    w.swipe.text:SetWidth(192)
    w.swipe.text:SetJustifyH("LEFT")
    for _, cb in ipairs({ w.countdown, w.stacks }) do
        cb.text:SetWidth(190)
        cb.text:SetJustifyH("LEFT")
    end
end
KART.UI:FlowCard(ctLookCard)
KART.UI:FlowCard(ctFadeCard, { chains = { [ctPreviewAsLabel] = { 8, ctPreviewStateHost } } })
KART.UI:FlowCard(ctTextCard)
KART.UI:FlowCard(ctDebuffCard)
KART.UI:FlowCard(ctBuffCard, { after = function(card, big)
    -- The note stands on the bottom edge, outside the rows.
    if big then card:SetHeight(card:GetHeight() + math.max(0, ctAuraChromeNote:GetStringHeight() - 12)) end
end })
ctFlyoutStacks[1] = { 12, ctLookCard, 20, ctFadeCard, 8 }
ctFlyoutStacks[2] = { 12, ctTextCard, 8 }
ctFlyoutStacks[3] = { 12, ctDebuffTitle, 10, ctDebuffCard, 18, ctBuffTitle, 10, ctBuffCard, 8 }

local function CtTaunt()
    local ct = CtStore()
    ct.taunt = ct.taunt or {}
    return ct.taunt
end
local function CtTauntChanged()
    if KART.CT and KART.CT.RefreshAskButton then KART.CT.RefreshAskButton() end
end

local function CtAlert()
    if not KART_Settings then
        return { fontSize = 48, enabled = false, hideOwn = true }
    end
    local t = CtTaunt()
    t.alert = t.alert or {}
    local a = t.alert
    if a.fontSize == nil then a.fontSize = 48 end
    if a.hideOwn == nil then a.hideOwn = true end
    return a
end
local function CtAlertChanged()
    if CT.RefreshAlertLine then CT.RefreshAlertLine() end
    if CT.RefreshAlertWatcher then CT.RefreshAlertWatcher() end
end

local ctTauntTitle = KART.CoTankPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
ctTauntTitle:SetPoint("TOPLEFT", ctRowCard, "BOTTOMLEFT", 0, -18)
KART.UI:RegisterLabel(ctTauntTitle, "LABEL_CT_TAUNT_ALERT")

local ctTauntCard = KART.UI:CreateCard(KART.CoTankPanel)
ctTauntCard:SetPoint("TOPLEFT", ctTauntTitle, "BOTTOMLEFT", 0, -10)
ctTauntCard:SetSize(500, 220)

KART.CbCtAlertEnabled = KART.UI:CreateSettingsCheckbox(ctTauntCard, {
    name = "KART_CtAlertEnabled", labelKey = "SET_CT_ALERT_ENABLED",
    store = CtAlert, key = "enabled", y = -20,
    tooltipKey = "DESC_CT_ALERT_ENABLED",
    onChanged = CtAlertChanged,
})
KART.CbCtAlertEnabled.text:SetWidth(430)
KART.CbCtAlertEnabled.text:SetJustifyH("LEFT")

KART.CbCtAlertHideOwn = KART.UI:CreateSettingsCheckbox(ctTauntCard, {
    name = "KART_CtAlertHideOwn", labelKey = "SET_CT_ALERT_HIDE_OWN",
    store = CtAlert, key = "hideOwn", y = -54,
    tooltipKey = "DESC_CT_ALERT_HIDE_OWN",
    onChanged = CtAlertChanged,
})
KART.CbCtAlertHideOwn.text:SetWidth(430)
KART.CbCtAlertHideOwn.text:SetJustifyH("LEFT")

KART.CbCtAlertSound = KART.UI:CreateSettingsCheckbox(ctTauntCard, {
    name = "KART_CtAlertSound", labelKey = "SET_CT_ALERT_SOUND",
    store = CtAlert, key = "sound", y = -88,
    -- Forever plays through Lua after the own-taunt filter. Retail registers
    -- with the engine, which cannot tell who taunted.
    tooltipKey = KART.IS_FOREVER and "DESC_CT_ALERT_SOUND_FOREVER" or "DESC_CT_ALERT_SOUND",
    onChanged = CtAlertChanged,
})
KART.CbCtAlertSound.text:SetWidth(430)
KART.CbCtAlertSound.text:SetJustifyH("LEFT")

KART.CbCtAlertTest = KART.UI:CreateSettingsCheckbox(ctTauntCard, {
    name = "KART_CtAlertTest", labelKey = "SET_CT_ALERT_TEST",
    store = CtAlert, key = "testMode", y = -122,
    tooltipKey = "DESC_CT_ALERT_TEST",
    onChanged = CtAlertChanged,
})
KART.CbCtAlertTest.text:SetWidth(430)
KART.CbCtAlertTest.text:SetJustifyH("LEFT")

KART.SldCtAlertFontSize = KART.UI:CreateSettingsSlider(ctTauntCard, {
    name = "KART_CtAlertFontSizeSlider", labelKey = "SET_CT_ALERT_FONT_SIZE",
    min = 16, max = 96, store = CtAlert, key = "fontSize", y = -164,
    onChanged = CtAlertChanged,
})

local ctAskTitle = KART.CoTankPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
ctAskTitle:SetPoint("TOPLEFT", ctTauntCard, "BOTTOMLEFT", 0, -18)
KART.UI:RegisterLabel(ctAskTitle, "LABEL_CT_TAUNT_ASK")

local ctAskCard = KART.UI:CreateCard(KART.CoTankPanel)
ctAskCard:SetPoint("TOPLEFT", ctAskTitle, "BOTTOMLEFT", 0, -10)
ctAskCard:SetSize(500, 268)

KART.CbCtTauntButton = KART.UI:CreateSettingsCheckbox(ctAskCard, {
    name = "KART_CtTauntButton", labelKey = "SET_CT_TAUNT_BUTTON",
    store = CtTaunt, key = "button", y = -32,
    tooltipKey = "DESC_CT_TAUNT_BUTTON",
    onChanged = CtTauntChanged,
})
KART.CbCtTauntButton.text:SetWidth(430)
KART.CbCtTauntButton.text:SetJustifyH("LEFT")

KART.CbCtTauntBtnLock = KART.UI:CreateSettingsCheckbox(ctAskCard, {
    name = "KART_CtTauntBtnLock", labelKey = "SET_CT_TAUNT_BTN_LOCK",
    store = CtTaunt, key = "locked", y = -54,
    tooltipKey = "DESC_CT_TAUNT_BTN_LOCK",
})
KART.CbCtTauntBtnLock.text:SetWidth(430)
KART.CbCtTauntBtnLock.text:SetJustifyH("LEFT")
KART.CbCtTauntBtnGroup = KART.UI:CreateSettingsCheckbox(ctAskCard, {
    name = "KART_CtTauntBtnGroup", labelKey = "SET_CT_TAUNT_BTN_GROUP",
    store = CtTaunt, key = "buttonOnlyInGroup", y = -76,
    onChanged = CtTauntChanged,
})
KART.CbCtTauntBtnGroup.text:SetWidth(192)
KART.CbCtTauntBtnGroup.text:SetJustifyH("LEFT")
KART.CbCtTauntBtnRaid = KART.UI:CreateSettingsCheckbox(ctAskCard, {
    name = "KART_CtTauntBtnRaid", labelKey = "SET_CT_TAUNT_BTN_RAID",
    store = CtTaunt, key = "buttonOnlyInRaid", y = -76,
    tooltipKey = "DESC_CT_TAUNT_BTN_RAID",
    onChanged = CtTauntChanged,
})
KART.CbCtTauntBtnRaid:ClearAllPoints()
KART.CbCtTauntBtnRaid:SetPoint("TOPLEFT", ctAskCard, "TOPLEFT", 260, -76)
KART.CbCtTauntBtnRaid.text:SetWidth(192)
KART.CbCtTauntBtnRaid.text:SetJustifyH("LEFT")

KART.SldCtTauntSize = KART.UI:CreateSettingsSlider(ctAskCard, {
    name = "KART_CtTauntSizeSlider", labelKey = "SET_CT_TAUNT_SIZE",
    min = 20, max = 80, store = CtTaunt, key = "size", y = -108,
    onChanged = CtTauntChanged,
})

local ctAskMsgLabel = ctAskCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
ctAskMsgLabel:SetPoint("TOPLEFT", ctAskCard, "TOPLEFT", 20, -156)
KART.UI:RegisterLabel(ctAskMsgLabel, "SET_CT_TAUNT_ASK")

KART.EbCtTauntAsk = KART.UI:CreateStyledEditBox(ctAskCard, "KART_CtTauntAsk")
KART.EbCtTauntAsk:SetSize(460, 28)
KART.EbCtTauntAsk:SetPoint("TOPLEFT", ctAskMsgLabel, "BOTTOMLEFT", 0, -6)
KART.EbCtTauntAsk:SetMaxLetters(200)
KART.EbCtTauntAsk:SetScript("OnTextChanged", function(self)
    CtTaunt().ask = self:GetText()
end)

local ctAskPlace = ctAskCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
ctAskPlace:SetPoint("TOPLEFT", KART.EbCtTauntAsk, "BOTTOMLEFT", 0, -6)
ctAskPlace:SetWidth(460)
ctAskPlace:SetJustifyH("LEFT")
KART.UI:RegisterLabel(ctAskPlace, "SET_CT_TAUNT_PLACEHOLDERS")

KART.BtnCtTauntMacro = KART.UI:LocaleButton(ctAskCard, "BTN_CT_TAUNT_MACRO", "DESC_CT_TAUNT_MACRO")
KART.BtnCtTauntMacro:SetPoint("TOPLEFT", ctAskCard, "TOPLEFT", 20, -228)
KART.BtnCtTauntMacro:SetSize(280, 24)
KART.BtnCtTauntMacro:SetScript("OnClick", function()
    if not KART.CT or not KART.CT.CreateAskMacro then return end
    local result = KART.CT.CreateAskMacro()
    if result == "combat" and UIErrorsFrame then
        UIErrorsFrame:AddMessage(L.ERR_CT_TAUNT_MACRO_COMBAT, 1, 0.1, 0.1, 1, 3)
    end
end)

local function CtSwapLine()
    if not KART_Settings then
        return { color = { r = 1, g = 0.82, b = 0 }, sound = "off", outline = true, enabled = true }
    end
    local t = CtTaunt()
    t.swapLine = t.swapLine or {}
    local s = t.swapLine
    s.color = s.color or { r = 1, g = 0.82, b = 0 }
    if s.enabled == nil then s.enabled = true end
    if s.outline == nil then s.outline = true end
    if s.sound == nil then s.sound = "off" end
    if s.duration == nil then s.duration = 3 end
    if s.fontSize == nil then s.fontSize = 24 end
    return s
end
local function CtSwapLineChanged()
    if KART.CtSwapColorPreview then
        local c = CtSwapLine().color
        KART.CtSwapColorPreview:SetColorTexture(c.r or 1, c.g or 0.82, c.b or 0, 1)
    end
    if CT.StyleSwapLine then CT.StyleSwapLine() end
    if CT.RefreshSwapLine then CT.RefreshSwapLine() end
end

local ctSwapTitle = KART.CoTankPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
ctSwapTitle:SetPoint("TOPLEFT", ctAskCard, "BOTTOMLEFT", 0, -18)
KART.UI:RegisterLabel(ctSwapTitle, "LABEL_CT_TAUNT_SWAP")

local ctSwapCard = KART.UI:CreateCard(KART.CoTankPanel)
ctSwapCard:SetPoint("TOPLEFT", ctSwapTitle, "BOTTOMLEFT", 0, -10)
ctSwapCard:SetSize(500, 310)

KART.CbCtSwapEnabled = KART.UI:CreateSettingsCheckbox(ctSwapCard, {
    name = "KART_CtSwapEnabled", labelKey = "SET_CT_SWAP_ENABLED",
    store = CtSwapLine, key = "enabled", y = -20,
    tooltipKey = "DESC_CT_SWAP_ENABLED",
    onChanged = CtSwapLineChanged,
})
KART.CbCtSwapEnabled.text:SetWidth(430)
KART.CbCtSwapEnabled.text:SetJustifyH("LEFT")

KART.CbCtSwapTest = KART.UI:CreateSettingsCheckbox(ctSwapCard, {
    name = "KART_CtSwapTest", labelKey = "SET_CT_SWAP_TEST",
    store = CtSwapLine, key = "testMode", y = -54,
    tooltipKey = "DESC_CT_SWAP_TEST",
    onChanged = CtSwapLineChanged,
})
KART.CbCtSwapTest.text:SetWidth(430)
KART.CbCtSwapTest.text:SetJustifyH("LEFT")

KART.SldCtSwapDuration = KART.UI:CreateSettingsSlider(ctSwapCard, {
    name = "KART_CtSwapDurationSlider", labelKey = "SET_CT_SWAP_DURATION",
    min = 1, max = 10, store = CtSwapLine, key = "duration", y = -88,
    onChanged = CtSwapLineChanged,
})
KART.SldCtSwapFontSize = KART.UI:CreateSettingsSlider(ctSwapCard, {
    name = "KART_CtSwapFontSizeSlider", labelKey = "SET_CT_SWAP_FONT_SIZE",
    min = 12, max = 48, store = CtSwapLine, key = "fontSize", y = -128,
    onChanged = CtSwapLineChanged,
})

KART.BtnCtSwapFont = KART.UI:CreateModernButton(ctSwapCard, L.BTN_SELECT_FONT)
KART.BtnCtSwapFont:SetPoint("TOPLEFT", ctSwapCard, "TOPLEFT", 20, -174)
KART.BtnCtSwapFont:SetSize(220, 22)
KART.BtnCtSwapFont:SetScript("OnClick", function(self)
    MenuUtil.CreateContextMenu(self, function(owner, rootDescription)
        rootDescription:CreateTitle(L.SET_CT_SWAP_FONT)
        if LSM then
            local fonts = LSM:List("font")
            for _, name in ipairs(fonts) do
                rootDescription:CreateButton(name, function()
                    CtSwapLine().fontName = name
                    self.text:SetText(L.BTN_FONT_PREFIX .. name)
                    CtSwapLineChanged()
                end)
            end
        else
            rootDescription:CreateButton("Friz Quadrata", function()
                CtSwapLine().fontName = "Friz Quadrata"
                self.text:SetText(L.BTN_FONT_PREFIX .. "Friz Quadrata")
                CtSwapLineChanged()
            end)
        end
    end)
end)

KART.BtnCtSwapColor = KART.UI:LocaleButton(ctSwapCard, "SET_CT_SWAP_COLOR")
KART.BtnCtSwapColor:SetPoint("TOPLEFT", ctSwapCard, "TOPLEFT", 260, -174)
KART.BtnCtSwapColor:SetSize(180, 22)
KART.BtnCtSwapColor:SetScript("OnClick", function()
    CtPickColor(CtSwapLine().color, CtSwapLineChanged)
end)
KART.CtSwapColorPreview = ctSwapCard:CreateTexture(nil, "OVERLAY")
KART.CtSwapColorPreview:SetSize(22, 22)
KART.CtSwapColorPreview:SetPoint("LEFT", KART.BtnCtSwapColor, "RIGHT", 8, 0)
local function RefreshCtSwapColorPreview()
    local c = CtSwapLine().color
    KART.CtSwapColorPreview:SetColorTexture(c.r or 1, c.g or 0.82, c.b or 0, 1)
end
RefreshCtSwapColorPreview()

KART.CbCtSwapOutline = KART.UI:CreateSettingsCheckbox(ctSwapCard, {
    name = "KART_CtSwapOutline", labelKey = "SET_CT_SWAP_OUTLINE",
    store = CtSwapLine, key = "outline", y = -206,
    onChanged = CtSwapLineChanged,
})
KART.CbCtSwapOutline.text:SetWidth(430)
KART.CbCtSwapOutline.text:SetJustifyH("LEFT")

local swapSoundLabel = ctSwapCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
swapSoundLabel:SetPoint("TOPLEFT", ctSwapCard, "TOPLEFT", 20, -238)
KART.UI:RegisterLabel(swapSoundLabel, "SET_CT_SWAP_SOUND")

local swapSoundHost = CreateFrame("Frame", nil, ctSwapCard)
swapSoundHost:SetPoint("TOPLEFT", ctSwapCard, "TOPLEFT", 20, -256)
swapSoundHost:SetSize(460, 22)

local function CreateSwapSoundChip(labelKey, key, tooltipKey)
    local btn = KART.UI:CreateToggleChip(ctSwapCard, KART.UI:LocaleString(labelKey) or "")
    KART.UI:BindLocale(btn, labelKey, tooltipKey)
    btn:SetHeight(22)
    function btn:Refresh()
        if not KART_Settings then
            self:PaintChip(key == "off")
            return
        end
        self:PaintChip((CtSwapLine().sound or "off") == key)
    end
    btn:SetScript("OnClick", function()
        if not KART_Settings then return end
        CtSwapLine().sound = key
        if KART.RefreshSwapSoundChips then KART.RefreshSwapSoundChips() end
    end)
    btn:Refresh()
    return btn
end

KART.CbCtSwapSoundOff = CreateSwapSoundChip("SET_CT_SWAP_SOUND_OFF", "off")
KART.CbCtSwapSoundWarning = CreateSwapSoundChip("SET_CT_SWAP_SOUND_WARNING", "warning")
KART.CbCtSwapSoundReady = CreateSwapSoundChip("SET_CT_SWAP_SOUND_READY", "ready")
KART.CbCtSwapSoundSpeech = CreateSwapSoundChip("SET_CT_SWAP_SOUND_SPEECH", "speech", "DESC_CT_SWAP_SOUND_SPEECH")
KART.SwapSoundChips = {
    KART.CbCtSwapSoundOff, KART.CbCtSwapSoundWarning, KART.CbCtSwapSoundReady,
    KART.CbCtSwapSoundSpeech,
}
function KART.RefreshSwapSoundChips()
    for _, chip in ipairs(KART.SwapSoundChips) do chip:Refresh() end
end
function KART.LayoutSwapSoundChips()
    local n = #KART.SwapSoundChips
    local gap, maxW, h = 4, 460, 22
    local w = math.floor((maxW - gap * (n - 1)) / n)
    local font = KART.UI.lastFont or "Fonts\\FRIZQT__.TTF"
    for i, chip in ipairs(KART.SwapSoundChips) do
        chip:SetSize(w, h)
        chip.text:SetFont(font, 9, "")
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", swapSoundHost, "TOPLEFT", (i - 1) * (w + gap), 0)
    end
end
KART.LayoutSwapSoundChips()

local function CtAggro()
    if not KART_Settings then
        return { enabled = false, fontSize = 32 }
    end
    local ct = CtStore()
    ct.aggro = ct.aggro or {}
    local aggro = ct.aggro
    if aggro.enabled == nil then aggro.enabled = false end
    if aggro.fontSize == nil then aggro.fontSize = 32 end
    return aggro
end
local function CtAggroChanged()
    if CT.RefreshAggro then CT.RefreshAggro() end
end

local ctAggroTitle = KART.CoTankPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
ctAggroTitle:SetPoint("TOPLEFT", ctSwapCard, "BOTTOMLEFT", 0, -18)
KART.UI:RegisterLabel(ctAggroTitle, "LABEL_CT_AGGRO")

local ctAggroCard = KART.UI:CreateCard(KART.CoTankPanel)
ctAggroCard:SetPoint("TOPLEFT", ctAggroTitle, "BOTTOMLEFT", 0, -10)
ctAggroCard:SetSize(500, 120)

KART.CbCtAggroEnabled = KART.UI:CreateSettingsCheckbox(ctAggroCard, {
    name = "KART_CtAggroEnabled", labelKey = "SET_CT_AGGRO_ENABLED",
    store = CtAggro, key = "enabled", y = -20,
    tooltipKey = "DESC_CT_AGGRO_ENABLED",
    onChanged = CtAggroChanged,
})
KART.CbCtAggroEnabled.text:SetWidth(430)
KART.CbCtAggroEnabled.text:SetJustifyH("LEFT")

KART.SldCtAggroSize = KART.UI:CreateSettingsSlider(ctAggroCard, {
    name = "KART_CtAggroSizeSlider", labelKey = "SET_CT_AGGRO_SIZE",
    tooltipKey = "DESC_CT_AGGRO_SIZE",
    min = 16, max = 64, store = CtAggro, key = "fontSize", y = -64,
    onChanged = CtAggroChanged,
})

KART.UI:FlowCard(ctModCard)
KART.UI:FlowCard(ctRowCard)
KART.UI:FlowCard(ctTauntCard)
KART.UI:FlowCard(ctAskCard, { chains = {
    [ctAskMsgLabel] = { 6, KART.EbCtTauntAsk, 6, ctAskPlace },
} })
KART.UI:FlowCard(ctSwapCard)
KART.UI:FlowCard(ctAggroCard)
KART.TabStacks[6] = {
    12, ctPreviewCard, 20, ctModCard, 20, ctRowCard, 18, ctTauntTitle, 10, ctTauntCard,
    18, ctAskTitle, 10, ctAskCard, 18, ctSwapTitle, 10, ctSwapCard, 18, ctAggroTitle, 10, ctAggroCard, 24,
}

KART.UI:RegisterLocaleRefresher(function()
    L = KART.L
    if KART.CtAuraEngineNote then KART.CtAuraEngineNote:SetText(KART.CT.AuraEngineNoteText()) end
    if KART.CbCtHealAbsorb and KART.CbCtHealAbsorb.text.SetWidth then
        KART.CbCtHealAbsorb.text:SetWidth(430)
    end
    RefreshCtHealthColorBtn()
    RefreshCtHealthTextBtn()
    RefreshCtFillBtn()
    RefreshCtTextureBtn()
    if KART.BtnCtGradientFrom and KART.UI.FitButtonToLabel then KART.UI:FitButtonToLabel(KART.BtnCtGradientFrom) end
    if KART.BtnCtGradientTo and KART.UI.FitButtonToLabel then KART.UI:FitButtonToLabel(KART.BtnCtGradientTo) end
    if CT.RefreshGradientSwatches then CT.RefreshGradientSwatches() end
    if KART.LayoutCtPreviewStateChips then KART.LayoutCtPreviewStateChips() end
    local function refreshTextBlock(w)
        if not w then return end
        if w.refreshOutline then w.refreshOutline() end
        if w.refreshAnchor then w.refreshAnchor() end
    end
    refreshTextBlock(KART.CtNameTextWidgets)
    refreshTextBlock(KART.CtHealthTextWidgets)
    RefreshCtDebuffAnchorBtn()
    RefreshCtDebuffGrowthBtn()
    RefreshCtBuffAnchorBtn()
    RefreshCtBuffGrowthBtn()
    if KART.LayoutSwapSoundChips then KART.LayoutSwapSoundChips() end
    if KART.BtnCtSwapFont and KART.BtnCtSwapFont.text then
        local name = (KART_Settings and KART_Settings.ct and KART_Settings.ct.taunt
            and KART_Settings.ct.taunt.swapLine and KART_Settings.ct.taunt.swapLine.fontName)
            or (KART_Settings and KART_Settings.fontName) or "Friz Quadrata"
        KART.BtnCtSwapFont.text:SetText(L.BTN_FONT_PREFIX .. name)
    end
    if CT.RefreshAskButton then CT.RefreshAskButton() end
    if CT.RefreshAggro then CT.RefreshAggro() end
end)

function CT.SyncRootWidgets()
    local settingsMap = {}
    if KART.CbCtModuleEnabled then settingsMap[KART.CbCtModuleEnabled] = "ctModuleEnabled" end
    KART.ApplySettingsMap(settingsMap)
end

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
if KART.RegisterModule then
    KART.RegisterModule("cotank", {
        SyncWidgets = CT.SyncWidgets,
        OnRosterUpdate = CT.Refresh,
        OnEnteringWorld = CT.Refresh,
        OnRegenEnabled = CT.OnRegenEnabled,
        OnStyleUpdate = function()
            -- The flyout is parented to UIParent, not the main window, so it does not inherit
            -- that scale. Deferred while the scale slider is dragged; OnMouseUp re-runs UpdateStyles.
            if not (KART.SldUiScale and KART.SldUiScale.isDragging) then
                if KART.CtFlyout then
                    KART.CtFlyout:SetScale((KART_Settings.uiScale or 100) / 100)
                end
            end
            UpdateCtFlyoutScrollRange(ctFlyoutTab)
            -- Take-it width is measured in the live font; ApplyStyle restyles the label but does not
            -- re-fit the button.
            if KART.CT and KART.CT.RefreshAskButton then KART.CT.RefreshAskButton() end
            if KART.CT and KART.CT.RefreshAggro then KART.CT.RefreshAggro() end
            if KART.CtPreviewStateChips then
                for _, chip in ipairs(KART.CtPreviewStateChips) do chip:Refresh() end
                if KART.LayoutCtPreviewStateChips then KART.LayoutCtPreviewStateChips() end
            end
            if KART.SwapSoundChips then
                for _, chip in ipairs(KART.SwapSoundChips) do chip:Refresh() end
                if KART.LayoutSwapSoundChips then KART.LayoutSwapSoundChips() end
            end
        end,
    })
end
