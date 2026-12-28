-- Stufe 2: two clients, one gap, the award in the history view. No ticker.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"
local ENC = 2812
local KILL = 1700000000
local ITEM = 212394
local ITEM_TEXT = "item:212394"
local REASON = "bis"
local GAP_TOKEN = "CL_WRITER:3:"

-- Loaded inside each client's boot. After New returns, LibStub only still holds the last
-- client's libraries, and a second RegisterMessage on that one is a duplicate handler.
local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootHistoryRC.lua",
})
local corvin = sim.byName.Corvin
local sinja = sim.byName.Sinja

local KEY = bramor.KART.LCSession.DropKey(ITEM, 1, ENC, KILL)
local KEY2 = bramor.KART.LCSession.DropKey(ITEM, 2, ENC, KILL)

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
        end)
    end
end

local function reset()
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
    end
end

local function sheet(distributor)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = distributor })
    end
end

-- The harness starts each client with a full send burst and does not refill it as the
-- clock stays still. Later cases restore it so a send is not sitting in the throttle queue.
local function refill()
    for _, c in ipairs(sim.clients) do
        if c.CTL then c.CTL.avail = c.CTL.BURST end
    end
end

-- The stand-in codec does not deflate. A reply to several clients can exceed
-- ChatThrottleLib's burst, and the tail waits for the next clock slice. These cases
-- assert the log, not the rate limit, and the ask pause must stay where it is.
-- Grant a fresh burst and despool in place. KARTTEST.now does not move.
local function drain()
    for _ = 1, 8 do
        local busy = false
        for _, c in ipairs(sim.clients) do
            local ctl = c.CTL
            if ctl and ctl.Frame and ctl.Frame:IsShown() then
                busy = true
                ctl.avail = ctl.BURST
                ctl.OnUpdateDelay = 0
                RaidSim.As(c, ctl.OnUpdate, ctl.Frame, 0.08)
            end
        end
        if KARTTEST.FlushEcho then KARTTEST.FlushEcho() end
        if not busy then return end
    end
end

local function broadcast(client, ev)
    local ok, why
    refill()
    RaidSim.As(client, function()
        ok, why = client.KART.LC.Broadcast(ev)
    end)
    drain()
    return ok, why
end

local function inject(client, ev, author, channel, target)
    local text = client.KART.LC.Encode(ev.kind, ev, author, nil)
    refill()
    RaidSim.As(client, function()
        client.AceComm:SendCommMessage("KARTCL", text, channel or "RAID", target, "NORMAL", function() end)
    end)
    drain()
end

local function whisperText(client, text, target)
    refill()
    RaidSim.As(client, function()
        client.AceComm:SendCommMessage("KARTCL", text, "WHISPER", target, "NORMAL", function() end)
    end)
    drain()
end

local function opened(sessionId, writer, copy)
    return {
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = sessionId,
        encounter = ENC,
        killedAt = KILL,
        drops = { { itemID = ITEM, copy = copy or 1 } },
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        sheetHash = "sheet-a",
        writer = writer,
    }
end

local function decoded()
    local decode = bramor.KART.LC.Decode
    local out = {}
    for _, entry in ipairs(RaidSim.Messages(sim)) do
        local env = decode(entry.msg)
        if env then
            out[#out + 1] = {
                env = env,
                from = entry.from,
                channel = entry.channel,
                target = entry.target,
                prefix = entry.prefix,
            }
        end
    end
    return out
end

