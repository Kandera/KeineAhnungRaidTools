local env = setmetatable({}, { __index = _G })
env.KART_Settings = {}
local KART = { L = {} }
env.KART = KART
KART.editModeActive = false
function KART.IsEditModeActive() return KART.editModeActive == true end
do
    for _, path in ipairs({ "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua" }) do
        local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
        setfenv(chunk, env)
        chunk("KeineAhnungRaidTools", KART)
    end
    for _, name in ipairs({
        "PickCoTank", "ShouldShow", "BlankSnapshot", "FillLiveSnapshot",
        "FillTestSnapshot", "RowAlpha", "SafeTruthy", "Invented", "FormatHealthText",
        "IsSecret",
        "ApplySecureUnit", "OnRegenEnabled",
        "Enable", "Disable", "Refresh", "EnsureRow", "ApplyLayout", "Paint",
        "OnRoster", "OnInstance", "AuraEngineAvailable", "BuildStrips",
        "OnUnitEvent", "SyncRowUnitEvents", "ReadInRange",
        "HostPreview", "ReleasePreview", "EnsurePreviewRow", "RefreshPreview",
        "SetPreviewState", "PreviewSecrets", "WrapSecret", "ProbeSecrets",
        "ApplyHealthText", "ApplyHealthBarColor", "PaintCurveColor", "HealthColorCurve",
        "AuraDurationOptions",
        "SyncTauntSounds", "ClearTauntSounds", "TauntSoundWanted",
        "IsTaunt", "FormatTauntMessage",
        "IsOwnSource", "AlertCasterLabel",
        "Ask", "CreateAskMacro",
        "ShouldShowAskButton", "EnsureAskButton", "RefreshAskButton", "TauntIcon",
        "ShowSwapLine", "RefreshSwapLine", "EnsureSwapLine",
        "ShowAlertLine", "RefreshAlertLine", "EnsureAlertLine", "HideAlertLine",
        "StyleAlertLine",
        "ShouldShowAlert", "OnUnitAura", "OnSpellcastSucceeded", "RefreshAlertWatcher",
        "AlertWatchUnits", "FindAlertTauntSpell",
        "AlertAuraFilterString", "AlertAuraFilters", "AlertHideOwn",
        "BarPass", "AbsorbFill", "HealAbsorbSpan", "SyncStripUnits",
    }) do
        if KART.CT[name] then setfenv(KART.CT[name], env) end
    end
end

local function RaidTwoTanks()
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR" },
        { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB", role = "TANK", class = "PALADIN", classFile = "PALADIN" },
    })
    KARTTEST.activeUnit = "raid1"
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = { testMode = false },
    }
    KARTTEST.instance = { name = "Somewhere", instanceType = "raid", difficultyID = 14, difficultyName = "Normal" }
end

do
    RaidTwoTanks()
    T.eq(KART.CT.PickCoTank(), "raid2", "first other tank is raid2 when player is raid1")
end

do
    RaidTwoTanks()
    T.eq(KART.CT.ShouldShow(), true, "tank in a raid with a co-tank shows")
end

do
    RaidTwoTanks()
    env.KART_Settings.ctModuleEnabled = false
    T.eq(KART.CT.ShouldShow(), false, "module off hides even in a raid")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "party"
    T.eq(KART.CT.ShouldShow(), false, "a dungeon hides the co-tank row")
end

do
    RaidTwoTanks()
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "DAMAGER", class = "MAGE", classFile = "MAGE" },
        { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB", role = "TANK", class = "PALADIN", classFile = "PALADIN" },
    })
    KARTTEST.activeUnit = "raid1"
    T.eq(KART.CT.ShouldShow(), false, "non-tank player hides")
    T.eq(KART.CT.PickCoTank(), "raid2", "but the co-tank token is still the other tank")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "none"
    T.eq(KART.CT.ShouldShow(), false, "open world hides")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "none"
    env.KART_Settings.ct.locked = false
    T.eq(KART.CT.ShouldShow(), true, "unlock shows the row in town")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "pvp"
    env.KART_Settings.ct.locked = false
    T.eq(KART.CT.ShouldShow(), false, "unlock does not punch through a battleground")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "arena"
    env.KART_Settings.ct.locked = false
    T.eq(KART.CT.ShouldShow(), false, "unlock does not punch through an arena")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "none"
    env.KART_Settings.ct.onlyInInstance = false
    T.eq(KART.CT.ShouldShow(), true, "instance filter off shows a co-tank in town")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "pvp"
    env.KART_Settings.ct.onlyInInstance = false
    T.eq(KART.CT.ShouldShow(), false, "battleground stays hidden even with instance filter off")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "none"
    KART.CT.hosted = true
    T.eq(KART.CT.ShouldShow(), false, "opening the Co-Tank tab does not force the world row")
    T.eq(KART.CT.Invented(), false, "and does not invent the world snapshot")
    KART.CT.hosted = nil
end

do
    T.eq(KART.CT.FormatHealthText({ health = 40, healthMax = 100 }, { healthText = "deficit" }),
        "60", "deficit health text is missing health")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "arena"
    T.eq(KART.CT.ShouldShow(), false, "arena hides")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "pvp"
    T.eq(KART.CT.ShouldShow(), false, "battleground hides")
end

do
    RaidTwoTanks()
    env.KART_Settings.ctModuleEnabled = false
    env.KART_Settings.ct.testMode = true
    T.eq(KART.CT.ShouldShow(), false, "test mode does not override a disabled module")
end

do
    RaidTwoTanks()
    env.KART_Settings.ct.testMode = true
    KARTTEST.instance.instanceType = "none"
    T.eq(KART.CT.ShouldShow(), true, "test mode shows in town when the module is on")
end

do
    RaidTwoTanks()
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR" },
    })
    KARTTEST.activeUnit = "raid1"
    T.is_nil(KART.CT.PickCoTank(), "alone there is no co-tank")
    T.eq(KART.CT.ShouldShow(), false, "and the row stays hidden")
end

do
    local src = ""
    for _, path in ipairs({ "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua" }) do
        src = src .. assert(io.open(path, "r")):read("*a")
    end
    T.truthy(not src:find("RCLootCouncil", 1, true), "co-tank files do not name RCLootCouncil")
    T.truthy(not src:find("KART.RC", 1, true), "co-tank files do not name KART.RC")
    T.truthy(not src:find("GetAuraDataByIndex", 1, true), "co-tank files do not index-scan auras")
end

do
    local utils = assert(io.open("Utils.lua", "r")):read("*a")
    T.truthy(utils:find("ctModuleEnabled = false", 1, true), "default module off")
    T.truthy(utils:find("schemaVersion = 4", 1, true), "ct blob has schemaVersion")
end

do
    local snap = KART.CT.BlankSnapshot({})
    T.eq(snap.inRange, true, "blank snapshot starts in range")
end

do
    local other = { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB",
                    role = "TANK", class = "PALADIN", classFile = "PALADIN",
                    health = 40000, healthMax = 50000, absorb = 2000, healAbsorb = 500 }
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR" },
        other,
    })
    KARTTEST.activeUnit = "raid1"
    local snap = KART.CT.FillLiveSnapshot("raid2", KART.CT.BlankSnapshot({}))
    T.eq(snap.name, "Other", "live snapshot takes the co-tank name")
    T.eq(snap.health, 40000, "and their health")
    T.eq(snap.unit, "raid2", "live snapshot keeps the unit token")
    T.eq(snap.absorb, 2000, "and absorb")
    T.eq(snap.healAbsorb, 500, "and heal absorb")
end

do
    local other = { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB",
                    role = "TANK", class = "PALADIN", classFile = "PALADIN" }
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR" },
        other,
    })
    KARTTEST.activeUnit = "raid1"
    KARTTEST.rangeSecret["raid2"] = true
    local snap = KART.CT.FillLiveSnapshot("raid2", KART.CT.BlankSnapshot({}))
    T.eq(snap.inRange, true, "unreadable range counts as in range")
    KARTTEST.rangeSecret["raid2"] = nil

    KARTTEST.range["raid2"] = false
    snap = KART.CT.FillLiveSnapshot("raid2", KART.CT.BlankSnapshot({}))
    T.eq(snap.inRange, false, "checked out-of-range fades")
    KARTTEST.rangeChecked["raid2"] = false
    snap = KART.CT.FillLiveSnapshot("raid2", KART.CT.BlankSnapshot({}))
    T.eq(snap.inRange, true, "unchecked range counts as in range")
    KARTTEST.range["raid2"] = nil
    KARTTEST.rangeChecked["raid2"] = nil
end

do
    local snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.truthy(snap.name and snap.healthMax, "test snapshot invents a tank")
    T.eq(snap.dead, false, "who is alive")
end

do
    local ct = { rangeAlpha = 0.4 }
    local snap = { dead = false, offline = false, inRange = false }
    T.eq(KART.CT.RowAlpha(snap, ct), 0.4, "out of range uses rangeAlpha")
    snap.dead = true
    T.eq(KART.CT.RowAlpha(snap, ct), 0.35, "dead is darker than range fade")
    snap.dead = false
    ct.rangeFade = false
    T.eq(KART.CT.RowAlpha(snap, ct), 1, "range fade off keeps full alpha")
    snap.inRange = true
    ct.healthAlpha = 0.5
    T.eq(KART.CT.RowAlpha(snap, ct), 0.5, "fill opacity is the whole row, including auras")
    snap.inRange = false
    ct.rangeFade = true
    T.eq(KART.CT.RowAlpha(snap, ct), 0.2, "range fade multiplies the frame opacity")
end

do
    local calls = {}
    local frame = { SetAttribute = function(_, k, v) calls[#calls + 1] = { k, v } end }
    KARTTEST.inCombat = true
    T.eq(KART.CT.ApplySecureUnit(frame, "raid2"), "deferred", "combat defers SetAttribute")
    T.eq(#calls, 0, "and does not write")
    T.eq(KART.CT.pendingUnit, "raid2", "pending remembers the unit")
    KARTTEST.inCombat = false
    KART.CT.row = frame
    KART.CT.OnRegenEnabled()
    T.eq(calls[1][1], "type1", "after combat type1 is set")
    T.eq(calls[1][2], "target", "to target")
    T.eq(calls[2][1], "unit", "after combat the unit attribute is set")
    T.eq(calls[2][2], "raid2", "to the pending token")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    env.KART_Settings.ctModuleEnabled = false
    KART.CT.Enable()
    T.is_nil(KART.CT.events, "disabled module creates no event frame")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    RaidTwoTanks()
    KART.CT.Enable()
    T.truthy(KART.CT.events, "enabled module creates an event frame")
    T.truthy(KART.CT.row and KART.CT.row:IsShown(), "refresh shows the row when visible")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    RaidTwoTanks()
    KART.CT.Enable()
    KART.CT.pendingUnit = "raid2"
    KART.CT.Disable()
    T.eq(KART.CT.row:IsShown(), false, "disable hides the row")
    T.is_nil(KART.CT.pendingUnit, "disable clears pending unit")
end

local function CountCtEvents(frame)
    local n = 0
    for _, reg in ipairs(KARTTEST.eventFrames) do
        if reg.frame == frame then n = n + 1 end
    end
    return n
end

do
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            width = 220, height = 36, scale = 1, locked = true, testMode = true,
            nameMaxLength = 12, healthText = "both", healthColor = "class",
            healthAlpha = 1, trackAlpha = 0.4, rangeAlpha = 0.4,
            absorbShow = true, healAbsorbShow = true,
        },
    }
    KART.CT.EnsureRow()
    KART.CT.ApplyLayout()
    T.eq(KART.CT.row:GetWidth(), 220, "layout uses ct.width")
end

do
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            width = 220, height = 36, scale = 1, locked = true, testMode = true,
            nameMaxLength = 12, healthText = "both", healthColor = "class",
            healthAlpha = 1, trackAlpha = 0.4, rangeAlpha = 0.4,
            absorbShow = true, healAbsorbShow = true,
        },
    }
    local row = KART.CT.EnsureRow()
    local snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    KART.CT.Paint(snap)
    T.eq(row.nameText:GetText(), "Testtank", "paint sets truncated name")
    T.truthy(row.healthText:GetText():find("%%"), "paint health text includes percent when both")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    RaidTwoTanks()
    KART.CT.Enable()
    T.eq(CountCtEvents(KART.CT.events), 5, "first enable registers roster, instance, roles, target, and taunt casts")
    KART.CT.Disable()
    T.eq(CountCtEvents(KART.CT.events), 0, "disable unregisters all events")
    KART.CT.Enable()
    T.eq(CountCtEvents(KART.CT.events), 5, "second enable re-registers the same events")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    RaidTwoTanks()
    env.KART_Settings.ct.taunt = { alert = { enabled = true } }
    KART.CT.Enable()
    T.eq(CountCtEvents(KART.CT.events), 6,
        "enabling the taunt alert adds UNIT_AURA to the registered events")
    KART.CT.Disable()
    T.eq(CountCtEvents(KART.CT.events), 0, "disable unregisters UNIT_AURA too")
