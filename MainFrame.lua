local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")
local KAUI = LibStub("KAUI-1.0")
local L = KART.L

-- Frame, sidebar, navigation, scroll, close button, and search.
-- The settings cards live in SettingsUI.lua, which loads next and builds them at
-- file load, whether or not a tab is open. KART.SyncMainFrameWidgets lives there too.

-- White-on-transparent PNGs under Media/; tab glyphs tint with the label, brand marks do not.
local function Media(file)
    return "Interface\\AddOns\\" .. addonName .. "\\media\\" .. file
end

local function AttachButtonGlyph(btn, file)
    if not btn then return end
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(12, 12)
    icon:SetTexture(Media(file))
    icon:SetPoint("LEFT", btn, "LEFT", 8, 0)
    btn.glyph = icon
    if btn.text then
        btn.text:ClearAllPoints()
        btn.text:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        btn.text:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
        if btn.text.SetJustifyH then btn.text:SetJustifyH("LEFT") end
    end
end

-- 1. Tab-Wechsel Logik (wird in KART Tabelle gespeichert)
function KART.ShowTab(tabIndex)
    -- Index 5 is the Loot tab. Numeric loops so a missing entry does not
    -- stop ipairs early and hide a later tab.
    local panels = {
        [1] = KART.PromotePanel,
        [2] = KART.RaidleadPanel,
        [3] = KART.BuffCheckPanel,
        [4] = KART.SettingsPanel,
        [5] = KART.LootPanel,
        [6] = KART.CoTankPanel,
        [7] = KART.NotesPanel,
    }
    for i = 1, 7 do
        local panel = panels[i]
        if panel then panel:SetShown(i == tabIndex) end
    end

    local buttons = {
        [1] = KART.BtnPromote,
        [2] = KART.BtnRaidlead,
        [3] = KART.BtnBuffCheck,
        [4] = KART.BtnSettings,
        [5] = KART.BtnLoot,
        [6] = KART.BtnCoTank,
        [7] = KART.BtnNotes,
    }
    for i = 1, 7 do
        local btn = buttons[i]
        if btn then btn:SetActive(i == tabIndex) end
    end

    -- Fixed header-zone title of the active tab (created via KART.CreateTabTitle).
    for i, t in pairs(KART.TabTitles or {}) do
        t:SetShown(i == tabIndex)
    end

    -- Scroll range depends on the active tab's content height (KART.UpdateScrollRange is
    -- defined further down in this file, after the scroll frame exists).
    KART.CurrentTab = tabIndex
    if KART.UpdateScrollRange then KART.UpdateScrollRange() end
    if tabIndex == 1 then
        if KART.RequestGuildRoster then KART.RequestGuildRoster() end
        if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end
    end
    if tabIndex == 7 and KART.NT then
        if KART.NT.RefreshBossList then KART.NT.RefreshBossList() end
        if KART.NT.RefreshStatus then KART.NT.RefreshStatus() end
    end
    if KART.CT and KART.CT.OnSettingsTab then
        local open = tabIndex == 6 and KART.MainFrame and KART.MainFrame:IsShown()
        KART.CT.OnSettingsTab(open and true or false)
    end
end

-- 2. Main window (PNG artwork, EllesmereUI-style)
-- All geometry derives from the measured layout of kart-bg-dark.png:
-- image 1500x1154, opaque art box x 105-1396 / y 104-1050 (1292x947),
-- sidebar divider at art x 323, close-X center at art (1248, 39) -- live glyph,
-- the baked artwork X was painted out of kart-bg-dark.png.
-- Art width is fixed at 800 (scale factor 800/1292); the window is not
-- freely resizable because the baked artwork would distort and the
-- invisible hit areas (close X, sidebar) would drift off their graphics.
-- Users scale the whole window via the Settings "Window Scale" slider.
local mainFrame = CreateFrame("Frame", "KART_MainFrame", UIParent)
mainFrame:SetSize(929, 715) -- full PNG footprint incl. transparent shadow margin
mainFrame:SetPoint("CENTER", UIParent, "CENTER")
mainFrame:SetMovable(true)
-- Clamped, like every Blizzard frame. Without it the window can be dragged past the edge of the
-- game window -- reported from a live test in windowed mode on two monitors, where the desktop
-- beyond the edge is real screen and nothing stops the drag. The drag is started from clickArea
-- further down, but the clamp belongs to the frame that actually MOVES.
mainFrame:SetClampedToScreen(true)

mainFrame.bg = mainFrame:CreateTexture(nil, "BACKGROUND")
mainFrame.bg:SetTexture("Interface\\AddOns\\KeineAhnungRaidTools\\media\\backgrounds\\kart-bg-dark.png")
mainFrame.bg:SetAllPoints()

KART.UI:RegisterStrataFrame(mainFrame)
mainFrame:Hide()
KART.UI:AddShowFade(mainFrame)

-- Allows closing the whole KART window with the ESC key
KART.RegisterEscapeFrame(mainFrame)
KART.MainFrame = mainFrame
mainFrame:HookScript("OnHide", function()
    if KART.CT and KART.CT.OnSettingsTab then KART.CT.OnSettingsTab(false) end
end)
mainFrame:HookScript("OnShow", function()
    if KART.CT and KART.CT.OnSettingsTab then
        KART.CT.OnSettingsTab(KART.CurrentTab == 6)
    end
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
end)

-- clickArea covers the opaque artwork region (shadow margin excluded).
-- Every interactive child anchors to it; it also blocks clicks from
-- falling through the window and handles whole-surface dragging (the
-- old header bar is baked into the PNG now).
local clickArea = CreateFrame("Frame", nil, mainFrame)
clickArea:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 65, -64)
clickArea:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -64, 64)
clickArea:EnableMouse(true)
clickArea:RegisterForDrag("LeftButton")
clickArea:SetScript("OnDragStart", function(self)
    mainFrame:StartMoving()
    KART.UI:WatchDrag(self, nil, mainFrame)
end)
clickArea:SetScript("OnDragStop", function(self)
    KART.UI:EndDragWatch(self)
    mainFrame:StopMovingOrSizing()
end)
mainFrame.clickArea = clickArea

