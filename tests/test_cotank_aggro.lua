-- Co-Tank "No Aggro". isTanking is secret in a raid pull: the secret case must
-- reach SetAlphaFromBoolean and must not compare the value or apply `not`.
-- Combat is UnitAffectingCombat. InCombatLockdown is only the fallback when
-- that API is missing, so the lockdown flag stays raised during the live cases.

local savedRoster = KARTTEST.SnapshotRoster()
local savedActive = KARTTEST.activeUnit
local savedInstance = KARTTEST.instance
local savedTarget = KARTTEST.target
local savedCombat = KARTTEST.inCombat
local savedOwner = KARTTEST.frameOwner
local savedThreat = _G.UnitDetailedThreatSituation
local savedAttack = _G.UnitCanAttack
local savedCombatApi = _G.UnitAffectingCombat
local savedExists = _G.UnitExists

local env = setmetatable({}, { __index = _G })
local KART = { L = { CT_AGGRO_TEXT = "NO AGGRO" } }
env.KART = KART
KART.editModeActive = false
function KART.IsEditModeActive() return KART.editModeActive == true end

do
    for _, path in ipairs({ "CoTank.lua", "CoTankAggro.lua" }) do
        local f = assert(io.open(path, "r"))
        local chunk = assert(loadstring(f:read("*a"), "@" .. path))
        f:close()
        setfenv(chunk, env)
        chunk("KeineAhnungRaidTools", KART)
    end
end

local CT = KART.CT
local threatCalls = 0
local threatValue = false
local canAttack = true
local inCombat = true

local function InstallApis()
    _G.UnitDetailedThreatSituation = function()
        threatCalls = threatCalls + 1
        return threatValue
    end
    _G.UnitCanAttack = function() return canAttack end
    _G.UnitAffectingCombat = function() return inCombat end
end

local function Tank(role)
    KARTTEST.SetRaid({
        { name = "Me", realm = KARTTEST.realm, guid = "Player-1-AAAA", role = role or "TANK", class = "WARRIOR", classFile = "WARRIOR" },
    })
    KARTTEST.activeUnit = "raid1"
    KARTTEST.instance = { name = "Somewhere", instanceType = "raid", difficultyID = 16, difficultyName = "Mythic" }
    KARTTEST.target = { name = "Boss", guid = "Creature-0-1" }
    KARTTEST.frameOwner = "aggro-test"
end

local function Arm(opts)
    opts = opts or {}
    Tank(opts.role)
    canAttack = opts.attack ~= false
    inCombat = opts.combat ~= false
    threatValue = opts.tanking
    threatCalls = 0
    -- Raised on purpose. A gate that reads only InCombatLockdown would ignore
    -- UnitAffectingCombat and still show the warning out of combat.
    KARTTEST.inCombat = true
    if opts.target == false then KARTTEST.target = nil end
    if opts.instance then KARTTEST.instance.instanceType = opts.instance end
    KART.editModeActive = opts.edit == true
    env.KART_Settings = {
        ctModuleEnabled = opts.module ~= false,
        ct = { aggro = {
            enabled = opts.enabled ~= false,
            fontSize = opts.size or 32,
        } },
    }
    InstallApis()
    _G.UnitExists = savedExists
end

local function Shown()
    return CT.aggroFrame and CT.aggroFrame:IsShown() or false
end

local function Hint()
    return CT.aggroFrame
end

local function Registered(event)
    local frame = CT.aggroEvents
    for _, reg in ipairs(KARTTEST.eventFrames) do
        if reg.frame == frame and reg.event == event and reg.owner == "aggro-test" then
            return true
        end
    end
    return false
end

local EVENTS = {
    "UNIT_THREAT_SITUATION_UPDATE",
    "UNIT_THREAT_LIST_UPDATE",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
}

Arm({ tanking = false })
CT.RefreshAggro()
T.truthy(Shown(), "not tanking an attackable target shows the warning")
T.eq(threatCalls, 1, "the threat API is read once")
T.truthy(Hint(), "the hint frame exists")
T.eq(Hint() and Hint():GetAlpha(), 1, "a plain boolean uses full alpha")
T.eq(Hint() and Hint().text:GetText(), "NO AGGRO", "english warning text")
T.eq(Hint() and Hint():GetHeight(), 44, "default text size is 32 plus padding")
T.truthy(Hint() and Hint().text.kartBlink, "the blink animation is on the text")
T.eq(Hint() and Hint().kartBlink, nil, "the parent frame does not own the blink")
for i = 1, #EVENTS do
    T.truthy(Registered(EVENTS[i]), EVENTS[i] .. " is registered while the switch is on")