end

do
    T.eq(KART.CT.AuraEngineAvailable(), false, "aura engine unavailable in harness")
    local creates = 0
    local orig = rawget(env, "CreateFrame") or CreateFrame
    env.CreateFrame = function(...)
        creates = creates + 1
        return orig(...)
    end
    T.eq(KART.CT.AuraEngineAvailable(), false, "still unavailable on a second look")
    T.eq(creates, 0, "and does not CreateFrame when the aura addon is missing")
    env.CreateFrame = orig
end

do
    local f = KART.CT.CandidateFilters("debuffs", {})
    T.eq(f.maxDuration, nil, "long-duration hide is off until opted in")
    T.eq(f.isFromPlayerOrPlayerPet, false, "debuff strip hides player-applied auras")
    T.truthy(f.excludeSpellIDs and f.excludeSpellIDs[57724], "Sated is excluded by default")
    f = KART.CT.CandidateFilters("debuffs", { hideLongDuration = true })
    T.eq(f.maxDuration, 300, "opt-in hides debuffs longer than 5 minutes")
    f = KART.CT.CandidateFilters("debuffs", { hideFatigue = false })
    T.eq(f.excludeSpellIDs, nil, "opt-out keeps Sated")
    f = KART.CT.CandidateFilters("buffs", {})
    T.eq(f.maxDuration, 300, "buff strip hides food and flask by default")
    T.truthy(f.includeSpellIDs and f.includeSpellIDs[871],
        "buff strip allows Shield Wall")
    T.truthy(f.includeSpellIDs and f.includeSpellIDs[33206],
        "buff strip allows Pain Suppression")
    T.eq(f.includeSpellIDs and f.includeSpellIDs[192081], nil,
        "buff strip hides Ironfur")
    T.eq(f.includeSpellIDs and f.includeSpellIDs[774], nil,
        "buff strip hides Rejuvenation")
    f = KART.CT.CandidateFilters("buffs", { hideLongDuration = false })
    T.eq(f.maxDuration, nil, "buff strip can show long buffs when opted out")
    T.truthy(f.includeSpellIDs and f.includeSpellIDs[871],
        "buff allowlist stays on when long buffs are shown")
end

do
    local layout = KART.CT.AuraGroupLayout({ size = 22, spacing = 3, perRow = 8, growth = "right" })
    T.eq(layout.elementWidth, 22, "live layout uses elementWidth")
    T.eq(layout.elementHeight, 22, "live layout uses elementHeight")
    T.eq(layout.elementSpacing, 3, "live layout uses elementSpacing")
    T.eq(layout.iconWidth, nil, "old iconWidth key is gone")
end


do
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            testMode = true,
            debuffs = { show = true, max = 3, size = 20, spacing = 2,
                        anchor = "TOPLEFT", growth = "right", x = 0, y = 4 },
            buffs   = { show = true, max = 2, size = 16, spacing = 1,
                        anchor = "BOTTOMRIGHT", growth = "left", x = 0, y = -4 },
        },
    }
    KART.CT.EnsureRow()
    KART.CT.BuildStrips(KART.CT.row)
    T.truthy(KART.CT.row.debuffs, "debuff strip exists")
    T.truthy(KART.CT.row.buffs, "buff strip exists")
    T.truthy(KART.CT.row.debuffs.dummyIcons and KART.CT.row.debuffs.dummyIcons[1],
        "dummy debuff icons when max >= 1")
    T.truthy(KART.CT.row.buffs.dummyIcons and KART.CT.row.buffs.dummyIcons[1],
        "dummy buff icons when max >= 1")
    T.eq(KART.CT.row.debuffs:GetParent(), KART.CT.row.overlay,
        "dummy strips sit on the overlay so they are not under the bar")
    T.eq(KART.CT.row.debuffs.dummyIcons[1]:IsShown(), true, "dummy debuff icon is shown")
    T.eq(KART.CT.row.debuffs.dummyIcons[1]:GetWidth(), 20, "dummy debuff icon keeps its size")
    T.truthy(KART.CT.row.debuffs:GetWidth() >= 20, "dummy strip is wide enough to draw an icon")
end

do
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            testMode = true,
            debuffs = { show = false, max = 3, size = 20, spacing = 2,
                        anchor = "TOPLEFT", growth = "right", x = 0, y = 4 },
            buffs   = { show = true, max = 2, size = 16, spacing = 1,
                        anchor = "BOTTOMRIGHT", growth = "left", x = 0, y = -4 },
        },
    }
    KART.CT.EnsureRow()
    KART.CT.BuildStrips(KART.CT.row)
    T.truthy(KART.CT.row.debuffs, "hidden debuff strip still exists")
    T.eq(KART.CT.row.debuffs:IsShown(), false, "show false hides debuff strip")
end

do
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            testMode = true,
            width = 220, height = 36,
            debuffs = { show = true, max = 2, size = 18, spacing = 1,
                        anchor = "TOPLEFT", growth = "right", x = 0, y = 4 },
            buffs   = { show = true, max = 2, size = 18, spacing = 1,
                        anchor = "BOTTOMRIGHT", growth = "left", x = 0, y = -4 },
        },
    }
    KARTTEST.inCombat = false
    KART.CT.EnsureRow()
    KART.CT.ApplyLayout()
    T.truthy(KART.CT.row.debuffs, "apply layout builds debuff strip OOC")
    T.truthy(KART.CT.row.buffs, "apply layout builds buff strip OOC")
end

do
    local core = assert(io.open("Core.lua", "r")):read("*a")
    local settings = assert(io.open("CoTankSettings.lua", "r")):read("*a")
    T.truthy(core:find('CallModuleHook("SyncWidgets")', 1, true), "Core.lua dispatches SyncWidgets")
    T.truthy(settings:find("SyncWidgets = CT.SyncWidgets", 1, true), "Co-Tank registers CT.SyncWidgets")
    local mf = assert(io.open("MainFrame.lua", "r")):read("*a")
    for _, name in ipairs({ "ApplyLayout", "HostPreview", "SetPreviewState", "Paint", "EnsureRow" }) do
        T.eq(mf:find("KART.CT." .. name, 1, true), nil,
            "MainFrame.lua does not call CT." .. name)
    end
    T.eq(core:find("KART.CT.OnRoster", 1, true), nil, "Core.lua does not call CT.OnRoster")
    T.eq(core:find("KART.CT.ApplyLayout", 1, true), nil, "Core.lua does not call CT.ApplyLayout")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    local other = { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB",
                    role = "TANK", class = "PALADIN", classFile = "PALADIN",
                    health = 40000, healthMax = 50000 }
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR" },
        other,
    })
    KARTTEST.activeUnit = "raid1"
    KARTTEST.instance = { name = "Somewhere", instanceType = "raid", difficultyID = 14, difficultyName = "Normal" }
    env.KART_Settings = { ctModuleEnabled = true, ct = { testMode = false } }
    KART.CT.Enable()
    T.eq(KART.CT.snap.health, 40000, "refresh seeds live health")
    T.eq(CountCtEvents(KART.CT.row), 6, "row listens to six unit events including range")
    other.health = 12000
    KART.CT.OnUnitEvent("UNIT_HEALTH", "raid2")
    T.eq(KART.CT.snap.health, 12000, "unit health event repaints live health")
    KARTTEST.range["raid2"] = false
    KART.CT.OnUnitEvent("UNIT_IN_RANGE_UPDATE", "raid2")
    T.eq(KART.CT.snap.inRange, false, "range event paints out of range")
    T.eq(KART.CT.row:GetAlpha(), 0.4, "and fades the row")
    KARTTEST.range["raid2"] = nil
    KARTTEST.instance = { name = "Town", instanceType = "none", difficultyID = 0, difficultyName = "" }
    KART.CT.Refresh()
    T.eq(KART.CT.row:IsShown(), false, "leaving the instance hides the row")
    T.eq(CountCtEvents(KART.CT.row), 0, "and drops unit events including range")
end

do
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            width = 220, height = 36, scale = 1, locked = true, testMode = true,
            nameMaxLength = 12, healthText = "both", healthColor = "class",
            healthAlpha = 1, trackAlpha = 0.4, rangeAlpha = 0.4,
            absorbShow = true, healAbsorbShow = true,
        },
    }
    KARTTEST.inCombat = false
    KART.CT.EnsureRow()
    KART.CT.ApplyLayout()
    T.eq(KART.CT.row:GetWidth(), 220, "layout width before combat")
    KARTTEST.inCombat = true
    env.KART_Settings.ct.width = 300
    KART.CT.ApplyLayout()
    T.eq(KART.CT.row:GetWidth(), 220, "combat blocks ApplyLayout resize")
    KARTTEST.inCombat = false
end

do
    local secret = {}
    KARTTEST.secretValues[secret] = true
    KART.CT.row = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = { testMode = true, healthText = "both", healthColor = "health" },
    }
    KART.CT.EnsureRow()
    local snap = KART.CT.BlankSnapshot({})
    snap.name = "Zuridk"
    snap.classFile = "DEATHKNIGHT"
    snap.health = secret
    snap.healthMax = secret
    snap.absorb = secret
    snap.healAbsorb = secret
    KART.CT.Paint(snap)
    T.eq(KART.CT.FormatHealthText(snap, { healthText = "both" }), "",
        "secret health is not formatted")
    KARTTEST.secretValues[secret] = nil
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    RaidTwoTanks()
    KART.CT.Enable()
    T.eq(KART.CT.row:IsShown(), true, "row shown in dungeon")
    KARTTEST.inCombat = true
    KARTTEST.instance.instanceType = "none"
    KART.CT.Refresh()
    T.eq(KART.CT.row:IsShown(), true, "combat defers Hide on the secure row")
    KARTTEST.inCombat = false
    KART.CT.OnRegenEnabled()
    T.eq(KART.CT.row:IsShown(), false, "row hides after combat")
end

-- ===== Taunt announce / ask ===========================================================
local function TauntReady(extra)
    RaidTwoTanks()
    env.KART_Settings.ct.taunt = extra or {
        announce = true,
        channels = { WHISPER = true },
        message = "Taunt: %t",
        ask = "%n, please taunt!",
        onlyInGroup = true,
        onlyInInstance = true,
        button = true,
    }
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KARTTEST.ClearChat()
    KARTTEST.ClearMacros()
    KARTTEST.specId = 71
end

do
    T.eq(KART.CT.IsTaunt(355), true, "Warrior Taunt is a taunt")
    T.eq(KART.CT.IsTaunt(133), false, "Fireball is not")
    T.eq(KART.CT.IsTaunt(51399), true, "Death Grip applied aura is a taunt")
    T.eq(KART.CT.IsTaunt(49576), true, "Death Grip cast id is listed")
    T.eq(KART.CT.IsTaunt(2649), true, "pet Growl is a taunt")
    T.eq(KART.CT.IsTaunt(24394), true, "Intimidation is a taunt")
    T.eq(KART.CT.IsTaunt(1161), true, "Challenging Shout is a taunt")
    local secret = {}
    KARTTEST.secretValues[secret] = true
    T.eq(KART.CT.IsTaunt(secret), false, "secret spell id is not a taunt")
    KARTTEST.secretValues[secret] = nil
end

do
    RaidTwoTanks()
    KARTTEST.SetUnit("raid2pet", {
        name = "Fluffy", realm = KARTTEST.realm,
        guid = "Pet-1-CCCC", isPlayer = false,
        ownerGuid = "Player-1-BBBB",
    })
    T.eq(UnitName("raid2pet"), "Fluffy", "pet unit resolves")
    T.eq(UnitIsPlayer("raid2pet"), false, "pet is not a player")
    T.eq(UnitIsPlayer("raid2"), true, "raid member is a player")
    T.eq(UnitOwnerGUID("raid2pet"), "Player-1-BBBB", "pet owner guid")
end