-- Version string, bottom-left of the baked sidebar. Core.lua overwrites
-- the text once KART.Version is known (ADDON_LOADED). Kept off the label
-- registry so content font size cannot blow it up next to the store links.
mainFrame.versionText = clickArea:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
mainFrame.versionText:SetPoint("BOTTOMLEFT", clickArea, "BOTTOMLEFT", 18, 12)
mainFrame.versionText:SetTextColor(0.45, 0.45, 0.45)
function KART.RefreshVersionText()
    local v = KART.Version or ""
    local by = (KART.L and KART.L.FOOTER_BY) or "by Kandera"
    mainFrame.versionText:SetText("v" .. v .. "  ·  " .. by)
    local font = KART.UI.lastFont or "Fonts\\FRIZQT__.TTF"
    mainFrame.versionText:SetFont(font, 10, "")
    if KART.PaintCloseButton then KART.PaintCloseButton() end
end
KART.RefreshVersionText()

-- Footer links sit above the version string; WoW cannot open a browser, so click
-- shows the URL in a box the player can copy with Ctrl+C. Kept off the label
-- registry so they follow the version line (10px), not the content-font slider.
KART.FooterLinks = {}
local FOOTER_LINK_FONT = 10
function KART.RefreshFooterLinks()
    local font = KART.UI.lastFont or "Fonts\\FRIZQT__.TTF"
    for _, btn in ipairs(KART.FooterLinks) do
        btn.text:SetFont(font, FOOTER_LINK_FONT, "")
        btn:SetWidth((btn.text:GetStringWidth() or 36) + 10)
    end
end
do
    local linkDefs = {
        { localeKey = "LINK_CURSEFORGE", url = "https://www.curseforge.com/wow/addons/keine-ahnung-raid-tools", color = { 0.95, 0.45, 0.22 }, icon = Media("logo-curseforge.png") },
        { localeKey = "LINK_WAGO", url = "https://addons.wago.io/addons/qn53zokb", color = { 0.85, 0.70, 0.25 }, icon = Media("logo-wago.png") },
        { localeKey = "LINK_GITHUB", url = "https://github.com/Kandera/KeineAhnungRaidTools", color = { 0.72, 0.78, 0.86 }, icon = Media("logo-github.png") },
    }
    local prev
    for i, def in ipairs(linkDefs) do
        local btn = CreateFrame("Button", nil, clickArea)
        btn:SetHeight(14)
        btn.url = def.url
        btn.brand = def.color
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetSize(8, 8)
        btn.icon:SetTexture(def.icon)
        -- Icon and text both anchor to the button, not each other's string height,
        -- so GitHub (no descenders) does not sit above CurseForge/Wago.
        btn.icon:SetPoint("LEFT", btn, "LEFT", 0, 0)
        btn.text = btn:CreateFontString(nil, "OVERLAY")
        -- SetFont before SetText: a FontString with no inherit object raises
        -- "Font not set" and aborts the rest of this file (blank main window).
        btn.text:SetFont(KART.UI.lastFont or "Fonts\\FRIZQT__.TTF", FOOTER_LINK_FONT, "")
        btn.text:SetPoint("LEFT", btn, "LEFT", 10, 0)
        btn.text:SetText(L[def.localeKey])
        btn.text:SetTextColor(def.color[1], def.color[2], def.color[3])
        btn:SetScript("OnClick", function(self) KART.CopyLink(self.url) end)
        btn:SetScript("OnEnter", function(self) self.text:SetTextColor(1, 1, 1) end)
        btn:SetScript("OnLeave", function(self)
            self.text:SetTextColor(self.brand[1], self.brand[2], self.brand[3])
        end)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 6, 0)
        else
            btn:SetPoint("BOTTOMLEFT", clickArea, "BOTTOMLEFT", 12, 28)
        end
        prev = btn
        KART.FooterLinks[i] = btn
    end
    KART.RefreshFooterLinks()
end

-- Per-tab header titles live OUTSIDE the scroll frame, fixed in the artwork's header zone
-- (between the window top and the baked divider line at ~-48 from clickArea top). The scroll
-- viewport starts below that line, so scrolled content can never slide up over the header.
-- KART.ShowTab toggles which title is visible.
KART.TabTitles = {}
function KART.CreateTabTitle(tabIndex, labelKey)
    local fs = clickArea:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", clickArea, "TOPLEFT", 228, -22)
    fs:Hide() -- ShowTab reveals the active tab's title
    KART.UI:RegisterLabel(fs, labelKey)
    KART.TabTitles[tabIndex] = fs
    return fs
end

-- 3. Sidebar menu and tabs
-- Tabs start below the baked logo/title/underline zone of the artwork.
KART.SidebarModulesHeader = clickArea:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.SidebarModulesHeader:SetPoint("TOPLEFT", clickArea, "TOPLEFT", 14, -76)
KART.SidebarModulesHeader:SetText(L.LABEL_MODULES)
KART.UI:RegisterLabel(KART.SidebarModulesHeader)

KART.BtnPromote = KART.UI:CreateTabButton(clickArea, L.TAB_PROMOTE, { moduleChip = true, icon = Media("tab-automation.png") })
KART.BtnPromote:SetPoint("TOPLEFT", KART.SidebarModulesHeader, "BOTTOMLEFT", -2, -4)
KART.BtnPromote:SetScript("OnClick", function() KART.ShowTab(1) end)

KART.BtnRaidlead = KART.UI:CreateTabButton(clickArea, L.TAB_RAIDLEAD, { moduleChip = true, icon = Media("tab-raidlead.png") })
KART.BtnRaidlead:SetPoint("TOPLEFT", KART.BtnPromote, "BOTTOMLEFT", 0, -5)
KART.BtnRaidlead:SetScript("OnClick", function() KART.ShowTab(2) end)