end

Arm({ tanking = true })
CT.RefreshAggro()
T.eq(Shown(), false, "tanking hides the warning")
T.eq(threatCalls, 1, "tanking still reads the threat API")
T.eq(Hint() and Hint():GetAlpha(), 1, "hiding a plain true restores alpha")

Arm({ tanking = nil })
CT.RefreshAggro()
T.eq(Shown(), false, "no threat return hides the warning")
T.eq(threatCalls, 1, "a nil return still came from the API")

Arm({ target = false, tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "no target hides the warning")
T.eq(threatCalls, 0, "no target does not ask the threat API")

Arm({ attack = false, tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "a friendly target hides the warning")
T.eq(threatCalls, 0, "a friendly target does not ask the threat API")

-- A secret UnitExists must hide before any threat read. The harness UnitExists
-- would compare the value itself, so this stub returns it untouched.
local existsSecret = setmetatable({}, {
    __eq = function() error("secret compare") end,
    __lt = function() error("secret compare") end,
    __le = function() error("secret compare") end,
})
KARTTEST.secretValues[existsSecret] = true
Arm({ tanking = false })
_G.UnitExists = function() return existsSecret end
threatCalls = 0
local okExists, errExists = pcall(function() CT.RefreshAggro() end)
T.truthy(okExists, "secret UnitExists is not compared: " .. tostring(errExists))
T.eq(Shown(), false, "a secret UnitExists hides the warning")
T.eq(threatCalls, 0, "a secret UnitExists does not ask the threat API")
KARTTEST.secretValues[existsSecret] = nil
_G.UnitExists = savedExists

local attackSecret = setmetatable({}, {
    __eq = function() error("secret compare") end,
    __lt = function() error("secret compare") end,
    __le = function() error("secret compare") end,
})
KARTTEST.secretValues[attackSecret] = true
Arm({ tanking = false })
_G.UnitCanAttack = function() return attackSecret end
threatCalls = 0
local okAttack, errAttack = pcall(function() CT.RefreshAggro() end)
T.truthy(okAttack, "secret UnitCanAttack is not compared: " .. tostring(errAttack))
T.truthy(Shown(), "a secret can-attack still shows when the player is not tanking")
T.eq(threatCalls, 1, "a secret can-attack still reads the threat API")
KARTTEST.secretValues[attackSecret] = nil

Arm({ tanking = false })
_G.UnitCanAttack = nil
threatCalls = 0
CT.RefreshAggro()
T.eq(Shown(), false, "without UnitCanAttack the warning stays hidden")
T.eq(threatCalls, 0, "without UnitCanAttack the threat API is not asked")

Arm({ combat = false, tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "out of combat hides the warning")
T.eq(threatCalls, 0, "out of combat does not ask the threat API")
T.eq(KARTTEST.inCombat, true, "lockdown stays raised so it cannot be the combat gate")

Arm({ tanking = false, combat = false })
_G.UnitAffectingCombat = nil
KARTTEST.inCombat = false
threatCalls = 0
CT.RefreshAggro()
T.eq(Shown(), false, "without UnitAffectingCombat a clear lockdown hides the warning")
T.eq(threatCalls, 0, "the lockdown fallback does not ask the threat API")
KARTTEST.inCombat = true
threatCalls = 0
CT.RefreshAggro()
T.truthy(Shown(), "without UnitAffectingCombat lockdown shows the warning")
T.eq(threatCalls, 1, "the lockdown fallback reads the threat API")

local combatSecret = setmetatable({}, {
    __eq = function() error("secret compare") end,
    __lt = function() error("secret compare") end,
    __le = function() error("secret compare") end,
})
KARTTEST.secretValues[combatSecret] = true
Arm({ tanking = false, combat = false })
_G.UnitAffectingCombat = function() return combatSecret end
threatCalls = 0
local okCombat, errCombat = pcall(function() CT.RefreshAggro() end)
T.truthy(okCombat, "secret combat is not compared: " .. tostring(errCombat))
T.truthy(Shown(), "a secret combat answer still shows the warning")
T.eq(threatCalls, 1, "a secret combat answer still reads the threat API")
KARTTEST.secretValues[combatSecret] = nil

Arm({ role = "DAMAGER", tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "a non-tank does not see the warning")
T.eq(threatCalls, 0, "a non-tank does not ask the threat API")

Arm({ instance = "pvp", tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "a battleground hides the warning")
T.eq(threatCalls, 0, "a battleground does not ask the threat API")

Arm({ instance = "arena", tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "an arena hides the warning")
T.eq(threatCalls, 0, "an arena does not ask the threat API")

for _, instanceType in ipairs({ "party", "none" }) do
    Arm({ instance = instanceType, tanking = false })
    CT.RefreshAggro()
    T.eq(Shown(), false, "the warning stays hidden outside a raid: " .. instanceType)
end

Arm({ enabled = false, tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "the switch off hides the warning")
for i = 1, #EVENTS do
    T.eq(Registered(EVENTS[i]), false, EVENTS[i] .. " is gone when the switch is off")
end

Arm({ module = false, tanking = false })
CT.RefreshAggro()
T.eq(Shown(), false, "the module off hides the warning")
T.eq(Registered("UNIT_THREAT_SITUATION_UPDATE"), false, "module off drops the threat event")
T.eq(Registered("UNIT_THREAT_LIST_UPDATE"), false, "module off drops the threat list event")

Arm({ edit = true, target = false, combat = false, enabled = true })
CT.RefreshAggro()
T.truthy(Shown(), "edit mode shows a preview")
T.eq(threatCalls, 0, "the preview does not ask the threat API")
T.eq(Hint() and Hint():GetAlpha(), 1, "the preview is visible")

Arm({ edit = true, enabled = false })
CT.RefreshAggro()
T.eq(Shown(), false, "edit mode stays hidden while the switch is off")

-- Secret boolean: comparisons and the line that would branch on isTanking must not run.
-- Lua 5.1 `not` has no metamethod, so the line hook rejects any executed line that
-- names isTanking outside IsSecret, SetAlphaFromBoolean, and the assignment itself.
local secret = setmetatable({}, {
    __eq = function() error("secret compare") end,
    __lt = function() error("secret compare") end,
    __le = function() error("secret compare") end,
})
KARTTEST.secretValues[secret] = true
Arm({ tanking = secret })
local frame = CT.EnsureAggroFrame()
local seen = {}
local alphaWrites = 0
local origSetAlpha = frame.SetAlpha
local origShow = frame.Show
local order = {}
function frame:SetAlpha()
    alphaWrites = alphaWrites + 1
    order[#order + 1] = "alpha"
end
function frame:Show()
    order[#order + 1] = "show"
    return origShow(self)
end
function frame:SetAlphaFromBoolean(value, ifTrue, ifFalse)
    order[#order + 1] = "bool"
    seen[#seen + 1] = { value = value, ifTrue = ifTrue, ifFalse = ifFalse }
end
local lines = {}
local src = assert(io.open("CoTankAggro.lua", "r"))
local n = 0
for line in src:lines() do
    n = n + 1
    lines[n] = line
end
src:close()
local sawSecretCheck = false
-- Restore the hook that ran before (luacov under KART_COVERAGE); LuaJIT has only one.
local prevHook, prevMask, prevCount = debug.gethook()
debug.sethook(function(event, lineNo)
    if event ~= "line" then return end
    local info = debug.getinfo(2, "S")
    if not info or not info.source or not info.source:find("CoTankAggro", 1, true) then return end
    local line = lines[lineNo] or ""
    if line:find("IsSecret(isTanking)", 1, true) then sawSecretCheck = true end
    -- The parameter binding names isTanking. The comparison must not run.
    if line:find("isTanking", 1, true)
        and not line:find("IsSecret", 1, true)
        and not line:find("SetAlphaFromBoolean", 1, true)
        and not line:find("function ApplyAggroTanking", 1, true) then
        error("secret isTanking used outside SetAlphaFromBoolean: " .. line)
    end
end, "l")
local ok, err = pcall(function() CT.RefreshAggro() end)
if prevHook then debug.sethook(prevHook, prevMask, prevCount) else debug.sethook() end
T.truthy(ok, "secret isTanking is not compared: " .. tostring(err))
T.truthy(sawSecretCheck, "the secret path checked issecretvalue before any compare")
T.truthy(Shown(), "a secret boolean leaves the frame shown")
T.eq(#seen, 1, "SetAlphaFromBoolean is the one visibility call")
T.truthy(seen[1] and rawequal(seen[1].value, secret), "the secret value is passed through")
T.eq(seen[1] and seen[1].ifTrue, 0, "tanking sets alpha 0")
T.eq(seen[1] and seen[1].ifFalse, 1, "not tanking sets alpha 1")
T.eq(alphaWrites, 0, "a secret value is not passed to SetAlpha")
T.eq(order[1], "bool", "SetAlphaFromBoolean runs before Show")
T.eq(order[2], "show", "Show follows SetAlphaFromBoolean")
KARTTEST.secretValues[secret] = nil
frame.SetAlpha = origSetAlpha
frame.Show = origShow

-- The same frame, once the value is an ordinary boolean again, uses SetAlpha and Show.
seen = {}
Arm({ tanking = false })
function frame:SetAlphaFromBoolean()
    seen[#seen + 1] = true
end
CT.RefreshAggro()
T.truthy(Shown(), "a plain false still shows after a secret value")
T.eq(#seen, 0, "a plain boolean does not use SetAlphaFromBoolean")
T.eq(frame:GetAlpha(), 1, "the plain path restores alpha")

local savedSecretFn = _G.issecretvalue
_G.issecretvalue = nil
Arm({ tanking = false })
CT.RefreshAggro()
T.truthy(Shown(), "without issecretvalue a plain false still shows")
_G.issecretvalue = savedSecretFn

Arm({ tanking = false })
threatValue = true
KARTTEST.FireEvent("UNIT_THREAT_SITUATION_UPDATE", "player")
T.eq(Shown(), false, "a threat event hides the warning when the player is tanking")
threatValue = false
KARTTEST.FireEvent("UNIT_THREAT_LIST_UPDATE", "player")
T.truthy(Shown(), "a threat list update shows it again without a target change")
threatValue = true
KARTTEST.FireEvent("UNIT_THREAT_LIST_UPDATE")
T.eq(Shown(), false, "a threat list update hides the warning when the player is tanking")
threatValue = false
KARTTEST.FireEvent("PLAYER_TARGET_CHANGED")
T.truthy(Shown(), "a target change shows it again when the player is not tanking")

-- The harness has no AnimationGroup. IsPlaying stays true on the catch-all,
-- which would hide a missed restart, so the group is stubbed here.
local blink = frame.text.kartBlink
local plays = 0
local playing = true
function blink:IsPlaying() return playing end
function blink:Play()
    plays = plays + 1
    playing = true
end
Arm({ tanking = false })
plays = 0
playing = true
CT.RefreshAggro()
T.eq(plays, 0, "a blink that is already playing is not restarted")
Arm({ tanking = true })
plays = 0
playing = false
CT.RefreshAggro()
T.eq(Shown(), false, "tanking still hides the warning")
T.eq(plays, 0, "hiding does not play the blink")
Arm({ tanking = false })
plays = 0
playing = false
CT.RefreshAggro()
T.truthy(Shown(), "not tanking shows the warning again")
T.eq(plays, 1, "showing an idle blink plays it")
Arm({ edit = true, target = false, combat = false })
plays = 0
playing = false
CT.RefreshAggro()
T.eq(plays, 1, "the edit preview plays an idle blink")
KARTTEST.secretValues[secret] = true
Arm({ tanking = secret })
plays = 0
playing = false
local okBlink, errBlink = pcall(function() CT.RefreshAggro() end)
T.truthy(okBlink, "replaying the blink does not compare isTanking: " .. tostring(errBlink))
T.truthy(Shown(), "the secret path still shows the frame")
T.eq(plays, 1, "the secret show path plays an idle blink")
KARTTEST.secretValues[secret] = nil

env.KART_Settings.ct.aggro.fontSize = 48
CT.RefreshAggro()
T.eq(frame:GetHeight(), 60, "the size slider changes the text height")

frame:ClearAllPoints()
frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 4, 8)
frame:GetScript("OnDragStop")(frame)
T.eq(env.KART_Settings.ct.aggro.point, "TOPLEFT", "drag stores the point")
T.eq(env.KART_Settings.ct.aggro.x, 4, "drag stores x")
T.eq(env.KART_Settings.ct.aggro.y, 8, "drag stores y")

KART.L.CT_AGGRO_TEXT = "KEINE AGGRO"
CT.RefreshAggro()
T.eq(frame.text:GetText(), "KEINE AGGRO", "the locale supplies the german text")
KART.L.CT_AGGRO_TEXT = "A|B"
CT.RefreshAggro()
T.eq(frame.text:GetText(), "A||B", "a pipe in the locale text is escaped")

local utils = assert(io.open("Utils.lua", "r")):read("*a")
T.truthy(utils:find("aggro = {\n            enabled = false,", 1, true),
    "the aggro switch defaults off")

KARTTEST.RestoreRoster(savedRoster)
KARTTEST.activeUnit = savedActive
KARTTEST.instance = savedInstance
KARTTEST.target = savedTarget
KARTTEST.inCombat = savedCombat
KARTTEST.frameOwner = savedOwner
_G.UnitDetailedThreatSituation = savedThreat
_G.UnitCanAttack = savedAttack
_G.UnitAffectingCombat = savedCombatApi
_G.UnitExists = savedExists
env.KART_Settings.ctModuleEnabled = false
CT.RefreshAggro()
