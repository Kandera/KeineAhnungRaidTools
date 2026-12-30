local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LC = KART.LC or {}
local LC = KART.LC
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")
local Identity = KASC.Identity
local AceComm = LibStub("AceComm-3.0")

-- Two clients on one session log.
-- The reducer stays in LootCouncilSession. This file routes each event to its own
-- session, checks CL_OPENED against the published sheet, and asks the writer for a hole.
-- The session and the gap question use AceComm prefix KARTCL. Bulk uses KARTCLB.
-- The payload is the envelope: SerializeCBOR, Deflate at OptimizeForSize, then
-- URL-safe Base64. A failed send is the fourth callback argument false. It leaves
-- again after 0.5, 1.5 and 4 seconds, then it is dropped and counted.
-- While comms are restricted, ordered broadcasts and a due retry wait in the order
-- they were created and leave when KASC releases its hold. A gap question is not
-- retried and is not queued. A send that does not leave clears the ask lock.
-- Prefixes KARTCL and KARTCLB, and the hidden login frame, register only while
-- the switch is on. The sheet still arrives on KASC, which loads with the addon,
-- so a client that is off stores the sheet and registers no council traffic.
-- The hidden frame restores the saved session on login and on a UI reload,
-- and writes it on PLAYER_LOGOUT. That restore does not ask, does not send
-- LC_ACTIVE, and does not answer HELLO. A waiting kill may open its session
-- three seconds later (LCLoot.Start).

local PREFIX = "KARTCL"
local BULK = "KARTCLB"
local PROTO = 1
local ASK_PAUSE = 5
local RETRY_AFTER = { 0.5, 1.5, 4 }

-- Last write wins. Not ordered, not retried, and not held across a restriction.
-- An own answer under a restriction leaves later from its row (LC.SendFree).
local FREE = { CL_ANSWER = true, CL_BALLOT = true, CL_GEAR = true }

-- CL_REPORT and CL_ASK are not ordered and not stored. A failure does not
-- retry them and a restriction does not queue them. CL_ASK is the council
-- click. The writer turns it into CL_GIVEN, CL_CORRECTED, or CL_TAKEN_BACK.
local function Ephemeral(kind)
    return FREE[kind] or kind == "CL_REPORT" or kind == "CL_ASK"
end

local sheet = { council = false, distributor = nil }
local geared = {}
local hooksOn = false
local sessions = {}
local currentId = nil
local askedAt = {}
local openGaps = {}
local repliedAt = {}
local held = {}
local notedVersion = {}
local timerEpoch = 0
local nextSeq = 0

LC.diag = { sent = 0, retried = 0, dropped = 0, gapRequested = 0 }

local FlagOn = LCSession.CouncilOn

-- A test session drives the same send and receive path without writing the flag
-- and without registering a prefix. SyncBound, login, and logout stay on FlagOn.
local function TestDriving()
    local test = KART.LCTest
    return test ~= nil and test.Driving ~= nil and test.Driving() == true
end

local function CouncilOn()
    return FlagOn() or TestDriving()
end

function LC.ViewOn()
    return CouncilOn()
end

local function Guid(value)
    if type(value) == "string" and value ~= "" then return value end
    return nil
end

-- UnitName omits the realm for a same-realm unit and names it for a cross-realm one.
-- docs/BAUSTEINE.md has no whisper-target helper, so this stays local.
local function WhisperDest(unit)
    if not unit then return nil end
    local name, realm = UnitName(unit)
    if KAUtil.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    if KAUtil.IsSecret(realm) or type(realm) ~= "string" then realm = "" end
    if realm ~= "" then return name .. "-" .. realm end
    return name
end

local function OptionalString(value)
    return value == nil or type(value) == "string"
end

-- Retail DeserializeCBOR walks much deeper than this. The council bound stays
-- the Stufe 2 limit: depth 8, 256 entries in one table, and only string, number,
-- boolean, or table. The walk runs only while the switch is on.
local MAX_DEPTH = 8
local MAX_ENTRIES = 256

local function AllowedValue(value)
    local kind = type(value)
    return kind == "string" or kind == "number" or kind == "boolean" or kind == "table"
end

local function WithinBounds(value, depth)
    if type(value) ~= "table" then return AllowedValue(value) end
    if depth > MAX_DEPTH then return false end
    local count = 0
    for key, item in pairs(value) do
        count = count + 1
        if count > MAX_ENTRIES then return false end
        if not AllowedValue(key) or not AllowedValue(item) then return false end
        if type(key) == "table" and not WithinBounds(key, depth + 1) then return false end
        if type(item) == "table" and not WithinBounds(item, depth + 1) then return false end
    end
    return true
end

local function CopyBody(body)
    if type(body) ~= "table" then return body end
    local copy = {}
    for k, v in pairs(body) do copy[k] = v end
    return copy
end

-- ===== Envelope -----------------------------------------------------------------------
-- A bad payload returns nil. A readable envelope whose proto is not 1 comes back
-- with the reason "version": one notice per sender, then the message is dropped.
-- Decode never raises into the handler.

local function DecodeText(text)
    if type(text) ~= "string" or text == "" then return nil end
    local raw = C_EncodingUtil.DecodeBase64(text, Enum.Base64Variant.StandardUrlSafe)
    if type(raw) ~= "string" then return nil end
    local plain = C_EncodingUtil.DecompressString(raw, Enum.CompressionMethod.Deflate)
    if type(plain) ~= "string" then return nil end
    local value = C_EncodingUtil.DeserializeCBOR(plain)
    if type(value) ~= "table" then return nil end
    if CouncilOn() and not WithinBounds(value, 1) then return nil end
    if type(value.proto) ~= "number" then return nil end
    if type(value.kind) ~= "string" or value.kind == "" then return nil end
    if not OptionalString(value.dest) or not OptionalString(value.scope) then return nil end
    if not OptionalString(value.sender) or type(value.body) ~= "table" then return nil end
    if value.proto ~= PROTO then return value, "version" end
    return value
end

function LC.Encode(kind, body, author, dest)
    local envelope = {
        proto = PROTO,
        kind = kind,
        dest = dest,
        scope = "council",
        sender = author,
        body = body,
    }
    local packed = C_EncodingUtil.SerializeCBOR(envelope)
    local compressed = C_EncodingUtil.CompressString(
        packed, Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize)
    return C_EncodingUtil.EncodeBase64(compressed, Enum.Base64Variant.StandardUrlSafe)
end

function LC.Decode(text)
    local ok, env, why = pcall(DecodeText, text)
    if not ok or why == "version" or type(env) ~= "table" then return nil end
    return env
end

-- ===== Sheet --------------------------------------------------------------------------
-- Empty field, or the named distributor is not in the raid: the raid lead writes.
-- UnitIsGroupLeader is read only in that case. While the named distributor is in the
-- raid, the leader is not a writer test.

local function LeaderGUID()
    for unit in KAUtil.EachGroupUnit() do
        if UnitIsGroupLeader(unit) then return UnitGUID(unit) end
    end
    return nil
end

local function SheetWriter()
    local named = Guid(sheet.distributor)
    if named and Identity.FindUnitForKey(named) then return named end
    return LeaderGUID()
end

-- Alone, UnitIsGroupLeader is false, so the solo test would not be the writer.
-- That pass is only while a test session is driving. A real sheet is unchanged.
local function SheetAllows(ev)
    if TestDriving() and ev.writer == UnitGUID("player") then return true end
    local want = SheetWriter()
    return want ~= nil and ev.writer == want
end

-- ===== Wire ---------------------------------------------------------------------------

local SendRaw, ScheduleRetry, Dispatch

-- One notice per transport sender. A later bad version from the same sender is quiet.
local function NoteVersion(sender)
    if type(sender) ~= "string" or sender == "" or notedVersion[sender] then return end
    notedVersion[sender] = true
    print("|cff00ff00KART:|r unknown council protocol from " .. sender)
end

-- Creation order, not arrival order. A retry of N waits in front of an N+1 that
-- was queued while the retry was still armed.
local function AllocSeq()
    nextSeq = nextSeq + 1
    return nextSeq
end

local function Hold(item)
    local at = #held + 1
    local seq = item.seq or 0
    for i = 1, #held do
        if seq < (held[i].seq or 0) then
            at = i
            break
        end
    end
    for i = #held, at, -1 do
        held[i + 1] = held[i]
    end
    held[at] = item
end

local function ReleaseAsk(body)
    local id = type(body) == "table" and Guid(body.sessionId) or nil
    if not id then return end
    askedAt[id] = nil
    openGaps[id] = nil
end

ScheduleRetry = function(item)
    local n = (item.attempt or 0) + 1
    if n > #RETRY_AFTER then
        LC.diag.dropped = LC.diag.dropped + 1
        return
    end
    item.attempt = n
    local ticket = item.ticket
    C_Timer.After(RETRY_AFTER[n], function()
        if ticket ~= timerEpoch then return end
        Dispatch(item)
    end)
end

-- A retry that comes due during a restriction joins the same wait list, in
-- front of anything created after it. A gap question never reaches this list.
-- A free event and a self-report do not either, and they do not clear the ask lock.
Dispatch = function(item)
    if not CouncilOn() then return end
    if Ephemeral(item.kind) then return end
    if KASC.CommsRestricted() then
        Hold(item)
        return
    end
    SendRaw(item.kind, item.body, item.author, item.dest, item.channel, item.target, item.attempt, item.seq)
end

local function Channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return "RAID"
end

-- The fourth argument is the boolean the shipped AceComm forwards. false fails the
-- whole logical message once, including a chunk that is not the last. sent >= total
-- with a true boolean is the one success. The enum return is not read.
-- The reset ticket is taken here, before the callback. A reset inside that callback
-- cannot arm a retry. A gap question is not retried: false only clears its ask lock.
-- A free event is not retried and is not held. The five-second ask from the next
-- hole is what tries a gap again.
SendRaw = function(kind, body, author, dest, channel, target, attempt, seq)
    if not CouncilOn() then return false end
    if kind == "CL_GAP" and KASC.CommsRestricted() then
        ReleaseAsk(body)
        return false
    end
    if KASC.CommsRestricted() then return false end
    local item = {
        kind = kind,
        body = CopyBody(body),
        author = author,
        dest = dest,
        channel = channel,
        target = target,
        attempt = attempt or 0,
        seq = seq or AllocSeq(),
        ticket = timerEpoch,
    }
    local isRetry = item.attempt > 0
    local finished = false
    local function onSent(_, sent, total, ok)
        if item.ticket ~= timerEpoch then return end
        if finished then return end
        if ok == false then
            finished = true
            if item.kind == "CL_GAP" then
                ReleaseAsk(item.body)
                return
            end
            if Ephemeral(item.kind) then return end
            ScheduleRetry(item)
            return
        end
        if ok == true and type(sent) == "number" and type(total) == "number" and sent >= total then
            finished = true
        end
    end
    local encoded, text = pcall(LC.Encode, kind, item.body, author, dest)
    if not encoded or type(text) ~= "string" then
        LC.diag.dropped = LC.diag.dropped + 1
        return false
    end
    LC.diag.sent = LC.diag.sent + 1
    if isRetry then LC.diag.retried = LC.diag.retried + 1 end
    -- CL_GEAR shares the ordered prefix's throttle with CL_LOTS and CL_HELD unless it
    -- rides the bulk token. Plan "Transport": KARTCLB, priority BULK.
    local wire, prio = PREFIX, "NORMAL"
    if kind == "CL_GEAR" then wire, prio = BULK, "BULK" end
    -- One send site. A test session does not call AceComm. Loopback delivers the
    -- encoded text on the receive path and reports one successful callback.
    if TestDriving() and KART.LCTest.Loopback then
        KART.LCTest.Loopback(text, onSent)
        return true
    end
    AceComm:SendCommMessage(wire, text, channel or Channel(), target, prio, onSent)
    return true
