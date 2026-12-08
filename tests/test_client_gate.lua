-- WoW Forever is a second game type in the same release. The gate is a number
-- range, not a TOC line the suite can execute, so this is the check that the
-- range cannot swallow retail or classic.

local function loadChunk(path)
    local f = assert(io.open(path, "r"))
    local src = f:read("*a")
    f:close()
    return assert(loadstring(src, "@" .. path))
end

local function withInterface(iface, fn)
    local old = GetBuildInfo
    GetBuildInfo = function()
        if iface == nil then return "x", "y", "z", nil end
        return "x", "y", "z", iface
    end
    local ok, err = pcall(fn)
    GetBuildInfo = old
    KART_CLIENT_FOREVER = nil
    if not ok then error(err, 0) end
end

local gate = loadChunk("ClientGate.lua")

withInterface(16001, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, true, "interface 16001 is WoW Forever")
    T.eq(KART_CLIENT_FOREVER, true, "libraries can see the Forever flag")
end)

withInterface(16000, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, true, "the Forever band starts at 16000")
end)

withInterface(19999, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, true, "the Forever band ends before 20000")
end)

withInterface(120105, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, nil, "retail 120105 is not Forever")
end)

withInterface(11509, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, nil, "classic era is not Forever")
end)

withInterface(20000, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, nil, "20000 is outside the Forever band")
end)

withInterface(nil, function()
    local kart = {}
    gate("KeineAhnungRaidTools", kart)
    T.eq(kart.IS_FOREVER, nil, "an unreadable interface number stays on the retail path")
end)

-- Council and history must not build when the flag is set, even if the TOC
-- gate is ignored. The retail harness loads these files without the flag.
local function stopsOnForever(path, field)
    local chunk = loadChunk(path)
    local kart = { IS_FOREVER = true }
    chunk("KeineAhnungRaidTools", kart)
    T.eq(kart[field], nil, path .. " does not build on Forever")
end

stopsOnForever("RCCompanion.lua", "RC")
stopsOnForever("RCOwed.lua", "RC")
stopsOnForever("LootHistory.lua", "LH")
stopsOnForever("LootHistoryRC.lua", "LH")
