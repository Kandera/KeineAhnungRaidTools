-- Stufe 1: the session log accepts ordered and free events. No frame, no send.

local function loadChunk(path)
    local f = assert(io.open(path, "r"))
    local src = f:read("*a")
    f:close()
    return assert(loadstring(src, "@" .. path))
end

local kart = {}
loadChunk("LootCouncilSession.lua")("KeineAhnungRaidTools", kart)
loadChunk("LootCouncilTrade.lua")("KeineAhnungRaidTools", kart)
local LCSession = kart.LCSession
local LCTrade = kart.LCTrade

local HOLDER = "Player-111-HOLDER"
local WRITER = "Player-222-WRITER"
local WINNER = "Player-333-WINNER"
local RAIDER = "Player-444-RAIDER"
local COUNCIL = "Player-555-COUNCIL"
local OTHER = "Player-666-OTHER"
local ENC = 2812
local KILL = 1700000000
local ITEM = 212394
local KEY1 = "k212394c1e2812t1700000000"
local KEY2 = "k212394c2e2812t1700000000"
local COUNCIL_LIST = { COUNCIL, WRITER }

local sentBefore = #KARTTEST.sent
local timersBefore = #KARTTEST.timers

local function opened(logNo, sessionId)
    return {
        kind = "CL_OPENED",
        logNo = logNo,
        generation = 1,
        sessionId = sessionId or "sess-1",
        encounter = ENC,
        killedAt = KILL,
        drops = {
            { itemID = ITEM, copy = 1 },
            { itemID = ITEM, copy = 2 },
        },
        raid = { HOLDER, WRITER, WINNER, RAIDER, COUNCIL },
        sheetHash = "sheet-a",
        writer = WRITER,
    }
end

local function lotsEvent(logNo, lots)
    return { kind = "CL_LOTS", logNo = logNo, generation = 1, lots = lots }
end

local function heldEvent(logNo, dropKey, playerGUID, deadline, generation)
    return {
        kind = "CL_HELD",
        logNo = logNo,
        generation = generation or 1,
        dropKey = dropKey,
        playerGUID = playerGUID,
        deadline = deadline,
    }
end

local function givenEvent(logNo, dropKey, winnerGUID, holderGUID, reason, answer)
    return {
        kind = "CL_GIVEN",
        logNo = logNo,
        generation = 1,
        dropKey = dropKey,
        winnerGUID = winnerGUID,
        holderGUID = holderGUID,
        reason = reason,
        answer = answer,
        awardedBy = WRITER,
    }
end

local function apply(state, ev)
    local ok, why = LCSession.TakeOrdered(state, ev)
    T.eq(ok, true, ev.kind .. " " .. tostring(ev.logNo) .. " applies")
    T.is_nil(why, ev.kind .. " " .. tostring(ev.logNo) .. " is a first delivery")
end

local function openState()
    local state = LCSession.Blank()
    apply(state, opened(1))
    return state
end

-- ===== Drop key and blank -----------------------------------------------------------

T.eq(LCSession.DropKey(ITEM, 1, ENC, KILL), KEY1, "first copy key")
T.eq(LCSession.DropKey(ITEM, 2, ENC, KILL), KEY2, "second copy key")
T.is_nil(LCSession.DropKey("212394", 1, ENC, KILL), "a string item id is not a key")
T.is_nil(LCSession.DropKey(ITEM, 1.5, ENC, KILL), "a fractional copy is not a key")

