local addonName, KART = ...

local KAUI = LibStub("KAUI-1.0")
KART.UI = KAUI:NewNamespace("KART")
-- Popup artwork lives in this addon's own folder, so the path is supplied here rather than
-- hardcoded in the library -- see KAUI-1.0's ApplyPopupArtwork for what happens if it's unset.
KART.UI.popupArtworkPath = "Interface\\AddOns\\KeineAhnungRaidTools\\media\\backgrounds\\kart-popup-bg-dark.png"

-- KART.L itself is a STABLE table — its reference must never be replaced, only its values
-- swapped (files capture `local L = KART.L` at load time and keep that reference). Locale
-- refreshers (functions that re-apply static UI text once the saved language is known) are
-- registered via KART.UI:RegisterLocaleRefresher; Core.lua runs them once at ADDON_LOADED,
-- right after the locale values are copied into KART.L.
KART.L = KART.L or {}
KART.UI.localeTable = function() return KART.L end

-- Checkboxes and sliders are built at file load, before Core.lua's ADDON_LOADED handler
-- has created KART_Settings. Passing the table itself would freeze each widget onto nil.
-- Callers pass this function as `store`, so KAUI resolves the current global at click/drag
-- time rather than capturing it at build time (see ResolveStore in KAUI-1.0.lua).
function KART.SettingsStore() return KART_Settings end

-- Paints widgets from KART_Settings. Each owner builds a settingsMap of
-- `settingsMap[<widget>] = "<key>"`; Core fans out after load and profile switch.
function KART.ApplySettingsMap(settingsMap)
    local settings = KART_Settings
    if not settings or not settingsMap then return end
    for widget, key in pairs(settingsMap) do
        if widget.SetChecked then widget:SetChecked(settings[key])
        elseif widget.SetValue then widget:SetValue(settings[key])
        elseif widget.SetText then widget:SetText(settings[key]) end
    end
end