KART.BtnBuffCheck = KART.UI:CreateTabButton(clickArea, L.TAB_BUFFCHECK, { moduleChip = true, icon = Media("tab-buffcheck.png") })
KART.BtnBuffCheck:SetPoint("TOPLEFT", KART.BtnRaidlead, "BOTTOMLEFT", 0, -5)
KART.BtnBuffCheck:SetScript("OnClick", function() KART.ShowTab(3) end)

-- The Settings tab must always be the last entry in the sidebar. When adding a new tab
-- button, anchor it above this one (i.e. insert it between the previous last tab and
-- Settings, and re-anchor Settings to the new button).
KART.BtnCoTank = KART.UI:CreateTabButton(clickArea, L.TAB_COTANK, { moduleChip = true, icon = Media("tab-cotank.png") })
KART.BtnCoTank:SetPoint("TOPLEFT", KART.BtnBuffCheck, "BOTTOMLEFT", 0, -5)
KART.BtnCoTank:SetScript("OnClick", function() KART.ShowTab(6) end)

KART.BtnNotes = KART.UI:CreateTabButton(clickArea, L.TAB_NOTES, { moduleChip = true, icon = Media("tab-wowutils.png") })
KART.BtnNotes:SetPoint("TOPLEFT", KART.BtnCoTank, "BOTTOMLEFT", 0, -5)
KART.BtnNotes:SetScript("OnClick", function() KART.ShowTab(7) end)

-- Directly under Notes, above the System header. Settings stays the last entry.
-- Forever has no loot card (RCCompanion returns), so it keeps the old sidebar.
if not KART.IS_FOREVER then
    KART.BtnLoot = KART.UI:CreateTabButton(clickArea, L.TAB_LOOT, {
        moduleChip = true, icon = Media("tab-loot.png"),
    })
    KART.BtnLoot:SetPoint("TOPLEFT", KART.BtnNotes, "BOTTOMLEFT", 0, -5)
    KART.BtnLoot:SetScript("OnClick", function() KART.ShowTab(5) end)
end

KART.SidebarSystemHeader = clickArea:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
KART.SidebarSystemHeader:SetPoint("TOPLEFT", KART.BtnLoot or KART.BtnNotes, "BOTTOMLEFT", 2, -10)
KART.SidebarSystemHeader:SetText(L.LABEL_SYSTEM)
KART.UI:RegisterLabel(KART.SidebarSystemHeader)

KART.BtnSettings = KART.UI:CreateTabButton(clickArea, L.TAB_SETTINGS, { icon = Media("tab-settings.png") })
KART.BtnSettings:SetPoint("TOPLEFT", KART.SidebarSystemHeader, "BOTTOMLEFT", -2, -4)
KART.BtnSettings:SetScript("OnClick", function() KART.ShowTab(4) end)

-- Edit Mode and Changelog sit above the footer links, not in the tab list.
KART.BtnChangelog = KART.UI:CreateModernButton(clickArea, L.BTN_CHANGELOG, L.DESC_CHANGELOG)
KART.BtnChangelog:SetSize(176, 22)
KART.BtnChangelog:SetPoint("BOTTOMLEFT", clickArea, "BOTTOMLEFT", 12, 46)
AttachButtonGlyph(KART.BtnChangelog, "tab-changelog.png")
KART.BtnChangelog:SetScript("OnClick", function() KART.ShowChangelogPopup() end)

KART.BtnEditMode = KART.UI:CreateModernButton(clickArea, L.BTN_EDIT_MODE_OFF, L.DESC_EDIT_MODE)
KART.BtnEditMode:SetSize(176, 22)
KART.BtnEditMode:SetPoint("BOTTOMLEFT", KART.BtnChangelog, "TOPLEFT", 0, 5)
AttachButtonGlyph(KART.BtnEditMode, "tab-editmode.png")
KART.BtnEditMode:SetScript("OnClick", function()
    KART.SetEditModeActive(not KART.IsEditModeActive())
end)
function KART.RefreshEditModeToggle()
    if not KART.BtnEditMode then return end
    local on = KART.IsEditModeActive()
    KART.BtnEditMode.text:SetText(on and L.BTN_EDIT_MODE_ON or L.BTN_EDIT_MODE_OFF)
    if on then
        local r, g, b = KART.UI:AccentColor()
        KART.BtnEditMode:SetBackdropColor(r, g, b, 0.7)
        KART.BtnEditMode:SetBackdropBorderColor(r, g, b, 1)
    else
        KART.BtnEditMode:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
        KART.BtnEditMode:SetBackdropBorderColor(0, 0, 0, 1)
    end
end

KART.ModuleChipKeys = {
    [KART.BtnPromote] = "autoModuleEnabled",
    [KART.BtnRaidlead] = "showRaidleadBar",
    [KART.BtnBuffCheck] = "bcModuleEnabled",
    [KART.BtnCoTank] = "ctModuleEnabled",
    [KART.BtnNotes] = "ntModuleEnabled",
}
-- The loot chip is not in ModuleChipKeys. That map paints ON/OFF.
-- GameTooltip:SetOwner is GameTooltip.lua:171. SetText is GameTooltip.lua:190.
-- The sixth argument wraps. The chip itself is a font string, so the tip
-- sits on the loot tab, which is the row the player hovers.
local function ShowLootChipTip(self)
    if not self.tooltipText or not GameTooltip or not GameTooltip.SetOwner then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if GameTooltip.SetText then
        GameTooltip:SetText(self.tooltipText, 1, 1, 1, nil, true)
    end
    if GameTooltip.Show then GameTooltip:Show() end
end

