local addonName, KART = ...
local NT = KART.NT

-- KASC sync (NT_STATE, NT_FLUSH, NT_LEAD, NT_STATE_REQ) and the kill/zone events.
-- Registered here at file load, not when the notes panel opens. This file stays
-- loaded without NotesUI.lua; otherwise notes sync is deaf for the raid.

-- =====================================================================
--  KASC NT_STATE / NT_FLUSH / NT_LEAD / NT_STATE_REQ (IDs only — never the note body)
-- =====================================================================

local KASC = LibStub("KASC-1.0")
local KAUtil = LibStub("KAUtil-1.0")

NT.generation = NT.generation or 0

function NT.KascEnabled()
    return KART_Settings ~= nil and KART_Settings.ntModuleEnabled == true
end

local function csvFromList(list)
    local parts = {}
    for i, id in ipairs(list or {}) do
        parts[i] = tostring(id)
    end
    return table.concat(parts, ",")
end

local function csvFromSet(set)
    local parts = {}
    for id in pairs(set or {}) do
        parts[#parts + 1] = tostring(id)
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

local function listFromCsv(csv)
    local out = {}
    if not csv or csv == "" then return out end
    for piece in csv:gmatch("[^,]+") do
        local n = tonumber(piece)
        if n then out[#out + 1] = n end
    end
    return out
end

local function setFromCsv(csv)
    local out = {}
    if not csv or csv == "" then return out end
    for piece in csv:gmatch("[^,]+") do
        local n = tonumber(piece)
        if n then out[n] = true end
    end
    return out
end

-- NT_STATE is tab-separated; a tab in a field shifts every later column.
local function wireField(s)
    return (tostring(s or ""):gsub("[\t\r\n]", ""))
end

-- Wire: gen \t editor \t operator \t mapId \t diff \t cursor \t checksum \t orderCsv \t skipCsv
function NT.EncodeState(state)
    if type(state) ~= "table" then return nil end
    return table.concat({
        tostring(state.gen or 0),
        wireField(state.editor),
        wireField(state.operator),
        tostring(state.mapId or 0),
        tostring(state.diff or 0),
        tostring(state.cursor or 0),
        wireField(state.checksum),
        csvFromList(state.order),
        csvFromSet(state.skipped),
    }, "\t")
end

function NT.DecodeState(payload)
    if type(payload) ~= "string" then return nil end
    local gen, editor, operator, mapId, diff, cursor, checksum, orderCsv, skipCsv =
        payload:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t(.*)$")
    if not gen then return nil end
    return {
        gen = tonumber(gen) or 0,
        editor = editor,
        operator = operator,
        mapId = tonumber(mapId) or 0,
        diff = tonumber(diff) or 0,
        cursor = tonumber(cursor) or 0,
        checksum = checksum,
        order = listFromCsv(orderCsv),
        skipped = setFromCsv(skipCsv),
    }
end

function NT.ApplyRemoteState(settings, incoming)
    if type(settings) ~= "table" or type(incoming) ~= "table" then return false end
    local localGen = settings.ntGeneration or NT.generation or 0
    if not NT.AcceptGeneration(localGen, incoming.gen) then return false end

    local lackedStand = not NT.HasPublishedStand(settings)

    NT.EnsureShape(settings)
    settings.ntGeneration = tonumber(incoming.gen) or 0
    settings.ntEditor = incoming.editor or ""
    if incoming.operator ~= nil then
        settings.ntOperatorName = incoming.operator
    end
    settings.ntMapId = tonumber(incoming.mapId) or 0
    settings.ntDiff = tonumber(incoming.diff) or 0
    settings.ntCursor = tonumber(incoming.cursor) or 0
    settings.ntChecksum = incoming.checksum or ""

    local key = NT.InstanceKey(settings.ntMapId, settings.ntDiff)
    local order = {}
    for i, id in ipairs(incoming.order or {}) do
        order[i] = id
    end
    local skipped = {}
    for id in pairs(incoming.skipped or {}) do
        skipped[id] = true
    end
    settings.ntOrderByInstance[key] = { order = order, skipped = skipped }

    NT.generation = settings.ntGeneration
    if NT.RefreshBossList then NT.RefreshBossList() end
    if NT.RefreshStatus then NT.RefreshStatus() end
    if NT.SyncOperatorEditBox then NT.SyncOperatorEditBox() end
    -- NT_FLUSH is ALERT; NT_STATE is NORMAL. Retry only when we had no stand to Share with.
    if NT.pendingFlush then
        if lackedStand then
            NT.ApplyFlushAndShare(NT.pendingFlush)
        else
            NT.pendingFlush = nil
        end
    end
    return true
end

local function localStateFromSettings(settings)
    if type(settings) ~= "table" then return nil end
    local mapId = settings.ntMapId or 0
    local diff = settings.ntDiff or 0
    local key = NT.InstanceKey(mapId, diff)
    local bag = settings.ntOrderByInstance and settings.ntOrderByInstance[key] or nil
    return {
        gen = settings.ntGeneration or NT.generation or 0,
        editor = settings.ntEditor or "",
        operator = settings.ntOperatorName or "",
        mapId = mapId,
        diff = diff,
        cursor = settings.ntCursor or 0,
        checksum = settings.ntChecksum or "",
        order = (bag and bag.order) or {},
        skipped = (bag and bag.skipped) or {},
    }
end

-- Who may publish NT_STATE: raid lead or the matched note operator (design).
local function playerRealm()
    local _, realm = UnitName("player")
    if realm and realm ~= "" then return realm end
    return (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or ""
end

function NT.LocalMayPublishState()
    if UnitIsGroupLeader("player") then return true end
    if not KART_Settings then return false end
    local name = UnitName("player")
    if not name then return false end
    local nick = KASC.Identity.GetNickname("player")
    return NT.MatchOperator(KART_Settings.ntOperatorName, name, playerRealm(), nick)
end

-- The operator *name* is a raid stand. Only the lead writes it. A raider typing
-- their own name must not become LocalMayPublishState and must not bump generation.
function NT.MayEditOperator()
    return UnitIsGroupLeader("player") and true or false
end

function NT.SyncOperatorEditBox()
    local box = NT.OperatorEditBox
    if not box then return end
    local name = (KART_Settings and KART_Settings.ntOperatorName) or ""
    NT._syncingOperator = true
    if box.SetText then box:SetText(name) end
    NT._syncingOperator = false
    if NT.MayEditOperator() then
        if box.Enable then box:Enable() end
    else
        if box.Disable then box:Disable() end
    end
end

function NT.CommitOperatorName(text)
    if not KART_Settings then return false end
    if not NT.MayEditOperator() then
        NT.SyncOperatorEditBox()
        return false
    end
    text = wireField(text)
    KART_Settings.ntOperatorName = text
    if text ~= NT._publishedOperatorName then
        NT._publishedOperatorName = text
        NT.bumpAndPublish()
    end
    if NT.RefreshStatus then NT.RefreshStatus() end
    return true
end

function NT.SenderMayPublishState(ctx, settings)
    if not ctx or not settings then return false end
    if KART.SenderIsGroupLeader and KART.SenderIsGroupLeader(ctx) then return true end
    local realm = (ctx.sender and ctx.sender:match("^[^%-]+%-(.+)$")) or ""
    local nick
    local key = ctx.Key and ctx:Key()
    if key and KASC.Identity.IsResolvedKey(key) then
        local unit = KASC.Identity.FindUnitForKey(key)
        if unit then nick = KASC.Identity.GetNickname(unit) end
    end
    return NT.MatchOperator(settings.ntOperatorName, ctx.shortName, realm, nick)
end

-- Local GetInstanceInfo is a notes-valid raid. Not RaidMapDiff: town must not look in-raid
-- just because a stand is published.
function NT.LocalInstanceIsNotesRaid()
    local _, instanceType, diff = GetInstanceInfo()
    return instanceType == "raid" and NT.VALID_DIFFICULTY[NT.NoteDifficulty(diff)] == true
end

-- Operator in town: block Share now when the lead is inside and Restricted.
-- Fail-open until the first NT_LEAD (leadInRaid nil). Lead uses local AurasSecret, not the echo.
function NT.LeadWindowBlocksShare()
    if UnitIsGroupLeader("player") then return false end
    if NT.leadInRaid == nil then return false end
    return NT.leadInRaid == true and NT.leadRestricted == true
end

function NT.DecodeLeadWindow(payload)
    if type(payload) ~= "string" then return nil end
    local a, b = payload:match("^([01])\t([01])$")
    if not a then return nil end
    return a == "1", b == "1"
end

-- Overlap with NT_FLUSH is the same click; a later visit must still Share this id.
local flushWaitGen = 0
-- The id the waiting flush will send; nil when none waits.
local flushWaitCursor

local function cancelScheduledFlush()
    flushWaitGen = flushWaitGen + 1
    flushWaitCursor = nil
end

local function rememberQueuedShare()
    NT._queueShareCursor = tonumber(KART_Settings and KART_Settings.ntCursor) or 0
end

-- Infer is town UI, not a stand. Queue-skip would drop pendingFlush before STATE.
local function shareQueuedIfPublished()
    if not NT.HasPublishedStand(KART_Settings) then return false end
    if NT.ShareIfChosen() then
        rememberQueuedShare()
        return true
    end
    return false
end

function NT.ApplyLeadWindow(inRaid, restricted)
    NT.leadInRaid = not not inRaid
    NT.leadRestricted = not not restricted
    if NT._shareQueued and not NT.LeadWindowBlocksShare() and not NT.AurasSecret() then
        if shareQueuedIfPublished() then
            -- Share now already sent; do not let the Restricted retry Share again.
            cancelScheduledFlush()
        end
    end
end

function NT.PublishLeadWindow(force)
    if not NT.KascEnabled() then return end
    if not UnitIsGroupLeader("player") then return end
    local inRaid = NT.LocalInstanceIsNotesRaid()
    local restricted = NT.AurasSecret()
    local payload = (inRaid and "1" or "0") .. "\t" .. (restricted and "1" or "0")
    if not force and NT._lastLeadPayload == payload then return end
    NT._lastLeadPayload = payload
    KASC:Send("NT_LEAD:" .. payload, nil, nil, { prio = "NORMAL", guaranteed = true })
end

-- Publish only on local edit or after a successful local share that changes checksum.
-- Never publish from KASC:OnPeer / peer hello — returning clients pull via NT_STATE_REQ.
function NT.PublishState()
    if not NT.KascEnabled() then return end
    if not NT.LocalMayPublishState() then return end
    local state = localStateFromSettings(KART_Settings)
    if not state then return end
    local encoded = NT.EncodeState(state)
    if not encoded then return end
    KASC:Send("NT_STATE:" .. encoded, nil, nil, { prio = "NORMAL", guaranteed = true })
end

function NT.RequestState()
    if not NT.KascEnabled() then return end
    if not IsInGroup() then return end
    KASC:Send("NT_STATE_REQ", nil, nil, { prio = "NORMAL", guaranteed = true })
end

local STATE_ANSWER_COOLDOWN = 5

function NT.AnswerStateRequest()
    if not NT.KascEnabled() then return end
    if not NT.LocalMayPublishState() then return end
    local now = GetTime()
    if now - (NT._lastStateAnswer or -STATE_ANSWER_COOLDOWN) < STATE_ANSWER_COOLDOWN then return end
    NT._lastStateAnswer = now
    NT.PublishState()
    NT.PublishLeadWindow(true)
end

function NT.RequestFlush(encID)
    if not NT.KascEnabled() then return end
    if not UnitIsGroupLeader("player") then return end
    if not NT.LocalInstanceIsNotesRaid() then return end
    local id = tonumber(encID)
    if not id then return end
    KASC:Send("NT_FLUSH:" .. tostring(id), nil, nil, { prio = "ALERT", guaranteed = true })
    NT.ApplyFlushAndShare(id)
end

-- Guard: test_mainframe reloads NotesSync.lua after MainFrame; KASC rejects duplicate tokens.
if KASC and not KASC._kartNtState then
    KASC._kartNtState = true
    KASC:RegisterMessage("NT_STATE", { payload = true, group = true, enabled = NT.KascEnabled }, function(payload, ctx)
        local incoming = NT.DecodeState(payload)
        if not incoming then return end
        if not NT.SenderMayPublishState(ctx, KART_Settings) then return end
        NT.ApplyRemoteState(KART_Settings, incoming)
    end)

    KASC:RegisterMessage("NT_FLUSH", { payload = true, group = true, enabled = NT.KascEnabled }, function(payload, ctx)
        if not (KART.SenderIsGroupLeader and KART.SenderIsGroupLeader(ctx)) then return end
        local encID = tonumber(payload)
        if not encID then return end
        NT.ApplyFlushAndShare(encID)
    end)

    KASC:RegisterMessage("NT_LEAD", { payload = true, group = true, enabled = NT.KascEnabled }, function(payload, ctx)
        if not (KART.SenderIsGroupLeader and KART.SenderIsGroupLeader(ctx)) then return end
        local inRaid, restricted = NT.DecodeLeadWindow(payload)
        if inRaid == nil then return end
        NT.ApplyLeadWindow(inRaid, restricted)
    end)

    KASC:RegisterMessage("NT_STATE_REQ", { group = true, enabled = NT.KascEnabled }, function()
        NT.AnswerStateRequest()
    end)
end

-- =====================================================================
--  Events: kill / zone-in enqueue; lead-only flush when auras are clear
-- =====================================================================

local function orderBag(settings, difficultyID)
    NT.EnsureShape(settings)
    local mapId = tonumber(settings.ntMapId) or 0
    local diff = tonumber(settings.ntDiff) or difficultyID or 0
    if mapId == 0 or not NT.VALID_DIFFICULTY[diff] then
        local liveMap, liveDiff = NT.RaidMapDiff()
        if mapId == 0 then mapId = liveMap end
        if not NT.VALID_DIFFICULTY[diff] then diff = liveDiff end
    end
    local bag = settings.ntOrderByInstance[NT.InstanceKey(mapId, diff)]
    local order = (bag and bag.order) or {}
    local skipped = (bag and bag.skipped) or {}
    if #order == 0 then
        order = NT.DefaultEncounterOrder()
    end
    local diffName = NT.DIFFICULTY_NAMES[diff]
    if diffName then
        order = NT.AppendMissingNoteIds(order, diffName)
    end
    return order, skipped
end

function NT.ResolveSendableCursor(cursor)
    if not KART_Settings then return nil end
    local order, skipped = orderBag(KART_Settings)
    local _, diff = NT.RaidMapDiff()
    local diffName = NT.DIFFICULTY_NAMES[diff]
    cursor = tonumber(cursor) or 0
    local function sendable(id)
        if not id or skipped[id] then return false end
        if not NT.HasNSRT() then return true end
        return NT.NoteNameForEncounter(id, diffName) ~= nil
    end
    if cursor ~= 0 and sendable(cursor) then return cursor end
    local seen = (cursor == 0)
    for _, id in ipairs(order) do
        if seen and sendable(id) then return id end
        if cursor ~= 0 and id == cursor then seen = true end
    end
    return nil
end

local function cursorOrFirst(settings)
    return NT.ResolveSendableCursor(tonumber(settings.ntCursor) or 0)
end

function NT.SkipAndAdvance()
    if not KART_Settings then return end
    local cursor = NT.ResolveSendableCursor(tonumber(KART_Settings.ntCursor) or 0)
    if not cursor then
        NT.SetStatus((KART.L or {}).NT_STATUS_LAST_BOSS or "")
        return
    end
    local key = NT._listMapKey or NT.CurrentMapKey()
    if not key then return end
    KART_Settings.ntCursor = cursor
    NT.SetSkipped(key, cursor, true)
end

function NT.ShareIfChosen() -- luacheck: ignore 561
    local L = KART.L or {}
    if not NT.HasNSRT() then
        local msg = L.NT_STATUS_NO_NSRT or ""
        NT.SetStatus(msg)
        NT.PlayerPrint(msg)
        return false
    end
    local cursor = NT.ResolveSendableCursor(KART_Settings and tonumber(KART_Settings.ntCursor) or 0)
    if not cursor then
        NT.SetStatus(L.NT_STATUS_LAST_BOSS or "")
        return false
    end
    if KART_Settings then KART_Settings.ntCursor = cursor end
    local _, diff = NT.RaidMapDiff()
    local diffName = NT.DIFFICULTY_NAMES[diff]
    local noteName = NT.NoteNameForEncounter(cursor, diffName)
    if not noteName then
        local msg = L.NT_STATUS_NO_NOTE or ""
        NT.SetStatus(msg)
        NT.PlayerPrint(msg)
        return false
    end
    local opts = NT.SenderOpts(noteName)
    local weOp = NT.WeAreOperator()
    local weLead = NT.LocalIsLead()
    if opts.operatorPresent and not opts.operatorAssist then
        local msg = L.NT_STATUS_PROMOTE or ""
        NT.SetStatus(msg)
        NT.PlayerPrint(msg)
        if not weLead then return false end
    end
    local who = NT.ChooseSender(opts)
    if who == "lead" and opts.operatorPresent and not opts.checksumMatch then
        local msg = L.NT_STATUS_STALE or ""
        NT.SetStatus(msg)
        NT.PlayerPrint(msg)
    end
    local weSend = (who == "operator" and weOp) or (who == "lead" and weLead)
    if not weSend then
        -- Import leaves "Imported N notes." on the status line; replace it so a
        -- non-sender click is not a silent no-op.
        NT.RefreshStatus()
        local msg
        if who == "operator" then
            msg = string.format(L.NT_STATUS_SENDER or "%s", KART_Settings.ntOperatorName or "")
        else
            msg = L.NT_STATUS_NOT_SENDER or ""
            if msg ~= "" then NT.SetStatus(msg) end
        end
        if msg ~= "" then NT.PlayerPrint(msg) end
        return false
    end
    if NT.Share(noteName) then
        NT._shareQueued = nil
        local label = (who == "operator" and (KART_Settings.ntOperatorName or "")) or (UnitName("player") or "")
        NT.SetStatus(string.format(L.NT_STATUS_SENDER or "%s", label))
        local sum = NT.CursorChecksum(noteName)
        if KART_Settings and sum then
            KART_Settings.ntChecksum = sum
            NT.bumpAndPublish()
        end
        return true
    end
    local msg = L.NT_STATUS_NO_NSRT or ""
    NT.SetStatus(msg)
    NT.PlayerPrint(msg)
    return false
end

function NT.ApplyFlushAndShare(encID)
    local id = tonumber(encID)
    if not id or not KART_Settings then return end
    NT.pendingFlush = id
    local sendable = NT.ResolveSendableCursor(id)
    KART_Settings.ntCursor = sendable or id
    -- Infer is town UI, not a stand. Share and clear the flag only after live/published map+diff.
    local published = NT.HasPublishedStand(KART_Settings)
    -- Queued Share now already Load & Sent this cursor when NT_LEAD unblocked; skip the overlap.
    if sendable and sendable == NT._queueShareCursor then
        NT._queueShareCursor = nil
        NT.pendingFlush = nil
        cancelScheduledFlush()
    elseif sendable and published then
        NT._queueShareCursor = nil
        if NT.ShareIfChosen() then
            cancelScheduledFlush()
        end
    end
    -- Keep the flag only when Share failed for lack of a published stand (FLUSH before STATE).
    -- Otherwise a leftover id rewinds the cursor on the next ApplyRemoteState.
    if NT.pendingFlush and published then
        NT.pendingFlush = nil
    end
end

-- Wait until auras are not secret and the lead window is not Restricted, then flush or Share.
local function scheduleLeadFlush(cursor)
    if not cursor then return end
    flushWaitGen = flushWaitGen + 1
    flushWaitCursor = cursor
    local myGen = flushWaitGen
    local function attempt()
        if myGen ~= flushWaitGen then return end
        NT.PublishLeadWindow()
        if NT.AurasSecret() or NT.LeadWindowBlocksShare() then
            C_Timer.After(1, attempt)
            return
        end
        flushWaitCursor = nil
        if UnitIsGroupLeader("player") then
            if NT.LocalInstanceIsNotesRaid() then
                NT.RequestFlush(cursor)
            else
                shareQueuedIfPublished()
            end
        elseif not (NT.LocalInstanceIsNotesRaid() and NT.leadInRaid == true) then
            -- In-instance operator waits for NT_FLUSH from the lead.
            shareQueuedIfPublished()
        end
    end
    attempt()
end

function NT.EnqueueFlush(cursor)
    scheduleLeadFlush(cursor)
end

local function operatorUnit()
    if not KART_Settings then return nil end
    local op = KART_Settings.ntOperatorName
    if not op or op == "" then return nil end
    for unit in KAUtil.EachGroupUnit() do
        local name, realm = UnitName(unit)
        local nick = KASC.Identity.GetNickname(unit)
        if NT.MatchOperator(op, name, realm, nick) then return unit, name end
    end
    return nil
end

function NT.WeAreOperator()
    if not KART_Settings then return false end
    local name, realm = UnitName("player")
    if not name then return false end
    local nick = KASC.Identity.GetNickname("player")
    return NT.MatchOperator(KART_Settings.ntOperatorName, name, realm ~= "" and realm or playerRealm(), nick)
end

-- No group: you are the sender. UnitIsGroupLeader is false when ungrouped.
function NT.LocalIsLead()
    if not IsInGroup() then return true end
    return UnitIsGroupLeader("player") and true or false
end

function NT.SenderOpts(noteName)
    local settings = KART_Settings
    local unit = operatorUnit()
    local checksum = noteName and NT.CursorChecksum(noteName) or nil
    local published = settings and settings.ntChecksum or ""
    local checksumMatch = (not published or published == "") or (checksum ~= nil and checksum == published)
    local kartUp = false
    if unit then
        local short = UnitName(unit)
        kartUp = (KART.PlayerVersions and short and KART.PlayerVersions[short] ~= nil)
            or NT.WeAreOperator()
    end
    return {
        moduleEnabled = settings and settings.ntModuleEnabled == true,
        isLead = NT.LocalIsLead(),
        operatorPresent = unit ~= nil,
        operatorAssist = unit ~= nil and (UnitIsGroupAssistant(unit) or UnitIsGroupLeader(unit)) and true or false,
        operatorKart = kartUp,
        checksumMatch = checksumMatch,
        hasNote = noteName ~= nil,
    }
end

function NT.SetStatus(msg)
    if NT.statusLabel and NT.statusLabel.SetText then
        NT.statusLabel:SetText(NT.escapeUI(msg))
        if NT.shareCard then
            KART.UI:ReflowCard(NT.shareCard)
            if KART.UpdateScrollRange then KART.UpdateScrollRange() end
        end
    end
end

function NT.RefreshStatus() -- luacheck: ignore 561
    local L = KART.L or {}
    if not NT.HasNSRT() then
        NT.SetStatus(L.NT_STATUS_NO_NSRT or "")
        return
    end
    if NT.AurasSecret() or NT.LeadWindowBlocksShare() then
        NT.SetStatus(L.NT_STATUS_QUEUED or "")
        return
    end
    local cursor = NT.ResolveSendableCursor(KART_Settings and tonumber(KART_Settings.ntCursor) or 0)
    if not cursor then
        NT.SetStatus(L.NT_STATUS_LAST_BOSS or "")
        return
    end
    local _, diff = NT.RaidMapDiff()
    local noteName = NT.NoteNameForEncounter(cursor, NT.DIFFICULTY_NAMES[diff])
    if not noteName then
        NT.SetStatus(L.NT_STATUS_NO_NOTE or "")
        return
    end
    local opts = NT.SenderOpts(noteName)
    if opts.operatorPresent and not opts.operatorAssist then
        NT.SetStatus(L.NT_STATUS_PROMOTE or "")
        return
    end
    if opts.operatorPresent and not opts.checksumMatch then
        NT.SetStatus(L.NT_STATUS_STALE or "")
        return
    end
    local who = NT.ChooseSender(opts)
    if who == "operator" then
        NT.SetStatus(string.format(L.NT_STATUS_SENDER or "%s", KART_Settings.ntOperatorName or ""))
        return
    end
    if who == "lead" then
        local op = KART_Settings and KART_Settings.ntOperatorName or ""
        if op ~= "" and not opts.operatorPresent then
            NT.SetStatus(string.format(L.NT_STATUS_OPERATOR_GONE or "%s", op))
            return
        end
        NT.SetStatus(string.format(L.NT_STATUS_SENDER or "%s", UnitName("player") or ""))
        return
    end
    NT.SetStatus(L.NT_STATUS_NOT_SENDER or "")
end

function NT.ShareNow()
    local L = KART.L or {}
    if NT.AurasSecret() or NT.LeadWindowBlocksShare() then
        NT.SetStatus(L.NT_STATUS_QUEUED or "")
        NT._shareQueued = true
        local cursor = KART_Settings and tonumber(KART_Settings.ntCursor)
        if cursor and cursor ~= 0 then NT.EnqueueFlush(cursor) end
        return
    end
    NT.ShareIfChosen()
end

local function maybePullState()
    if not IsInGroup() then
        NT._stateRequested = nil
        return
    end
    if NT._stateRequested then return end
    NT.RequestState()
    NT._stateRequested = true
end

function NT.OnModuleEnabled()
    NT._stateRequested = nil
    maybePullState()
    if UnitIsGroupLeader("player") then NT.PublishLeadWindow() end
end

local windowPollGen = 0

local function ensureLeadWindowPoll()
    if not NT.KascEnabled() or not UnitIsGroupLeader("player") then return end
    if not NT.LocalInstanceIsNotesRaid() then
        NT.PublishLeadWindow()
        return
    end
    if NT._windowPolling then return end
    NT._windowPolling = true
    windowPollGen = windowPollGen + 1
    local my = windowPollGen
    local function tick()
        if my ~= windowPollGen then return end
        if not NT.KascEnabled() or not UnitIsGroupLeader("player") or not NT.LocalInstanceIsNotesRaid() then
            NT._windowPolling = nil
            NT.PublishLeadWindow()
            return
        end
        NT.PublishLeadWindow()
        C_Timer.After(1, tick)
    end
    tick()
end

-- EncounterInfoDocumentation.lua.annotated.lua:54-62. No secret mark.
-- A pull selects that boss. A click still sets the start until the next
-- different pull. A wipe does not advance. Load & Send stays on the kill.
-- Only a Normal/Heroic/Mythic raid pull: LFR shares the encounter ids, and a
-- dungeon or M+ pull must not move the raid cursor.
-- The same goes for a kill. Returns the encounter id if it is on the list.
local function listedRaidBoss(encID, difficultyID)
    if KAUtil.IsSecret(encID) or KAUtil.IsSecret(difficultyID) then return nil end
    if not NT.VALID_DIFFICULTY[NT.NoteDifficulty(tonumber(difficultyID))] then return nil end
    encID = tonumber(encID)
    if not encID or not KART_Settings then return nil end
    local order = orderBag(KART_Settings)
    for i = 1, #order do
        if order[i] == encID then return encID end
    end
    return nil
end

local function selectPulledBoss(encID, _, difficultyID)
    -- The skip list is the planner's. A pull moves only the cursor.
    encID = listedRaidBoss(encID, difficultyID)
    if not encID then return end
    -- A flush still waiting for another boss would send that note after the
    -- fight and put the cursor back. A flush for the pulled boss stays.
    if flushWaitCursor and flushWaitCursor ~= encID then cancelScheduledFlush() end
    if tonumber(KART_Settings.ntCursor) == encID then return end
    KART_Settings.ntCursor = encID
    NT.bumpAndPublish()
end

function NT.OnEvent(e, ...)
    if e == "ENCOUNTER_START" then
        selectPulledBoss(...)
        return
    end

    if e == "ENCOUNTER_END" then
        NT.RaidMapDiff()
        local encID, _, difficultyID, _, kill = ...
        if not NT.ShouldEnqueueKill(kill) then return end
        encID = listedRaidBoss(encID, difficultyID)
        if not encID then return end
        local order, skipped = orderBag(KART_Settings)
        local cursor = NT.NextAfter(order, skipped, encID)
        if cursor then cursor = NT.ResolveSendableCursor(cursor) end
        KART_Settings.ntCursor = cursor
        -- Publish before NT_FLUSH so the town operator has map/diff when they are the sender.
        NT.bumpAndPublish()
        if cursor then scheduleLeadFlush(cursor) end
        return
    end

    if e == "PLAYER_ENTERING_WORLD" then
        NT.RaidMapDiff()
        local _, instanceType, difficultyID = GetInstanceInfo()
        local visit = select(8, GetInstanceInfo())
        local isLead = UnitIsGroupLeader("player") and true or false
        if not KART_Settings then return end
        NT.EnsureShape(KART_Settings)
        -- Pull even in town (operator / relog). Once per group; leave group clears the flag.
        maybePullState()
        if isLead then
            NT.PublishLeadWindow()
            ensureLeadWindowPoll()
        end
        -- Left the raid (or not a notes-valid difficulty): drop the visit so a later
        -- hearth/re-enter of the same map id is treated as a new visit.
        if NT.ClearVisitIfLeftRaid() then
            return
        end
        -- 0/nil = no previous visit (Defaults use 0 so test_locales is happy).
        local prev = NT.lastVisit or KART_Settings.ntLastVisit
        if prev == 0 then prev = nil end
        if not NT.ShouldEnqueueZone(prev, visit, instanceType, difficultyID, isLead) then
            return
        end
        local cursor = cursorOrFirst(KART_Settings)
        if not cursor then return end
        KART_Settings.ntCursor = cursor
        NT.lastVisit = visit
        KART_Settings.ntLastVisit = visit
        NT._queueShareCursor = nil
        -- Publish before NT_FLUSH so the town operator has map/diff when they are the sender.
        NT.bumpAndPublish()
        scheduleLeadFlush(cursor)
        return
    end

    if e == "GROUP_ROSTER_UPDATE" then
        maybePullState()
        if UnitIsGroupLeader("player") then
            NT.PublishLeadWindow()
            ensureLeadWindowPoll()
        end
        if NT.RefreshStatus then NT.RefreshStatus() end
        if NT.SyncOperatorEditBox then NT.SyncOperatorEditBox() end
    end
end

-- Guard: second NotesSync.lua load must not register a second event frame.
if not NT._eventFrame then
    local f = CreateFrame("Frame")
    f:RegisterEvent("ENCOUNTER_END")
    f:RegisterEvent("ENCOUNTER_START")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("GROUP_ROSTER_UPDATE")
    f:SetScript("OnEvent", function(_, e, ...)
        if not KART_Settings then return end
        if KART_Settings.ntModuleEnabled ~= true then
            if e == "PLAYER_ENTERING_WORLD" then NT.ClearVisitIfLeftRaid() end
            if e == "GROUP_ROSTER_UPDATE" and not IsInGroup() then
                NT._stateRequested = nil
            end
            return
        end
        NT.OnEvent(e, ...)
    end)
    NT._eventFrame = f
end