local blank = LCSession.Blank()
T.eq(blank.logNo, 0, "a blank log has no number yet")
T.eq(blank.generation, 0, "a blank log has no generation yet")
T.is_nil(blank.writer, "a blank log has no writer")
T.is_nil(blank.sessionId, "a blank log has no session")
T.eq(blank.closed, false, "a blank log is not closed")
T.eq(#blank.log, 0, "a blank log has no events")

local gapOk, gapWhy = LCSession.TakeOrdered(blank, opened(2))
T.eq(gapOk, false, "logNo 2 on a blank log is not applied")
T.eq(gapWhy, "gap", "logNo 2 on a blank log is a gap")
T.eq(blank.logNo, 0, "a gap leaves the blank log number")
T.eq(#blank.log, 0, "a gap appends nothing")

-- ===== Ordered session --------------------------------------------------------------

local lots = {
    [KEY1] = { [HOLDER] = 7, [WINNER] = 42, [RAIDER] = 88 },
    [KEY2] = { [HOLDER] = 3, [WINNER] = 15 },
}
local state = LCSession.Blank()
apply(state, opened(1))
apply(state, lotsEvent(2, lots))
apply(state, heldEvent(3, KEY1, HOLDER, KILL + 1000))
apply(state, givenEvent(4, KEY1, WINNER, HOLDER, "bis", 2))
apply(state, givenEvent(5, KEY2, WINNER, HOLDER, "bis", 1))
apply(state, {
    kind = "CL_CORRECTED",
    logNo = 6,
    generation = 1,
    dropKey = KEY2,
    winnerGUID = RAIDER,
})
local award2 = LCSession.Award(state, KEY2)
T.eq(award2.winnerGUID, RAIDER, "a correction replaces the winner")
T.eq(award2.reason, "bis", "a correction that omits the reason keeps it")
T.eq(award2.holderGUID, HOLDER, "a correction keeps the holder")
apply(state, { kind = "CL_TAKEN_BACK", logNo = 7, generation = 1, dropKey = KEY2 })
T.is_nil(LCSession.Award(state, KEY2), "taking the award back clears it")
apply(state, { kind = "CL_WRITER", logNo = 8, generation = 2, writer = COUNCIL })
apply(state, { kind = "CL_ENDED", logNo = 9, generation = 2 })

T.eq(state.logNo, 9, "the log number is the last applied event")
T.eq(state.generation, 2, "the writer handoff advances the generation by one")
T.eq(state.writer, COUNCIL, "the fed writer event names the new writer")
T.eq(state.closed, true, "the session is closed")
T.eq(state.sessionId, "sess-1", "the session id is the one from the open")
T.eq(state.encounter, ENC, "the encounter is the one from the open")
T.eq(state.killedAt, KILL, "the kill time is the one from the open")
T.eq(state.sheetHash, "sheet-a", "the sheet hash is the one from the open")
T.eq(state.raid[RAIDER], true, "a raider at the kill is recorded")
T.is_nil(state.raid[OTHER], "someone absent at the kill has no raid row")
T.eq(state.drops[KEY1].itemID, ITEM, "the first drop keeps its item id")
T.eq(state.drops[KEY1].copy, 1, "the first drop is copy 1")
T.eq(state.drops[KEY2].copy, 2, "the second drop is copy 2")

local readLots = LCSession.Lots(state)
T.eq(readLots[KEY1][WINNER], 42, "the winner's number on the first drop")
T.eq(readLots[KEY1][HOLDER], 7, "the holder's number on the first drop")
T.eq(readLots[KEY1][RAIDER], 88, "the raider's number on the first drop")
T.is_nil(readLots[KEY1][COUNCIL], "a raider with no lot has no number")
T.eq(readLots[KEY2][WINNER], 15, "the winner's number on the second drop")
T.eq(readLots[KEY2][HOLDER], 3, "the holder's number on the second drop")
lots[KEY1][WINNER] = 1
T.eq(LCSession.Lots(state)[KEY1][WINNER], 42, "the stored numbers do not follow the caller's table")

local award1 = LCSession.Award(state, KEY1)
T.eq(award1.winnerGUID, WINNER, "the first drop stays awarded to the winner")
T.eq(award1.holderGUID, HOLDER, "the award names the holder")
T.eq(award1.reason, "bis", "the award keeps its reason")
T.eq(award1.answer, 2, "the award keeps the answer index")
T.eq(award1.awardedBy, WRITER, "the award names who gave it")
local held1 = LCSession.Held(state, KEY1)
T.eq(held1.playerGUID, HOLDER, "the held record is the physical winner")
T.eq(held1.deadline, KILL + 1000, "the held record keeps the deadline it was given")
T.eq(award1.holderGUID, HOLDER, "the held record does not replace the award holder")

local again = givenEvent(4, KEY1, OTHER, HOLDER, "other", 9)
local dupOk, dupWhy = LCSession.TakeOrdered(state, again)
T.eq(dupOk, true, "the same log number is still a successful no-op")
T.eq(dupWhy, "dup", "the same log number is a duplicate")
T.eq(LCSession.Award(state, KEY1).winnerGUID, WINNER, "a duplicate does not replace the winner")
T.eq(state.logNo, 9, "a duplicate does not move the log number")
T.eq(#state.log, 9, "a duplicate does not append")

local aheadOk, aheadWhy = LCSession.TakeOrdered(state, heldEvent(11, KEY1, HOLDER, KILL, 2))
T.eq(aheadOk, false, "a skipped number after close is not applied")
T.eq(aheadWhy, "bad", "a closed log does not take a new number")
T.eq(state.logNo, 9, "the closed log keeps its number")
T.eq(#state.log, 9, "the skipped number appends nothing")

local oldGen = heldEvent(10, KEY2, HOLDER, nil, 1)
local oldOk, oldWhy = LCSession.TakeOrdered(state, oldGen)
T.eq(oldOk, false, "an old generation after close is not applied")
T.eq(oldWhy, "bad", "a closed log does not take the next number either")
T.eq(state.logNo, 9, "the closed log number stays")
T.is_nil(LCSession.Held(state, KEY2), "the closed log writes no held record")

local after = LCSession.After(state, 7)
T.eq(#after, 2, "After returns only the later ordered events")
T.eq(after[1].kind, "CL_WRITER", "the first later event is the writer handoff")
T.eq(after[1].logNo, 8, "After keeps that event's log number")
T.eq(after[2].kind, "CL_ENDED", "the second later event closes the session")
T.eq(#LCSession.After(state, 9), 0, "After the last number the list is empty")
T.eq(#LCSession.After(state, 0), 9, "After zero is the whole ordered log")

-- ===== Embedded numbers -------------------------------------------------------------

local embeddedLots = { [KEY1] = { [WINNER] = 11 } }
local embedded = LCSession.Blank()
local openWithLots = opened(1)
openWithLots.lots = embeddedLots
apply(embedded, openWithLots)
T.eq(LCSession.Lots(embedded)[KEY1][WINNER], 11, "numbers inside the open event are readable")
apply(embedded, lotsEvent(2, { [KEY1] = { [WINNER] = 12 } }))
T.eq(LCSession.Lots(embedded)[KEY1][WINNER], 12, "a following numbers event replaces the embedded table")
T.eq(embedded.logNo, 2, "the embedded table and the following event are two log numbers")

-- ===== Outcomes on a short log ------------------------------------------------------

local short = openState()
local firstLots = { [KEY1] = { [WINNER] = 20 } }
apply(short, lotsEvent(2, firstLots))
local replaced = { [KEY1] = { [WINNER] = 99 } }
local sameOk, sameWhy = LCSession.TakeOrdered(short, lotsEvent(2, replaced))
T.eq(sameOk, true, "replaying log number 2 is ok")
T.eq(sameWhy, "dup", "replaying log number 2 is a duplicate")
T.eq(LCSession.Lots(short)[KEY1][WINNER], 20, "the replay keeps the first numbers")

local skipOk, skipWhy = LCSession.TakeOrdered(short, lotsEvent(4, firstLots))
T.eq(skipOk, false, "log number 4 after 2 is not applied")
T.eq(skipWhy, "gap", "log number 4 after 2 is a gap")
T.eq(short.logNo, 2, "the gap leaves log number 2")

local badGen, badGenWhy = LCSession.TakeOrdered(short, heldEvent(3, KEY1, HOLDER, nil, 99))
T.eq(badGen, false, "generation 99 is not applied")
T.eq(badGenWhy, "generation", "a generation that skips ahead is discarded")
local lowGen, lowGenWhy = LCSession.TakeOrdered(short, heldEvent(3, KEY1, HOLDER, nil, 0))
T.eq(lowGen, false, "generation 0 is not applied")
T.eq(lowGenWhy, "generation", "an older generation is discarded")
local writerSame, writerSameWhy = LCSession.TakeOrdered(short, {
    kind = "CL_WRITER", logNo = 3, generation = 1, writer = COUNCIL,
})
T.eq(writerSame, false, "a writer event at the current generation is not applied")
T.eq(writerSameWhy, "generation", "a writer event must be the next generation")
local writerSkip, writerSkipWhy = LCSession.TakeOrdered(short, {
    kind = "CL_WRITER", logNo = 3, generation = 3, writer = COUNCIL,
})
T.eq(writerSkip, false, "a writer event that skips a generation is not applied")
T.eq(writerSkipWhy, "generation", "a writer event is exactly plus one")
T.eq(short.writer, WRITER, "a rejected writer event leaves the writer")
T.eq(short.generation, 1, "a rejected writer event leaves the generation")
T.eq(short.logNo, 2, "rejected writer events leave the log number")

apply(short, heldEvent(3, KEY1, HOLDER, nil))
T.is_nil(LCSession.Held(short, KEY1).deadline, "a missing deadline stays empty")
apply(short, { kind = "CL_WRITER", logNo = 4, generation = 2, writer = COUNCIL })
T.eq(short.writer, COUNCIL, "the next generation names the new writer")
T.eq(short.generation, 2, "the generation is now 2")
local stale, staleWhy = LCSession.TakeOrdered(short, heldEvent(5, KEY2, HOLDER, nil, 1))
T.eq(stale, false, "a pre-handoff generation is not applied")
T.eq(staleWhy, "generation", "a pre-handoff generation is discarded")
apply(short, { kind = "CL_ENDED", logNo = 5, generation = 2 })
T.eq(short.closed, true, "close applies on the new generation")

local function rejected(ev, label)
    local fresh = LCSession.Blank()
    local ok, why = LCSession.TakeOrdered(fresh, ev)
    T.eq(ok, false, label .. " is not applied")
    T.eq(why, "bad", label .. " is malformed")
    T.eq(fresh.logNo, 0, label .. " leaves the log number")
end
rejected(nil, "nil")
rejected({ logNo = 1 }, "missing kind")
rejected({ kind = "CL_OPENED" }, "missing log number")
rejected({ kind = "CL_ANSWER", logNo = 1, generation = 1 }, "a free event is not ordered")

local bareOpen = { kind = "CL_OPENED", logNo = 1, sessionId = "sess-1" }
local bareState = LCSession.Blank()
local bareOk, bareWhy = LCSession.TakeOrdered(bareState, bareOpen)
T.eq(bareOk, false, "an open without drops is not applied")
T.eq(bareWhy, "skipped", "an open without drops uses its log number")
T.eq(bareState.logNo, 1, "an open without drops consumes log number 1")
T.eq(#bareState.log, 1, "an open without drops is kept for the gap reply")
T.eq(bareState.log[1].skipped, true, "the stored open is marked skipped")
T.is_nil(bareState.sessionId, "an open without drops does not start the session")
T.is_nil(bareState.writer, "an open without drops does not name a writer")
local bareAgain, bareAgainWhy = LCSession.TakeOrdered(bareState, bareOpen)
T.eq(bareAgain, true, "redelivery of the skipped open is a no-op")
T.eq(bareAgainWhy, "dup", "redelivery of the skipped open is a duplicate")
T.eq(#bareState.log, 1, "redelivery of the skipped open appends nothing")

local second = openState()
local sameOpen, sameOpenWhy = LCSession.TakeOrdered(second, opened(2))
T.eq(sameOpen, true, "opening the same session again is ok")
T.eq(sameOpenWhy, "dup", "opening the same session again changes nothing")
T.eq(second.logNo, 1, "the repeated open does not take the next log number")
T.eq(second.writer, WRITER, "the repeated open keeps the writer")
local otherOpen, otherWhy = LCSession.TakeOrdered(second, opened(1, "sess-2"))
T.eq(otherOpen, false, "a different session at log number 1 is not applied")
T.eq(otherWhy, "bad", "a different session is not a duplicate of this log")
T.eq(second.sessionId, "sess-1", "the session id stays")
T.eq(second.logNo, 1, "the rejected session leaves the log number")
T.eq(#second.log, 1, "the rejected session appends nothing")
local zeroNo, zeroWhy = LCSession.TakeOrdered(second, opened(0))
T.eq(zeroNo, false, "log number 0 is not applied")
T.eq(zeroWhy, "bad", "log number 0 is malformed")
T.eq(second.logNo, 1, "log number 0 leaves the log number")
local negNo, negWhy = LCSession.TakeOrdered(LCSession.Blank(), opened(-1))
T.eq(negNo, false, "a negative log number is not applied")
T.eq(negWhy, "bad", "a negative log number is malformed")

local noGen = LCSession.Blank()
local bare = opened(1)
bare.generation = nil
apply(noGen, bare)
T.eq(noGen.generation, 1, "an open without a generation starts at 1")

-- ===== Free events ------------------------------------------------------------------

local free = openState()
local function loose(ev, label)
    local ok, why = LCSession.TakeLoose(free, ev, COUNCIL_LIST)
    T.eq(ok, true, label .. " is stored")
    T.is_nil(why, label .. " is a first delivery")
end

loose({
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = RAIDER,
    index = 3, note = "tmog", senderNo = 15,
}, "the raider's own answer")
T.eq(free.answers[KEY1][RAIDER].index, 3, "the answer index is stored")
T.eq(free.answers[KEY1][RAIDER].note, "tmog", "the answer note is stored")
T.eq(free.answers[KEY1][RAIDER].senderNo, 15, "the answer keeps the raider's own number")
T.eq(free.answers[KEY1][RAIDER].senderGUID, RAIDER, "the answer names the raider")

local older, olderWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = RAIDER,
    index = 1, note = "late", senderNo = 15,
}, COUNCIL_LIST)
T.eq(older, false, "the raider's same number is not stored")
T.eq(olderWhy, "old", "the raider's same number is discarded")
T.eq(free.answers[KEY1][RAIDER].index, 3, "the older answer leaves the index")

local behalf, behalfWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = COUNCIL,
    index = 4, note = "council", senderNo = 2,
}, COUNCIL_LIST)
T.eq(behalf, true, "a council number 2 is stored against the raider's 15")
T.is_nil(behalfWhy, "the council member's own number is new")
T.eq(free.answers[KEY1][RAIDER].index, 4, "the last accepted answer replaces the index")
T.eq(free.answers[KEY1][RAIDER].note, "council", "the last accepted answer replaces the note")
T.eq(free.answers[KEY1][RAIDER].senderNo, 2, "the row keeps the council member's number")
T.eq(free.answers[KEY1][RAIDER].senderGUID, COUNCIL, "the row names the council sender")

local councilAgain, councilAgainWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = COUNCIL,
    index = 9, note = "repeat", senderNo = 2,
}, COUNCIL_LIST)
T.eq(councilAgain, false, "the council member's same number is not stored")
T.eq(councilAgainWhy, "old", "the council member's same number is discarded")
T.eq(free.answers[KEY1][RAIDER].index, 4, "that repeat leaves the index")

local raiderOld, raiderOldWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = RAIDER,
    index = 1, note = "back", senderNo = 14,
}, COUNCIL_LIST)
T.eq(raiderOld, false, "the raider's older number is not stored after the council answer")
T.eq(raiderOldWhy, "old", "the raider's 14 is behind their own 15")
T.eq(free.answers[KEY1][RAIDER].index, 4, "the raider's older number leaves the council answer")
T.eq(free.answers[KEY1][RAIDER].senderGUID, COUNCIL, "the sender stays the council member")

local raiderNext, raiderNextWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = RAIDER,
    index = 5, note = "upd", senderNo = 16,
}, COUNCIL_LIST)
T.eq(raiderNext, true, "the raider's next own number is stored")
T.is_nil(raiderNextWhy, "16 is new for the raider")
T.eq(free.answers[KEY1][RAIDER].index, 5, "the raider's newer number replaces the index")
T.eq(free.answers[KEY1][RAIDER].senderNo, 16, "the row now keeps the raider's number")
T.eq(free.answers[KEY1][RAIDER].senderGUID, RAIDER, "the row names the raider again")