local function InstallLootChipTip(btn)
    if btn._kartChipTip then return end
    btn._kartChipTip = true
    local enter = btn:GetScript("OnEnter")
    local leave = btn:GetScript("OnLeave")
    btn:SetScript("OnEnter", function(self)
        if enter then enter(self) end
        ShowLootChipTip(self)
    end)
    btn:SetScript("OnLeave", function(self)
        if leave then leave(self) end
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
end

function KART.RefreshLootChip()
    local btn = KART.BtnLoot
    if not btn or not btn.SetChipText then return end
    local L = KART.L or {}
    local councilOn = KART_Settings and KART_Settings.kartCouncilActive == true
    if councilOn then
        btn:SetChipText(L.LC_CHIP_KART or "KART", true)
    else
        local rc = KART.RC
        if rc and rc.IsRCLoaded and rc.IsRCLoaded() then
            btn:SetChipText(L.LC_CHIP_RC or "RC", true)
        else
            btn:SetChipText(L.LC_CHIP_OFF or "OFF", false)
        end
    end
    local tip
    local rc = KART.RC
    if rc and rc.PreparedChipTip then tip = rc.PreparedChipTip() end
    btn.tooltipText = tip
    InstallLootChipTip(btn)
end
function KART.RefreshModuleChips()
    local s = KART_Settings
    if not s or not KART.ModuleChipKeys then return end
    for btn, key in pairs(KART.ModuleChipKeys) do
        if btn.SetModuleChipOn then btn:SetModuleChipOn(s[key] == true) end
    end
    if KART.RefreshLootChip then KART.RefreshLootChip() end
end
if KART.RefreshLootChip then KART.RefreshLootChip() end

-- 4. Content area (ScrollFrame), right of the baked sidebar divider (200px).
-- Tonight strip sits just below the artwork's baked divider (~-48). The viewport starts
-- under that strip so scrolled content cannot cover the three glance fields.
local statusStrip = CreateFrame("Frame", nil, clickArea)
statusStrip:SetPoint("TOPLEFT", clickArea, "TOPLEFT", 228, -52)
statusStrip:SetPoint("TOPRIGHT", clickArea, "TOPRIGHT", -30, -52)
statusStrip:SetHeight(36)
KART.StatusStrip = statusStrip

local function MakeStatusCell(parent, x)
    local cell = CreateFrame("Frame", nil, parent)
    cell:SetSize(170, 36)
    cell:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
    cell.value = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cell.value:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, -2)
    cell.value:SetJustifyH("LEFT")
    cell.label = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    cell.label:SetPoint("TOPLEFT", cell.value, "BOTTOMLEFT", 0, -2)
    cell.label:SetJustifyH("LEFT")
    KART.UI:RegisterLabel(cell.label)
    return cell
end

statusStrip.raid = MakeStatusCell(statusStrip, 0)
statusStrip.flask = MakeStatusCell(statusStrip, 180)
statusStrip.rc = MakeStatusCell(statusStrip, 360)
statusStrip.raidValue = statusStrip.raid.value
statusStrip.flaskValue = statusStrip.flask.value
statusStrip.rcValue = statusStrip.rc.value
if KART.IS_FOREVER then statusStrip.rc:Hide() end

function KART.RefreshStatusStrip()
    local strip = KART.StatusStrip
    if not strip then return end
    local L = KART.L
    local present, total = 0, 0
    if KART.WU and KART.WU.GroupPresenceForBoss then
        local idx = KART.WU.ActiveBossIndex and KART.WU.ActiveBossIndex()
        if idx then present, total = KART.WU.GroupPresenceForBoss(idx) end
    end
    strip.raid.label:SetText(L.STATUS_RAID or "in the raid")
    if total == 0 then
        strip.raidValue:SetText("—")
        strip.raidValue:SetTextColor(0.55, 0.55, 0.55)
    else
        strip.raidValue:SetText(present .. "/" .. total)
        if present < total then
            strip.raidValue:SetTextColor(unpack(KART.WARNING))
        else
            strip.raidValue:SetTextColor(unpack(KART.SUCCESS))
        end
    end
    local missing = (KART.CountMissingFlaskFood and KART.CountMissingFlaskFood()) or 0
    strip.flask.label:SetText(L.STATUS_FLASK_FOOD or "without flask/food")
    strip.flaskValue:SetText(IsInGroup() and tostring(missing) or "—")
    if not IsInGroup() then
        strip.flaskValue:SetTextColor(0.55, 0.55, 0.55) -- only a group is counted
    elseif missing > 0 then
        strip.flaskValue:SetTextColor(unpack(KART.DANGER))
    else
        strip.flaskValue:SetTextColor(unpack(KART.SUCCESS))
    end
    local rcOn = KART.RC and KART.RC.IsRCLoaded and KART.RC.IsRCLoaded()
    strip.rc.label:SetText(L.STATUS_RC or "RC loaded")
        strip.rcValue:SetText(rcOn and (L.STATUS_RC_ON or "ON") or (L.STATUS_RC_OFF or "OFF"))
    if rcOn then
        strip.rcValue:SetTextColor(unpack(KART.SUCCESS))
    else
        strip.rcValue:SetTextColor(unpack(KART.WARNING))
    end
end

function KART.RefreshStatusStripThrottled()
    if KART._statusStripPending then return end
    KART._statusStripPending = true
    C_Timer.After(0.25, function()
        KART._statusStripPending = false
        if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
    end)
end

local scrollFrame = CreateFrame("ScrollFrame", "KART_ContentScrollFrame", clickArea, "UIPanelScrollFrameTemplate")
scrollFrame:SetPoint("TOPLEFT", clickArea, "TOPLEFT", 208, -92)
scrollFrame:SetPoint("BOTTOMRIGHT", clickArea, "BOTTOMRIGHT", -30, 24)