end

-- The switch is fixed before a distribution (Council-Bau point 7). Turning it
-- off during a restriction drops whatever is still waiting.
local function FlushHeld()
    if not CouncilOn() then
        held = {}
        return
    end
    if KASC.CommsRestricted() or #held == 0 then return end
    local pending = held
    held = {}
    for i = 1, #pending do
        local item = pending[i]
        SendRaw(item.kind, item.body, item.author, item.dest, item.channel, item.target, item.attempt, item.seq)
    end
end

-- KASC releases its held sends from the restriction event and from ENCOUNTER_END.
-- CommsRestricted still reads the live encounter and the chat lockdown, so a flag
-- that clears while either is up waits for the same call KASC waits for.
local releaseChanged = KASC.OnRestrictionChanged
function KASC:OnRestrictionChanged(restrictionType, state)
    releaseChanged(self, restrictionType, state)
    FlushHeld()
end

local releaseEnded = KASC.OnEncounterEnd
function KASC:OnEncounterEnd()
    releaseEnded(self)
    FlushHeld()
end

local function TransportGUID(sender)
    if type(sender) ~= "string" or sender == "" then return nil end
    local key, pending = Identity.ResolvePlayer(sender)
    if pending or not Identity.IsResolvedKey(key) then return nil end
    return key
end

-- A group message is the transport sender. The envelope author is used only while
-- answering our own open gap, and only when that whisper really is the person we asked.
local function AuthorFor(ev, env, channel, transport)
    if channel == "WHISPER" and transport and type(ev) == "table" then
        local gap = openGaps[Guid(ev.sessionId) or ""]
        if gap and transport == gap.dest and Guid(env.sender) then return env.sender end
    end
    return transport
end

local function CopyEvent(ev)
    local copy = {}
    for k, v in pairs(ev) do copy[k] = v end
    return copy
end

-- The author of an ordered event is the writer who sent it. CL_WRITER is sent by the
-- writer who is handing the pen on, not by the writer the event names.
local function AuthorOf(state, logNo)
    local writer
    local author
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if ev.kind == "CL_OPENED" then
            author = ev.writer
        else
            author = writer
        end
        if ev.kind == "CL_OPENED" or ev.kind == "CL_WRITER" then
            local nextWriter = Guid(ev.writer)
            if nextWriter then writer = nextWriter end
        end
        if ev.logNo == logNo then return author end
    end
    return nil
end

-- A nickname when this client can see one, otherwise the character's short
-- name. The council list and the lootmaster field use the same pair
-- (umbau:60). A GUID is only the last resort, when neither is known.
function LC.PersonName(guid)
    if type(guid) ~= "string" or guid == "" then return "" end
    local test = KART.LCTest
    if test and test.NameOf then
        local named = test.NameOf(guid)
        if type(named) == "string" and named ~= "" then return named end
    end
    local unit = Identity.FindUnitForKey(guid)
    if unit then
        local _, nick = Identity.GetNickname(unit)
        if type(nick) == "string" and nick ~= "" then return nick end
        local name = UnitName(unit)
        if type(name) == "string" and name ~= "" then
            return Ambiguate(name, "short")
        end
    end
    local shown = Identity.ResolveDisplayName(guid)
    if type(shown) == "string" and shown ~= "" then return shown end
    return guid
end

-- The export wants Name-Realm in the spelling RC and WoWUtils store.
-- CanonRealm is the comparison form and is not written here.
-- UnitName omits the realm for a same-realm unit. An empty string from
-- GetNormalizedRealmName is missing: `or` would keep it.
-- The fallback strips spaces, hyphens, and apostrophes, the same
-- characters the normalized realm drops. A realm UnitName already
-- returned stays, and UnitFullName may replace that foreign realm
-- without folding it.
-- GetNormalizedRealmName is PlayerScriptDocumentation.lua:242.
-- GetRealmName is ConnectionDocumentation.lua:31.
-- UnitName is UnitDocumentation.lua:864. UnitFullName is UnitDocumentation.lua:453.
-- string.gsub is Core/Lua/string.lua:104.
local function OwnRealm()
    local norm = GetNormalizedRealmName and GetNormalizedRealmName() or nil
    if not KAUtil.IsSecret(norm) and type(norm) == "string" and norm ~= "" then
        return norm
    end
    local raw = GetRealmName and GetRealmName() or nil
    if KAUtil.IsSecret(raw) or type(raw) ~= "string" or raw == "" then return nil end
    return (raw:gsub("[%s%-']", ""))
end

local function ForeignRealm(unit, realm)
    if UnitFullName then
        local _, server = UnitFullName(unit)
        if not KAUtil.IsSecret(server) and type(server) == "string" and server ~= "" then
            return server
        end
    end
    return realm
end

function LC.ExportName(guid)
    if type(guid) ~= "string" or guid == "" then return "" end
    local unit = Identity.FindUnitForKey(guid)
    if not unit then return guid end
    local name, realm = UnitName(unit)
    if KAUtil.IsSecret(name) or type(name) ~= "string" or name == "" then return guid end
    if KAUtil.IsSecret(realm) or type(realm) ~= "string" or realm == "" then
        realm = OwnRealm()
    else
        realm = ForeignRealm(unit, realm)
    end
    if KAUtil.IsSecret(realm) or type(realm) ~= "string" or realm == "" then return name end
    return name .. "-" .. realm
end

-- The drop's own link, colour codes intact. A missing link is the item id.
-- The drop key is not something a person can read.
function LC.ItemText(drop)
    if type(drop) ~= "table" then return "" end
    if type(drop.link) == "string" and drop.link ~= "" then return drop.link end
    if type(drop.itemID) == "number" then return tostring(drop.itemID) end
    return ""
end

local function HistoryStore()
    local LH = KART.LH
    if not LH or not LH.EnsureStore then return nil end
    return LH.EnsureStore()
end

local function StoreAt(store, id)
    if not store or not id then return nil end
    for i = 1, #store do
        if store[i].id == id then return i end
    end
    return nil
end

-- Award as: a council member picks one of these instead of the winner's answer.
-- The key travels on CL_ASK. The writer writes the English word, like the
-- built-in answer buttons, so history and export show the same text everywhere.
local FIXED_REASONS = { disenchant = "Disenchant", banking = "Banking", nothing = "Nothing" }
local FIXED_ORDER = { "disenchant", "banking", "nothing" }

-- Anything outside the set is nil, and the award keeps the answer reason.
local function FixedReason(why)
    if type(why) ~= "string" then return nil end
    return FIXED_REASONS[why]
end

-- RC's award reason number: its responseID is sort - 400, and its default
-- reasons are Disenchant 1, Banking 2, Free 3. nil for an answer text.
local function FixedNumber(reason)
    if type(reason) ~= "string" then return nil end
    for i = 1, #FIXED_ORDER do
        if FIXED_REASONS[FIXED_ORDER[i]] == reason then return i end
    end
    return nil
end

function LC.AwardReasons()
    local out = {}
    for i = 1, #FIXED_ORDER do out[i] = FIXED_ORDER[i] end
    return out
end

-- The part of a history row that a correction replaces.
local WINNER_FIELDS = {
    "winner", "player", "class", "reason", "isAwardReason", "responseID", "votes", "note",
}

-- winner is the name on screen, player the full name for the export and RCLootCouncil.
local function WinnerPart(state, id, guid, reason)
    local panel, windows = KART.LCPanel, KART.LCWindows
    -- The award is not on the wire yet. An error in here must not keep it off.
    local ok, facts = KAUtil.CallReported(state and panel and panel.Facts, state, id, guid)
    if not ok then facts = {} end
    local number = FixedNumber(reason)
    return {
        winner = LC.PersonName(guid),
        player = LC.ExportName(guid),
        class = windows and windows.ClassFile and windows.ClassFile(guid) or nil,
        reason = reason or "",
        isAwardReason = number and true or nil,
        responseID = number,
        votes = facts.votes,
        note = type(facts.note) == "string" and facts.note ~= "" and facts.note or nil,
    }
end

-- The same fields as a row from RCLootCouncil, so window and export need no second way.
local function HistoryRow(state, id, epoch, at, item, winner)
    local row = winner
    local award = state and LCSession.Award(state, id)
    local place = state and state.place or {}
    row.id, row.epoch, row.time, row.item = id, epoch, at, item
    row.boss = KAUtil.ReadableString(place.boss)
    row.instance = KAUtil.ReadableString(place.instance)
    row.difficulty = KAUtil.ReadableString(place.difficulty) or ""
    row.instanceID = type(place.instanceID) == "number" and place.instanceID or nil
    row.difficultyID = type(place.difficultyID) == "number" and place.difficultyID or nil
    row.owner = award and Guid(award.holderGUID) and LC.ExportName(award.holderGUID) or row.player
    row.exported = false
    return row
end

local function NoteAward(ev)
    local LH = KART.LH
    if not LH or not LH.Put or not Guid(ev.dropKey) then return end
    if type(ev.awardedAt) ~= "number" or LH.BeforeClear(ev.awardedAt) then return end
    -- A gap reply can bring the award again after its row was deleted by hand.
    if LH.IsDeleted(ev.dropKey) then return end
    local _, epoch = LH.EnsureStore()
    local state = sessions[ev.sessionId]
    LH.Put(HistoryRow(state, ev.dropKey, epoch, ev.awardedAt, ev.item or "",
        WinnerPart(state, ev.dropKey, ev.winnerGUID, ev.reason)))
end

-- A correction rewrites the stored row. A later session reads the store, so
-- leaving the old winner there would bring that person back. The live award
-- is already updated, and its reason is the one the event carried.
local function NoteCorrected(ev)
    local id = Guid(ev.dropKey)
    local state = Guid(ev.sessionId) and sessions[ev.sessionId]
    local award = state and LCSession.Award(state, id)
    if not id or not award or not Guid(award.winnerGUID) then return end
    local store, epoch = HistoryStore()
    if not store then return end
    local winner = WinnerPart(state, id, award.winnerGUID, award.reason)
    local at = StoreAt(store, id)
    if at then
        local row = store[at]
        for _, field in ipairs(WINNER_FIELDS) do row[field] = winner[field] end
        row.exported = false
        return
    end
    local LH = KART.LH
    -- The award was cleared or its row deleted, so its correction stays out too.
    -- Taking it back and awarding again is a new award and is logged.
    if not LH or not LH.Put or LH.AwardCleared(state, id) or LH.IsDeleted(id) then return end
    local drop = state.drops and state.drops[id]
    local item = type(drop) == "table" and type(drop.link) == "string" and drop.link or ""
    LH.Put(HistoryRow(state, id, epoch, GetServerTime(), item, winner))