local early, earlyWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY2, playerGUID = WINNER, senderGUID = COUNCIL,
    index = 1, note = "early", senderNo = 2,
}, COUNCIL_LIST)
T.eq(early, true, "the council answer is stored first")
T.is_nil(earlyWhy, "the council number is the first for this player")
T.eq(free.answers[KEY2][WINNER].index, 1, "the first answer index is the council one")
T.eq(free.answers[KEY2][WINNER].senderGUID, COUNCIL, "the first sender is the council member")
local ownLater, ownLaterWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY2, playerGUID = WINNER, senderGUID = WINNER,
    index = 8, note = "own", senderNo = 15,
}, COUNCIL_LIST)
T.eq(ownLater, true, "the winner's own number 15 is stored after the council's 2")
T.is_nil(ownLaterWhy, "15 is the winner's own number, not the council's")
T.eq(free.answers[KEY2][WINNER].index, 8, "the last accepted answer is the winner's")
T.eq(free.answers[KEY2][WINNER].note, "own", "the last accepted note is the winner's")
T.eq(free.answers[KEY2][WINNER].senderNo, 15, "the row keeps the winner's number")
T.eq(free.answers[KEY2][WINNER].senderGUID, WINNER, "the row names the winner")
local councilBehind, councilBehindWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY2, playerGUID = WINNER, senderGUID = COUNCIL,
    index = 3, note = "stale", senderNo = 2,
}, COUNCIL_LIST)
T.eq(councilBehind, false, "the council's already used number is not stored")
T.eq(councilBehindWhy, "old", "the council's 2 is not new the second time")
T.eq(free.answers[KEY2][WINNER].index, 8, "the stale council number leaves the winner's answer")
T.eq(free.answers[KEY2][WINNER].senderGUID, WINNER, "the sender stays the winner")