local scrollChild = CreateFrame("Frame", nil, scrollFrame)
-- Height has headroom for the tallest settings and co-tank panels at the default font.
-- Wrapped label text can grow with the user's font size. The 750 was not remeasured when the
-- loot-council box left; do not shrink it without measuring the live panels. Empty scroll
-- space is cheaper than content clipped below the scrollable area.
scrollChild:SetSize(540, 750)
scrollFrame:SetScrollChild(scrollChild)

-- Panels erstellen
KART.PromotePanel = CreateFrame("Frame", nil, scrollChild)
KART.PromotePanel:SetAllPoints()

KART.RaidleadPanel = CreateFrame("Frame", nil, scrollChild)
KART.RaidleadPanel:SetAllPoints()

KART.BuffCheckPanel = CreateFrame("Frame", nil, scrollChild)
KART.BuffCheckPanel:SetAllPoints()

KART.SettingsPanel = CreateFrame("Frame", nil, scrollChild)
KART.SettingsPanel:SetAllPoints()

KART.CoTankPanel = CreateFrame("Frame", nil, scrollChild)
KART.CoTankPanel:SetAllPoints()
KART.CoTankPanel:Hide()
KART.CreateTabTitle(6, "LABEL_COTANK_SETTINGS")

KART.NotesPanel = CreateFrame("Frame", nil, scrollChild)
KART.NotesPanel:SetAllPoints()
KART.NotesPanel:Hide()
KART.CreateTabTitle(7, "TAB_NOTES")

if not KART.IS_FOREVER then
    KART.LootPanel = CreateFrame("Frame", nil, scrollChild)
    KART.LootPanel:SetAllPoints()
    KART.LootPanel:Hide()
    KART.CreateTabTitle(5, "TAB_LOOT")
end

-- Scrollbar Thumb, accent-tinted via KART.UI's accent-texture registry
local scrollThumb = KART.UI:StripScrollbarTextures(scrollFrame)
if scrollThumb then scrollThumb:SetSize(8, 30) end
KART.UI:RegisterAccentTexture(scrollThumb, 0.6)

-- Re-anchor the scrollbar to span the full viewport (which itself starts below the baked
-- divider line now); the hidden arrow buttons don't need the template's 16px reserves.
local contentScrollBar = _G["KART_ContentScrollFrameScrollBar"]
if contentScrollBar then
    contentScrollBar:ClearAllPoints()
    contentScrollBar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", 6, -2)
    contentScrollBar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", 6, 2)
end
-- Lets the template's own OnScrollRangeChanged hide the bar at range 0 instead of merely
-- disabling it; KART.UpdateScrollRange below also toggles it explicitly for immediate effect.
scrollFrame.scrollBarHideable = true

