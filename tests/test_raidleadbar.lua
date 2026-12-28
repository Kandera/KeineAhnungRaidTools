-- The raidlead bar: when it is on screen, and -- the part that reaches outside itself -- when its
-- keys stop being hijacked.
--
-- The bindings are OVERRIDE bindings. They outrank the player's own keybinds for the whole session,
-- so a bar that hides without dropping them leaves whatever key it claimed dead for everything else
-- until a reload. That is the one thing in this file that can break something outside it.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local sim = F.NewRaid()
local me = sim.byName.Bramor
local KART = me.KART

RaidSim.As(me, function()
    KART.CreateTabTitle = KART.CreateTabTitle or function() end
    for _, path in ipairs({ "RaidleadBar.lua", "RaidleadBarTools.lua" }) do
        local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
        setfenv(chunk, me.env)
        chunk("KeineAhnungRaidTools", KART)
    end
end)
T.truthy(KART.RaidleadBar, "the raidlead bar builds")
KART.editModeActive = false
function KART.IsEditModeActive() return KART.editModeActive == true end

local function As(fn) return RaidSim.As(me, fn) end
local S = me.env.KART_Settings

-- Visibility -----------------------------------------------------------------------------------
do
    S.showRaidleadBar, S.autoHideRaidleadBar = true, false
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KART.RaidleadBar:IsShown(), "the bar is shown when the setting is on")

    S.showRaidleadBar = false
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(not KART.RaidleadBar:IsShown(), "and hidden when it is off")
end

do
    -- Auto-hide is about being ALONE, not about the setting. In a group it stays up.
    S.showRaidleadBar, S.autoHideRaidleadBar = true, true
    KARTTEST.solo = {}
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KART.RaidleadBar:IsShown(), "auto-hide leaves the bar up while in a group")

    KARTTEST.solo = { [me.unit] = true }
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(not KART.RaidleadBar:IsShown(), "and takes it away once alone")

    KART.editModeActive = true
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KART.RaidleadBar:IsShown(), "edit mode shows the bar even while solo auto-hide is on")
    KART.editModeActive = false
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(not KART.RaidleadBar:IsShown(), "leaving edit mode restores solo auto-hide")
    KARTTEST.solo = {}
    S.autoHideRaidleadBar = false
end

do
    -- The saved position is restored rather than the hard-coded default. A bar that starts hidden
    -- and is shown by this function is the only path that ever applies it.
    S.showRaidleadBar = true
    S.rlBarPoint, S.rlBarRelativePoint, S.rlBarX, S.rlBarY = "BOTTOMLEFT", "BOTTOMLEFT", 120, 240
    As(KART.UpdateRaidleadBarVisibility)
    local point, _, relativePoint, x, y = KART.RaidleadBar:GetPoint()
    T.eq(point, "BOTTOMLEFT", "the bar comes back where it was left")
    T.eq(relativePoint, "BOTTOMLEFT", "anchored the same way")
    T.eq(x, 120, "at the saved offset")
    T.eq(y, 240, "on both axes")
    S.rlBarPoint, S.rlBarRelativePoint, S.rlBarX, S.rlBarY = nil, nil, nil, nil
end

-- Combat ------------------------------------------------------------------------------------------
do
    -- Changing frames in combat is refused by the game, so the function returns early -- and must
    -- leave the bar exactly as it was rather than half-applying anything.
    S.showRaidleadBar = true
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KART.RaidleadBar:IsShown(), "shown before the pull")

    KARTTEST.inCombat = true
    S.showRaidleadBar = false
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KART.RaidleadBar:IsShown(), "a setting changed mid-combat does not touch the frame yet")
    KARTTEST.inCombat = false
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(not KART.RaidleadBar:IsShown(), "and takes effect the moment combat ends")
end

do
    -- Combat auto-hide is a state driver, not a Lua Hide: the marker buttons are secure, so the
    -- early-return above cannot tuck the bar away mid-pull. The driver hides it without that call.
    S.showRaidleadBar, S.autoHideRaidleadBar, S.autoHideRaidleadBarCombat = true, false, true
    KARTTEST.inCombat = false
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KART.RaidleadBar:IsShown(), "combat auto-hide leaves the bar up between pulls")
    T.truthy((KARTTEST.visibilityDrivers[KART.RaidleadBar] or ""):find("[combat]hide", 1, true),
        "by handing visibility to a [combat]hide driver")

    KARTTEST.inCombat = true
    KARTTEST.ApplyVisibilityDrivers()
    T.truthy(not KART.RaidleadBar:IsShown(), "and the driver takes the bar away for the pull")

    KARTTEST.inCombat = false
    KARTTEST.ApplyVisibilityDrivers()
    T.truthy(KART.RaidleadBar:IsShown(), "then brings it back when combat ends")
    S.autoHideRaidleadBarCombat = false
    As(KART.UpdateRaidleadBarVisibility)
