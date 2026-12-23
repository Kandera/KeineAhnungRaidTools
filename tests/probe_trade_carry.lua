-- Probe, not part of the suite: does an untraded award survive the next session?
local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"
local ENC, ITEM = 3204, 249301
local LINK = "|cff0070dd|Hitem:249301::::::::80:250::11:1:1:::::|h[Plate]|h|r"

local sim, bramor, merrit = F.NewRaid({
    "LootCouncilSession.lua", "LootCouncilTrade.lua", "LootCouncilComms.lua", "LootCouncilLoot.lua",
})

local function drain()
    if not KARTTEST.PumpComms then return end
    for _ = 1, 80 do
        KARTTEST.now = (KARTTEST.now or 0) + 0.1
        if KARTTEST.PumpComms(0.1) then return end
    end
end

local function send(ev)
    RaidSim.As(merrit, function()
        local st = merrit.KART.LC.State()
        if ev.kind ~= "CL_OPENED" then
            ev.logNo = (st and st.logNo or 0) + 1
            ev.generation = st and st.generation or 1
            ev.sessionId = st and st.sessionId
        end
        local ok, why = merrit.KART.LC.Broadcast(ev)
        T.eq(ok, true, ev.kind .. " applies (" .. tostring(why) .. ")")
    end)
    drain()
end

local function openOne(id, at, winner)
    send({
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = id, encounter = ENC, killedAt = at,
        drops = { { itemID = ITEM, copy = 1, link = LINK } },
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA }, writer = MERRIT, sheetHash = "1:" .. MERRIT,
    })
    local key = bramor.KART.LCSession.DropKey(ITEM, 1, ENC, at)
    send({ kind = "CL_GIVEN", dropKey = key, winnerGUID = winner, holderGUID = BRAMOR, awardedBy = MERRIT })
    send({ kind = "CL_HELD", dropKey = key, playerGUID = BRAMOR, deadline = GetServerTime() + 4000 })
    return key
end

local function bramorTradeKeys()
    local keys = {}
    RaidSim.As(bramor, function()
        for _, row in ipairs(bramor.KART.LCTrade.Shown().trade) do keys[row.dropKey] = true end
    end)
    return keys
end

for _, client in ipairs(sim.clients) do
    client.env.KART_Settings.kartCouncilActive = true
    RaidSim.As(client, function() client.KART.LC.SyncBound() end)
end
RaidSim.As(bramor, function()
    T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true, "sheet")
end)
drain()

local atA = GetServerTime()
local keyA = openOne("probe-A", atA, SINJA)
T.truthy(bramorTradeKeys()[keyA], "PROBE 1: award A is on the holder's trade list")
send({ kind = "CL_ENDED" })
T.truthy(bramorTradeKeys()[keyA], "PROBE 2: award A stays on the list after CL_ENDED")

KARTTEST.AdvanceTime(600)
local keyB = openOne("probe-B", GetServerTime(), ALRIC)
local after = bramorTradeKeys()
T.truthy(after[keyB], "PROBE 3: award B is on the trade list")
T.truthy(after[keyA], "PROBE 4: untraded award A is still on the list after session B opened")

-- Reload the holder: what is saved and restored?
RaidSim.As(bramor, function()
    KARTTEST.FireEvent("PLAYER_LOGOUT")
    bramor.KART.LC.Reset()
    bramor.KART.LCTrade.Consider()
    KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
end)
local reloaded = bramorTradeKeys()
T.truthy(reloaded[keyB], "PROBE 5: award B is on the list after a reload")
T.truthy(reloaded[keyA], "PROBE 6: award A is on the list after a reload")
