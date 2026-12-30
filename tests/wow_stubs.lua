-- Minimal WoW API surface for the offline harness. Deliberately incomplete: only what the
-- libraries touch at load time or on the code paths under test. A test that reaches beyond
-- this should fail loudly rather than pass against a convincing fake.

_G.strmatch = string.match
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
-- The game has it under both names, and ChatThrottleLib captures `table.wipe` into an upvalue at load
-- time. Missing it did not throw at load, it threw the first time the library actually recycled a
-- pipe -- a path only a particular rhythm of sends reaches, so it stayed hidden until one changed.
_G.table.wipe = _G.wipe

-- Group roster ------------------------------------------------------------------------
-- Members are { name =, realm =, guid =, nickname = }. Unit tokens are generated to match
-- KAUtil.EachGroupUnit's scheme exactly: raid1..raidN in a raid, party1..partyN-1 plus
-- "player" in a party.
local roster, isRaid, count = {}, false, 0

_G.KARTTEST = {}

function KARTTEST.SetRaid(members)
    roster, isRaid, count = {}, true, #members
    for i, m in ipairs(members) do roster["raid" .. i] = m end
end

function KARTTEST.SetParty(members)
    roster, isRaid, count = {}, false, #members
    for i, m in ipairs(members) do
        roster[i == #members and "player" or ("party" .. i)] = m
    end
end

-- Lets a test that installs its own roster put back whatever was there before, for whatever test
-- file runs next -- the same reason KARTTEST.activeUnit / KARTTEST.solo are saved and restored by
-- hand wherever a test changes those.
function KARTTEST.SnapshotRoster()
    return { roster = roster, isRaid = isRaid, count = count }
end

function KARTTEST.RestoreRoster(snapshot)
    roster, isRaid, count = snapshot.roster, snapshot.isRaid, snapshot.count
end

-- Flips only the group TYPE, leaving the roster and its keys exactly as they are. A multi-client
-- RaidSim scenario (tests/raidsim.lua) always addresses its clients with the raid1..raidN scheme, see
-- its Reindex, so re-keying through SetParty would strand those unit tokens -- this is how such a
-- scenario is read as "same people, but a party" without that.
function KARTTEST.SetGroupIsRaid(value) isRaid = value end

function KARTTEST.SetUnit(unit, member)
    roster[unit] = member
end

function KARTTEST.SetNSAPI(enabled)
    _G.NSAPI = enabled and {
        GetName = function(_, unit)
            local m = roster[unit]
            return m and m.nickname or nil
        end,
    } or nil
end

KARTTEST.SetRaid({})
KARTTEST.SetNSAPI(false)

-- Unit API ----------------------------------------------------------------------------
-- "player" is not a fixed row. tests/raidsim.lua runs several real clients in one process, and each
-- of them has to see itself when it asks about "player" -- that is what makes an addon message
-- sent by one and received by another mean different things on each side. KARTTEST.activeUnit is
-- the unit token of whichever client's code is currently executing; with it unset (every other
-- test file) "player" behaves as it always did.
KARTTEST.activeUnit = nil
-- Forward declaration: the group-API stubs further down define this, and the unit stubs above them
-- need it. Same file, one chunk, so the upvalue is shared.
local isSolo
-- "npc" is the trade partner during TRADE_SHOW (see LC.Trade.OnTradeShow). Point it at a roster
-- row so a test can trade with a real raid member rather than a name string.
KARTTEST.tradePartnerUnit = nil
KARTTEST.target = nil
local function resolve(unit)
    if unit == "player" and KARTTEST.activeUnit then unit = KARTTEST.activeUnit end
    if unit == "npc" then unit = KARTTEST.tradePartnerUnit end
    if unit == "target" then return KARTTEST.target end
    return roster[unit]
end

-- The two trade windows, as lists of item links: what WE put in, and what the partner put in.
-- Both are needed, and from opposite sides -- the person handing an item over confirms it from
-- their own slots, the person receiving it from the partner's.
-- Bags, as a flat list of item links per bag. Empty by default, which is the honest state for
-- everybody except whoever is holding an item they have not handed over yet.
-- KARTTEST.bagsOf gives each client its own bags, by player GUID. While it is set, a client
-- without an entry has empty bags.
KARTTEST.bags = {}
KARTTEST.bagsOf = nil
local function BagsNow()
    if KARTTEST.bagsOf then return KARTTEST.bagsOf[UnitGUID("player")] or {} end
    return KARTTEST.bags
end
_G.C_Container = {
    GetContainerNumSlots     = function(bag) return #(BagsNow()[bag] or {}) end,
    GetContainerItemLink     = function(bag, slot) return (BagsNow()[bag] or {})[slot] end,
    PickupContainerItem      = function() end,
    -- Nil unless a test sets KARTTEST.bagBound[bag][slot]. "missing" is a
    -- container table with no isBound field. Any other value is that field,
    -- including false and a secret. Unset stays nil, which is what every
    -- older "no trade line" test still expects.
    GetContainerItemInfo     = function(bag, slot)
        local opt = KARTTEST.bagBound
        if type(opt) ~= "table" then return nil end
        local row = opt[bag]
        if type(row) ~= "table" or row[slot] == nil then return nil end
        if row[slot] == "missing" then return {} end
        return { isBound = row[slot] }
    end,
}

-- Auras, per unit, in the order the buff check walks them. Absent until now, which is why the whole
-- buff-check render -- the screen a raid leader reads before the pull -- had never run: the loop
-- over C_UnitAuras is the first thing it does per player.
-- Each entry is {name=, spellId=, expirationTime=}; expirationTime is GetTime()-based, as in the
-- game, and 0/absent means "does not expire".
KARTTEST.auras = {}
_G.C_UnitAuras = {
    GetAuraDataByIndex = function(unit, index, filter)
        if filter and filter ~= "HELPFUL" then return nil end
        return (KARTTEST.auras[unit] or {})[index]
    end,
    -- 12.1 AllowedWhenTainted replacement for the index scan while auras are secret.
    GetUnitAuraBySpellID = function(unit, spellID)
        for _, aura in ipairs(KARTTEST.auras[unit] or {}) do
            if aura.spellId == spellID then return aura end
        end
        return nil
    end,
}

-- Blizzard's ready-check state, which it clears again the moment the check resolves -- the addon
-- keeps its own snapshot for exactly that reason, and only one of the two paths could be reached
-- while this was missing.
KARTTEST.readyCheck = {}
function _G.GetReadyCheckStatus(unit) return KARTTEST.readyCheck[unit] end

-- What the trade partner put in. RCOwed reads it through GetTradeTargetItemLink. The player-side
-- slots, the cursor and ClickTradeButton belonged to the built-in council's auto-trade. Nothing
-- in this tree calls them.
KARTTEST.tradeTargetItems = {}
function _G.GetTradeTargetItemLink(i) return KARTTEST.tradeTargetItems[i] end
_G.LE_GAME_ERR_TRADE_COMPLETE = 401

function _G.UnitExists(unit) return resolve(unit) ~= nil end
-- The real UnitName returns an EMPTY realm for a player on your own realm, and only names the realm
-- for a genuine cross-realm one. Returning it unconditionally, with a fixture whose members all sat
-- on a realm the client was not on, meant every same-realm branch of the group-membership check --
-- the path taken by essentially every message in a normal guild raid -- was never executed. Every
-- authorization gate in the addon was being validated in a configuration that cannot occur.
function _G.UnitName(unit)
    local m = resolve(unit)
    if not m then return nil end
    if m.realm == KARTTEST.realm then return m.name, "" end
    return m.name, m.realm
end
-- KARTTEST.guidBlackout[unit] models the loading-screen edge the identity code is written around:
-- the player is in the group and answers UnitName, but UnitGUID is momentarily nil. It is the one
-- state in which a sender passes KASC's name-based group filter and still cannot be resolved to
-- anybody -- which is exactly what the second guard in each loot handler is for.
KARTTEST.guidBlackout = {}
function _G.UnitGUID(unit)
    if KARTTEST.guidBlackout[unit] then return nil end
    local m = resolve(unit)
    return m and m.guid or nil
end
function _G.UnitIsPlayer(unit)
    local m = resolve(unit)
    if not m then return false end
    if m.isPlayer == false then return false end
    return true
end

function _G.UnitOwnerGUID(unit)
    local m = resolve(unit)
    return m and m.ownerGuid or nil
end
-- A client that reads itself as ungrouped is not a raid leader either. Leaving the leader flag on
-- during a simulated blip produced a state the game cannot be in -- no group, no members, still
-- leader -- and every raid-leader fallback in the addon took the wrong branch through it, in the
-- very tests that defend against blips.
function _G.UnitIsGroupLeader(unit)
    if isSolo() and (unit == "player" or unit == KARTTEST.activeUnit) then return false end
    local m = resolve(unit)
    return m and m.leader or false
