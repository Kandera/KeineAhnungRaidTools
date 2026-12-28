-- The toc files run before ADDON_LOADED fills the SavedVariables. A player who reloads
-- in a raid loads every main chunk with all of them nil, and the council binds at file
-- load (LootCouncilLoot.lua -> LC.SyncBound -> RC.OnRosterUpdate). BugSack 2026-12-14:
-- a raid leader with RC loaded errored in RC.ResolvedCouncilGUIDs on KART_Settings.
-- Raid leader and raid member, each with RC loaded and without. One ADDON_LOADED each.

local ADDON = "KeineAhnungRaidTools"

local function Slurp(path)
    local f = assert(io.open(path, "r"))
    local text = f:read("*a")
    f:close()
    return text
end

local toc = Slurp("KeineAhnungRaidTools.toc")
local files = {}
local saved = {}
for line in toc:gmatch("[^\r\n]+") do
    local path = line:match("^([%w_/\\%.%-]+%.lua)")
    if path and not path:match("^Libs") then
        files[#files + 1] = (path:gsub("\\", "/"))
    end
    local names = line:match("^## SavedVariables[%w]*:%s*(.+)$")
    if names then
        for name in names:gmatch("[%w_]+") do saved[name] = true end
    end
end
T.truthy(saved.KART_Settings and saved.KART_RCOwed, "the toc lists the saved variables")

local LIBS = {
    "Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
    "Libs/AceComm-3.0/AceComm-3.0.lua",
    "Libs/KAUtil-1.0/KAUtil-1.0.lua",
    "Libs/KAGS-1.0/KAGS-1.0.lua",
    "Libs/KASC-1.0/KASC-1.0.lua",
    "Libs/KAUI-1.0/KAUI-1.0.lua",
}

-- A fresh LibStub per load. KASC refuses a second copy in the suite's own one.
local function NewLibStub()
    local stub = { libs = {}, minors = {}, minor = 2 }
    function stub:NewLibrary(major, minor)
        minor = assert(tonumber(tostring(minor):match("%d+")))
        local oldminor = self.minors[major]
        if oldminor and oldminor >= minor then return nil end
        self.minors[major], self.libs[major] = minor, self.libs[major] or {}
        return self.libs[major]
    end
    function stub:GetLibrary(major, silent)
        if not self.libs[major] and not silent then
            error(("Cannot find a library instance of %q."):format(tostring(major)), 2)
        end
        return self.libs[major]
    end
    setmetatable(stub, { __call = stub.GetLibrary })
    local ldb = stub:NewLibrary("LibDataBroker-1.1", 1)
    function ldb:NewDataObject(name, obj)
        self.objects = self.objects or {}
        self.objects[name] = obj
        return obj
    end
    return stub
end

local before = {
    owner = KARTTEST.frameOwner,
    roster = KARTTEST.SnapshotRoster(),
    timers = KARTTEST.timers,
    activeUnit = KARTTEST.activeUnit,
    nsapi = _G.NSAPI,
    rcLoaded = KARTTEST.rcLoaded,
    rcSent = KARTTEST.rcCouncilSent,
    rc = _G.RCLootCouncil,
    ml = _G.RCLootCouncilML,
}

local function Run(leader, rcLoaded)
    local label = (leader and "raid leader" or "raid member") .. (rcLoaded and ", RC loaded" or ", no RC")
    KARTTEST.timers = {}
    KARTTEST.frameOwner = "nilload:" .. label
    KARTTEST.SetNSAPI(true)
    KARTTEST.SetRaid({
        { name = "Lead", guid = "Player-1-AAAA", nickname = "Lead", leader = leader },
        { name = "Bob",  guid = "Player-1-BBBB", nickname = "Bobby", leader = not leader },
    })
    KARTTEST.activeUnit = "raid1"
    if rcLoaded then
        KARTTEST.InstallRC()
        RCLootCouncil.db.profile.council = { "keep-me" }
    else
        KARTTEST.RemoveRC()
    end

    -- Every saved variable reads nil, whatever earlier files left in _G.
    local env = setmetatable({
        KART = {},
        LibStub = NewLibStub(),
        GetLocale = function() return "enUS" end,
        AddonCompartmentFrame = { RegisterAddon = function() end },
    }, { __index = function(_, k)
        if saved[k] then return nil end
        return _G[k]
    end })

    local ok, err = pcall(function()
        for _, list in ipairs({ LIBS, files }) do
            for _, path in ipairs(list) do
                local chunk = assert(loadstring(Slurp(path), "@" .. path))
                setfenv(chunk, env)
                chunk(ADDON, env.KART)
            end
        end
    end)
    T.eq(ok, true, label .. ": the toc loads with every saved variable nil: " .. tostring(err))
    if not ok then return end
    if rcLoaded then
        T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" },
            label .. ": the file load leaves RC's council alone")
        T.eq(KARTTEST.rcCouncilSent, 0, label .. ": the file load sends no council")
    end

    env.KART_Settings = { rcCouncilMembers = "Bobby" }
    ok, err = pcall(KARTTEST.FireEvent, "ADDON_LOADED", ADDON)
    T.eq(ok, true, label .. ": ADDON_LOADED runs: " .. tostring(err))
    local ran = 0
    env.KART.LCBags.Command = function() ran = ran + 1 end
    env.SlashCmdList.KART("loot")
    T.eq(ran, 1, label .. ": /kart loot reaches the bag window")
    -- The second SyncBound at ADDON_LOADED runs the off branch, and its roster pass
    -- is the push. It runs only because FlagOn went nil -> false.
    if rcLoaded and leader then
        T.deep_eq(RCLootCouncil.db.profile.council, { "Player-1-BBBB" },
            label .. ": ADDON_LOADED pushes the council to RC")
        T.eq(KARTTEST.rcCouncilSent, 1, label .. ": and sends it once")
    elseif rcLoaded then
        T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" },
            label .. ": ADDON_LOADED leaves RC's council alone")
        T.eq(KARTTEST.rcCouncilSent, 0, label .. ": and sends none")
    end
end

Run(true, true)
Run(true, false)
Run(false, true)
Run(false, false)

KARTTEST.frameOwner = before.owner
KARTTEST.RestoreRoster(before.roster)
KARTTEST.timers = before.timers
KARTTEST.activeUnit = before.activeUnit
_G.NSAPI = before.nsapi
KARTTEST.rcLoaded = before.rcLoaded
KARTTEST.rcCouncilSent = before.rcSent
_G.RCLootCouncil = before.rc
_G.RCLootCouncilML = before.ml
