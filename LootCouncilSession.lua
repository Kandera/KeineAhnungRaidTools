local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCSession = KART.LCSession or {}
local LCSession = KART.LCSession

-- Letters, not bytes. The vote box stops here. A longer note on the wire
-- is cut to the same count. EditBox:SetMaxLetters is EditBox.lua:297.
LCSession.NOTE_MAX = 120

-- Ordered session log, plus the free last-write rows.
-- Write and Load use the account saved variable. No frames and no sends.
-- Load drops a session four hours old or older, and a waiting kill three
-- hours old or older. The switch off does not write, load, or delete.
-- A gap is an outcome only.

local ORDERED = {
    CL_OPENED = true,
    CL_LOTS = true,
    CL_HELD = true,
    CL_GIVEN = true,
    CL_TAKEN_BACK = true,
    CL_CORRECTED = true,
    CL_WRITER = true,
    CL_ENDED = true,
}

-- Content may be skipped. The two events that carry the sequence may not.
local CONTENT = {
    CL_LOTS = true,
    CL_HELD = true,
    CL_GIVEN = true,
    CL_TAKEN_BACK = true,
    CL_CORRECTED = true,
    CL_ENDED = true,
}

-- ===== Plain values -----------------------------------------------------------------

local function IsInteger(n)
    return type(n) == "number" and n % 1 == 0
end

local function Guid(value)
    if type(value) == "string" and value ~= "" then return value end
    return nil
end

-- WithinBounds walks the envelope from depth 1 and stops past 8. The saved
-- state holds that same body one level deeper, under the log, so Write keeps
-- a table at depth 9. Past that the save aborts. An empty table would look
-- like a real session with no fields.
local COPY_DEPTH = 9
local tooDeep = false

local function CopyPlain(value, depth)
    if type(value) ~= "table" then return value end
    if depth > COPY_DEPTH then
        tooDeep = true
        return nil
    end
    local out = {}
    for k, v in pairs(value) do
        if type(v) == "table" then
            local child = CopyPlain(v, depth + 1)
            if tooDeep then return nil end
            out[k] = child
        elseif type(v) ~= "function" and type(v) ~= "userdata" then
            out[k] = v
        end
    end
    return out
end

local function SenderNo(ev)
    if IsInteger(ev.senderNo) and ev.senderNo >= 0 then return ev.senderNo end
    return nil
end

-- ===== Blank, key, replay -----------------------------------------------------------

function LCSession.Blank()
    return {
        sessionId = nil,
        encounter = nil,
        killedAt = nil,
        drops = {},
        raid = {},
        sheetHash = nil,
        writer = nil,
        generation = 0,
        logNo = 0,
        closed = false,
        log = {},
        answers = {},
        ballots = {},
        loadouts = {},
    }
end

function LCSession.DropKey(itemID, copy, encounterID, killedAt)
    if not IsInteger(itemID) or not IsInteger(copy) then return nil end
    if not IsInteger(encounterID) or not IsInteger(killedAt) then return nil end
    return "k" .. itemID .. "c" .. copy .. "e" .. encounterID .. "t" .. killedAt
end