do
    RaidTwoTanks()
    T.eq(KART.CT.IsOwnSource("raid1"), true, "player token is own")
    T.eq(KART.CT.IsOwnSource("raid2"), false, "co-tank is not own")
    KARTTEST.SetUnit("pet", {
        name = "Mine", realm = KARTTEST.realm, guid = "Pet-1-MINE",
        isPlayer = false, ownerGuid = "Player-1-AAAA",
    })
    T.eq(KART.CT.IsOwnSource("pet"), true, "player pet is own")
    KARTTEST.SetUnit("raid2pet", {
        name = "Fluffy", realm = KARTTEST.realm, guid = "Pet-1-CCCC",
        isPlayer = false, ownerGuid = "Player-1-BBBB",
    })
    T.eq(KART.CT.IsOwnSource("raid2pet"), false, "other pet is not own")
    T.eq(KART.CT.AlertCasterLabel("raid2"), "Other", "player caster is the name")
    T.eq(KART.CT.AlertCasterLabel("raid2pet"), "Other (Fluffy)", "pet is owner plus pet")
    local secret = {}
    KARTTEST.secretValues[secret] = true
    KARTTEST.SetUnit("raid2pet", {
        name = secret, realm = KARTTEST.realm, guid = "Pet-1-CCCC",
        isPlayer = false, ownerGuid = "Player-1-BBBB",
    })
    T.eq(KART.CT.AlertCasterLabel("raid2pet"), nil, "secret pet name skips")
    KARTTEST.secretValues[secret] = nil
end

do
    RaidTwoTanks()
    local secret = {}
    KARTTEST.secretValues[secret] = true
    local origIsUnit = UnitIsUnit
    _G.UnitIsUnit = function(a, b)
        if a == "targettarget" or b == "targettarget" then return secret end
        return origIsUnit(a, b)
    end
    local ok, own = pcall(KART.CT.IsOwnSource, "targettarget")
    T.eq(ok, true, "secret UnitIsUnit does not throw")
    T.eq(own, true, "and treats unknown as own")
    _G.UnitIsUnit = origIsUnit
    KARTTEST.secretValues[secret] = nil
end

do
    T.eq(KART.CT.FormatTauntMessage("Taunt: %t", { t = "Boss", s = "Taunt", n = "Other" }),
        "Taunt: Boss", "%t is what you taunted")
    T.eq(KART.CT.FormatTauntMessage("%n, please taunt!", { t = "Boss", s = "Taunt", n = "Other" }),
        "Other, please taunt!", "%n is the other tank")
    T.eq(KART.CT.FormatTauntMessage("%s on %t", { t = "Boss", s = "Taunt", n = "Other" }),
        "Taunt on Boss", "%s is the spell name")
end