end

do
    -- Own slider, not the window-layer setting. The bar used to share RegisterStrataFrame with
    -- every KART window, so turning the general slider also lifted the toolbar over the map.
    S.showRaidleadBar = true
    S.rlBarFrameStrata = 5 -- DIALOG
    S.frameStrata = 4      -- HIGH, the windows' default
    As(KART.UpdateRaidleadBarVisibility)
    T.eq(KART.RaidleadBar:GetFrameStrata(), "DIALOG", "the bar follows its own stratum slider")
    As(function() KART.UI:ApplyFrameStrata() end)
    T.eq(KART.RaidleadBar:GetFrameStrata(), "DIALOG", "and the window-layer setting does not drag it along")

    me.env.WorldMapFrame = CreateFrame("Frame")
    me.env.WorldMapFrame:Hide()
    S.rlBarYieldToMap = true
    As(KART.UpdateRaidleadBarVisibility)
    me.env.WorldMapFrame:Show()
    T.eq(KART.RaidleadBar:GetFrameStrata(), "DIALOG",
        "OnShow does not SetFrameStrata on Blizzard's ShowUIPanel stack")
    KARTTEST.AdvanceTime(0)
    T.eq(KART.RaidleadBar:GetFrameStrata(), "LOW", "the bar sits under the world map on the next tick")
    me.env.WorldMapFrame:Hide()
    KARTTEST.AdvanceTime(0)
    T.eq(KART.RaidleadBar:GetFrameStrata(), "DIALOG", "and returns to the bar's own slider, not the window layer")

    S.rlBarYieldToMap = false
    As(KART.UpdateRaidleadBarVisibility)
    me.env.WorldMapFrame:Show()
    KARTTEST.AdvanceTime(0)
    T.eq(KART.RaidleadBar:GetFrameStrata(), "DIALOG", "turning the map switch off keeps the bar's own layer")
    me.env.WorldMapFrame:Hide()
    me.env.WorldMapFrame = nil
    S.rlBarYieldToMap = true
    S.rlBarFrameStrata = 4
end

-- Override bindings, which outlive the bar ----------------------------------------------------------
do
    S.showRaidleadBar = true
    S.keybinds = { readyCheck = "F1" }
    As(KART.UpdateRaidleadBarVisibility)
    T.truthy(KARTTEST.overrideBindings[KART.RaidleadBar] ~= nil,
        "a shown bar claims its keys")

    S.showRaidleadBar = false
    As(KART.UpdateRaidleadBarVisibility)
    T.eq(KARTTEST.overrideBindings[KART.RaidleadBar], nil,
        "and a hidden bar gives them back, or the key stays dead for everything else all session")
end

do
    -- Reloading mid-pull: the bindings cannot be set in combat, so the bar flags itself and the
    -- PLAYER_REGEN_ENABLED handler re-applies. Without the flag the keys are silently gone until the
    -- player next changes a bind by hand.
    S.showRaidleadBar = true
    KARTTEST.inCombat = false
    As(KART.UpdateRaidleadBarVisibility)
    KARTTEST.overrideBindings = {}
    KART.keybindsPending = nil

    KARTTEST.inCombat = true
    As(KART.ApplyKeybinds)
    T.truthy(KART.keybindsPending, "in combat the bar records that its keys still need applying")

    KARTTEST.inCombat = false
    As(KART.ApplyKeybinds)
    T.truthy(KARTTEST.overrideBindings[KART.RaidleadBar] ~= nil,
        "and they are applied once combat is over")
end