local function ofKind(kind)
    local out = {}
    for _, row in ipairs(decoded()) do
        if row.env.kind == kind then out[#out + 1] = row end
    end
    return out
end

local function logHas(token)
    for _, row in ipairs(decoded()) do
        if row.env.kind == token or row.prefix == token then return true end
    end
    for _, entry in ipairs(sim.log) do
        if entry.prefix == token then return true end
    end
    return false
end

local function rejoin(client)
    sim.byName[client.name] = client
    sim.clients[#sim.clients + 1] = client
    local members = {}
    for i, c in ipairs(sim.clients) do
        c.unit = "raid" .. i
        members[i] = c.member
    end
    KARTTEST.SetRaid(members)
end

local function whisperCount(fromName)
    local n = 0
    for _, entry in ipairs(sim.log) do
        if entry.channel == "WHISPER" and entry.from == fromName and entry.prefix == "KARTCL" then
            local lead = entry.msg:sub(1, 1)
            if lead ~= "\002" and lead ~= "\003" then n = n + 1 end
        end
    end
    return n
end

local function historyRow(client)
    local rows = client.KART.LH.VisibleRows()
    for i = 1, #rows do
        if rows[i].id == KEY then return rows[i] end
    end
    return nil
end

local function historyId(client, id)
    local rows = client.KART.LH.VisibleRows()
    for i = 1, #rows do
        if rows[i].id == id then return rows[i] end
    end
    return nil
end

local function assertHistory(client, label, stamp)
    local row = historyRow(client)
    T.truthy(row, label .. " has the award row")
    T.eq(row.id, KEY, label .. " drop key")
    T.eq(row.item, ITEM_TEXT, label .. " item")
    T.eq(row.winner, "Corvin", label .. " winner")
    T.eq(row.reason, REASON, label .. " reason")
    T.eq(row.epoch, client.env.KART_LootHistoryEpoch, label .. " epoch")
    T.eq(row.time, stamp, label .. " time")
end

-- ===== Envelope -----------------------------------------------------------------------

do
    local text = bramor.KART.LC.Encode("CL_GAP", { logNo = 2, sessionId = "sess-gap" }, ALRIC, MERRIT)
    local env = bramor.KART.LC.Decode(text)
    T.eq(env.proto, 1, "the envelope proto is 1")
    T.eq(env.kind, "CL_GAP", "the envelope kind is the gap question")
    T.eq(env.dest, MERRIT, "the envelope dest is the writer")
    T.eq(env.scope, "council", "the envelope scope is the council")
    T.eq(env.sender, ALRIC, "the envelope sender is the asker")
    T.eq(env.body.logNo, 2, "the gap body carries the log number the asker has")
    T.eq(env.body.sessionId, "sess-gap", "the gap body names the session")
    local openText = bramor.KART.LC.Encode("CL_OPENED", opened("sess-round", MERRIT, 1), MERRIT, nil)
    local openEnv = bramor.KART.LC.Decode(openText)
    T.eq(openEnv.body.drops[1].itemID, ITEM, "a nested drop survives the envelope")
    T.eq(openEnv.body.drops[1].copy, 1, "a nested copy survives the envelope")
    T.eq(openEnv.body.raid[5], SINJA, "the raid list survives the envelope")
    T.eq(#openEnv.body.raid, 5, "the raid list keeps its length")
    T.is_nil(openEnv.dest, "an ordered event has no whisper dest")
    T.is_nil(bramor.KART.LC.Decode("KARTCL:" .. text), "the acecomm prefix is not part of the payload")
    local bad = {
        "CL_GIVEN:2:M1:0T",
        "CL_GIVEN:2:M5:",
        "CL_GIVEN:2:M1:N3:abcT",
        "KARTCL:CL_GIVEN:2:M1:0T",
        "!!!!",
    }
    for i = 1, #bad do
        local ok, err = pcall(bramor.KART.LC.Decode, bad[i])
        T.eq(ok, true, "broken text does not throw")
        T.is_nil(err, "broken text does not decode")
    end
    local stringProto = {
        proto = "1", kind = "CL_GIVEN", scope = "council",
        body = { kind = "CL_GIVEN", logNo = 2 },
    }
    local stringText = C_EncodingUtil.EncodeBase64(
        C_EncodingUtil.CompressString(
            C_EncodingUtil.SerializeCBOR(stringProto),
            Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize),
        Enum.Base64Variant.StandardUrlSafe)
    T.is_nil(bramor.KART.LC.Decode(stringText), "a string proto does not decode")

    -- Depth and width are the council walk, not the stand-in. The envelope is
    -- depth 1, so a body of eight tables sits at depth 9.
    local function chain(n)
        local node = { ok = true }
        for _ = 2, n do node = { inner = node } end
        return node
    end
    local function wide(n)
        local map = {}
        for i = 1, n do map["k" .. i] = i end
        return map
    end
    local function encoded(body)
        return bramor.KART.LC.Encode("CL_HELD", body, MERRIT, nil)
    end
    local function leaf(envelope)
        local node = envelope and envelope.body
        while type(node) == "table" and type(node.inner) == "table" do node = node.inner end
        return node
    end
    local deep = encoded(chain(8))
    flag(false)
    local offOk, offEnv = pcall(bramor.KART.LC.Decode, deep)
    T.eq(offOk, true, "a deep body does not throw while the switch is off")
    T.eq(type(offEnv), "table", "the depth bound waits until the switch is on")
    flag(true)
    local deepOk, deepEnv = pcall(bramor.KART.LC.Decode, deep)
    T.eq(deepOk, true, "a body at depth 9 does not throw")
    T.is_nil(deepEnv, "a body at depth 9 is dropped")
    local fitOk, fitEnv = pcall(bramor.KART.LC.Decode, encoded(chain(7)))
    T.eq(fitOk, true, "a body at depth 8 does not throw")
    T.eq(type(fitEnv), "table", "a body at depth 8 is kept")
    T.eq(leaf(fitEnv).ok, true, "the depth 8 leaf survives")
    local wideOk, wideEnv = pcall(bramor.KART.LC.Decode, encoded(wide(257)))
    T.eq(wideOk, true, "a body of 257 entries does not throw")
    T.is_nil(wideEnv, "a body of 257 entries is dropped")
    local kept = bramor.KART.LC.Decode(encoded(wide(256)))
    T.eq(type(kept), "table", "a body of 256 entries is kept")
    T.eq(kept and kept.body.k256, 256, "the 256th entry survives")
    flag(false)
end

-- ===== Switch: off is RC, on is the council ------------------------------------------

flag(false)
RaidSim.ClearLog(sim)
local offOk, offWhy = broadcast(merrit, opened("sess-off", MERRIT, 1))
T.eq(offOk, false, "the council does not send while the switch is off")
T.eq(offWhy, "off", "a broadcast while off reports off")
T.eq(#decoded(), 0, "off sends no council envelope")
T.eq(bramor.KART.RC.IsActive(), true, "off leaves the RC companion active")
T.is_nil(bramor.KART.LC.State("sess-off"), "off does not open a session")

flag(true)
reset()
T.eq(bramor.KART.RC.IsActive(), false, "on turns the RC companion off")
T.is_nil(bramor.KART.RC.PushCouncilToRC(), "on makes the RC council push return")
local timersBefore = #KARTTEST.timers
RaidSim.As(bramor, function()
    bramor.KART.LH.OnAwardSuccess(1, "Corvin", "award", ITEM_TEXT, REASON)
    bramor.KART.LH.AcceptAdd("1\002item:1", {})
end)
T.eq(#bramor.KART.LH.VisibleRows(), 0, "on writes nothing through the RC history path")
T.eq(#KARTTEST.timers, timersBefore, "on does not schedule an RC history flush")

-- ===== Sheet: empty field is the raid lead -------------------------------------------

sheet(nil)
reset()
RaidSim.ClearLog(sim)
local emptyOk = broadcast(bramor, opened("sess-empty", BRAMOR, 1))
T.eq(emptyOk, true, "an empty distributor field lets the raid lead open")
local emptyState = bramor.KART.LC.State("sess-empty")
T.eq(emptyState.writer, BRAMOR, "the empty field makes the raid lead the writer")
T.eq(emptyState.logNo, 1, "the empty-field open is log number 1")
T.eq(emptyState.sessionId, "sess-empty", "the empty-field session id is the one opened")
inject(merrit, opened("sess-notlead", MERRIT, 1), MERRIT)
T.is_nil(bramor.KART.LC.State("sess-notlead"), "a non-lead open is dropped when the field is empty")
T.is_nil(merrit.KART.LC.State("sess-notlead"), "the sender echo does not open that session either")
T.eq(bramor.KART.LC.State("sess-empty").writer, BRAMOR, "the rejected open leaves the lead session")

-- ===== Sheet: a different writer is dropped before the log ---------------------------

sheet(MERRIT)
reset()
RaidSim.ClearLog(sim)
local wrongOk, wrongWhy = broadcast(bramor, opened("sess-wrong", BRAMOR, 1))
T.eq(wrongOk, false, "the raid lead does not open while a distributor is named")
T.eq(wrongWhy, "sheet", "the sheet rejects that open")
T.is_nil(bramor.KART.LC.State("sess-wrong"), "the rejected open allocates no session")
T.is_nil(merrit.KART.LC.State("sess-wrong"), "peers allocate no session for it")
T.eq(#decoded(), 0, "a sheet rejection is not sent")
inject(bramor, opened("sess-wire", MERRIT, 1), MERRIT)
T.is_nil(merrit.KART.LC.State("sess-wire"), "a wired open from another sender is dropped")
T.is_nil(alric.KART.LC.State("sess-wire"), "the other client drops it too")
T.is_nil(sinja.KART.LC.State("sess-wire"), "the third client drops it too")
T.is_nil(bramor.KART.LC.State("sess-wire"), "the sender's ApplyOrdered keeps no rejected open")

local echoOk = broadcast(merrit, opened("sess-echo", MERRIT, 1))
T.eq(echoOk, true, "the writer opens before a wired award")
inject(merrit, {
    kind = "CL_GIVEN",
    logNo = 2,
    generation = 1,
    sessionId = "sess-echo",
    dropKey = KEY,
    winnerGUID = CORVIN,
    holderGUID = BRAMOR,
    reason = REASON,
    item = ITEM_TEXT,
    awardedBy = MERRIT,
    awardedAt = 1700001000,
}, CORVIN)
T.eq(merrit.KART.LC.State("sess-echo").logNo, 2, "the sender applies the wired award")
T.eq(alric.KART.LC.State("sess-echo").logNo, 2, "peers apply the wired award")
T.eq(merrit.KART.LCSession.Award(merrit.KART.LC.State("sess-echo"), KEY).winnerGUID, CORVIN,
    "the wired award names Corvin")

-- ===== Gap, award, handoff replay ----------------------------------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)

local openOk = broadcast(merrit, opened("sess-gap", MERRIT, 1))
T.eq(openOk, true, "the named distributor opens the session")
T.eq(alric.KART.LC.State("sess-gap").logNo, 1, "the other client applies the open")
T.eq(alric.KART.LC.State("sess-gap").writer, MERRIT, "the other client has the named writer")

local give = {
    kind = "CL_GIVEN",
    logNo = 2,
    generation = 1,
    sessionId = "sess-gap",
    dropKey = KEY,
    winnerGUID = CORVIN,
    holderGUID = BRAMOR,
    reason = REASON,
    item = ITEM_TEXT,
    awardedBy = MERRIT,
}
local giveOk = broadcast(merrit, give)
T.eq(giveOk, true, "the distributor awards")
local award = merrit.KART.LCSession.Award(merrit.KART.LC.State("sess-gap"), KEY)
T.eq(award.winnerGUID, CORVIN, "the award winner is Corvin")
T.eq(award.reason, REASON, "the award reason is bis")
T.eq(award.holderGUID, BRAMOR, "the award holder is the raid lead")
T.is_nil(merrit.KART.LC.State("sess-gap").awards, "the award is the log, not a stored field")
assertHistory(merrit, "writer", give.awardedAt)
assertHistory(bramor, "holder", give.awardedAt)
assertHistory(alric, "raider", give.awardedAt)
T.eq(bramor.KART.LH.VisibleRows()[1].time, alric.KART.LH.VisibleRows()[1].time,
    "the award time is the same on both clients")

RaidSim.DeafTo(sim, "Alric", GAP_TOKEN)
local handOk = broadcast(merrit, {
    kind = "CL_WRITER",
    logNo = 3,
    generation = 2,
    sessionId = "sess-gap",
    writer = SINJA,
})
T.eq(handOk, true, "the distributor hands the pen on")
T.eq(sinja.KART.LC.State("sess-gap").writer, SINJA, "the new writer has the pen")
T.eq(sinja.KART.LC.State("sess-gap").generation, 2, "the handoff bumps the generation")
T.eq(alric.KART.LC.State("sess-gap").logNo, 2, "the deaf client missed the handoff")
T.eq(alric.KART.LC.State("sess-gap").writer, MERRIT, "the deaf client still has the old writer")
RaidSim.DeafTo(sim, "Alric", GAP_TOKEN, false)

local heldOk = broadcast(sinja, {
    kind = "CL_HELD",
    logNo = 4,
    generation = 2,
    sessionId = "sess-gap",
    dropKey = KEY,
    playerGUID = BRAMOR,
})
T.eq(heldOk, true, "the new writer records who holds the item")

local gaps = ofKind("CL_GAP")
T.eq(#gaps, 1, "one gap question")
T.eq(gaps[1].env.kind, "CL_GAP", "the question decodes as CL_GAP")
T.eq(gaps[1].env.dest, MERRIT, "the question is addressed to the writer the asker still has")
T.eq(gaps[1].env.body.logNo, 2, "the question names the log number the asker has")
T.eq(gaps[1].env.body.sessionId, "sess-gap", "the question names the session")
T.eq(gaps[1].from, "Alric", "the deaf client asks")
T.eq(gaps[1].channel, "WHISPER", "the question is a whisper")
T.eq(gaps[1].target, "Merrit", "the whisper target is the writer")
T.eq(gaps[1].prefix, "KARTCL", "the question is on the session prefix")
T.eq(gaps[1].target ~= "Bramor", true, "the holder is not asked")
T.eq(gaps[1].target ~= "Corvin", true, "a third council member is not asked")

local replies = {}
for _, row in ipairs(decoded()) do
    if row.channel == "WHISPER" and row.from == "Merrit" then
        replies[#replies + 1] = row
    end
end
T.eq(#replies, 2, "the writer whispers the two missing events")
T.eq(replies[1].env.kind, "CL_WRITER", "the first missing event is the handoff")
T.eq(replies[1].env.sender, MERRIT, "the handoff is replayed as the old writer")
T.eq(replies[1].target, "Alric-TarrenMill", "the reply goes to the asker")
T.eq(replies[2].env.kind, "CL_HELD", "the second missing event is the hold")
T.eq(replies[2].env.sender, SINJA, "the hold is replayed as the new writer")
T.eq(#ofKind("CL_PAST"), 0, "the reply is not a past packet")
T.eq(logHas("KARTCLB"), false, "the reply is not on the bulk token")
T.eq(logHas("CL_PAST"), false, "the wire has no past packet")

local caught = alric.KART.LC.State("sess-gap")
T.eq(caught.logNo, 4, "the asker reaches log number 4")
T.eq(caught.writer, SINJA, "the asker ends on the new writer")
T.eq(caught.generation, 2, "the asker ends on generation 2")
T.eq(#caught.log, 4, "the asker has the four ordered events")
local caughtAward = alric.KART.LCSession.Award(caught, KEY)
T.eq(caughtAward.winnerGUID, CORVIN, "the asker's winner matches")
T.eq(caughtAward.reason, REASON, "the asker's reason matches")
T.eq(caughtAward.holderGUID, BRAMOR, "the asker's holder matches")
T.eq(alric.KART.LCSession.Held(caught, KEY).playerGUID, BRAMOR, "the asker sees who holds the item")
T.eq(merrit.KART.LC.State("sess-gap").logNo, 4, "the old writer also has log number 4")
T.eq(merrit.KART.LC.State("sess-gap").writer, SINJA, "the old writer's state names the new writer")
assertHistory(alric, "asker", give.awardedAt)

local beforeAgain = {
    logNo = caught.logNo,
    writer = caught.writer,
    generation = caught.generation,
    logLen = #caught.log,
    winner = caughtAward.winnerGUID,
    held = alric.KART.LCSession.Held(caught, KEY).playerGUID,
}
broadcast(sinja, {
    kind = "CL_HELD",
    logNo = 4,
    generation = 2,
    sessionId = "sess-gap",
    dropKey = KEY,
    playerGUID = BRAMOR,
})
T.eq(alric.KART.LC.State("sess-gap").logNo, beforeAgain.logNo, "a second delivery leaves the log number")
T.eq(alric.KART.LC.State("sess-gap").writer, beforeAgain.writer, "a second delivery leaves the writer")
T.eq(alric.KART.LC.State("sess-gap").generation, beforeAgain.generation, "a second delivery leaves the generation")
T.eq(#alric.KART.LC.State("sess-gap").log, beforeAgain.logLen, "a second delivery does not append")
T.eq(alric.KART.LCSession.Award(alric.KART.LC.State("sess-gap"), KEY).winnerGUID, beforeAgain.winner,
    "a second delivery leaves the winner")
T.eq(alric.KART.LCSession.Held(alric.KART.LC.State("sess-gap"), KEY).playerGUID, beforeAgain.held,
    "a second delivery leaves the holder record")
T.eq(#ofKind("CL_GAP"), 1, "a second delivery does not ask again")

local gapCount = #ofKind("CL_GAP")
RaidSim.As(alric, function()
    alric.KART.LC.OnLogin()
    alric.KART.LC.Load()
    alric.KASC:Send("KA_HELLO:KART=4.7.0", nil, nil, { prio = "BULK" })
end)
RaidSim.As(bramor, function()
    bramor.KART.LC.OnLogin()
    bramor.KART.LC.Load()
end)
T.eq(#ofKind("CL_GAP"), gapCount, "login, load and HELLO do not ask")
T.eq(logHas("CL_GEAR"), false, "HELLO does not carry the sheet")
T.eq(alric.KART.LC.State("sess-gap").logNo, 4, "login leaves the log number")

-- ===== No takeover. The next session is a new blank log. -----------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
local liveOk = broadcast(merrit, opened("sess-live", MERRIT, 1))
T.eq(liveOk, true, "the distributor opens the live session")
local live = bramor.KART.LC.State("sess-live")
T.eq(live.writer, MERRIT, "the live writer is the distributor")
T.eq(live.generation, 1, "the live generation is 1")
T.eq(live.logNo, 1, "the live log number is 1")
RaidSim.ClearLog(sim)
RaidSim.Leave(sim, "Merrit")
local restOk = broadcast(bramor, opened("sess-rest", BRAMOR, 2))
T.eq(restOk, true, "the raid lead opens the next session after the distributor leaves")
T.eq(#ofKind("CL_GAP"), 0, "leaving mid-session does not ask")
T.eq(#ofKind("CL_WRITER"), 0, "leaving mid-session does not hand the pen on")
T.eq(logHas("CL_WRITER"), false, "the wire has no handoff for the leave")
T.eq(logHas("CL_GAP"), false, "the wire has no gap question for the leave")
local rest = bramor.KART.LC.State("sess-rest")
T.eq(rest.sessionId, "sess-rest", "the new session id is the one the lead opened")
T.eq(rest.writer, BRAMOR, "the new session is written by the raid lead")
T.eq(rest.logNo, 1, "the new session starts at log number 1")
T.eq(rest.generation, 1, "the new session starts at generation 1")
T.truthy(rest.drops[KEY2], "the new session carries the remaining copy")
T.truthy(rest ~= live, "the new session is a new state")
T.eq(live.sessionId, "sess-live", "the live session id stays")
T.eq(live.writer, MERRIT, "the live writer stays the distributor who left")
T.eq(live.generation, 1, "the live generation is not bumped")
T.eq(live.logNo, 1, "the live log number stays")
T.is_nil(live.drops[KEY2], "the live session does not gain the remaining copy")
inject(bramor, opened("sess-no", SINJA, 2), BRAMOR)
T.is_nil(bramor.KART.LC.State("sess-no"), "a different writer cannot open once the named distributor has left")
T.is_nil(alric.KART.LC.State("sess-no"), "peers drop that open too")
T.eq(bramor.KART.LC.State("sess-live").writer, MERRIT, "the dropped open does not retake the live session")
T.eq(bramor.KART.LC.State("sess-rest").writer, BRAMOR, "the dropped open does not retake the new session")

-- corvin is in the raid so the third-member name stays a real client.
T.eq(corvin.KART.LC.State("sess-rest").writer, BRAMOR, "a third client follows the new session")
T.eq(corvin.KART.LC.State("sess-live").writer, MERRIT, "a third client keeps the old session")

-- ===== Broken text on the wire, and a client with the switch off ----------------------

rejoin(merrit)

local function rawSend(client, prefix, text, channel, target)
    return pcall(function()
        refill()
        RaidSim.As(client, function()
            client.AceComm:SendCommMessage(prefix, text, channel or "RAID", target, "NORMAL", function() end)
        end)
    end)
end

flag(true)
reset()
sheet(MERRIT)
local junkOk = rawSend(merrit, "KARTCL", "CL_GIVEN:2:M1:0T")
T.eq(junkOk, true, "broken text on KARTCL does not throw")
flag(false)
local offJunkOk = rawSend(merrit, "KARTCL", "CL_GIVEN:2:M1:0T")
T.eq(offJunkOk, true, "broken text does not throw while the switch is off")
local bulkOk = rawSend(merrit, "KARTCLB", "CL_GIVEN:2:M1:0T")
T.eq(bulkOk, true, "broken text on KARTCLB does not throw")
flag(true)
T.is_nil(alric.KART.LC.State("sess-junk"), "broken text opens nothing")

alric.env.KART_Settings.kartCouncilActive = false
RaidSim.ClearLog(sim)
local offOpen = broadcast(merrit, opened("sess-oneoff", MERRIT, 1))
T.eq(offOpen, true, "an on writer still opens")
T.is_nil(alric.KART.LC.State("sess-oneoff"), "an off client does not apply the open")
local rowsBefore = #alric.env.KART_LootHistory
broadcast(merrit, {
    kind = "CL_GIVEN",
    logNo = 2,
    generation = 1,
    sessionId = "sess-oneoff",
    dropKey = KEY2,
    winnerGUID = CORVIN,
    holderGUID = BRAMOR,
    reason = REASON,
    item = ITEM_TEXT,
    awardedBy = MERRIT,
})
T.eq(#alric.env.KART_LootHistory, rowsBefore, "an off client writes no history")
local fromAlric = 0
for _, entry in ipairs(sim.log) do
    if entry.from == "Alric" then fromAlric = fromAlric + 1 end
end
T.eq(fromAlric, 0, "an off client sends nothing")
local gapText = merrit.KART.LC.Encode("CL_GAP", { logNo = 0, sessionId = "sess-oneoff" }, MERRIT, ALRIC)
RaidSim.ClearLog(sim)
whisperText(merrit, gapText, "Alric")
T.eq(whisperCount("Alric"), 0, "an off client does not answer a gap question")
T.eq(bramor.KART.LC.State("sess-oneoff").logNo, 2, "an on client still has the award")
alric.env.KART_Settings.kartCouncilActive = true

-- ===== Routing: session id, rejected open, late duplicate -----------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("A", MERRIT, 1)), true, "session A opens")
T.eq(broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "A",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
}), true, "session A awards")
T.eq(broadcast(merrit, { kind = "CL_ENDED", logNo = 3, generation = 1, sessionId = "A" }), true, "session A ends")
T.eq(broadcast(merrit, opened("B", MERRIT, 2)), true, "session B opens")
local lateA = {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "A",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
}
inject(merrit, lateA, MERRIT, "WHISPER", "Alric")
local bState = alric.KART.LC.State("B")
T.is_nil(bState.log[2], "a late event for A does not land in B")
T.is_nil(alric.KART.LCSession.Award(bState, KEY), "B has no award for A's item")
T.eq(alric.KART.LC.State().sessionId, "B", "the current session stays B")
T.eq(broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "B",
    dropKey = KEY2, winnerGUID = SINJA, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
}), true, "session B awards its own copy")
T.eq(alric.KART.LC.State("B").log[2].dropKey, KEY2, "B's second event is B's item")
T.eq(alric.KART.LCSession.Award(alric.KART.LC.State("B"), KEY2).winnerGUID, SINJA, "B's winner is Sinja")
T.is_nil(alric.KART.LCSession.Award(alric.KART.LC.State("B"), KEY), "B still has no award for A's item")

local badOpen = opened("C", MERRIT, 1)
badOpen.encounter = nil
local badOk, badWhy = broadcast(merrit, badOpen)
T.eq(badOk, false, "an open without an encounter is rejected")
T.eq(badWhy, "bad", "the rejection is bad")
T.is_nil(merrit.KART.LC.State("C"), "the rejected open allocates nothing")
T.is_nil(alric.KART.LC.State("C"), "peers allocate nothing for it")
T.eq(merrit.KART.LC.State().sessionId, "B", "the writer's current session stays B")
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "B", dropKey = KEY2, playerGUID = BRAMOR,
}), true, "B's next event still applies")
T.eq(alric.KART.LC.State("B").logNo, 3, "the other client stays on B")

RaidSim.ClearLog(sim)
inject(merrit, opened("A", MERRIT, 1), MERRIT, "WHISPER", "Alric")
T.eq(alric.KART.LC.State().sessionId, "B", "a late duplicate open does not switch back")
T.eq(merrit.KART.LC.State().sessionId, "B", "the writer's current session does not switch back")
T.eq(#ofKind("CL_GAP"), 0, "a duplicate open does not ask")
T.eq(broadcast(merrit, { kind = "CL_ENDED", logNo = 4, generation = 1, sessionId = "B" }), true, "B closes")
T.eq(alric.KART.LC.State("B").closed, true, "the other client closes B")
T.eq(alric.KART.LC.State("B").logNo, 4, "the other client ends on B's log number")

inject(corvin, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "no-such",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT,
}, MERRIT)
T.is_nil(alric.KART.LC.State("no-such"), "an unknown session without an open is dropped")
T.eq(alric.KART.LC.State().sessionId, "B", "the unknown session does not become current")

-- ===== Forged sender, then the writer's own event ------------------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("forge", MERRIT, 1)), true, "the forge session opens")
local histBefore = #alric.env.KART_LootHistory
inject(corvin, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "forge",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
    item = ITEM_TEXT, awardedBy = MERRIT, awardedAt = 1700001000,
}, MERRIT)
for _, client in ipairs(sim.clients) do
    local st = client.KART.LC.State("forge")
    T.eq(st.logNo, 1, client.name .. " ignores the forged award")
    T.is_nil(client.KART.LCSession.Award(st, KEY), client.name .. " has no forged winner")
end
T.eq(#alric.env.KART_LootHistory, histBefore, "the forged award writes no history")
T.eq(broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "forge",
    dropKey = KEY, winnerGUID = SINJA, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
}), true, "the writer's own award applies")
T.eq(alric.KART.LCSession.Award(alric.KART.LC.State("forge"), KEY).winnerGUID, SINJA,
    "the applied winner is the writer's")

inject(corvin, opened("X", MERRIT, 2), CORVIN)
T.is_nil(merrit.KART.LC.State("X"), "an open from the wrong sender allocates nothing")
T.is_nil(alric.KART.LC.State("X"), "peers allocate nothing for that open")
T.eq(alric.KART.LC.State().sessionId, "forge", "the current session stays the live one")
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "forge", dropKey = KEY, playerGUID = BRAMOR,
}), true, "the live session continues")
T.eq(alric.KART.LC.State("forge").logNo, 3, "the other client continues the live session")
T.eq(#ofKind("CL_GAP"), 0, "the rejected open does not ask")

-- ===== Gap ask interval, and no lock when the ask was not sent ------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("pause", MERRIT, 1)), true, "the pause session opens")
RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:")
T.eq(broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "pause",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
}), true, "the award is sent")
RaidSim.As(alric, function() alric.KASC:OnRestrictionChanged(1, 2) end)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "pause", dropKey = KEY, playerGUID = BRAMOR,
}), true, "the next event is a gap while restricted")
T.eq(#ofKind("CL_GAP"), 0, "a restricted client does not ask")
T.eq(alric.KART.LC.State("pause").logNo, 1, "the restricted client stays behind")
RaidSim.As(alric, function() alric.KASC:OnRestrictionChanged(1, 0) end)
RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:", false)
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 4, generation = 1, sessionId = "pause", dropKey = KEY, playerGUID = BRAMOR,
}), true, "the same hole asks once the restriction lifts")
T.eq(#ofKind("CL_GAP"), 1, "the lifted client asks")
T.eq(alric.KART.LC.State("pause").logNo, 4, "the reply catches the client up")
for n = 5, 6 do
    broadcast(merrit, {
        kind = "CL_HELD", logNo = n, generation = 1, sessionId = "pause", dropKey = KEY, playerGUID = BRAMOR,
    })
end
T.eq(broadcast(merrit, { kind = "CL_ENDED", logNo = 7, generation = 1, sessionId = "pause" }), true, "the session closes")
T.eq(alric.KART.LC.State("pause").logNo, merrit.KART.LC.State("pause").logNo, "the asker reaches the writer")
T.eq(alric.KART.LC.State("pause").closed, true, "the asker closes")

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("again", MERRIT, 1)), true, "the re-ask session opens")
RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:")
broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "again",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
})
broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "again", dropKey = KEY, playerGUID = BRAMOR,
})
T.eq(#ofKind("CL_GAP"), 1, "the first hole asks once")
T.eq(alric.KART.LC.State("again").logNo, 1, "the dropped reply leaves the client behind")
RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:", false)
local askedOnce = #ofKind("CL_GAP")
broadcast(merrit, {
    kind = "CL_HELD", logNo = 4, generation = 1, sessionId = "again", dropKey = KEY, playerGUID = BRAMOR,
})
T.eq(#ofKind("CL_GAP"), askedOnce, "a later hole inside the pause does not ask again")
KARTTEST.AdvanceTime(5)
broadcast(merrit, {
    kind = "CL_HELD", logNo = 5, generation = 1, sessionId = "again", dropKey = KEY, playerGUID = BRAMOR,
})
T.eq(#ofKind("CL_GAP"), askedOnce + 1, "the next hole after the pause asks again")
T.eq(alric.KART.LC.State("again").logNo, 5, "the second reply catches the client up")
broadcast(merrit, {
    kind = "CL_HELD", logNo = 6, generation = 1, sessionId = "again", dropKey = KEY, playerGUID = BRAMOR,
})
T.eq(broadcast(merrit, { kind = "CL_ENDED", logNo = 7, generation = 1, sessionId = "again" }), true, "the re-ask session closes")
T.eq(alric.KART.LC.State("again").logNo, 7, "the asker ends on the writer's log number")
T.eq(alric.KART.LC.State("again").closed, true, "the asker ends closed")
T.eq(merrit.KART.LC.State("again").logNo, 7, "the writer ends on log number 7")

-- ===== One reply per asker per pause --------------------------------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
broadcast(merrit, opened("storm", MERRIT, 1))
for _, name in ipairs({ "Bramor", "Corvin", "Alric", "Sinja" }) do
    RaidSim.DeafTo(sim, name, "CL_GIVEN:2:")
end
broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "storm",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
})
for _, name in ipairs({ "Bramor", "Corvin", "Alric", "Sinja" }) do
    RaidSim.DeafTo(sim, name, "CL_GIVEN:2:", false)
end
RaidSim.ClearLog(sim)
broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "storm", dropKey = KEY, playerGUID = BRAMOR,
})
T.eq(#ofKind("CL_GAP"), 4, "each client behind asks once")
for _, client in ipairs(sim.clients) do
    T.eq(client.KART.LC.State("storm").logNo, 3, client.name .. " reaches log number 3")
end
local replyWhispers = whisperCount("Merrit")
local ask = corvin.KART.LC.Encode("CL_GAP", { logNo = 1, sessionId = "storm" }, CORVIN, MERRIT)
for _ = 1, 10 do whisperText(corvin, ask, "Merrit") end
T.eq(whisperCount("Merrit"), replyWhispers, "ten repeats inside the pause draw no second reply")
KARTTEST.AdvanceTime(5)
whisperText(corvin, ask, "Merrit")
T.eq(whisperCount("Merrit"), replyWhispers + 2, "one ask after the pause is answered once")

-- ===== History epoch and a time that survives trim ------------------------------------

for _, client in ipairs(sim.clients) do
    client.env.KART_LootHistoryEpoch = 2
end
reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
broadcast(merrit, opened("epoch", MERRIT, 1))
local epochGive = {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "epoch",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
}
broadcast(merrit, epochGive)
local epochRow = historyRow(alric)
T.truthy(epochRow, "epoch 2 still shows the council row")
T.eq(epochRow.epoch, 2, "the row takes the store epoch")
T.eq(epochRow.time, epochGive.awardedAt, "the row time is the writer's server time")
T.eq(historyRow(merrit).time, historyRow(bramor).time, "that time matches on the writer and the holder")
local store = alric.env.KART_LootHistory
for i = 1, 5000 do
    store[#store + 1] = { id = "rc" .. i, epoch = 1, time = 1600000000 + i, item = "x", winner = "y", reason = "" }
end
RaidSim.As(alric, function()
    alric.KART.LH.Put({ id = "trim-trigger", epoch = 1, time = 1600000000, item = "x", winner = "y", reason = "" })
end)
T.eq(#store, 5000, "trim keeps the store at its cap")
local survived = false
for i = 1, #store do
    if store[i].id == KEY then survived = true end
end
T.eq(survived, true, "the council row survives trim")
for _, client in ipairs(sim.clients) do
    client.env.KART_LootHistoryEpoch = 1
end

-- ===== The writer on another realm ----------------------------------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
local savedMember = merrit.member.realm
local savedClient = merrit.realm
merrit.member.realm = "Draenor"
merrit.realm = "Draenor"
T.eq(broadcast(merrit, opened("realm", MERRIT, 1)), true, "the cross-realm writer opens")
RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:")
broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "realm",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON, item = ITEM_TEXT, awardedBy = MERRIT,
})
RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:", false)
RaidSim.ClearLog(sim)
broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "realm", dropKey = KEY, playerGUID = BRAMOR,
})
local realmGaps = ofKind("CL_GAP")
T.eq(#realmGaps, 1, "the cross-realm hole asks once")
T.eq(realmGaps[1].target, "Merrit-Draenor", "the whisper uses the writer's realm")
T.eq(alric.KART.LC.State("realm").logNo, 3, "the reply from the other realm arrives")
merrit.member.realm = savedMember
merrit.realm = savedClient

-- ===== A same short name outside the raid --------------------------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("out", MERRIT, 1)), true, "the outsider session opens")
T.eq(broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "out",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
    item = ITEM_TEXT, awardedBy = MERRIT,
}), true, "the outsider session awards")
local outside = {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "out",
    dropKey = KEY, playerGUID = CORVIN,
}
local outsideText = merrit.KART.LC.Encode("CL_HELD", outside, MERRIT, nil)
RaidSim.As(alric, function()
    local frame = alric.AceComm.frame
    frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", outsideText, "WHISPER", "Merrit-Outland")
end)
T.eq(alric.KART.LC.State("out").logNo, 2, "a whisper from outside the raid is dropped")
T.is_nil(alric.KART.LCSession.Held(alric.KART.LC.State("out"), KEY), "the outsider writes no holder")
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "out",
    dropKey = KEY, playerGUID = BRAMOR,
}), true, "the writer's held event still applies")
T.eq(alric.KART.LC.State("out").logNo, 3, "the writer's held event reaches the raid")
T.eq(alric.KART.LCSession.Held(alric.KART.LC.State("out"), KEY).playerGUID, BRAMOR,
    "the holder is the writer's")