-- Per-tab scroll range. With the old fixed 750px scroll child, every tab was scrollable even
-- when its content fully fit into view (e.g. Raidlead). Static content heights for the fixed
-- tabs; Notes is measured live because the boss list (row count) varies. The child height
-- is floored to the visible height so the scroll range collapses to zero when everything fits.
-- Heights include headroom for large content fonts where a title's wrap height feeds into the
-- layout (Automation's AutoLog title). Tabs 4 and 5 replace these with measured cards.
local PANEL_CONTENT_HEIGHTS = {
    [1] = 750, -- Automation: enable + promote/invite + guild ranks + AutoLog
    [2] = 520, -- Raidlead: bar card + Keybinds heading + bind card
    [3] = 190, -- BuffCheck: one 160 card
    [4] = 560, -- Settings fallback: interface + accent/profiles + addon versions + break pictures
    [5] = 480, -- Loot fallback: the council card, replaced by LootTabHeight
    [6] = 1740, -- Co-Tank: preview + module + size + taunt/swap + alert + swap-line + no-aggro settings
    [7] = 558, -- Notes: enable (share+invite) + operator + import + boss list + share
}
-- A card that already has a height is measured. The fixed number is only the
-- fallback for a card that has not been sized yet.
local function MeasuredHeight(frame)
    local h = frame and frame.GetHeight and frame:GetHeight()
    if type(h) == "number" and h >= 1 then return h end
    return nil
end

-- What stands below each other in a tab, filled by the file that builds the cards. Larger text
-- makes the cards taller than the fixed numbers above.
KART.TabStacks = {}

local function SettingsTabHeight()
    local btH = MeasuredHeight(KART.BT and KART.BT.SettingsCard) or 72
    local rowH = MeasuredHeight(KART.SettingsInterfaceCard) or 0
    local textH = MeasuredHeight(KART.SettingsTextCard) or 0
    if textH > rowH then rowH = textH end
    if rowH < 1 then rowH = 215 end
    local colH = MeasuredHeight(KART.SettingsColorCard) or 88
    local verH = MeasuredHeight(KART.AddonVersionCard) or 72
    local above = 12 + rowH + 20 + colH + 20 + verH + 20
    return above + btH + 24
end

-- The loot card is the first row on its panel: 12px top inset, 24px under it.
local function LootTabHeight()
    local rcH = MeasuredHeight(KART.RC and KART.RC.SettingsCard) or 210
    return 12 + rcH + 24
end

function KART.UpdateScrollRange()
    local tab = KART.CurrentTab
    if not tab then return end
    local h = PANEL_CONTENT_HEIGHTS[tab]
    if tab == 7 then
        -- Enable + operator + import + share cards, and the boss card (grows with the list).
        local card = KART.NT and KART.NT.bossListCard
        h = 510 + ((card and card:GetHeight()) or 80)
    elseif tab == 4 then
        h = SettingsTabHeight()
    elseif tab == 5 then
        h = LootTabHeight()
    end
    local stack = KART.TabStacks[tab]
    if stack and h then h = math.max(h, KART.UI:StackHeight(stack)) end
    scrollChild:SetHeight(math.max(h or 750, scrollFrame:GetHeight()))
    -- Clamp instead of hard-resetting, so restyles (font slider) don't yank the view to the top.
    local maxScroll = math.max(0, scrollChild:GetHeight() - scrollFrame:GetHeight())
    if scrollFrame:GetVerticalScroll() > maxScroll then
        scrollFrame:SetVerticalScroll(maxScroll)
    end
    -- No scrollbar when there is nothing to scroll.
    if contentScrollBar then contentScrollBar:SetShown(maxScroll > 0) end
end

-- 9. Close button. The artwork no longer has a baked X; this glyph is the only one.
-- Not RegisterCloseButtonText: that restyle path forces 18px OUTLINE. Size stays
-- fixed; color follows the accent picker. Vertically centered with Search.
local CLOSE_GLYPH_SIZE = 32
local closeBtn = CreateFrame("Button", nil, clickArea)
closeBtn:SetSize(40, 40)
closeBtn:SetPoint("CENTER", clickArea, "TOPRIGHT", -22, -31)
closeBtn.text = closeBtn:CreateFontString(nil, "OVERLAY")
closeBtn.text:SetFont(KART.UI.lastFont or "Fonts\\FRIZQT__.TTF", CLOSE_GLYPH_SIZE, "")
closeBtn.text:SetPoint("CENTER", 0, 1)
closeBtn.text:SetText("×")
function KART.PaintCloseButton()
    closeBtn.text:SetFont(KART.UI.lastFont or "Fonts\\FRIZQT__.TTF", CLOSE_GLYPH_SIZE, "")
    if not closeBtn.isHovered then
        closeBtn.text:SetTextColor(KART.UI:AccentColor())
    end
end
KART.PaintCloseButton()
closeBtn:SetScript("OnEnter", function(self)
    self.isHovered = true
    self.text:SetTextColor(1, 1, 1)
end)
closeBtn:SetScript("OnLeave", function(self)
    self.isHovered = false
    self.text:SetTextColor(KART.UI:AccentColor())
end)
closeBtn:SetScript("OnClick", function() KART.MainFrame:Hide() end)
mainFrame.closeBtn = closeBtn

-- 10. Settings search: small always-visible button + popout (edit box + up to 8 result rows).
-- Positioned left of the close button, in the same header row as the active tab's title, well
-- clear of the close button's hit area (closeBtn is 40×40, centered at -22,-31 from
-- clickArea's TOPRIGHT) and of the baked logo/title zone above y -22.
local searchBtn = KART.UI:CreateModernButton(clickArea, L.BTN_SEARCH, L.DESC_SEARCH)
searchBtn:SetSize(70, 22)
searchBtn:SetPoint("TOPRIGHT", clickArea, "TOPRIGHT", -70, -20)

local searchPopout = CreateFrame("Frame", nil, clickArea, "BackdropTemplate")
searchPopout:SetPoint("TOPRIGHT", searchBtn, "BOTTOMRIGHT", 0, -6)
searchPopout:SetSize(260, 40)
KART.UI:SetPixelBackdrop(searchPopout, {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
searchPopout:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
searchPopout:SetBackdropBorderColor(0, 0, 0, 1)
KART.UI:RegisterStrataFrame(searchPopout, true) -- one stratum above the windows, follows the setting
searchPopout:Hide()
KART.UI:ApplyRoundedMask(searchPopout, KAUI.CORNER_RADIUS_SM)

local searchBox = KART.UI:CreateStyledEditBox(searchPopout, "KART_SearchBox")
searchBox:SetSize(240, 26)
searchBox:SetPoint("TOPLEFT", searchPopout, "TOPLEFT", 10, -8)
searchBox:SetMaxLetters(64)

-- 8 pooled, reusable result rows — created once, re-labeled and shown/hidden per search rather
-- than creating/destroying frames on every keystroke.
local RESULT_ROW_COUNT = 8
local resultRows = {}
for i = 1, RESULT_ROW_COUNT do
    local row = CreateFrame("Button", nil, searchPopout, "BackdropTemplate")
    row:SetSize(240, 20)
    row:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", 0, -4 - (i - 1) * 22)
    row:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    row:SetBackdropColor(0, 0, 0, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnEnter", function(self)
        local r, g, b = KART.UI:AccentColor()
        local dr, dg, db = KAUI.Darken(r, g, b, 0.45)
        self:SetBackdropColor(dr, dg, db, 0.5)
    end)
    row:SetScript("OnLeave", function(self) self:SetBackdropColor(0, 0, 0, 0) end)
    row:Hide()
    resultRows[i] = row
end

local searchIndex = {}
local function CloseSearchPopout()
    searchPopout:Hide()
    searchBox:SetText("")
    searchBox:ClearFocus()
end
KART.HideSearchPopout = CloseSearchPopout
-- The popout is a child of clickArea, so closing the main window only makes it invisible — its shown
-- flag and its query text survive. Reopening would bring back a stale search whose result rows point
-- at whatever tab happens to be active now. Close it properly whenever the window goes away.
mainFrame:HookScript("OnHide", CloseSearchPopout)

local function FilterSearch(query)
    query = KAUtil.CaseFold(query)
    local shown = 0
    if query ~= "" then
        for _, entry in ipairs(searchIndex) do
            if shown >= RESULT_ROW_COUNT then break end
            if KAUtil.CaseFold(entry.text):find(query, 1, true) then
                shown = shown + 1
                local row = resultRows[shown]
                row.text:SetText(entry.text)
                row.entry = entry
                row:Show()
            end
        end
    end
    for i = shown + 1, RESULT_ROW_COUNT do
        resultRows[i]:Hide()
    end
    searchPopout:SetHeight(40 + shown * 22)
end

for _, row in ipairs(resultRows) do
    row:SetScript("OnClick", function(self)
        if self.entry then KART.JumpToSearchResult(self.entry) end
    end)
end

searchBox:SetScript("OnTextChanged", function(self)
    FilterSearch(self:GetText())
end)
searchBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
    CloseSearchPopout()
end)

searchBtn:SetScript("OnClick", function()
    if searchPopout:IsShown() then
        CloseSearchPopout()
    else
        searchIndex = KART.BuildSearchIndex()
        FilterSearch("")
        searchPopout:Show()
        searchBox:SetFocus()
    end
end)

-- Translucent highlight shown briefly over a search result's matched label. One shared frame,
-- re-parented and re-anchored per jump rather than creating a new frame per search.
local searchHighlight = CreateFrame("Frame", nil, mainFrame, "BackdropTemplate")
searchHighlight:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
searchHighlight:Hide()

-- Switches to the result's tab, scrolls the shared content frame so the matched label sits
-- ~40px below the viewport's top edge (not flush against it), and briefly highlights the label.
function KART.JumpToSearchResult(entry)
    KART.ShowTab(entry.tabIndex)

    local widget = entry.widget
    local top = widget:GetTop()
    local scrollTop = scrollFrame:GetTop()
    if top and scrollTop then
        local delta = scrollTop - top - 40
        local maxScroll = math.max(0, scrollChild:GetHeight() - scrollFrame:GetHeight())
        local newScroll = math.max(0, math.min(scrollFrame:GetVerticalScroll() + delta, maxScroll))
        scrollFrame:SetVerticalScroll(newScroll)
    end

    searchHighlight:SetParent(widget:GetParent())
    searchHighlight:ClearAllPoints()
    searchHighlight:SetPoint("TOPLEFT", widget, "TOPLEFT", -6, 6)
    searchHighlight:SetPoint("BOTTOMRIGHT", widget, "BOTTOMRIGHT", 6, -6)
    searchHighlight:SetFrameLevel(widget:GetParent():GetFrameLevel() + 10)
    local r, g, b = KART.UI:AccentColor()
    searchHighlight:SetBackdropColor(r, g, b, 0.35)
    searchHighlight:Show()
    -- Generation token so jumping to a second result within 1.5s doesn't get its highlight hidden
    -- early by the first jump's still-pending timer.
    KART.searchHighlightGen = (KART.searchHighlightGen or 0) + 1
    local myGen = KART.searchHighlightGen
    C_Timer.After(1.5, function()
        if KART.searchHighlightGen == myGen then searchHighlight:Hide() end
    end)

    KART.HideSearchPopout()
end

-- In-game changelog panel: short summary from KART.ActiveChangelog() (Chrome.lua): the retail list, or
-- KART Forever's own on that client. Full history is CHANGELOG.md.
function KART.ShowChangelogPopup()
    local bodyW = 528
    if not KART.changelogPopup then
        local f = CreateFrame("Frame", "KART_ChangelogPopup", UIParent, "BackdropTemplate")
        f:SetSize(580, 540)
        f:SetPoint("CENTER")
        KART.UI:RegisterStrataFrame(f, true)
        KART.UI:ApplyPopupArtwork(f)
        KART.UI:ApplyPopupChrome(f, { title = L.LABEL_CHANGELOG })
        KART.UI:AddShowFade(f)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetClampedToScreen(true)
        f:SetScript("OnDragStart", function(self)
            self:StartMoving()
            KART.UI:WatchDrag(self)
        end)
        f:SetScript("OnDragStop", function(self)
            KART.UI:EndDragWatch(self)
            self:StopMovingOrSizing()
        end)
        KART.RegisterEscapeFrame(f)

        local scrollFrame = CreateFrame("ScrollFrame", "KART_ChangelogPopupScroll", f, "UIPanelScrollFrameTemplate")
        scrollFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -48)
        scrollFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 20)
        local clThumb = KART.UI:StripScrollbarTextures(scrollFrame)
        if clThumb then clThumb:SetSize(8, 30) end
        KART.UI:RegisterAccentTexture(clThumb, 0.6)
        local clBar = _G["KART_ChangelogPopupScrollScrollBar"]
        if clBar then
            clBar:ClearAllPoints()
            clBar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", 6, -2)
            clBar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", 6, 2)
        end
        scrollFrame.scrollBarHideable = true

        f.scrollChild = CreateFrame("Frame", nil, scrollFrame)
        f.scrollChild:SetWidth(bodyW)
        scrollFrame:SetScrollChild(f.scrollChild)
        f.scrollFrame = scrollFrame
        KART.changelogPopup = f
    end

    local f = KART.changelogPopup
    f.title:SetText(L.LABEL_CHANGELOG)

    -- Reuse the scroll child and its regions. WoW cannot destroy frames; a new child (and a
    -- FontString/Texture per line) on every open leaked for the rest of the session.
    local child = f.scrollChild
    child:SetWidth(bodyW)
    child:Show()
    child.kartFS = child.kartFS or {}
    child.kartTex = child.kartTex or {}
    local fsUsed, texUsed = 0, 0
    local function NextFS()
        fsUsed = fsUsed + 1
        local fs = child.kartFS[fsUsed]
        if not fs then
            fs = child:CreateFontString(nil, "OVERLAY")
            child.kartFS[fsUsed] = fs
        end
        fs:Show()
        return fs
    end
    local function NextTex()
        texUsed = texUsed + 1
        local tex = child.kartTex[texUsed]
        if not tex then
            tex = child:CreateTexture(nil, "ARTWORK")
            child.kartTex[texUsed] = tex
        end
        tex:Show()
        return tex
    end

    local ar, ag, ab = KART.UI:AccentColor()
    local font = KART.UI.lastFont or "Fonts\\FRIZQT__.TTF"
    local headerSize = (KART.UI.lastMenuSize or 11) + 6
    local contentSize = KART.UI.lastContentSize or 12
    local leadSize = contentSize + 1
    local restSize = math.max(9, contentSize - 2)
    local innerW = bodyW - 8
    local y = -4
    for _, block in ipairs(KART.ActiveChangelog() or {}) do
        local header = NextFS()
        header:SetFont(font, headerSize, "")
        header:SetPoint("TOPLEFT", child, "TOPLEFT", 0, y)
        header:SetWidth(bodyW)
        header:SetJustifyH("LEFT")
        header:SetText(block.version)
        header:SetTextColor(ar, ag, ab)
        y = y - (header:GetStringHeight() or headerSize) - 6
        local rule = NextTex()
        rule:SetColorTexture(ar, ag, ab, 0.45)
        if KART.UI.PinPixelLine then
            KART.UI:PinPixelLine(rule)
        else
            rule:SetHeight(1)
        end
        rule:SetPoint("TOPLEFT", child, "TOPLEFT", 0, y)
        rule:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, y)
        y = y - 10
        for _, line in ipairs(block.entries or {}) do
            local lead, rest = KART.ParseChangelogLine(line)
            -- One FontString cannot mix sizes. Lead is the short name (white, slightly
            -- larger, outline for weight); the note is smaller and dimmer beside it.
            local leadFS = NextFS()
            leadFS:SetFont(font, leadSize, "OUTLINE")
            leadFS:SetPoint("TOPLEFT", child, "TOPLEFT", 2, y)
            leadFS:SetJustifyH("LEFT")
            leadFS:SetTextColor(1, 1, 1)
            leadFS:SetWidth(0) -- reused line: an older box would cap the measured width
            leadFS:SetText("•  " .. lead)
            local usedH = leadFS:GetStringHeight() or leadSize
            if rest == "" then
                leadFS:SetWidth(innerW)
                leadFS:SetWordWrap(true)
                usedH = leadFS:GetStringHeight() or leadSize
            else
                leadFS:SetWordWrap(false)
                local leadW = leadFS:GetStringWidth() or 0
                local note = NextFS()
                note:SetFont(font, restSize, "")
                note:SetJustifyH("LEFT")
                note:SetWordWrap(true)
                note:SetTextColor(0.70, 0.70, 0.70)
                note:SetText(rest)
                local stacked = leadW > innerW * 0.55
                local tight = rest:find("^[,.;:]")
                if stacked then
                    leadFS:SetWidth(innerW)
                    leadFS:SetWordWrap(true)
                    usedH = leadFS:GetStringHeight() or leadSize
                    note:SetPoint("TOPLEFT", child, "TOPLEFT", 16, y - usedH - 2)
                    note:SetWidth(innerW - 14)
                else
                    local gap = tight and 1 or 6
                    local baseline = math.floor((leadSize - restSize) / 2)
                    note:SetPoint("TOPLEFT", leadFS, "TOPRIGHT", gap, -baseline)
                    note:SetWidth(math.max(40, innerW - leadW - gap))
                end
                local noteH = note:GetStringHeight() or restSize
                if stacked then
                    usedH = usedH + 2 + noteH
                else
                    usedH = math.max(usedH, noteH + (math.floor((leadSize - restSize) / 2)))
                end
            end
            y = y - usedH - 8
        end
        y = y - 14
    end
    child:SetHeight(math.abs(y) + 8)
    f.scrollFrame:SetVerticalScroll(0)
    f:Show()