end

-- A take-back leaves no row. Window, getters, JSON and the export bookkeeping
-- all read this table once the drop is no longer in the open session.
local function NoteTaken(ev)
    local id = Guid(ev.dropKey)
    local store = HistoryStore()
    if not store or not id then return end
    -- The delete was about this award. The next one for the drop is a new award.
    KART.LH.DeletedIds()[id] = nil
    for i = #store, 1, -1 do
        if store[i].id == id then KART.LH.RemoveAt(i) end
    end
end

local function NoteLog(ev)
    -- A test session is marked and is not a raid log. Nothing from it is stored.
    local live = currentId and sessions[currentId]
    if live and live.test then return end
    local test = KART.LCTest
    if test and test.Active and test.Active() then return end
    if ev.kind == "CL_GIVEN" then NoteAward(ev)
    elseif ev.kind == "CL_CORRECTED" then NoteCorrected(ev)
    elseif ev.kind == "CL_TAKEN_BACK" then NoteTaken(ev)
    else return end
    -- The event is not on the wire yet. An error in here must not keep it off.
    if KART.LCCandidates then
        KAUtil.CallReported(KART.LCCandidates.Note, sessions[ev.sessionId], ev.dropKey)
    end
    local LH = KART.LH
    if LH and LH.RelayoutSoon then KAUtil.CallReported(LH.RelayoutSoon) end
end

local function NoteCaught(state)
    local gap = state.sessionId and openGaps[state.sessionId]
    if gap and (state.logNo or 0) >= gap.through then
        openGaps[state.sessionId] = nil
        askedAt[state.sessionId] = nil
    end
end

-- One question per pause while this client is still behind. A send that did not
-- leave sets no lock. The question itself is not queued: the next event asks again.
local function Ask(state, gapLogNo)
    if not CouncilOn() or not state or not state.sessionId or state.closed then return end
    if KASC.CommsRestricted() then return end
    local writer = Guid(state.writer)
    if not writer then return end
    local now = GetTime()
    local prev = askedAt[state.sessionId]
    if prev and now < prev + ASK_PAUSE then
        local gap = openGaps[state.sessionId]
        if gap and type(gapLogNo) == "number" and gapLogNo > gap.through then
            gap.through = gapLogNo
        end
        return
    end
    local name = WhisperDest(Identity.FindUnitForKey(writer))
    if not name then return end
    local have = state.logNo or 0
    local throughNo = type(gapLogNo) == "number" and gapLogNo or have + 1
    askedAt[state.sessionId] = now
    openGaps[state.sessionId] = { dest = writer, through = throughNo }
    local sent = SendRaw("CL_GAP", { logNo = have, sessionId = state.sessionId }, UnitGUID("player"), writer, "WHISPER", name)
    if sent then
        LC.diag.gapRequested = LC.diag.gapRequested + 1
        return
    end
    askedAt[state.sessionId] = nil
    openGaps[state.sessionId] = nil
end

-- The client writes SavedVariables on logout and on /reload. Both fire
-- PLAYER_LOGOUT (Event.lua:1147, no payload). A crash loses the same span
-- either way, so a single event does not copy the log.
-- During a test the current session is the test. The row to keep is the
-- parked real session, when there is one.
local function SessionToSave()
    local test = KART.LCTest
    if test and test.Active and test.Active() then
        local parked = test.ParkedId and test.ParkedId()
        if type(parked) ~= "string" then return nil end
        return LC.State(parked)
    end
    return LC.State()
end

local function Persist()
    if not FlagOn() then return end
    local waiting
    local loot = KART.LCLoot
    if loot and loot.Export then waiting = loot.Export() end
    local trade = KART.LCTrade
    local carry = trade and trade.CarryExport and trade.CarryExport() or nil
    LCSession.Write(SessionToSave(), waiting, carry)
end

local function NoteSession(ev, ok, reason)
    if not ok or reason == "dup" then return end
    if type(ev) ~= "table" then return end
    if KART.LCLoot and KART.LCLoot.OnOrdered then KART.LCLoot.OnOrdered(ev.kind) end
    -- Here and not in ApplyOrdered: the end has to be on the wire before the
    -- open that follows it. Only the client with the waiting kill opens one.
    if ev.kind == "CL_ENDED" then
        local loot = KART.LCLoot
        if loot and loot.Start then loot.Start() end
        return
    end
    if ev.kind == "CL_OPENED" then
        local id = Guid(ev.sessionId)
        if id and not geared[id] then
            geared[id] = true
            local loot = KART.LCLoot
            if loot and loot.SendGear then loot.SendGear() end
        end
    end
    if ev.kind ~= "CL_OPENED" and ev.kind ~= "CL_LOTS" then return end
    local rel = KART.LCRelevance
    local state = LC.State()
    if rel and rel.Consider and state then rel.Consider(state) end
end

-- One trailing refresh for a burst. An open in the burst still opens; an end
-- still closes the vote window. A later answer does not cancel either.
-- A waiting kill opens right behind the end of the session before it, so an end
-- closes the window first, unless the session that is current now has ended.
local pokeEpoch = 0
local sawOpen, sawEnd = false, false

local function FireWindows()
    local open, ended = sawOpen, sawEnd
    sawOpen, sawEnd = false, false
    if not CouncilOn() then return end
    local windows = KART.LCWindows
    if not windows then return end
    local test = KART.LCTest
    if test and test.Quiet and test.Quiet() then
        if windows.RefreshShown then windows.RefreshShown() end
        return
    end
    local state = LC.State()
    local over = not state or state.closed == true
    if ended and open and not over and windows.OnEnd then windows.OnEnd() end
    if open and windows.OnOpen then windows.OnOpen() end
    if ended and over and windows.OnEnd then windows.OnEnd() end
    if windows.RefreshShown then windows.RefreshShown() end
end

local function PokeWindows(kind)
    if kind == "CL_OPENED" then
        sawOpen = true
    elseif kind == "CL_ENDED" then
        sawEnd = true
    end
    pokeEpoch = pokeEpoch + 1
    local token = pokeEpoch
    C_Timer.After(0.3, function()
        if token ~= pokeEpoch then return end
        pcall(FireWindows)
    end)
end

-- The holder's untraded awards of the earlier session stay on the trade
-- list. A late event of that session reads it again.
local function NoteCarry(created, before, state, id)
    local trade = KART.LCTrade
    if not trade then return end
    if created and before and before ~= state and trade.CarryOn then
        trade.CarryOn(before, state)
    elseif not created and id ~= currentId and trade.CarryAgain then
        trade.CarryAgain(state)
    end
end

local function ApplyOrdered(ev, author)
    if type(ev) ~= "table" or type(ev.kind) ~= "string" then return false, "bad" end
    if ev.kind == "CL_OPENED" and not SheetAllows(ev) then return false, "sheet" end
    local id = Guid(ev.sessionId)
    if not id then return false, "bad" end
    local state = sessions[id]
    local created = false
    local before = currentId and sessions[currentId]
    if ev.kind == "CL_OPENED" then
        if not state then
            state = LCSession.Blank()
            created = true
        end
    elseif not state then
        return false, "bad"
    end
    local ok, reason = LCSession.TakeOrdered(state, ev, author)
    if created and ok and reason ~= "dup" then
        sessions[id] = state
        currentId = id
    end
    if ok and reason ~= "dup" then NoteCarry(created, before, state, id) end
    if ok and reason ~= "dup" then NoteLog(ev) end
    if reason == "gap" then Ask(state, ev.logNo) end
    if ok and reason ~= "dup" then
        NoteCaught(state)
        PokeWindows(ev.kind)
        -- Consider only refreshes a window that is already open. A give, a
        -- hold, or a correction opens one, after the log has the row. A
        -- duplicate does not.
        if (ev.kind == "CL_GIVEN" or ev.kind == "CL_HELD" or ev.kind == "CL_CORRECTED")
            and KART.LCTrade and KART.LCTrade.OnAward then
            KART.LCTrade.OnAward(ev)
        end
    end
    return ok, reason
end

-- The person who was asked answers, even after handing the pen on. One reply per
-- asker per pause: a missed reply can be asked again, a burst of the same whisper cannot.
local function OnGap(env, fromName, transport)
    if type(fromName) ~= "string" or fromName == "" or not transport then return end
    if UnitGUID("player") ~= env.dest or KASC.CommsRestricted() then return end
    local body = env.body
    if type(body) ~= "table" then return end
    local id = Guid(body.sessionId)
    local state = id and sessions[id]
    if not state or type(body.logNo) ~= "number" then return end
    local now = GetTime()
    local prev = repliedAt[fromName]
    if prev and now < prev + ASK_PAUSE then return end
    local events = LCSession.After(state, body.logNo)
    if #events == 0 then return end
    repliedAt[fromName] = now
    for i = 1, #events do
        local copy = CopyEvent(events[i])
        if not Guid(copy.sessionId) then copy.sessionId = state.sessionId end
        SendRaw(copy.kind, copy, AuthorOf(state, copy.logNo), nil, "WHISPER", fromName)
    end
end

-- A free event lands on the open session. The transport author is the sender.
-- Drop keys carry the kill, so a late answer cannot enter the next session.
local function ApplyLoose(ev, author)
    if type(ev) ~= "table" or not FREE[ev.kind] then return false, "bad" end
    local state = currentId and sessions[currentId]
    if not state or state.closed or not state.sessionId then return false, "bad" end
    local copy = CopyEvent(ev)
    copy.senderGUID = author
    if not Guid(copy.playerGUID) then copy.playerGUID = author end
    local ok, why = LCSession.TakeLoose(state, copy, LC.CouncilFromHash(state.sheetHash),
        LC.RulesFromHash(state.sheetHash))
    if ok then PokeWindows(copy.kind) end
    return ok, why
end

-- Parsed seconds become an absolute server time (math.floor, math.lua:134).
-- A trade line whose clock will not parse is the kill plus four hours.
-- No line leaves the field empty.
local function ReportDeadline(state, reading)
    if type(reading) == "number" then
        return GetServerTime() + math.floor(reading)
    end
    if reading == false and type(state.killedAt) == "number" then
        return state.killedAt + 14400
    end
    return nil
end

-- Only the writer of the open session records a self-report, and only when the
-- transport sender is the character the report names. The sheet may name
-- someone else after the session opened. A later report does not replace a
-- GUID. A deadline fills in only while the held record still has none.
local function OnReport(env, transport)
    local body = env and env.body
    if type(body) ~= "table" then return end
    local who = Guid(body.playerGUID)
    if not who or who ~= transport then return end
    local dropKey = Guid(body.dropKey)
    local state = currentId and sessions[currentId]
    if not dropKey or not state or state.closed or not state.sessionId then return end
    if state.writer ~= UnitGUID("player") then return end
    if not state.drops or not state.drops[dropKey] then return end
    local heldRow = LCSession.Held(state, dropKey)
    local deadline = ReportDeadline(state, body.reading)
    if heldRow then
        if heldRow.playerGUID ~= who or heldRow.deadline ~= nil or deadline == nil then return end
    end
    local ev = {
        kind = "CL_HELD",
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
        dropKey = dropKey,
        playerGUID = who,
    }
    if deadline ~= nil then ev.deadline = deadline end
    LC.Broadcast(ev)