-- Both click transitions are registered, so the CVar cannot decide whether the bar works ------------
-- P1 (docs/BACKLOG-12.1.md), reported from the 12.1 PTR as "kein Icon mehr auf den Kopf per
-- Raidleadbar", with the whole bar inert: 8 raid markers, 8 world markers, Clear World Markers and
-- Ready Check.
--
-- Blizzard gates a secure click on `(down and useOnKeyDown) or (not down and not useOnKeyDown)`, and
-- for an addon's own button useOnKeyDown comes down to ActionButtonUseKeyDown. Register one
-- transition and half the player base gets the one the gate refuses -- the button hovers, holds
-- correct attributes, and does nothing. Register both and exactly one acts whatever the CVar says,
-- which is also why this cannot bring back the double fire the old line was written against.
--
-- Not a 12.1 break: latent for as long as the down-only line existed. 12.1 only shipped a client
-- where the CVar was not 1.
--
-- Checked against the source, like tests/test_core_wiring.lua checks Core.lua's routing. The harness
-- has no secure-button gate to drive, so a behavioural test here could only assert its own stub.
do
    local src = assert(io.open("RaidleadBar.lua", "r")):read("*a")
    local macroBranch = src:match('SetAttribute%("type", "macro"%).-RegisterForClicks%(([^%)]+)%)')
    T.truthy(macroBranch, "the secure macro branch still registers its clicks in one place")
    T.truthy(macroBranch and macroBranch:find("AnyUp", 1, true)
             and macroBranch:find("AnyDown", 1, true),
        "and registers BOTH transitions, so the CVar cannot decide whether the bar works")
end

-- Right-click on a raid-target button clears the mark on the current target; left-click still
-- places. Same source-check shape as above. Production change that fails this: the raid-target
-- loop going back to a bare "/tm N".
do
    local src = assert(io.open("RaidleadBar.lua", "r")):read("*a")
    local tmLoop = src:match("%-%- Zeile 1: Raid Target Marker.-for i = 1, 8 do(.-)\nend")
    T.truthy(tmLoop, "the raid-target row is still built in one loop")
    T.truthy(tmLoop and tmLoop:find("/tm [btn:1]", 1, true)
             and tmLoop:find("/tm [btn:2] 0", 1, true),
        "left-click places that raid target and right-click clears the target's mark")
end

-- Right-click on a world-marker button clears THAT marker; left-click still places it.
-- Same source-check shape as above: the harness has no secure-button gate to drive.
-- Production change that fails this: the world-marker loop going back to a bare "/wm N".
do
    local src = assert(io.open("RaidleadBar.lua", "r")):read("*a")
    local wmLoop = src:match("%-%- Zeile 2: World Marker.-for i = 1, 8 do(.-)\nend")
    T.truthy(wmLoop, "the world-marker row is still built in one loop")
    T.truthy(wmLoop and wmLoop:find("/wm [btn:1]", 1, true)
             and wmLoop:find("/cwm [btn:2]", 1, true),
        "left-click places that world marker and right-click clears it")
end

-- The combat guard stays inside ApplyKeybinds. The function's first `end` is the hidden-bar
-- return, which sits above the guard, so the match runs through to the tools panel instead.
do
    local tools = assert(io.open("RaidleadBarTools.lua", "r")):read("*a")
    local fn = tools:match("function KART%.ApplyKeybinds%(%)(.-)\nlocal function RestrictPingsLabel")
    T.truthy(fn, "ApplyKeybinds lives in RaidleadBarTools.lua, ahead of the tools panel")
    local clearAt = fn and fn:find("if not InCombatLockdown() then ClearOverrideBindings(rlBar) end", 1, true)
    local guardAt = fn and fn:find("KART.keybindsPending = true", 1, true)
    T.truthy(clearAt and guardAt and clearAt < guardAt,
        "the hidden-bar clear stays before the combat guard, which still flags keybindsPending")
    T.truthy(fn and fn:find("if InCombatLockdown() then", 1, true),
        "the combat guard is still the in-combat branch of ApplyKeybinds")
    local bar = assert(io.open("RaidleadBar.lua", "r")):read("*a")
    T.truthy(not bar:find("function KART.ApplyKeybinds", 1, true),
        "RaidleadBar.lua does not also define ApplyKeybinds")
end

do
    S.showRaidleadBar = true
    S.lockRaidleadBar = true
    KART.editModeActive = false
    local moved = false
    KART.RaidleadBar.StartMoving = function() moved = true end
    As(function() KART.RaidleadBar:GetScript("OnDragStart")(KART.RaidleadBar) end)
    T.truthy(not moved, "a locked bar does not move without edit mode")

    KART.editModeActive = true
    As(function() KART.RaidleadBar:GetScript("OnDragStart")(KART.RaidleadBar) end)
    T.truthy(moved, "edit mode allows dragging a locked bar")
