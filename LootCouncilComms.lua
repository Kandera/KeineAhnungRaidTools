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
-- The packed text is a stand-in until the codec in Stufe 3.
-- While comms are restricted, ordered broadcasts wait in order and leave when KASC
-- releases its own held sends. A gap question that does not leave sets no lock.
-- No frame, no ticker, no saved variables. Login and Load do not ask.

local PREFIX = "KARTCL"
local BULK = "KARTCLB"
local PROTO = 1
local ASK_PAUSE = 5
local MAX_DEPTH = 8
local MAX_MAP = 256

local sheet = { distributor = nil }
local sessions = {}
local currentId = nil
local askedAt = {}
local openGaps = {}
local repliedAt = {}
local held = {}

local function CouncilOn()
    return KART_Settings and KART_Settings.kartCouncilActive == true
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

-- ===== Pack ---------------------------------------------------------------------------
-- Length-prefixed so a colon inside a GUID or an item string is just text.
-- Stufe 3 replaces this with the CBOR envelope. The fields stay the same.

local function KeyLess(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return ta < tb end
    return a < b
end

local function PackValue(value, out)
    local kind = type(value)
    if value == nil then
        out[#out + 1] = "0"
        return
    end
    if kind == "boolean" then
        out[#out + 1] = value and "T" or "F"
        return
    end
    if kind == "number" then
        local text = tostring(value)
        out[#out + 1] = "N" .. #text .. ":" .. text
        return
    end
    if kind == "string" then
        out[#out + 1] = "S" .. #value .. ":" .. value
        return
    end
    if kind ~= "table" then
        out[#out + 1] = "0"
        return
    end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, KeyLess)
    out[#out + 1] = "M" .. #keys .. ":"
    for i = 1, #keys do
        PackValue(keys[i], out)
        PackValue(value[keys[i]], out)
    end
end

local function Pack(value)
    local out = {}
    PackValue(value, out)
    return table.concat(out)
end

local ReadScalar, ReadMap, UnpackAt

ReadScalar = function(text, index, tag)
    local lenText, nextIndex = text:match("^(%d+):()", index + 1)
    local len = tonumber(lenText)
    if not len or not nextIndex or len < 0 then return nil, index, false end
    if nextIndex + len - 1 > #text then return nil, index, false end
    local raw = text:sub(nextIndex, nextIndex + len - 1)
    if tag == "N" then
        local n = tonumber(raw)
        if type(n) ~= "number" then return nil, index, false end
        return n, nextIndex + len, true
    end
    return raw, nextIndex + len, true
end

-- A nil key is a failed parse. A nil value (tag 0) is allowed and is not a key.
ReadMap = function(text, index, depth)
    local countText, nextIndex = text:match("^(%d+):()", index + 1)
    local count = tonumber(countText)
    if not count or not nextIndex or count < 0 or count > MAX_MAP then
        return nil, index, false
    end
    local unpacked = {}
    local cursor = nextIndex
    for _ = 1, count do
        local key, afterKey, keyOk = UnpackAt(text, cursor, depth + 1)
        if not keyOk then return nil, index, false end
        if type(key) ~= "string" and type(key) ~= "number" then return nil, index, false end
        local item, afterItem, itemOk = UnpackAt(text, afterKey, depth + 1)
        if not itemOk then return nil, index, false end
        unpacked[key] = item
        cursor = afterItem
    end
    return unpacked, cursor, true
end

UnpackAt = function(text, index, depth)
    if depth > MAX_DEPTH or type(index) ~= "number" or index > #text then
        return nil, index, false
    end
    local tag = text:sub(index, index)
    if tag == "0" then return nil, index + 1, true end
    if tag == "T" then return true, index + 1, true end
    if tag == "F" then return false, index + 1, true end
    if tag == "N" or tag == "S" then return ReadScalar(text, index, tag) end
    if tag == "M" then return ReadMap(text, index, depth) end
    return nil, index, false
end

local function Unpack(text)
    if type(text) ~= "string" or text == "" then return nil end
    local value, _, ok = UnpackAt(text, 1, 1)
    if not ok or type(value) ~= "table" then return nil end
    return value
end

local function OptionalString(value)
    return value == nil or type(value) == "string"
end

local function DecodeText(text)
    if type(text) ~= "string" then return nil end
    if text:sub(1, #BULK + 1) == BULK .. ":" then text = text:sub(#BULK + 2) end
    if text:sub(1, #PREFIX + 1) == PREFIX .. ":" then text = text:sub(#PREFIX + 2) end
    local kind, _, packed = text:match("^([^:]+):(%d+):(.*)$")
    if type(kind) ~= "string" or kind == "" then return nil end
    if type(packed) ~= "string" or packed == "" then return nil end
    local envelope = Unpack(packed)
    if type(envelope) ~= "table" or envelope.kind ~= kind then return nil end
    if type(envelope.proto) ~= "number" or envelope.proto ~= PROTO then return nil end
    if not OptionalString(envelope.dest) or not OptionalString(envelope.scope) then return nil end
    if not OptionalString(envelope.sender) or type(envelope.body) ~= "table" then return nil end
    return envelope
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

local function SheetAllows(ev)
    local want = SheetWriter()
    return want ~= nil and ev.writer == want
end

-- ===== Wire ---------------------------------------------------------------------------

function LC.Encode(kind, body, author, dest)
    local logNo = 0
    if type(body) == "table" and type(body.logNo) == "number" then logNo = body.logNo end
    local envelope = {
        proto = PROTO,
        kind = kind,
        dest = dest,
        scope = "council",
        sender = author,
        body = body,
    }
    return kind .. ":" .. tostring(logNo) .. ":" .. Pack(envelope)
end

function LC.Decode(text)
    local ok, env = pcall(DecodeText, text)
    if not ok or type(env) ~= "table" then return nil end
    return env
end

-- Stufe 3 reads the fourth argument (false means the send failed). This step only
-- keeps the callback on the call. The three delays are not scheduled here.
local function OnSent()
end

local function Channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return "RAID"
end

local function SendRaw(kind, body, author, dest, channel, target)
    if not CouncilOn() then return false end
    if KASC.CommsRestricted() then return false end
    AceComm:SendCommMessage(PREFIX, LC.Encode(kind, body, author, dest), channel or Channel(), target, "NORMAL", OnSent)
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
        SendRaw(item.kind, item.body, item.author, item.dest, item.channel, item.target)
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

local function NoteAward(ev)
    local LH = KART.LH
    if not LH or not LH.Put or not Guid(ev.dropKey) then return end
    if type(ev.awardedAt) ~= "number" then return end
    local _, epoch = LH.EnsureStore()
    LH.Put({
        id = ev.dropKey,
        epoch = epoch,
        time = ev.awardedAt,
        item = ev.item or "",
        winner = ev.winnerGUID or "",
        reason = ev.reason or "",
    })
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
    if sent then return end
    askedAt[state.sessionId] = nil
    openGaps[state.sessionId] = nil
end

local function ApplyOrdered(ev, author)
    if type(ev) ~= "table" or type(ev.kind) ~= "string" then return false, "bad" end
    if ev.kind == "CL_OPENED" and not SheetAllows(ev) then return false, "sheet" end
    local id = Guid(ev.sessionId)
    if not id then return false, "bad" end
    local state = sessions[id]
    local created = false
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
    if ok and reason ~= "dup" and ev.kind == "CL_GIVEN" then NoteAward(ev) end
    if reason == "gap" then Ask(state, ev.logNo) end
    if ok and reason ~= "dup" then NoteCaught(state) end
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

local function OnComm(_, text, distribution, sender)
    if not KAUtil.IsFullNameInGroup(sender) then return end
    if not CouncilOn() or type(text) ~= "string" then return end
    local ok, env = pcall(LC.Decode, text)
    if not ok or type(env) ~= "table" then return end
    local transport = TransportGUID(sender)
    if env.kind == "CL_GAP" then
        OnGap(env, sender, transport)
        return
    end
    if type(env.body) ~= "table" or env.body.kind ~= env.kind then return end
    local author = AuthorFor(env.body, env, distribution, transport)
    if not author then return end
    ApplyOrdered(env.body, author)
end

-- Registered at load. The handler returns before decode while the flag is off,
-- which is the same as registering only when the switch exists.
AceComm:RegisterComm(PREFIX, OnComm)
AceComm:RegisterComm(BULK, function() end)

-- ===== Public -------------------------------------------------------------------------

function LC.SetSheet(spec)
    sheet.distributor = spec and spec.distributor or nil
end

function LC.Reset()
    sessions = {}
    currentId = nil
    askedAt = {}
    openGaps = {}
    repliedAt = {}
    held = {}
end

function LC.State(sessionId)
    if sessionId == nil then
        if not currentId then return nil end
        return sessions[currentId]
    end
    return sessions[sessionId]
end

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
    -- The local log is already applied. The send waits out the restriction, in order.
    -- Retries and the three delays stay in Stufe 3.
    if KASC.CommsRestricted() then
        held[#held + 1] = {
            kind = ev.kind,
            body = CopyEvent(ev),
            author = UnitGUID("player"),
        }
        return ok, why
    end
    -- A lockdown can end without either release hook. Older events leave first.
    FlushHeld()
    SendRaw(ev.kind, ev, UnitGUID("player"), nil, nil, nil)
    return ok, why
end

-- A login and a load do not ask the writer and do not send the sheet.
function LC.OnLogin()
end

function LC.Load()
end
