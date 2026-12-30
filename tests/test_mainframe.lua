-- The main window: switching tabs, the settings search, and the reset that wipes everything.
--
-- The harness loads MainFrame.lua (frame, sidebar, scroll, search) and SettingsUI.lua (the
-- settings cards). Most of that is layout and genuinely not worth asserting about -- but three
-- things in it are decisions rather than decoration, and one of them destroys every setting
-- the player has.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local sim = F.NewRaid()
local me = sim.byName.Bramor
local KART = me.KART

-- Profiles.lua and the raidlead bar alongside it, none of which raidsim carries: the profile menu
-- calls straight into KART.LoadProfile, and recording a keybind ends by calling KART.ApplyKeybinds
-- (RaidleadBarTools.lua, loaded right after the bar), which is what puts the binding on the bar.
-- The real files rather than stand-ins, because what those controls do IS the call into them.
RaidSim.As(me, function()
    me.KART.CreateTabTitle = me.KART.CreateTabTitle or function() end
    for _, path in ipairs({ "MainFrame.lua", "SettingsUI.lua", "BreakTimer.lua", "Notes.lua", "NotesSync.lua", "NotesUI.lua", "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua", "CoTankSettings.lua", "Profiles.lua", "RaidleadBar.lua", "RaidleadBarTools.lua" }) do
        local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
        setfenv(chunk, me.env)
        chunk("KeineAhnungRaidTools", KART)
    end
end)
T.truthy(KART.MainFrame and KART.ShowTab, "the main window builds")
T.eq(#KART.FooterLinks, 3, "footer links survive load (SetFont before SetText)")
T.truthy(KART.BtnAddonNag, "Check Addon Versions is on the Settings tab")
T.eq(KART.BtnAddonNag:GetParent():GetParent(), KART.SettingsPanel,
    "Check Addon Versions sits on Settings, not Buff Check")
T.truthy(KART.CbBreakShowImages, "break pictures checkbox is on Settings")
T.eq(KART.CbBreakShowImages:GetParent():GetParent(), KART.SettingsPanel,
    "break pictures sit on Settings, not Raidlead")
do
    T.eq(KART.CbBreakShowImages:GetParent(), KART.BtnAddonNag:GetParent(),
        "break pictures and the version check share one card")
end
-- The real sheet card, on this one client. The raid sim does not load it.
RaidSim.As(me, function()
    for _, path in ipairs({ "LootCouncilSession.lua", "LootCouncilComms.lua", "LootCouncilLoot.lua" }) do
        local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
        setfenv(chunk, me.env)
        chunk("KeineAhnungRaidTools", KART)
    end
    KART.RC.BuildSettingsCard()
end)
T.truthy(KART.RC.CbPath, "the sheet controls are on the loot card")
T.eq(KART.RC.HeadCard:GetParent(), KART.LootPanel, "the loot page hangs on the Loot panel")
local cardPoint, cardRel, cardRelPoint, cardX, cardY = KART.RC.HeadCard:GetPoint(1)
T.eq(cardPoint, "TOPLEFT", "the loot page anchors from its top left")
T.eq(cardRel, KART.LootPanel, "the loot page anchors on the Loot panel")
T.eq(cardRelPoint, "TOPLEFT", "the loot page anchors to the Loot panel's top left")
T.eq(cardX, 20, "the loot page is 20px from the left")
T.eq(cardY, -12, "the loot page is 12px from the top")
T.truthy(KART.SldCtSwapDuration, "Taunt Swap duration lives on the Co-Tank tab")
T.truthy(KART.SldCtAlertFontSize, "Taunt Alert icon size lives on the Co-Tank tab")
T.truthy(KART.CbCtAlertHideOwn, "Taunt Alert hide-own lives on the Co-Tank tab")

-- The locale refreshers, run the way Core.lua runs them: on load, and again whenever the language
-- is switched. Each one re-labels its widgets by hand, so it goes stale silently -- a renamed or
-- removed control leaves a nil index that throws only when somebody actually changes language.
do
    local ok, err = pcall(function() RaidSim.As(me, function() KART.UI:ApplyLocaleRefreshers() end) end)
    T.truthy(ok, "every registered locale refresher runs without error: " .. tostring(err))
end

local function As(fn) return RaidSim.As(me, fn) end

-- KART.SyncSettingsToUI lives in Core.lua, which needs the game and is not loadable here. Loading a
-- profile ends by calling it, and the one part of it this file is about is the profile button being
-- relabelled -- which Core does at Core.lua:157. tests/test_core_wiring.lua holds that call in place
-- against the source, so this stands in for it rather than inventing behaviour.
KART.SyncSettingsToUI = KART.SyncSettingsToUI or function()
    if KART.RefreshProfileButton then KART.RefreshProfileButton() end
end
-- Also Core.lua's, and pure restyling: it re-applies font, scale and colours to widgets already
-- built. Nothing below asserts on how anything looks, so a no-op is the honest stand-in.
KART.UpdateStyles = KART.UpdateStyles or function() end

-- Tabs ---------------------------------------------------------------------------------------------
do
    As(function() KART.ShowTab(1) end)
    T.eq(KART.CurrentTab, 1, "showing a tab records which one is current")
    As(function() KART.ShowTab(4) end)
    T.eq(KART.CurrentTab, 4, "and switching updates it")
    As(function() KART.ShowTab(5) end)
    T.eq(KART.CurrentTab, 5, "the Loot tab is ShowTab index 5")
    T.truthy(KART.BtnLoot, "the Loot sidebar button exists")
    T.eq(KART.BtnLoot.text:GetText(), KART.L.TAB_LOOT, "the Loot tab label is TAB_LOOT")
    local savedLoot = KART.L.TAB_LOOT
    KART.L.TAB_LOOT = "LootProbe"
    local okLoot, errLoot = pcall(function() As(function() KART.UI:ApplyLocaleRefreshers() end) end)
    T.truthy(okLoot, "the locale refresher runs for the Loot tab: " .. tostring(errLoot))
    T.eq(KART.BtnLoot.text:GetText(), "LootProbe", "the Loot tab label follows the locale refresher")
    KART.L.TAB_LOOT = savedLoot
    local okBack, errBack = pcall(function() As(function() KART.UI:ApplyLocaleRefreshers() end) end)
    T.truthy(okBack, "the locale refresher restores the Loot tab: " .. tostring(errBack))
    T.eq(KART.BtnLoot.text:GetText(), savedLoot, "the Loot tab label is restored after the refresher")
    local iconPath = KART.BtnLoot.icon and KART.BtnLoot.icon:GetTexture() or ""
    T.eq(type(iconPath) == "string" and iconPath:find("tab-loot.png", 1, true) ~= nil, true,
        "the Loot tab uses tab-loot.png")
    T.truthy(KART.BtnLoot.chip, "the Loot tab has a status chip")
    T.eq(KART.BtnLoot.chip:GetText(), KART.L.LC_CHIP_OFF, "the loot chip starts OFF")
    T.eq(KART.BtnLoot.chip:GetTextColor(), 0.45, "OFF is gray")
    T.is_nil(KART.BtnWoWUtils, "there is no WoWUtils sidebar tab")
    T.is_nil(KART.WoWUtilsPanel, "and no WoWUtils panel")
    T.truthy(KART.LootPanel and KART.LootPanel:IsShown(), "ShowTab 5 shows the Loot panel")
    T.eq(KART.NotesPanel:IsShown(), false, "not stacked on Notes")
    T.eq(KART.SettingsPanel:IsShown(), false, "not stacked on Settings")
    T.eq(KART.PromotePanel:IsShown(), false, "not stacked on Automation")
    local _, lootRel = KART.BtnLoot:GetPoint(1)
    T.eq(lootRel, KART.BtnNotes, "Loot sits directly under Notes")
    local _, sysRel = KART.SidebarSystemHeader:GetPoint(1)
    T.eq(sysRel, KART.BtnLoot, "the System header follows the Loot tab")
    local _, setRel = KART.BtnSettings:GetPoint(1)
    T.eq(setRel, KART.SidebarSystemHeader, "Settings stays the last sidebar entry")

    As(function() KART.ShowTab(6) end)
    T.eq(KART.CurrentTab, 6, "the Co-Tank tab is ShowTab index 6")
    T.truthy(KART.CoTankPanel and KART.CoTankPanel:IsShown(), "and shows the Co-Tank panel")
    T.eq(KART.SettingsPanel:IsShown(), false, "Settings is not shown on the Co-Tank tab")

    As(function() KART.ShowTab(7) end)
    T.eq(KART.CurrentTab, 7, "the Notes tab is ShowTab index 7")
    T.truthy(KART.NotesPanel and KART.NotesPanel:IsShown(), "and shows the Notes panel")
    T.eq(KART.CoTankPanel:IsShown(), false, "not stacked on Co-Tank")
    local notes = KART.SubTabs[7]
    As(function() notes.Reveal(KART.CbWuModule) end)
    T.eq(notes.current, 2, "a search hit on the switches opens the setup tab")
    As(function() notes.Reveal(KART.NT.shareCard) end)
    T.eq(notes.current, 1, "a hit on the share card opens the raid tab")
    local wasShown = KART.MainFrame:IsShown()
    As(function() KART.MainFrame:Show() end)
    for start, enabled in pairs({ true, false }) do
        As(function()
            KART.ShowTab(6)
            notes.current = nil
            me.env.KART_Settings.ntModuleEnabled = enabled
            KART.ShowTab(7)
        end)
        T.eq(notes.current, start, "the first open: raid tab with the module, switches without")
    end
    As(function() KART.MainFrame:SetShown(wasShown) end)

    -- Exactly one content panel visible at a time. Two showing at once is the shape of every
    -- "settings are drawn over the loot council tab" report.
    local visible = 0
    for _, panel in pairs({ KART.PromotePanel, KART.RaidleadPanel, KART.BuffCheckPanel, KART.SettingsPanel, KART.LootPanel, KART.CoTankPanel, KART.NotesPanel }) do
        if panel and panel:IsShown() then visible = visible + 1 end
    end
    T.eq(visible, 1, "exactly one tab's panel is shown")

    local listHits, statusHits = 0, 0
    local origList, origStatus = KART.NT.RefreshBossList, KART.NT.RefreshStatus
    KART.NT.RefreshBossList = function(...)
        listHits = listHits + 1
        return origList(...)
    end
    KART.NT.RefreshStatus = function(...)
        statusHits = statusHits + 1
        return origStatus(...)
    end
    As(function() KART.ShowTab(1) end)
    As(function() KART.ShowTab(7) end)
    T.eq(listHits >= 1, true, "ShowTab(7) refreshes the Notes boss list")
    T.eq(statusHits >= 1, true, "ShowTab(7) refreshes Notes status")
    KART.NT.RefreshBossList = origList
    KART.NT.RefreshStatus = origStatus
end

-- Settings scroll: the break card has to stay inside the child at both font sizes.
do
    local scroll = _G.KART_ContentScrollFrame
    local child = scroll and scroll:GetScrollChild()
    T.truthy(child, "the settings scroll child exists")
    local function bottom(frame)
        local _, rel, relPoint, _, y = frame:GetPoint(1)
        local above = 0
        if rel and rel ~= KART.SettingsPanel and rel.GetPoint and rel:GetPoint(1) then
            above = bottom(rel)
            if relPoint == "TOPLEFT" or relPoint == "TOP" or relPoint == "TOPRIGHT" then
                above = above - (rel:GetHeight() or 0)
            end
        end
        return above - (y or 0) + (frame:GetHeight() or 0)
    end
    local function fit(size)
        As(function()
            KART.ShowTab(4)
            KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = size,
            })
            KART.RC.LayoutLootPage()
        end)
        local breakBottom = bottom(KART.SettingsRaidCard)
        local h = child:GetHeight()
        T.eq(h, math.max(breakBottom + 24, scroll:GetHeight()),
            "the settings scroll is the break card plus its tail, with no loot-card share, at content size " .. size)
        return h
    end
    fit(13)
    local h20 = fit(20)
    local col = KART.SettingsColorCard
    local oldCol = col:GetHeight()
    local bottom20 = bottom(KART.SettingsRaidCard) + 24
    col:SetHeight(oldCol + 400)
    As(function() KART.UpdateScrollRange() end)
    T.eq(child:GetHeight(), bottom20 + 400, "the settings scroll uses the colour card's measured height")
    col:SetHeight(oldCol)
    As(function() KART.UpdateScrollRange() end)
    local oldPage = KART.RC.lootPageHeight
    KART.RC.lootPageHeight = oldPage + 2000
    As(function()
        KART.ShowTab(4)
        KART.UpdateScrollRange()
    end)
    T.eq(child:GetHeight(), h20, "a taller loot page does not stretch the settings scroll")
    KART.RC.lootPageHeight = oldPage
    As(function() KART.UpdateScrollRange() end)
    As(function()
        KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 12,
        })
    end)
