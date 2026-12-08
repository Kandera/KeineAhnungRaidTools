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
T.eq(aheadOk, false, "a skipped log number is not applied")
T.eq(aheadWhy, "gap", "a skipped log number is a gap")
T.eq(state.logNo, 9, "a gap leaves the log number")
T.eq(#state.log, 9, "a gap appends nothing")

local oldGen = heldEvent(10, KEY2, HOLDER, nil, 1)
local oldOk, oldWhy = LCSession.TakeOrdered(state, oldGen)
T.eq(oldOk, false, "an old generation is not applied")
T.eq(oldWhy, "generation", "an old generation is discarded")
T.eq(state.logNo, 9, "a discarded generation leaves the log number")
T.is_nil(LCSession.Held(state, KEY2), "a discarded generation writes no held record")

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
rejected({ kind = "CL_OPENED", logNo = 1, sessionId = "sess-1" }, "open without drops")
rejected({ kind = "CL_ANSWER", logNo = 1, generation = 1 }, "a free event is not ordered")

local second = openState()
local sameOpen, sameOpenWhy = LCSession.TakeOrdered(second, opened(2))
T.eq(sameOpen, true, "opening the same session again is ok")
T.eq(sameOpenWhy, "dup", "opening the same session again changes nothing")
T.eq(second.logNo, 1, "the repeated open does not take the next log number")
T.eq(second.writer, WRITER, "the repeated open keeps the writer")
local otherOpen, otherWhy = LCSession.TakeOrdered(second, opened(2, "sess-2"))
T.eq(otherOpen, false, "a different session is not applied")
T.eq(otherWhy, "bad", "a different session does not reset this log")
T.eq(second.sessionId, "sess-1", "the session id stays")
T.eq(second.logNo, 1, "the rejected session leaves the log number")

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
    index = 3, note = "tmog", senderNo = 1,
}, "the raider's own answer")
T.eq(free.answers[KEY1][RAIDER].index, 3, "the answer index is stored")
T.eq(free.answers[KEY1][RAIDER].note, "tmog", "the answer note is stored")
T.eq(free.answers[KEY1][RAIDER].senderNo, 1, "the answer sender number is stored")

local older, olderWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = RAIDER,
    index = 1, note = "late", senderNo = 1,
}, COUNCIL_LIST)
T.eq(older, false, "the same sender number is not stored")
T.eq(olderWhy, "old", "the same sender number is discarded")
T.eq(free.answers[KEY1][RAIDER].index, 3, "the older answer leaves the index")

local behalf, behalfWhy = LCSession.TakeLoose(free, {
    kind = "CL_ANSWER", dropKey = KEY1, playerGUID = RAIDER, senderGUID = COUNCIL,
    index = 4, note = "council", senderNo = 2,
}, COUNCIL_LIST)
T.eq(behalf, true, "a council member answers for the raider")
T.is_nil(behalfWhy, "that answer is a first higher number")
T.eq(free.answers[KEY1][RAIDER].index, 4, "the higher sender number replaces the index")
T.eq(free.answers[KEY1][RAIDER].senderGUID, COUNCIL, "the stored answer names the council sender")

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