end

-- The session hash is the list. The local rcCouncilMembers field is not.
local function InSessionList(state, guid)
    if type(guid) ~= "string" or guid == "" or not state then return false end
    local list = LC.CouncilFromHash(state.sheetHash)
    for i = 1, #list do
        if list[i] == guid then return true end
    end
    return false
end

-- The button text of this person's answer on this drop. Pass and a missing
-- answer have none. The session hash is the list, not the live sheet.
local function AnswerReason(state, dropKey, winner)
    local answers = state and state.answers and state.answers[dropKey]
    local row = answers and answers[winner]
    if type(row) ~= "table" or type(row.index) ~= "number" or row.index < 2 then
        return nil
    end
    if not LC.ButtonsFromHash then return nil end
    local list = LC.ButtonsFromHash(state.sheetHash)
    local label = type(list) == "table" and list[row.index - 1] or nil
    if type(label) ~= "string" or label == "" then return nil end
    return label
end

local function GivenFor(state, dropKey, winner, awardedBy, why)
    -- A test has no raid leader. The player holds every test item.
    local holder
    if TestDriving() then
        holder = UnitGUID("player")
    else
        -- After a lead change the copy is still with the one who rolled for it.
        local known = LCSession.Held(state, dropKey)
        holder = known and known.playerGUID or LeaderGUID()
    end
    if not holder then return nil end
    local ev = {
        kind = "CL_GIVEN",
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
        dropKey = dropKey,
        winnerGUID = winner,
        holderGUID = holder,
        awardedBy = awardedBy,
    }
    local drop = state.drops and state.drops[dropKey]
    if type(drop) == "table" and type(drop.link) == "string" and drop.link ~= "" then
        ev.item = drop.link
    end
    local answers = state.answers and state.answers[dropKey]
    local row = answers and answers[winner]
    if type(row) == "table" and type(row.index) == "number" then
        ev.answer = row.index
        -- Pass is not one of the session texts. Answer 2 is the first of them.
        local said = AnswerReason(state, dropKey, winner)
        if said then ev.reason = said end
    end
    -- A fixed reason replaces the answer text. The answer index stays.
    local fixed = FixedReason(why)
    if fixed then ev.reason = fixed end
    return ev
end

-- A missing action is a give, and that whisper leaves the field off.
-- correct and takeback name themselves. Anything else is dropped.
local function AskKind(action)
    if action == nil or action == "give" then return "give" end
    if action == "correct" or action == "takeback" then return action end
    return nil
end

local function WinnerFits(state, winner)
    if not winner or not state.raid or not state.raid[winner] then return false end
    return true
end

-- A give needs an open drop. A correction and a take-back need one that
-- is already awarded. The writer checks this again when the whisper arrives.
local function AskFits(state, kind, drop, winner)
    if not drop or not state.drops or not state.drops[drop] then return false end
    local award = LCSession.Award(state, drop)
    if kind == "give" then return not award and WinnerFits(state, winner) end
    if not award then return false end
    if kind == "takeback" then return true end
    if kind == "correct" then return WinnerFits(state, winner) end
    return false
end

local function WriteAsked(state, kind, drop, winner, awardedBy, why)
    if kind == "give" then return GivenFor(state, drop, winner, awardedBy, why) end
    local ev = {
        kind = kind == "correct" and "CL_CORRECTED" or "CL_TAKEN_BACK",
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
        dropKey = drop,
    }
    if kind == "correct" then
        ev.winnerGUID = winner
        -- One signal. A missing answer omits the field. Award clears that
        -- and an explicit "". Sending both would say the clear twice.
        -- A fixed reason wins over the answer text.
        local said = FixedReason(why) or AnswerReason(state, drop, winner)
        if said then ev.reason = said end
    end
    return ev
end

local function OnAsk(env, transport)
    local body = env and env.body
    if type(body) ~= "table" or not transport then return end
    if env.dest ~= UnitGUID("player") then return end
    local state = currentId and sessions[currentId]
    if not state or state.closed or not state.sessionId then return end
    -- Writer guard, paired with SenderOk. A whisper to the previous writer
    -- stops here. SenderOk rejects an ordered event from anyone else. The
    -- pen-race test checks that pair.
    if state.writer ~= UnitGUID("player") then return end
    if not InSessionList(state, transport) then return end
    local kind = AskKind(body.action)
    if not kind or body.sessionId ~= state.sessionId then return end
    local dropKey = Guid(body.dropKey)
    if not AskFits(state, kind, dropKey, Guid(body.winnerGUID)) then return end
    -- body.why is checked against the fixed set in WriteAsked. Anything else
    -- is ignored, and the award carries the answer reason.
    local ev = WriteAsked(state, kind, dropKey, Guid(body.winnerGUID), transport, body.why)
    if ev then LC.Broadcast(ev) end
end

-- transportGUID is set only by the test session, for a placeholder who is not in
-- the group. The wire path passes nil and resolves the sender. OnComm still
-- drops anyone IsFullNameInGroup rejects, so this is not a second door.
function LC.AcceptWire(text, distribution, sender, transportGUID)
    if not CouncilOn() or type(text) ~= "string" then return end
    local ok, env, why = pcall(DecodeText, text)
    if not ok then return end
    if why == "version" then
        NoteVersion(sender)
        return
    end
    if type(env) ~= "table" then return end
    local transport = transportGUID
    if transport == nil then transport = TransportGUID(sender) end
    if env.kind == "CL_GAP" then
        OnGap(env, sender, transport)
        return
    end
    if env.kind == "CL_REPORT" then
        OnReport(env, transport)
        return
    end
    if env.kind == "CL_ASK" then
        OnAsk(env, transport)
        return
    end
    if type(env.body) ~= "table" or env.body.kind ~= env.kind then return end
    local author = AuthorFor(env.body, env, distribution, transport)
    if not author then return end
    if FREE[env.kind] then
        ApplyLoose(env.body, author)
        return
    end
    local applied, reason = ApplyOrdered(env.body, author)
    NoteSession(env.body, applied, reason)
end

local function OnComm(_, text, distribution, sender)
    local test = KART.LCTest
    if test and test.Abort then test.Abort() end
    if not KAUtil.IsFullNameInGroup(sender) then return end
    LC.AcceptWire(text, distribution, sender, nil)
end

-- ===== Public -------------------------------------------------------------------------

-- Pass is answer 1 and is not one of these texts, so the index does not move
-- when the list grows. The mark is an index into this list, or none. A missing
-- list is the built-in five, with the last one marked. The same words on every
-- client: a translated default would hash differently per locale.
local MAX_BUTTONS = 6
local MAX_LABEL = 24
local DEFAULT_BUTTONS = { "BIS", "Upgrade", "Offspec", "Other", "Transmog" }
local DEFAULT_KEYS = {
    "LC_BTN_BIS", "LC_BTN_UPGRADE", "LC_BTN_OFFSPEC", "LC_BTN_OTHER", "LC_BTN_TRANSMOG",
}
local DEFAULT_MARK = 5

local function CopyList(list)
    local out = {}
    for i = 1, #list do out[i] = list[i] end
    return out
end

local function DefaultCopy()
    return CopyList(DEFAULT_BUTTONS), DEFAULT_MARK
end

function LC.DefaultButtonCount()
    return #DEFAULT_BUTTONS
end

function LC.DefaultButtonText(i)
    return DEFAULT_BUTTONS[i]
end

function LC.DefaultButtonKey(i)
    return DEFAULT_KEYS[i]
end

function LC.UsingDefaultButtons()
    return type(sheet.buttons) ~= "table"
end

local function SameDefault(list, mark)
    if mark ~= DEFAULT_MARK or #list ~= #DEFAULT_BUTTONS then return false end
    for i = 1, #DEFAULT_BUTTONS do
        if list[i] ~= DEFAULT_BUTTONS[i] then return false end
    end
    return true
end

local function HasControl(text)
    for i = 1, #text do
        if text:byte(i) < 32 then return true end
    end
    return false
end

-- Colon and comma are the field separators. Percent introduces an escape.
-- A pipe stays as one character; the window doubles it when it paints.
local function EncodeList(list)
    local parts = {}
    for i = 1, #list do
        parts[i] = (list[i]:gsub("%%", "%%25"):gsub(":", "%%3A"):gsub(",", "%%2C"))
    end
    return table.concat(parts, ",")
end