end

-- Loot scroll: it follows the open tab, the reason line, and the status line. That nothing is cut
-- off is measured in test_settings_layout.lua.
do
    local RC = KART.RC
    local child = _G.KART_ContentScrollFrame:GetScrollChild()
    As(function() KART.ShowTab(5) end)
    T.eq(RC.PathReason:GetText(), KART.L.LC_REASON_SEND, "the raid lead sees the send line")
    T.eq(RC.lootTab, 2, "the raid lead lands on council and rules")
    As(function() RC.ShowLootTab(1) end)
    local personal = RC.lootPageHeight
    As(function() RC.ShowLootTab(2) end)
    T.truthy(RC.lootPageHeight > personal, "the council tab is longer than the personal one")
    RC.lootPageHeight = 2000
    As(function() KART.UpdateScrollRange() end)
    T.eq(child:GetHeight(), 2000, "the loot scroll takes the page's height")
    As(function() RC.LayoutLootPage() end)
    T.truthy(child:GetHeight() < 2000, "a new layout gives it back")
end

-- Loot chip: KART, RC, or OFF, including after a sheet changes the flag.
do
    local btn = KART.BtnLoot
    local S = me.env.KART_Settings
    S.kartCouncilActive = false
    KARTTEST.rcLoaded = nil
    local prevRC = _G.RCLootCouncil
    _G.RCLootCouncil = nil
    As(function() KART.RefreshLootChip() end)
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_OFF, "off and no RC is OFF")
    T.is_nil(btn.tooltipText, "OFF has no prepared tip")
    T.eq(btn.chip:GetTextColor(), 0.45, "that chip is gray")

    KARTTEST.rcLoaded = true
    _G.RCLootCouncil = {}
    As(function() KART.RefreshLootChip() end)
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_RC, "off with RC loaded is RC")
    T.is_nil(btn.tooltipText, "RC has no prepared tip while the draft matches")
    local ar, ag, ab = KART.UI:AccentColor()
    local cr, cg, cb = btn.chip:GetTextColor()
    T.eq(cr, ar, "RC uses the accent red")
    T.eq(cg, ag, "RC uses the accent green")
    T.eq(cb, ab, "RC uses the accent blue")

    As(function()
        T.eq(KART.LC.PublishSheet({ council = true }), true, "the lead publishes a sheet")
    end)
    T.eq(S.kartCouncilActive, true, "the sheet turns the flag on")
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_KART, "the chip follows the sheet")
    T.is_nil(btn.tooltipText, "a group shows the active path without a prepared tip")
    As(function()
        KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", accent = { 0.1, 0.2, 0.9 }, contentSize = 12,
        })
    end)
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_KART, "an accent change keeps the word")
    local nr, ng, nb = btn.chip:GetTextColor()
    T.eq(nr, 0.1, "the chip takes the new accent")
    T.eq(ng, 0.2, "green follows")
    T.eq(nb, 0.9, "blue follows")

    KARTTEST.rcLoaded = nil
    _G.RCLootCouncil = nil
    As(function() KART.LC.PublishSheet({ council = false }) end)
    T.eq(S.kartCouncilActive, false, "the sheet can turn the flag off")
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_OFF, "the chip follows the sheet back to OFF")
    KARTTEST.rcLoaded = true
    _G.RCLootCouncil = {}
    As(function() KART.RefreshLootChip() end)
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_RC, "RC returns while RC is loaded")

    local savedOff = KART.L.LC_CHIP_OFF
    KART.L.LC_CHIP_OFF = "AUS"
    KARTTEST.rcLoaded = nil
    _G.RCLootCouncil = nil
    As(function() KART.UI:ApplyLocaleRefreshers() end)
    T.eq(btn.chip:GetText(), "AUS", "the chip follows the locale")
    KART.L.LC_CHIP_OFF = savedOff
    As(function() KART.UI:ApplyLocaleRefreshers() end)
    T.eq(btn.chip:GetText(), savedOff, "the chip locale is restored")

    T.eq(type(S.lcSheet), "table", "the sheet is stored before the prepared tip")
    KARTTEST.solo[me.unit] = true
    S.lcSheet.council = true
    KARTTEST.rcLoaded = true
    _G.RCLootCouncil = {}
    As(function() KART.RefreshLootChip() end)
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_RC, "a prepared draft leaves the active word")
    T.eq(btn.tooltipText, string.format(KART.L.LC_CHIP_PREPARED, KART.L.LC_CHIP_KART),
        "a differing draft names the prepared path")
    GameTooltip:SetText("")
    btn:GetScript("OnEnter")(btn)
    T.eq(GameTooltip:GetText(), btn.tooltipText, "hovering the loot tab shows that tip")
    T.eq(GameTooltip:IsShown(), true, "the prepared tip is shown")
    btn:GetScript("OnLeave")(btn)
    T.eq(GameTooltip:IsShown(), false, "leaving the loot tab hides the tip")
    local savedTip = KART.L.LC_CHIP_PREPARED
    KART.L.LC_CHIP_PREPARED = "Prepared probe: %s"
    As(function() KART.UI:ApplyLocaleRefreshers() end)
    T.eq(btn.tooltipText, "Prepared probe: KART", "the prepared tip follows the locale")
    KART.L.LC_CHIP_PREPARED = savedTip
    As(function() KART.UI:ApplyLocaleRefreshers() end)
    T.eq(btn.tooltipText, string.format(savedTip, KART.L.LC_CHIP_KART),
        "the prepared tip is restored")
    S.kartCouncilActive = true
    S.lcSheet.council = false
    As(function() KART.RefreshLootChip() end)
    T.eq(btn.chip:GetText(), KART.L.LC_CHIP_KART, "the chip stays on the live path")
    T.eq(btn.tooltipText, string.format(KART.L.LC_CHIP_PREPARED, KART.L.LC_CHIP_RC),
        "a prepared RC path is named on the chip")
    KARTTEST.solo[me.unit] = nil
    As(function() KART.RefreshLootChip() end)
    T.is_nil(btn.tooltipText, "a group drops the prepared tip")
    S.kartCouncilActive = false
    S.lcSheet.council = false
    KARTTEST.rcLoaded = nil
    _G.RCLootCouncil = nil

    _G.RCLootCouncil = prevRC
    KARTTEST.rcLoaded = nil
    As(function()
        KART.UI:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", contentSize = 12 })
        KART.LC.SyncBound()
    end)