do
    TauntReady()
    KART.CT.Ask()
    T.eq(#KARTTEST.chat, 1, "Ask sends the ask line")
    T.eq(KARTTEST.chat[1].msg, "Other, please taunt!", "with the ask template")
    T.eq(KARTTEST.chat[1].channel, "WHISPER", "on the same channels as announce")
    T.eq(KARTTEST.chat[1].target, "Other", "to the co-tank")
end

do
    TauntReady()
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR" },
    })
    KARTTEST.activeUnit = "raid1"
    KART.CT.Ask()
    T.eq(#KARTTEST.chat, 0, "Ask is a no-op without a co-tank")
end

do
    TauntReady()
    local prevLock = C_ChatInfo.InChatMessagingLockdown
    C_ChatInfo.InChatMessagingLockdown = function() return true end
    KARTTEST.ClearChat()
    KART.CT.Ask()
    T.eq(#KARTTEST.chat, 0, "a taunt line is dropped while chat is locked")
    C_ChatInfo.InChatMessagingLockdown = function() return false end
    local owner
    for i = #KARTTEST.eventFrames, 1, -1 do
        local reg = KARTTEST.eventFrames[i]
        if reg.event == "ENCOUNTER_END" and reg.owner then owner = reg.owner break end
    end
    local prevOwner = KARTTEST.frameOwner
    KARTTEST.frameOwner = owner
    KARTTEST.FireEvent("ENCOUNTER_END")
    KARTTEST.frameOwner = prevOwner
    KARTTEST.AdvanceTime(2)
    C_ChatInfo.InChatMessagingLockdown = prevLock
    local tauntSent = false
    for _, m in ipairs(KARTTEST.chat) do
        if type(m.msg) == "string" and m.msg:find("please taunt", 1, true) then
            tauntSent = true
        end
    end
    T.eq(tauntSent, false, "and a taunt line is not sent when the lockdown ends")
end

do
    -- All five announce channels go through the chat helper.
    TauntReady({
        announce = true,
        channels = { WHISPER = true, GROUP = true, RAID_WARNING = true, SAY = true, YELL = true },
        message = "Taunt: %t",
        ask = "%n, please taunt!",
        onlyInGroup = true,
        onlyInInstance = true,
        button = true,
    })
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR", leader = true },
        { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB", role = "TANK", class = "PALADIN", classFile = "PALADIN" },
    })
    KARTTEST.activeUnit = "raid1"
    local prevLock = C_ChatInfo.InChatMessagingLockdown
    C_ChatInfo.InChatMessagingLockdown = function() return true end
    KARTTEST.ClearChat()
    KART.CT.SendTauntChat("taunt all", "raid2")
    T.eq(#KARTTEST.chat, 0, "every taunt channel stays quiet while chat is locked")
    C_ChatInfo.InChatMessagingLockdown = prevLock
    KARTTEST.ClearChat()
    KART.CT.SendTauntChat("taunt all", "raid2")
    local channels = {}
    for _, m in ipairs(KARTTEST.chat) do channels[m.channel] = true end
    T.eq(channels.WHISPER, true, "taunt whisper is wired")
    T.eq(channels.RAID, true, "taunt raid chat is wired")
    T.eq(channels.RAID_WARNING, true, "taunt raid warning is wired")
    T.eq(channels.SAY, true, "taunt say is wired")
    T.eq(channels.YELL, true, "taunt yell is wired")
    T.eq(#KARTTEST.chat, 5, "five taunt channels send five lines")
end

do
    -- A locked taunt on every channel is still gone when the lock ends.
    TauntReady({
        announce = true,
        channels = { WHISPER = true, GROUP = true, RAID_WARNING = true, SAY = true, YELL = true },
        message = "taunt all",
        ask = "%n, please taunt!",
        onlyInGroup = true,
        onlyInInstance = true,
        button = true,
    })
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK", class = "WARRIOR", classFile = "WARRIOR", leader = true },
        { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB", role = "TANK", class = "PALADIN", classFile = "PALADIN" },
    })
    KARTTEST.activeUnit = "raid1"
    local prevLock = C_ChatInfo.InChatMessagingLockdown
    C_ChatInfo.InChatMessagingLockdown = function() return true end
    KARTTEST.ClearChat()
    KART.CT.SendTauntChat("taunt all", "raid2")
    C_ChatInfo.InChatMessagingLockdown = function() return false end
    local owner
    for i = #KARTTEST.eventFrames, 1, -1 do
        local reg = KARTTEST.eventFrames[i]
        if reg.event == "ENCOUNTER_END" and reg.owner then owner = reg.owner break end
    end
    local prevOwner = KARTTEST.frameOwner
    KARTTEST.frameOwner = owner
    KARTTEST.FireEvent("ENCOUNTER_END")
    KARTTEST.frameOwner = prevOwner
    KARTTEST.AdvanceTime(2)
    C_ChatInfo.InChatMessagingLockdown = prevLock
    local tauntSent = false
    for _, m in ipairs(KARTTEST.chat) do
        if type(m.msg) == "string" and m.msg:find("taunt all", 1, true) then tauntSent = true end
    end
    T.eq(tauntSent, false, "a locked taunt on every channel is not sent when the lockdown ends")
end

do
    TauntReady()
    local seen = {}
    local prevSend = C_ChatInfo.SendChatMessage
    C_ChatInfo.SendChatMessage = function(msg, channel, _, target)
        seen[#seen + 1] = { msg = msg, channel = channel, target = target }
    end
    KARTTEST.ClearChat()
    KART.CT.Ask()
    C_ChatInfo.SendChatMessage = prevSend
    T.eq(#seen, 1, "taunt chat uses C_ChatInfo.SendChatMessage when it exists")
    T.eq(seen[1] and seen[1].channel, "WHISPER", "on the whisper channel")
    T.eq(#KARTTEST.chat, 0, "and leaves the deprecated global alone")
end

do
    TauntReady()
    KARTTEST.sounds = {}
    KART.CT.ShowSwapLine("Other, please taunt!")
    T.truthy(KART.CT.swapLine and KART.CT.swapLine:IsShown(), "a swap ping shows a text line")
    T.eq(KART.CT.swapLine.text:GetText(), "Other, please taunt!", "with the ask text")
    T.eq(#KARTTEST.sounds, 0, "sound off by default")
    KARTTEST.AdvanceTime(2.9)
    T.eq(KART.CT.swapLine:IsShown(), true, "still up before the duration")
    KARTTEST.AdvanceTime(0.2)
    T.eq(KART.CT.swapLine:IsShown(), false, "and hides after 3 seconds")
end

do
    TauntReady()
    env.KART_Settings.ct.taunt.swapLine = { duration = 1, sound = "warning" }
    KARTTEST.sounds = {}
    KART.CT.ShowSwapLine("now")
    T.eq(KARTTEST.sounds[1], 8959, "raid-warning sound kit when chosen")
    KARTTEST.AdvanceTime(1.1)
    T.eq(KART.CT.swapLine:IsShown(), false, "duration slider is honoured")
end

do
    TauntReady()
    local spoken = {}
    env.Enum = { TtsVoiceType = { Standard = 0 } }
    env.C_TTSSettings = {
        GetVoiceOptionID = function(kind)
            if kind == 0 then return 11 end
        end,
        GetSpeechRate = function() return 2 end,
        GetSpeechVolume = function() return 42 end,
    }
    env.C_VoiceChat = {
        SpeakText = function(voiceID, text, rate, volume, overlap)
            spoken[#spoken + 1] = { voiceID, text, rate, volume, overlap }
        end,
    }
    env.KART_Settings.ct.taunt.swapLine = { sound = "speech" }
    KARTTEST.sounds = {}
    KARTTEST.AdvanceTime(3.1)
    KART.CT.ShowSwapLine("Other, please taunt!")
    T.eq(#spoken, 1, "speech reads the swap line")
    T.eq(spoken[1] and spoken[1][1], 11, "with the standard text-to-speech voice")
    T.eq(spoken[1] and spoken[1][2], "Other, please taunt!", "and the line that is shown")
    T.eq(spoken[1] and spoken[1][3], 2, "at the player's speech rate")
    T.eq(spoken[1] and spoken[1][4], 42, "and volume")
    T.eq(spoken[1] and spoken[1][5], false, "without overlapping the previous line")
    T.eq(#KARTTEST.sounds, 0, "and without a sound kit")
    T.eq(KART.CT.swapLine.text:GetText(), "Other, please taunt!", "the shown text stays the line")
    KARTTEST.AdvanceTime(2.9)
    KART.CT.ShowSwapLine("second ask")
    T.eq(#spoken, 1, "a second line within 3 s is not spoken")
    T.eq(KART.CT.swapLine.text:GetText(), "second ask", "but is shown")
    KARTTEST.AdvanceTime(0.2)
    KART.CT.ShowSwapLine("Me <3 <silence msec=\"5000\"/>you")
    T.eq(#spoken, 2, "after 3 s the next line is spoken")
    T.eq(spoken[2] and spoken[2][2], "Me 3 silence msec=\"5000\"/you", "without < or > for TTS tags")
    T.eq(KART.CT.swapLine.text:GetText(), "Me <3 <silence msec=\"5000\"/>you", "the shown line keeps them")
    KARTTEST.AdvanceTime(3.1)
    KART.CT.ShowSwapLine("<>")
    T.eq(#spoken, 2, "a line of only tags says nothing")
    KARTTEST.AdvanceTime(3.1)
    env.KART_Settings.ct.taunt.swapLine.sound = "off"
    KART.CT.ShowSwapLine("quiet")
    T.eq(#spoken, 2, "off does not speak")
    env.KART_Settings.ct.taunt.swapLine.sound = "warning"
    KART.CT.ShowSwapLine("warn")
    T.eq(#spoken, 2, "a sound kit does not also speak")
    T.eq(KARTTEST.sounds[1], 8959, "and still plays the kit")
    env.C_VoiceChat = nil
    env.KART_Settings.ct.taunt.swapLine.sound = "speech"
    KART.CT.ShowSwapLine("still shown")
    T.eq(KART.CT.swapLine.text:GetText(), "still shown", "a missing voice API still shows the line")
    T.eq(#spoken, 2, "and does not speak")
    env.C_VoiceChat = {
        SpeakText = function() spoken[#spoken + 1] = true end,
    }
    env.C_TTSSettings = nil
    KART.CT.ShowSwapLine("no settings")
    T.eq(#spoken, 2, "without text-to-speech settings nothing is spoken")
    env.Enum = nil
    env.C_VoiceChat = nil
    env.C_TTSSettings = nil
end

do
    TauntReady()
    KART.editModeActive = true
    KART.CT.RefreshSwapLine()
    T.truthy(KART.CT.swapLine and KART.CT.swapLine:IsShown(), "edit mode shows the line to place it")
    T.eq(KART.CT.swapLine:IsMouseEnabled(), true, "edit mode enables mouse on the line")
    T.truthy(KART.CT.swapLine.hit and KART.CT.swapLine.hit:IsShown(),
        "and a hit region so a frameless line can be dragged")
    KARTTEST.AdvanceTime(5)
    T.eq(KART.CT.swapLine:IsShown(), true, "edit mode does not auto-hide")
    KART.editModeActive = false
    KART.CT.RefreshSwapLine()
    T.eq(KART.CT.swapLine:IsShown(), false, "leaving edit mode hides the sample")
end

do
    TauntReady()
    env.KART_Settings.ct.taunt.swapLine = { testMode = true }
    KART.CT.RefreshSwapLine()
    T.truthy(KART.CT.swapLine and KART.CT.swapLine:IsShown(), "swap-line test mode shows the line")
    KARTTEST.AdvanceTime(5)
    T.eq(KART.CT.swapLine:IsShown(), true, "and does not auto-hide")
    env.KART_Settings.ct.taunt.swapLine.testMode = false
    KART.CT.RefreshSwapLine()
    T.eq(KART.CT.swapLine:IsShown(), false, "turning test mode off hides it")
end

do
    TauntReady()
    env.KART_Settings.ct.taunt.swapLine = { enabled = false, sound = "warning", testMode = true }
    KARTTEST.sounds = {}
    KART.CT.ShowSwapLine("now")
    T.eq(KART.CT.swapLine == nil or not KART.CT.swapLine:IsShown(), true,
        "a disabled swap line stays hidden")
    T.eq(#KARTTEST.sounds, 0, "and plays no sound")
    KART.editModeActive = true
    KART.CT.RefreshSwapLine()
    T.eq(KART.CT.swapLine == nil or not KART.CT.swapLine:IsShown(), true,
        "including in edit mode")
    KART.editModeActive = false
end

do
    TauntReady()
    KART.CT.ShowSwapLine("|cff00ff00hi|r")
    T.eq(KART.CT.swapLine.text:GetText(), "||cff00ff00hi||r",
        "swap-line text does not render UI escape pipes")
end

do
    TauntReady()
    env.KART_Settings.ctModuleEnabled = false
    KART.CT.Disable()
    KART.CT.ShowSwapLine("take it")
    T.truthy(KART.CT.swapLine and KART.CT.swapLine:IsShown(),
        "CT_ASK still shows with Co-Tank off")
    T.eq(KART.CT.swapLine.text:GetText(), "take it", "with the ping text")
end

-- ===== Taunt alert line =================================================================
local function AlertReady(extra)
    RaidTwoTanks()
    env.KART_Settings.ct.taunt = env.KART_Settings.ct.taunt or {}
    env.KART_Settings.ct.taunt.alert = extra or { enabled = true, duration = 3, fontSize = 24, outline = true }
    KART.L = KART.L or {}
    KART.L.CT_TAUNT_ALERT_VERB = "Taunted"
    KART.CT.alertLine = nil
    KART.CT.alertLineTimer = nil
end

do
    AlertReady()
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(), "a taunt shows the alert line")
    T.eq(KART.CT.alertLine.caster:GetText(), "Other", "caster name")
    T.eq(KART.CT.alertLine.verb:GetText(), "Taunted", "locale verb")
    T.eq(KART.CT.alertLine.target:GetText(), "Boss", "target name")
    T.truthy(KART.CT.alertLine.icon:GetTexture(), "spell icon is set")
    T.eq(KART.CT.alertLine.caster:IsShown(), false, "live alert is icon-only")
    T.eq(KART.CT.alertLine.icon:IsShown(), true, "with the taunt icon shown")
    KARTTEST.AdvanceTime(2.9)
    T.eq(KART.CT.alertLine:IsShown(), true, "still up before the duration")
    KARTTEST.AdvanceTime(0.2)
    T.eq(KART.CT.alertLine:IsShown(), false, "hides after 3 seconds")
end

do
    AlertReady({ enabled = true, duration = 1 })
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    KARTTEST.AdvanceTime(1.1)
    T.eq(KART.CT.alertLine:IsShown(), true, "leftover duration is unread")
    KARTTEST.AdvanceTime(2.0)
    T.eq(KART.CT.alertLine:IsShown(), false, "named toast uses the default 3s")
end

do
    AlertReady({ enabled = false })
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "disabled alert does not show")
end

do
    AlertReady({ enabled = true, testMode = true })
    KART.CT.RefreshAlertLine()
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(), "test mode shows the sample")
    T.eq(KART.CT.alertLine.caster:IsShown(), false, "without the name line")
    T.eq(KART.CT.alertLine.icon:IsShown(), true, "and with the taunt icon")
    T.truthy(KART.CT.alertLine.icon:GetTexture(), "sample icon has a texture")
    T.eq(KART.CT.alertLine:GetWidth(), 48, "sample is icon-sized")
    T.eq(KART.CT.alertLine:GetHeight(), 48, "and square")
    KARTTEST.AdvanceTime(10)
    T.eq(KART.CT.alertLine:IsShown(), true, "and does not auto-hide")
end

do
    AlertReady({ enabled = true })
    KART.editModeActive = true
    KART.CT.RefreshAlertLine()
    T.eq(KART.CT.alertLine:IsMouseEnabled(), true, "edit mode enables mouse")
    KART.editModeActive = false
    KART.CT.RefreshAlertLine()
    T.eq(KART.CT.alertLine:IsShown(), false, "leaving edit mode hides the sample")
end

do
    AlertReady({ enabled = true, testMode = true })
    env.KART_Settings.ctModuleEnabled = false
    KART.editModeActive = true
    KART.CT.RefreshAlertLine()
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "module off hides the sample even in edit mode")
    KART.editModeActive = false
end

do
    AlertReady()
    KART.CT.ShowAlertLine("|cff00ff00hi|r", 355, "Boss")
    T.eq(KART.CT.alertLine.caster:GetText(), "||cff00ff00hi||r",
        "caster pipes are escaped")
end

-- ===== Module off hides the alert (CT.Disable) ==========================================
do
    AlertReady({ enabled = true, testMode = true })
    KART.CT.RefreshAlertLine()
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(), "alert shown before module disable")
    KART.CT.Disable()
    T.eq(KART.CT.alertLine:IsShown(), false, "CT.Disable hides the alert line")
    T.eq(KART.CT.alertLineTimer, nil, "CT.Disable cancels the alert timer")
end

do
    AlertReady({ enabled = true, duration = 3 })
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(), "alert shown before module disable")
    KART.CT.Disable()
    T.eq(KART.CT.alertLine:IsShown(), false, "CT.Disable hides a live (non-preview) alert too")
    T.eq(KART.CT.alertLineTimer, nil, "CT.Disable cancels the live alert timer")
    T.eq(KART.CT.lastAlertAuraId, nil, "CT.Disable clears the last-seen aura id")
end

-- ===== Taunt alert watcher (UNIT_AURA) ==================================================
local function FireAura(unit, aura)
    KART.CT.OnUnitAura(unit, { addedAuras = { aura } })
end

do
    AlertReady({ enabled = false })
    FireAura("target", { spellId = 355, sourceUnit = "raid2", auraInstanceID = 1 })
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "alert off ignores a matching aura")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    FireAura("target", { spellId = 355, sourceUnit = "raid2", auraInstanceID = 2 })
    T.eq(KART.CT.alertLine.caster:GetText(), "Other", "group member taunt shows")
    T.eq(KART.CT.alertLine.target:GetText(), "Boss", "on the target unit name")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    FireAura("target", { spellId = 355, sourceUnit = "raid1", auraInstanceID = 3 })
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "own taunt does not show")
end

do
    AlertReady({ enabled = true, hideOwn = false })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    FireAura("target", { spellId = 355, sourceUnit = "raid1", auraInstanceID = 31 })
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(),
        "own taunt shows when hide-own is off")
end

do
    AlertReady({ enabled = true })
    KARTTEST.SetUnit("boss1", { name = "Fyrakk", realm = KARTTEST.realm, guid = "Creature-1" })
    KARTTEST.SetUnit("raid2pet", {
        name = "Fluffy", realm = KARTTEST.realm, guid = "Pet-1-CCCC",
        isPlayer = false, ownerGuid = "Player-1-BBBB",
    })
    FireAura("boss1", { spellId = 2649, sourceUnit = "raid2pet", auraInstanceID = 4 })
    T.eq(KART.CT.alertLine.caster:GetText(), "Other (Fluffy)", "pet taunt on a boss frame")
    T.eq(KART.CT.alertLine.target:GetText(), "Fyrakk", "dest is the boss unit")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KART.CT.OnUnitAura("target", { isFullUpdate = true })
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "full update without a matching aura does not toast")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KARTTEST.auras.target = {
        { name = "Taunt", spellId = 355, sourceUnit = "raid2", auraInstanceID = 80 },
    }
    KART.CT.OnUnitAura("target", { isFullUpdate = true })
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(),
        "full update still finds a co-tank taunt by spell id")
    KARTTEST.auras.target = nil
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    local secret = {}
    KARTTEST.secretValues[secret] = true
    KARTTEST.auras.target = {
        { name = "Taunt", spellId = 355, sourceUnit = secret, auraInstanceID = 81 },
    }
    KART.CT.OnUnitAura("target", { isFullUpdate = true })
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(),
        "secret caster still shows the taunt icon from the spell id")
    KARTTEST.secretValues[secret] = nil
    KARTTEST.auras.target = nil
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    local secret = {}
    KARTTEST.secretValues[secret] = true
    local ok = pcall(FireAura, "target", { spellId = secret, sourceUnit = "raid2", auraInstanceID = 5 })
    T.eq(ok, true, "secret spell id does not throw")
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "and does not show")
    KARTTEST.secretValues[secret] = nil
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KART.CT.lastAlertAuraId = nil
    local added = { { spellId = 355, sourceUnit = "raid2", auraInstanceID = 50 } }
    KARTTEST.secretValues[added] = true
    local ok, err = pcall(KART.CT.OnUnitAura, "target", { addedAuras = added })
    T.eq(ok, true, "secret addedAuras table does not throw: " .. tostring(err))
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "secret addedAuras is not iterated")
    KARTTEST.secretValues[added] = nil
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KART.CT.lastAlertAuraId = nil
    KARTTEST.auras.target = {
        { name = "Taunt", spellId = 355, sourceUnit = "raid2", auraInstanceID = 51 },
    }
    local added = {}
    KARTTEST.secretValues[added] = true
    KART.CT.OnUnitAura("target", { addedAuras = added })
    T.eq(KART.CT.alertLine.caster:GetText(), "Other", "secret payload still toasts via spell id")
    KARTTEST.secretValues[added] = nil
    KARTTEST.auras.target = nil
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KART.CT.OnSpellcastSucceeded("raid2", "Cast-1", 355)
    T.eq(KART.CT.alertLine.caster:GetText(), "Other", "co-tank spellcast shows")
    T.eq(KART.CT.alertLine.target:GetText(), "Boss", "dest is the current target")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KART.CT.OnSpellcastSucceeded("raid1", "Cast-2", 355)
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "own taunt does not toast locally")
end

do
    AlertReady({ enabled = true, hideOwn = false })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    KART.CT.OnSpellcastSucceeded("raid1", "Cast-own", 355)
    T.truthy(KART.CT.alertLine and KART.CT.alertLine:IsShown(),
        "own spellcast toasts when hide-own is off")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    local secret = {}
    KARTTEST.secretValues[secret] = true
    local origIsUnit = UnitIsUnit
    _G.UnitIsUnit = function(a, b)
        if a == "targettarget" or b == "targettarget" then return secret end
        return origIsUnit(a, b)
    end
    local ok = pcall(KART.CT.OnSpellcastSucceeded, "targettarget", "Cast-tt", 355)
    T.eq(ok, true, "targettarget spellcast does not throw")
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "and does not toast when own-ness is secret")
    _G.UnitIsUnit = origIsUnit
    KARTTEST.secretValues[secret] = nil
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    T.eq(KART.CT.AlertWatchUnits()[1], "target", "target is watched")
    T.eq(KART.CT.AlertWatchUnits()[3], "boss2", "and boss2, not only boss1")
end

do
    AlertReady({ enabled = true, fontSize = 28 })
    local f = KART.CT.StyleAlertLine()
    T.eq(f:GetWidth(), 28, "live frame is icon-sized, not a name line")
    T.eq(f:GetHeight(), 28, "and square like test mode")
end

do
    AlertReady({ enabled = true, fontSize = 80 })
    local f = KART.CT.StyleAlertLine()
    T.eq(f:GetWidth(), 80, "icon size goes past the old 48 cap")
end

do
    AlertReady({ enabled = true })
    local f = KART.CT.EnsureAlertLine()
    f:Hide()
    f.auras = { {} }
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.eq(f:IsShown(), false, "named toast does not overlay live aura strips")
end

do
    T.eq(KART.CT.AlertHideOwn(), true, "own taunt is hidden until opted out")
    T.eq(KART.CT.AlertAuraFilterString(), "HARMFUL|!PLAYER", "default filter drops own casts")
    local f = KART.CT.AlertAuraFilters()
    T.truthy(f.includeSpellIDs and f.includeSpellIDs[355], "Warrior Taunt is allowed")
    T.truthy(f.includeSpellIDs and f.includeSpellIDs[56222], "Dark Command is allowed")
    T.truthy(f.includeSpellIDs and f.includeSpellIDs[51399], "Death Grip aura is allowed")
    T.eq(f.includeSpellIDs and f.includeSpellIDs[871], nil, "Shield Wall is not a taunt")
    T.eq(f.includeSpellIDs and f.includeSpellIDs[188389], nil, "Flame Shock is not a taunt")
    AlertReady({ enabled = true, hideOwn = false })
    T.eq(KART.CT.AlertHideOwn(), false, "hide-own can be switched off")
    T.eq(KART.CT.AlertAuraFilterString(), "HARMFUL", "showing own uses HARMFUL")
end

do
    AlertReady({ enabled = true })
    KARTTEST.instance.instanceType = "arena"
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    FireAura("target", { spellId = 355, sourceUnit = "raid2", auraInstanceID = 6 })
    T.eq(KART.CT.alertLine == nil or not KART.CT.alertLine:IsShown(), true,
        "arena does not toast")
end

do
    AlertReady({ enabled = true })
    KARTTEST.target = { name = "Boss", realm = KARTTEST.realm }
    FireAura("target", { spellId = 355, sourceUnit = "raid2", auraInstanceID = 7 })
    KART.CT.alertLine:Hide()
    FireAura("target", { spellId = 355, sourceUnit = "raid2", auraInstanceID = 7 })
    T.eq(KART.CT.alertLine:IsShown(), false, "a repeat of the same aura instance does not re-show")
end

do
    TauntReady()
    local KASC = LibStub("KASC-1.0")
    local captured = {}
    local prev = KASC.Send
    KASC.Send = function(_, msg, ch, tgt, opts)
        captured[#captured + 1] = { msg = msg, ch = ch, tgt = tgt, prio = opts and opts.prio }
    end
    KART.CT.Ask()
    KASC.Send = prev
    T.eq(#captured, 1, "Ask also pings the co-tank over addon whisper")
    T.eq(captured[1].ch, "WHISPER", "on whisper")
    T.eq(captured[1].prio, "ALERT", "at ALERT so it is not stuck behind bulk")
    T.eq(captured[1].msg, "CT_ASK:Other, please taunt!", "carrying the filled ask line")
end

do
    TauntReady()
    KARTTEST.inCombat = true
    T.eq(KART.CT.CreateAskMacro(), "combat", "combat refuses a new macro")
    T.eq(#KARTTEST.macroCalls, 0, "and does not call CreateMacro")
    KARTTEST.inCombat = false
    T.eq(KART.CT.CreateAskMacro(), "created", "out of combat writes the macro")
    T.eq(KARTTEST.macros[1].name, "KART Ask Taunt", "under a 16-char name")
    T.truthy(KARTTEST.macros[1].body:find("KART.CT.Ask", 1, true), "body calls Ask")
end

do
    TauntReady()
    T.eq(KART.CT.ShouldShowAskButton(), true, "ask button shows in a dungeon with a co-tank")
    env.KART_Settings.ct.taunt.button = false
    T.eq(KART.CT.ShouldShowAskButton(), false, "and hides when the button is off")
end

do
    TauntReady({ button = true, buttonOnlyInRaid = true,
        announce = false, channels = { WHISPER = true } })
    KARTTEST.SetGroupIsRaid(false)
    T.eq(KART.CT.ShouldShowAskButton(), false, "only-in-raid hides the button in a 5-man")
end

do
    TauntReady({ button = true, locked = false, announce = false,
        channels = { WHISPER = true } })
    env.KART_Settings.ct.taunt.locked = false
    KARTTEST.instance.instanceType = "arena"
    T.eq(KART.CT.ShouldShowAskButton(), false, "unlock does not show the ask button in an arena")
end

do
    local secret = {}
    KARTTEST.secretValues[secret] = true
    T.eq(KART.CT.BarPass(secret), secret, "BarPass leaves a secret value alone")
    T.eq(KART.CT.BarPass(nil), 0, "and nil becomes 0")
    T.eq(KART.CT.BarPass(40), 40, "and a real number passes through")
    T.eq(KART.CT.AbsorbFill(40000, 3000, 50000), 43000, "absorb fill is health plus absorb")
    T.eq(KART.CT.AbsorbFill(40000, 20000, 50000), 50000, "and clamps to max")
    local start, shown = KART.CT.HealAbsorbSpan(40000, 500, 50000)
    T.eq(start, 39500, "heal absorb starts inside current health")
    T.eq(shown, 500, "and is the absorb amount")
    T.eq(KART.CT.AbsorbFill(secret, 3000, 50000), nil, "secret health skips the overlay number")
    KARTTEST.secretValues[secret] = nil
end

do
    RaidTwoTanks()
    env.KART_Settings.ct.testMode = false
    KART.CT.hosted = nil
    KART.CT.row = nil
    KART.CT.EnsureRow()
    KART.CT.BuildStrips(KART.CT.row)
    local dummy = KART.CT.row.debuffs and KART.CT.row.debuffs.dummyIcons
    T.eq(dummy and dummy[1] or nil, nil, "live row without AuraContainer does not invent dummy icons")
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    KART.CT.previewRow = nil
    KART.CT.hosted = nil
    KART.CT.pendingHost = nil
    KART.CT.pendingRelease = nil
    RaidTwoTanks()
    KART.CT.Enable()
    T.eq(KART.CT.snap.name, "Other", "live row shows the co-tank")
    KARTTEST.inCombat = true
    KART.CT.HostPreview()
    T.eq(KART.CT.hosted, true, "settings preview may host in combat")
    T.eq(KART.CT.Invented(), false, "but the world row stays live")
    T.eq(KART.CT.snap.name, "Other", "and the live name is not replaced with Testtank")
    KARTTEST.inCombat = false
    KART.CT.ReleasePreview()
    KART.CT.hosted = nil
end

do
    KART.CT.row = nil
    KART.CT.previewRow = nil
    KART.CT.hosted = nil
    KART.CT.pendingHost = nil
    KART.CT.pendingRelease = nil
    RaidTwoTanks()
    env.KART_Settings.ct.testMode = true
    KARTTEST.instance.instanceType = "none"
    local slot = CreateFrame("Frame", "KARTTEST_CtSlot", UIParent)
    KART.CtPreviewSlot = slot
    KART.CT.Enable()
    KART.CT.HostPreview()
    T.eq(KART.CT.row:GetParent(), UIParent, "test mode keeps the world row on UIParent")
    T.eq(KART.CT.row:IsShown(), true, "and still shows it while the Co-Tank tab is open")
    T.eq(KART.CT.previewRow:GetParent(), slot, "the tab preview is a separate row")
    T.eq(KART.CT.previewRow:IsShown(), true, "and the preview is shown")
    T.truthy(KART.CT.previewRow.debuffs and KART.CT.previewRow.debuffs.dummyIcons
        and KART.CT.previewRow.debuffs.dummyIcons[1], "preview shows dummy debuffs")
    T.truthy(KART.CT.previewRow.buffs and KART.CT.previewRow.buffs.dummyIcons
        and KART.CT.previewRow.buffs.dummyIcons[1], "preview shows dummy buffs")
    T.truthy(KART.CT.row.debuffs and KART.CT.row.debuffs.dummyIcons
        and KART.CT.row.debuffs.dummyIcons[1], "test mode shows dummy debuffs on the world row")
    KARTTEST.inCombat = true
    env.KART_Settings.ctModuleEnabled = false
    KART.CT.Disable()
    T.eq(KART.CT.row:GetParent(), UIParent, "combat disable leaves the world row on UIParent")
    KARTTEST.inCombat = false
    KART.CT.OnRegenEnabled()
    T.eq(KART.CT.row:GetParent(), UIParent, "regen keeps the world row on UIParent")
    KART.CtPreviewSlot = nil
end

do
    KART.CT.row = nil
    KART.CT.EnsureRow()
    local nameParent = KART.CT.row.nameText and KART.CT.row.nameText:GetParent()
    T.truthy(nameParent and nameParent ~= KART.CT.row, "name text is not parented to the row")
    T.truthy(nameParent:GetFrameLevel() > KART.CT.row.health:GetFrameLevel(),
        "name overlay sits above the health bar")
end

do
    RaidTwoTanks()
    KART.CT.hosted = true
    KART.CT.pendingHost = nil
    KART.CT.pendingRelease = nil
    KARTTEST.inCombat = true
    KART.CT.ReleasePreview()
    KART.CT.HostPreview()
    T.eq(KART.CT.hosted, true, "open after close in combat still hosts the preview")
    T.eq(KART.CT.pendingRelease, nil, "and does not keep a stale release")
    KARTTEST.inCombat = false
    KART.CT.hosted = nil
    KART.CT.pendingHost = nil
end

do
    RaidTwoTanks()
    env.KART_Settings.ct.locked = false
    KARTTEST.instance.instanceType = "none"
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK",
          class = "WARRIOR", classFile = "WARRIOR" },
    })
    KARTTEST.activeUnit = "raid1"
    KART.CT.watchedUnit = nil
    KART.CT.snap = {}
    KART.CT.OnUnitEvent("UNIT_HEALTH")
    T.eq(KART.CT.snap.name, "No tanks in the group", "no co-tank does not paint the player as the row")
end

do
    local utils = assert(io.open("Utils.lua", "r")):read("*a")
    T.truthy(utils:find("taunt = {", 1, true), "ct defaults include a taunt blob")
    T.truthy(utils:find("schemaVersion = 4", 1, true), "schemaVersion is 4")
    T.truthy(utils:find("healthTexture = ", 1, true), "ct defaults include healthTexture")
    T.truthy(utils:find("gradient = false", 1, true), "ct defaults include gradient off")
end

do
    RaidTwoTanks()
    KARTTEST.instance.instanceType = "none"
    env.KART_Settings.ct.locked = true
    KART.editModeActive = false
    T.eq(KART.CT.ShouldShow(), false, "locked hides in town without edit mode")
    KART.editModeActive = true
    T.eq(KART.CT.ShouldShow(), true, "edit mode shows in town while locked")
end

do
    env.KART_Settings.ctModuleEnabled = true
    env.KART_Settings.ct.testMode = false
    env.KART_Settings.ct.locked = true
    KARTTEST.instance.instanceType = "none"
    KARTTEST.solo = { player = true }
    KARTTEST.activeUnit = "player"
    KART.editModeActive = true
    T.eq(KART.CT.ShouldShow(), true, "edit mode shows the row with nobody else around")
    KART.CT.Refresh()
    T.eq(KART.CT.snap.name, "Testtank", "and paints the dummy co-tank so the row is placeable")
    KART.editModeActive = false
    KARTTEST.solo = {}
end

do
    RaidTwoTanks()
    env.KART_Settings.ct.locked = true
    KART.editModeActive = true
    KART.CT.EnsureRow()
    local moved = false
    KART.CT.row.StartMoving = function() moved = true end
    KART.CT.row:GetScript("OnDragStart")(KART.CT.row)
    T.truthy(moved, "edit mode allows dragging a locked co-tank row")
end

do
    TauntReady({ button = true, locked = true, announce = false, channels = { WHISPER = true } })
    KARTTEST.instance.instanceType = "none"
    KART.editModeActive = true
    T.eq(KART.CT.ShouldShowAskButton(), true, "edit mode shows the ask button in town while locked")
    local btn = KART.CT.EnsureAskButton()
    local moved = false
    btn.StartMoving = function() moved = true end
    btn:GetScript("OnDragStart")(btn)
    T.truthy(moved, "edit mode allows dragging a locked ask button")
    KART.L.BTN_CT_TAKE_IT = "Take it"
    KART.CT.RefreshAskButton()
    T.eq(btn.text and btn.text:GetText(), "Take it", "ask button caption is the take-it locale")
    T.eq(btn.icon and btn.icon:IsShown(), false, "taunt icon is not shown")
    T.truthy(btn:GetWidth() > btn:GetHeight(), "label makes the button wider than a square")
    KART.UI = { lastFont = "Interface\\Fonts\\Custom.ttf", lastContentSize = 14 }
    local seen
    btn.text.SetFont = function(_, path, size) seen = path .. ":" .. tostring(size) end
    KART.CT.RefreshAskButton()
    T.eq(seen, "Interface\\Fonts\\Custom.ttf:14", "ask button uses KAUI content font before measuring width")
    KART.UI = nil
end

do
    RaidTwoTanks()
    env.KART_Settings.ct.testMode = true
    KART.UI = { lastFont = "Interface\\Fonts\\Custom.ttf" }
    KART.CT.row = nil
    local row = KART.CT.EnsureRow()
    local seen
    row.nameText.SetFont = function(_, path) seen = path end
    local snap = KART.CT.BlankSnapshot({})
    KART.CT.FillTestSnapshot(snap)
    KART.CT.Paint(snap, row)
    T.eq(seen, "Interface\\Fonts\\Custom.ttf", "name uses KAUI content font when set")
    KART.UI = nil
end

do
    RaidTwoTanks()
    env.KART_Settings.ct.gradient = true
    env.KART_Settings.ct.gradientFrom = { r = 0.2, g = 0.8, b = 0.2 }
    env.KART_Settings.ct.gradientTo = { r = 0.8, g = 0.2, b = 0.2 }
    env.KART_Settings.ct.testMode = true
    KART.CT.hosted = true
    local row = KART.CT.EnsurePreviewRow()
    KART.CT.ApplyLayout()
    local bar = row.health
    T.truthy(bar and bar.kartFillTex, "preview health bar has a fill texture")
    local grads, barColors = 0, 0
    bar.kartFillTex.SetGradient = function()
        grads = grads + 1
        return true
    end
    bar.SetStatusBarColor = function()
        barColors = barColors + 1
    end
    local snap = KART.CT.BlankSnapshot({})
    KART.CT.FillTestSnapshot(snap)
    KART.CT.Paint(snap, row)
    T.truthy(grads > 0, "Paint re-applies the gradient so a solid fill cannot wipe it")
    T.eq(barColors, 0, "and does not SetStatusBarColor over the gradient")
    KART.CT.hosted = nil
end

do
    local KAUtil = LibStub("KAUtil-1.0")
    local utilsEnv = setmetatable({}, { __index = _G })
    utilsEnv.KART = { L = {} }
    local chunk = assert(loadstring(assert(io.open("Utils.lua", "r")):read("*a"), "@Utils.lua"))
    setfenv(chunk, utilsEnv)
    chunk("KeineAhnungRaidTools", utilsEnv.KART)
    local old = { ct = { width = 200, locked = true } }
    KAUtil.MergeDefaults(old, utilsEnv.KART.Defaults)
    T.eq(old.ct.schemaVersion, 4, "MergeDefaults fills ct.schemaVersion from defaults")
    T.eq(old.ct.width, 200, "MergeDefaults preserves existing ct.width")
    T.truthy(old.ct.healthTexture, "MergeDefaults fills healthTexture on old profiles")
    T.eq(old.ct.gradient, false, "MergeDefaults fills gradient default")
    T.truthy(old.ct.gradientFrom and old.ct.gradientFrom.r, "MergeDefaults fills gradientFrom")
    T.truthy(old.ct.gradientTo and old.ct.gradientTo.r, "MergeDefaults fills gradientTo")
    T.eq(old.ct.buffs.hideLongDuration, true, "MergeDefaults fills buff long-duration hide on old profiles")
    T.eq(old.ct.debuffs.size, 28, "MergeDefaults fills the larger debuff size on old profiles without a strip blob")
    local world = { ct = { schemaVersion = 3, taunt = { onlyInInstance = false } } }
    KAUtil.MergeDefaults(world, utilsEnv.KART.Defaults)
    T.eq(world.ct.taunt.onlyInInstance, false, "MergeDefaults keeps a saved onlyInInstance")
    T.is_nil(world.ct.taunt.onlyInDungeon, "dungeon announce is not a default")
    KART.CT.MigrateProfile(world.ct)
    T.eq(world.ct.schemaVersion, 4, "v3 profile still lands on schema 4")
    T.eq(world.ct.taunt.onlyInInstance, false, "migrate does not rewrite onlyInInstance")
    T.is_nil(world.ct.taunt.onlyInDungeon, "migrate does not invent a dungeon flag")
    T.eq(old.ct.taunt.alert.enabled, false, "alert defaults off")
    T.eq(old.ct.taunt.alert.hideOwn, true, "alert hides own taunt by default")
end

do
    local core = assert(io.open("Core.lua", "r")):read("*a")
    local settings = assert(io.open("CoTankSettings.lua", "r")):read("*a")
    local hook = settings:match('RegisterModule%("cotank".-OnStyleUpdate = function%(%)(.-)\n        end,')
    T.truthy(core:find('CallModuleHook("OnStyleUpdate")', 1, true),
        "UpdateStyles runs the module style hooks")
    T.truthy(hook and hook:find("RefreshAskButton", 1, true) and hook:find("KART.CtFlyout:SetScale", 1, true),
        "the Co-Tank style hook resizes the take-it button after a font change")
end

do
    local factory = { schemaVersion = 1, debuffs = { size = 22, spacing = 1 } }
    KART.CT.MigrateProfile(factory)
    T.eq(factory.schemaVersion, 4, "v1 profile schema moves to 4")
    T.eq(factory.debuffs.size, 28, "factory 22px debuffs become 28px")
    T.eq(factory.debuffs.spacing, 6, "factory 1px gap becomes 6px")
    local custom = { schemaVersion = 1, debuffs = { size = 30, spacing = 2 } }
    KART.CT.MigrateProfile(custom)
    T.eq(custom.debuffs.size, 30, "a custom debuff size is left alone")
    T.eq(custom.debuffs.spacing, 2, "a custom gap is left alone")
    T.eq(custom.schemaVersion, 4, "custom v1 still marks schema 4")
    KART.CT.MigrateProfile(custom)
    T.eq(custom.debuffs.size, 30, "a second migrate does not touch v4")
    T.eq(custom.debuffs.spacing, 2, "and does not rewrite a custom gap")
    local v2 = { schemaVersion = 2, debuffs = { size = 28, spacing = 4 } }
    KART.CT.MigrateProfile(v2)
    T.eq(v2.schemaVersion, 4, "v2 factory schema moves to 4")
    T.eq(v2.debuffs.spacing, 6, "factory 4px gap becomes 6px")
    local keep = { schemaVersion = 2, debuffs = { size = 28, spacing = 5 } }
    KART.CT.MigrateProfile(keep)
    T.eq(keep.debuffs.spacing, 5, "a custom v2 gap is left alone")
    T.eq(keep.schemaVersion, 4, "custom v2 still marks schema 4")
    local world = { schemaVersion = 3, taunt = { onlyInInstance = false } }
    KART.CT.MigrateProfile(world)
    T.eq(world.schemaVersion, 4, "v3 taunt schema moves to 4")
    T.eq(world.taunt.onlyInInstance, false, "migrate leaves the saved instance flag")
    T.is_nil(world.taunt.onlyInDungeon, "migrate does not split dungeon")
    T.is_nil(world.taunt.onlyInRaid, "migrate does not split raid")
    local split = { schemaVersion = 4, taunt = { onlyInDungeon = true, onlyInRaid = false } }
    KART.CT.MigrateProfile(split)
    T.eq(split.taunt.onlyInRaid, false, "a v4 profile is left alone")
end

local function TargetEdgeShown(row)
    local e = row and row.targetEdges and row.targetEdges[1]
    return e and e.tex and e.tex:IsShown() and true or false
end

do
    KART.CT.previewState = nil
    local snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.eq(snap.inRange, true, "test snapshot starts in range")
    T.eq(snap.dead, false, "and alive")
    T.eq(snap.offline, false, "and online")
    KART.CT.previewState = "oor"
    snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.eq(snap.inRange, false, "oor preview leaves range")
    T.eq(snap.dead, false, "without killing the tank")
    KART.CT.previewState = "dead"
    snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.eq(snap.dead, true, "dead preview kills the tank")
    T.eq(snap.health, 0, "and zeros health")
    KART.CT.previewState = "offline"
    snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.eq(snap.offline, true, "offline preview marks them offline")
    KART.CT.previewState = nil
end

do
    KART.CT.events = nil
    KART.CT.row = nil
    KART.CT.previewRow = nil
    KART.CT.hosted = nil
    KART.CT.previewState = nil
    local other = { name = "Other", realm = KARTTEST.realm, guid = "Player-1-BBBB",
                    role = "TANK", class = "PALADIN", classFile = "PALADIN",
                    health = 40000, healthMax = 50000 }
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = "TANK",
          class = "WARRIOR", classFile = "WARRIOR" },
        other,
    })
    KARTTEST.activeUnit = "raid1"
    KARTTEST.instance = { name = "Somewhere", instanceType = "raid", difficultyID = 14, difficultyName = "Normal" }
    KARTTEST.target = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            testMode = false,
            targetBorder = { show = true, size = 2, color = { r = 1, g = 0.85, b = 0.2 } },
        },
    }
    KART.CT.Enable()
    T.eq(TargetEdgeShown(KART.CT.row), false, "live row hides the target border off-target")
    KARTTEST.target = other
    KART.CT.Refresh()
    T.eq(TargetEdgeShown(KART.CT.row), true, "and shows it when the co-tank is targeted")
    KARTTEST.target = nil
    KART.CT.Refresh()
    T.eq(TargetEdgeShown(KART.CT.row), false, "and hides it again when the target drops")