end

-- Layout from button size and stride -----------------------------------------------------------
do
    local m22 = KART.RaidleadBarLayoutMetrics(22)
    T.eq(m22.buttonSize, 22, "default button size")
    T.eq(m22.stride, 24, "stride is button size plus two pixels")
    T.eq(m22.barWidth, 275, "default bar width")
    T.eq(m22.barHeight, 56, "default bar height")
    T.eq(m22.markerX(1), 5, "first marker sits on the left margin")
    T.eq(m22.markerX(8), 5 + 7 * 24, "eighth marker follows the stride")
    T.eq(m22.readyX, 225, "ready check sits after the clear-world-markers gap")
    T.eq(m22.buffX, 249, "buff toggle follows ready check")

    local m30 = KART.RaidleadBarLayoutMetrics(30)
    T.eq(m30.stride, 32, "a larger button grows the stride")
    T.truthy(m30.barWidth > m22.barWidth, "and the bar grows with it")
    T.truthy(m30.barHeight > m22.barHeight, "on both axes")
end

do
    S.showRaidleadBar = true
    S.rlBarButtonSize, S.rlBarScale, S.rlBarAlpha = 28, 120, 60
    As(KART.ApplyRaidleadBarLook)
    T.eq(KART.RaidleadBar:GetWidth(), KART.RaidleadBarLayoutMetrics(28).barWidth, "look apply resizes the bar")
    T.eq(KART.RaidleadBar:GetHeight(), KART.RaidleadBarLayoutMetrics(28).barHeight, "to the computed height")
    T.eq(KART.RaidleadBar:GetScale(), 1.2, "scale comes from settings")
    T.eq(KART.RaidleadBar:GetAlpha(), 0.6, "opacity comes from settings")
    S.rlBarButtonSize, S.rlBarScale, S.rlBarAlpha = 22, 100, 100
    As(KART.ApplyRaidleadBarLook)
end

do
    local m = KART.RaidleadBarLayoutMetrics(22)
    T.eq(m.toolsX, m.buffX, "the extra tools button sits under the buff checker")
end

do
    T.truthy(KART.RlToolsBtn, "the extra tools button is built")
    T.truthy(KART.RlToolsPanel, "and it has a panel")
    T.eq(KART.RlToolsPanel:IsShown(), false, "which starts closed")
    As(function()
        KARTTEST.Click(KART.RlToolsBtn)
    end)
    T.eq(KART.RlToolsPanel:IsShown(), true, "clicking the slot opens the panel")
    As(function()
        KARTTEST.Click(KART.RlToolsBtn)
    end)
    T.eq(KART.RlToolsPanel:IsShown(), false, "and clicking it again closes it")
end

do
    S.showRaidleadBar = true
    S.hideBlizzardRaidManager = false
    CompactRaidFrameManager:Show()
    As(function() KART.ApplyBlizzardRaidManagerVisibility() end)
    T.eq(CompactRaidFrameManager:IsShown(), true, "blizzard raid manager stays up while the hide switch is off")
    S.hideBlizzardRaidManager = true
    As(function() KART.ApplyBlizzardRaidManagerVisibility() end)
    T.eq(CompactRaidFrameManager:IsShown(), false, "and hides when the switch is on")
    S.hideBlizzardRaidManager = false
    As(function() KART.ApplyBlizzardRaidManagerVisibility(true) end)
    T.eq(CompactRaidFrameManager:IsShown(), true, "turning the switch off restores blizzard's own show logic")
end

do
    KARTTEST.rolePolls = 0
    KARTTEST.convertedToParty = nil
    As(function()
        KART.RlToolsPanel:Show()
        KARTTEST.Click(KART.RlRolePollBtn)
    end)
    T.eq(KARTTEST.rolePolls, 1, "role poll button starts a role poll")
    As(function()
        KARTTEST.Click(KART.RlConvertBtn)
    end)
    T.eq(KARTTEST.convertedToParty, true, "convert button turns a raid into a party")
end