local stranger, strangerWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = WINNER, senderGUID = OTHER,
    index = 1, senderNo = 5,
}, COUNCIL_LIST)
T.eq(stranger, false, "a stranger's answer is not stored")
T.eq(strangerWhy, "foreign", "a stranger is neither the player nor on the council")
T.is_nil(free.answers[KEY1][WINNER], "the stranger writes no answer")

loose({
    kind = "CL_BALLOT", dropKey = KEY1, senderGUID = COUNCIL, candidate = WINNER, senderNo = 1,
}, "the council member's ballot")
T.eq(free.ballots[KEY1][COUNCIL].candidate, WINNER, "the ballot names the candidate")
local foreignBallot, foreignWhy = LCSession.TakeLoose(free, {
    kind = "CL_BALLOT", dropKey = KEY1, senderGUID = RAIDER, candidate = WINNER, senderNo = 1,
}, COUNCIL_LIST)
T.eq(foreignBallot, false, "a ballot from outside the council is not stored")
T.eq(foreignWhy, "foreign", "the sender is not a council member")
T.is_nil(free.ballots[KEY1][RAIDER], "the foreign ballot writes no row")
local otherRow, otherRowWhy = LCSession.TakeLoose(free, {
    kind = "CL_BALLOT", dropKey = KEY1, senderGUID = COUNCIL, playerGUID = WRITER,
    candidate = HOLDER, senderNo = 2,
}, COUNCIL_LIST)
T.eq(otherRow, false, "a ballot filed as someone else is not stored")
T.eq(otherRowWhy, "self", "a ballot is only the sender's own row")
T.eq(free.ballots[KEY1][COUNCIL].candidate, WINNER, "the rejected ballot leaves the candidate")
T.eq(free.ballots[KEY1][COUNCIL].senderNo, 1, "the rejected ballot leaves the sender number")
local equalBallot, equalWhy = LCSession.TakeLoose(free, {
    kind = "CL_BALLOT", dropKey = KEY1, senderGUID = COUNCIL, candidate = HOLDER, senderNo = 1,
}, COUNCIL_LIST)
T.eq(equalBallot, false, "an equal ballot sender number is not stored")
T.eq(equalWhy, "old", "an equal ballot sender number is discarded")