-- Events whose logNo is strictly greater. The log lives on the state.
function LCSession.After(state, logNo)
    local log = state
    if type(state) == "table" and type(state.log) == "table" then log = state.log end
    local out = {}
    if type(log) ~= "table" then return out end
    local floor = IsInteger(logNo) and logNo or 0
    for i = 1, #log do
        local ev = log[i]
        if type(ev) == "table" and IsInteger(ev.logNo) and ev.logNo > floor then
            out[#out + 1] = ev
        end
    end
    return out
end

-- ===== Views over the ordered log ---------------------------------------------------
-- The numbers, the award and the held record are the log read back. They are not
-- a second store. CL_HELD never rewrites the holder named by CL_GIVEN.

function LCSession.Lots(state)
    local lots
    local log = state and state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.kind == "CL_LOTS" and type(ev.lots) == "table" then
            lots = ev.lots
        elseif not ev.skipped and ev.kind == "CL_OPENED" and type(ev.lots) == "table" then
            lots = ev.lots
        end
    end
    return lots
end

function LCSession.Award(state, dropKey)
    if not state or not state.drops or not state.drops[dropKey] then return nil end
    local award
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.dropKey == dropKey then
            if ev.kind == "CL_GIVEN" then
                award = {
                    winnerGUID = ev.winnerGUID,
                    reason = ev.reason,
                    answer = ev.answer,
                    awardedBy = ev.awardedBy,
                    holderGUID = ev.holderGUID,
                }
            elseif ev.kind == "CL_TAKEN_BACK" then
                award = nil
            elseif ev.kind == "CL_CORRECTED" and award then
                local winner = Guid(ev.winnerGUID)
                if winner then award.winnerGUID = winner end
                -- A missing or empty reason clears the previous one.
                -- A non-empty string replaces it. false never reaches here.
                if ev.reason == nil or ev.reason == "" then
                    award.reason = nil
                else
                    local reason = Guid(ev.reason)
                    if reason then award.reason = reason end
                end
            end
        end
    end
    return award
end

function LCSession.Held(state, dropKey)
    if not state or not state.drops or not state.drops[dropKey] then return nil end
    local held
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.kind == "CL_HELD" and ev.dropKey == dropKey then
            held = { playerGUID = ev.playerGUID, deadline = ev.deadline }
        end
    end
    return held
end

-- ===== Ordered events ---------------------------------------------------------------

local function OrderedShape(ev)
    return type(ev) == "table" and type(ev.kind) == "string"
        and IsInteger(ev.logNo) and ev.logNo >= 1
end

-- Same session opened again is a duplicate before the gap check, and does not reset.
-- A different session is rejected before the log number, so logNo 1 is not a duplicate.
-- The next kill waits outside this reducer.
local function Sequence(state, ev)
    if ev.kind == "CL_OPENED" and state.sessionId then
        if state.sessionId == ev.sessionId then return "dup" end
        return "bad"
    end
    if ev.logNo <= state.logNo then return "dup" end
    if ev.logNo > state.logNo + 1 then return "gap" end
    return nil
end

local function GenerationFits(state, ev)
    if ev.kind == "CL_OPENED" then return true end
    if not IsInteger(ev.generation) then return false end
    if ev.kind == "CL_WRITER" then return ev.generation == state.generation + 1 end
    return ev.generation == state.generation
end

local function OpenIsValid(state, ev)
    if type(ev.drops) ~= "table" then return false end
    if not Guid(ev.sessionId) or not Guid(ev.writer) then return false end
    if not IsInteger(ev.encounter) or not IsInteger(ev.killedAt) then return false end
    if state.sessionId and state.sessionId ~= ev.sessionId then return false end
    return true
end

-- CL_GIVEN only. Absent is allowed. A present reason is a non-empty string.
-- A correction is CorrectionOk: "" clears, and only together with a winner.
local function ReasonOk(reason)
    if reason == nil then return true end
    return Guid(reason) ~= nil
end

-- A correction names a new winner, a new reason, or both. An empty reason
-- is an explicit clear and still needs a winner. false is not that clear.
local function CorrectionOk(ev)
    if not Guid(ev.dropKey) then return false end
    if ev.winnerGUID ~= nil and not Guid(ev.winnerGUID) then return false end
    local reason = ev.reason
    if reason ~= nil and reason ~= "" and not Guid(reason) then return false end
    if not Guid(ev.winnerGUID) and not Guid(reason) then return false end
    return true
end

local function AcceptOrdered(state, ev)
    local kind = ev.kind
    if not ORDERED[kind] then return false end
    if kind ~= "CL_OPENED" and not state.sessionId then return false end
    if kind == "CL_OPENED" then return OpenIsValid(state, ev) end
    if kind == "CL_LOTS" then return type(ev.lots) == "table" end
    if kind == "CL_WRITER" then return Guid(ev.writer) ~= nil end
    if kind == "CL_ENDED" then return true end
    if kind == "CL_HELD" then
        return Guid(ev.dropKey) ~= nil and Guid(ev.playerGUID) ~= nil
            and (ev.deadline == nil or IsInteger(ev.deadline))
    end
    if kind == "CL_GIVEN" then
        return Guid(ev.dropKey) ~= nil and Guid(ev.winnerGUID) ~= nil and Guid(ev.holderGUID) ~= nil
            and ReasonOk(ev.reason)
    end
    if kind == "CL_TAKEN_BACK" then return Guid(ev.dropKey) ~= nil end
    if kind == "CL_CORRECTED" then return CorrectionOk(ev) end
    return false
end

local function FillOpen(state, ev)
    state.sessionId = ev.sessionId
    state.encounter = ev.encounter
    state.killedAt = ev.killedAt
    state.sheetHash = type(ev.sheetHash) == "string" and ev.sheetHash or nil
    state.writer = ev.writer
    state.generation = IsInteger(ev.generation) and ev.generation or 1
    state.closed = false
    state.drops = {}
    state.raid = {}
    for i = 1, #ev.drops do
        local drop = ev.drops[i]
        if type(drop) == "table" then
            local key
            if IsInteger(drop.itemID) and IsInteger(drop.copy) then
                key = LCSession.DropKey(drop.itemID, drop.copy, ev.encounter, ev.killedAt)
            end
            if type(key) ~= "string" then key = drop.dropKey end
            if type(key) == "string" and key ~= "" then
                local row = {
                    key = key,
                    itemID = drop.itemID,
                    copy = drop.copy,
                    encounterID = ev.encounter,
                    killedAt = ev.killedAt,
                }
                -- Optional. MatchDrop uses it after a reload; a missing id
                -- falls back to the key, which is item, copy, and kill.
                if type(drop.lootListID) == "number" then row.lootListID = drop.lootListID end
                -- The full drop string, bonus ids included. FindBag matches this,
                -- not the base link GetItemInfo returns for the item id.
                if type(drop.link) == "string" and drop.link ~= "" then row.link = drop.link end
                state.drops[key] = row
            end
        end
    end
    if type(ev.raid) == "table" then
        for i = 1, #ev.raid do
            local guid = ev.raid[i]
            if type(guid) == "string" and guid ~= "" then state.raid[guid] = true end
        end
    end
end

local function Remember(state, ev, skipped)
    local copy = CopyPlain(ev, 1)
    if skipped then
        copy.skipped = true
    else
        copy.skipped = nil
    end
    state.log[#state.log + 1] = copy
    state.logNo = ev.logNo
end

local function CommitOrdered(state, ev)
    if ev.kind == "CL_OPENED" then
        FillOpen(state, ev)
    elseif ev.kind == "CL_WRITER" then
        state.writer = ev.writer
        state.generation = ev.generation
    elseif ev.kind == "CL_ENDED" then
        state.closed = true
    end
    Remember(state, ev, false)
end

-- An open session has one writer, and that writer also sends CL_WRITER.
-- An empty log has no writer yet: CL_OPENED is sent by the writer it names.
-- A closed log takes no new CL_OPENED. Sequence rejects every new sessionId
-- as "bad". The caller passes a fresh Blank() for the next session (Stufe 2).
-- OnAsk is the same writer rule for a whisper. The pen-race test checks both.
local function SenderOk(state, ev, senderGUID)
    local sender = Guid(senderGUID)
    if not sender then return false end
    if state.sessionId and not state.closed then return sender == state.writer end
    return sender == Guid(ev.writer)
end

-- R1. TakeOrdered takes the sender. An open session accepts only state.writer,
--     including CL_WRITER, the click that hands that writer on. An empty log
--     accepts only CL_OPENED sent by the writer it names. A closed log takes
--     no new CL_OPENED: Sequence rejects every new sessionId as "bad", and
--     the caller passes a fresh Blank() (routing in Stufe 2).
--     A wrong sender returns "sender" and changes nothing.
-- R2. CL_OPENED and CL_WRITER are never skipped. Bad content is "bad" and
--     leaves the log number.
-- R3. With no open session, every other kind is "bad" and leaves the log number.
-- R4. "skipped" consumes a number only for CL_LOTS, CL_HELD, CL_GIVEN,
--     CL_TAKEN_BACK, CL_CORRECTED and CL_ENDED, from that writer, while open.
--     A CL_CORRECTED that names a winner and omits the reason, or sends "",
--     is applied, and Award clears the previous reason. An empty reason
--     with no winner is the skip.
function LCSession.TakeOrdered(state, ev, senderGUID)
    if type(state) ~= "table" or not OrderedShape(ev) then return false, "bad" end
    local seq = Sequence(state, ev)
    if seq == "dup" then return true, "dup" end
    if seq == "bad" then return false, "bad" end
    if (not state.sessionId or state.closed) and ev.kind ~= "CL_OPENED" then
        return false, "bad"
    end
    -- Reviewed: the gap check stays before the sender check, so a missed CL_WRITER is a gap on the new writer's first event; foreign junk can cost one extra CL_GAP.
    if seq == "gap" then return false, "gap" end
    if not ORDERED[ev.kind] then return false, "bad" end
    if not SenderOk(state, ev, senderGUID) then return false, "sender" end
    if not GenerationFits(state, ev) then return false, "generation" end
    if not AcceptOrdered(state, ev) then
        if state.sessionId and not state.closed and CONTENT[ev.kind] then
            Remember(state, ev, true)
            return false, "skipped"
        end
        return false, "bad"
    end
    CommitOrdered(state, ev)
    return true
end

-- ===== Free events ------------------------------------------------------------------

local function InCouncil(council, guid)
    if not guid or type(council) ~= "table" then return false end
    if council[guid] == true then return true end
    for i = 1, #council do
        if council[i] == guid then return true end
    end
    return false
end

-- One pass over lead bytes. There is no utf8 library.
-- string.byte is Core/Lua/string.lua:26. string.sub is string.lua:169.
local function ClipNote(text)
    local cap = LCSession.NOTE_MAX
    if type(text) ~= "string" or text == "" then return text end
    if type(cap) ~= "number" or cap < 1 then return text end
    local n, i, last = 0, 1, 0
    while i <= #text and n < cap do
        local b = text:byte(i)
        local w = 1
        if b >= 240 then w = 4
        elseif b >= 224 then w = 3
        elseif b >= 192 then w = 2
        end
        if i + w - 1 > #text then break end
        last = i + w - 1
        i = last + 1
        n = n + 1
    end
    if i > #text then return text end
    return text:sub(1, last)
end

local function TakeAnswer(state, ev, council)
    local dropKey = Guid(ev.dropKey)
    local playerGUID = Guid(ev.playerGUID)
    local senderGUID = Guid(ev.senderGUID)
    local senderNo = SenderNo(ev)
    if not dropKey or not state.drops[dropKey] or not playerGUID or not senderGUID or not senderNo then
        return false, "bad"
    end
    if not state.raid or not state.raid[playerGUID] then return false, "bad" end
    if senderGUID ~= playerGUID and not InCouncil(council, senderGUID) then
        return false, "foreign"
    end
    local byDrop = state.answers[dropKey]
    local row = byDrop and byDrop[playerGUID]
    -- Reviewed: the last arrived answer wins across senders; their numbers are not comparable.
    local seen = row and row.senderNos
    if seen and seen[senderGUID] and seen[senderGUID] >= senderNo then return false, "old" end
    if not seen then seen = {} end
    seen[senderGUID] = senderNo
    if not byDrop then
        byDrop = {}
        state.answers[dropKey] = byDrop
    end
    byDrop[playerGUID] = {
        index = ev.index,
        note = ClipNote(ev.note),
        senderNo = senderNo,
        senderGUID = senderGUID,
        senderNos = seen,
    }
    return true
end

-- A raid is forty people. A longer set is not a ballot.
local MAX_PICKS = 40

-- picks is the voter's whole set for the drop: empty takes every vote back,
-- and a later set replaces an earlier one that was lost. A plain array of
-- raid GUIDs; a repeat counts once. nil means the set does not read.
local function PickList(state, picks)
    if type(picks) ~= "table" then return nil end
    local n = #picks
    if n > MAX_PICKS then return nil end
    local count = 0
    for _ in pairs(picks) do count = count + 1 end
    if count ~= n then return nil end
    local list, seen = {}, {}
    for i = 1, n do
        local guid = Guid(picks[i])
        if not guid or not state.raid or not state.raid[guid] then return nil end
        if not seen[guid] then
            seen[guid] = true
            list[#list + 1] = guid
        end
    end
    return list
end

-- cleared is the take-back of every vote. It is its own flag because an empty
-- picks table may not survive the CBOR round trip. With it, picks is absent
-- or an empty table, and there is no candidate.
local function ClearedBallot(ev)
    if ev.candidate ~= nil then return nil end
    if ev.picks ~= nil and (type(ev.picks) ~= "table" or next(ev.picks) ~= nil) then return nil end
    return {}
end

-- The candidate, or the pick list. Neither when the ballot does not read.
local function BallotChoice(state, ev, rules)
    if ev.cleared ~= nil then
        if ev.cleared ~= true then return nil end
        return nil, ClearedBallot(ev)
    end
    if ev.picks == nil then
        local candidate = Guid(ev.candidate)
        if not candidate or not state.raid or not state.raid[candidate] then return nil end
        return candidate, nil
    end
    if ev.candidate ~= nil then return nil end
    local list = PickList(state, ev.picks)
    if not list then return nil end
    if #list > 1 and not (type(rules) == "table" and rules.multiVote == true) then return nil end
    return nil, list
end

-- One candidate travels as candidate, the shape every ballot had before the
-- rules. Zero or several travel as picks. Several need the multiVote rule.
-- allVote lets anyone the open event listed vote; otherwise the council list.
local function TakeBallot(state, ev, council, rules)
    local dropKey = Guid(ev.dropKey)
    local senderGUID = Guid(ev.senderGUID)
    local senderNo = SenderNo(ev)
    if not dropKey or not state.drops[dropKey] or not senderGUID or not senderNo then
        return false, "bad"
    end
    local candidate, list = BallotChoice(state, ev, rules)
    if not candidate and not list then return false, "bad" end
    -- The row is the sender's own ballot. The candidate may be someone else.
    if ev.playerGUID ~= nil and ev.playerGUID ~= senderGUID then return false, "self" end
    local anyone = type(rules) == "table" and rules.allVote == true
        and state.raid and state.raid[senderGUID] == true
    if not anyone and not InCouncil(council, senderGUID) then return false, "foreign" end
    local byDrop = state.ballots[dropKey]
    local row = byDrop and byDrop[senderGUID]
    if row and row.senderNo >= senderNo then return false, "old" end
    if not byDrop then
        byDrop = {}
        state.ballots[dropKey] = byDrop
    end
    if list then
        byDrop[senderGUID] = { picks = list, senderNo = senderNo }
    else
        byDrop[senderGUID] = { candidate = candidate, senderNo = senderNo }
    end
    return true
end

-- The candidates one ballot row names, as a fresh list.
function LCSession.BallotPicks(row)
    local out = {}
    if type(row) ~= "table" then return out end
    if type(row.picks) == "table" then
        for i = 1, #row.picks do
            if Guid(row.picks[i]) then out[#out + 1] = row.picks[i] end
        end
    elseif Guid(row.candidate) then
        out[1] = row.candidate
    end
    return out
end

function LCSession.BallotHas(row, guid)
    if type(row) ~= "table" or not Guid(guid) then return false end
    if row.candidate == guid then return true end
    if type(row.picks) ~= "table" then return false end
    for i = 1, #row.picks do
        if row.picks[i] == guid then return true end
    end
    return false
end

local function TakeGear(state, ev)
    local playerGUID = Guid(ev.playerGUID)
    local senderGUID = Guid(ev.senderGUID)
    local senderNo = SenderNo(ev)
    if not playerGUID or not senderGUID or not senderNo then return false, "bad" end
    if senderGUID ~= playerGUID then return false, "self" end
    local row = state.loadouts[playerGUID]
    if row and row.senderNo >= senderNo then return false, "old" end
    state.loadouts[playerGUID] = {
        spec = ev.spec,
        tier = ev.tier,
        gear = type(ev.gear) == "table" and CopyPlain(ev.gear, 1) or nil,
        sim = ev.sim,
        senderNo = senderNo,
    }
    return true
end

-- rules is the session's rule set (LC.RulesFromHash). nil is every rule off.
function LCSession.TakeLoose(state, ev, council, rules)
    if type(state) ~= "table" or type(ev) ~= "table" or type(ev.kind) ~= "string" then
        return false, "bad"
    end
    if not state.sessionId then return false, "bad" end
    if ev.kind == "CL_ANSWER" then return TakeAnswer(state, ev, council) end
    if ev.kind == "CL_BALLOT" then return TakeBallot(state, ev, council, rules) end
    if ev.kind == "CL_GEAR" then return TakeGear(state, ev) end
    return false, "bad"
end

-- ===== Account saved variable --------------------------------------------------------
-- KART_LCSession is account-wide. The character GUID is the key inside it.
-- The global stays nil until the client fills it, so nothing here reads it at load.
-- Schema 1 is the first shape. Load leaves an unknown shape where it is.
-- carry is an additive field of schema 1: a reader without it ignores it, and
-- Load keeps only entries that pass CarryEntry.

local SCHEMA = 1
-- Four hours is the trade window (Max, 2026-12-08). Three hours is the queue
-- TTL, the same bound Prune uses. GetServerTime is SystemTimeDocumentation.lua:14.
local TRADE = 14400
LCSession.TRADE_SECONDS = TRADE
local QUEUE_TTL = 3 * 3600

LCSession.diag = { abandoned = 0 }

-- A held copy is tradable until four hours after its own kill.
function LCSession.TradeOpen(killedAt, now)
    if type(killedAt) ~= "number" or type(now) ~= "number" then return false end
    return now < killedAt + TRADE
end

local function CouncilOn()
    return KART_Settings and KART_Settings.kartCouncilActive == true
end

local function PlayerGUID()
    local guid = UnitGUID("player")
    if type(guid) == "string" and guid ~= "" then return guid end
    return nil
end

local function Saved()
    if type(KART_LCSession) ~= "table" or KART_LCSession.schemaVersion ~= SCHEMA then return nil end
    if type(KART_LCSession.byGuid) ~= "table" then return nil end
    return KART_LCSession
end

local function HasSession(state)
    return type(state) == "table" and type(state.sessionId) == "string" and state.sessionId ~= ""
end

local function HasQueue(queue)
    return type(queue) == "table" and #queue > 0
end

-- Drops only this character. An unknown shape is not ours to rewrite, and a
-- missing table is not created: the off path must not leave a shell behind.
function LCSession.Forget()
    local saved = Saved()
    if not saved then return end
    local guid = PlayerGUID()
    if not guid then return end
    saved.byGuid[guid] = nil
end

local function Ensure()
    local saved = KART_LCSession
    if type(saved) ~= "table" or saved.schemaVersion ~= SCHEMA or type(saved.byGuid) ~= "table" then
        KART_LCSession = { schemaVersion = SCHEMA, byGuid = {} }
        return KART_LCSession
    end
    return saved
end

-- A missing kill time cannot be shown to sit inside the window, so it goes too.
local function FreshSession(state, now)
    if type(state) ~= "table" then return nil end
    if type(state.sessionId) ~= "string" or state.sessionId == "" then return nil end
    local at = state.killedAt
    if type(at) ~= "number" then return nil end
    if now >= at + TRADE then return nil end
    return state
end

local function FreshQueue(queue, now)
    if type(queue) ~= "table" then return nil end
    local out = {}
    for i = 1, #queue do
        local kill = queue[i]
        local at = type(kill) == "table" and kill.killedAt
        if type(kill) == "table" and type(at) == "number" and type(kill.encounterID) == "number"
            and now < at + QUEUE_TTL then
            out[#out + 1] = kill
        end
    end
    if #out == 0 then return nil end
    return out
end

-- One untraded award from an earlier session. Only what the trade path reads.
local function CarryEntry(entry, now)
    if type(entry) ~= "table" then return nil end
    if not Guid(entry.dropKey) or not Guid(entry.sessionId) then return nil end
    if not Guid(entry.winnerGUID) or not Guid(entry.holderGUID) then return nil end
    if type(entry.itemID) ~= "number" then return nil end
    if not LCSession.TradeOpen(entry.killedAt, now) then return nil end
    return {
        dropKey = entry.dropKey,
        sessionId = entry.sessionId,
        killedAt = entry.killedAt,
        itemID = entry.itemID,
        link = Guid(entry.link),
        winnerGUID = entry.winnerGUID,
        holderGUID = entry.holderGUID,
        deadline = type(entry.deadline) == "number" and entry.deadline or nil,
    }
end

-- A handed entry is not stored, and neither is one of the stored session.
local function FreshCarry(carry, now, skipId)
    if type(carry) ~= "table" then return nil end
    local out = {}
    for i = 1, #carry do
        local entry = carry[i]
        if type(entry) == "table" and entry.handed ~= entry.winnerGUID and entry.sessionId ~= skipId then
            local kept = CarryEntry(entry, now)
            if kept then out[#out + 1] = kept end
        end
    end
    if #out == 0 then return nil end
    return out
end

function LCSession.Write(state, queue, carry)
    tooDeep = false
    if not CouncilOn() then return end
    -- A running test must not be stored. The parked session is not the test,
    -- so a logout can still keep that closed session and its trade lines.
    local test = KART.LCTest
    local active = test and test.Active and test.Active() == true
    local liveId = active and test.TestId and test.TestId()
    local isTest = type(state) == "table" and (
        state.test == true
        or (type(liveId) == "string" and state.sessionId == liveId)
    )
    if isTest then state = nil end
    local guid = PlayerGUID()
    if not guid then return end
    local skipId = HasSession(state) and state.sessionId or nil
    local carryCopy = FreshCarry(carry, GetServerTime(), skipId)
    if not HasSession(state) and not HasQueue(queue) and not carryCopy then
        if active or isTest then return end
        LCSession.Forget()
        return
    end
    local sessionCopy = HasSession(state) and CopyPlain(state, 1) or nil
    local queueCopy = HasQueue(queue) and CopyPlain(queue, 1) or nil
    if tooDeep then
        tooDeep = false
        LCSession.diag.abandoned = LCSession.diag.abandoned + 1
        return
    end
    local saved = Ensure()
    saved.byGuid[guid] = {
        session = sessionCopy,
        queue = queueCopy,
        carry = carryCopy,
    }
end

function LCSession.Load()
    tooDeep = false
    if not CouncilOn() then return nil end
    local saved = Saved()
    if not saved then return nil end
    local guid = PlayerGUID()
    local row = guid and saved.byGuid[guid]
    if type(row) ~= "table" then return nil end
    local session = type(row.session) == "table" and CopyPlain(row.session, 1) or nil
    local queue
    if not tooDeep and type(row.queue) == "table" then queue = CopyPlain(row.queue, 1) end
    if tooDeep then
        tooDeep = false
        return nil
    end
    local now = GetServerTime()
    session = FreshSession(session, now)
    queue = FreshQueue(queue, now)
    local carry = FreshCarry(row.carry, now, session and session.sessionId)
    if not session and not queue and not carry then
        LCSession.Forget()
        return nil
    end
    return session, queue, carry
end