-- ===== Restricted broadcasts leave in order when the gate opens ----------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
local HOLD = bramor.KART.LCSession.DropKey(ITEM, 3, ENC, KILL)
T.eq(broadcast(merrit, opened("hold", MERRIT, 3)), true, "the held-send session opens")
for n = 2, 4 do
    T.eq(broadcast(merrit, {
        kind = "CL_HELD", logNo = n, generation = 1, sessionId = "hold",
        dropKey = HOLD, playerGUID = BRAMOR,
    }), true, "log number " .. n .. " is sent before the restriction")
end
RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 2) end)
RaidSim.ClearLog(sim)
local heldGive = {
    kind = "CL_GIVEN", logNo = 5, generation = 1, sessionId = "hold",
    dropKey = HOLD, winnerGUID = SINJA, holderGUID = BRAMOR, reason = REASON,
    item = ITEM_TEXT, awardedBy = MERRIT,
}
T.eq(broadcast(merrit, heldGive), true, "the award applies locally under the restriction")
T.eq(broadcast(merrit, {
    kind = "CL_ENDED", logNo = 6, generation = 1, sessionId = "hold",
}), true, "the close applies locally under the restriction")
T.eq(#sim.log, 0, "neither event leaves while comms are restricted")
T.eq(merrit.KART.LC.State("hold").logNo, 6, "the writer is on log number 6")
T.eq(merrit.KART.LC.State("hold").closed, true, "the writer is closed")
T.eq(alric.KART.LC.State("hold").logNo, 4, "a peer stays on log number 4")
T.is_nil(historyId(alric, HOLD), "a peer has no row until the send leaves")
refill()
RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
for _, client in ipairs(sim.clients) do
    local state = client.KART.LC.State("hold")
    T.eq(state.logNo, 6, client.name .. " reaches log number 6")
    T.eq(state.closed, true, client.name .. " is closed")
    local row = historyId(client, HOLD)
    T.truthy(row, client.name .. " has the award row")
    T.eq(row.winner, "Sinja", client.name .. " winner")
    T.eq(row.time, heldGive.awardedAt, client.name .. " time")
    T.eq(row.epoch, client.env.KART_LootHistoryEpoch, client.name .. " epoch")
    T.eq(row.item, ITEM_TEXT, client.name .. " item")
    T.eq(row.reason, REASON, client.name .. " reason")
end

-- The restriction flag can clear while the encounter is still up. The send waits
-- for ENCOUNTER_END, which is when KASC flushes a hold that outlived the flag.
reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("endrel", MERRIT, 1)), true, "the encounter-release session opens")
_G.C_InstanceEncounter = { IsEncounterInProgress = function() return true end }
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 2, generation = 1, sessionId = "endrel",
    dropKey = KEY, playerGUID = BRAMOR,
}), true, "the event applies during the encounter")
RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
T.eq(#sim.log, 0, "a clear during the encounter does not send")
T.eq(alric.KART.LC.State("endrel").logNo, 1, "the peer waits for the encounter to end")
_G.C_InstanceEncounter.IsEncounterInProgress = function() return false end
refill()
RaidSim.As(merrit, function()
    KARTTEST.FireEvent("ENCOUNTER_END", ENC, "Boss", 16, 20, 1)
end)
T.eq(alric.KART.LC.State("endrel").logNo, 2, "ENCOUNTER_END sends the held event")
T.eq(merrit.KART.LC.State("endrel").logNo, 2, "the writer kept log number 2")
_G.C_InstanceEncounter = nil

-- A chat lockdown ends by the live check going false. No hook runs. The next
-- broadcast has to send the waiting event before itself.
reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, opened("lock", MERRIT, 1)), true, "the lockdown session opens")
_G.C_ChatInfo.InChatMessagingLockdown = function() return true end
T.eq(broadcast(merrit, {
    kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "lock",
    dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
    item = ITEM_TEXT, awardedBy = MERRIT,
}), true, "the award waits out the lockdown")
_G.C_ChatInfo.InChatMessagingLockdown = nil
RaidSim.ClearLog(sim)
T.eq(broadcast(merrit, {
    kind = "CL_HELD", logNo = 3, generation = 1, sessionId = "lock",
    dropKey = KEY, playerGUID = BRAMOR,
}), true, "the next event flushes the waiting award first")
local wire = {}
for _, entry in ipairs(RaidSim.Messages(sim)) do
    if entry.channel ~= "WHISPER" and entry.prefix == "KARTCL" then
        local env = bramor.KART.LC.Decode(entry.msg)
        if env and type(env.body) == "table" and type(env.body.logNo) == "number" then
            wire[#wire + 1] = env.kind .. ":" .. tostring(env.body.logNo)
        end
    end
end
T.eq(wire[1], "CL_GIVEN:2", "log number 2 leaves before log number 3")
local heldAt
for i = 1, #wire do
    if wire[i] == "CL_HELD:3" then heldAt = i end
end
T.truthy(heldAt ~= nil and heldAt > 1, "log number 3 leaves after log number 2")
T.eq(#ofKind("CL_GAP"), 0, "the ordered flush asks nothing")
for _, client in ipairs(sim.clients) do
    T.eq(client.KART.LC.State("lock").logNo, 3, client.name .. " follows 2 then 3")
end

-- ===== The leader clears the history for everyone -------------------------------------

do
    local function clear(client)
        local ok
        refill()
        RaidSim.As(client, function() ok = client.KART.LH.Clear() end)
        drain()
        return ok
    end
    local function rowsOf(client)
        local n
        RaidSim.As(client, function() n = #client.KART.LH.VisibleRows() end)
        return n
    end
    local function given(logNo, dropKey, more)
        local ev = {
            kind = "CL_GIVEN", logNo = logNo, generation = 1, sessionId = "clear",
            dropKey = dropKey, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
            item = ITEM_TEXT, awardedBy = MERRIT,
        }
        for k, v in pairs(more or {}) do ev[k] = v end
        return ev
    end

    local function bothDrops()
        local ev = opened("clear", MERRIT, 1)
        ev.drops = { { itemID = ITEM, copy = 1 }, { itemID = ITEM, copy = 2 } }
        return ev
    end

    reset()
    sheet(MERRIT)
    flag(true)
    for i, client in ipairs(sim.clients) do
        client.env.KART_LootHistory = {}
        -- Counters drift apart. One raider is far ahead of the leader.
        client.env.KART_LootHistoryEpoch = i == 4 and 9 or i
    end
    T.eq(broadcast(merrit, bothDrops()), true, "the clear session opens")
    -- An open history window paints each change of the log. painted holds the
    -- number of rows it could show at each paint.
    local function openHistory(client)
        local LH, painted = client.KART.LH, {}
        local window, refresh, layout = LH.historyWindow, LH.Refresh, LH.Layout
        LH.historyWindow = { IsShown = function() return true end }
        LH.Refresh = function() painted[#painted + 1] = rowsOf(client) end
        LH.Layout = function() end
        return painted, function() LH.historyWindow, LH.Refresh, LH.Layout = window, refresh, layout end
    end
    local painted, closeHistory = openHistory(bramor)
    T.eq(broadcast(merrit, given(2, KEY)), true, "the first drop is awarded")
    T.eq(painted[#painted], 1, "an open history shows the new award at once")
    closeHistory()
    for _, client in ipairs(sim.clients) do
        T.eq(rowsOf(client), 1, client.name .. " has the award before the clear")
    end

    T.eq(clear(alric), false, "a raider cannot clear")
    T.eq(rowsOf(bramor), 1, "the refused clear leaves the leader's row")
    RaidSim.As(alric, function()
        alric.KASC:Send("LH_EPOCH:2000000000", nil, nil, { guaranteed = true })
    end)
    drain()
    T.eq(rowsOf(bramor), 1, "a clear sent by a raider is refused")
    T.eq(rowsOf(corvin), 1, "a raider refuses it as well")

    local before = GetServerTime()
    T.eq(clear(bramor), true, "the leader clears")
    local cut = bramor.env.KART_LootHistoryEpoch
    T.truthy(cut >= before, "the clear is stamped with the server time")
    for _, client in ipairs(sim.clients) do
        T.eq(client.env.KART_LootHistoryEpoch, cut, client.name .. " stores the leader's stamp")
        T.eq(#client.env.KART_LootHistory, 0, client.name .. " has an empty store")
        T.eq(rowsOf(client), 0, client.name .. " does not show the award of the open session")
    end

    -- A gap reply after the clear brings the old award again.
    local late = corvin.KART.LC.State("clear")
    T.truthy(late, "the session is still open")
    RaidSim.As(corvin, function()
        corvin.KART.LC.Reset()
        corvin.KART.LC.SetSheet({ distributor = MERRIT })
    end)
    inject(merrit, bothDrops(), MERRIT)
    local old = {}
    for k, v in pairs(merrit.KART.LCSession.After(merrit.KART.LC.State("clear"), 1)[1]) do old[k] = v end
    old.sessionId = "clear"
    inject(merrit, old, MERRIT)
    T.truthy(corvin.KART.LCSession.Award(corvin.KART.LC.State("clear"), KEY), "the replay reaches the log")
    T.eq(#corvin.env.KART_LootHistory, 0, "a replayed award from before the clear is not stored")
    T.eq(rowsOf(corvin), 0, "and it is not shown")

    -- A correction of a cleared award stays out as well.
    broadcast(merrit, {
        kind = "CL_CORRECTED", logNo = 3, generation = 1, sessionId = "clear",
        dropKey = KEY, winnerGUID = ALRIC, reason = REASON,
    })
    T.eq(#bramor.env.KART_LootHistory, 0, "correcting a cleared award stores nothing")
    T.eq(rowsOf(bramor), 0, "and it is not shown on the leader")

    local logNo = (merrit.KART.LC.State("clear").logNo or 0) + 1
    T.eq(broadcast(merrit, given(logNo, KEY2, { awardedAt = cut + 5 })), true, "a drop is awarded after the clear")
    for _, client in ipairs(sim.clients) do
        local row = historyId(client, KEY2)
        T.truthy(row, client.name .. " shows the award made after the clear")
        T.is_nil(historyId(client, KEY), client.name .. " still hides the cleared one")
    end

    -- Reload after the clear: the saved session still holds the cleared award.
    local open = corvin.KART.LC.State("clear")
    open.killedAt = GetServerTime()
    RaidSim.As(corvin, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
        corvin.KART.LC.Reset()
        corvin.KART.LC.OnLogin()
    end)
    local loaded = corvin.KART.LC.State()
    T.eq(loaded and loaded.sessionId, "clear", "the reload brings the session back")
    T.truthy(corvin.KART.LCSession.Award(loaded, KEY), "with the cleared award in its log")
    T.is_nil(historyId(corvin, KEY), "a reload does not bring the cleared award back")
    T.truthy(historyId(corvin, KEY2), "the later award is still there after the reload")

    -- Taken back and awarded again is a new award.
    painted, closeHistory = openHistory(bramor)
    T.eq(broadcast(merrit, {
        kind = "CL_TAKEN_BACK", logNo = logNo + 1, generation = 1, sessionId = "clear", dropKey = KEY,
    }), true, "the cleared award is taken back")
    T.eq(broadcast(merrit, given(logNo + 2, KEY, { awardedAt = cut + 6 })), true, "and awarded again")
    T.truthy(historyId(bramor, KEY), "the new award of a cleared drop is logged")
    T.eq(table.concat(painted, " "), "1 2", "an open history follows the take-back and the new award")
    closeHistory()

    -- The clear can arrive after an award that was made later: its send was
    -- refused and repeated. The later award stays, the earlier one goes.
    local late2 = cut + 100
    corvin.env.KART_LootHistory = {
        { id = KEY, epoch = cut, time = late2 - 1, item = ITEM_TEXT, winner = "Corvin", reason = REASON },
        { id = KEY2, epoch = cut, time = late2 + 1, item = ITEM_TEXT, winner = "Corvin", reason = REASON },
    }
    refill()
    RaidSim.As(bramor, function()
        bramor.KASC:Send("LH_EPOCH:" .. late2, nil, nil, { guaranteed = true })
    end)
    drain()
    local kept = corvin.env.KART_LootHistory
    T.eq(#kept, 1, "a late clear removes only what is older than itself")
    T.eq(kept[1] and kept[1].id, KEY2, "the award made after the clear stays")
    T.eq(kept[1] and kept[1].epoch, late2, "and it moves to the new epoch, so it is still shown and synced")

    -- The clear popup says what each path does.
    RaidSim.As(bramor, function()
        local LH, L = bramor.KART.LH, bramor.KART.L
        local text = LH.ClearQuestion()
        T.truthy(text:find(L.LH_CLEAR_CONFIRM_KART, 1, true), "the council path names the raiders who are here")
        T.truthy(text:find("/reload", 1, true), "the question names the reload before an export")
        bramor.env.KART_Settings.kartCouncilActive = false
        text = LH.ClearQuestion()
        T.truthy(text:find(L.LH_CLEAR_CONFIRM_TEXT, 1, true), "the RC path keeps its own text")
        bramor.env.KART_Settings.kartCouncilActive = true
    end)
    for _, client in ipairs(sim.clients) do
        client.env.KART_LootHistory = {}
        client.env.KART_LootHistoryEpoch = 1
    end
    reset()
end

-- A row of the open session deleted with x: gone from the window and from the next export, also
-- after a correction. Taken back and awarded again is a new award.
do
    reset()
    sheet(MERRIT)
    flag(true)
    broadcast(merrit, opened("deleted", MERRIT, 1))
    local function step(kind, logNo, fields)
        local ev = { kind = kind, logNo = logNo, generation = 1, sessionId = "deleted", dropKey = KEY }
        for k, v in pairs(fields or {}) do ev[k] = v end
        T.eq(broadcast(merrit, ev), true, kind .. " " .. logNo .. " is sent")
    end
    local function waiting(client)
        local n = 0
        RaidSim.As(client, function() n = #client.KART.LH.UnexportedEntries() end)
        return n
    end
    local firstAward = { winnerGUID = CORVIN, reason = REASON, holderGUID = BRAMOR, item = ITEM_TEXT,
        awardedAt = GetServerTime() }
    step("CL_GIVEN", 2, firstAward)
    T.truthy(historyRow(bramor), "the award is shown")
    RaidSim.As(bramor, function() bramor.KART.LH.DeleteEntry(KEY) end)
    T.is_nil(historyRow(bramor), "a deleted row of the open session leaves the window")
    T.truthy(historyRow(alric), "a raider who did not delete it keeps the row")
    step("CL_CORRECTED", 3, { winnerGUID = ALRIC, reason = REASON })
    T.is_nil(historyRow(bramor), "a correction does not bring the deleted row back")
    T.eq(waiting(bramor), 0, "nor into the next export")
    T.eq(historyRow(alric).winner, "Alric", "the raider who kept it has the correction")

    -- A reload asks for the log again, and the first award comes with it.
    local replay = merrit.KART.LCSession.After(merrit.KART.LC.State("deleted"), 0)
    RaidSim.As(bramor, function()
        bramor.KART.LC.Reset()
        bramor.KART.LC.SetSheet({ distributor = MERRIT })
    end)
    for i = 1, #replay do
        local old = {}
        for k, v in pairs(replay[i]) do old[k] = v end
        old.sessionId = "deleted"
        inject(merrit, i == 1 and opened("deleted", MERRIT, 1) or old, MERRIT)
    end
    T.truthy(bramor.KART.LCSession.Award(bramor.KART.LC.State("deleted"), KEY), "the replay reaches the log")
    T.eq(waiting(bramor), 0, "a replayed award does not bring the deleted row back")

    step("CL_TAKEN_BACK", 4)
    step("CL_GIVEN", 5, firstAward)
    T.truthy(historyRow(bramor), "taken back and awarded again is shown")
    T.eq(waiting(bramor), 1, "and waits for the export")
    for _, client in ipairs(sim.clients) do
        client.env.KART_LootHistory = {}
        client.env.KART_LootHistoryDeleted = {}
    end
    reset()
end