loose({
    kind = "CL_GEAR", playerGUID = RAIDER, senderGUID = RAIDER, spec = 270, tier = 2,
    gear = { head = "item:1" }, sim = 95, senderNo = 1,
}, "the raider's gear")
T.eq(free.loadouts[RAIDER].spec, 270, "gear stores the spec")
T.eq(free.loadouts[RAIDER].tier, 2, "gear stores the tier")
T.eq(free.loadouts[RAIDER].sim, 95, "gear stores the sim")
T.eq(free.loadouts[RAIDER].gear.head, "item:1", "gear stores the equipped link")
local gearThief, gearThiefWhy = LCSession.TakeLoose(free, {
    kind = "CL_GEAR", playerGUID = RAIDER, senderGUID = COUNCIL, spec = 0, senderNo = 2,
}, COUNCIL_LIST)
T.eq(gearThief, false, "someone else's gear is not stored")
T.eq(gearThiefWhy, "self", "gear is only the player's own")
T.eq(free.loadouts[RAIDER].spec, 270, "the rejected gear leaves the spec")
loose({
    kind = "CL_GEAR", playerGUID = RAIDER, senderGUID = RAIDER, spec = 271, senderNo = 2,
}, "a newer gear row")
T.eq(free.loadouts[RAIDER].spec, 271, "the higher gear sender number replaces the spec")

