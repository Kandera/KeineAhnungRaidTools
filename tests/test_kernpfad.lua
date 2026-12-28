-- Core.lua never loads in the other tests. This one loads the toc files once, the way the
-- client does, and fires every eventHandlers event. ADDON_LOADED for this addon has to
-- walk OnOwnAddonLoaded through to UpdateStyles. No second client, and no award on the wire.

local ADDON = "KeineAhnungRaidTools"

local function Slurp(path)
    local f = assert(io.open(path, "r"))
    local text = f:read("*a")
    f:close()
    return text
end

local files = {}
for line in Slurp("KeineAhnungRaidTools.toc"):gmatch("[^\r\n]+") do
    -- A load tag may follow the path. The same matcher as test_locales, minus Libs,
    -- which run.lua already loaded.
    local path = line:match("^([%w_/\\%.%-]+%.lua)")
    if path and not path:match("^Libs") then
        files[#files + 1] = (path:gsub("\\", "/"))
    end
end

-- A fresh LibStub, not the one the rest of the suite already filled. Loading KASC a
-- second time into that one fails on the duplicate OIL handler. ChatThrottleLib stays
-- the global one: its own guard refuses a second copy, and AceComm finds it on _G.
local LibStub = { libs = {}, minors = {}, minor = 2 }
function LibStub:NewLibrary(major, minor)
    minor = assert(tonumber(tostring(minor):match("%d+")))
    local oldminor = self.minors[major]
    if oldminor and oldminor >= minor then return nil end
    self.minors[major], self.libs[major] = minor, self.libs[major] or {}
    return self.libs[major]
end
function LibStub:GetLibrary(major, silent)
    if not self.libs[major] and not silent then
        error(("Cannot find a library instance of %q."):format(tostring(major)), 2)
    end
    return self.libs[major]
end
setmetatable(LibStub, { __call = LibStub.GetLibrary })

-- LibDataBroker is not in this tree. Core.lua asks for it while the file is loading.
-- LibDBIcon is the optional lookup. AddonCompartmentFrame and GetLocale are the other
-- two pieces this harness does not ship and this load needs.
local ldb = LibStub:NewLibrary("LibDataBroker-1.1", 1)
function ldb:NewDataObject(name, obj)
    self.objects = self.objects or {}
    self.objects[name] = obj
    return obj
end

local env = setmetatable({
    KART = {},
    KART_Settings = {},
    KART_Profiles = {},
    KART_PlayerCache = {},
    KART_RCOwed = {},
    LibStub = LibStub,
    GetLocale = function() return "enUS" end,
    AddonCompartmentFrame = { RegisterAddon = function() end },
}, { __index = _G })

local ownerBefore = KARTTEST.frameOwner
local rosterBefore = KARTTEST.SnapshotRoster()
-- The load schedules C_Timer.After on the shared queue (status strip, auto-promote,
-- control loss). This file runs last today; a later file would AdvanceTime into them.
local timersBefore = KARTTEST.timers
KARTTEST.timers = {}
KARTTEST.frameOwner = "kernpfad"
KARTTEST.SetParty({})

local LIBS = {
    "Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
    "Libs/AceComm-3.0/AceComm-3.0.lua",
    "Libs/KAUtil-1.0/KAUtil-1.0.lua",
    "Libs/KAGS-1.0/KAGS-1.0.lua",
    "Libs/KASC-1.0/KASC-1.0.lua",
    "Libs/KAUI-1.0/KAUI-1.0.lua",
}

local loadOk, loadErr = pcall(function()
    for _, path in ipairs(LIBS) do
        local chunk = assert(loadstring(Slurp(path), "@" .. path))
        setfenv(chunk, env)
        chunk(ADDON, env.KART)
    end
    for _, path in ipairs(files) do
        local chunk = assert(loadstring(Slurp(path), "@" .. path))
        setfenv(chunk, env)
        chunk(ADDON, env.KART)
    end
end)
T.eq(loadOk, true, "the toc files, including Core.lua, load: " .. tostring(loadErr))

local block = Slurp("Core.lua"):match("local eventHandlers = {(.-)}")
local events = {}
for name in (block or ""):gmatch("([%u_]+)%s*=") do
    events[#events + 1] = name
end
local sawAddon = false
for _, event in ipairs(events) do
    if event == "ADDON_LOADED" then sawAddon = true end
end
T.eq(sawAddon, true, "ADDON_LOADED is one of the dispatched events")

local function eventRows(event)
    local n = 0
    for i = 1, #KARTTEST.eventFrames do
        local reg = KARTTEST.eventFrames[i]
        if reg.owner == "kernpfad" and reg.event == event then n = n + 1 end
    end
    return n
end

local function commHandlers(prefix)
    local ace = env.LibStub("AceComm-3.0")
    local bucket = ace.callbacks and ace.callbacks.events and ace.callbacks.events[prefix]
    local n = 0
    if type(bucket) == "table" then
        for _ in pairs(bucket) do n = n + 1 end
    end
    return n
end

if loadOk then
    -- The file-load SyncBound ran while the saved switch was still absent.
    local rollBefore = eventRows("START_LOOT_ROLL")
    local pewBefore = eventRows("PLAYER_ENTERING_WORLD")
    local logoutBefore = eventRows("PLAYER_LOGOUT")
    T.eq(commHandlers("KARTCL"), 0, "file load registers no session prefix")
    T.eq(commHandlers("KARTCLB"), 0, "file load registers no bulk prefix")
    T.eq(rollBefore, 0, "file load registers no roll handler")

    env.KART_Settings.kartCouncilActive = true
    local loadedOk, loadedErr = pcall(KARTTEST.FireEvent, "ADDON_LOADED", ADDON)
    T.eq(loadedOk, true, "ADDON_LOADED fires once without a Lua error: " .. tostring(loadedErr))
    T.eq(commHandlers("KARTCL"), 1, "ADDON_LOADED registers the session prefix")
    T.eq(commHandlers("KARTCLB"), 1, "ADDON_LOADED registers the bulk prefix")
    T.eq(eventRows("START_LOOT_ROLL"), rollBefore + 1, "ADDON_LOADED registers the roll handler")
    T.eq(eventRows("PLAYER_ENTERING_WORLD"), pewBefore + 1,
        "ADDON_LOADED registers the login frame")
    T.eq(eventRows("PLAYER_LOGOUT"), logoutBefore + 1, "ADDON_LOADED registers logout")

    -- The rest of this file fires every Core event. Leave the council off for that.
    env.KART_Settings.kartCouncilActive = false
    if env.KART.LC and env.KART.LC.SyncBound then env.KART.LC.SyncBound() end

    for _, event in ipairs(events) do
        if event ~= "ADDON_LOADED" then
            local ok, err = pcall(KARTTEST.FireEvent, event)
            T.eq(ok, true, event .. " fires once without a Lua error: " .. tostring(err))
        end
    end
    T.eq(env.KART_Settings.language, "Auto",
        "ADDON_LOADED for KART applies the language on the way through the load")
    local scale = env.KART.MainFrame and env.KART.MainFrame:GetScale()
    T.eq(scale, 1.1, "ADDON_LOADED runs through to UpdateStyles")

    -- READY_CHECK is SecretInChatMessagingLockdown: in a running key or boss the
    -- initiator is secret. The stub string cannot throw on :match, so the secret
    -- one must stay "waiting", and the buff check must still open.
    KARTTEST.SetParty({ { name = "Alric" }, { name = "Bramor" }, { name = "Me" } })
    local shown = 0
    local realShow = env.KART.ShowBuffCheck
    env.KART.ShowBuffCheck = function() shown = shown + 1 end
    env.KART_Settings.showBuffCheck = true
    env.KART_Settings.bcModuleEnabled = true
    local secretInitiator = "Alric-TarrenMill"
    KARTTEST.secretValues[secretInitiator] = true
    local rcOk, rcErr = pcall(KARTTEST.FireEvent, "READY_CHECK", secretInitiator, 35)
    KARTTEST.secretValues[secretInitiator] = nil
    T.eq(rcOk, true, "READY_CHECK with a secret initiator fires without error: " .. tostring(rcErr))
    T.eq(env.KART.ReadyCheckStatus.Alric, "waiting", "a secret initiator is not read")
    T.eq(env.KART.ReadyCheckStatus.Bramor, "waiting", "the rest of the group is seeded")
    T.eq(shown, 1, "the buff check still opens on a secret initiator")
    -- Control: a readable initiator is ready, so the test above cannot pass by the
    -- line simply being gone.
    KARTTEST.FireEvent("READY_CHECK", "Alric-TarrenMill", 35)
    T.eq(env.KART.ReadyCheckStatus.Alric, "ready", "a readable initiator counts as ready")
    T.eq(shown, 2, "and the buff check opens again")
    -- UnitName is SecretWhenUnitIdentityRestricted: a secret group name is no key.
    KARTTEST.secretValues.Bramor = true
    local seedOk, seedErr = pcall(KARTTEST.FireEvent, "READY_CHECK", "Me", 35)
    KARTTEST.secretValues.Bramor = nil
    T.eq(seedOk, true, "READY_CHECK with a secret group name fires without error: " .. tostring(seedErr))
    T.is_nil(env.KART.ReadyCheckStatus.Bramor, "a secret group name is not seeded")
    T.eq(env.KART.ReadyCheckStatus.Alric, "waiting", "the readable names are seeded")
    T.eq(shown, 3, "and the buff check opens")
    -- The same for a confirmation from a unit whose name is secret.
    local bramorUnit
    for _, u in ipairs({ "party1", "party2", "party3", "party4" }) do
        if UnitName(u) == "Bramor" then bramorUnit = u end
    end
    T.truthy(bramorUnit, "Bramor has a party token")
    KARTTEST.secretValues.Bramor = true
    local confOk, confErr = pcall(KARTTEST.FireEvent, "READY_CHECK_CONFIRM", bramorUnit, 1)
    KARTTEST.secretValues.Bramor = nil
    T.eq(confOk, true, "READY_CHECK_CONFIRM from a secret name fires without error: " .. tostring(confErr))
    T.is_nil(env.KART.ReadyCheckStatus.Bramor, "a secret name's confirmation is not recorded")
    KARTTEST.FireEvent("READY_CHECK_CONFIRM", bramorUnit, 1)
    T.eq(env.KART.ReadyCheckStatus.Bramor, "ready", "a readable confirmation is recorded")
    env.KART.ShowBuffCheck = realShow

    -- The start of combat ends a running drag of the two frames that hold secure buttons.
    local barEnd, rowEnd = env.KART.EndRaidleadBarDrag, env.KART.CT.EndRowDrag
    local ended = {}
    env.KART.EndRaidleadBarDrag = function() ended[#ended + 1] = "bar" end
    env.KART.CT.EndRowDrag = function() ended[#ended + 1] = "row" end
    KARTTEST.FireEvent("PLAYER_REGEN_DISABLED")
    env.KART.EndRaidleadBarDrag, env.KART.CT.EndRowDrag = barEnd, rowEnd
    T.eq(table.concat(ended, " "), "bar row", "the start of combat ends both drags")
    env.KART_Settings.showBuffCheck = nil
    env.KART_Settings.bcModuleEnabled = nil
end

KARTTEST.frameOwner = ownerBefore
KARTTEST.timers = timersBefore
KARTTEST.RestoreRoster(rosterBefore)
