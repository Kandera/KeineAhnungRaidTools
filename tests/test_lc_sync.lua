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
local GAP_TOKEN = "KARTCL:CL_WRITER:3:"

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

local function broadcast(client, ev)
    local ok, why
    RaidSim.As(client, function()
        ok, why = client.KART.LC.Broadcast(ev)
    end)
    return ok, why
end

local function inject(client, ev, author)
    RaidSim.As(client, function()
        client.KASC:Send(client.KART.LC.Encode(ev.kind, ev, author, nil), nil, nil, { prio = "NORMAL" })
    end)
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
    for _, entry in ipairs(sim.log) do
        local env = decode(entry.msg)
        if env then
            out[#out + 1] = {
                env = env,
                from = entry.from,
                channel = entry.channel,
                target = entry.target,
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
    for _, entry in ipairs(sim.log) do
        if entry.msg:find(token, 1, true) then return true end
    end
    return false
end

local function historyRow(client)
    local rows = client.KART.LH.VisibleRows()
    for i = 1, #rows do
        if rows[i].id == KEY then return rows[i] end
    end
    return nil
end

local function assertHistory(client, label)
    local row = historyRow(client)
    T.truthy(row, label .. " has the award row")
    T.eq(row.id, KEY, label .. " drop key")
    T.eq(row.item, ITEM_TEXT, label .. " item")
    T.eq(row.winner, CORVIN, label .. " winner")
    T.eq(row.reason, REASON, label .. " reason")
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
inject(bramor, opened("sess-wire", CORVIN, 1), BRAMOR)
T.is_nil(merrit.KART.LC.State("sess-wire"), "a wired open from another writer is dropped")
T.is_nil(alric.KART.LC.State("sess-wire"), "the other client drops it too")
T.is_nil(sinja.KART.LC.State("sess-wire"), "the third client drops it too")
T.is_nil(bramor.KART.LC.State("sess-wire"), "the sender does not keep the rejected open")

-- ===== Gap, award, handoff replay ----------------------------------------------------

reset()
sheet(MERRIT)
RaidSim.ClearLog(sim)

local openOk = broadcast(merrit, opened("sess-gap", MERRIT, 1))
T.eq(openOk, true, "the named distributor opens the session")
T.eq(alric.KART.LC.State("sess-gap").logNo, 1, "the other client applies the open")
T.eq(alric.KART.LC.State("sess-gap").writer, MERRIT, "the other client has the named writer")

local giveOk = broadcast(merrit, {
    kind = "CL_GIVEN",
    logNo = 2,
    generation = 1,
    dropKey = KEY,
    winnerGUID = CORVIN,
    holderGUID = BRAMOR,
    reason = REASON,
    item = ITEM_TEXT,
    awardedBy = MERRIT,
})
T.eq(giveOk, true, "the distributor awards")
local award = merrit.KART.LCSession.Award(merrit.KART.LC.State("sess-gap"), KEY)
T.eq(award.winnerGUID, CORVIN, "the award winner is Corvin")
T.eq(award.reason, REASON, "the award reason is bis")
T.eq(award.holderGUID, BRAMOR, "the award holder is the raid lead")
T.is_nil(merrit.KART.LC.State("sess-gap").awards, "the award is the log, not a stored field")
assertHistory(merrit, "writer")
assertHistory(bramor, "holder")
assertHistory(alric, "raider")

RaidSim.DeafTo(sim, "Alric", GAP_TOKEN)
local handOk = broadcast(merrit, {
    kind = "CL_WRITER",
    logNo = 3,
    generation = 2,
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
assertHistory(alric, "asker")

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