local unknown, unknownWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = "k1c1e1t1", playerGUID = RAIDER, senderGUID = RAIDER,
    index = 1, senderNo = 1,
}, COUNCIL_LIST)
T.eq(unknown, false, "an answer for an unknown drop is not stored")
T.eq(unknownWhy, "bad", "an unknown drop is malformed")
T.eq(#free.log, 1, "free events stay out of the ordered log")
T.eq(#LCSession.After(free, 0), 1, "After does not return free events")

local setCouncil = { [COUNCIL] = true }
local fromSet, fromSetWhy = LCSession.TakeLoose(free, {
    kind = "CL_BALLOT", dropKey = KEY2, senderGUID = COUNCIL, candidate = RAIDER, senderNo = 1,
}, setCouncil)
T.eq(fromSet, true, "a council set accepts the member's ballot")
T.is_nil(fromSetWhy, "the set membership is a first delivery")
T.eq(free.ballots[KEY2][COUNCIL].candidate, RAIDER, "the ballot from a set is stored")

local absentAnswer, absentAnswerWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = OTHER, senderGUID = OTHER,
    index = 1, note = "out", senderNo = 1,
}, COUNCIL_LIST)
T.eq(absentAnswer, false, "an answer for someone absent at the kill is not stored")
T.eq(absentAnswerWhy, "bad", "someone absent at the kill has no answer row")
T.is_nil(free.answers[KEY1][OTHER], "the absent player has no answer")
local absentBehalf, absentBehalfWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = OTHER, senderGUID = COUNCIL,
    index = 2, note = "for them", senderNo = 6,
}, COUNCIL_LIST)
T.eq(absentBehalf, false, "a council answer for someone absent at the kill is not stored")
T.eq(absentBehalfWhy, "bad", "the council cannot open a row for someone absent at the kill")
T.is_nil(free.answers[KEY1][OTHER], "that answer still writes no row")

local absentVote, absentVoteWhy = LCSession.TakeLoose(free, {
    kind = "CL_BALLOT", dropKey = KEY1, senderGUID = COUNCIL, candidate = OTHER, senderNo = 4,
}, COUNCIL_LIST)
T.eq(absentVote, false, "a ballot for someone absent at the kill is not stored")
T.eq(absentVoteWhy, "bad", "the candidate was not in the raid at the kill")
T.eq(free.ballots[KEY1][COUNCIL].candidate, WINNER, "the rejected candidate leaves the stored ballot")
T.eq(free.ballots[KEY1][COUNCIL].senderNo, 1, "the rejected candidate leaves the sender number")

-- ===== Correction, close, repeated drop key -----------------------------------------