end
function _G.UnitIsGroupAssistant(unit) local m = resolve(unit) return m and m.assist or false end
-- Handing out assistant is a real change to somebody else's raid, so it is recorded rather than
-- swallowed: what matters about Auto-Promote is WHO it targets and in what spelling, and a no-op
-- stub can answer neither. Absent entirely until 2026-08-01, which is why KART.HandleAutoPromote had
-- never run in a test -- the call would simply have thrown.
KARTTEST.promoted = {}
function _G.PromoteToAssistant(target)
    KARTTEST.promoted[#KARTTEST.promoted + 1] = target
end
function KARTTEST.ClearPromoted() KARTTEST.promoted = {} end

-- Inviting and removing people, recorded for the same reason as the promote above: these change
-- somebody else's evening, and the only thing worth asserting about them is WHO was named. Neither
-- existed in the harness until 2026-08-01 -- WU.InviteBoss and WU.RemoveForBoss had never run in a
-- test, and a call would have thrown.
KARTTEST.invited, KARTTEST.uninvited = {}, {}
function _G.UninviteUnit(target)
    KARTTEST.uninvited[#KARTTEST.uninvited + 1] = target
end
_G.C_PartyInfo = _G.C_PartyInfo or {}
function _G.C_PartyInfo.InviteUnit(target)
    KARTTEST.invited[#KARTTEST.invited + 1] = target
end
function _G.C_PartyInfo.ConvertToRaid() KARTTEST.convertedToRaid = true end
function _G.C_PartyInfo.ConvertToParty() KARTTEST.convertedToParty = true end
function _G.C_PartyInfo.GetRestrictPings()
    return KARTTEST.restrictPings or 0
end
function _G.C_PartyInfo.SetRestrictPings(value)
    KARTTEST.restrictPings = value
end
function _G.C_PartyInfo.ConfirmInviteUnit(target)
    KARTTEST.confirmedInvites = KARTTEST.confirmedInvites or {}
    KARTTEST.confirmedInvites[#KARTTEST.confirmedInvites + 1] = target
end
function KARTTEST.ClearInvites()
    KARTTEST.invited, KARTTEST.uninvited = {}, {}
    KARTTEST.convertedToRaid = false
end
function _G.UnitIsConnected(unit) local m = resolve(unit) return m == nil or m.offline ~= true end
function _G.UnitClass(unit)
    local m = resolve(unit)
    if not m then return nil end
    return m.class or "WARRIOR", m.classFile or m.class or "WARRIOR"
end
function _G.UnitGroupRolesAssigned(unit)
    local m = resolve(unit)
    return (m and m.role) or "NONE"
end
function _G.IsInInstance()
    local t = (KARTTEST.instance and KARTTEST.instance.instanceType) or "none"
    return t ~= "none" and t ~= nil, t
end
function _G.IsInGuildGroup()
    return KARTTEST.inGuildGroup == true
end
-- UnitDocumentation.lua:2087. guild on a member is the player's own guild.
function _G.UnitIsInMyGuild(unit)
    local m = resolve(unit)
    return m ~= nil and m.guild == true
end
-- x, y, z, mapID. The fourth return is the instance test. A guid in
-- KARTTEST.position overrides the default map.
function _G.UnitPosition(unit)
    local m = resolve(unit)
    local map = 2912
    local pos = KARTTEST.position
    if type(pos) == "table" and m and pos[m.guid] ~= nil then map = pos[m.guid] end
    return 0, 0, 0, map
end
function _G.UnitTokenFromGUID(guid)
    if type(guid) ~= "string" or guid == "" then return nil end
    if UnitGUID("player") == guid then return "player" end
    for i = 1, 40 do
        local token = "raid" .. i
        if UnitGUID(token) == guid then return token end
    end
    return nil
end
function _G.UnitHealth(unit)
    local m = resolve(unit)
    return (m and m.health) or 0
end
function _G.UnitHealthMax(unit)
    local m = resolve(unit)
    return (m and m.healthMax) or 0
end
function _G.UnitGetTotalAbsorbs(unit)
    local m = resolve(unit)
    return (m and m.absorb) or 0
end
function _G.UnitGetTotalHealAbsorbs(unit)
    local m = resolve(unit)
    return (m and m.healAbsorb) or 0
end
function _G.UnitIsDeadOrGhost(unit)
    local m = resolve(unit)
    return m and m.dead == true
end
KARTTEST.rangeSecret = {}
KARTTEST.range = {}
KARTTEST.rangeChecked = {}
function _G.UnitInRange(unit)
    if KARTTEST.rangeSecret[unit] then
        local secret = {}
        KARTTEST.secretValues[secret] = true
        return secret, secret
    end
    local inRange = true
    if KARTTEST.range[unit] ~= nil then
        inRange = KARTTEST.range[unit]
    end
    local checked = true
    if KARTTEST.rangeChecked[unit] ~= nil then
        checked = KARTTEST.rangeChecked[unit]
    end
    return inRange, checked
end
function _G.UnitIsUnit(a, b)
    local ma, mb = resolve(a), resolve(b)
    return ma ~= nil and ma == mb
end

-- Timers ------------------------------------------------------------------------------
-- Driven, not real: a test advances the clock deliberately so a retry or a confirmation delay can
-- be observed instead of waited for. KARTTEST.now is the same clock GetTime() reports.
KARTTEST.timers = {}

-- A delayed callback belongs to the client that scheduled it, and must run as that client -- the
-- session prompt, the raid-exit confirmation and the config retry are all C_Timer.After work that
-- asks who "player" is and sends addon messages. Firing them with nobody active made a raid-exit
-- confirmation re-read the group as still grouped and cancel itself. tests/raidsim.lua fills these
-- two hooks in; with no simulator loaded they stay nil and timers behave as they always did.
KARTTEST.CaptureContext = nil   -- () -> token describing whoever is executing now
KARTTEST.RestoreContext = nil   -- (token) -> the token that was in force before

-- ChatThrottleLib despools from an OnUpdate, and this harness has no frames that tick. The clock
-- drives it instead: raidsim fills this in, and AdvanceTime hands it each elapsed slice. With no
-- simulator loaded it stays nil and nothing pumps -- which is correct, because nothing queues either.
KARTTEST.PumpComms = nil        -- (delta) -> run every client's despool for that much time

local function captureContext()
    return KARTTEST.CaptureContext and KARTTEST.CaptureContext() or nil
end

_G.C_Timer = {
    After = function(delay, fn)
        KARTTEST.timers[#KARTTEST.timers + 1] =
            { at = KARTTEST.now + (delay or 0), fn = fn, ctx = captureContext() }
    end,
    -- A ticker that actually ticks. It used to be a stub that never fired, which made every
    -- countdown, sweep and timeout in the addon dead in tests: the vote window's own pruner, the
    -- council panel's timer and the trade-timeout check. A test that then called the pruner itself
    -- was asserting about its own call rather than about the addon's wiring -- cut the ticker out of
    -- the addon entirely and the suite stayed green while no vote row ever closed in a raid.
    NewTicker = function(interval, fn)
        local entry = { at = KARTTEST.now + (interval or 1), fn = fn, every = interval or 1,
                        ctx = captureContext() }
        KARTTEST.timers[#KARTTEST.timers + 1] = entry
        return { Cancel = function() entry.every = nil; entry.fn = function() end end }
    end,
    NewTimer = function(delay, fn)
        local entry = { at = KARTTEST.now + (delay or 0), fn = fn, ctx = captureContext() }
        KARTTEST.timers[#KARTTEST.timers + 1] = entry
        return { Cancel = function() entry.fn = function() end end }
    end,
}

-- Moves the clock to `to`, handing ChatThrottleLib the elapsed time in slices on the way.
-- Slices matter: CTL despools once per 0.08 s of accumulated delay and only lets a throttled queue
-- back in every 0.35 s, so a single jump of ten seconds would despool exactly once and measure
-- something no client ever does.
--
-- ...but only while somebody actually has something queued. Nothing else runs inside this loop --
-- no timer, no test line, no handler -- so once every client's despool frame is hidden, no later
-- slice of this same span can queue anything, and every remaining iteration is provably a no-op.
-- PumpComms says so by returning true and the loop stops there. The four-hour and seven-day
-- walks that used to make a tenth-of-a-second slice expensive lived in the archived council
-- suite. They are not in this tree. The early break is what keeps a long span cheap.
local PUMP_SLICE = 0.1
local function PumpTo(to)
    if not KARTTEST.PumpComms then
        KARTTEST.now = to
        return
    end
    while KARTTEST.now < to do
        local step = math.min(PUMP_SLICE, to - KARTTEST.now)
        KARTTEST.now = KARTTEST.now + step
        if KARTTEST.PumpComms(step) then break end
    end
    KARTTEST.now = to
end

-- Advances the clock by `seconds` and fires everything due, in time order. Returns how many ran.
function KARTTEST.AdvanceTime(seconds)
    local target = KARTTEST.now + (seconds or 0)
    local ran = 0
    while true do
        table.sort(KARTTEST.timers, function(a, b) return a.at < b.at end)
        local next_ = KARTTEST.timers[1]
        if not next_ or next_.at > target then break end
        table.remove(KARTTEST.timers, 1)
        PumpTo(next_.at)
        local restore = KARTTEST.RestoreContext
        local prev = restore and restore(next_.ctx)
        next_.fn()
        if restore then restore(prev) end
        -- A timer that sends gets its own message back, same as any other send.
        if KARTTEST.FlushEcho then KARTTEST.FlushEcho() end
        ran = ran + 1
        -- A ticker re-arms itself, unless it was cancelled while running.
        if next_.every then
            next_.at = KARTTEST.now + next_.every
            KARTTEST.timers[#KARTTEST.timers + 1] = next_
        end
    end
    PumpTo(target)
    return ran
end
-- One client's group APIs can be made to disagree with the rest of the raid's. Two real situations
-- need that: someone who actually ports out, and -- the one that cost a session mid-boss -- the
-- moment during any roster change where the APIs briefly report no group at all on ONE machine
-- while everyone else reads normally. A shared flag cannot express either.
KARTTEST.solo = {} -- [unitToken] = true: this client alone reads the world as ungrouped
function isSolo()
    return KARTTEST.activeUnit ~= nil and KARTTEST.solo[KARTTEST.activeUnit] == true
end
function _G.IsInRaid() if isSolo() then return false end return isRaid end
function _G.IsInGroup() if isSolo() then return false end return count > 0 end
function _G.GetNumGroupMembers() if isSolo() then return 0 end return count end
function _G.GetNumSubgroupMembers()
    if isSolo() then return 0 end
    if isRaid then return 0 end
    return math.max(0, count - 1)
end
function _G.Ambiguate(name, mode)
    if mode == "none" then return name end
    return (name:match("^([^%-]+)")) or name
end

-- Realm -------------------------------------------------------------------------------
KARTTEST.realm = "TarrenMill"
function _G.GetRealmName() return KARTTEST.realm end
function _G.GetNormalizedRealmName() return KARTTEST.realm end

-- Time --------------------------------------------------------------------------------
KARTTEST.now = 1000
function _G.GetTime() return KARTTEST.now end
-- Same clock as GetTime, so AdvanceTime moves the nested-close gap too.
function _G.GetTimePreciseSec() return KARTTEST.now end

-- Wall clock, and it moves with KARTTEST.AdvanceTime like every other clock here. It used to be
-- os.time directly, which meant the one deadline in this addon that is measured in WALL clock -- the
-- four-hour Bind-on-Pickup trade window -- could not be advanced by a test at all: no assertion could
-- reach the timeout warning, the expiry pruning, or what a reload does to the countdown.
--
-- Offset from a fixed epoch rather than from the real one, so a failure reproduces tomorrow as well.
KARTTEST.epoch = 1785000000
function _G.time() return KARTTEST.epoch + math.floor(KARTTEST.now) end
function _G.GetServerTime() return time() end

-- Frames ------------------------------------------------------------------------------
-- No-op frame: enough for a library that creates an event frame or a scanning tooltip at
-- load time. Any method call returns the frame itself so chains do not blow up. A few
-- methods get real behavior on top of that, because the settings-widget store-binding tests
-- need to drive them:
--   SetScript/GetScript actually store and retrieve a handler, so a test can pull out the
--   exact OnClick/OnValueChanged callback a factory registered and call it directly.
--   SetChecked/GetChecked round-trip a real boolean, since a checkbox's OnClick handler reads
--   self:GetChecked() to decide what value to write.
--   GetWidth/GetHeight return 0, a freshly created frame's real starting size, so a size
--   comparison (e.g. "skip rounding a frame this small") sees a number instead of the
--   catch-all's frame-returning stub.
-- HookScript is deliberately left on the catch-all: nothing under test invokes a hooked
-- handler, only ordinary SetScript ones, so a real implementation isn't needed yet.
-- Unknown keys return a value that is BOTH callable and indexable, because addon code uses frames
-- both ways: `f:SetPoint(...)` is a method, `f.bg:SetAlpha(...)` is a child region created earlier
-- by a factory. A plain function covered the first and broke on the second. Calling one returns its
-- first argument, which for a method call is the frame itself, so chains keep working.
-- An unknown key answers nil, like a real frame -- with one exception: a PascalCase name is a
-- Blizzard frame METHOD, and there are hundreds of those the addon may call. Those return a callable
-- that hands back its first argument, so `f:SetPoint(...)` chains keep working.
--
-- The blanket "every unknown key is a truthy child table" this replaces was the single most
-- expensive lie in the harness. Every `if f.ticker then return end` and `if not row.x then` took the
-- wrong branch silently -- the vote window's own countdown ticker was NEVER created in any test
-- because of exactly that line, so the expiry sweep it drives went untested while a test that called
-- the sweep by hand reported it working. Lowercase keys are how this addon stores its own state on a
-- frame, so the split is reliable here.
local frameMeta
local function methodStub() end
-- BackdropTemplateMixin:SetBackdrop is Backdrop.lua:53. The color setters
-- are Backdrop.lua:71 and :85. A frame that does not inherit
-- BackdropTemplate has none of these. The catch-all must not answer
-- them, or a missing inherit stays a silent no-op instead of the
-- client error "attempt to call method 'SetBackdrop' (a nil value)".
local BACKDROP_ONLY = {
    SetBackdrop = true,
    GetBackdrop = true,
    SetBackdropColor = true,
    GetBackdropColor = true,
    SetBackdropBorderColor = true,
    GetBackdropBorderColor = true,
}
local function inheritsToken(inherits, want)
    if type(inherits) ~= "string" then return false end
    for token in inherits:gmatch("[^,%s]+") do
        if token == want then return true end
    end
    return false
end
local function inheritsBackdrop(inherits)
    return inheritsToken(inherits, "BackdropTemplate")
end
frameMeta = {
    __index = function(_, k)
        if BACKDROP_ONLY[k] then return nil end
        if type(k) == "string" and k:match("^%u") then return methodStub end
        return nil
    end,
    __call = function(_, first) return first end,
}
methodStub = function(first) return first end
-- FontString and Texture are regions. SetScript, EnableMouse and HookScript
-- are nil on them, so the call is "attempt to call method 'SetScript'
-- (a nil value)", the same error the client raises. The catch-all would
-- answer those names and hide a tip bound to the text.
local REGION_SCRIPT = { SetScript = true, EnableMouse = true, HookScript = true }
local regionMeta = {
    __index = function(_, k)
        if REGION_SCRIPT[k] then return nil end
        if type(k) == "string" and k:match("^%u") then return methodStub end
        return nil
    end,
    __call = function(_, first) return first end,
}
local function AsRegion(region, objectType)
    region.SetScript = nil
    region.EnableMouse = nil
    region.HookScript = nil
    setmetatable(region, regionMeta)
    region._objectType = objectType
    region._isRegion = true
    function region:GetObjectType() return objectType end
    function region:IsObjectType(kind) return kind == objectType end
    return region
end
-- KAGS creates one real GameTooltip-templated frame at load time, named "KART_GearScanTooltip",
-- and reads its lines back out of _G["KART_GearScanTooltipTextLeft"<i>]:GetText(). Give that one
-- frame real ClearLines/SetInventoryItem/NumLines behavior, driven by a settable table of lines
-- per slot, so KAGS.CountMissingGear's socket check (and Diagnostics.lua's enchant-name lookup) can
-- actually be exercised. Deliberately narrow: SetInventoryItem's unit argument is ignored (every
-- caller passes "player"), and a test asking for more lines than TOOLTIP_MAX_LINES fails loudly
-- rather than silently truncating.
KARTTEST.tooltipLines = {} -- [slot] = { "line 1", "line 2", ... }
local TOOLTIP_MAX_LINES = 20
local function InstallScanTooltip(f)
    local lines = {}
    function f:ClearLines() lines = {} end
    function f:SetInventoryItem(_, slot) lines = KARTTEST.tooltipLines[slot] or {} end
    function f:NumLines() return #lines end
    for i = 1, TOOLTIP_MAX_LINES do
        _G["KART_GearScanTooltipTextLeft" .. i] = { GetText = function() return lines[i] end }
    end
end

-- Frames that asked to hear an event, in registration order, tagged with the client that created
-- them. RegisterEvent used to be a no-op, so a frame that drives real behaviour off an event --
-- LootCouncilRelevance.lua snapshots Blizzard's per-roll verdict the instant START_LOOT_ROLL
-- fires -- stored its handler and was never called. 192 lines of the addon were unreachable from
-- the harness, and its own three assertions could not have noticed.
--
-- Tagged by OWNER because raidsim runs several clients in one process: each loads the addon files
-- into its own environment and so creates its own frames, and firing an event has to reach one
-- client's handlers and nobody else's.
KARTTEST.eventFrames = {}

-- Fires one event at the frames of the client currently executing, in the order they registered
-- -- which is load order, and load order is what decides whether the relevance snapshot sees a
-- roll before Core.lua's dispatcher has resolved it away.
function KARTTEST.FireEvent(event, ...)
    local owner = KARTTEST.frameOwner
    for _, reg in ipairs(KARTTEST.eventFrames) do
        if reg.event == event and reg.owner == owner then
            local handler = reg.frame:GetScript("OnEvent")
            if handler then handler(reg.frame, event, ...) end
        end
    end
end

-- Screen rectangles from anchors. SetPoint is ScriptRegionResizing.lua:63,
-- SetAllPoints is ScriptRegionResizing.lua:49, GetLeft is ScriptRegion.lua:60,
-- GetRect is ScriptRegion.lua:67. The origin is the bottom-left of UIParent.
-- An unanchored region has no rectangle, so GetLeft stays nil.
local ANCHOR_X = {
    TOPLEFT = 0, LEFT = 0, BOTTOMLEFT = 0,
    TOP = 0.5, CENTER = 0.5, BOTTOM = 0.5,
    TOPRIGHT = 1, RIGHT = 1, BOTTOMRIGHT = 1,
}
local ANCHOR_Y = {
    BOTTOMLEFT = 0, BOTTOM = 0, BOTTOMRIGHT = 0,
    LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5,
    TOPLEFT = 1, TOP = 1, TOPRIGHT = 1,
}

-- A 1920×1080 screen. WoW's UI space is 1365.333/uiScale by 768/uiScale,
-- which is exactly 1920×1080 at the default scale 768/1080.
local function ViewportSize()
    local scale = KARTTEST.uiScale
    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
    local w = (1920 * (768 / 1080)) / scale
    local h = 768 / scale
    return w, h
end

-- GetScreenWidth is UIParent.lua. The history window caps its width against
-- this, not against UIParent:GetWidth(), which is the same number here.
function _G.GetScreenWidth()
    local w = ViewportSize()
    return w
end

local function SolveAxis(constraints, explicit)
    local a, b
    for i = 1, #constraints do
        for j = i + 1, #constraints do
            if constraints[i].frac ~= constraints[j].frac then
                a, b = constraints[i], constraints[j]
                break
            end
        end
        if a then break end
    end
    if a then
        local size = (b.at - a.at) / (b.frac - a.frac)
        return a.at - a.frac * size, size, true
    end
    local c = constraints[1]
    local size = explicit or 0
    return c.at - c.frac * size, size, false
end

-- An unsized FontString is the text, the way the client measures it.
-- Width is the existing string metric. Height is the line height once a
-- font or a template exists. A font-less string still errors on
-- GetStringHeight, and a SetSize sticks.
local function UnsizedFontAxis(frame, axis)
    if frame._objectType ~= "FontString" then return nil end
    if axis == "w" then
        if frame._sizedW then return nil end
        local sw = frame.GetStringWidth and frame:GetStringWidth() or 0
        if type(sw) == "number" and sw > 0 then return sw end
        return nil
    end
    if frame._sizedH then return nil end
    if not frame._font and not frame._fontObject then return nil end
    local ok, sh = pcall(frame.GetStringHeight, frame)
    if ok and type(sh) == "number" and sh > 0 then return sh end
    return nil
end

-- The product of the frame's own scale and every parent's, without the UI
-- scale. GetEffectiveScale is this times the UI scale.
local function ChainScale(frame)
    local total, guard = 1, 0
    while frame and frame ~= _G.UIParent and guard < 40 do
        local own = frame.GetScale and frame:GetScale() or 1
        if type(own) == "number" and own > 0 then total = total * own end
        frame = frame.GetParent and frame:GetParent() or nil
        guard = guard + 1
    end
    return total
end
KARTTEST.ChainScale = ChainScale

local function ResolveRect(frame, stack)
    if frame == _G.UIParent then
        local w, h = ViewportSize()
        return { l = 0, b = 0, w = w, h = h, wFromAnchors = true, hFromAnchors = true }
    end
    local pts = frame._points
    if not pts or #pts == 0 then return nil end
    stack = stack or {}
    if stack[frame] then return nil end
    stack[frame] = true
    local horiz, vert = {}, {}
    for i = 1, #pts do
        local point, rel, relPoint, ox, oy = pts[i][1], pts[i][2], pts[i][3], pts[i][4], pts[i][5]
        if type(rel) == "string" then rel = _G[rel] end
        if rel == nil and frame.GetParent then rel = frame:GetParent() end
        local relX = rel and ANCHOR_X[relPoint]
        local ownX = ANCHOR_X[point]
        if rel and relX and ownX and ANCHOR_Y[relPoint] and ANCHOR_Y[point] then
            local rr = ResolveRect(rel, stack)
            if rr then
                -- GetLeft is in the frame's own space (ScriptRegion:GetRect),
                -- which is its effective scale. The relative point is in the
                -- relative frame's space, so it is converted before the
                -- offset, which is already in this frame's space. A child
                -- inherits its parent's scale, so a child of a scaled window
                -- shares the window's space and the ratio is 1.
                local relScale = ChainScale(rel)
                local ownScale = ChainScale(frame)
                local into = relScale / ownScale
                horiz[#horiz + 1] = {
                    frac = ownX,
                    at = (rr.l + relX * rr.w) * into + (ox or 0),
                }
                vert[#vert + 1] = {
                    frac = ANCHOR_Y[point],
                    at = (rr.b + ANCHOR_Y[relPoint] * rr.h) * into + (oy or 0),
                }
            end
        end
    end
    stack[frame] = nil
    if #horiz == 0 then return nil end
    local ew = UnsizedFontAxis(frame, "w") or frame._explicitW or 0
    local eh = UnsizedFontAxis(frame, "h") or frame._explicitH or 0
    local left, w, wAnch = SolveAxis(horiz, ew)
    local bottom, h, hAnch = SolveAxis(vert, eh)
    return { l = left, b = bottom, w = w, h = h, wFromAnchors = wAnch, hFromAnchors = hAnch }
end

-- OnShow / OnHide follow visibility, not the frame's own shown flag.
-- UIHANDLER OnHide (warcraft.wiki.gg): hiding any parent hides the whole child
-- hierarchy, and each shown child gets OnHide. wowprogramming OnShow: the
-- handler runs when the frame becomes visible, including because a parent was
-- shown, and does not run just because the frame was created shown.
-- wowprogramming OnHide: the handler runs when visibility changes to hidden,
-- including because a parent was hidden. IsShown() on the child stays as it was.
local function fireScripts(frame, script)
    if not frame or not frame.GetScript then return end
    local handler = frame:GetScript(script)
    if handler then handler(frame) end
    if not frame.GetScriptHooks then return end
    local hooks = frame:GetScriptHooks(script)
    if not hooks then return end
    for i = 1, #hooks do hooks[i](frame) end
end

local function propagateVisibility(frame, script, depth)
    if depth > 40 then return end
    local kids = frame._children
    if not kids or #kids == 0 then return end
    local copy = {}
    for i = 1, #kids do copy[i] = kids[i] end
    for i = 1, #copy do
        local child = copy[i]
        if child and child.IsShown and child:IsShown()
            and child.GetParent and child:GetParent() == frame then
            fireScripts(child, script)
            if child.IsShown and child:IsShown() then
                propagateVisibility(child, script, depth + 1)
            end
        end
    end
end

-- Font name attributes from FrameXML FontStyles.xml. A typo or an
-- empty string is what the client rejects.
local FONT_TEMPLATES = {
    GlueFontNormalExtraSmall = true, GlueFontHighlightExtraSmall = true,
    GlueFontDisableExtraSmall = true, GlueFontNormal = true, GlueFontHighlight = true,
    GlueFontDisable = true, GlueFontNormalLarge = true, GlueFontHighlightLarge = true,
    GlueFontDisableLarge = true, QuestTitleFont = true, QuestFont = true,
    GameFontNormal = true, GameFontNormalLeft = true, GameFontNormalSmall = true,
    GameFontNormalSmallLeft = true, GameFontHighlight = true, GameFontRed = true,
    GameFontGreen = true, GameFontHighlightLeft = true, GameFontHighlightCenter = true,
    GameFontHighlightRight = true, CombatLogFont = true, ObjectiveFont = true,
    GameFontDisable = true, GameFontDisableLeft = true, GameFontHighlightSmall = true,
    GameFontHighlightSmallRight = true, GameFontHighlightExtraSmall = true,
    GameFontHighlightSmallLeft = true, GameFontHighlightSmallLeftTop = true,
    GameFontHighlightExtraSmallLeft = true, GameFontHighlightExtraSmallLeftTop = true,
    GameFontHighlightSmallOutline = true, GameFontDisableSmall = true,
    GameFontDarkGraySmall = true, GameFontGreenSmall = true, GameFontRedSmall = true,
    GameFontNormalSmallBattleNetBlueLeft = true, GameFontDisableSmallLeft = true,
    GameFontDisableSmall2 = true, GameFontNormalLeftBottom = true,
    GameFontNormalLeftGreen = true, GameFontNormalLeftYellow = true,
    GameFontNormalLeftOrange = true, GameFontNormalLeftLightGreen = true,
    GameFontNormalLeftGrey = true, GameFontNormalLeftLightGrey = true,
    GameFontNormalLeftLightBlue = true, GameFontNormalLeftRed = true,
    GameFontNormalLarge = true, GameFontWhiteLarge = true, GameFontNormalLarge2 = true,
    GameFontNormalLargeOutline = true, GameFontNormalLargeLeft = true,
    GameFontNormalLargeLeftTop = true, GameFontRedLarge = true, GameFontHighlightLarge = true,
    GameFontDisableLarge = true, GameFontHighlightLarge2 = true,
    GameFontNormal_NoShadow = true, GameFontNormalHuge = true, GameFontHighlightHuge = true,
    GameFontDisableHuge = true, GameFontNormalTiny = true, GameFontWhiteTiny = true,
    GameFontDisableTiny = true, GameFontBlackTiny = true, GameFontNormalTiny2 = true,
    GameFontWhiteTiny2 = true, GameFontDisableTiny2 = true, GameFontBlackTiny2 = true,
    GameFontNormalMed1 = true, GameFontNormalMed2 = true, GameFontNormalOutline = true,
    GameFontHighlightOutline = true, GameFontHighlightMedium = true,
    GameFontBlackMedium = true, GameFontBlackSmall = true, GameFontBlack = true,
    GameFontWhite = true, GameFontHighlightMed2 = true, GameFontNormalMed3 = true,
    GameFontHighlightSmall2 = true, GameFontBlackSmall2 = true, GameFontNormalSmall2 = true,
    GameFontNormalWTF2 = true, GameFontNormalWTF2Outline = true, GameFontNormalHuge2 = true,
    GameFontNormalShadowHuge2 = true, GameFontNormalHuge3 = true,
    GameFontNormalHuge3Outline = true, GameFontNormalHuge4 = true,
    GameFontNormalHuge4Outline = true, GameTooltipHeaderText = true, GameTooltipText = true,
    GameTooltipTextSmall = true, IMENormal = true, IMEHighlight = true,
    MovieSubtitleFont = true, QuestDifficulty_Impossible = true,
    QuestDifficulty_VeryDifficult = true, QuestDifficulty_Difficult = true,
    QuestDifficulty_Standard = true, QuestDifficulty_Trivial = true,
    QuestDifficulty_Header = true, LFGActivityHeader = true, LFGActivityEntry = true,
    LFGActivityEntryTrivial = true, LFGActivityEntryDifficult = true,
    CharacterCreateTooltipFont = true, Number14FontWhite = true, Number14FontGray = true,
    NumberFontNormal = true, NumberFontNormalRight = true, NumberFontNormalRightRed = true,
    NumberFontNormalRightYellow = true, NumberFontNormalRightGray = true,
    NumberFontNormalYellow = true, UserScaledFontBody = true, UserScaledFontHeader = true,
    UserScaledFontGlueNormal = true, UserScaledFontGlueDisable = true,
    UserScaledFontGlueHighlight = true, UserScaledFontGlueNormalLarge = true,
    UserScaledFontGlueNormalExtraSmall = true, UserScaledFontGameNormal = true,
    UserScaledFontGameDisable = true, UserScaledFontGameHighlight = true,
    UserScaledFontGameHighlightRight = true, UserScaledFontGameNormalSmall = true,
    UserScaledFontGameDisableSmall = true, UserScaledFontGameHighlightSmall = true,
    UserScaledFontGameNormalLarge = true, UserScaledChatFontNormal = true,
    UserScaledFontNumberNormalRight = true, UserScaledFontNumberNormalRightRed = true,
    UserScaledFontNumberNormalRightYellow = true, UserScaledFontNumberNormalRightGray = true,
}

local function KnownFontTemplate(name)
    return FONT_TEMPLATES[name] == true
end

function _G.CreateFrame(widgetType, name, parent, inherits)
    if type(widgetType) ~= "string" or widgetType == "" then widgetType = "Frame" end
    local f = setmetatable({}, frameMeta)
    f._objectType = widgetType
    if name then _G[name] = f end
    -- The parent was discarded, and the catch-all answers every unknown method with the frame
    -- itself -- so GetParent returned the frame and any walk up the chain looped forever.
    -- KART.BuildSearchIndex does exactly that walk, to find which tab a label lives on, so the
    -- settings search could not be exercised at all until this existed.
    function f:GetParent() return parent end
    function f:SetParent(p)
        if parent and parent._children then
            for i = #parent._children, 1, -1 do
                if parent._children[i] == f then table.remove(parent._children, i) end
            end
        end
        parent = p
        if parent then
            parent._children = parent._children or {}
            parent._children[#parent._children + 1] = f
        end
    end
    -- Frames only: a texture or a font string is a region, not a child.
    function f:GetChildren()
        local kids = {}
        for _, child in ipairs(f._children or {}) do
            if not child._isRegion then kids[#kids + 1] = child end
        end
        return unpack(kids)
    end
    function f:GetNumChildren() return select("#", f:GetChildren()) end
    if parent then f:SetParent(parent) end
    local owner = KARTTEST.frameOwner

    local scripts = {}
    local hooks = {}
    function f:SetScript(scriptType, handler) scripts[scriptType] = handler; return f end
    function f:GetScript(scriptType) return scripts[scriptType] end
    -- Real, because the loss-of-control repair hangs off it: Blizzard hides every UISpecialFrames
    -- entry when the player is stunned, and the only place the addon can notice a hide it did not
    -- ask for is an OnHide hook. A no-op here would report that repair working while every window
    -- still vanished on the first trash pull. Hooks run AFTER the SetScript handler and in the order
    -- they were added, exactly as the real client runs them.
    function f:HookScript(scriptType, handler)
        hooks[scriptType] = hooks[scriptType] or {}
        table.insert(hooks[scriptType], handler)
        return f
    end
    function f:GetScriptHooks(scriptType) return hooks[scriptType] end
    function f:RegisterEvent(event)
        for _, reg in ipairs(KARTTEST.eventFrames) do
            if reg.frame == f and reg.event == event then return f end
        end
        KARTTEST.eventFrames[#KARTTEST.eventFrames + 1] = { frame = f, event = event, owner = owner }
        return f
    end
    function f:UnregisterEvent(event)
        for i = #KARTTEST.eventFrames, 1, -1 do
            local reg = KARTTEST.eventFrames[i]
            if reg.frame == f and reg.event == event then table.remove(KARTTEST.eventFrames, i) end
        end
        return f
    end
    function f:RegisterUnitEvent(event, _)
        return f:RegisterEvent(event)
    end

    local checked = false
    function f:SetChecked(value) checked = not not value; return f end
    function f:GetChecked() return checked end

    -- A size that was never set is 0, which is a freshly created frame's real starting size and what
    -- a "skip rounding a frame this small" comparison needs to see. A size that WAS set is answered
    -- with, like a real frame -- the buff check's name column truncates against its own
    -- GetWidth(), so a stub that always said 0 cut every name in the harness down to "..." and made
    -- the entire column unassertable.
    local width, height = 0, 0
    f._explicitW, f._explicitH = 0, 0
    function f:SetWidth(v) width = tonumber(v) or 0; f._explicitW = width; f._sizedW = true; return f end
    function f:SetHeight(v) height = tonumber(v) or 0; f._explicitH = height; f._sizedH = true; return f end
    function f:SetSize(w, h)
        width, height = tonumber(w) or 0, tonumber(h) or 0
        f._explicitW, f._explicitH = width, height
        f._sizedW, f._sizedH = true, true
        return f
    end
    -- Two anchors on one axis stretch the region. One anchor keeps the size from SetSize.
    function f:GetWidth()
        if f == _G.UIParent then
            local w = ViewportSize()
            return w
        end
        local rect = ResolveRect(f)
        if rect and rect.wFromAnchors then return rect.w end
        return UnsizedFontAxis(f, "w") or width
    end
    function f:GetHeight()
        if f == _G.UIParent then
            local _, h = ViewportSize()
            return h
        end
        local rect = ResolveRect(f)
        if rect and rect.hFromAnchors then return rect.h end
        return UnsizedFontAxis(f, "h") or height
    end
    function f:GetSize() return f:GetWidth(), f:GetHeight() end

    -- Hit-rect insets are real state: KAUI's settings slider keeps a 4px visual track and
    -- expands the clickable area around it. A no-op here would let the factory "succeed" in
    -- tests while the grab-feel fix never actually stuck.
    local hitL, hitR, hitT, hitB = 0, 0, 0, 0
    function f:SetHitRectInsets(l, r, t, b)
        hitL, hitR, hitT, hitB = l or 0, r or 0, t or 0, b or 0
        return f
    end
    function f:GetHitRectInsets() return hitL, hitR, hitT, hitB end

    -- GetLeft is ScriptRegion.lua:60, GetBottom :46, GetRight :71, GetTop :98,
    -- GetRect :67. Nil when the anchor chain does not reach UIParent. A zero would
    -- look like the bottom-left corner and sail past the `if top` guards.
    function f:GetLeft()
        if f == _G.UIParent then return 0 end
        local rect = ResolveRect(f)
        if not rect then return nil end
        return rect.l
    end
    function f:GetBottom()
        if f == _G.UIParent then return 0 end
        local rect = ResolveRect(f)
        if not rect then return nil end
        return rect.b
    end
    function f:GetRight()
        local left = f:GetLeft()
        if left == nil then return nil end
        return left + f:GetWidth()
    end
    function f:GetTop()
        local bottom = f:GetBottom()
        if bottom == nil then return nil end
        return bottom + f:GetHeight()
    end
    function f:GetRect()
        local left = f:GetLeft()
        if left == nil then return nil end
        return left, f:GetBottom(), f:GetWidth(), f:GetHeight()
    end

    -- Frame level IS a number and gets arithmetic done to it (`parent:GetFrameLevel() + 10`).
    local frameLevel = 1
    function f:SetFrameLevel(v) frameLevel = tonumber(v) or frameLevel end
    function f:GetFrameLevel() return frameLevel end

    -- Frame strata is real state rather than a no-op. KAUI moves every window it owns down below
    -- Blizzard's DIALOG stratum while one of the addon's own confirm dialogs is up, and back
    -- afterwards (B55) -- "did it actually move, and did it come back" is the whole assertion, and
    -- a stub that swallowed the write would report a broken clamp as working. MEDIUM is what a
    -- freshly created frame carries in the game.
    local strata = "MEDIUM"
    function f:SetFrameStrata(value) strata = value end
    function f:GetFrameStrata() return strata end

    -- Alpha is real state for the same reason: it is how a control is greyed out and how the Loot
    -- Council windows follow the opacity setting, so "is it dimmed" has to be answerable.
    local alpha = 1
    function f:SetAlpha(value) alpha = value end
    function f:GetAlpha() return alpha end

    -- Whether a control accepts input is real state too, and for the same reason as alpha: the
    -- raid-wide settings box makes its fields read-only while somebody else's config is in force,
    -- and "is this box editable" is the only way to check that. Without these the catch-all answered
    -- something truthy for everything and a test asking the question measured the stub.
    -- Scroll offset, as a number rather than the catch-all's frame: KART.UpdateScrollRange clamps
    -- the current offset against the new range, and comparing a frame to a number is an error that
    -- reads nothing like "this getter was never stubbed".
    -- Anchors, remembered rather than discarded. The addon reads its OWN position back through
    -- GetPoint to save it (the drag handlers on the raidlead bar and the buff-check window), so
    -- without this the whole save-and-restore-position path answered with a frame.
    local points = {}
    f._points = points
    -- SetPoint is ScriptRegionResizing.lua:63. The shapes are (point),
    -- (point, x, y), (point, relativeTo), (point, relativeTo, x, y) and
    -- (point, relativeTo, relativePoint, x, y).
    function f:SetPoint(a, b, c, d, e)
        local entry
        if type(b) == "number" then
            entry = { a, nil, a, b, c or 0 }
        elseif type(c) == "number" then
            entry = { a, b, a, c, d or 0 }
        elseif b == nil and c == nil then
            entry = { a, nil, a, 0, 0 }
        else
            entry = { a, b, c or a, d or 0, e or 0 }
        end
        points[#points + 1] = entry
    end
    function f:ClearAllPoints()
        points = {}
        f._points = points
    end
    -- SetAllPoints is ScriptRegionResizing.lua:49. Both corners stretch to the relative region.
    function f:SetAllPoints(rel)
        f:ClearAllPoints()
        local target = rel
        if target == nil then target = parent end
        f:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
        f:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 0, 0)
    end
    function f:GetNumPointsSet() return #points end
    function f:GetPoint(i)
        local p = points[i or 1]
        if not p then return nil end
        return p[1], p[2], p[3], p[4], p[5]
    end

    local vScroll = 0
    -- The council list is a scroll child. The catch-all used to swallow
    -- SetScrollChild, so a test could not tell the list from the viewport.
    local scrollChild
    function f:SetVerticalScroll(value) vScroll = tonumber(value) or 0 end
    function f:GetVerticalScroll() return vScroll end
    -- ScrollFrame:GetVerticalScrollRange is ScrollFrame.lua:50. The catch-all
    -- would return the frame, so a wheel step could not be clamped.
    function f:GetVerticalScrollRange()
        local content, view = 0, 0
        if scrollChild and scrollChild.GetHeight then
            local h = scrollChild:GetHeight()
            if type(h) == "number" then content = h end
        end
        local vh = f:GetHeight()
        if type(vh) == "number" then view = vh end
        local range = content - view
        if range < 0 then range = 0 end
        return range
    end
    -- ScriptRegion:EnableMouseWheel is ScriptRegion.lua:42.
    function f:EnableMouseWheel(on) f._mouseWheel = on and true or false end
    -- ScrollFrame:SetScrollChild is ScrollFrame.lua:58. One top-left anchor
    -- here. Repeating it on every layout fights the client.
    function f:SetScrollChild(child)
        scrollChild = child
        if child and child.SetParent then child:SetParent(f) end
        if child and child.ClearAllPoints and child.SetPoint then
            child:ClearAllPoints()
            child:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        end
        return f
    end
    function f:GetScrollChild() return scrollChild end

    local mouseEnabled, keyboardEnabled = true, true
    function f:EnableMouse(on) mouseEnabled = on ~= false end
    function f:IsMouseEnabled() return mouseEnabled end
    local movable, clamped = false, false
    function f:SetMovable(on) movable = on and true or false end
    function f:IsMovable() return movable end
    function f:SetClampedToScreen(on) clamped = on and true or false end
    function f:IsClampedToScreen() return clamped end
    function f:EnableKeyboard(on) keyboardEnabled = on ~= false end
    function f:IsKeyboardEnabled() return keyboardEnabled end

    -- A button's enabled state is real for the same reason as alpha above: the export dialog's
    -- mark button disables itself when there is nothing to mark, and "is it disabled" has to be
    -- answerable, or a test asking the question measures the always-truthy catch-all instead.
    -- A state change runs OnEnable / OnDisable, script then hooks, as the client does
    -- (UIButtonTemplate.lua:104 overrides "OnDisable"). KAUI greys a disabled label there.
    local enabled = true
    local function fireState(scriptType)
        local h = f:GetScript(scriptType)
        if h then h(f) end
        for _, hook in ipairs(f:GetScriptHooks(scriptType) or {}) do hook(f) end
    end
    function f:Enable()
        if enabled then return end
        enabled = true
        fireState("OnEnable")
    end
    function f:Disable()
        if not enabled then return end
        enabled = false
        fireState("OnDisable")
    end
    function f:IsEnabled() return enabled end
    -- Frame:LockHighlight is Frame.lua:338, UnlockHighlight is :547,
    -- IsHighlightLocked is :288. The catch-all would answer every one of
    -- these with the frame, so a selected row could not be told from the rest.
    local highlightLocked = false
    function f:LockHighlight() highlightLocked = true end
    function f:UnlockHighlight() highlightLocked = false end
    function f:IsHighlightLocked() return highlightLocked end
    -- Click() delivers a click the way the game does: a disabled button, a hidden one, or one with
    -- the mouse disabled never gets one, so calling it is no stronger an act than a player is capable
    -- of. Hidden counts, and not only for tidiness: the export dialog keeps its mark button off the
    -- All side by hiding it, so a stub that clicked hidden buttons would enforce that rule with
    -- nothing at all. IsShown() rather than the upvalue, which is declared further down this function.
    function f:Click(button)
        if not enabled or not mouseEnabled or not f:IsShown() then return end
        local which = button or "LeftButton"
        local onClick = f:GetScript("OnClick")
        if onClick then onClick(f, which) end
        -- HookScript runs after SetScript, the same order as OnShow.
        for _, hook in ipairs(f:GetScriptHooks("OnClick") or {}) do hook(f, which) end
    end

    -- Getters that must answer with something other than a frame, or callers that build strings and
    -- run loops from them go wrong in ways that look nothing like their cause -- a name concatenated
    -- into a lookup, a region count driving a for loop.
    function f:GetName() return name end
    function f:GetObjectType() return widgetType end
    function f:IsObjectType(kind) return kind == widgetType end
    function f:GetNumRegions() return f._regions and #f._regions or 0 end
    function f:GetNumPoints() return #points end
    function f:GetRegions()
        if not f._regions or #f._regions == 0 then return end
        return unpack(f._regions)
    end
    function f:GetID() return 0 end

    -- Show/Hide fire their scripts, because closing a window is a real event in this addon and not
    -- only a rendering concern: Escape closes anything registered in UISpecialFrames without running
    -- any button handler, so OnHide is the ONLY place a dialog can notice it was dismissed rather
    -- than answered. A stub that swallowed it made that whole class of bug invisible.
    -- They fire only when visibility changes. A parent hide reaches every shown child without
    -- clearing that child's shown flag; a later parent show reaches those same children.
    local shown = true
    function f:Show()
        if shown then return f end
        shown = true
        if not f:IsVisible() then return f end
        fireScripts(f, "OnShow")
        propagateVisibility(f, "OnShow", 0)
        return f
    end
    function f:Hide()
        if not shown then return f end
        local wasVisible = f:IsVisible()
        shown = false
        if not wasVisible then return f end
        fireScripts(f, "OnHide")
        propagateVisibility(f, "OnHide", 0)
        return f
    end
    function f:SetShown(v) if v then return f:Show() end return f:Hide() end
    function f:IsShown() return shown end
    -- Slider and StatusBar values are numbers. The catch-all used to answer
    -- GetValue with the frame, and the first real OnShow (parent shown) then
    -- did math.floor on that table. SetValue does not fire OnValueChanged:
    -- tests call that script themselves, and a fresh slider's SetValue(min)
    -- is the no-op the settings slider already documents.
    if widgetType == "Slider" or widgetType == "StatusBar" then
        local value, vmin, vmax = 0, 0, 0
        function f:SetMinMaxValues(minV, maxV)
            vmin = tonumber(minV) or 0
            vmax = tonumber(maxV) or vmin
            if value < vmin then value = vmin end
            if value > vmax then value = vmax end
            return f
        end
        function f:GetMinMaxValues() return vmin, vmax end
        function f:SetValue(v)
            v = tonumber(v)
            if not v then return f end
            if v < vmin then v = vmin end
            if v > vmax then v = vmax end
            value = v
            return f
        end
        function f:GetValue() return value end
        function f:SetValueStep() return f end
        function f:SetObeyStepOnDrag() return f end
    end
    -- IsShown is ScriptRegion.lua:179. IsVisible is ScriptRegion.lua:183:
    -- shown, and every parent shown.
    function f:IsVisible()
        if not shown then return false end
        local p = parent
        local guard = 0
        while p and guard < 30 do
            if p.IsShown and not p:IsShown() then return false end
            if not p.GetParent then break end
            p = p:GetParent()
            guard = guard + 1
        end
        return true
    end

    local text = ""
    -- EditBox:HighlightText is EditBox.lua:176. No arguments selects the whole
    -- text. The catch-all returned the frame, so a test could not see the
    -- selection. SetText clears it, the same way a new string drops the old one.
    local highlightAll = false
    local hlStart, hlEnd
    -- FontString:SetText is FontString.lua:222. The client errors "Font not set"
    -- when neither a template nor SetFont nor SetFontObject has given the line
    -- a font. Buttons, edit boxes, and the tooltip keep the plain setter.
    function f:SetText(v)
        if f._objectType == "FontString" and not f._font and not f._fontObject then
            error("FontString:SetText(): Font not set")
        end
        text = tostring(v or "")
        if widgetType == "EditBox" then
            highlightAll = false
            hlStart, hlEnd = nil, nil
        end
        return f
    end
    function f:GetText() return text end
    -- EditBox:SetMaxLetters is EditBox.lua:297. The catch-all would return
    -- the frame, so a note cap could not be read back.
    local maxLetters
    function f:SetMaxLetters(n) maxLetters = n end
    function f:GetMaxLetters() return maxLetters end
    -- EditBox:HasFocus is EditBox.lua:168. SetFocus is EditBox.lua:255.
    -- ClearFocus is EditBox.lua:37. The catch-all would return the frame,
    -- and a note guard would then treat every box as focused.
    local focused = false
    function f:SetFocus() focused = true end
    function f:ClearFocus() focused = false end
    function f:HasFocus() return focused end
    -- FontString:SetJustifyH is FontString.lua:182. The catch-all would
    -- return the frame, so a left-aligned column could not be told from
    -- a centered label.
    local justifyH = "CENTER"
    function f:SetJustifyH(value) justifyH = value end
    function f:GetJustifyH() return justifyH end
    -- FontString:SetWordWrap is FontString.lua:245. The catch-all would
    -- return the frame, so a clipped column could not be told from one
    -- that still wraps.
    local wordWrap = true
    function f:SetWordWrap(on) wordWrap = on and true or false end
    function f:CanWordWrap() return wordWrap ~= false end
    function f:GetWordWrap() return wordWrap end
    -- FontString:SetNonSpaceWrap is FontString.lua:192. A long token with no
    -- space stays on one line unless this is set, so a JSON line measures short.
    local nonSpaceWrap = false
    function f:SetNonSpaceWrap(on) nonSpaceWrap = on and true or false end
    function f:GetNonSpaceWrap() return nonSpaceWrap end
    -- FontString:SetMaxLines is FontString.lua:190. GetMaxLines is
    -- FontString.lua:79. The catch-all would return the frame, so a
    -- one-line column could not be told from a wrapped one.
    local maxLines = 0
    function f:SetMaxLines(n) maxLines = n end
    function f:GetMaxLines() return maxLines end
    -- GameTooltip:SetOwner is GameTooltip.lua:171. The catch-all would
    -- return the frame, so a test could not see who owns the tooltip.
    local tipOwner, tipAnchor
    function f:SetOwner(who, anchor)
        tipOwner, tipAnchor = who, anchor
        return f
    end
    function f:GetOwner() return tipOwner, tipAnchor end
    -- Colour and hyperlink codes are not drawn. A link's visible text sits between
    -- the |h markers. GetStringWidth is FontString.lua:115. GetUnboundedStringWidth
    -- is FontString.lua:134. On the client they match when the line is not limited
    -- by its box. Once the line is anchored and shown, word wrap is off, and a
    -- width is set, GetStringWidth is the rendered width, at most that box.
    -- An unanchored line keeps the full width. GetUnboundedStringWidth always
    -- stays the full line. Both use 0.75 of the font size per visible character,
    -- plus the pixel width of each |Tpath:N|t. Without a font size both use 6px
    -- per character plus the same texture width. 0.55 was narrower than the
    -- client, so a title that ran into the next control still passed.
    -- "||" is a drawn pipe and is read first, so an escaped "||T...||t" is
    -- text, not a texture. \1 stands in for it while the codes are stripped.
    local function visibleChars(value)
        local plain = (value or ""):gsub("||", "\1")
        plain = plain:gsub("|H.-|h(.-)|h", "%1")
        plain = plain:gsub("|c%x%x%x%x%x%x%x%x", "")
        plain = plain:gsub("|r", "")
        plain = plain:gsub("|T.-|t", "")
        return #plain
    end
    local function textureWidth(value)
        local extra = 0
        local codes = (value or ""):gsub("||", "\1")
        for size in codes:gmatch("|T[^|]-:(%d+)") do
            extra = extra + (tonumber(size) or 0)
        end
        return extra
    end
    local function measuredWidth(value)
        local raw = value or ""
        local n = visibleChars(raw)
        local base
        if f._fontSize then base = n * 0.75 * f._fontSize
        else base = n * 6 end
        return base + textureWidth(raw)
    end
    function f:GetStringWidth()
        local full = measuredWidth(text)
        -- Max, 2026-12-10: an anchored shown column head read GetWidth 24,
        -- GetStringWidth 24, GetUnboundedStringWidth 27. The getter stops at
        -- the box. An unanchored line with no parent reported the full width.
        local anchored = f.GetNumPoints and f:GetNumPoints() > 0
        local visible = f.IsVisible and f:IsVisible()
        if wordWrap == false and f._sizedW and width > 0 and full > width
            and anchored and visible then
            return width
        end
        return full
    end
    function f:GetUnboundedStringWidth()
        return measuredWidth(text)
    end
    function f:GetStringHeight() return 12 end
    -- EditBox:SetFont is Font.lua:78. The catch-all would swallow it,
    -- so a box registered after the style pass would still measure as 12.
    if widgetType == "EditBox" then
        function f:SetFont(path, size)
            f._font = path
            f._fontSize = size
            return true
        end
        function f:SetFontObject(object)
            if object == nil then
                f._fontObject = nil
                return true
            end
            if not KnownFontTemplate(object) then
                error("SetFontObject(): unknown font template '" .. tostring(object) .. "'")
            end
            f._fontObject = object
            return true
        end
        -- EditBox:GetFont is Font.lua:78. EditBox.lua:71 forwards it.
        -- The client has no EditBox:GetStringHeight (EditBox.lua has no such
        -- method). The frame method would answer 12 and look like a measurement.
        function f:GetFont()
            return f._font, f._fontSize, ""
        end
        f.GetStringHeight = nil
        function f:HighlightText(startPos, endPos)
            if startPos == nil and endPos == nil then
                highlightAll = true
                hlStart, hlEnd = nil, nil
                return
            end
            highlightAll = false
            local body = text or ""
            hlStart = tonumber(startPos) or 0
            hlEnd = tonumber(endPos) or #body
        end
        function f:GetHighlightText()
            local body = text or ""
            if highlightAll then return body end
            if hlStart == nil then return "" end
            local last = hlEnd or #body
            if last < hlStart then return "" end
            return body:sub(hlStart + 1, last)
        end
    end

    -- Scale and backdrop get real behavior for the pixel-border tests: SetPixelBackdrop reads the
    -- frame's effective scale to size its border, and RefreshPixelBorders has to hand the colors
    -- back over a SetBackdrop that drops them. Effective scale is the UI scale times the frame's
    -- own and every parent's, the way a child inherits its window's scale.
    local scale = 1
    function f:SetScale(value) scale = value; return f end
    function f:GetScale() return scale end
    function f:GetEffectiveScale() return KARTTEST.uiScale * KARTTEST.ChainScale(f) end

    local backdrop, bg, edge
    -- Only BackdropTemplate frames have these. Everyone else errors on
    -- the call, the same way the client does.
    if inheritsBackdrop(inherits) then
        function f:SetBackdrop(t) backdrop = t; return f end
        function f:GetBackdrop() return backdrop end
        -- `return bg and unpack(bg)` would truncate to a single value: these getters return all
        -- four components or nothing at all, like the real ones.
        function f:SetBackdropColor(...) bg = { ... }; return f end
        function f:GetBackdropColor() if bg then return unpack(bg) end end
        function f:SetBackdropBorderColor(...) edge = { ... }; return f end
        function f:GetBackdropBorderColor() if edge then return unpack(edge) end end
    end

    -- Colour is the whole answer for a column that has no text: the buff-check grid says "you are
    -- missing this" by tinting an icon red and "this is about to run out" by tinting it amber, and
    -- the durability column says 19% in red and 51% in green with the same three digits. On the
    -- catch-all all of that was a no-op, so an assertion about it could not be written at all.
    -- SetTexture/SetColorTexture are write-only in the real API; these getters exist for the harness
    -- alone, because "which icon is on this row" and "is this stripe shaded" are otherwise
    -- unobservable and the addon decides both from data that can be wrong.
    local texture, colorTexture
    function f:SetTexture(v) texture = v; return f end
    function f:GetTexture() return texture end
    function f:SetColorTexture(...) colorTexture = { ... }; return f end
    function f:GetColorTexture() if colorTexture then return unpack(colorTexture) end end

    local textColor, vertexColor, desaturated
    function f:SetTextColor(...) textColor = { ... }; return f end
    function f:GetTextColor() if textColor then return unpack(textColor) end end
    function f:SetVertexColor(...) vertexColor = { ... }; return f end
    function f:GetVertexColor() if vertexColor then return unpack(vertexColor) end end
    function f:SetDesaturated(v) desaturated = v and true or false; return f end
    function f:IsDesaturated() return desaturated end

    -- TextureBase.lua:151 and :171. A 1px line turns both off so the texel stays
    -- visible on every side when one UI unit is not one physical pixel.
    local snapToPixel, texelBias
    function f:SetSnapToPixelGrid(snap) snapToPixel = snap and true or false; return f end
    function f:GetSnapToPixelGrid() return snapToPixel end
    function f:SetTexelSnappingBias(bias) texelBias = bias; return f end
    function f:GetTexelSnappingBias() return texelBias end

    -- Where the mouse is. The catch-all answered this with the frame -- truthy for every frame at
    -- once, which is not a state a mouse can be in. The council panel's tab close button decides
    -- whether to hide itself from exactly this, and got it wrong twice in ways that cost clicks, so
    -- "the cursor is on that one and not on this one" has to be expressible.
    function f:IsMouseOver() return KARTTEST.mouseOver == f end

    -- Textures and font strings are their OWN regions. The catch-all answered both with the frame
    -- itself, so every texture and label a frame owned was the same object: a row's twelve buff
    -- indicators all wrote over one another, and hiding a label hid the window it sat on. Anything
    -- asserting on a region was really asserting on its parent.
    --
    -- Built from CreateFrame so they answer the same getters (alpha, shown, text, colour) -- the
    -- game's regions are not frames, but every method the addon calls on one is a method a frame
    -- here already has, and a second near-identical factory would drift.
    function f:CreateTexture()
        local region = AsRegion(_G.CreateFrame("Frame", nil, f), "Texture")
        f._regions = f._regions or {}
        f._regions[#f._regions + 1] = region
        return region
    end
    -- Without this the catch-all handed back the frame itself, and a mask's SetAllPoints
    -- then anchored the slider to its own thumb.
    f.CreateMaskTexture = f.CreateTexture
    -- A template or a later SetFont is a font. Measuring without either is the
    -- bug the council windows had: every height came back as 12.
    function f:CreateFontString(_, _, template)
        if template ~= nil and not KnownFontTemplate(template) then
            error("CreateFontString(): unknown font template '" .. tostring(template) .. "'")
        end
        local fs = _G.CreateFrame("Frame", nil, f)
        if KnownFontTemplate(template) then fs._fontObject = template end
        function fs.SetFont(_, path, size)
            fs._font = path
            fs._fontSize = size
            return true
        end
        -- The catch-all would swallow SetFontObject, so a later font object
        -- would still count as missing. Nil clears the font. An unknown
        -- name, or the empty string, is the client error a typo used to hide.
        function fs.SetFontObject(_, object)
            if object == nil then
                fs._fontObject = nil
                return true
            end
            if not KnownFontTemplate(object) then
                error("FontString:SetFontObject(): unknown font template '" .. tostring(object) .. "'")
            end
            fs._fontObject = object
            return true
        end
        -- SetFormattedText formats, then SetText. A missing font errors
        -- with this method's name.
        function fs.SetFormattedText(_, fmt, ...)
            if not fs._font and not fs._fontObject then
                error("FontString:SetFormattedText(): Font not set")
            end
            return fs:SetText(string.format(fmt, ...))
        end
        -- FontString:GetFont answers the path, the height and the flags.
        function fs.GetFont()
            return fs._font, fs._fontSize or 12, ""
        end
        -- GetStringHeight is FontString.lua:111. The drawn line is the font size plus 2.
        function fs.GetStringHeight()
            if not fs._font and not fs._fontObject then
                error("FontString has no font")
            end
            return (fs._fontSize or 12) + 2
        end
        local region = AsRegion(fs, "FontString")
        f._regions = f._regions or {}
        f._regions[#f._regions + 1] = region
        return region
    end

    if name == "KART_GearScanTooltip" then InstallScanTooltip(f) end

    -- Cooldown:SetCooldown is Cooldown.lua:114. The catch-all would answer it
    -- with the frame and drop the start and duration, so only a cooldown records them.
    if widgetType == "Cooldown" or inheritsToken(inherits, "CooldownFrameTemplate") then
        function f:SetCooldown(start, duration, modRate)
            f._cooldown = { start = start, duration = duration, modRate = modRate }
            return f
        end
        function f:Clear()
            f._cooldown = nil
            return f
        end
    end

    return f
end
_G.UIParent = _G.CreateFrame("Frame")
-- Sized, now that a set size is answered with: KAUI.IsSavedPosOnScreen divides by UIParent's width
-- and height, so with both at 0 every saved window position read as off-screen and the restore path
-- was unreachable. Matches KARTTEST.physW/physH below, which is what the game's own default scale
-- assumes.
_G.UIParent:SetSize(1920, 1080)

-- Screen geometry -----------------------------------------------------------------------
-- Two numbers drive every pixel-border test: the physical screen height, and the UI scale that
-- WoW (or, in the reported case, some other addon) has put on UIParent. Their ratio decides how
-- many physical pixels one UI unit is worth -- exactly 1 when the scale matches the resolution,
-- 0.75 on the client that reported B23.
KARTTEST.physW, KARTTEST.physH = 1920, 1080
KARTTEST.uiScale = 768 / 1080 -- the value WoW picks itself, i.e. pixel-perfect

-- Mirrors Blizzard's PixelUtil: the factor is 768 / physical height, set whenever the UI scale
-- changes, and GetNearestPixelSize converts a size in one frame's units to the nearest whole
-- number of physical pixels and back.
_G.PixelUtil = {
    GetPixelToUIUnitFactor = function() return 768 / KARTTEST.physH end,
    GetNearestPixelSize = function(uiUnitSize, layoutScale, minPixels)
        local factor = 768 / KARTTEST.physH
        local numPixels = math.floor(uiUnitSize * layoutScale / factor + 0.5)
        if minPixels then
            if uiUnitSize < 0 then
                if numPixels > -minPixels then numPixels = -minPixels end
            elseif numPixels < minPixels then
                numPixels = minPixels
            end
        end
        return numPixels * factor / layoutScale
    end,
    -- PixelUtil.lua.annotated.lua:42. Height is the nearest whole pixel, at least minPixels.
    SetHeight = function(region, height, minPixels)
        region:SetHeight(PixelUtil.GetNearestPixelSize(height, region:GetEffectiveScale(), minPixels))
    end,
}

-- Optional addon presence ---------------------------------------------------------------
_G.C_AddOns = _G.C_AddOns or {}
KARTTEST.loadedAddons = KARTTEST.loadedAddons or {}
KARTTEST.addonVersions = KARTTEST.addonVersions or {}
function C_AddOns.IsAddOnLoaded(name)
    if KARTTEST.loadedAddons[name] then return true end
    if name == "RCLootCouncil" then return not not _G.KARTTEST.rcLoaded end
    return false
end
function C_AddOns.GetAddOnMetadata(name, field)
    if field ~= "Version" then return nil end
    if KARTTEST.addonVersions[name] then return KARTTEST.addonVersions[name] end
    if name == "KeineAhnungRaidTools" then return "5.0.0" end
    return nil
end

-- Addon restrictions --------------------------------------------------------------------
-- The Midnight-era gate on what an addon may do while an encounter or a Mythic+ run is active
-- (Enum.AddOnRestrictionType, ADDON_RESTRICTION_STATE_CHANGED). Addon messages are among the things
-- that stop going out, which is a strong candidate for the losses of 2026-08-03: loot drops at the
-- END of an encounter, which is exactly when this is still active or just switching off.
--
-- KARTTEST.restrictions[type] = state. A test sets it and raises the event; nothing is inferred here.
_G.Enum = _G.Enum or {}
_G.Enum.RestrictPingsTo = { None = 0, Lead = 1, Assist = 2, TankHealer = 3 }
function _G.InitiateRolePoll()
    KARTTEST.rolePolls = (KARTTEST.rolePolls or 0) + 1
end
_G.CompactRaidFrameManager = CreateFrame("Frame", "CompactRaidFrameManager", UIParent)
_G.CompactRaidFrameManager:Hide()
function _G.CompactRaidFrameManager_UpdateShown()
    if not _G.CompactRaidFrameManager then return end
    _G.CompactRaidFrameManager:SetShown(IsInGroup())
end
_G.Enum.AddOnRestrictionState = { Inactive = 0, Activating = 1, Active = 2 }
_G.Enum.ItemClass = {
    Weapon = 2, Armor = 4, Recipe = 9, Miscellaneous = 15, Housing = 20,
}
_G.Enum.ItemBind = { None = 0, OnAcquire = 1, OnEquip = 2, OnUse = 3 }
_G.Enum.ItemArmorSubclass = { Generic = 0, Cloth = 1, Leather = 2, Mail = 3, Plate = 4, Cosmetic = 5, Shield = 6 }
_G.LOOT_ROLL_TYPE_PASS = 0
_G.LOOT_ROLL_TYPE_NEED = 1
_G.LOOT_ROLL_TYPE_GREED = 2
_G.LOOT_ROLL_TYPE_DISENCHANT = 3
KARTTEST.restrictions = {}
_G.C_RestrictedActions = {
    GetAddOnRestrictionState = function(t) return KARTTEST.restrictions[t] or 0 end,
}

-- NOTE for the simulated raid: KARTTEST.FireEvent only reaches frames owned by the CURRENTLY ACTIVE
-- client (see its `reg.owner == owner` test), so calling this bare closes the gate on ONE client and
-- leaves every other one reading the world normally. Every member of a raid is in the same encounter,
-- so a multi-client test has to raise the event as each of them:
--
--     for _, c in ipairs(sim.clients) do
--         RaidSim.As(c, function()
--             KARTTEST.FireEvent("ADDON_RESTRICTION_STATE_CHANGED", t, state)
--         end)
--     end
--
-- Written down because it cost the 2026-08-06 integration review two wrong conclusions before it was
-- caught -- a guaranteed queue that looked stuck, and an LC_ACTIVE:0 that looked lost -- both of them
-- the harness, not the addon. The single-client tests below are unaffected and use this as it stands.
function KARTTEST.SetRestriction(restrictionType, state)
    KARTTEST.restrictions[restrictionType] = state
    KARTTEST.FireEvent("ADDON_RESTRICTION_STATE_CHANGED", restrictionType, state)
end

-- Chat --------------------------------------------------------------------------------
KARTTEST.sent = {}
-- What the live API answers with (Enum.SendAddonMessageResult): 0 success, 3 AddonMessageThrottle,
-- 8 ChannelThrottle. The real client refuses to send when it is over the rate limit and says so in
-- this return value -- which is the only way an addon can find out, since nothing else is raised.
-- Default 0 so every existing test keeps its current meaning; a test that wants a refusal sets
-- KARTTEST.sendResult (a number, or a function taking the message).
--
-- Deliberately still RECORDS a refused send in KARTTEST.sent: a test asserting "this message was
-- refused" needs to see the attempt, and the addon's own counters are what prove it was noticed.
KARTTEST.sendResult = nil
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, msg, channel, target)
        KARTTEST.sent[#KARTTEST.sent + 1] =
            { prefix = prefix, msg = msg, channel = channel, target = target }
        local r = KARTTEST.sendResult
        if type(r) == "function" then return r(msg) end
        return r or 0
    end,
}
function KARTTEST.ClearSent() KARTTEST.sent = {} end

-- What ChatThrottleLib needs from the client, and nothing beyond it ---------------------
-- CTL halves its own output when the client is below its MIN_FPS of 20. 60 is a healthy client;
-- anything lower would change how much a test gets through for reasons no test is about.
function _G.GetFramerate() return 60 end

-- Blizzard's protected-call wrappers. CTL routes every send and every send callback through these,
-- and CallbackHandler dispatches through securecallfunction too; here a plain call is the whole
-- behaviour. The error handler rethrows rather than swallowing -- a send that blows up inside the
-- library has to fail the suite, not disappear into it.
function _G.securecallfunction(fn, ...) return fn(...) end
function _G.geterrorhandler() return function(err) error(err, 0) end end

-- The real numbers (12.0.1 annotations). CTL carries its own copy for clients that lack the enum,
-- so this exists to keep the harness and the library reading one table instead of two.
_G.Enum.SendAddonMessageResult = {
    Success = 0, InvalidPrefix = 1, InvalidMessage = 2, AddonMessageThrottle = 3,
    InvalidChatType = 4, NotInGroup = 5, TargetRequired = 6, InvalidTarget = 7,
    ChannelThrottle = 8, GeneralError = 9,
}

-- AceComm's lost-data warning writes here. Its call sites are commented out upstream, so this only
-- has to exist.
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
KARTTEST.clipboard = nil
function _G.CopyToClipboard(text)
    KARTTEST.clipboard = text
    return true
end

-- C_EncodingUtil ----------------------------------------------------------------------
-- Harness stand-in. Not retail CBOR, Deflate, or Base64.
-- SerializeCBOR writes a deterministic Lua dump and does not apply the council's
-- depth or map limits. Those live in LootCouncilComms, so a test can round-trip a
-- value the decoder then rejects. CompressString and DecompressString wrap the dump
-- with a marker and do not deflate. EncodeBase64 and DecodeBase64 are real Base64,
-- standard or URL-safe, with padding. Each step inverts the other, including a
-- string longer than 255 bytes.
-- The retail enums, read at the call: Deflate = 0, OptimizeForSize = 2, StandardUrlSafe = 1.
_G.Enum.CompressionMethod = { Deflate = 0, Zlib = 1, Gzip = 2 }
_G.Enum.CompressionLevel = { Default = 0, OptimizeForSpeed = 1, OptimizeForSize = 2 }
_G.Enum.Base64Variant = { Standard = 0, StandardUrlSafe = 1 }

local CODEC_MARK = "\000"

local function codecKeyLess(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    return a < b
end

local function codecNum(n)
    if n == math.floor(n) and n >= -1e15 and n <= 1e15 then
        return string.format("%.0f", n)
    end
    return string.format("%.17g", n)
end

local function codecWrite(value)
    if value == nil then return "0" end
    local kind = type(value)
    if kind == "boolean" then return value and "T" or "F" end
    if kind == "number" then
        local text = codecNum(value)
        return "N" .. #text .. ":" .. text
    end
    if kind == "string" then return "S" .. #value .. ":" .. value end
    if kind ~= "table" then return nil end
    local keys = {}
    for key in pairs(value) do
        local tk = type(key)
        if tk ~= "string" and tk ~= "number" then return nil end
        keys[#keys + 1] = key
    end
    table.sort(keys, codecKeyLess)
    local parts = { "M" .. #keys .. ":" }
    for i = 1, #keys do
        local keyText = codecWrite(keys[i])
        local valText = codecWrite(value[keys[i]])
        if not keyText or not valText then return nil end
        parts[#parts + 1] = keyText
        parts[#parts + 1] = valText
    end
    return table.concat(parts)
end

local codecRead

local function codecScalar(text, index, tag)
    local lenText, nextIndex = text:match("^(%d+):()", index + 1)
    local len = tonumber(lenText)
    if not len or not nextIndex or len < 0 then return nil, index, false end
    if nextIndex + len - 1 > #text then return nil, index, false end
    local raw = text:sub(nextIndex, nextIndex + len - 1)
    if tag == "N" then
        local n = tonumber(raw)
        if type(n) ~= "number" then return nil, index, false end
        return n, nextIndex + len, true
    end
    return raw, nextIndex + len, true
end

local function codecMap(text, index)
    local countText, nextIndex = text:match("^(%d+):()", index + 1)
    local entries = tonumber(countText)
    if not entries or not nextIndex or entries < 0 then
        return nil, index, false
    end
    local unpacked = {}
    local cursor = nextIndex
    for _ = 1, entries do
        local key, afterKey, keyOk = codecRead(text, cursor)
        if not keyOk then return nil, index, false end
        if type(key) ~= "string" and type(key) ~= "number" then return nil, index, false end
        local item, afterItem, itemOk = codecRead(text, afterKey)
        if not itemOk then return nil, index, false end
        unpacked[key] = item
        cursor = afterItem
    end
    return unpacked, cursor, true
end

codecRead = function(text, index)
    if type(index) ~= "number" or index > #text then
        return nil, index, false
    end
    local tag = text:sub(index, index)
    if tag == "0" then return nil, index + 1, true end
    if tag == "T" then return true, index + 1, true end
    if tag == "F" then return false, index + 1, true end
    if tag == "N" or tag == "S" then return codecScalar(text, index, tag) end
    if tag == "M" then return codecMap(text, index) end
    return nil, index, false
end

local B64_STD = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local B64_URL = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

local function b64Map(alphabet)
    local map = {}
    for i = 1, #alphabet do map[alphabet:sub(i, i)] = i - 1 end
    return map
end

local B64_STD_MAP = b64Map(B64_STD)
local B64_URL_MAP = b64Map(B64_URL)

local function b64encode(data, url)
    local alphabet = url and B64_URL or B64_STD
    local out = {}
    local i = 1
    local n = #data
    while i <= n do
        local a = data:byte(i)
        local avail = n - i + 1
        local b = avail >= 2 and data:byte(i + 1) or 0
        local c = avail >= 3 and data:byte(i + 2) or 0
        local triple = a * 65536 + b * 256 + c
        local c1 = math.floor(triple / 262144) % 64
        local c2 = math.floor(triple / 4096) % 64
        local c3 = math.floor(triple / 64) % 64
        local c4 = triple % 64
        out[#out + 1] = alphabet:sub(c1 + 1, c1 + 1)
        out[#out + 1] = alphabet:sub(c2 + 1, c2 + 1)
        out[#out + 1] = avail >= 2 and alphabet:sub(c3 + 1, c3 + 1) or "="
        out[#out + 1] = avail >= 3 and alphabet:sub(c4 + 1, c4 + 1) or "="
        i = i + 3
    end
    return table.concat(out)
end

local function b64decode(data, url)
    if type(data) ~= "string" or data == "" or #data % 4 ~= 0 then return nil end
    local map = url and B64_URL_MAP or B64_STD_MAP
    local out = {}
    for i = 1, #data, 4 do
        local s1, s2 = data:sub(i, i), data:sub(i + 1, i + 1)
        local s3, s4 = data:sub(i + 2, i + 2), data:sub(i + 3, i + 3)
        local v1, v2 = map[s1], map[s2]
        if not v1 or not v2 then return nil end
        if s3 == "=" and s4 ~= "=" then return nil end
        local v3 = s3 == "=" and 0 or map[s3]
        local v4 = s4 == "=" and 0 or map[s4]
        if s3 ~= "=" and not v3 then return nil end
        if s4 ~= "=" and not v4 then return nil end
        local triple = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
        out[#out + 1] = string.char(math.floor(triple / 65536) % 256)
        if s3 ~= "=" then out[#out + 1] = string.char(math.floor(triple / 256) % 256) end
        if s4 ~= "=" then out[#out + 1] = string.char(triple % 256) end
    end
    return table.concat(out)
end

local function urlSafe(variant)
    return variant == _G.Enum.Base64Variant.StandardUrlSafe
end

-- The encode path notes the envelope so a split chunk can be matched by kind.
-- AceComm cuts the text before the harness sees it, and the kind is not in the clear.
local codecNote = nil

_G.C_EncodingUtil = {
    SerializeCBOR = function(value)
        codecNote = nil
        if type(value) == "table" and type(value.kind) == "string" then
            local logNo = type(value.body) == "table" and value.body.logNo or nil
            codecNote = { kind = value.kind, logNo = logNo }
        end
        if type(value) ~= "table" and type(value) ~= "string"
            and type(value) ~= "number" and type(value) ~= "boolean" and value ~= nil then
            return nil
        end
        return codecWrite(value, 1)
    end,
    DeserializeCBOR = function(source)
        if type(source) ~= "string" or source == "" then return nil end
        local value, cursor, ok = codecRead(source, 1, 1)
        if not ok or cursor ~= #source + 1 then return nil end
        return value
    end,
    CompressString = function(source, method, level)
        KARTTEST.codecCall = KARTTEST.codecCall or {}
        KARTTEST.codecCall.method = method
        KARTTEST.codecCall.level = level
        if type(source) ~= "string" then return nil end
        if method ~= nil and method ~= _G.Enum.CompressionMethod.Deflate then return nil end
        return CODEC_MARK .. source
    end,
    DecompressString = function(source, method)
        if type(source) ~= "string" or source:sub(1, 1) ~= CODEC_MARK then return nil end
        if method ~= nil and method ~= _G.Enum.CompressionMethod.Deflate then return nil end
        return source:sub(2)
    end,
    EncodeBase64 = function(source, variant)
        KARTTEST.codecCall = KARTTEST.codecCall or {}
        KARTTEST.codecCall.variant = variant
        if type(source) ~= "string" then return nil end
        local out = b64encode(source, urlSafe(variant))
        -- Only the compressed envelope is a council payload. A raw Base64 probe must not
        -- inherit the previous note.
        if codecNote and source:sub(1, 1) == CODEC_MARK then
            KARTTEST.codecByText = KARTTEST.codecByText or {}
            KARTTEST.codecByText[out] = codecNote
            if #out > 255 then KARTTEST.codecByText[out:sub(1, 254)] = codecNote end
        end
        codecNote = nil
        return out
    end,
    DecodeBase64 = function(source, variant)
        if type(source) ~= "string" then return nil end
        return b64decode(source, urlSafe(variant))
    end,
}

-- Items -------------------------------------------------------------------------------
KARTTEST.inventory = {}   -- [slot] = itemLink
function _G.GetInventoryItemLink(_, slot) return KARTTEST.inventory[slot] end
KARTTEST.weaponEnchant = { false, 0, 0, 0, false, 0, 0, 0 }
function _G.GetWeaponEnchantInfo() return unpack(KARTTEST.weaponEnchant) end
function _G.GetAverageItemLevel() return 0, KARTTEST.equippedIlvl or 0 end
-- [link] = equip location string (e.g. "INVTYPE_WEAPONMAINHAND"), so a test can give a fake
-- item link a configurable equip location without a real client's item database.
KARTTEST.equipLocs = {}

-- Item database ------------------------------------------------------------------------
-- Registered by a test, keyed by itemID. Fixtures are taken from a real loot history
-- rather than invented, so classID/subclassID are the values the live client actually reports.
KARTTEST.items = {} -- [itemID] = { name =, link =, quality =, ilvl =, classID =, subclassID =, equipLoc =, bind =, cached = }

function KARTTEST.AddItem(def)
    KARTTEST.items[def.id] = def
    -- Shaped like a real Midnight drop, bonus IDs and all. The old skeleton link was ~55 bytes where
    -- a live one is 100-200+, which meant no message the suite produced ever came close to the
    -- transport's 255-byte cap and none of the addon's three guards against it was ever exercised.
    def.link = def.link or ("|cffa335ee|Hitem:" .. def.id ..
        "::::::::80:268::14:8:11946,10390,12043,10255,1540,10879,11996:::::|h[" .. def.name .. "]|h|r")
    return def
end

-- The real item API takes an ID, an "item:NNN" string or a full link interchangeably. A bare numeric
-- STRING is the form the addon actually passes on the path that rebuilds an item from a message
-- payload -- payload captures are strings -- and a stub that only understood numbers and links made
-- that whole rebuild answer nil.
local function itemIDOf(v)
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    return tonumber(v:match("item:(%d+)")) or tonumber(v)
end

local function itemOf(v)
    local id = itemIDOf(v)
    return id and KARTTEST.items[id] or nil
end

-- The live client answers about the VARIANT it was asked about, and a stub keyed on the bare item id
-- alone cannot: "item:249326" is the BASE version of the item -- base item level, base stats -- while
-- the same id carrying bonus ids is the 285 that actually dropped. A whole raid read the base version
-- off their vote windows on 2026-08-03 because only the id travelled between clients (B119), and no
-- test could see it: both forms answered with the same link here.
--
-- Opt-in per fixture item, via def.baseIlvl. Without it nothing changes, so the items every other
-- test was written against behave exactly as before.
local function variantFor(it, v)
    if it.baseIlvl == nil then return it.link, it.ilvl end
    local asked = type(v) == "string"
        and (v:match("|H(item:[^|]+)|h") or v:match("^(item:.+)$"))
        or nil
    -- Anything beyond the plain id is the real drop; the plain id, a number, or "item:ID" is the base.
    if asked and not asked:match("^item:%d+$") then return it.link, it.ilvl end
    return "|cffa335ee|Hitem:" .. it.id .. "|h[" .. it.name .. "]|h|r", it.baseIlvl
end

-- An uncached item answers nil from GetItemInfo, exactly as the live client does before the server
-- has sent it -- which is the state the "???" bug lived in.
_G.C_Item = {
    GetItemInfo = function(v)
        local it = itemOf(v)
        if not it or it.cached == false then return nil end
        local link, ilvl = variantFor(it, v)
        return it.name, link, it.quality, ilvl, nil, nil, nil, nil, it.equipLoc,
               nil, nil, it.classID, it.subclassID, it.bind, nil, it.setID
    end,
    GetItemInfoInstant = function(v)
        local it = itemOf(v)
        -- Falls back to the flat equipLocs table the gear-scan tests drive, which predates the item
        -- database and only ever needed the fourth return.
        if not it then
            return nil, nil, nil, KARTTEST.equipLocs[v], nil, nil,
                KARTTEST.subclassIDs and KARTTEST.subclassIDs[v]
        end
        return it.id, nil, nil, it.equipLoc, nil, it.classID, it.subclassID
    end,
    -- ItemDocumentation.lua:146.
    DoesItemExistByID = function(v) return itemOf(v) ~= nil end,
    GetItemIconByID = function(v)
        local it = itemOf(v)
        return it and ("Interface\\Icons\\" .. it.name) or nil
    end,
    -- Bag counts for the Healthstone column. Driven by KARTTEST.itemCounts so a test can
    -- give the player a stone without building a bag inventory. includeUses (charges) is
    -- a different question: a live dump of GetItemCount(5512) was 1, while charges can
    -- be 0 on the same item. Presence must not pass includeUses.
    GetItemCount = function(itemID, includeBank, includeUses)
        if includeUses then return 0 end
        return (KARTTEST.itemCounts and KARTTEST.itemCounts[itemID]) or 0
    end,
    -- The item's stat block, keyed by the ITEM_MOD_* tokens the live API uses. Answers nil for an
    -- item the fixture gave no stats, which is the same "not loaded yet" the real one returns before
    -- the server has sent the item -- and the relevance rule treats it the same way: no opinion.
    GetItemStats = function(v)
        local it = itemOf(v)
        if not it or it.cached == false then return nil end
        return it.stats
    end,
    -- The EFFECTIVE item level of one specific link, upgrades included -- which is not
    -- GetItemInfo's fourth return, that being the item's base level. Droptimizer needs the
    -- difference: the same item simmed at several upgrade tracks appears more than once in the
    -- companion's cache, and the rolled level is what picks the right candidate. Absent here until
    -- 2026-08-01, which is one of the reasons that module had never executed in a test at all.
    -- detailedIlvl = false means the client cannot answer yet, which is what the real one does for an
    -- item this client has not cached -- on a fresh login, every item that has not dropped. Falling
    -- back to the base level unconditionally made that case unreachable, and it is a case with its
    -- own branch: with no level to measure against, Droptimizer picks the largest gain instead of
    -- the closest one.
    GetDetailedItemLevelInfo = function(v)
        local it = itemOf(v)
        if not it or it.detailedIlvl == false then return nil end
        return it.detailedIlvl or it.ilvl
    end,
    -- specID 0 is the class-wide question. A function or a per-item table
    -- answers it. Anything unset is not usable, so a test has to opt in.
    DoesItemContainSpec = function(itemInfo, classID, specID)
        local id = itemIDOf(itemInfo)
        local spec = KARTTEST.containSpec
        if type(spec) == "function" then return spec(id, classID, specID) end
        if type(spec) == "table" then
            local row = spec[id]
            if type(row) == "function" then return row(classID, specID) end
            if type(row) == "table" then return row[classID] and true or false end
            return row and true or false
        end
        return false
    end,
}

-- Item:CreateFromItemID():ContinueOnItemLoad(cb) -- the event-driven escape the addon uses when
-- polling has given up. The callback fires when a test marks the item cached.
KARTTEST.pendingItemLoads = {}
local function itemLoader(id)
    return {
        ContinueOnItemLoad = function(_, cb)
            local it = KARTTEST.items[id]
            if it and it.cached ~= false then return cb() end
            KARTTEST.pendingItemLoads[id] = KARTTEST.pendingItemLoads[id] or {}
            -- Who asked is remembered with the callback, the same way the timer stub does it: this
            -- runs later, from KARTTEST.CacheItem, and a callback that refreshes a window can send
            -- addon messages -- which belong to that client and to nobody else.
            table.insert(KARTTEST.pendingItemLoads[id], {
                fn = cb,
                owner = KARTTEST.frameOwner,
                ctx = KARTTEST.CaptureContext and KARTTEST.CaptureContext() or nil,
            })
        end,
        GetItemID = function() return id end,
    }
end

_G.Item = {
    CreateFromItemID   = function(_, id) return itemLoader(type(id) == "number" and id or itemIDOf(id)) end,
    CreateFromItemLink = function(_, link) return itemLoader(itemIDOf(link)) end,
}
-- Called both as Item:CreateFromItemID(id) and Item.CreateFromItemID(id) in the wild; accept either
-- by ignoring a leading self that is the Item table itself.
local rawCreateID, rawCreateLink = _G.Item.CreateFromItemID, _G.Item.CreateFromItemLink
_G.Item.CreateFromItemID = function(a, b) if a == _G.Item then return rawCreateID(a, b) end return rawCreateID(nil, a) end
_G.Item.CreateFromItemLink = function(a, b) if a == _G.Item then return rawCreateLink(a, b) end return rawCreateLink(nil, a) end

-- Group loot. GetLootRollItemInfo's positions are the wiki returns.
-- canNeed and canGreed default to true unless the fixture says false.
KARTTEST.rolls = KARTTEST.rolls or {}
KARTTEST.lootRolls = KARTTEST.lootRolls or {}
function _G.GetLootRollItemInfo(rollID)
    local r = (KARTTEST.rolls and KARTTEST.rolls[rollID]) or {}
    local canNeed = r.canNeed
    if canNeed == nil then canNeed = true end
    local canGreed = r.canGreed
    if canGreed == nil then canGreed = true end
    local canTransmog = r.canTransmog
    if canTransmog == nil then canTransmog = false end
    return r.texture or "tex", r.name or "Item", r.count or 1, r.quality or 4,
        r.bindOnPickUp and true or false,
        canNeed and true or false,
        canGreed and true or false,
        r.canDisenchant and true or false,
        0, 0, 0, 0, canTransmog and true or false
end
function _G.GetLootRollItemLink(rollID)
    local r = KARTTEST.rolls and KARTTEST.rolls[rollID]
    return r and r.link or nil
end
function _G.RollOnLoot(rollID, rollType)
    KARTTEST.lootRolls[#KARTTEST.lootRolls + 1] = {
        rollID = rollID, rollType = rollType, by = KARTTEST.activeUnit,
    }
end
-- ConfirmLootRoll(rollID, roll). Wiki.lua:3567. Not marked protected.
KARTTEST.confirmedRolls = KARTTEST.confirmedRolls or {}
function _G.ConfirmLootRoll(rollID, roll)
    KARTTEST.confirmedRolls[#KARTTEST.confirmedRolls + 1] = {
        rollID = rollID, roll = roll, by = KARTTEST.activeUnit,
    }
end
-- StaticPopup_Hide(which, data). StaticPopup.lua:418. data limits the hide
-- to the dialog that stored this roll id.
KARTTEST.popupHides = KARTTEST.popupHides or {}
function _G.StaticPopup_Hide(which, data)
    KARTTEST.popupHides[#KARTTEST.popupHides + 1] = { which = which, data = data }
end

-- Encounter loot history. A row's number is lootListKey (12.1; lootListID before). Missing key is nil, same as an API that has no row yet.
KARTTEST.encounterDrops = KARTTEST.encounterDrops or {}
_G.C_LootHistory = _G.C_LootHistory or {}
function _G.C_LootHistory.GetSortedDropsForEncounter(encounterID)
    local all = KARTTEST.encounterDrops
    if type(all) ~= "table" then return nil end
    return all[encounterID]
end

function KARTTEST.CacheItem(id)
    local it = KARTTEST.items[id]
    if it then it.cached = true end
    local prevOwner = KARTTEST.frameOwner
    for _, pending in ipairs(KARTTEST.pendingItemLoads[id] or {}) do
        KARTTEST.frameOwner = pending.owner
        local prevCtx = pending.ctx and KARTTEST.RestoreContext(pending.ctx)
        pending.fn()
        if prevCtx then KARTTEST.RestoreContext(prevCtx) end
    end
    KARTTEST.frameOwner = prevOwner
    KARTTEST.pendingItemLoads[id] = nil
end

-- Transmog appearances, for the FALLBACK path in LootCouncilRelevance.lua -- the one taken by an
-- item that never had a Blizzard roll on this client (/kart add, or a client that was dead when
-- it dropped). Three separate facts, because the addon has to ask three separate questions and
-- conflating any two of them is what B39 was:
--   appearance  -- does this item have an appearance at all (rings and trinkets do not)
--   collectible -- can THIS character ever learn that source
--   owned       -- has it already been collected
KARTTEST.appearances = {}
local function appearanceFor(link)
    local id = tonumber(type(link) == "string" and link:match("item:(%d+)") or nil)
    return id and KARTTEST.appearances[id] or nil
end
_G.C_TransmogCollection = {
    GetItemInfo = function(link)
        local a = appearanceFor(link)
        if not a or not a.appearance then return nil end
        return a.appearance, a.source
    end,
    PlayerCanCollectSource = function(sourceID)
        for _, a in pairs(KARTTEST.appearances) do
            if a.source == sourceID then return a.collectible ~= false end
        end
        return true
    end,
    PlayerHasTransmogByItemInfo = function(link)
        local a = appearanceFor(link)
        return a ~= nil and a.owned == true
    end,
}

-- Who is standing close enough to trade with, as a set of unit tokens a test fills in. A hard false
-- meant every trade-reminder row read as out of range for ever, so the colour that tells the
-- lootmaster who is reachable right now could not be asserted at all.
KARTTEST.inRange = {}
function _G.CheckInteractDistance(unit, _) return KARTTEST.inRange[unit] == true end
KARTTEST.initiatedTrades = {}
function _G.InitiateTrade(unit)
    KARTTEST.initiatedTrades[#KARTTEST.initiatedTrades + 1] = unit
end
_G.MAX_TRADE_ITEMS = _G.MAX_TRADE_ITEMS or 7
-- Combat lockdown is a switch a test flips, not a constant. Half this addon has a branch for it
-- -- the raidlead bar refuses to change frames, keybinds defer themselves -- and a hard false
-- meant none of those branches had ever run.
KARTTEST.inCombat = false
function _G.InCombatLockdown() return KARTTEST.inCombat end

-- Secure visibility drivers. The raidlead bar uses RegisterStateDriver so it can hide in combat
-- without calling Show/Hide on SecureActionButtonTemplate children. The real client re-evaluates
-- the macro whenever combat/group state changes; here a test flips the switches and calls
-- KARTTEST.ApplyVisibilityDrivers to stand in for that.
KARTTEST.visibilityDrivers = {}
local function evalVisibilityMacro(macro)
    for part in string.gmatch(macro or "", "[^;]+") do
        part = part:match("^%s*(.-)%s*$")
        local cond, action = part:match("^%[(.-)%](.+)$")
        if not cond then
            return part == "show"
        end
        local match
        if cond == "combat" then
            match = KARTTEST.inCombat
        elseif cond == "group" then
            match = IsInGroup()
        else
            match = false
        end
        if match then return action == "show" end
    end
    return true
end
function KARTTEST.ApplyVisibilityDrivers()
    for frame, macro in pairs(KARTTEST.visibilityDrivers) do
        if evalVisibilityMacro(macro) then frame:Show() else frame:Hide() end
    end
end
function _G.RegisterStateDriver(frame, state, macro)
    if state == "visibility" then
        KARTTEST.visibilityDrivers[frame] = macro
        KARTTEST.ApplyVisibilityDrivers()
    end
end
function _G.UnregisterStateDriver(frame, state)
    if state == "visibility" then KARTTEST.visibilityDrivers[frame] = nil end
end

-- Override bindings outrank the player's own keybinds for the whole session, so which frame owns
-- them and whether they were given back is the only interesting thing about them.
KARTTEST.overrideBindings = {}
-- The mouse button the binding clicks with, kept apart so the table above keeps its shape.
KARTTEST.overrideBindingMouse = {}
function _G.SetOverrideBindingClick(owner, _, key, button, mouseButton)
    KARTTEST.overrideBindings[owner] = KARTTEST.overrideBindings[owner] or {}
    KARTTEST.overrideBindings[owner][key] = button or true
    KARTTEST.overrideBindingMouse[owner] = KARTTEST.overrideBindingMouse[owner] or {}
    KARTTEST.overrideBindingMouse[owner][key] = mouseButton or "LeftButton"
end
function _G.ClearOverrideBindings(owner)
    KARTTEST.overrideBindings[owner] = nil
    KARTTEST.overrideBindingMouse[owner] = nil
end
-- A key press on an override binding: the named button gets the click the binding asked for.
function KARTTEST.PressBinding(owner, key)
    local name = KARTTEST.overrideBindings[owner] and KARTTEST.overrideBindings[owner][key]
    if type(name) ~= "string" then return false end
    local mouse = KARTTEST.overrideBindingMouse[owner] and KARTTEST.overrideBindingMouse[owner][key]
    return KARTTEST.Click(_G[name], mouse)
end

-- Values the client refuses to let an addon read (see KAUtil.IsSecret). A real secret string throws
-- on every string operation and cannot be built in plain Lua, so what is modelled here is the part
-- that actually matters: it looks like an ordinary string to `type()`, and issecretvalue is the only
-- way to tell. A test marks a string secret by putting it in this table.
KARTTEST.secretValues = {}
function _G.issecretvalue(value)
    return KARTTEST.secretValues[value] == true
end

-- Equality on a secret throws in the client. Lua 5.1 never calls __eq against nil or
-- across types, so a line hook stands in: it fails when a line in a watched source
-- compares a local that holds a secret with nil or "" and the same line has not asked
-- IsSecret first. watched is a set of chunk names ("@File.lua"). Returns ok, where.
do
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
    local COMPARES = {
        "()([%a_][%w_]*)%s*[=~]=%s*nil",
        '()([%a_][%w_]*)%s*[=~]=%s*""',
    }
    function KARTTEST.NoBareSecretCompare(watched, fn)
        local bad
        -- LuaJIT keeps one global hook. Put back whatever ran before (luacov under
        -- KART_COVERAGE), or every later test file loses its line coverage.
        local prevHook, prevMask, prevCount = debug.gethook()
        debug.sethook(function(_, lineNo)
            local info = debug.getinfo(2, "S")
            if bad or not info or not watched[info.source] then return end
            local line = SourceLines(info.source)[lineNo] or ""
            for _, pattern in ipairs(COMPARES) do
                for at, name in line:gmatch(pattern) do
                    local found, value = LocalValue(3, name)
                    local asked = line:find("IsSecret(" .. name .. ")", 1, true)
                    if found and KARTTEST.secretValues[value] and not (asked and asked < at) then
                        bad = info.source .. ":" .. lineNo
                    end
                end
            end
        end, "l")
        local ok, err = pcall(fn)
        if prevHook then debug.sethook(prevHook, prevMask, prevCount) else debug.sethook() end
        return ok and bad == nil, bad or err
    end
end
-- WoW exposes Lua's os.date under this name. The loot-history export formats every row's date and
-- time through it, which is why that whole path had never run here before 2026-08-01.
_G.date = os.date
-- Blizzard's post-hook. Real behaviour, not a no-op: the settings panel hooks its own edit boxes
-- through this, so swallowing the hook would silently disable whatever it installed.
function _G.hooksecurefunc(a, b, c)
    local tbl, name, hook = a, b, c
    if type(a) == "string" then tbl, name, hook = _G, a, b end
    local orig = tbl[name]
    tbl[name] = function(...)
        local r = orig and orig(...)
        hook(...)
        return r
    end
end
-- Counted, not performed. Two paths end in a reload rather than doing the work themselves -- the
-- settings reset and a profile that changes the language -- and "did it reload" is the only way to
-- tell those apart from a path that quietly did nothing.
KARTTEST.reloads = 0
function _G.ReloadUI() KARTTEST.reloads = KARTTEST.reloads + 1 end
-- The three modifiers, driven by a settable table so a test can record a bound key the way a player
-- holding one would. Alt was the one missing entirely, which is the only one that could not be
-- pressed while recording a keybind.
KARTTEST.modifiers = {}
function _G.IsShiftKeyDown() return KARTTEST.modifiers.shift or false end
function _G.IsControlKeyDown() return KARTTEST.modifiers.ctrl or false end
function _G.IsAltKeyDown() return KARTTEST.modifiers.alt or false end
-- IsModifierKeyDown is InputDocumentation.lua:61.
function _G.IsModifierKeyDown() return IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown() end
function _G.PlaySound(id)
    KARTTEST.sounds = KARTTEST.sounds or {}
    KARTTEST.sounds[#KARTTEST.sounds + 1] = id
end
_G.SOUNDKIT = { RAID_WARNING = 8959, READY_CHECK = 8960 }
-- instanceType is part of the answer, not decoration: "none" is where the player spends most of
-- their time, and anything deciding on the difficultyID alone has to say what it expects that ID to
-- be out there. Defaults to a raid because that is what almost every test here is about.
-- mapID (return 8) defaults to 2912 like before; overridable via KARTTEST.instance.mapID so a test
-- can tell two instances apart by id as well as by name (LootHistory's instance/instanceID fields).
-- One table for the whole process: every raidsim client sees the same GetInstanceInfo. A sender
-- that is supposed to be in town is an isolated test (unprimed ntMapId/ntDiff), not a second
-- instance field on the simulator.
KARTTEST.instance = { name = "The Voidspire", instanceType = "raid",
                      difficultyID = 16, difficultyName = "Mythic" }
function _G.GetInstanceInfo()
    local i = KARTTEST.instance
    return i.name, i.instanceType or "raid", i.difficultyID, i.difficultyName, 20, 0, false,
           i.mapID or 2912
end

-- Midnight: GetMouseFocus is gone. Notes row drop reads this list and walks GetParent to the row.
KARTTEST.mouseFoci = {}
function _G.GetMouseFoci()
    return KARTTEST.mouseFoci
end
-- Screen pixels; Notes drag highlight divides by the row's effective scale.
KARTTEST.cursorX, KARTTEST.cursorY = 0, 0
function _G.GetCursorPosition()
    return KARTTEST.cursorX, KARTTEST.cursorY
end

-- Combat logging, as real state: AutoLog's whole job is deciding when to turn this on and, more
-- delicately, when it is allowed to turn it back off. None of these three existed here before
-- 2026-08-01, so KART.AutoLog.Evaluate had never run.
KARTTEST.logging = false
KARTTEST.cvars = {}
function _G.LoggingCombat(on)
    if on ~= nil then KARTTEST.logging = not not on end
    return KARTTEST.logging
end
function _G.SetCVar(name, value) KARTTEST.cvars[name] = value end
function _G.GetCVar(name) return KARTTEST.cvars[name] end
KARTTEST.keystoneLevel = 0
_G.C_ChallengeMode = {
    GetActiveKeystoneInfo = function() return KARTTEST.keystoneLevel end,
}

-- Spell lookup the Co-Tank taunt path uses. Names and textures are per-id tables a test fills;
-- missing ids return nil, which is what C_Spell does for an unknown spell.
KARTTEST.spellNames = {
    [355] = "Taunt",
    [56222] = "Dark Command",
    [49576] = "Death Grip",
    [62124] = "Hand of Reckoning",
    [115546] = "Provoke",
    [6795] = "Growl",
    [185245] = "Torment",
}
KARTTEST.spellTextures = {
    [355] = 132270,
    [56222] = 136088,
    [49576] = 237532,
    [62124] = 135984,
    [115546] = 620830,
    [6795] = 132270,
    [185245] = 1344647,
}
_G.C_Spell = {
    GetSpellName = function(id) return KARTTEST.spellNames[id] end,
    GetSpellTexture = function(id) return KARTTEST.spellTextures[id] end,
}

-- Midnight spec APIs. GetSpecialization returns a 1-based index; GetSpecializationInfo's first
-- return is specId (71 Arms, 250 Blood, …).
KARTTEST.specIndex = 1
KARTTEST.specId = 71
_G.C_SpecializationInfo = {
    GetSpecialization = function() return KARTTEST.specIndex end,
    GetSpecializationInfo = function()
        return KARTTEST.specId, "Spec", "", 0, "TANK"
    end,
}

-- Macros: recorded, and they throw in combat the way the protected API does.
KARTTEST.macros = {}
KARTTEST.macroCalls = {}
function _G.GetMacroIndexByName(name)
    for i, m in ipairs(KARTTEST.macros) do
        if m.name == name then return i end
    end
    return 0
end
function _G.CreateMacro(name, icon, body, perCharacter)
    KARTTEST.macroCalls[#KARTTEST.macroCalls + 1] = { op = "create", name = name, icon = icon, body = body }
    if InCombatLockdown() then error("Cannot create macros while in combat") end
    KARTTEST.macros[#KARTTEST.macros + 1] =
        { name = name, icon = icon, body = body, perCharacter = perCharacter }
    return #KARTTEST.macros
end
function _G.EditMacro(index, name, icon, body)
    KARTTEST.macroCalls[#KARTTEST.macroCalls + 1] = { op = "edit", index = index, name = name, icon = icon, body = body }
    if InCombatLockdown() then error("Cannot edit macros while in combat") end
    local m = KARTTEST.macros[index]
    if not m then return end
    if name then m.name = name end
    if icon then m.icon = icon end
    if body then m.body = body end
    return index
end
function KARTTEST.ClearMacros()
    KARTTEST.macros = {}
    KARTTEST.macroCalls = {}
end
-- Loot history stamps every entry with the difficulty it was won on, and the catch-up sync resolves
-- a received difficulty ID back to its name.
function _G.GetDifficultyInfo(id)
    local i = KARTTEST.instance
    if id ~= i.difficultyID then return nil end
    return i.difficultyName, "raid", false, false, false, false, id
end
function _G.CreateColor(r, g, b, a)
    return { r = r, g = g, b = b, a = a,
             GetRGB = function(s) return s.r, s.g, s.b end,
             GetRGBA = function(s) return s.r, s.g, s.b, s.a end,
             GenerateHexColor = function() return "ffffffff" end }
end

-- Chat / misc ---------------------------------------------------------------------------
-- Visible chat, recorded rather than swallowed. The 255-byte cap is the client's own and is the
-- whole reason this is worth modelling: a longer line does not get truncated into something the raid
-- can still read, it does not arrive at all. Anything over the cap is recorded under `refused` so a
-- test can assert about the message that was never sent, which is what a silent failure looks like
-- from the inside.
KARTTEST.chat = {}
function _G.SendChatMessage(msg, channel, _, target)
    msg = tostring(msg or "")
    KARTTEST.chat[#KARTTEST.chat + 1] =
        { msg = msg, channel = channel, target = target, refused = #msg > 255, by = KARTTEST.activeUnit }
end
function KARTTEST.ClearChat() KARTTEST.chat = {} end
function _G.IsInGuild() return false end
function _G.GetNumGuildMembers() return 0 end
function _G.GetGuildRosterInfo() end
function _G.GuildControlGetNumRanks() return 0 end
function _G.GuildControlGetRankName() return "" end
_G.C_GuildInfo = _G.C_GuildInfo or {}
function _G.C_GuildInfo.GuildRoster() end
-- The tooltip, as data. C_TooltipInfo.GetItemByID is how an addon reads a line no item API exposes:
-- whether the ASKING character may use the item. Line types and fields as measured in the client
-- (12.1.7, death knight). Driven per fixture item, and absent unless the fixture says so:
--   classesAllowed  class display names: the "Classes:" line, usable for those classes only
--   cannotEquip     { CLASSFILE = true }: the slot line, isValidItemType false for those classes
--   requires        { text = usable }: any other requirement line, such as a level or a profession
-- What /kart ptr reads about the client itself. Present so that probe can be exercised at all: it is
-- the one command whose whole job is to work on the FIRST try on a client nobody has tested against.
function _G.GetBuildInfo() return "12.1.0", "60000", "Aug 06 2026", 120100 end
_G.C_CVar = { GetCVar = function(name) return KARTTEST.cvars and KARTTEST.cvars[name] or nil end }
KARTTEST.cvars = { ActionButtonUseKeyDown = "1" }

KARTTEST.aurasSecret = false
_G.C_Secrets = _G.C_Secrets or {}
function _G.C_Secrets.ShouldAurasBeSecret()
    return not not KARTTEST.aurasSecret
end

_G.Enum.TooltipDataLineType = { EquipSlot = 21, UsageRequirement = 43 }
_G.Enum.TooltipDataUsageRequirementType = { RaceClass = 0, Skill = 2, Level = 5 }

-- What Blizzard says about a Bind-on-Pickup item's remaining trade window, which it says in the
-- TOOLTIP and as localized text -- there is no API that answers it as a number. KART reads it to
-- check its own four-hour stamp against the item itself (see Trade.GetBagTradeTimeRemaining).
--
-- Per bag item, keyed by link: a number of seconds still tradeable, "bound" for an item that is
-- soulbound with no trade line left at all -- an item that can never be handed over, which is a
-- different thing from one whose four hours are nearly up -- or "warbound" for the account-bound
-- forms, which say the same thing in a different word. An item nobody put in here says nothing about
-- binding, which is what an ordinary unbound item's tooltip does.
--
-- A LIST value gives the copies their own states, in bag order: two copies of one item, one of them
-- an old fully-bound one from a previous lockout, is the case where "whichever slot we reach first"
-- and "the one the obligation is about" stop being the same slot.
KARTTEST.bagTradeTime = {}
_G.ITEM_SOULBOUND = "Soulbound"
_G.ITEM_ACCOUNTBOUND = "Account Bound"
_G.ITEM_BNETACCOUNTBOUND = "Battle.net Account Bound"
_G.ITEM_ACCOUNTBOUND_UNTIL_EQUIP = "Warbound until equipped"
_G.BIND_TRADE_TIME_REMAINING = "You may trade this item with players that were also eligible to loot this item for the next %s."
_G.INT_SPELL_DURATION_HOURS = "%d |4hour:hours;"
_G.INT_SPELL_DURATION_MIN = "%d |4min:min;"
_G.INT_SPELL_DURATION_SEC = "%d |4sec:sec;"

-- Built from the same globals the addon parses back, so the harness cannot agree with it by using
-- different words than the client would.
local function PluralUnit(fmt, n)
    local singular, plural = fmt:match("|4([^:]+):([^;]+);")
    return n .. " " .. (n == 1 and singular or plural)
end
local function DurationText(seconds)
    local parts = {}
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if hours > 0 then parts[#parts + 1] = PluralUnit(_G.INT_SPELL_DURATION_HOURS, hours) end
    if minutes > 0 then parts[#parts + 1] = PluralUnit(_G.INT_SPELL_DURATION_MIN, minutes) end
    if #parts == 0 then parts[1] = PluralUnit(_G.INT_SPELL_DURATION_SEC, math.floor(seconds)) end
    return table.concat(parts, " ")
end

-- Several locales write BIND_TRADE_TIME_REMAINING with a POSITIONAL insertion ("%1$s"), which is a
-- real client string and which string.format cannot take. Normalized here so the harness can model
-- such a locale at all -- the addon reads the raw global, which is the point of the exercise.
local function TradeLine(text)
    return string.format((_G.BIND_TRADE_TIME_REMAINING:gsub("%%%d+%$s", "%%s")), text)
end

-- Which copy of an item this slot is. Two copies of one link occupy two slots, and a list value in
-- KARTTEST.bagTradeTime gives them a state each, in bag order.
local function CopyIndex(bag, slot, link)
    local n = 0
    for b = 0, 4 do
        for s = 1, #(BagsNow()[b] or {}) do
            if (BagsNow()[b] or {})[s] == link then
                n = n + 1
                if b == bag and s == slot then return n end
            end
        end
    end
    return n
end

_G.C_TooltipInfo = {
    GetBagItem = function(bag, slot)
        local link = (BagsNow()[bag] or {})[slot]
        if not link then return nil end
        local it = itemOf(link)
        local lines = { { leftText = it and it.name or link } }
        local state = KARTTEST.bagTradeTime[link]
        if type(state) == "table" then state = state[CopyIndex(bag, slot, link)] end
        if state == "bound" then
            lines[#lines + 1] = { leftText = _G.ITEM_SOULBOUND }
        elseif state == "warbound" then
            lines[#lines + 1] = { leftText = _G.ITEM_ACCOUNTBOUND_UNTIL_EQUIP }
        elseif type(state) == "number" then
            lines[#lines + 1] = { leftText = _G.ITEM_SOULBOUND }
            lines[#lines + 1] = { leftText = TradeLine(DurationText(state)) }
        end
        return { lines = lines }
    end,
    GetItemByID = function(itemID)
        local it = KARTTEST.items[itemID]
        if not it or it.cached == false then return nil end
        local lines = { { leftText = it.name } }
        local _, class = UnitClass("player")
        if it.cannotEquip then
            lines[#lines + 1] = {
                type = Enum.TooltipDataLineType.EquipSlot, leftText = "Main Hand",
                isValidItemType = not it.cannotEquip[class],
            }
        end
        for kind, usable in pairs(it.requires or {}) do
            lines[#lines + 1] = {
                type = Enum.TooltipDataLineType.UsageRequirement, leftText = "Requires " .. kind,
                usable = usable, requirementType = Enum.TooltipDataUsageRequirementType[kind],
            }
        end
        if it.classesAllowed then
            local usable = false
            for _, name in ipairs(it.classesAllowed) do
                if name:gsub(" ", ""):upper() == class then usable = true end
            end
            lines[#lines + 1] = {
                type = Enum.TooltipDataLineType.UsageRequirement, usable = usable,
                requirementType = Enum.TooltipDataUsageRequirementType.RaceClass,
                leftText = "Classes: " .. table.concat(it.classesAllowed, ", "),
            }
        end
        return { lines = lines }
    end,
}

_G.UISpecialFrames = {}

-- TableUtil.lua.annotated.lua:72, :229 and :60. Counters let a test see that the
-- escape list goes through these instead of a hand-written loop.
function _G.tIndexOf(tbl, item)
    KARTTEST.tIndexOf = (KARTTEST.tIndexOf or 0) + 1
    if type(tbl) ~= "table" then return nil end
    for i = 1, #tbl do
        if tbl[i] == item then return i end
    end
end

function _G.tInsertUnique(tbl, item)
    KARTTEST.tInsertUnique = (KARTTEST.tInsertUnique or 0) + 1
    if type(tbl) ~= "table" then return nil end
    if _G.tIndexOf(tbl, item) then return nil end
    tbl[#tbl + 1] = item
    return #tbl
end

function _G.tDeleteItem(tbl, item)
    KARTTEST.tDeleteItem = (KARTTEST.tDeleteItem or 0) + 1
    if type(tbl) ~= "table" then return 0 end
    local size = #tbl
    local index = size
    while index > 0 do
        if tbl[index] == item then table.remove(tbl, index) end
        index = index - 1
    end
    return size - #tbl
end
-- CloseSpecialWindows is
-- Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua:1110 (Gethe
-- wow-ui-source, live). CloseAllWindows at :1179 calls CloseWindows, which
-- securecalls this
-- at :1172. It walks UISpecialFrames with pairs and hides every shown frame.
-- Removing the current name inside that Hide skips the next one, so this
-- loop does not copy the list. The client returns 1 or nil. The harness
-- returns true when it hid one, which is what an Escape press consumes.
function _G.CloseSpecialWindows()
    local list = _G.UISpecialFrames
    if type(list) ~= "table" then return false end
    local hid = false
    for _, name in pairs(list) do
        local frame = _G[name]
        if frame and frame.IsShown and frame:IsShown() and frame.Hide then
            frame:Hide()
            hid = true
        end
    end
    return hid
end
-- Popups are recorded rather than shown, so a test can accept one deliberately. Several confirms
-- are load-bearing -- reassigning a winner routes THROUGH one -- and a stub that silently swallowed
-- them made the addon look broken when it was doing exactly the right thing.
KARTTEST.popups = {}
-- `owner` is whichever client raised it. A dialog is one player's screen: without this, a test could
-- accept a popup that was shown to somebody else entirely, and "the raid leader was asked" would be
-- indistinguishable from "everyone was asked".
-- The real one returns nil when it could not show the dialog -- all four popup slots are in use, or
-- the name was never registered. Callers that latch "already asked" before checking that return
-- value burn the latch on a question nobody was shown. KARTTEST.popupsBlocked models a full pool.
function _G.StaticPopup_Show(which, a, b, data)
    if KARTTEST.popupsBlocked then return nil end
    -- The text the PLAYER ends up reading, resolved the way the game resolves it: the dialog's own
    -- `text` with the show arguments substituted into it. Recording only `a` and `b` meant a
    -- confirmation could be asserted on without anybody checking that the question it asks actually
    -- names them -- which is the whole point of a count in a "remove N players?" dialog.
    local reg = (KARTTEST.PopupRegistry and KARTTEST.PopupRegistry()) or StaticPopupDialogs
    local def = reg and reg[which]
    local shown = def and def.text
    if shown and (a ~= nil or b ~= nil) then
        local ok, formatted = pcall(string.format, shown, a, b)
        if ok then shown = formatted end
    end
    KARTTEST.popups[#KARTTEST.popups + 1] =
        { which = which, a = a, b = b, data = data, text = shown, owner = KARTTEST.activeUnit }
    return { data = data }
end
-- Answers the most recent popup of that name the way a player clicking its accept button would.
function KARTTEST.AcceptPopup(which)
    for i = #KARTTEST.popups, 1, -1 do
        local p = KARTTEST.popups[i]
        if p.which == which and p.owner == KARTTEST.activeUnit then
            table.remove(KARTTEST.popups, i)
            -- The dialog table belongs to whichever client is executing (see raidsim), so this
            -- runs that client's handler and no one else's.
            local reg = (KARTTEST.PopupRegistry and KARTTEST.PopupRegistry()) or StaticPopupDialogs
            local def = reg[which]
            if def and def.OnAccept then def.OnAccept({ data = p.data }, p.data) end
            return true
        end
    end
    return false
end
-- Context menus. This was an empty stub, which meant the initializer -- the function that builds
-- every entry the menu will contain -- was never called: eight menus across the addon, and not one
-- of their bodies had ever run. The addon uses CreateTitle, CreateButton, CreateRadio and
-- CreateDivider, so answering them honestly is cheap.
--
-- Entries are recorded in the order they are created, which is the order they appear on screen, and
-- a button's function is kept so a test can click it.
-- CreateButton WITHOUT a function is Blizzard's way of declaring a submenu: the returned descriptor
-- takes further entries of its own. LootCouncilPanel's "change vote" menu is built that way, so a
-- descriptor that could not do it would fail the moment the menu opened.
local function NewMenuNode()
    local node = { entries = {} }
    function node:CreateTitle(text)
        table.insert(self.entries, { kind = "title", text = text })
    end
    -- SharedMenuDescriptionProxy:CreateDivider is SharedMenuDescriptionProxy.lua:24.
    function node:CreateDivider()
        table.insert(self.entries, { kind = "divider" })
    end
    function node:CreateButton(text, fn)
        local entry = NewMenuNode()
        entry.kind, entry.text, entry.fn = "button", text, fn
        -- Greyed-out entries are still shown; KARTTEST.ClickMenu refuses them the way the game does.
        function entry.SetEnabled(_, on) entry.disabled = not on end
        table.insert(self.entries, entry)
        return entry
    end
    -- RootMenuDescription:SetScrollMode, 11_0_0_MenuImplementationGuide.lua:351.
    function node:SetScrollMode(height) self.scrollHeight = height end
    -- The entry keeps isSelected and data, so a test can ask which radio the game would mark.
    function node:CreateRadio(text, isSelected, setSelected, data)
        local entry = self:CreateButton(text, function()
            if setSelected then setSelected(data) end
        end)
        entry.radio, entry.data = true, data
        function entry.IsSelected() return isSelected and isSelected(data) and true or false end
        return entry
    end
    return node
end

_G.MenuUtil = {
    CreateContextMenu = function(owner, initializer)
        local root = NewMenuNode()
        initializer(owner, root)
        KARTTEST.lastMenu = root
        return root
    end,
}
-- Clicks a widget the way the game delivers a click: a frame with the mouse disabled never receives
-- one, so calling its OnClick directly is a stronger act than a player is capable of. Returns
-- whether the click landed.
function KARTTEST.Click(widget, button)
    if not widget or (widget.IsMouseEnabled and not widget:IsMouseEnabled()) then return false end
    local onClick = widget.GetScript and widget:GetScript("OnClick")
    if not onClick then return false end
    onClick(widget, button or "LeftButton")
    return true
end

-- Finds a button by label in the most recent menu, descending into submenus, so a test names the
-- entry it means rather than a path.
local function FindMenuEntry(node, label)
    for _, entry in ipairs((node or {}).entries or {}) do
        if entry.kind == "button" and entry.text == label then return entry end
        local nested = FindMenuEntry(entry, label)
        if nested then return nested end
    end
    return nil
end
-- Clicks that entry the way a player would. Returns false if the menu has no such entry, or if it
-- is greyed out -- so a test can assert on an option being absent or inert as well as on what it
-- does.
function KARTTEST.ClickMenu(label)
    local entry = FindMenuEntry(KARTTEST.lastMenu, label)
    if not entry or entry.disabled then return false end
    if entry.fn then entry.fn() end
    return true
end
-- The entry itself, submenus included, so a test can read a submenu or a radio mark.
function KARTTEST.MenuEntry(label)
    return FindMenuEntry(KARTTEST.lastMenu, label)
end
-- The labels of the most recent menu's top-level buttons, titles excluded.
function KARTTEST.MenuLabels()
    local out = {}
    for _, entry in ipairs((KARTTEST.lastMenu or {}).entries or {}) do
        if entry.kind == "button" then out[#out + 1] = entry.text end
    end
    return out
end
_G.LE_PARTY_CATEGORY_HOME, _G.LE_PARTY_CATEGORY_INSTANCE = 1, 2
-- Only the real class tokens, and nil for anything else -- which is what the game answers too.
-- A blanket __index returning white for EVERY key made "this client does not know that class"
-- unreachable in the harness, and that is not a corner case: history entries outlive expansions in
-- a SavedVariable, the class arrives from a peer as a bare string, and the row colours by it.
local CLASS_TOKENS = {
    "DEATHKNIGHT", "DEMONHUNTER", "DRUID", "EVOKER", "HUNTER", "MAGE", "MONK",
    "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR",
}
-- Distinct per class, so "this row is coloured by the RIGHT class" is a question that can be asked
-- at all -- with every token answering white, a correct colour and a fallback were the same value.
-- These are NOT Blizzard's palette and deliberately so: a test that pinned a real hex would be
-- asserting a fact this file cannot know. What it can honestly promise is that two classes differ
-- and that the unknown-class fallback (which every reader spells 0.8/0.8/0.8 or 1/1/1) differs from
-- all of them.
_G.RAID_CLASS_COLORS = {}
for i, token in ipairs(CLASS_TOKENS) do
    _G.RAID_CLASS_COLORS[token] = { r = i / 20, g = 0.5, b = 1 - i / 20 }
end

-- The class icon's slice of Blizzard's shared circle texture. LC.SetClassIconTexture hides the icon
-- when the token is missing here, and an empty table meant it hid it for EVERY class in every test
-- -- so three lines of that function had never run. The coordinates are a 4x4 grid because the real
-- sheet is one; which class sits in which cell is not something this harness needs to be right
-- about, and no test may assert a specific cell.
_G.CLASS_ICON_TEXCOORDS = {}
for i, token in ipairs(CLASS_TOKENS) do
    local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
    _G.CLASS_ICON_TEXCOORDS[token] = { col * 0.25, col * 0.25 + 0.25, row * 0.25, row * 0.25 + 0.25 }
end
_G.ITEM_QUALITY_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, hex = "|cffffffff" } end })
_G.YES, _G.NO, _G.ACCEPT, _G.CANCEL, _G.OKAY, _G.CLOSE, _G.UNKNOWN = "Yes", "No", "Accept", "Cancel", "Okay", "Close", "Unknown"
_G.GameTooltip = _G.CreateFrame("Frame")

-- Socket text globals: KAGS scans _G for every "EMPTY_SOCKET_*" string rather than hardcoding
-- them, so the harness needs at least one to exercise that path.
_G.EMPTY_SOCKET_PRISMATIC = "Prismatic Socket"

-- The table StaticPopupDialogs entries are registered into. Real WoW creates it; here it only
-- needs to exist and hold whatever KAUI:RegisterStaticPopup puts in it.
_G.StaticPopupDialogs = {}

-- Blizzard owns SlashCmdList and it always exists in the game. The addon only writes fields into
-- it; assigning the global itself would taint every slash command (see BreakTimer.lua).
_G.SlashCmdList = _G.SlashCmdList or {}