local function Unescape(piece, limit)
    if piece == "" then return nil end
    local out = {}
    local i = 1
    while i <= #piece do
        local c = piece:sub(i, i)
        local b = c:byte()
        if not b or b < 32 then return nil end
        if c == "%" then
            local key = piece:sub(i + 1, i + 2)
            local ch = (key == "25" and "%") or (key == "3A" and ":") or (key == "2C" and ",")
            if not ch then return nil end
            out[#out + 1] = ch
            i = i + 3
        elseif c == ":" or c == "," then
            return nil
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    local text = table.concat(out)
    if #text < 1 or #text > limit or HasControl(text) then return nil end
    return text
end

local function DecodeList(blob)
    if type(blob) ~= "string" or blob == "" then return nil end
    if blob:sub(-1) == "," then return nil end
    local list, start = {}, 1
    while start <= #blob do
        local comma = blob:find(",", start, true)
        local piece
        if comma then
            piece = blob:sub(start, comma - 1)
            start = comma + 1
        else
            piece = blob:sub(start)
            start = #blob + 1
        end
        local text = Unescape(piece, MAX_LABEL)
        if not text then return nil end
        list[#list + 1] = text
        if #list > MAX_BUTTONS then return nil end
    end
    if #list < 1 then return nil end
    return list
end

-- Empty mark is "none". Anything else must name one of the texts.
local function ParseMark(field, n)
    if field == "" then return nil, true end
    if type(field) ~= "string" or not field:match("^%d+$") then return nil, false end
    local mark = tonumber(field)
    if not mark or mark < 1 or mark > n or mark ~= math.floor(mark) then
        return nil, false
    end
    return mark, true
end

-- Byte cap that does not split a UTF-8 character. string.byte is
-- Core/Lua/string.lua:26; continuation bytes are 128 to 191.
local function CutBytes(text, cap)
    if #text <= cap then return text end
    local at = cap
    while at > 0 do
        local b = text:byte(at + 1)
        if not b or b < 128 or b >= 192 then break end
        at = at - 1
    end
    return text:sub(1, at)
end

-- nil: the built-in list. false: refuse the whole publish. A table: use it.
local function CleanButtons(list, mark)
    if list == nil then return nil end
    if type(list) ~= "table" then return false end
    local n = #list
    if n < 1 or n > MAX_BUTTONS then return false end
    local out = {}
    for i = 1, n do
        if type(list[i]) ~= "string" then return false end
        local text = KAUtil.TrimString(list[i])
        if text == "" then return false end
        text = KAUtil.TrimString(CutBytes(text, MAX_LABEL))
        if text == "" or #text > MAX_LABEL or HasControl(text) then return false end
        out[i] = text
    end
    local transmog
    if mark ~= nil then
        if type(mark) ~= "number" or mark ~= math.floor(mark) or mark < 1 or mark > n then
            return false
        end
        transmog = mark
    end
    if SameDefault(out, transmog) then return nil end
    return out, transmog
end

function LC.SetSheet(spec)
    sheet.distributor = spec and spec.distributor or nil
end

-- Council rules on the sheet. One number, one bit per rule. 0 is every rule off,
-- which is the council as it ran before the rules, and leaves the field off the
-- wire. Voting for all needs the window for all, so that bit brings the view bit.
-- note1 to note6: that answer button needs a note before a raider can pick it.
local RuleBits = {
    announce = 1, allView = 2, allVote = 4, multiVote = 8,
    note1 = 16, note2 = 32, note3 = 64, note4 = 128, note5 = 256, note6 = 512,
}
local RULE_NAMES = {
    "announce", "allView", "allVote", "multiVote",
    "note1", "note2", "note3", "note4", "note5", "note6",
}
local RULES_MAX = 1023

-- An integer 1 to 1023, or nil. 0 and anything else is no rule.
local function CleanRules(n)
    if type(n) ~= "number" or n % 1 ~= 0 or n < 1 or n > RULES_MAX then return nil end
    return n
end

local function RulesNumber(set)
    if type(set) ~= "table" then return nil end
    local n = 0
    for i = 1, #RULE_NAMES do
        local name = RULE_NAMES[i]
        if set[name] == true then n = n + RuleBits[name] end
    end
    if set.allVote == true and set.allView ~= true then n = n + RuleBits.allView end
    return CleanRules(n)
end

-- No bit library: math.floor is Core/Lua/math.lua:134.
local function RulesSet(n)
    local value = CleanRules(n) or 0
    local out = {}
    for i = 1, #RULE_NAMES do
        local name = RULE_NAMES[i]
        out[name] = math.floor(value / RuleBits[name]) % 2 == 1
    end
    return out
end

-- Rules ride as a sixth field. Then every field before it is written, and the
-- button and council fields may be empty.
local function SheetPayload(spec)
    local head = (spec.council and "1" or "0") .. ":" .. (spec.distributor or "")
    local hasButtons = type(spec.buttons) == "table"
    local council = spec.councilList
    local hasCouncil = type(council) == "table" and #council > 0
    local rules = CleanRules(spec.rules)
    if not hasButtons and not hasCouncil and not rules then return head end
    local mark = spec.transmog
    local markField = hasButtons and type(mark) == "number" and tostring(math.floor(mark)) or ""
    local blob = hasButtons and EncodeList(spec.buttons) or ""
    if not hasCouncil and not rules then return head .. ":" .. blob .. ":" .. markField end
    local tail = head .. ":" .. blob .. ":" .. markField .. ":" .. (hasCouncil and EncodeList(council) or "")
    if not rules then return tail end
    return tail .. ":" .. rules
end

-- KASC will not queue a second guaranteed send that is still waiting and
-- identical. On, off, on inside one lockdown is two copies of the same text,
-- and the raid would be left on off. A rising number makes each copy distinct.
-- SheetHash stays the payload without it. The number is not reset while this
-- client is running: a reset must not make a later copy look like one that is
-- still waiting. A reload starts the counter at 0 again. That is enough,
-- because the KASC queue does not survive the reload either.
local sheetNonce = 0

local function PlayerToken(value)
    if type(value) ~= "string" or not value:match("^Player%-") then return nil end
    return value
end

-- A council GUID is not a button label, so it is not cut at 24 bytes.
-- Forty is the raid cap the plan already uses as the upper bound.
local MAX_COUNCIL = 40
local MAX_GUID = 80

local function DecodeCouncil(blob)
    if type(blob) ~= "string" or blob == "" then return nil end
    if blob:sub(-1) == "," then return nil end
    local list, start = {}, 1
    while start <= #blob do
        local comma = blob:find(",", start, true)
        local piece
        if comma then
            piece = blob:sub(start, comma - 1)
            start = comma + 1
        else
            piece = blob:sub(start)
            start = #blob + 1
        end
        local guid = PlayerToken(Unescape(piece, MAX_GUID))
        if not guid then return nil end
        list[#list + 1] = guid
        if #list > MAX_COUNCIL then return nil end
    end
    if #list < 1 then return nil end
    return list
end

local function HeadOf(mark, guid)
    if guid ~= "" and not PlayerToken(guid) then return nil end
    return { council = mark == "1", distributor = PlayerToken(guid) }
end

local function ButtonsOf(blob, markField)
    if blob == "" then
        if markField ~= "" then return nil end
        return nil, nil, true
    end
    local list = DecodeList(blob)
    if not list then return nil end
    local transmog, ok = ParseMark(markField, #list)
    if not ok then return nil end
    if SameDefault(list, transmog) then return nil, nil, true end
    return list, transmog, true
end

-- The last field is that rising number. It is not stored. A payload without
-- it is not a sheet this version sends. A button tail or a council tail that
-- does not decode rejects the council bit and the distributor as well.
-- Seven fields carry the rules. Six fields carry both lists. Five fields are
-- buttons only. Three are neither.
local function ParseSheet(payload)
    if type(payload) ~= "string" then return nil end
    -- Seven fields carry the rules. Buttons and council may be empty there.
    local mark, guid, blob, markField, councilBlob, rulesField =
        payload:match("^([01]):([^:]*):([^:]*):([^:]*):([^:]*):(%d+):%d+$")
    if mark then
        local spec = HeadOf(mark, guid)
        local rules = CleanRules(tonumber(rulesField))
        if not spec or not rules then return nil end
        local buttons, transmog, ok = ButtonsOf(blob, markField)
        if not ok then return nil end
        local councilList
        if councilBlob ~= "" then
            councilList = DecodeCouncil(councilBlob)
            if not councilList then return nil end
        end
        spec.buttons = buttons
        spec.transmog = transmog
        spec.councilList = councilList
        spec.rules = rules
        return spec
    end
    mark, guid, blob, markField, councilBlob =
        payload:match("^([01]):([^:]*):([^:]*):([^:]*):([^:]*):%d+$")
    if mark then
        local spec = HeadOf(mark, guid)
        if not spec then return nil end
        local buttons, transmog, ok = ButtonsOf(blob, markField)
        if not ok then return nil end
        local councilList = DecodeCouncil(councilBlob)
        if not councilList then return nil end
        spec.buttons = buttons
        spec.transmog = transmog
        spec.councilList = councilList
        return spec
    end
    mark, guid = payload:match("^([01]):([^:]*):%d+$")
    if mark then return HeadOf(mark, guid) end
    mark, guid, blob, markField = payload:match("^([01]):([^:]*):([^:]*):([^:]*):%d+$")
    if not mark then return nil end
    local spec = HeadOf(mark, guid)
    if not spec then return nil end
    local buttons, transmog, ok = ButtonsOf(blob, markField)
    if not ok then return nil end
    spec.buttons = buttons
    spec.transmog = transmog
    return spec
end

-- The settings table is never created here. A missing table stays missing,
-- which is the same rule as a client that has not logged the addon in.
local function StoreSheet(spec)
    if type(KART_Settings) ~= "table" then return false end
    local buttons, transmog = CleanButtons(spec.buttons, spec.transmog)
    if buttons == false then return false end
    local saved = {
        council = spec.council and true or false,
        distributor = spec.distributor,
        -- True when this client wrote the sheet. A received sheet stays false
        -- so a later lead forwards the council list instead of rebuilding it.
        own = spec.own == true,
    }
    -- time is Core/Lua/os.lua:148. Only a received sheet ages. An own sheet
    -- has no limit, so it records no time.
    if spec.own ~= true then
        saved.receivedAt = time()
    end
    if buttons then
        saved.buttons = buttons
        if transmog then saved.transmog = transmog end
    end
    if type(spec.councilList) == "table" and #spec.councilList > 0 then
        saved.councilList = spec.councilList
    end
    -- No rule leaves the key off, the same as a sheet saved before the rules.
    saved.rules = CleanRules(spec.rules)
    KART_Settings.lcSheet = saved
    sheet.council = saved.council
    sheet.distributor = spec.distributor
    sheet.buttons = buttons
    sheet.transmog = transmog
    sheet.councilList = saved.councilList
    sheet.rules = saved.rules
    return true
end

-- SavedVariables are not the wire. A nested table, a number, or a name
-- longer than MAX_GUID is dropped. The walk never concatenates the field.
local function SavedCouncil(list)
    if type(list) ~= "table" then return nil end
    local out = {}
    for i = 1, #list do
        if #out >= MAX_COUNCIL then break end
        local value = list[i]
        if type(value) == "string" and #value <= MAX_GUID then
            local guid = PlayerToken(value)
            if guid then out[#out + 1] = guid end
        end
    end
    if #out < 1 then return nil end
    return out
end

local function ApplySavedSheet()
    local saved = type(KART_Settings) == "table" and KART_Settings.lcSheet or nil
    if type(saved) ~= "table" then return end
    sheet.council = saved.council == true
    -- An older saved name is not a writer anymore. The card never sets one.
    sheet.distributor = nil
    saved.distributor = nil
    local buttons, transmog = CleanButtons(saved.buttons, saved.transmog)
    if buttons == false or buttons == nil then
        sheet.buttons = nil
        sheet.transmog = nil
    else
        sheet.buttons = buttons
        sheet.transmog = transmog
    end
    local councilList = SavedCouncil(saved.councilList)
    -- A saved list that keeps nobody is dropped. The switch and the
    -- path stay. An empty field is the same as no council.
    if type(saved.councilList) == "table" and not councilList then
        sheet.councilList = nil
    else
        sheet.councilList = councilList
    end
    -- A missing or broken number is no rule.
    sheet.rules = CleanRules(saved.rules)
end

-- The distributor's saved names, resolved on this client, travel with the sheet.
-- The caller does not pass the list. An empty raid list is left off the wire.
local function SnapshotCouncil()
    local RC = KART.RC
    if not RC or not RC.ResolvedCouncilGUIDs then return nil end
    local list = RC.ResolvedCouncilGUIDs()
    if type(list) ~= "table" then return nil end
    local out = {}
    for i = 1, #list do
        local guid = PlayerToken(list[i])
        if guid then out[#out + 1] = guid end
        if #out >= MAX_COUNCIL then break end
    end
    if #out == 0 then return nil end
    return out
end

-- The first sheet has to come from the group leader. After that, the leader or
-- the distributor already stored may replace it. A memory-only SetSheet does
-- not count. Anyone else is an old or an accidental publish, and is ignored.
local function SheetFrom(guid)
    if type(guid) ~= "string" or guid == "" then return false end
    if guid == LeaderGUID() then return true end
    local saved
    if type(KART_Settings) == "table" and type(KART_Settings.lcSheet) == "table" then
        saved = Guid(KART_Settings.lcSheet.distributor)
    end
    return saved ~= nil and guid == saved
end

-- The sheet's council bit is the raid-wide path. The sender applies it here,
-- because KASC drops the sender's own echo. OnSheet does the same for everyone
-- else. SyncBound drops a live session when the path turns off and does not
-- load one when it turns on. The default and the profile restore are the other
-- writers. A refused sheet does not reach this.
local function ApplyCouncilFlag(on)
    if type(KART_Settings) ~= "table" then return end
    KART_Settings.kartCouncilActive = on and true or false
    LC.SyncBound()
    if KART.RefreshLootChip then KART.RefreshLootChip() end
end

local function RefreshSheetCard()
    local rc = KART.RC
    if rc and rc.RefreshSheetControls then rc.RefreshSheetControls() end
end

-- The settings card and the automatic send follow the raid lead only.
-- SheetFrom still accepts a distributor that is already on the wire.
-- UnitIsGroupLeader is UnitDocumentation.lua:714, read from LeaderGUID.
function LC.MayEditSheet()
    local me = UnitGUID("player")
    if type(me) ~= "string" or me == "" then return false end
    return LeaderGUID() == me
end

function LC.LeaderName()
    local guid = LeaderGUID()
    if type(guid) ~= "string" or guid == "" then return "" end
    local name = Identity.ResolveDisplayName(guid)
    if type(name) ~= "string" or name == "" then return guid end
    return name
end

-- Solo preparation. Nothing is sent and the raid-wide flag stays as it was.
-- IsInGroup is Wiki.lua:7267.
function LC.SaveLocalSheet(spec)
    if IsInGroup() then return false end
    if type(spec) ~= "table" then return false end
    local buttons, transmog = CleanButtons(spec.buttons, spec.transmog)
    if buttons == false then return false end
    return StoreSheet({
        council = spec.council == true,
        distributor = nil,
        buttons = buttons,
        transmog = transmog,
        rules = CleanRules(spec.rules),
        own = true,
    })
end

function LC.SheetDistributor()
    return sheet.distributor
end

function LC.PublishAsDistributor(spec)
    if not LC.MayEditSheet() then return false end
    return LC.PublishSheet(spec)
end

-- KASC drops the sender's own echo, so the sheet is stored before the send.
-- The same right is checked first: a sender who may not publish stores nothing
-- and sends nothing. An accepted sheet writes kartCouncilActive.
function LC.PublishSheet(spec)
    if type(spec) ~= "table" then return false end
    if not SheetFrom(UnitGUID("player")) then return false end
    local named = spec.distributor
    if named ~= nil and named ~= "" and not PlayerToken(named) then return false end
    local buttons, transmog = CleanButtons(spec.buttons, spec.transmog)
    if buttons == false then return false end
    -- A received sheet is forwarded whole, including when its council list is
    -- empty. `and/or` would treat that empty list as missing and snapshot the
    -- new lead's own names instead. An own sheet resolves the council again,
    -- because members arrive after the list was first written.
    local councilList
    if spec.keepCouncil then
        councilList = spec.councilList
    else
        councilList = SnapshotCouncil()
    end
    local parsed = {
        council = spec.council == true,
        distributor = PlayerToken(named),
        buttons = buttons,
        transmog = transmog,
        councilList = councilList,
        rules = CleanRules(spec.rules),
        own = spec.own == true,
    }
    if not StoreSheet(parsed) then return false end
    -- Record before the flag. Turning it off runs one roster pass, and that
    -- pass must see this send as already delivered.
    LC.NoteSheetBroadcast()
    ApplyCouncilFlag(parsed.council)
    sheetNonce = sheetNonce + 1
    KASC:Send("KA_SHEET:" .. SheetPayload(parsed) .. ":" .. sheetNonce,
        KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
    if not spec.keepCard then RefreshSheetCard() end
    return true
end

-- IsInRaid is Wiki.lua:7280. C_Timer.After is UITimerDocumentation.lua:8.
-- InCombatLockdown is Wiki.lua:7117.
-- UnitAffectingCombat is UnitDocumentation.lua:222.
local sentRoster = {}
local quietEpoch = 0
local combatPending = false

local function RosterNow()
    local set = {}
    for unit in KAUtil.EachGroupUnit() do
        local guid = UnitGUID(unit)
        if type(guid) == "string" and guid ~= "" then set[guid] = true end
    end
    return set
end

-- The lead's own field resolves to somebody the last sheet left out: a Northern Sky
-- nickname that arrived after the send. A member who left the raid does not count,
-- and a received sheet keeps the list it came with.
local function CouncilGrew()
    local saved = type(KART_Settings) == "table" and KART_Settings.lcSheet or nil
    if type(saved) ~= "table" or saved.own ~= true or saved.council ~= true then return false end
    local sent = {}
    for _, guid in ipairs(type(saved.councilList) == "table" and saved.councilList or {}) do
        sent[guid] = true
    end
    for _, guid in ipairs(SnapshotCouncil() or {}) do
        if not sent[guid] then return true end
    end
    return false
end

local function HasNewGuid(prev, now)
    for guid in pairs(now) do
        if not prev[guid] then return true end
    end
    return false
end

local function PlayerFighting()
    if InCombatLockdown() then return true end
    if type(UnitAffectingCombat) ~= "function" then return false end
    return UnitAffectingCombat("player") == true
end

-- A received sheet older than this is not this raid's sheet. Raid nights are
-- shorter. The next raid day is always later. "Older than" is strict.
local SHEET_MAX_AGE = 12 * 60 * 60

-- IsInRaid was true at least once since this load. A roster update before
-- that is the login gap, and it must not drop a sheet. Logging out in the
-- raid, and the raid dissolving while offline, fall to the twelve-hour limit.
local sawRaid = false

-- time is Core/Lua/os.lua:148. A received sheet with no time is expired too:
-- a row saved before this stamp existed, and nothing else.
local function ReceivedExpired(saved)
    if type(saved) ~= "table" or saved.own == true then return false end
    local at = saved.receivedAt
    if type(at) ~= "number" then return true end
    return time() - at > SHEET_MAX_AGE
end

local function DropExpiredSheet()
    if type(KART_Settings) ~= "table" then return false end
    if not ReceivedExpired(KART_Settings.lcSheet) then return false end
    KART_Settings.lcSheet = nil
    sheet.council = false
    sheet.distributor = nil
    sheet.buttons = nil
    sheet.transmog = nil
    sheet.councilList = nil
    sheet.rules = nil
    RefreshSheetCard()
    return true
end

-- Nil auto-send means on: the default is on, and an old profile has no key.
-- No saved sheet still sends: council off, default buttons. That is the
-- ground state, and it clears a raider who was left on from an older raid.
-- IsInRaid is Wiki.lua:7280.
local function AutoReady()
    if not IsInRaid() then return false end
    if not LC.MayEditSheet() then return false end
    if type(KART_Settings) ~= "table" or KART_Settings.lcAutoSendSheet == false then return false end
    return true
end

local function AutoSpec()
    local saved = type(KART_Settings) == "table" and KART_Settings.lcSheet or nil
    if type(saved) ~= "table" then
        return { council = false, distributor = nil, own = true }
    end
    local buttons, transmog = CleanButtons(saved.buttons, saved.transmog)
    if buttons == false then return nil end
    local spec = {
        council = saved.council == true,
        distributor = nil,
        buttons = buttons,
        transmog = transmog,
        rules = CleanRules(saved.rules),
        own = saved.own == true,
    }
    if saved.own ~= true then
        spec.keepCouncil = true
        spec.councilList = saved.councilList
    end
    return spec
end

function LC.NoteSheetBroadcast()
    sentRoster = RosterNow()
    quietEpoch = quietEpoch + 1
    combatPending = false
end

function LC.CoveredRosterCount()
    local n = 0
    for _ in pairs(sentRoster) do n = n + 1 end
    return n
end

local sendingAuto = false
local function DispatchAuto()
    if sendingAuto or not IsInRaid() or not AutoReady() then return end
    if PlayerFighting() then
        combatPending = true
        return
    end
    -- An expired received sheet is not forwarded. With it gone, the lead
    -- sends the off sheet, which is what a lead with no sheet does.
    DropExpiredSheet()
    local spec = AutoSpec()
    if not spec then return end
    combatPending = false
    -- Somebody joined: the same sheet again. The card can hold edits that are not sent yet.
    spec.keepCard = next(sentRoster) ~= nil
    sendingAuto = true
    local sent = LC.PublishSheet(spec)
    sendingAuto = false
    if sent and KART.RC and KART.RC.NoteCouncilNames then KART.RC.NoteCouncilNames() end
end

local function ScheduleQuiet()
    quietEpoch = quietEpoch + 1
    local epoch = quietEpoch
    C_Timer.After(5, function()
        if epoch ~= quietEpoch then return end
        if not IsInRaid() or not AutoReady() then return end
        local now = RosterNow()
        if next(sentRoster) and not HasNewGuid(sentRoster, now) and not CouncilGrew() then return end
        DispatchAuto()
    end)
end

-- A received sheet belongs to the raid it arrived in. Leaving that raid drops
-- it and returns this client to the RC path. An own sheet stays, and so does
-- the path. The first roster update of a login is not a leave.
-- IsInRaid is Wiki.lua:7280.
local function DropForeignSheet()
    if IsInRaid() or not sawRaid then return end
    if type(KART_Settings) ~= "table" then return end
    local saved = KART_Settings.lcSheet
    if type(saved) ~= "table" or saved.own == true then return end
    KART_Settings.lcSheet = nil
    sheet.council = false
    sheet.distributor = nil
    sheet.buttons = nil
    sheet.transmog = nil
    sheet.councilList = nil
    sheet.rules = nil
    RefreshSheetCard()
    ApplyCouncilFlag(false)
end

-- Raid form and a new lead send at once. A new guid, or a council name that only
-- now resolves, waits five quiet seconds.
-- Leaving the raid forgets the roster and a received sheet, so the next raid
-- sends again from whatever this client actually saved.
function LC.ConsiderAutoSend()
    if IsInRaid() then sawRaid = true end
    if not IsInRaid() then
        sentRoster = {}
        quietEpoch = quietEpoch + 1
        combatPending = false
        DropForeignSheet()
        if KART.RC and KART.RC.NoteCouncilNames then KART.RC.NoteCouncilNames() end
        return
    end
    if not AutoReady() then
        sentRoster = {}
        quietEpoch = quietEpoch + 1
        return
    end
    local now = RosterNow()
    -- A player who left is no longer covered. Coming back is a new guid.
    for guid in pairs(sentRoster) do
        if not now[guid] then sentRoster[guid] = nil end
    end
    if not next(sentRoster) then
        quietEpoch = quietEpoch + 1
        DispatchAuto()
        return
    end
    if HasNewGuid(sentRoster, now) or CouncilGrew() then ScheduleQuiet() end
end

function LC.FlushAutoSend()
    if not IsInRaid() then
        combatPending = false
        return
    end
    if not combatPending or PlayerFighting() then return end
    combatPending = false
    DispatchAuto()
end

function LC.SheetHash()
    return SheetPayload(sheet)
end

-- A test open carries this council and does not store it on the saved sheet.
function LC.HashWithCouncil(list)
    local council = {}
    if type(list) == "table" then
        for i = 1, #list do
            if type(list[i]) == "string" then council[#council + 1] = list[i] end
        end
    end
    return SheetPayload({
        council = sheet.council,
        distributor = sheet.distributor,
        buttons = sheet.buttons,
        transmog = sheet.transmog,
        councilList = council,
        rules = sheet.rules,
    })
end

-- Fixed. Configured texts start at 2. LC4's auto-pass and the vote window
-- both call this, so a later change cannot leave one of them behind.
function LC.PassIndex()
    return 1
end

-- The vote file replaces this with the same call when it loads. The loot
-- sim does not load that file, and the auto-pass still has to use this name.
KART.LCVote = KART.LCVote or {}
function KART.LCVote.PassIndex()
    return LC.PassIndex()
end

-- The live sheet. A missing list is the built-in one, not an empty window.
function LC.SheetButtons()
    if type(sheet.buttons) ~= "table" then return DefaultCopy() end
    return CopyList(sheet.buttons), sheet.transmog
end

-- A sixth field is the rules number. The button and council readers below
-- read the five fields in front of it.
local function WithoutRules(hash)
    return hash:match("^([01]:[^:]*:[^:]*:[^:]*:[^:]*):%d+$") or hash
end

-- The session's rules, frozen on its open event like the buttons and the
-- council. A hash without the sixth field is every rule off.
function LC.RulesFromHash(hash)
    if type(hash) ~= "string" then return RulesSet(nil) end
    local field = hash:match("^[01]:[^:]*:[^:]*:[^:]*:[^:]*:(%d+)$")
    return RulesSet(tonumber(field))
end

-- The live sheet's rules, for the card. A running session reads its hash.
function LC.SheetRules()
    return RulesSet(sheet.rules)
end

-- Booleans in, the sheet number out. nil is every rule off.
function LC.RulesNumber(set)
    return RulesNumber(set)
end

-- The open event stores this hash and nothing else about the buttons. A short
-- hash, or none, is the built-in list. A tail that does not decode is too.
-- Five fields are flag, distributor, buttons, mark, council. Four are buttons
-- only. The council field is not a button list.
function LC.ButtonsFromHash(hash)
    if type(hash) ~= "string" then return DefaultCopy() end
    hash = WithoutRules(hash)
    local head, guid, blob, markField = hash:match("^([01]):([^:]*):([^:]*):([^:]*):([^:]*)$")
    if head then
        if type(guid) ~= "string" then return DefaultCopy() end
        local list, mark, ok = ButtonsOf(blob, markField)
        if not ok or not list then return DefaultCopy() end
        return list, mark
    end
    head, guid, blob, markField = hash:match("^([01]):([^:]*):([^:]*):([^:]*)$")
    if not head or type(guid) ~= "string" or not blob then return DefaultCopy() end
    local list = DecodeList(blob)
    if not list then return DefaultCopy() end
    local mark, ok = ParseMark(markField, #list)
    if not ok then return DefaultCopy() end
    return list, mark
end

-- Field five of the session hash. A short hash, or a blob that will not
-- decode, is nobody: the local rcCouncilMembers field is not a fallback.
function LC.CouncilFromHash(hash)
    if type(hash) ~= "string" then return {} end
    hash = WithoutRules(hash)
    local blob = select(5, hash:match("^([01]):([^:]*):([^:]*):([^:]*):([^:]*)$"))
    if type(blob) ~= "string" or blob == "" then return {} end
    return DecodeCouncil(blob) or {}
end

function LC.InSessionCouncil(guid, state)
    return InSessionList(state, guid)
end

-- Votes go to the session's council list. allVote opens them to everyone the
-- open event listed. Giving, correcting, and taking back stay with OnAsk.
function LC.MayVote(state, guid)
    if type(state) ~= "table" or state.closed or not state.sessionId then return false end
    if type(guid) ~= "string" or guid == "" then return false end
    if InSessionList(state, guid) then return true end
    if not LC.RulesFromHash(state.sheetHash).allVote then return false end
    return type(state.raid) == "table" and state.raid[guid] == true
end

-- The panel is the writer's and the council's. allView, or allVote, which
-- needs it, opens it read-only to everyone the open event listed.
function LC.MayViewPanel(state, guid)
    if type(state) ~= "table" or type(guid) ~= "string" or guid == "" then return false end
    if state.writer == guid or InSessionList(state, guid) then return true end
    local rules = LC.RulesFromHash(state.sheetHash)
    if not (rules.allView or rules.allVote) then return false end
    return type(state.raid) == "table" and state.raid[guid] == true
end

local function SheetAccepted(sender)
    return SheetFrom(TransportGUID(sender))
end

-- A new lead forwards the stored sheet, so the client that wrote it hears its own
-- text back. It stays that client's sheet: it still adds a late council name, and
-- it survives the end of the raid. One changed field makes it the new lead's.
-- The live sheet is compared, not the saved row: a damaged row must not raise here.
local function IsOwnEcho(spec)
    local saved = type(KART_Settings) == "table" and KART_Settings.lcSheet or nil
    return type(saved) == "table" and saved.own == true and SheetPayload(sheet) == SheetPayload(spec)
end

local function OnSheet(payload, ctx)
    local test = KART.LCTest
    if test and test.Abort then test.Abort() end
    local spec = ParseSheet(payload)
    if not spec then return end
    if not SheetAccepted(ctx and ctx.sender) then return end
    spec.own = IsOwnEcho(spec)
    if not StoreSheet(spec) then return end
    -- The lead must not answer a sheet he just accepted. A raider does not
    -- record the roster: becoming lead later still has to forward this sheet.
    if LC.MayEditSheet() then LC.NoteSheetBroadcast() end
    ApplyCouncilFlag(spec.council)
    RefreshSheetCard()
end

-- Registered at load, including while the council is off. Otherwise a client
-- in Aus would never hear the flip. This is not a council prefix.
KASC:RegisterMessage("KA_SHEET", { payload = true, group = true }, OnSheet)

function LC.Writer()
    return SheetWriter()
end

-- False only for someone who is certainly not in the group. A unit whose GUID
-- cannot be read, as on a loading screen, may be that person.
function LC.InGroup(guid)
    for unit in KAUtil.EachGroupUnit() do
        local have = UnitGUID(unit)
        if type(have) ~= "string" or have == guid then return true end
    end
    return false
end

function LC.Reset()
    if KART.LCTrade and KART.LCTrade.CarryInstall then KART.LCTrade.CarryInstall(nil) end
    sessions = {}
    currentId = nil
    askedAt = {}
    openGaps = {}
    repliedAt = {}
    held = {}
    notedVersion = {}
    timerEpoch = timerEpoch + 1
    pokeEpoch = pokeEpoch + 1
    sawOpen, sawEnd = false, false
    nextSeq = 0
    geared = {}
    LC.diag.sent = 0
    LC.diag.retried = 0
    LC.diag.dropped = 0
    LC.diag.gapRequested = 0
end

function LC.State(sessionId)
    if sessionId == nil then
        if not currentId then return nil end
        return sessions[currentId]
    end
    return sessions[sessionId]
end

-- The test module cannot see these tables. Dropping the test session leaves
-- every other session, and puts the previous one back only while it is still here.
function LC.DropTest(testId, previousId)
    if type(testId) ~= "string" or testId == "" then return end
    sessions[testId] = nil
    geared[testId] = nil
    askedAt[testId] = nil
    openGaps[testId] = nil
    local kept = {}
    for i = 1, #held do
        local body = held[i] and held[i].body
        local id = type(body) == "table" and body.sessionId
        if id ~= testId then kept[#kept + 1] = held[i] end
    end
    held = kept
    if currentId ~= testId then return end
    if type(previousId) == "string" and sessions[previousId] then
        currentId = previousId
        return
    end
    currentId = nil
end

-- ===== Announce -----------------------------------------------------------------------
-- The announce rule: the writer posts each new give, correction, and take-back
-- to raid chat. Only LC.Broadcast calls this, after a fresh apply, so a wire
-- copy, a gap replay, and a reload restore never post. English on every client
-- (Max, 2026-12-24). A locked chat drops the line (Max, 2026-12-24): nothing
-- is handed out during a boss, and trash has no lock.
-- C_ChatInfo.SendChatMessage is ChatInfoDocumentation.lua:221. A line over 255
-- bytes does not arrive; BuffCheckerWindow's CHAT_MSG_MAX is the same cap.
local ANNOUNCE = { CL_GIVEN = true, CL_CORRECTED = true, CL_TAKEN_BACK = true }
local CHAT_MAX = 255

-- A stray pipe is an escape code in chat. Names and reasons lose theirs.
-- A secret or a non-string is nil: the caller cannot read it.
local function ChatSafe(text)
    local plain = KAUtil.ReadableString(text)
    if not plain then return nil end
    return (plain:gsub("|", ""))
end

-- The item link is never cut. The reason goes first, then the name. A link
-- that does not fit on its own leaves no line.
local function AnnounceLine(lead, item, name, reason)
    local head = lead .. item
    if #head > CHAT_MAX then return nil end
    if name == "" then return head end
    local arrow = " -> "
    local room = CHAT_MAX - #head - #arrow
    if room < 1 then return head end
    name = CutBytes(name, room)
    if name == "" then return head end
    local line = head .. arrow .. name
    if reason == "" then return line end
    room = CHAT_MAX - #line - 3
    if room < 1 then return line end
    reason = CutBytes(reason, room)
    if reason == "" then return line end
    return line .. " (" .. reason .. ")"
end

local function AnnounceText(state, ev)
    local dropKey = Guid(ev.dropKey)
    local drop = dropKey and state.drops and state.drops[dropKey]
    local item = LC.ItemText(drop)
    if item == "" and type(ev.item) == "string" then item = ev.item end
    if item == "" then return nil end
    if ev.kind == "CL_TAKEN_BACK" then return AnnounceLine("[KART] Taken back: ", item, "", "") end
    local award = LCSession.Award(state, dropKey)
    if type(award) ~= "table" or not Guid(award.winnerGUID) then return nil end
    -- A name this client cannot read leaves no line, not a line without a winner.
    local name = ChatSafe(LC.PersonName(award.winnerGUID))
    if not name or name == "" then return nil end
    local reason = ChatSafe(award.reason) or ""
    local lead = ev.kind == "CL_CORRECTED" and "[KART] Corrected: " or "[KART] "
    return AnnounceLine(lead, item, name, reason)
end

-- IsInRaid is Wiki.lua:7280. IsInGroup is Wiki.lua:7267. Alone there is no chat.
local function AnnounceChannel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

-- Broadcast applies only the writer's own events (SenderOk), so the writer
-- is the only poster. SendChat without hold drops the line while KASC holds
-- chat (CommsRestricted: an encounter or the chat lockdown).
local function Announce(ev)
    if not ANNOUNCE[ev.kind] then return end
    local state = Guid(ev.sessionId) and sessions[ev.sessionId]
    if type(state) ~= "table" or state.test then return end
    local test = KART.LCTest
    if test and test.Active and test.Active() then return end
    if not LC.RulesFromHash(state.sheetHash).announce then return end
    local channel = AnnounceChannel()
    local line = channel and AnnounceText(state, ev)
    if not line then return end
    KAUtil.SendChat(line, channel)
end

-- ===== Send ---------------------------------------------------------------------------

function LC.Broadcast(ev)
    if not CouncilOn() then return false, "off" end
    if type(ev) ~= "table" or type(ev.kind) ~= "string" then return false, "bad" end
    if ev.kind ~= "CL_OPENED" and not Guid(ev.sessionId) and currentId then
        ev.sessionId = currentId
    end
    if ev.kind == "CL_GIVEN" and type(ev.awardedAt) ~= "number" then
        ev.awardedAt = GetServerTime()
    end
    local ok, why = ApplyOrdered(ev, UnitGUID("player"))
    if why == "sheet" or why == "bad" or why == "sender" or why == "generation" or why == "gap" then
        return ok, why
    end
    -- The chat line comes after the send or the hold, and a throw in it is
    -- swallowed: an announce must never keep an applied event off the wire.
    local fresh = ok and why ~= "dup"
    -- The local log is already applied. The send waits out the restriction, in order.
    if KASC.CommsRestricted() then
        Hold({
            kind = ev.kind,
            body = CopyEvent(ev),
            author = UnitGUID("player"),
            seq = AllocSeq(),
        })
        NoteSession(ev, ok, why)
        if fresh then pcall(Announce, ev) end
        return ok, why
    end
    -- A lockdown can end without either release hook. Older events leave first.
    -- The open is on the wire before this client writes its own pass, so a peer
    -- already has the session when the answer arrives.
    FlushHeld()
    SendRaw(ev.kind, ev, UnitGUID("player"), nil, nil, nil)
    NoteSession(ev, ok, why)
    if fresh then pcall(Announce, ev) end
    return ok, why
end

-- A window click after a restricted open. Ordered events leave first, then the
-- writer's own gear snapshot if that open never put it on the wire.
function LC.OnClick()
    if not CouncilOn() or KASC.CommsRestricted() then return false end
    FlushHeld()
    local loot = KART.LCLoot
    if loot and loot.EnsureGear then return loot.EnsureGear() end
    return false
end

-- A click asks the writer to give, correct, or take an award back. A missing
-- action is a give, and that whisper leaves the field off. The writer writes
-- the ordered event. Anyone else whispers CL_ASK. A restriction sends neither.
-- why is an optional fixed reason key (LC.AwardReasons) for a give or a
-- correction. The plain Award click sends no why; the writer then writes the
-- answer reason, and does the same for a key outside the fixed set.
function LC.AskAward(dropKey, winnerGUID, action, why)
    if not CouncilOn() or KASC.CommsRestricted() then return false end
    local state = currentId and sessions[currentId]
    local me = UnitGUID("player")
    if not state or state.closed or not state.sessionId or not me then return false end
    local kind = AskKind(action)
    if not kind then return false end
    local drop = Guid(dropKey)
    local winner = Guid(winnerGUID)
    if not AskFits(state, kind, drop, winner) then return false end
    if me == state.writer then
        local ev = WriteAsked(state, kind, drop, winner, me, why)
        if not ev then return false end
        return LC.Broadcast(ev)
    end
    local writer = Guid(state.writer)
    local name = writer and WhisperDest(Identity.FindUnitForKey(writer))
    if not name then return false end
    local body = {
        kind = "CL_ASK",
        dropKey = drop,
        sessionId = state.sessionId,
    }
    if winner then body.winnerGUID = winner end
    if kind ~= "give" then body.action = kind end
    if kind ~= "takeback" and FixedReason(why) then body.why = why end
    return SendRaw("CL_ASK", body, me, writer, "WHISPER", name)
end

-- The player's own answer, ballot, or gear. Applied here first, then sent.
-- A restriction keeps the local row and does not queue the message. An own
-- answer is marked on its row and leaves once the chat opens.
function LC.SendFree(ev)
    if not CouncilOn() then return false, "off" end
    if type(ev) ~= "table" or not FREE[ev.kind] then return false, "bad" end
    local state = currentId and sessions[currentId]
    if not state or state.closed or not state.sessionId then return false, "bad" end
    local me = UnitGUID("player")
    if not Guid(ev.senderGUID) then ev.senderGUID = me end
    if not Guid(ev.playerGUID) then ev.playerGUID = me end
    local ok, why = LCSession.TakeLoose(state, ev, LC.CouncilFromHash(state.sheetHash),
        LC.RulesFromHash(state.sheetHash))
    if not ok then return false, why end
    PokeWindows(ev.kind)
    if KASC.CommsRestricted() then
        if ev.kind == "CL_ANSWER" then state.answers[ev.dropKey][ev.playerGUID].unsent = true end
        return true, why
    end
    SendRaw(ev.kind, ev, me, nil, nil, nil)
    return true
end

-- The row holds the latest answer, so a drop answered twice sends once. The
-- listener runs before the held events leave; the raid needs a held open first.
KASC:WhenChatOpens(function()
    FlushHeld()
    local state = currentId and sessions[currentId]
    if not state or state.closed then return end
    local me = UnitGUID("player")
    for dropKey, rows in pairs(state.answers) do
        local row = rows[me]
        if row and row.unsent then
            row.unsent = nil
            SendRaw("CL_ANSWER", {
                kind = "CL_ANSWER",
                dropKey = dropKey,
                playerGUID = me,
                senderNo = row.senderNo,
                index = row.index,
                note = row.note,
            }, me)
        end
    end
end)

-- The holder's own reading. Not ordered, not stored, not retried, and not held.
-- A report may name only the character who sends it. The writer turns it into
-- CL_HELD. A second report does not replace a GUID that is already recorded.
function LC.SendReport(ev)
    if not CouncilOn() then return false end
    if type(ev) ~= "table" then return false end
    local me = UnitGUID("player")
    if ev.playerGUID ~= me or not Guid(ev.dropKey) then return false end
    ev.kind = "CL_REPORT"
    if KASC.CommsRestricted() then return false end
    -- The writer does not whisper to himself over the raid channel.
    local state = currentId and sessions[currentId]
    if state and state.writer == me then
        OnReport({ body = ev }, me)
        return true
    end
    return SendRaw("CL_REPORT", ev, me, nil, nil, nil)
end

-- Installs a saved row over the live log and drops anything that was in flight.
-- No row leaves the live log where it is: a login without a table does not ask.
-- A session older than four hours, and a waiting kill older than three, are
-- already gone from the row Load returns.
local function Adopt(state)
    sessions = {}
    sessions[state.sessionId] = state
    currentId = state.sessionId
    askedAt = {}
    openGaps = {}
    repliedAt = {}
    held = {}
    timerEpoch = timerEpoch + 1
end

-- The card paints whatever is in memory. SavedVariables are adopted even while
-- the path is off, and a live session is not loaded in that case.
function LC.AdoptSaved()
    -- Login and reload do not drop a sheet just because the roster is not in
    -- yet. A received sheet older than twelve hours, or one with no time, is
    -- dropped here. The path flag is cleared directly, before SyncBound, so
    -- the council does not bind for a sheet this load is dropping. A later
    -- leave uses ApplyCouncilFlag instead.
    if DropExpiredSheet() and type(KART_Settings) == "table" then
        KART_Settings.kartCouncilActive = false
        if KART.RefreshLootChip then KART.RefreshLootChip() end
    end
    ApplySavedSheet()
    RefreshSheetCard()
end

-- True when a session or items to hand over came back.
function LC.Load()
    LC.AdoptSaved()
    if not FlagOn() then return end
    local state, waiting, carry = LCSession.Load()
    local trade = KART.LCTrade
    if trade and trade.CarryInstall then trade.CarryInstall(carry) end
    if state == nil and waiting == nil then return carry ~= nil end
    if type(state) == "table" and type(state.sessionId) == "string" and state.sessionId ~= "" then
        Adopt(state)
    end
    local loot = KART.LCLoot
    if loot and loot.Install then loot.Install(waiting) end
    if loot and loot.ArmReloadRead then loot.ArmReloadRead() end
    return state ~= nil or carry ~= nil
end

function LC.OnLogin()
    LC.Load()
end

-- Event.lua:1124. A zone change uses the same event and must not reload.
-- Event.lua:1147. PLAYER_LOGOUT has no payload and also fires on /reload.
local function OnFrameEvent(_, event, isInitialLogin, isReloadingUi)
    -- Event.lua:1022. A lead change can arrive without GROUP_ROSTER_UPDATE.
    -- Registered below even while the path is off, because the off sheet is
    -- what a new lead sends.
    if event == "PARTY_LEADER_CHANGED" then
        LC.ConsiderAutoSend()
        return
    end
    if not FlagOn() then return end
    if event == "PLAYER_LOGOUT" then
        Persist()
        return
    end
    if not (isInitialLogin or isReloadingUi) then return end
    if not LC.Load() then return end
    -- The group is not there yet on the loading screen itself.
    C_Timer.After(2, function()
        if KART.LCWindows and KART.LCWindows.Reopen then KART.LCWindows.Reopen() end
    end)
end

-- Created at load so the harness stamps this client's frame owner. Events
-- register only while the switch is on. AceComm is embedded on `comm`:
-- UnregisterComm(self) errors when self is the library (CallbackHandler-1.0.lua:144).
local entering = CreateFrame("Frame")
entering:SetScript("OnEvent", OnFrameEvent)
entering:RegisterEvent("PARTY_LEADER_CHANGED")

local comm = {}
AceComm:Embed(comm)

local function DropLive()
    if KART.LCTrade and KART.LCTrade.CarryInstall then KART.LCTrade.CarryInstall(nil) end
    sessions = {}
    currentId = nil
    held = {}
    askedAt = {}
    openGaps = {}
    repliedAt = {}
    geared = {}
    timerEpoch = timerEpoch + 1
    local vote = KART.LCVote
    local panel = KART.LCPanel
    local trade = KART.LCTrade
    if vote and vote.Hide then vote.Hide() end
    if panel and panel.Hide then panel.Hide() end
    if trade and trade.Hide then trade.Hide() end
end

-- Idempotent. Turning off drops the live log and the waiting sends. It does
-- not delete the saved row and it does not clear the loot queue. Turning on
-- does not load. Stufe 6c is what writes kartCouncilActive and calls this.
function LC.SyncBound()
    local on = FlagOn()
    if on == hooksOn then return end
    hooksOn = on
    local loot = KART.LCLoot
    if on then
        comm:RegisterComm(PREFIX, OnComm)
        comm:RegisterComm(BULK, OnComm)
        entering:RegisterEvent("PLAYER_ENTERING_WORLD")
        entering:RegisterEvent("PLAYER_LOGOUT")
        if loot and loot.Bind then loot.Bind(true) end
    else
        comm:UnregisterComm(PREFIX)
        comm:UnregisterComm(BULK)
        entering:UnregisterEvent("PLAYER_ENTERING_WORLD")
        entering:UnregisterEvent("PLAYER_LOGOUT")
        if loot and loot.Bind then loot.Bind(false) end
        DropLive()
        -- The companion skipped its hooks while the council was on. One roster pass
        -- installs them. No roster event has to arrive first, and RC_AWARD stays
        -- registered only from RC.Enable.
        -- FlagOn is nil without settings, so the file-load call flips hooksOn
        -- false -> nil and the ADDON_LOADED call nil -> false. That second off pass
        -- is the roster pass that pushes the council to RC after a reload, because
        -- RC.OnRosterUpdate skipped the first one. A boolean FlagOn would drop it.
        local rc = KART.RC
        if rc and rc.OnRosterUpdate then rc.OnRosterUpdate() end
    end
    if KART.LCTrade and KART.LCTrade.OnBound then KART.LCTrade.OnBound(on) end
end