end

do
    KART.CT.row = nil
    KART.CT.previewRow = nil
    KART.CT.hosted = true
    KART.CT.previewState = nil
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = {
            testMode = false,
            rangeFade = true, rangeAlpha = 0.4, deadFade = 0.35, offlineFade = 0.35,
            targetBorder = { show = true, size = 2, color = { r = 1, g = 0.85, b = 0.2 } },
        },
    }
    local slot = CreateFrame("Frame", "KARTTEST_CtPreviewBorder", UIParent)
    KART.CtPreviewSlot = slot
    local row = KART.CT.EnsurePreviewRow()
    KART.CT.RefreshPreview()
    T.eq(TargetEdgeShown(row), true, "settings preview shows the target border without test mode")
    T.eq(row:GetAlpha(), 1, "and stays full alpha while healthy")
    env.KART_Settings.ct.targetBorder.show = false
    KART.CT.RefreshPreview()
    T.eq(TargetEdgeShown(row), false, "turning the setting off hides it on the preview")
    env.KART_Settings.ct.targetBorder.show = true
    KART.CT.SetPreviewState("oor")
    T.eq(row:GetAlpha(), 0.4, "oor preview uses range fade")
    T.eq(TargetEdgeShown(row), true, "and still shows the target border")
    KART.CT.SetPreviewState("dead")
    T.eq(row:GetAlpha(), 0.35, "dead preview uses dead fade")
    KART.CT.SetPreviewState("ok")
    T.eq(row:GetAlpha(), 1, "healthy preview restores full alpha")
    KART.CT.hosted = nil
    KART.CtPreviewSlot = nil
    KART.CT.previewState = nil