-- Pull button: the running countdown, and a click that cancels it --------------------------
do
    S.showRaidleadBar = true
    S.pullTimerDuration = 15
    As(KART.UpdateRaidleadBarVisibility)
    local btn = KART.PullBtn
    T.truthy(btn and btn:IsShown(), "the pull button is on the bar")
    T.eq(btn.pullSwipe and btn.pullSwipe:IsMouseEnabled(), false,
        "the countdown swipe does not take the click")

    local calls = {}
    local result = true
    local saved = C_PartyInfo.DoCountdown
    C_PartyInfo.DoCountdown = function(seconds)
        calls[#calls + 1] = seconds
        return result
    end
    local printed = {}
    me.env.print = function(msg) printed[#printed + 1] = msg end

    local function swipe()
        local child = btn.pullSwipe
        return child and child._cooldown
    end

    As(function() KARTTEST.Click(btn, "LeftButton") end)
    T.eq(calls[#calls], 15, "a left click starts the saved pull length")
    As(function() KARTTEST.Click(btn, "RightButton") end)
    T.eq(calls[#calls], 0, "a right click cancels")

    As(function()
        KARTTEST.FireEvent("START_PLAYER_COUNTDOWN", "Player-1", 8, 10, false, "Bramor")
    end)
    local cd = swipe()
    T.truthy(cd, "a start paints the countdown on the button")
    if cd then
        T.eq(cd.duration, 10, "the swipe lasts the full countdown")
        T.eq(cd.start, GetTime() - 2, "the swipe is already two seconds in")
    end
    local n = #calls
    As(function() KARTTEST.Click(btn, "LeftButton") end)
    T.eq(calls[n + 1], 0, "a left click during the countdown cancels it")

    As(function()
        KARTTEST.FireEvent("CANCEL_PLAYER_COUNTDOWN", "Player-1", false, "Bramor")
    end)
    T.is_nil(swipe(), "a cancel clears the swipe")
    n = #calls
    As(function() KARTTEST.Click(btn, "LeftButton") end)
    T.eq(calls[n + 1], 15, "after the cancel a left click starts again")

    result = false
    printed = {}
    As(function() KARTTEST.Click(btn, "LeftButton") end)
    T.eq(#printed, 1, "a refused start is one line")
    T.eq(printed[1], me.KART.L.RL_PULL_START_FAILED, "a refused start says so")
    T.truthy(type(printed[1]) == "string" and printed[1] ~= "", "a refused start has a sentence")
    printed = {}
    As(function() KARTTEST.Click(btn, "RightButton") end)
    T.eq(#printed, 1, "a refused cancel is one line")
    T.eq(printed[1], me.KART.L.RL_PULL_CANCEL_FAILED, "a refused cancel says so")
    T.truthy(type(printed[1]) == "string" and printed[1] ~= "", "a refused cancel has a sentence")

    result = true
    As(function()
        KARTTEST.FireEvent("CANCEL_PLAYER_COUNTDOWN", "Player-1", false, "Bramor")
    end)
    KARTTEST.secretValues[8] = true
    KARTTEST.secretValues[10] = true
    As(function()
        KARTTEST.FireEvent("START_PLAYER_COUNTDOWN", "Player-1", 8, 10, false, "Bramor")
    end)
    T.is_nil(swipe(), "a secret countdown is not passed to the swipe")
    n = #calls
    As(function() KARTTEST.Click(btn, "LeftButton") end)
    T.eq(calls[n + 1], 0, "a secret countdown still cancels on the next left click")

    KARTTEST.secretValues[8] = nil
    As(function()
        KARTTEST.FireEvent("CANCEL_PLAYER_COUNTDOWN", "Player-1", false, "Bramor")
    end)
    As(function()
        KARTTEST.FireEvent("START_PLAYER_COUNTDOWN", "Player-1", 8, 10, false, "Bramor")
    end)
    cd = swipe()
    T.truthy(cd, "a readable remaining time still swipes")
    if cd then
        T.eq(cd.duration, 8, "that swipe uses the remaining time")
        T.eq(cd.start, GetTime(), "and starts full")
    end
    KARTTEST.secretValues[10] = nil
    As(function()
        KARTTEST.FireEvent("CANCEL_PLAYER_COUNTDOWN", "Player-1", false, "Bramor")
    end)

    if saved then C_PartyInfo.DoCountdown = saved else C_PartyInfo.DoCountdown = nil end
    me.env.print = nil
    S.pullTimerDuration = nil
end

-- A countdown that runs out sends no CANCEL (Timer.lua counts down locally). The button must
-- drop "running" by itself, or the next boss's left click and the pull key both cancel nothing.
do
    S.showRaidleadBar = true
    S.pullTimerDuration = 15
    S.keybinds = { pullTimer = "F5" }
    As(KART.UpdateRaidleadBarVisibility)
    local btn = KART.PullBtn
    local calls = {}
    local saved = C_PartyInfo.DoCountdown
    C_PartyInfo.DoCountdown = function(seconds)
        calls[#calls + 1] = seconds
        return true
    end
    local function swipe() return btn.pullSwipe and btn.pullSwipe._cooldown end
    local function Start(left, total)
        As(function()
            KARTTEST.FireEvent("START_PLAYER_COUNTDOWN", "Player-1", left, total, false, "Bramor")
        end)
    end
    local function Cancel()
        As(function() KARTTEST.FireEvent("CANCEL_PLAYER_COUNTDOWN", "Player-1", false, "Bramor") end)
    end
    local function LeftClick()
        local n = #calls
        As(function() KARTTEST.Click(btn, "LeftButton") end)
        return calls[n + 1]
    end
    local function PressKey()
        local n = #calls
        As(function() KARTTEST.PressBinding(KART.RaidleadBar, "F5") end)
        return calls[n + 1]
    end

    Start(10, 10)
    KARTTEST.AdvanceTime(9)
    T.eq(LeftClick(), 0, "one second before the end a left click still cancels")
    KARTTEST.AdvanceTime(2)
    T.is_nil(swipe(), "a countdown that ran out leaves no swipe")
    T.eq(LeftClick(), 15, "after a countdown ran out a left click starts the saved length")

    Start(10, 10)
    KARTTEST.AdvanceTime(11)
    T.eq(PressKey(), 15, "after a countdown ran out the pull key starts the saved length")
    Start(10, 10)
    T.eq(PressKey(), 0, "the pull key cancels a running countdown")
    Cancel()

    -- A new start replaces the old end.
    Start(10, 10)
    KARTTEST.AdvanceTime(5)
    Start(10, 10)
    KARTTEST.AdvanceTime(6)
    T.eq(LeftClick(), 0, "a restarted countdown keeps running past the first end")
    KARTTEST.AdvanceTime(5)
    T.eq(LeftClick(), 15, "and ends at its own end")

    Start(0, 10)
    T.is_nil(swipe(), "a start with nothing left paints no swipe")
    T.eq(LeftClick(), 15, "a start with nothing left is not running")

    -- Secret remaining time: a readable total is the end.
    KARTTEST.secretValues[8] = true
    Start(8, 10)
    KARTTEST.AdvanceTime(9.5)
    T.eq(LeftClick(), 0, "a secret remaining time runs until the total")
    KARTTEST.AdvanceTime(0.5)
    T.eq(LeftClick(), 15, "and ends with the total")

    -- Both secret: the saved pull length plus a second.
    KARTTEST.secretValues[10] = true
    Start(8, 10)
    KARTTEST.AdvanceTime(15.5)
    T.eq(LeftClick(), 0, "a fully secret countdown runs for the saved length and a second")
    KARTTEST.AdvanceTime(0.5)
    T.eq(LeftClick(), 15, "and then ends")
    KARTTEST.secretValues[10] = nil

    -- A zero total is not a length to wait for.
    Start(8, 0)
    KARTTEST.AdvanceTime(1)
    T.eq(LeftClick(), 0, "a secret remaining time with a zero total falls back to the saved length")
    Cancel()
    KARTTEST.secretValues[8] = nil

    -- The swipe: a remaining time above the total starts full, a zero total uses the remaining time.
    Start(12, 10)
    local cd = swipe()
    T.truthy(cd, "a remaining time above the total still swipes")
    if cd then
        T.eq(cd.start, GetTime(), "that swipe starts full, not in the future")
        T.eq(cd.duration, 10, "and lasts the total")
    end
    Cancel()
    Start(5, 0)
    cd = swipe()
    T.truthy(cd, "a zero total still swipes")
    if cd then T.eq(cd.duration, 5, "that swipe uses the remaining time") end
    Cancel()

    -- A client without DoCountdown: the click does nothing and says nothing.
    C_PartyInfo.DoCountdown = nil
    local printed = {}
    me.env.print = function(msg) printed[#printed + 1] = msg end
    As(function() KARTTEST.Click(btn, "LeftButton") end)
    T.eq(#printed, 0, "without DoCountdown a click prints no failure")
    me.env.print = nil

    if saved then C_PartyInfo.DoCountdown = saved else C_PartyInfo.DoCountdown = nil end
    S.keybinds = nil
    S.pullTimerDuration = nil
end

-- Forever may not know the countdown events. RegisterEvent on an unknown name errors there, and
-- the bar must still load. Another client loads its own copy so this one's frames stay as they are.
do
    local other = sim.byName.Merrit
    local env = other.env
    local unknown = { START_PLAYER_COUNTDOWN = true, CANCEL_PLAYER_COUNTDOWN = true }
    local made = {}
    local savedCreate = rawget(env, "CreateFrame")
    -- Named frames land in _G. Keep this client's, so nothing after this test reaches Merrit's bar.
    local savedNamed = {}
    for k, v in pairs(_G) do
        if type(k) == "string" and k:find("^KART_") then savedNamed[k] = v end
    end
    env.CreateFrame = function(...)
        local f = (savedCreate or CreateFrame)(...)
        made[f] = true
        local register = f.RegisterEvent
        f.RegisterEvent = function(self, event)
            if unknown[event] then error("Attempt to register unknown event \"" .. event .. "\"") end
            return register(self, event)
        end
        return f
    end
    local ok, err = RaidSim.As(other, function()
        other.KART.CreateTabTitle = other.KART.CreateTabTitle or function() end
        local chunk = assert(loadstring(assert(io.open("RaidleadBar.lua", "r"):read("*a")), "@RaidleadBar.lua"))
        setfenv(chunk, env)
        return pcall(chunk, "KeineAhnungRaidTools", other.KART)
    end)
    env.CreateFrame = savedCreate
    T.eq(ok, true, "RaidleadBar.lua loads where the countdown events are unknown: " .. tostring(err))
    T.truthy(other.KART.PullBtn, "and still builds the pull button")
    local heard = {}
    for i = #KARTTEST.eventFrames, 1, -1 do
        local reg = KARTTEST.eventFrames[i]
        if made[reg.frame] then
            heard[reg.event] = true
            table.remove(KARTTEST.eventFrames, i)
        end
    end
    T.is_nil(heard.START_PLAYER_COUNTDOWN, "the unknown start event is skipped")
    T.is_nil(heard.CANCEL_PLAYER_COUNTDOWN, "the unknown cancel event is skipped")
    for k, v in pairs(savedNamed) do _G[k] = v end
end

-- The bar holds secure buttons, so moving it in combat is blocked. A drag does not start in
-- combat, and one that is running ends as the combat begins, while the bar may still be moved.
do
    local bar = KART.RaidleadBar
    As(KART.EndRaidleadBarDrag) -- an earlier test starts a drag and leaves it open
    local starts, stops = 0, 0
    local keepStart, keepStop = bar.StartMoving, bar.StopMovingOrSizing
    bar.StartMoving = function() starts = starts + 1 end
    bar.StopMovingOrSizing = function() stops = stops + 1 end
    S.lockRaidleadBar = false
    local start, stop = bar:GetScript("OnDragStart"), bar:GetScript("OnDragStop")

    KARTTEST.inCombat = true
    As(function() start(bar) stop(bar) end)
    T.eq(starts, 0, "a drag of the raidlead bar does not start in combat")
    T.eq(stops, 0, "and its end does not touch the bar")

    KARTTEST.inCombat = false
    As(function()
        start(bar)
        bar:ClearAllPoints()
        bar:SetPoint("CENTER", me.env.UIParent, "CENTER", 31, 47)
        KART.EndRaidleadBarDrag()
    end)
    T.eq(starts, 1, "outside combat the drag starts")
    T.eq(stops, 1, "the start of combat ends the running drag")
    T.eq(S.rlBarX, 31, "and keeps the place it had reached")
    KARTTEST.inCombat = true
    As(function() stop(bar) end)
    T.eq(stops, 1, "letting go of the button afterwards does nothing in combat")
    KARTTEST.inCombat = false
    As(function() start(bar) stop(bar) end)
    T.eq(stops, 2, "a normal drag still ends on its own")
    As(KART.EndRaidleadBarDrag)
    T.eq(stops, 2, "a combat without a drag leaves the bar alone")

    bar.StartMoving, bar.StopMovingOrSizing = keepStart, keepStop
end