local fixed = openState()
apply(fixed, givenEvent(2, KEY1, WINNER, HOLDER, "bis", 1))
local badCorr = {
    kind = "CL_CORRECTED", logNo = 3, generation = 1, dropKey = KEY1, winnerGUID = false,
}
local badCorrOk, badCorrWhy = LCSession.TakeOrdered(fixed, badCorr)
T.eq(badCorrOk, false, "an invalid correction is not applied")
T.eq(badCorrWhy, "skipped", "invalid content uses its log number")
T.eq(fixed.logNo, 3, "the skipped correction consumes log number 3")
T.eq(#fixed.log, 3, "the skipped correction is kept for the gap reply")
T.eq(fixed.log[3].skipped, true, "the stored copy is marked skipped")
T.eq(fixed.log[3].kind, "CL_CORRECTED", "the stored copy keeps its kind")
T.eq(LCSession.Award(fixed, KEY1).winnerGUID, WINNER, "the award winner stays the winner")
T.eq(LCSession.Award(fixed, KEY1).reason, "bis", "the award reason stays")
T.eq(LCSession.Award(fixed, KEY1).holderGUID, HOLDER, "the award holder stays")
local againOk, againWhy = LCSession.TakeOrdered(fixed, badCorr)
T.eq(againOk, true, "redelivery of the skipped number is a no-op")
T.eq(againWhy, "dup", "redelivery of the skipped number is a duplicate")
T.eq(#fixed.log, 3, "redelivery does not append")
T.eq(fixed.logNo, 3, "redelivery leaves log number 3")
apply(fixed, {
    kind = "CL_CORRECTED", logNo = 4, generation = 1, dropKey = KEY1, winnerGUID = RAIDER,
})
T.eq(fixed.logNo, 4, "log number 4 follows the skipped one")
T.eq(#fixed.log, 4, "log number 4 is appended")
T.is_nil(fixed.log[4].skipped, "the applied correction is not marked skipped")
T.eq(LCSession.Award(fixed, KEY1).winnerGUID, RAIDER, "log number 4 replaces the winner")
T.eq(LCSession.Award(fixed, KEY1).reason, "bis", "log number 4 keeps the reason")
T.eq(LCSession.Award(fixed, KEY1).holderGUID, HOLDER, "log number 4 keeps the holder")

local peer = LCSession.Blank()
local replay = LCSession.After(fixed, 0)
T.eq(#replay, 4, "the gap reply is the four ordered events")
T.eq(replay[3].skipped, true, "the gap reply still carries the skipped correction")
local peerOpen, peerOpenWhy = LCSession.TakeOrdered(peer, replay[1])
T.eq(peerOpen, true, "the peer applies the open")
T.is_nil(peerOpenWhy, "the open is a first delivery for the peer")
local peerGive, peerGiveWhy = LCSession.TakeOrdered(peer, replay[2])
T.eq(peerGive, true, "the peer applies the given")
T.is_nil(peerGiveWhy, "the given is a first delivery for the peer")
local peerSkip, peerSkipWhy = LCSession.TakeOrdered(peer, replay[3])
T.eq(peerSkip, false, "the peer does not apply the invalid correction")
T.eq(peerSkipWhy, "skipped", "the peer skips the same log number")
T.eq(peer.logNo, 3, "the peer has consumed log number 3")
T.eq(LCSession.Award(peer, KEY1).winnerGUID, WINNER, "the peer still has the first winner")
local peerFix, peerFixWhy = LCSession.TakeOrdered(peer, replay[4])
T.eq(peerFix, true, "the peer applies log number 4")
T.is_nil(peerFixWhy, "log number 4 is a first delivery for the peer")
T.eq(peer.logNo, 4, "the peer reaches log number 4")
T.eq(LCSession.Award(peer, KEY1).winnerGUID, RAIDER, "the peer applies the corrected winner")
T.eq(LCSession.Award(peer, KEY1).reason, "bis", "the peer keeps the reason")
T.eq(LCSession.Award(peer, KEY1).holderGUID, HOLDER, "the peer keeps the holder")

local function skippedCorrection(fields, label)
    local s = openState()
    apply(s, givenEvent(2, KEY1, WINNER, HOLDER, "bis", 1))
    local ev = {
        kind = "CL_CORRECTED", logNo = 3, generation = 1, dropKey = KEY1,
    }
    for k, v in pairs(fields) do ev[k] = v end
    local ok, why = LCSession.TakeOrdered(s, ev)
    T.eq(ok, false, label .. " is not applied")
    T.eq(why, "skipped", label .. " uses its log number")
    T.eq(s.logNo, 3, label .. " consumes log number 3")
    T.eq(s.log[3].skipped, true, label .. " is marked skipped")
    T.eq(LCSession.Award(s, KEY1).winnerGUID, WINNER, label .. " leaves the winner")
    T.eq(LCSession.Award(s, KEY1).reason, "bis", label .. " leaves the reason")
    T.eq(LCSession.Award(s, KEY1).holderGUID, HOLDER, label .. " leaves the holder")
end
skippedCorrection({ winnerGUID = "" }, "an empty winner")
skippedCorrection({ reason = false }, "a false reason")
skippedCorrection({ reason = "" }, "an empty reason")

local function skippedGiven(reason, label)
    local s = openState()
    local ev = givenEvent(2, KEY1, WINNER, HOLDER, reason, 1)
    local ok, why = LCSession.TakeOrdered(s, ev)
    T.eq(ok, false, label .. " is not applied")
    T.eq(why, "skipped", label .. " uses its log number")
    T.eq(s.logNo, 2, label .. " consumes log number 2")
    T.eq(s.log[2].skipped, true, label .. " is marked skipped")
    T.is_nil(LCSession.Award(s, KEY1), label .. " writes no award")
    apply(s, givenEvent(3, KEY1, WINNER, HOLDER, "bis", 1))
    T.eq(s.logNo, 3, label .. " lets log number 3 apply")
    T.eq(LCSession.Award(s, KEY1).winnerGUID, WINNER, label .. " is followed by the winner")
    T.eq(LCSession.Award(s, KEY1).reason, "bis", label .. " is followed by a real reason")
    T.eq(LCSession.Award(s, KEY1).holderGUID, HOLDER, label .. " is followed by the holder")
end
skippedGiven(false, "a given with a false reason")
skippedGiven("", "a given with an empty reason")

local omitted = openState()
apply(omitted, givenEvent(2, KEY1, WINNER, HOLDER, nil, 1))
T.eq(LCSession.Award(omitted, KEY1).winnerGUID, WINNER, "a given may omit the reason")
T.is_nil(LCSession.Award(omitted, KEY1).reason, "an omitted reason stays empty")
T.eq(LCSession.Award(omitted, KEY1).holderGUID, HOLDER, "an omitted reason still names the holder")

local ended = openState()
apply(ended, lotsEvent(2, { [KEY1] = { [WINNER] = 1 } }))
apply(ended, heldEvent(3, KEY1, HOLDER, nil))
apply(ended, givenEvent(4, KEY1, WINNER, HOLDER, "bis", 1))
apply(ended, { kind = "CL_ENDED", logNo = 5, generation = 1 })
local lateGive, lateWhy = LCSession.TakeOrdered(ended, givenEvent(6, KEY2, RAIDER, HOLDER, "os", 1))
T.eq(lateGive, false, "an award after close is not applied")
T.eq(lateWhy, "bad", "a closed log takes no new number")
T.eq(ended.logNo, 5, "the closed log keeps log number 5")
T.eq(#ended.log, 5, "the late award appends nothing")
T.eq(ended.closed, true, "the session stays closed")
T.is_nil(LCSession.Award(ended, KEY2), "the second drop stays unawarded")
T.eq(LCSession.Award(ended, KEY1).winnerGUID, WINNER, "the first award stays")
local replayGive, replayWhy = LCSession.TakeOrdered(ended, givenEvent(4, KEY1, OTHER, HOLDER, "nope", 9))
T.eq(replayGive, true, "a repeat after close is still ok")
T.eq(replayWhy, "dup", "a repeat after close is a duplicate")
T.eq(LCSession.Award(ended, KEY1).winnerGUID, WINNER, "the repeat does not replace the winner")
T.eq(ended.logNo, 5, "the repeat leaves the log number")

local doubled = LCSession.Blank()
local twice = opened(1)
twice.drops = {
    { itemID = ITEM, copy = 1 },
    { itemID = ITEM, copy = 1 },
}
apply(doubled, twice)
T.is_nil(doubled.drops[KEY2], "a repeated copy is not a second drop")
T.eq(doubled.drops[KEY1].copy, 1, "the stored drop is copy 1")
apply(doubled, givenEvent(2, KEY1, WINNER, HOLDER, "bis", 1))
apply(doubled, heldEvent(3, KEY1, HOLDER, KILL + 50))
local doubledHold = LCTrade.Rows(doubled, HOLDER)
local doubledWin = LCTrade.Rows(doubled, WINNER)
T.eq(#doubledHold.trade, 1, "one drop key is one trade row")
T.eq(doubledHold.trade[1].dropKey, KEY1, "that trade row names the drop")
T.eq(doubledHold.trade[1].winnerGUID, WINNER, "that trade row names the winner")
T.eq(#doubledWin.owed, 1, "one drop key is one owed row")
T.eq(doubledWin.owed[1].dropKey, KEY1, "that owed row names the drop")
T.eq(doubledWin.owed[1].holderGUID, HOLDER, "that owed row names the holder")

-- ===== Two roles --------------------------------------------------------------------

local function roleState(winnerGUID, holderGUID, physical, withHeld)
    local s = openState()
    apply(s, givenEvent(2, KEY1, winnerGUID, holderGUID, "bis", 1))
    if withHeld then apply(s, heldEvent(3, KEY1, physical, KILL + 50)) end
    return s
end

local function empty(rows, label)
    T.eq(#rows.trade, 0, label .. " has no trade")
    T.eq(#rows.owed, 0, label .. " has no owed")
    T.eq(#rows.notHeld, 0, label .. " has no not-held row")
end

local waiting = roleState(WINNER, HOLDER, nil, false)
empty(LCTrade.Rows(waiting, HOLDER), "holder before CL_HELD")
local owedEarly = LCTrade.Rows(waiting, WINNER)
T.eq(#owedEarly.owed, 1, "the winner is owed once the award is in")
T.eq(owedEarly.owed[1].holderGUID, HOLDER, "owed names the holder")
T.eq(owedEarly.owed[1].dropKey, KEY1, "owed names the drop")
T.eq(#owedEarly.trade, 0, "the winner has no trade duty")
empty(LCTrade.Rows(waiting, WRITER), "the distributor before CL_HELD")
empty(LCTrade.Rows(waiting, RAIDER), "a bystander before CL_HELD")

local trading = roleState(WINNER, HOLDER, HOLDER, true)
local holdRows = LCTrade.Rows(trading, HOLDER)
T.eq(#holdRows.trade, 1, "the holder trades when the physical winner matches")
T.eq(holdRows.trade[1].winnerGUID, WINNER, "the trade row names the award winner")
T.eq(holdRows.trade[1].holderGUID, HOLDER, "the trade row names the holder")
T.eq(holdRows.trade[1].deadline, KILL + 50, "the trade row keeps the deadline")
T.eq(holdRows.trade[1].dropKey, KEY1, "the trade row names the drop")
T.eq(#holdRows.owed, 0, "the holder is not owed the item")
T.eq(#holdRows.notHeld, 0, "a matching physical winner is not the not-held line")
local winRows = LCTrade.Rows(trading, WINNER)
T.eq(#winRows.owed, 1, "the winner is owed after CL_HELD too")
T.eq(winRows.owed[1].holderGUID, HOLDER, "owed still names the holder, not the distributor")
T.eq(#winRows.trade, 0, "the winner does not trade")
empty(LCTrade.Rows(trading, WRITER), "a separate distributor has neither")

local missed = roleState(WINNER, HOLDER, OTHER, true)
local missedHold = LCTrade.Rows(missed, HOLDER)
T.eq(#missedHold.trade, 0, "a different physical winner creates no trade duty")
T.eq(#missedHold.notHeld, 1, "a different physical winner is not held")
T.eq(missedHold.notHeld[1].playerGUID, OTHER, "the not-held row names the physical winner")
T.eq(missedHold.notHeld[1].holderGUID, HOLDER, "the not-held row names the holder")
T.eq(#LCTrade.Rows(missed, WINNER).owed, 1, "the winner is still owed when the holder does not have it")
empty(LCTrade.Rows(missed, WRITER), "the distributor still has neither")

local selfAward = roleState(HOLDER, HOLDER, HOLDER, true)
empty(LCTrade.Rows(selfAward, HOLDER), "winner and holder are the same client")
empty(LCTrade.Rows(selfAward, WRITER), "the distributor has neither when the winner holds it")

local writerHolds = roleState(WINNER, WRITER, WRITER, true)
local both = LCTrade.Rows(writerHolds, WRITER)
T.eq(#both.trade, 1, "a distributor who is the holder still trades")
T.eq(both.trade[1].winnerGUID, WINNER, "that trade names the winner")
T.eq(#both.owed, 0, "the holder-distributor is not owed")
T.eq(#LCTrade.Rows(writerHolds, WINNER).owed, 1, "the winner is owed the holder-distributor")

T.eq(#KARTTEST.sent, sentBefore, "the session log sends nothing")
T.eq(#KARTTEST.timers, timersBefore, "the session log schedules nothing")
