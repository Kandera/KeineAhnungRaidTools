local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LC = KART.LC or {}
local LC = KART.LC
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")
local Identity = KASC.Identity

-- Two clients on one session log.
-- The reducer stays in LootCouncilSession. This file routes a new session onto a fresh
-- Blank, checks CL_OPENED against the published sheet, and asks the writer for a hole.
-- Sends go through KASC:Send. KASC owns the single addon prefix, so the council token
-- on that prefix is KARTCL. The packed text is a stand-in until the codec in Stufe 3.
-- No frame, no ticker, no saved variables. Login and Load do not ask.

local TOKEN = "KARTCL"
local PROTO = 1

local sheet = { distributor = nil }
local sessions = {}
local currentId = nil
local asked = {}

local function CouncilOn()
    return KART_Settings and KART_Settings.kartCouncilActive == true
end

local function Guid(value)
    if type(value) == "string" and value ~= "" then return value end
    return nil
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

local function UnpackAt(text, index)
    local tag = text:sub(index, index)
    if tag == "0" then return nil, index + 1 end
    if tag == "T" then return true, index + 1 end
    if tag == "F" then return false, index + 1 end
    if tag == "N" or tag == "S" then
        local lenText, nextIndex = text:match("^(%d+):()", index + 1)
        local len = tonumber(lenText)
        if not len or not nextIndex then return nil, index + 1 end
        local raw = text:sub(nextIndex, nextIndex + len - 1)
        if tag == "N" then return tonumber(raw), nextIndex + len end
        return raw, nextIndex + len
    end
    if tag ~= "M" then return nil, index + 1 end
    local countText, nextIndex = text:match("^(%d+):()", index + 1)
    local count = tonumber(countText)
    if not count or not nextIndex then return nil, index + 1 end
    local unpacked = {}
    local cursor = nextIndex
    for _ = 1, count do
        local key, afterKey = UnpackAt(text, cursor)
        local item, afterItem = UnpackAt(text, afterKey)
        unpacked[key] = item
        cursor = afterItem
    end
    return unpacked, cursor
end

local function Unpack(text)
    if type(text) ~= "string" or text == "" then return nil end
    local value = UnpackAt(text, 1)
    if type(value) ~= "table" then return nil end
    return value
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
    return TOKEN .. ":" .. kind .. ":" .. tostring(logNo) .. ":" .. Pack(envelope)
end

function LC.Decode(text)
    if type(text) ~= "string" then return nil end
    if text:sub(1, #TOKEN + 1) == TOKEN .. ":" then text = text:sub(#TOKEN + 2) end
    local kind, _, packed = text:match("^([^:]+):(%d+):(.*)$")
    if not kind or type(packed) ~= "string" or packed == "" then return nil end
    local envelope = Unpack(packed)
    if type(envelope) ~= "table" or envelope.kind ~= kind then return nil end
    if envelope.proto ~= PROTO then return nil end
    return envelope
end

local function SendRaw(kind, body, author, dest, channel, target)
    if not CouncilOn() then return end
    KASC:Send(LC.Encode(kind, body, author, dest), channel, target, { prio = "NORMAL" })
end

-- The author of an ordered event is the writer who sent it. CL_WRITER is sent by the
-- writer who is handing the pen on, not by the writer the event names.
local function AuthorOf(state, logNo)
    local writer = nil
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

local function Route(ev)
    if ev.kind == "CL_OPENED" then
        local id = Guid(ev.sessionId)
        if not id then return nil, "bad" end
        local state = sessions[id]
        if not state then
            state = LCSession.Blank()
            sessions[id] = state
        end
        currentId = id
        return state
    end
    if not currentId then return nil, "bad" end
    return sessions[currentId]
end

local function NoteAward(ev)
    local LH = KART.LH
    if not LH or not LH.Put or not Guid(ev.dropKey) then return end
    LH.Put({
        id = ev.dropKey,
        time = ev.time,
        item = ev.item or "",
        winner = ev.winnerGUID or "",
        reason = ev.reason or "",
    })
end

local function Ask(state)
    if not state.sessionId or state.closed then return end
    local writer = Guid(state.writer)
    if not writer then return end
    local have = state.logNo or 0
    if asked[state.sessionId] == have then return end
    local unit = Identity.FindUnitForKey(writer)
    local name = unit and UnitName(unit)
    if not name then return end
    asked[state.sessionId] = have
    SendRaw("CL_GAP", { logNo = have, sessionId = state.sessionId }, UnitGUID("player"), writer, "WHISPER", name)
end

local function ApplyOrdered(ev, author)
    if type(ev) ~= "table" then return false, "bad" end
    if ev.kind == "CL_OPENED" and not SheetAllows(ev) then return false, "sheet" end
    local state, why = Route(ev)
    if not state then return false, why or "bad" end
    local ok, reason = LCSession.TakeOrdered(state, ev, author)
    if ok and reason ~= "dup" and ev.kind == "CL_GIVEN" then NoteAward(ev) end
    if reason == "gap" then Ask(state) end
    return ok, reason
end

-- The person who was asked answers, even after handing the pen on. The asker who missed
-- CL_WRITER still has the previous writer. Each event goes out with the author who sent it.
local function OnGap(env, fromName)
    if type(fromName) ~= "string" or fromName == "" then return end
    if UnitGUID("player") ~= env.dest then return end
    local body = env.body
    if type(body) ~= "table" then return end
    local id = Guid(body.sessionId)
    local state = id and sessions[id]
    if not state or type(body.logNo) ~= "number" then return end
    local events = LCSession.After(state, body.logNo)
    for i = 1, #events do
        local ev = events[i]
        SendRaw(ev.kind, ev, AuthorOf(state, ev.logNo), nil, "WHISPER", fromName)
    end
end

local function OnCouncil(payload, ctx)
    local env = LC.Decode(payload)
    if type(env) ~= "table" then return end
    if env.kind == "CL_GAP" then
        OnGap(env, ctx and ctx.sender)
        return
    end
    if type(env.body) ~= "table" or env.body.kind ~= env.kind then return end
    ApplyOrdered(env.body, env.sender)
end

KASC:RegisterMessage(TOKEN, {
    payload = true,
    group = true,
    enabled = CouncilOn,
}, OnCouncil)

-- ===== Public -------------------------------------------------------------------------

function LC.SetSheet(spec)
    sheet.distributor = spec and spec.distributor or nil
end

function LC.Reset()
    sessions = {}
    currentId = nil
    asked = {}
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
    local me = UnitGUID("player")
    local ok, why = ApplyOrdered(ev, me)
    if why == "sheet" or why == "bad" or why == "sender" or why == "generation" or why == "gap" then
        return ok, why
    end
    SendRaw(ev.kind, ev, me, nil, nil, nil)
    return ok, why
end

-- A login and a load do not ask the writer and do not send the sheet.
function LC.OnLogin()
end

function LC.Load()
end

local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
    LC.OnLogin()
end)