-- Files that load before Core.lua register here, at file load. Core.lua only
-- dispatches the five hooks. Registering the same name again replaces that
-- entry, so a second load does not run the hook twice.
function KART.RegisterModule(name, hooks)
    local list = KART._modules
    if not list then
        list = {}
        KART._modules = list
    end
    for i = 1, #list do
        if list[i].name == name then
            list[i].hooks = hooks
            return
        end
    end
    list[#list + 1] = { name = name, hooks = hooks }
end

-- =====================================================================
--  Reading another unit's group standing, on a client that may refuse to say
-- =====================================================================
-- 12.1 makes a number of unit APIs return SECRET values when the unit's identity is secret, and
-- UnitIsGroupLeader and UnitIsGroupAssistant are on that list (docs/BACKLOG-12.1.md, P4). A secret
-- used in an `if` raises an error -- so on a client where that happens, the handler doing the asking
-- dies rather than answering wrong.
--
-- Which handlers: loot-history permission (LootHistoryRC), auto-promote (GroupLogic), and the
-- addon-update nag (PeerVersions). An error in those is not a cosmetic loss; it is that path
-- stopping with a Lua error where a decision should have been.
--
-- Whether a group member's identity is ever secret to their OWN group is not known and cannot be
-- measured solo, which is why this is written before the answer rather than after: the cost of being
-- wrong the other way is one pcall per call.
--
-- "Cannot tell" deliberately does NOT mean "no". Answering false would take the lootmaster's
-- authority away at the exact moment combat starts, which is the same outage with a quieter cause.
-- The last answer this client actually got is used instead -- leadership does not change during a
-- pull, and the cache is dropped whenever the roster does (KART.ForgetUnitStanding, called from
-- Core.lua's GROUP_ROSTER_UPDATE), so a stale token can never answer for a new occupant.
local unitLeads, unitAssists = {}, {}

function KART.ForgetUnitStanding()
    wipe(unitLeads)
    wipe(unitAssists)
end

-- pcall, and then a type check rather than a comparison: `value == true` is itself the operation a
-- secret refuses, so the answer has to be shown to be an ordinary boolean before it is used at all.
local function readStanding(fn, unit, cache)
    local ok, value = pcall(fn, unit)
    if ok and type(value) == "boolean" then
        cache[unit] = value
        return value
    end
    local last = cache[unit]
    if last ~= nil then return last end
    return false
end

function KART.UnitLeads(unit)
    if not unit then return false end
    return readStanding(UnitIsGroupLeader, unit, unitLeads)
end

function KART.UnitAssists(unit)
    if not unit then return false end
    return readStanding(UnitIsGroupAssistant, unit, unitAssists)
end

-- Standardeinstellungen
KART.Defaults = {
    inviteKeywords = "inv;+;invite",
    inviteChannels = { WHISPER = true, BN = true, GUILD = false, OFFICER = false },
    inviteGuildRanks = {},
    promoteNames = "",
    showRaidleadBar = false,
    autoModuleEnabled = true,
    wuModuleEnabled = true,
    lockRaidleadBar = false,
    autoHideRaidleadBar = false,
    autoHideRaidleadBarCombat = false,
    hideBlizzardRaidManager = false,
    rlBarFrameStrata = 4, -- index into KART.StrataLevels; own slider, not frameStrata
    rlBarYieldToMap = true, -- drop the bar under WorldMapFrame while the map is open
    rlBarScale = 100, -- whole-bar scale in percent
    rlBarButtonSize = 22,
    rlBarAlpha = 100, -- whole-bar opacity in percent
    rlBarBgAlpha = 80, -- bar backdrop opacity in percent (buttons keep their own backdrop)
    pullTimerDuration = 10,
    rcReasonDialog = true,
    kartCouncilActive = false, -- false keeps the RC companion as the loot path
    lcAutoPass = true, -- personal; the settings checkbox writes only this
    lcVoteMin = false, -- vote window starts open; /kart council resetpos clears it
    lcPanelMin = false,
    lcTradeMin = false,
    lcHistoryMin = false, -- history bar; only the minimize button writes it
    lcAutoSendSheet = true, -- personal; not part of the raid sheet
    breakShowImages = false, -- starter flag on BRK; default off so public installs do not show guild memes
    keybinds = {}, -- filled per-action at runtime (see KART.ApplyKeybinds); nil fields in a table literal are a no-op anyway
    bcModuleEnabled = false,
    ctModuleEnabled = false,
    ntModuleEnabled = false, -- Notes stays off until the player turns it on
    ntOperatorName = "",
    ntOrderByInstance = {},
    ntCursor = 0,
    ntLastVisit = 0,
    ntGeneration = 0,
    ntEditor = "",
    ntChecksum = "",
    ntMapId = 0,
    ntDiff = 0,
    ct = {
        schemaVersion = 4,
        -- position
        point = "CENTER", relativePoint = "CENTER", x = 0, y = 200,
        locked = true,
        testMode = false,
        onlyInGroup = true,
        onlyInInstance = true,
        -- row
        width = 220, height = 36, scale = 1,
        healthColor = "class", -- "class" | "custom" | "health"
        healthCustom = { r = 0.2, g = 0.8, b = 0.2 },
        healthHigh = { r = 0.2, g = 0.8, b = 0.2 },
        healthMid  = { r = 0.9, g = 0.8, b = 0.2 },
        healthLow  = { r = 0.8, g = 0.2, b = 0.2 },
        healthFill = "right", -- "right" | "left" | "up" | "down"
        healthTexture = "Interface\\TargetingFrame\\UI-StatusBar",
        gradient = false,
        gradientFrom = { r = 0.2, g = 0.8, b = 0.2 },
        gradientTo = { r = 0.8, g = 0.2, b = 0.2 },
        healthAlpha = 1, trackAlpha = 0.4,
        bgColor = { r = 0.06, g = 0.07, b = 0.08 },
        bgAlpha = 0.92,
        borderSize = 1,
        borderColor = { r = 0, g = 0, b = 0 },
        absorbShow = true, healAbsorbShow = true,
        absorbColor = { r = 0.4, g = 0.85, b = 0.85 },
        absorbAlpha = 0.7,
        healAbsorbColor = { r = 0.6, g = 0.2, b = 0.8 },
        healAbsorbAlpha = 0.7,
        nameMaxLength = 12,
        healthText = "both", -- "percent" | "current" | "both" | "deficit"
        nameStyle = {
            show = true, size = 0, classColor = false, outline = "OUTLINE",
            anchor = "LEFT", x = 6, y = 0,
            color = { r = 1, g = 1, b = 1 },
        },
        healthStyle = {
            show = true, size = 0, classColor = false, outline = "OUTLINE",
            anchor = "RIGHT", x = -6, y = 0,
            color = { r = 1, g = 1, b = 1 },
        },
        rangeFade = true,
        rangeAlpha = 0.4,
        deadFade = 0.35,
        offlineFade = 0.35,
        targetBorder = {
            show = false, size = 2,
            color = { r = 1, g = 0.85, b = 0.2 },
        },
        -- strips: show, max, size, spacing, perRow, anchor, growth, x, y, chrome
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
        taunt = {
            channels = {
                WHISPER = true, GROUP = false, RAID_WARNING = false,
                SAY = false, YELL = false,
            },
            ask = "%n, please taunt!",
            button = false,
            buttonOnlyInGroup = true,
            buttonOnlyInRaid = false,
            size = 44,
            locked = true,
            point = "CENTER", relativePoint = "CENTER", x = 80, y = 200,
            swapLine = {
                enabled = true,
                fontSize = 24,
                duration = 3,
                outline = true,
                sound = "off",
                testMode = false,
                fontName = nil,
                color = { r = 1, g = 0.82, b = 0 },
                point = "CENTER", relativePoint = "CENTER", x = 0, y = 120,
            },
            alert = {
                enabled = false,
                fontSize = 48,
                duration = 3,
                outline = true,
                testMode = false,
                hideOwn = true,
                fontName = nil,
                color = { r = 1, g = 0.82, b = 0 },
                point = "CENTER", relativePoint = "CENTER", x = 0, y = 160,
            },
        },
        -- Missing keys fill in through MergeDefaults. No schema bump.
        aggro = {
            enabled = false,
            fontSize = 32,
            point = "CENTER", relativePoint = "CENTER", x = 0, y = 260,
        },
    },
    showBuffCheck = false,
    buffCheckAlpha = 90,
    bcCombatDelay = 2,
    grayOffline = true,
    minimap = {},
    showMinimapIcon = true,
    autoConvertToRaid = false,
    menuFontSize = 11,
    contentFontSize = 12,
    bgAlpha = 85,
    uiScale = 110, -- whole-window scale in percent (PNG-artwork window is not freely resizable)
    lcHistoryScale = 100, -- loot history window scale in percent
    fontName = "Friz Quadrata",
    accentR = 0, accentG = 60, accentB = 100,
    language = "Auto",
    rcCouncilMembers = "",
    rcCouncilMigrated = false,
    rcShowNickNames = true,
    rcShowOwedReminder = true,
    wuImportText = "",
    frameStrata = 4, -- index into KART.StrataLevels (4 = HIGH)
    autoLogEnabled = false,
    autoLogRaidLFR = false,
    autoLogRaidNormal = false,
    autoLogRaidHeroic = false,
    autoLogRaidMythic = false,
    autoLogMythicPlus = false,
    autoLogMinKey = 2,
    autoLogDungeons = false,
    autoLogDelves = false,
    autoLogOwned = false, -- hidden: whether the addon (not the player) started the current combat log
}

-- Ordered list of WoW frame strata a KART window may sit on, kept here (rather than only inside
-- KAUI-1.0's own copy) purely so the settings-tab strata slider (SettingsUI.lua) has a name list
-- and count to build its range and value display from. The raidlead bar has its own
-- `rlBarFrameStrata` slider and is not in these registries. The strata registries and the apply/
-- register logic itself live in KAUI-1.0 now; see KART.UI:RegisterStrataFrame et al.
KART.StrataLevels = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG" }
-- What the layer sliders show. The saved value is still an index into StrataLevels;
-- Blizzard's long names do not fit the box that keeps the track as wide as the numeric sliders.
KART.StrataLevelShort = { "BG", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULL", "FS+D" }
function KART.StrataSliderLabel(index)
    index = math.floor(tonumber(index) or 0)
    return KART.StrataLevelShort[index] or KART.StrataLevels[index] or ""
end

-- Fixed status colors used by the addon's own remaining UI code (BuffChecker gear-check
-- indicators). Kept as plain data (no frame references) so KART.UpdateStyles() and callers can
-- read them fresh on every settings change without caching stale colors. Corner radii, font
-- path, accent color and the widget factories all moved to KAUI-1.0.
KART.SUCCESS = {0.35, 0.75, 0.35}
KART.WARNING = {0.90, 0.70, 0.20}
KART.DANGER  = {0.85, 0.30, 0.30}

-- Keybind action list: shared between ApplyKeybinds and the settings-tab bind UI so both
-- stay in sync with a single source of truth for which 4 actions are bindable. Lives in
-- Utils.lua (rather than RaidleadBarTools.lua where ApplyKeybinds is defined) because it loads
-- before SettingsUI.lua, which reads it at file-load time to build the keybind settings card.
KART.KeybindActions = {
    { key = "readyCheck", button = "KART_RL_ReadyCheckBtn" },
    { key = "clearWorldMarkers", button = "KART_RL_ClearWorldMarkersBtn" },
    { key = "pullTimer", button = "KART_RL_PullTimerBtn" },
    { key = "buffCheckToggle", button = "KART_RL_BuffCheckToggleBtn" },
}