end

do
    local secret = {}
    KARTTEST.secretValues[secret] = true
    local saved = {
        UnitHealthPercent = _G.UnitHealthPercent,
        UnitHealthMissing = _G.UnitHealthMissing,
        AbbreviateNumbers = _G.AbbreviateNumbers,
        C_StringUtil = _G.C_StringUtil,
        CurveConstants = _G.CurveConstants,
        C_CurveUtil = _G.C_CurveUtil,
        CreateColor = _G.CreateColor,
    }
    local curveType = _G.Enum.LuaCurveType
    _G.CurveConstants = { ScaleTo100 = {} }
    _G.AbbreviateNumbers = function(n) return "40K:" .. tostring(n) end
    _G.UnitHealthMissing = function() return 10 end
    _G.C_StringUtil = {
        RoundToNearestString = function() return "80" end,
    }
    _G.UnitHealthPercent = function(_, _, curve)
        if curve == _G.CurveConstants.ScaleTo100 then return 0.8 end
        return 0.2, 0.9, 0.3, 1
    end
    KART.CT.EnsureRow()
    local fs = KART.CT.row.healthText
    local snap = {
        health = secret, healthMax = secret, unit = "raid2", classFile = "DEATHKNIGHT",
    }
    local ct = { healthText = "both" }
    KART.CT.ApplyHealthText(fs, snap, ct)
    T.eq(fs:GetText(), "40K:" .. tostring(_G.UnitHealth("raid2")) .. " / 80%",
        "secret health text uses the unit apis")
    T.eq(KART.CT.FormatHealthText(snap, ct), "", "plain formatter still refuses a secret")
    ct.healthText = "percent"
    KART.CT.ApplyHealthText(fs, snap, ct)
    T.eq(fs:GetText(), "80%", "percent mode is the rounded unit percent")
    ct.healthText = "deficit"
    KART.CT.ApplyHealthText(fs, snap, ct)
    T.eq(fs:GetText(), "40K:10", "deficit mode abbreviates missing health")

    local calls = {}
    local bar = { SetStatusBarColor = function(_, ...) calls[#calls + 1] = { ... } end }
    local noUnit = { health = secret, healthMax = secret, classFile = "DEATHKNIGHT" }
    KART.CT.ApplyHealthBarColor(bar, noUnit, { healthColor = "health" })
    local dk = _G.RAID_CLASS_COLORS.DEATHKNIGHT
    T.eq(calls[1][1], dk.r, "without a unit the secret bar stays on the class color")
    T.eq(calls[1][2], dk.g, "class green")
    T.eq(calls[1][3], dk.b, "class blue")

    _G.C_CurveUtil = {
        CreateColorCurve = function()
            return { SetType = function() end, AddPoint = function() end }
        end,
    }
    _G.CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
    _G.Enum.LuaCurveType = { Linear = 0 }
    calls = {}
    KART.CT.ApplyHealthBarColor(bar, snap, {
        healthColor = "health",
        healthLow = { r = 1, g = 0, b = 0 },
        healthMid = { r = 1, g = 1, b = 0 },
        healthHigh = { r = 0, g = 1, b = 0 },
    })
    T.eq(calls[1][1], 0.2, "color curve four-values paint the bar")
    T.eq(calls[1][2], 0.9, "green from the curve")
    T.eq(calls[1][4], 1, "alpha from the curve")
    local color = { GetRGBA = function() return 0.4, 0.5, 0.6, 0.7 end }
    _G.UnitHealthPercent = function() return color end
    calls = {}
    KART.CT.ApplyHealthBarColor(bar, snap, {
        healthColor = "health",
        healthLow = { r = 0, g = 0, b = 1 },
        healthMid = { r = 0, g = 0, b = 1 },
        healthHigh = { r = 0, g = 0, b = 1 },
    })
    T.eq(calls[1][1], 0.4, "a color object is unpacked")
    T.eq(calls[1][4], 0.7, "object alpha")

    for name, value in pairs(saved) do _G[name] = value end
    _G.Enum.LuaCurveType = curveType
    KARTTEST.secretValues[secret] = nil
end

do
    local saved = _G.secretwrap
    local seen = {}
    _G.secretwrap = function(v)
        local wrapped = { wrapped = v }
        KARTTEST.secretValues[wrapped] = true
        seen[#seen + 1] = v
        return wrapped
    end
    env.KART_Settings = { ct = { previewSecrets = true } }
    KART.CT.previewState = "dead"
    local snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.eq(KART.CT.IsSecret(snap.health), true, "secret preview wraps health")
    T.eq(KART.CT.IsSecret(snap.healthMax), true, "and the max")
    T.eq(KART.CT.IsSecret(snap.absorb), true, "and the absorb")
    T.eq(snap.healAbsorb, 0, "heal absorb stays a plain zero")
    T.eq(seen[1], 0, "dead preview wraps the zero, not the living sample")
    T.truthy(UnitExists("player"), "the player exists, so a player unit would be taken")
    T.eq(snap.unit, nil, "the secret preview stays on the sample, not the player's health")
    env.KART_Settings.ct.previewSecrets = false
    KART.CT.previewState = nil
    snap = KART.CT.FillTestSnapshot(KART.CT.BlankSnapshot({}))
    T.eq(snap.health, 40000, "the switch off keeps the plain sample")
    T.eq(KART.CT.IsSecret(snap.health), false, "and does not wrap it")
    _G.secretwrap = saved
end

do
    local saved = _G.C_StringUtil
    local points = {}
    _G.C_StringUtil = {
        CreateNumericRuleFormatter = function()
            return {
                AddBreakpoint = function(_, point) points[#points + 1] = point end,
            }
        end,
    }
    local opts = KART.CT.AuraDurationOptions()
    T.truthy(opts.textFormatter, "duration text receives the formatter")
    T.eq(points[1].threshold, 0, "under 3s keeps a tenth")
    T.eq(points[1].format, "%.1f", "one decimal")
    T.eq(points[2].threshold, 3, "from 3s whole seconds")
    T.eq(points[3].threshold, 60, "from 60s minutes")
    T.eq(points[3].components[1].div, 60, "minutes component")
    _G.C_StringUtil = nil
    -- The formatter is cached once it is built. A missing API still returns
    -- the built one. Clearing the global must not be required to see {}.
    T.truthy(KART.CT.AuraDurationOptions().textFormatter, "the formatter stays for the session")
    _G.C_StringUtil = saved
end

do
    local added, removed = {}, {}
    local savedAdd = _G.C_UnitAuras.AddAuraSound
    local savedRemove = _G.C_UnitAuras.RemoveAuraSound
    local savedTrigger = _G.Enum.UnitAuraSoundTrigger
    _G.Enum.UnitAuraSoundTrigger = { Added = 0 }
    _G.C_UnitAuras.AddAuraSound = function(trigger, info)
        added[#added + 1] = { trigger = trigger, info = info }
        return #added
    end
    _G.C_UnitAuras.RemoveAuraSound = function(id)
        removed[#removed + 1] = id
    end
    local units = KART.CT.AlertWatchUnits()
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = { taunt = { alert = { enabled = true, sound = true } } },
    }
    KART.CT.tauntSoundIds = nil
    KART.CT.tauntSoundKey = nil
    KART.CT.SyncTauntSounds()
    T.eq(#added, #units * 12, "one sound per taunt spell on each watched enemy")
    T.eq(added[1].trigger, 0, "trigger is applied")
    T.eq(added[1].info.unitToken, "target", "first token is the alert target")
    T.eq(added[1].info.throttleSeconds, 0, "no throttle, a swap still plays")
    T.eq(added[1].info.soundFileID, 567397, "raid warning file id, not the sound kit")
    local sawBoss, sawRaid = false, false
    for i = 1, #added do
        if added[i].info.unitToken == "boss8" then sawBoss = true end
        if added[i].info.unitToken == "raid2" then sawRaid = true end
        T.eq(added[i].info.spellID ~= nil, true, "each registration names a spell")
    end
    T.eq(sawBoss, true, "boss8 is registered")
    T.eq(sawRaid, false, "a co-tank token is not a taunt target")
    local before = #added
    KART.CT.SyncTauntSounds()
    T.eq(#added, before, "a second sync does not register again")
    env.KART_Settings.ct.taunt.alert.sound = false
    KART.CT.SyncTauntSounds()
    T.eq(#removed, before, "turning the sound off removes every id")
    T.eq(KART.CT.tauntSoundIds, nil, "and forgets them")

    added, removed = {}, {}
    env.KART_Settings.ct.taunt.alert.sound = true
    KARTTEST.inCombat = true
    KART.CT.SyncTauntSounds()
    T.eq(#added, 0, "combat does not register")
    T.eq(KART.CT.pendingTauntSounds, true, "and waits for regen")
    KARTTEST.inCombat = false
    KART.CT.SyncTauntSounds()
    T.eq(#added, #units * 12, "regen registers")

    local wasEditing = KART.editModeActive
    KART.editModeActive = false
    KARTTEST.sounds = {}
    if KART.CT.alertLine then KART.CT.alertLine.auras = nil end
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.eq(#(KARTTEST.sounds or {}), 0, "registered engine sound is not played again from lua")
    KART.CT.ClearTauntSounds()
    KART.CT.alertLine.auras = nil
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.eq(KARTTEST.sounds[#KARTTEST.sounds], 8959, "without the engine registration lua plays the kit")

    env.KART_Settings.ct.taunt.alert.sound = false
    local n = #KARTTEST.sounds
    KART.CT.ShowAlertLine("Other", 355, "Boss")
    T.eq(#KARTTEST.sounds, n, "sound off stays quiet")

    _G.C_UnitAuras.AddAuraSound = savedAdd
    _G.C_UnitAuras.RemoveAuraSound = savedRemove
    _G.Enum.UnitAuraSoundTrigger = savedTrigger
    KART.CT.tauntSoundIds = nil
    KART.CT.tauntSoundKey = nil
    KART.CT.pendingTauntSounds = nil
    KARTTEST.inCombat = false
    KART.editModeActive = wasEditing
end

do
    local lines = KART.CT.ProbeSecrets()
    local joined = table.concat(lines, "\n")
    T.truthy(joined:find("curve api missing", 1, true), "probe names a missing curve api")
    T.truthy(joined:find("wrap missing", 1, true), "probe names a missing secretwrap")
    T.truthy(joined:find("taunt sounds", 1, true), "probe counts registrations")
end

-- Live NumericRuleFormatterAPI is ObjectType Userdata. A fresh load skips the
-- formatter the earlier tests cached for the session.
do
    local fresh = setmetatable({}, { __index = _G })
    fresh.KART_Settings = {}
    local kart = { L = {} }
    fresh.KART = kart
    function kart.IsEditModeActive() return false end
    for _, path in ipairs({ "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua" }) do
        local handle = assert(io.open(path, "r"))
        local chunk = assert(loadstring(handle:read("*a"), "@" .. path))
        handle:close()
        setfenv(chunk, fresh)
        chunk("KeineAhnungRaidTools", kart)
    end
    local points = {}
    local savedString = _G.C_StringUtil
    local formatter = newproxy(true)
    getmetatable(formatter).__index = {
        AddBreakpoint = function(_, point) points[#points + 1] = point end,
    }
    _G.C_StringUtil = {
        CreateNumericRuleFormatter = function() return formatter end,
    }
    local opts = kart.CT.AuraDurationOptions()
    T.eq(opts.textFormatter, formatter, "a userdata duration formatter is kept")
    T.eq(points[1] and points[1].format, "%.1f", "and gets the tenth under 3s")
    _G.C_StringUtil = savedString
end

-- Equality on a secret throws in the client. Lua 5.1 never calls __eq against
-- nil, so a line hook stands in: it fails when a line compares a local that
-- holds a secret with nil and the same line has not asked IsSecret first.
do
    local watched = { ["@CoTank.lua"] = true, ["@CoTankUI.lua"] = true, ["@CoTankTaunt.lua"] = true }
    local sources = {}
    local function SourceLines(source)
        if sources[source] then return sources[source] end
        local lines = {}
        local handle = assert(io.open(source:sub(2), "r"))
        for line in handle:lines() do lines[#lines + 1] = line end
        handle:close()
        sources[source] = lines
        return lines
    end
    local function LocalValue(level, name)
        local i = 1
        local found, value = false, nil
        while true do
            local n, v = debug.getlocal(level, i)
            if not n then break end
            if n == name then found, value = true, v end
            i = i + 1
        end
        return found, value
    end
    local function NoBareSecretCompare(fn)
        local bad
        debug.sethook(function(_, lineNo)
            local info = debug.getinfo(2, "S")
            if bad or not info or not watched[info.source] then return end
            local line = SourceLines(info.source)[lineNo] or ""
            for at, name in line:gmatch("()([%a_][%w_]*)%s*[=~]=%s*nil") do
                local found, value = LocalValue(3, name)
                local asked = line:find("IsSecret(" .. name .. ")", 1, true)
                if found and KARTTEST.secretValues[value] and not (asked and asked < at) then
                    bad = info.source .. ":" .. lineNo
                end
            end
        end, "l")
        local ok, err = pcall(fn)
        debug.sethook()
        return ok and bad == nil, bad or err
    end
    local secret = newproxy(true)
    getmetatable(secret).__index = function() error("secret indexed") end
    KARTTEST.secretValues[secret] = true
    local CT = KART.CT
    local painted
    local bar = { SetStatusBarColor = function() painted = true end }
    local ok, where = NoBareSecretCompare(function()
        CT.PaintCurveColor(bar, secret, secret, secret, secret)
    end)
    T.truthy(ok, "PaintCurveColor asks IsSecret before nil: " .. tostring(where))
    T.truthy(painted, "and paints four secret components")
    local savedWrap = _G.secretwrap
    _G.secretwrap = function() return secret end
    ok, where = NoBareSecretCompare(function() CT.WrapSecret(1) end)
    T.truthy(ok, "WrapSecret asks IsSecret before nil: " .. tostring(where))
    _G.secretwrap = savedWrap
    ok, where = NoBareSecretCompare(function() CT.IsTaunt(secret) end)
    T.truthy(ok, "IsTaunt asks IsSecret before nil: " .. tostring(where))
    local savedAuras = _G.C_UnitAuras
    _G.C_UnitAuras = setmetatable({ GetUnitAuraBySpellID = function() return secret end },
        { __index = savedAuras })
    ok, where = NoBareSecretCompare(function() CT.FindAlertTauntSpell() end)
    T.truthy(ok, "FindAlertTauntSpell asks IsSecret before nil: " .. tostring(where))
    _G.C_UnitAuras = savedAuras
    local savedName = _G.UnitName
    _G.UnitName = function() return secret end
    ok, where = NoBareSecretCompare(function() CT.AlertCasterLabel("raid2") end)
    T.truthy(ok, "PublicString asks IsSecret before nil: " .. tostring(where))
    _G.UnitName = savedName
    local savedProbe = {
        UnitHealthPercent = _G.UnitHealthPercent, C_CurveUtil = _G.C_CurveUtil,
        CreateColor = _G.CreateColor,
    }
    local savedCurveType = _G.Enum.LuaCurveType
    _G.C_CurveUtil = {
        CreateColorCurve = function()
            return { SetType = function() end, AddPoint = function() end }
        end,
    }
    _G.CreateColor = function() return {} end
    _G.Enum.LuaCurveType = { Linear = 0 }
    _G.UnitHealthPercent = function() return secret end
    ok, where = NoBareSecretCompare(function() CT.ProbeSecrets() end)
    T.truthy(ok, "the probe asks IsSecret before nil on a secret first value: " .. tostring(where))
    _G.UnitHealthPercent = function() return 0.5, secret end
    ok, where = NoBareSecretCompare(function() CT.ProbeSecrets() end)
    T.truthy(ok, "and on a secret second value: " .. tostring(where))
    for name, value in pairs(savedProbe) do _G[name] = value end
    _G.Enum.LuaCurveType = savedCurveType
    KARTTEST.secretValues[secret] = nil
end

-- Taunt sound registration: filters, partial removes, and the KASC restriction.
do
    local added, removed = {}, {}
    local savedAdd = _G.C_UnitAuras.AddAuraSound
    local savedRemove = _G.C_UnitAuras.RemoveAuraSound
    local savedTrigger = _G.Enum.UnitAuraSoundTrigger
    local savedInstance = KARTTEST.instance
    _G.Enum.UnitAuraSoundTrigger = { Added = 0 }
    _G.C_UnitAuras.AddAuraSound = function(trigger, info)
        added[#added + 1] = { trigger = trigger, info = info }
        return #added
    end
    local function RemoveOk(id) removed[#removed + 1] = id end
    _G.C_UnitAuras.RemoveAuraSound = RemoveOk
    local CT = KART.CT
    local perSync = #CT.AlertWatchUnits() * 12
    local function Fresh()
        added, removed = {}, {}
        CT.tauntSoundIds, CT.tauntSoundKey, CT.pendingTauntSounds = nil, nil, nil
    end
    env.KART_Settings = {
        ctModuleEnabled = true,
        ct = { taunt = { alert = { enabled = true, sound = true } } },
    }

    -- Point 6: the icon's filters (ShouldShowAlert) gate the engine sound too.
    for _, kind in ipairs({ "arena", "pvp" }) do
        Fresh()
        KARTTEST.instance = { instanceType = kind }
        CT.SyncTauntSounds()
        T.eq(#added, 0, kind .. " does not register the taunt sound")
    end
    Fresh()
    CT.tauntSoundIds, CT.tauntSoundKey = { 41 }, "on"
    KARTTEST.instance = { instanceType = "arena" }
    CT.SyncTauntSounds()
    T.eq(removed[1], 41, "entering an arena removes a registered sound")
    KARTTEST.instance = { instanceType = "raid" }
    Fresh()
    CT.SyncTauntSounds()
    T.eq(#added, perSync, "a raid registers")
    Fresh()
    KARTTEST.inCombat = true
    CT.SyncTauntSounds()
    KARTTEST.inCombat = false
    CT.SyncTauntSounds()
    T.eq(#added, perSync, "regen registers what combat held back")
    T.eq(CT.pendingTauntSounds, nil, "and the wait ends")

    -- Point 7: a refused remove must not leave "on" behind, or no sync rebuilds.
    Fresh()
    CT.tauntSoundIds, CT.tauntSoundKey = { 4, 5 }, "on"
    _G.C_UnitAuras.RemoveAuraSound = function(id)
        if id == 5 then error("remove refused") end
        RemoveOk(id)
    end
    CT.ClearTauntSounds()
    T.eq(CT.tauntSoundKey, nil, "a partial remove clears the key")
    T.eq(CT.pendingTauntSounds, true, "and marks a retry")
    T.eq(CT.tauntSoundIds and CT.tauntSoundIds[1], 5, "the refused id stays")
    CT.SyncTauntSounds()
    T.eq(#added, 0, "a still refused id is not stacked over")
    T.eq(CT.tauntSoundIds and CT.tauntSoundIds[1], 5, "and stays for the next try")
    _G.C_UnitAuras.RemoveAuraSound = RemoveOk
    CT.SyncTauntSounds()
    T.eq(removed[#removed], 5, "the next sync removes the refused id")
    T.eq(#added, perSync, "and registers again")
    T.eq(CT.pendingTauntSounds, nil, "with no retry left")
    _G.C_UnitAuras.RemoveAuraSound = function() error("remove refused") end
    env.KART_Settings.ct.taunt.alert.sound = false
    CT.SyncTauntSounds()
    T.eq(CT.pendingTauntSounds, true, "turning off with a refused remove keeps the retry")
    _G.C_UnitAuras.RemoveAuraSound = RemoveOk
    CT.SyncTauntSounds()
    T.eq(CT.tauntSoundIds, nil, "the retry removes the rest")
    T.eq(CT.pendingTauntSounds, nil, "and ends")
    env.KART_Settings.ct.taunt.alert.sound = true

    -- Point 8: AddAuraSound HasRestrictions. The KASC lock (encounter,
    -- challenge mode) holds the registration like combat does, and the end of
    -- the lock catches up. The newest CoTankTaunt load answers the KASC call.
    local KASC = LibStub("KASC-1.0")
    KASC._kartCtTauntSound = CT
    local savedEncounter = _G.C_InstanceEncounter
    local inEncounter = true
    _G.C_InstanceEncounter = { IsEncounterInProgress = function() return inEncounter end }
    Fresh()
    CT.SyncTauntSounds()
    T.eq(#added, 0, "an encounter does not register")
    T.eq(CT.pendingTauntSounds, true, "and waits for the lock to lift")
    inEncounter = false
    KASC:OnEncounterEnd()
    T.eq(#added, perSync, "the end of the encounter registers")
    T.eq(CT.pendingTauntSounds, nil, "and the wait ends")
    inEncounter = true
    KARTTEST.inCombat = true
    CT.SyncTauntSounds()
    inEncounter = false
    KASC:OnEncounterEnd()
    KARTTEST.inCombat = false
    CT.SyncTauntSounds()
    T.eq(#added, perSync, "a registered set is not rebuilt after a boss")
    T.eq(#removed, 0, "nor removed")
    _G.C_InstanceEncounter = savedEncounter

    Fresh()
    _G.C_UnitAuras.AddAuraSound = savedAdd
    _G.C_UnitAuras.RemoveAuraSound = savedRemove
    _G.Enum.UnitAuraSoundTrigger = savedTrigger
    KARTTEST.instance = savedInstance
    KARTTEST.inCombat = false
end

-- Point 9: /kart cotank names a secret color object without indexing it.
do
    local CT = KART.CT
    local secretColor = setmetatable({}, { __index = function() error("secret indexed") end })
    KARTTEST.secretValues[secretColor] = true
    local saved = {
        UnitHealthPercent = _G.UnitHealthPercent, C_CurveUtil = _G.C_CurveUtil,
        CreateColor = _G.CreateColor, issecrettable = _G.issecrettable,
    }
    local savedType = _G.Enum.LuaCurveType
    _G.C_CurveUtil = {
        CreateColorCurve = function()
            return { SetType = function() end, AddPoint = function() end }
        end,
    }
    _G.CreateColor = function() return {} end
    _G.Enum.LuaCurveType = { Linear = 0 }
    local answer = secretColor
    _G.UnitHealthPercent = function() return answer end
    local function CurveLine()
        local lines = CT.ProbeSecrets()
        for i = 1, #lines do
            if lines[i]:find("^curve") then return lines[i] end
        end
    end
    T.eq(CurveLine(), "curve secret color", "a secret color object is a secret color")
    KARTTEST.secretValues[secretColor] = nil
    local contents = setmetatable({}, { __index = function() error("secret contents indexed") end })
    answer = contents
    _G.issecrettable = function(t) return t == contents end
    T.eq(CurveLine(), "curve secret color", "a color with secret contents is a secret color")
    for name, value in pairs(saved) do _G[name] = value end
    _G.Enum.LuaCurveType = savedType
end

-- Point 10: the wiring the mutants showed untested.
do
    local CT = KART.CT
    local snap = CT.BlankSnapshot({ unit = "raid2", health = 5 })
    T.eq(snap.unit, nil, "a blank snapshot drops the unit")
    local syncs = 0
    local orig = CT.SyncTauntSounds
    CT.SyncTauntSounds = function() syncs = syncs + 1 end
    KARTTEST.inCombat = false
    CT.OnRegenEnabled()
    T.eq(syncs, 1, "leaving combat syncs the taunt sound")
    syncs = 0
    CT.OnInstance()
    T.eq(syncs, 1, "a zone change syncs the taunt sound")
    CT.SyncTauntSounds = orig
    local removed = {}
    local savedRemove = _G.C_UnitAuras.RemoveAuraSound
    _G.C_UnitAuras.RemoveAuraSound = function(id) removed[#removed + 1] = id end
    CT.tauntSoundIds, CT.tauntSoundKey = { 7 }, "on"
    CT.Disable()
    T.eq(removed[1], 7, "disabling the module removes the taunt sound")
    T.eq(CT.tauntSoundIds, nil, "and forgets the id")
    _G.C_UnitAuras.RemoveAuraSound = savedRemove
    CT.tauntSoundIds, CT.tauntSoundKey, CT.pendingTauntSounds = nil, nil, nil
end

-- N6 Fix 2: the retail engine icon uses the alert filters (ShouldShowAlert):
-- no arena or battleground, and the Co-Tank tab's group and instance switches.
do
    local CT = KART.CT
    local savedInstance = KARTTEST.instance
    local wasEditing = KART.editModeActive
    local function EngineIcon(setup)
        AlertReady({ enabled = true })
        KART.editModeActive = false
        setup()
        local f = CT.EnsureAlertLine()
        local strip = CreateFrame("Frame")
        strip._alertUnit = "target"
        f.auras = { strip }
        CT.RefreshAlertLine()
        local shown = f:IsShown()
        f.auras = nil
        return shown
    end
    T.eq(EngineIcon(function() end), true, "the engine icon shows in a raid group")
    T.eq(EngineIcon(function() KARTTEST.instance = { instanceType = "arena" } end), false,
        "the engine icon stays hidden in an arena")
    T.eq(EngineIcon(function() KARTTEST.instance = { instanceType = "pvp" } end), false,
        "and in a battleground")
    T.eq(EngineIcon(function() KARTTEST.instance = { instanceType = "party" } end), false,
        "and outside a raid while only-in-instance is on")
    T.eq(EngineIcon(function()
        KARTTEST.instance = { instanceType = "party" }
        env.KART_Settings.ct.onlyInInstance = false
    end), true, "the instance switch off lets it show in a dungeon")
    T.eq(EngineIcon(function() KARTTEST.solo[KARTTEST.activeUnit] = true end), false,
        "and solo while only-in-group is on")
    KARTTEST.solo[KARTTEST.activeUnit] = nil
    T.eq(EngineIcon(function()
        KARTTEST.instance = { instanceType = "arena" }
        KART.editModeActive = true
    end), true, "edit mode still shows the sample in an arena")
    KART.editModeActive = wasEditing

    -- The sound follows the same switches, so a roster change syncs it.
    local syncs = 0
    local orig = CT.SyncTauntSounds
    CT.SyncTauntSounds = function() syncs = syncs + 1 end
    CT.OnRoster()
    T.eq(syncs, 1, "a roster change syncs the taunt sound")
    CT.SyncTauntSounds = orig
    KARTTEST.instance = savedInstance
end