end

-- Notes rows: the boss's NSRT note carries the invitelist. A one-boss paste
-- (Ula'tek only, older notes kept) left the other rows' Invite dead and they
-- looked live. NSRT wins over WU; a row with no list greys its buttons.
do
    local row1, row2, savedWU
    As(function()
        local NT = KART.NT
        NT.EnsureShape(me.env.KART_Settings)
        me.env.KART_Settings.wuModuleEnabled = true
        NT._encountersForMap = function()
            return { { id = 3470, name = "Nekzali" }, { id = 3471, name = "Second" } }
        end
        local key = NT.CurrentMapKey()
        me.env.KART_Settings.ntOrderByInstance[key] = { order = { 3470, 3471 }, skipped = {} }
        local _, diff = NT.RaidMapDiff()
        local diffName = NT.DIFFICULTY_NAMES[diff]
        me.env.NSRT = { Reminders = {
            ["Nekzali - " .. diffName] = "EncounterID:3470;Difficulty:" .. diffName
                .. ";Name:Nekzali\ninvitelist:A-Realm,B-Realm,C-Realm\ntime:0;text:x;\n",
            ["Second - " .. diffName] = "EncounterID:3471;Difficulty:" .. diffName
                .. ";Name:Second\ntime:0;text:x;\n",
        } }
        savedWU = KART.WU.bosses
        KART.WU.bosses = {}
        NT.RefreshBossList()
        row1 = NT.bossListFrame.rows[1]
        row2 = NT.bossListFrame.rows[2]
    end)
    T.eq(row1 and row1.roster and #row1.roster.players, 3, "the NSRT note's invitelist drives the row")
    T.eq(row1 and row1.btnInvite:IsEnabled(), true, "a row with a list can invite")
    T.eq(row2 and row2.roster, nil, "a note without invitelist has no roster")
    T.eq(row2 and row2.btnInvite:IsEnabled(), false, "and its Invite is off")
    local r = row2 and select(1, row2.btnInvite.text:GetTextColor())
    T.eq(r ~= nil and r < 0.5, true, "a disabled modern button greys its label")
    As(function()
        me.env.NSRT.Reminders["Second - " .. KART.NT.DIFFICULTY_NAMES[select(2, KART.NT.RaidMapDiff())]] =
            "EncounterID:3471;Difficulty:" .. KART.NT.DIFFICULTY_NAMES[select(2, KART.NT.RaidMapDiff())]
            .. ";Name:Second\ninvitelist:D-Realm\n"
        KART.NT.RefreshBossList()
    end)
    T.eq(row2 and row2.btnInvite:IsEnabled(), true, "the list arriving turns Invite back on")
    local r2 = row2 and select(1, row2.btnInvite.text:GetTextColor())
    T.eq(r2, 1, "and the label is white again")
    As(function()
        KART.WU.bosses = savedWU
        me.env.NSRT = nil
        KART.NT._encountersForMap = nil
    end)
end

-- Notes rows: invite count plus Invite/Remove, driven by WU.bosses.
do
    As(function()
        local NT = KART.NT
        NT.EnsureShape(me.env.KART_Settings)
        me.env.KART_Settings.wuModuleEnabled = true
        me.env.NSRT = nil
        NT._encountersForMap = function()
            return { { id = 3470, name = "Nekzali" }, { id = 3471, name = "Second" } }
        end
        local key = NT.CurrentMapKey()
        me.env.KART_Settings.ntOrderByInstance[key] = { order = { 3470, 3471 }, skipped = {} }
        local _, diff = NT.RaidMapDiff()
        local diffName = NT.DIFFICULTY_NAMES[diff]
        KART.WU.bosses = {{
            encounterID = 3470,
            difficulty = diffName,
            name = "Nekzali",
            players = { "A-Realm", "B-Realm" },
        }}
        NT.RefreshBossList()
    end)
    local row = KART.NT.bossListFrame and KART.NT.bossListFrame.rows and KART.NT.bossListFrame.rows[1]
    T.truthy(row, "Notes list paints a row")
    T.eq(row and row.roster, KART.WU.bosses[1], "without NSRT the row uses the WU list")
    T.eq(row and row.nameText:GetText():find("%(2%)") ~= nil, true,
        "the row shows the invite count")
    T.truthy(row and row.btnInvite and row.btnRemove, "Invite and Remove sit on the row")
    if row then
        local stops = 0
        local orig = row:GetScript("OnDragStop")
        row:SetScript("OnDragStop", function(...)
            stops = stops + 1
            return orig(...)
        end)
        local prevDown = _G.IsMouseButtonDown
        _G.IsMouseButtonDown = function() return false end
        row:GetScript("OnDragStart")(row)
        local tick = row:GetScript("OnUpdate")
        T.eq(type(tick), "function", "a notes drag watches the button")
        if tick then tick(row) end
        T.eq(stops, 1, "a notes drag ends when the button is up")
        row:SetScript("OnDragStop", orig)
        -- A hide mid-drag: no stop and no move after the next show. The second
        -- row is dragged and the cursor sits on the first, so a stale stop
        -- would move a boss.
        local src = KART.NT.bossListFrame.rows[2]
        local srcStop = src:GetScript("OnDragStop")
        stops = 0
        src:SetScript("OnDragStop", function(...)
            stops = stops + 1
            return srcStop(...)
        end)
        local moves = 0
        local origMove = KART.NT.Move
        KART.NT.Move = function(...)
            moves = moves + 1
            return origMove(...)
        end
        -- The row has to be on screen, or Hide runs no OnHide.
        KART.SubTabs[7].Show(1)
        local shown = {}
        local p = src:GetParent()
        while p do
            if not p:IsShown() then
                shown[#shown + 1] = p
                p:Show()
            end
            p = p:GetParent()
        end
        T.eq(src:IsVisible(), true, "the notes row is on screen")
        local sc = row:GetEffectiveScale()
        local savedX, savedY = KARTTEST.cursorX, KARTTEST.cursorY
        KARTTEST.cursorX = (row:GetLeft() + row:GetRight()) / 2 * sc
        KARTTEST.cursorY = (row:GetTop() + row:GetBottom()) / 2 * sc
        _G.IsMouseButtonDown = function() return true end
        src:GetScript("OnDragStart")(src)
        T.eq(KART.NT._dragFrom, src.index, "a notes drag remembers its row")
        src:Hide()
        _G.IsMouseButtonDown = function() return false end
        src:Show()
        tick = src:GetScript("OnUpdate")
        if tick then tick(src, 0) end
        T.eq(tick, nil, "a hidden notes drag leaves no update")
        T.eq(stops, 0, "a hidden notes drag runs no late stop")
        T.eq(moves, 0, "a hidden notes drag moves no boss")
        T.is_nil(KART.NT._dragFrom, "a hide drops the notes drag")
        T.eq(src:GetAlpha(), 1, "a hide clears the drag highlight")
        -- Control: the same drop without a hide moves the boss.
        moves = 0
        src:GetScript("OnDragStart")(src)
        src:GetScript("OnDragStop")(src)
        T.eq(moves, 1, "a drop on the first row moves the boss")
        KARTTEST.cursorX, KARTTEST.cursorY = savedX, savedY
        KART.NT.Move = origMove
        src:SetScript("OnDragStop", srcStop)
        for i = #shown, 1, -1 do shown[i]:Hide() end
        _G.IsMouseButtonDown = prevDown
    end
    KART.NT._encountersForMap = nil
    KART.WU.bosses = {}
end

-- Changelog rules are 1px textures. They take the same pixel height as a header line.
do
    KART.ShowChangelogPopup()
    local pop = KART.changelogPopup
    local child = pop and pop.scrollChild
    local pinned = 0
    local regions = child and child._regions or {}
    for i = 1, #regions do
        local region = regions[i]
        if region.GetSnapToPixelGrid and region:GetSnapToPixelGrid() == false then
            pinned = pinned + 1
        end
    end
    T.eq(pinned > 0, true, "changelog rules are pixel lines")
    if pop and pop.Hide then pop:Hide() end
end

-- The main window's drag ends when the button is up and OnDragStop did not run.
do
    local area = KART.MainFrame.clickArea
    local frame = KART.MainFrame
    local n = 0
    local orig = frame.StopMovingOrSizing
    frame.StopMovingOrSizing = function(self, ...)
        n = n + 1
        return orig(self, ...)
    end
    local prev = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return false end
    area:GetScript("OnDragStart")(area)
    local tick = area:GetScript("OnUpdate")
    T.eq(type(tick), "function", "the main window watches the drag button")
    if tick then tick(area) end
    T.eq(n, 1, "the main window stops moving when the button is up")
    -- A hide mid-drag stops the main window, not just its drag handle.
    _G.IsMouseButtonDown = function() return true end
    local wasShown = frame:IsShown()
    frame:Show()
    area:GetScript("OnDragStart")(area)
    frame:Hide()
    T.eq(n, 2, "hiding the main window mid-drag stops it moving")
    if wasShown then frame:Show() end
    _G.IsMouseButtonDown = prev
    frame.StopMovingOrSizing = orig
end

-- A hide mid-drag stops the window a handle moves, not the handle.
local function HandleHideStops(label, mover)
    local handle
    for _, child in ipairs({ mover:GetChildren() }) do
        if child:GetScript("OnDragStart") then handle = child break end
    end
    T.truthy(handle, label .. " has a drag handle")
    if not handle then return end
    local starts, halts, handleHalts = 0, 0, 0
    local origStart, origStop = mover.StartMoving, mover.StopMovingOrSizing
    local origHandleStop = handle.StopMovingOrSizing
    mover.StartMoving = function() starts = starts + 1 end
    mover.StopMovingOrSizing = function() halts = halts + 1 end
    handle.StopMovingOrSizing = function() handleHalts = handleHalts + 1 end
    local shown = {}
    local p = mover
    while p do
        if not p:IsShown() then shown[#shown + 1] = p; p:Show() end
        p = p:GetParent()
    end
    local prevDown = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return true end
    handle:GetScript("OnDragStart")(handle)
    T.eq(starts, 1, label .. " handle moves the window")
    mover:Hide()
    T.eq(halts, 1, label .. " hidden mid-drag stops moving")
    T.eq(handleHalts, 0, label .. " hide leaves the handle alone")
    _G.IsMouseButtonDown = prevDown
    mover.StartMoving, mover.StopMovingOrSizing = origStart, origStop
    handle.StopMovingOrSizing = origHandleStop
    for i = 1, #shown do if shown[i] ~= mover then shown[i]:Hide() end end
end

HandleHideStops("the co-tank flyout", KART.CtFlyout)
HandleHideStops("the break window", KART.BT.EnsureFrame())

-- Settings / Raidlead card packing: accent+profiles share a parent, look sliders sit on the
-- same card as the raidlead toggles. Two sparse full-width cards were the wasted middle.
do
    T.eq(KART.BtnProfile:GetParent(), KART.BtnAccentColor:GetParent(),
        "profile actions share the accent card")
    T.eq(KART.BtnReset:GetParent(), KART.BtnAccentColor:GetParent(),
        "reset sits on the same card as accent")
    T.eq(KART.SldRlBarScale:GetParent(), KART.CbActivate:GetParent(),
        "raidlead look sliders sit beside the toggles, not on a second empty card")
    local _, _, _, xStrip = KART.StatusStrip:GetPoint(1)
    T.eq(xStrip, 228, "tonight strip lines up with the settings cards")
    T.eq(KART.CbCtDebuffShow:GetParent(), KART.CtDebuffCard,
        "debuff strip settings sit on their own card")
    T.eq(KART.CbCtBuffShow:GetParent(), KART.CtBuffCard,
        "buff strip settings sit on a second card")
    T.truthy(KART.CbCtDebuffShow:GetParent() ~= KART.CbCtBuffShow:GetParent(),
        "and those cards are not the same frame")
end

-- Co-Tank settings flyout --------------------------------------------------------------------------
do
    T.eq(KART.CtFlyout:GetParent(), _G.UIParent, "the flyout is parented to UIParent, not the row")
    T.truthy(KART.BtnCtSettings, "a Settings button sits on the Co-Tank tab")
    T.eq(KART.BtnCtSettings:GetParent(), KART.CbCtModuleEnabled:GetParent(),
        "under the preview, on the same card as Test Mode")
    local function PointY(frame)
        local _, _, _, _, y = frame:GetPoint(1)
        return y
    end
    T.truthy(PointY(KART.CbCtTestMode) < PointY(KART.BtnCtSettings),
        "Test Mode sits below the Settings button")
    T.truthy(PointY(KART.CbCtOnlyGroup) < PointY(KART.CbCtTestMode),
        "Only in Group sits below Test Mode")
    me.env.KART_Settings.ctModuleEnabled = true
    As(function()
        KART.MainFrame:Show()
        KART.ShowTab(6)
    end)
    T.truthy(KART.CtFlyout:IsShown(), "opening Co-Tank with the module on shows the flyout")
    As(function()
        KART.CtFlyout.closeBtn:GetScript("OnClick")(KART.CtFlyout.closeBtn)
    end)
    T.eq(KART.CtFlyout:IsShown(), false, "X hides the flyout")
    As(function()
        KART.BtnCtSettings:GetScript("OnClick")(KART.BtnCtSettings)
    end)
    T.truthy(KART.CtFlyout:IsShown(), "Settings reopens the flyout after X")
    As(function() KART.ShowTab(4) end)
    T.eq(KART.CtFlyout:IsShown(), false, "switching away from Co-Tank hides the flyout")
    me.env.KART_Settings.ctModuleEnabled = false
end

-- The settings search ------------------------------------------------------------------------------
do
    local index = As(KART.BuildSearchIndex)
    T.truthy(#index >= 20, "the search index finds the settings widgets")

    local withTab, withWidget = 0, 0
    for _, e in ipairs(index) do
        if e.tabIndex then withTab = withTab + 1 end
        if e.widget then withWidget = withWidget + 1 end
    end
    T.eq(withTab, #index, "every entry knows which tab it lives on")
    T.eq(withWidget, #index, "and which widget to jump to -- an entry missing either cannot be used")

    -- Jumping is what the result rows do, and it must land on the entry's own tab.
    local target
    for _, e in ipairs(index) do if e.tabIndex ~= 1 then target = e break end end
    if target then
        As(function() KART.ShowTab(1) end)
        As(function() KART.JumpToSearchResult(target) end)
        T.eq(KART.CurrentTab, target.tabIndex, "a search result switches to the tab it belongs to")
    end

    local lootHit
    for _, e in ipairs(index) do
        if e.tabIndex == 5 then lootHit = e break end
    end
    T.truthy(lootHit, "a loot option is in the search index")
    for _, e in ipairs(index) do
        T.truthy(e.text:find("%a"), "a bare row number is no search result: " .. e.text)
    end
    if lootHit then
        As(function() KART.ShowTab(4) end)
        As(function() KART.JumpToSearchResult(lootHit) end)
        T.eq(KART.CurrentTab, 5, "a loot search hit switches to the Loot tab")
        local RC = KART.RC
        for tab, label in ipairs({ RC.CbAutoPass.text, RC.RulesLabel, RC.NoteLabel }) do
            local hit
            for _, e in ipairs(index) do if e.widget == label then hit = e end end
            T.truthy(hit, "the label of loot tab " .. tab .. " is searchable")
            As(function()
                RC.ShowLootTab(tab % 3 + 1)
                KART.JumpToSearchResult(hit)
            end)
            T.eq(RC.lootTab, tab, "the hit opens loot tab " .. tab)
        end
        -- The Co-Tank page has tabs too, and a menu is found by its name.
        for tab, widget in ipairs({ KART.CbCtLock.text, KART.CbCtTauntButton.text, KART.BtnCtSwapFont }) do
            local hit
            for _, e in ipairs(index) do if e.widget == widget then hit = e end end
            T.truthy(hit, "Co-Tank tab " .. tab .. " is searchable")
            As(function()
                KART.SubTabs[6].Show(tab % 3 + 1)
                KART.JumpToSearchResult(hit)
            end)
            T.eq(KART.CurrentTab, 6, "the hit opens the Co-Tank page")
            T.eq(KART.SubTabs[6].current, tab, "and its tab " .. tab)
        end
        As(function()
            RC.ShowLootTab(1)
            KART.JumpToSearchResult({ tabIndex = 5, widget = RC.PathReason })
        end)
        T.eq(RC.lootTab, 2, "a hit in the shared line leaves the personal tab")
    end
end

-- The three context menus in this file -----------------------------------------------------------
-- MenuUtil.CreateContextMenu was an empty stub until now, so the function that builds a menu's
-- entries had never run: none of these three had ever been opened by the suite.
do
    -- Profiles. The empty case is a real one -- a fresh install has none -- and it must say so
    -- rather than opening a menu with nothing in it.
    me.env.KART_Profiles = {}
    As(function() KART.BtnProfile:GetScript("OnClick")(KART.BtnProfile) end)
    T.eq(#KARTTEST.MenuLabels(), 1, "with no profiles saved the menu holds a single entry")
    T.truthy(not As(function() return KARTTEST.ClickMenu(KART.L.PROFILE_NONE_SAVED) end),
        "and it is inert, so there is nothing to click that could not work")
end

do
    me.env.KART_Profiles = {
        raid   = { pullTimerDuration = 42 },
        solo   = { pullTimerDuration = 7 },
        alltag = { pullTimerDuration = 21 },
    }
    As(function() KART.BtnProfile:GetScript("OnClick")(KART.BtnProfile) end)
    local labels = KARTTEST.MenuLabels()
    T.eq(#labels, 3, "every saved profile is listed")
    T.eq(labels[1] .. "," .. labels[2] .. "," .. labels[3], "alltag,raid,solo",
        "sorted, so the same profile is in the same place every time it is opened")

    T.truthy(As(function() return KARTTEST.ClickMenu("raid") end), "picking one loads it")
    T.eq(me.env.KART_Settings.pullTimerDuration, 42, "the settings it stored are in force")
    T.eq(me.env.KART_Settings.activeProfile, "raid", "and it is recorded as the active one")
    T.eq(KART.BtnProfile.text:GetText(), KART.L.LABEL_PROFILE .. ": raid",
        "with the button naming it rather than still saying none")
end

do
    -- Language. The only menu entry in the addon that reloads the UI, which is a thing to do to
    -- somebody mid-raid -- so it must at least do it for a language that actually changed.
    local before = KARTTEST.reloads
    As(function() KART.BtnLang:GetScript("OnClick")(KART.BtnLang) end)
    T.eq(#KARTTEST.MenuLabels(), 3, "the language menu offers auto and the two locales")

    T.truthy(As(function() return KARTTEST.ClickMenu(KART.L.LANG_DE) end), "picking German is possible")
    T.eq(me.env.KART_Settings.language, "deDE", "which is what gets stored")
    T.eq(KARTTEST.reloads, before + 1, "and the reload that applies it happens")
    me.env.KART_Settings.language = "Auto"
end

do
    -- Fonts. Without LibSharedMedia there is exactly one, and it used to be a dead entry that set
    -- nothing -- picking the only font available has to still apply it.
    As(function() KART.BtnFont:GetScript("OnClick")(KART.BtnFont) end)
    local labels = KARTTEST.MenuLabels()
    T.truthy(#labels > 0, "the font menu is never empty")
    T.truthy(As(function() return KARTTEST.ClickMenu(labels[1]) end), "and its entries are clickable")
    T.eq(me.env.KART_Settings.fontName, labels[1], "picking one stores it")
    T.eq(KART.BtnFont.text:GetText(), KART.L.LABEL_FONT .. ": " .. labels[1],
        "and the button says which font is in use")
end

-- Module chips -------------------------------------------------------------------------------------
do
    As(function()
        me.env.KART_Settings.showRaidleadBar = true
        me.env.KART_Settings.bcModuleEnabled = false
        me.env.KART_Settings.ctModuleEnabled = true
        me.env.KART_Settings.autoModuleEnabled = true
        me.env.KART_Settings.wuModuleEnabled = false
        me.env.KART_Settings.ntModuleEnabled = false
        KART.RefreshModuleChips()
    end)
    T.eq(KART.BtnRaidlead.chip:GetText(), "ON", "raidlead chip reflects showRaidleadBar")
    T.eq(KART.BtnBuffCheck.chip:GetText(), "OFF", "buff check chip reflects bcModuleEnabled")
    T.eq(KART.BtnCoTank.chip:GetText(), "ON", "co-tank chip reflects ctModuleEnabled")
    T.eq(KART.BtnPromote.chip:GetText(), "ON", "automation chip reflects autoModuleEnabled")
    T.eq(KART.BtnNotes.chip:GetText(), "OFF", "notes chip reflects ntModuleEnabled")
    T.is_nil(KART.BtnSettings.chip, "settings tab has no chip")
    T.truthy(KART.CbWuModule, "the Invite checkbox exists")
    T.eq(KART.CbWuModule:GetParent():GetParent():GetParent(), KART.NotesPanel,
        "and sits on a tab of the Notes panel")
end

-- Invite channel chips are built at SettingsUI file load, before Core.lua's ADDON_LOADED
-- creates KART_Settings. Refresh must no-op then, the same way KAUI ResolveStore defers.
do
    local saved = me.env.KART_Settings
    me.env.KART_Settings = nil
    local ok, err = pcall(function()
        for _, chip in ipairs(KART.InviteChannelChips) do chip:Refresh() end
        if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end
    end)
    me.env.KART_Settings = saved
    T.truthy(ok, "invite chips refresh before ADDON_LOADED: " .. tostring(err))
    T.truthy(#KART.InviteChannelChips == 4, "four invite channel chips exist")
    T.truthy(KART.BtnGuildInvite, "the guild-rank invite button exists")
    T.eq(KART.BtnGuildInvite:GetParent(), KART.GuildInviteCard,
        "and sits on the guild-invite card")
end

do
    -- Swap-line color preview and sound chips paint at file load, before ADDON_LOADED.
    -- Taunt Alert color preview does the same via CtAlert().
    local saved = me.env.KART_Settings
    me.env.KART_Settings = nil
    local ok, err = pcall(function()
        RaidSim.As(me, function()
            if KART.RefreshSwapSoundChips then KART.RefreshSwapSoundChips() end
        end)
    end)
    me.env.KART_Settings = saved
    T.truthy(ok, "swap-line chips refresh before ADDON_LOADED: " .. tostring(err))
end

do
    -- On vs off has to survive the mouse leaving: CreateModernButton's default OnLeave paints
    -- resting gray, which made every chip look off.
    As(function()
        me.env.KART_Settings.inviteChannels = {
            WHISPER = true, BN = false, GUILD = false, OFFICER = false,
        }
        for _, chip in ipairs(KART.InviteChannelChips) do chip:Refresh() end
    end)
    local onChip, offChip = KART.InviteChannelChips[1], KART.InviteChannelChips[2]
    local onR, onG, onB = onChip:GetBackdropBorderColor()
    local offR, offG, offB = offChip:GetBackdropBorderColor()
    T.truthy(onR ~= offR or onG ~= offG or onB ~= offB,
        "an on invite chip uses a different border than an off chip")
    As(function() onChip:GetScript("OnLeave")(onChip) end)
    local stayR, stayG, stayB = onChip:GetBackdropBorderColor()
    T.eq(stayR, onR, "leaving an on chip keeps the on border")
    T.eq(stayG, onG, "leaving an on chip keeps the on border")
    T.eq(stayB, onB, "leaving an on chip keeps the on border")
end

do
    -- The chat-announce card (filter chips + announce checkbox) was replaced by the taunt-alert
    -- look card; both are gone from the Co-Tank settings tab now.
    T.eq(KART.CbCtTauntOnlyGroup, nil, "announce filter chips are gone")
    T.eq(KART.CbCtTauntAnnounce, nil, "announce checkbox is gone")
end

-- Keybinds -----------------------------------------------------------------------------------------
-- Recording a key is a small dialog with one rule in it that is not obvious: the key is TAKEN from
-- whoever held it. KART.ApplyKeybinds sets one override per action in list order, so two actions
-- sharing a binding meant the later one simply won while the earlier button went on displaying a key
-- that did nothing.
do
    local S = me.env.KART_Settings
    S.keybinds = {}
    KARTTEST.modifiers = {}

    local function Record(actionKey, key)
        local btn = KART.KeybindButtons[actionKey]
        As(function() btn:GetScript("OnClick")(btn, "LeftButton") end)
        As(function() KART.KeybindListener:GetScript("OnKeyDown")(KART.KeybindListener, key) end)
        return btn
    end

    local ready = Record("readyCheck", "F1")
    T.eq(S.keybinds.readyCheck, "F1", "a pressed key is stored against the action being recorded")
    T.eq(ready.text:GetText(), "F1", "and shown on its button")

    -- Modifiers are read at the moment the key lands, not from the key name -- and they go on in
    -- Blizzard's own order (ALT-CTRL-SHIFT-KEY), which is what SetOverrideBindingClick is given.
    KARTTEST.modifiers = { shift = true, alt = true }
    Record("pullTimer", "F2")
    T.eq(S.keybinds.pullTimer, "ALT-SHIFT-F2", "held modifiers become part of the binding")
    KARTTEST.modifiers = {}

    -- The rule: the same key on a second action takes it off the first.
    local pull = Record("pullTimer", "F1")
    T.eq(S.keybinds.pullTimer, "F1", "the second action gets the key")
    T.eq(S.keybinds.readyCheck, nil, "and the first no longer holds it")
    T.eq(ready.text:GetText(), KART.L.KB_NOT_BOUND,
        "with its button saying so, rather than displaying a key that would do nothing")
    T.truthy(pull ~= nil)

    -- Right-click clears, which is the only way back to unbound.
    As(function() pull:GetScript("OnClick")(pull, "RightButton") end)
    T.eq(S.keybinds.pullTimer, nil, "right-clicking a binding removes it")
    T.eq(pull.text:GetText(), KART.L.KB_NOT_BOUND, "and the button says it is unbound")
end

do
    -- Escape leaves the previous binding alone, and a bare modifier press is not a key.
    local S = me.env.KART_Settings
    S.keybinds = { readyCheck = "F5" }
    local btn = KART.KeybindButtons.readyCheck
    As(function() btn:GetScript("OnClick")(btn, "LeftButton") end)
    As(function() KART.KeybindListener:GetScript("OnKeyDown")(KART.KeybindListener, "LSHIFT") end)
    T.eq(S.keybinds.readyCheck, "F5", "holding a modifier alone does not end the recording")
    As(function() KART.KeybindListener:GetScript("OnKeyDown")(KART.KeybindListener, "ESCAPE") end)
    T.eq(S.keybinds.readyCheck, "F5", "and escape leaves the old binding in place")
end

-- Reset --------------------------------------------------------------------------------------------
-- The one control here that cannot be undone. It wipes KART_Settings and rebuilds it from defaults.
do
    local S = me.env.KART_Settings
    S.pullTimerDuration = 99
    S.inviteKeywords = "meins"
    S.minimap.hide = true
    S.kartCouncilActive = true
    local liveSheet = { council = true, distributor = "Player-1-A" }
    S.lcSheet = liveSheet
    local minimapTable = S.minimap
    local before = KARTTEST.reloads

    -- Through the button, not by calling the handler: the confirmation IS the feature here, and a
    -- reset that could be reached without it would be the finding.
    As(function() KART.BtnReset:GetScript("OnClick")(KART.BtnReset) end)
    T.eq(#KARTTEST.popups, 1, "the reset asks before it wipes anything")
    T.eq(me.env.KART_Settings.pullTimerDuration, 99, "and changes nothing until it is answered")
    T.truthy(As(function() return KARTTEST.AcceptPopup("KART_RESET_CONFIRM") end),
        "and the confirmation is answerable")

    T.eq(KART.Defaults.ntModuleEnabled, false, "Notes is off until you turn it on")
    T.eq(me.env.KART_Settings.pullTimerDuration, KART.Defaults.pullTimerDuration,
        "a changed setting is back at its default")
    T.eq(me.env.KART_Settings.inviteKeywords, KART.Defaults.inviteKeywords,
        "and so is a typed one")
    T.eq(KARTTEST.reloads, before + 1, "and the window is reloaded to redraw every widget")
    T.eq(KART.Defaults.kartCouncilActive, false, "the default council switch stays off")
    T.eq(me.env.KART_Settings.kartCouncilActive, true,
        "reset keeps the council switch this character already had")
    T.eq(me.env.KART_Settings.lcSheet and me.env.KART_Settings.lcSheet.council, true,
        "reset keeps the sheet")
    T.eq(me.env.KART_Settings.lcSheet and me.env.KART_Settings.lcSheet.distributor, "Player-1-A",
        "reset keeps the distributor")
    T.truthy(me.env.KART_Settings.lcSheet ~= liveSheet, "the kept sheet is a copy")

    -- Deep-copied, not shared: a shallow copy would hand KART.Defaults' own nested table to
    -- KART_Settings, and the next thing the player toggled would edit the defaults themselves --
    -- so the reset after that would restore whatever they had just set.
    T.truthy(me.env.KART_Settings.minimap ~= KART.Defaults.minimap,
        "nested tables are copied rather than shared with the defaults")
    me.env.KART_Settings.minimap.hide = true
    T.truthy(not KART.Defaults.minimap.hide, "so editing them afterwards cannot reach the defaults")
    T.truthy(me.env.KART_Settings.minimap ~= minimapTable, "and the old table is genuinely replaced")
end

-- Tonight strip: three glance fields on the main window, no extra tab.
do
    T.truthy(KART.StatusStrip, "the main window has a status strip")
    T.truthy(KART.StatusStrip.raidValue and KART.StatusStrip.flaskValue and KART.StatusStrip.rcValue,
        "with raid, flask/food and RC cells")
    As(function() KART.RefreshStatusStrip() end)
    T.eq(KART.StatusStrip.raidValue:GetText(), "—",
        "no WoWUtils boss list is a dash, not 0/0")

    -- Flask and food are counted for a group. Alone a green 0 would claim they are up.
    local inGroup = rawget(me.env, "IsInGroup")
    As(function()
        me.env.IsInGroup = function() return false end
        KART.RefreshStatusStrip()
        T.eq(KART.StatusStrip.flaskValue:GetText(), "—", "alone the flask and food cell is a dash")
        me.env.IsInGroup = function() return true end
        KART.RefreshStatusStrip()
        T.truthy(tonumber(KART.StatusStrip.flaskValue:GetText()), "in a group it is a number")
        me.env.IsInGroup = inGroup
    end)
end

do
    As(function()
        KART.WU.bosses = {}
        KART.WU.ParseImport(
            "EncounterID:1;Difficulty:Mythic;Name:Test\n"
            .. "invitelist:Bramor-TarrenMill,Alric-TarrenMill,Ghost-SomeRealm;\n")
        local present, total = KART.WU.GroupPresenceForBoss(1)
        T.eq(total, 3, "the boss list is the denominator")
        T.eq(present, 2, "Bramor and Alric are already in the raid")
        KART.RefreshStatusStrip()
        T.eq(KART.StatusStrip.raidValue:GetText(), "2/3", "the strip shows present/total")
        KART.WU.ResetBosses()
    end)
end

-- Changelog popup: WoW frames cannot be destroyed. Rebuilding the scroll child (and every
-- FontString/Texture on it) each open leaks for the rest of the session.
do
    As(function()
        local orig = _G.CreateFrame
        local n = 0
        _G.CreateFrame = function(...)
            n = n + 1
            return orig(...)
        end
        KART.ShowChangelogPopup()
        local afterFirst = n
        local child = KART.changelogPopup.scrollChild
        KART.changelogPopup:Hide()
        KART.ShowChangelogPopup()
        _G.CreateFrame = orig
        T.eq(KART.changelogPopup.scrollChild, child,
            "reopening changelog keeps the same scroll child")
        T.eq(n, afterFirst, "and creates no further frames, fontstrings or textures")
    end)
end


-- A long bold lead with a note behind it wraps inside the popup, and the note
-- goes below. A short lead after it is measured without the old box.
do
    As(function()
        local entries = KART.ActiveChangelog()[1].entries
        local long = "**" .. ("long lead "):rep(12) .. "end.** The note."
        table.insert(entries, 1, long)
        KART.ShowChangelogPopup()
        local child = KART.changelogPopup.scrollChild
        local lead = child.kartFS[2]
        T.truthy(lead:GetText():find("long lead", 1, true), "the second line is the long lead")
        T.truthy(lead:GetWidth() > 0 and lead:GetWidth() <= child:GetWidth(), "a long lead stays inside the popup")
        T.eq(lead:CanWordWrap(), true, "and wraps")
        entries[1] = "**Short.** The note."
        KART.ShowChangelogPopup()
        T.eq(lead:GetText():find("Short.", 1, true) ~= nil, true, "the same line is used again")
        T.eq(lead:CanWordWrap(), false, "a short lead stays on one line")
        T.eq(lead:GetWidth() >= lead:GetUnboundedStringWidth() or lead:GetWidth() == 0, true,
            "and is not cut to an older box")
        table.remove(entries, 1)
        KART.ShowChangelogPopup()
        KART.changelogPopup:Hide()
    end)
end

-- Forever has no secret values and filters its own taunt before the Lua sound.
-- A Forever load of the Co-Tank tab hides the secret preview switch and drops
-- the own-taunt sentence from the sound tooltip. Reloaded as retail afterwards.
do
    local function LoadCoTankTab(forever)
        RaidSim.As(me, function()
            KART.IS_FOREVER = forever
            local chunk = assert(loadstring(assert(io.open("CoTankSettings.lua", "r")):read("*a"),
                "@CoTankSettings.lua"))
            setfenv(chunk, me.env)
            chunk("KeineAhnungRaidTools", KART)
            KART.IS_FOREVER = nil
        end)
    end
    LoadCoTankTab(true)
    T.eq(KART.CbCtPreviewSecrets:IsShown(), false, "Forever hides the secret preview switch")
    T.truthy(KART.CbCtAlertSound:IsShown(), "Forever keeps the taunt sound switch")
    local L = KART.L
    T.truthy(L.DESC_CT_ALERT_SOUND_FOREVER, "Forever has its own sound tooltip")
    T.eq(KART.CbCtAlertSound.tooltipText, L.DESC_CT_ALERT_SOUND_FOREVER,
        "the Forever sound tooltip leaves out your own taunt")
    LoadCoTankTab(nil)
    T.truthy(KART.CbCtPreviewSecrets:IsShown(), "retail shows the secret preview switch")
    T.eq(KART.CbCtAlertSound.tooltipText, L.DESC_CT_ALERT_SOUND,
        "the retail sound tooltip names your own taunt")
end