end

-- Re-applies the sidebar, footer, status strip, and header search from KART.L once the
-- saved language is known (see KART.UI:RegisterLocaleRefresher in Utils.lua). The settings
-- cards refresh from SettingsUI.lua.
KART.UI:RegisterLocaleRefresher(function()
    local L = KART.L

    -- Sidebar tabs + fixed header titles
    KART.BtnPromote.text:SetText(L.TAB_PROMOTE)
    KART.BtnRaidlead.text:SetText(L.TAB_RAIDLEAD)
    KART.BtnBuffCheck.text:SetText(L.TAB_BUFFCHECK)
    KART.BtnCoTank.text:SetText(L.TAB_COTANK)
    if KART.BtnNotes then KART.BtnNotes.text:SetText(L.TAB_NOTES) end
    if KART.BtnLoot then KART.BtnLoot.text:SetText(L.TAB_LOOT) end
    KART.BtnSettings.text:SetText(L.TAB_SETTINGS)
    if KART.SidebarModulesHeader then KART.SidebarModulesHeader:SetText(L.LABEL_MODULES) end
    if KART.SidebarSystemHeader then KART.SidebarSystemHeader:SetText(L.LABEL_SYSTEM) end
    if KART.BtnChangelog then
        KART.BtnChangelog.text:SetText(L.BTN_CHANGELOG)
        KART.BtnChangelog.tooltipText = L.DESC_CHANGELOG
    end
    if KART.BtnEditMode then KART.RefreshEditModeToggle() end
    if KART.EditModeBanner and KART.EditModeBanner.title then
        KART.EditModeBanner.title:SetText(L.EDIT_MODE_BANNER)
    end
    if KART.BtnEditModeDone and KART.BtnEditModeDone.text then
        KART.BtnEditModeDone.text:SetText(L.BTN_EDIT_MODE_DONE)
    end
    if KART.FooterLinks then
        local keys = { "LINK_CURSEFORGE", "LINK_WAGO", "LINK_GITHUB" }
        for i, btn in ipairs(KART.FooterLinks) do
            if keys[i] then btn.text:SetText(L[keys[i]]) end
        end
        if KART.RefreshFooterLinks then KART.RefreshFooterLinks() end
    end
    if KART.RefreshVersionText then KART.RefreshVersionText() end
    KART.RefreshModuleChips()
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end

    -- Header search
    searchBtn.text:SetText(L.BTN_SEARCH)
    searchBtn.tooltipText = L.DESC_SEARCH
end)

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
if KART.RegisterModule then
    KART.RegisterModule("mainframe", {
        OnStyleUpdate = function()
            if KART.UpdateScrollRange then KART.UpdateScrollRange() end
            if KART.RefreshModuleChips then KART.RefreshModuleChips() end
            if KART.RefreshVersionText then KART.RefreshVersionText() end
        end,
    })
end
