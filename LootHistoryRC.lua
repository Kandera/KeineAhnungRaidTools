-- RC capture and the LH_* sync for the loot history.
-- The store, the filter, the window, and the JSON export stay in LootHistory.lua.
-- This file loads after that one. Off means off: while the KART council is the
-- loot path, these listeners return and do not write the log. The leader's
-- clear is the exception: it empties the history on both paths.
local addonName, KART = ...
if KART.IS_FOREVER then return end
local LH = KART.LH
if not LH then return end
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")

local MAX_BATCH = 150
local MAX_AGE = 14 * 24 * 60 * 60
local GATE_GRACE = 5
local GATE_MAX_PARK = 60
local ANSWER_COOLDOWN = 60

local stash = nil
-- RC's loot table entry of an award, and the id of the row written for it. RC re-awards on the
-- same entry, also after the session has ended. A new drop is a new entry, and a reload drops
-- them all. A saved number cannot tell those apart and once deleted rows of earlier bosses.
local rowOfEntry = setmetatable({}, { __mode = "k" })
local wasRunning = false
local runningFellAt = 0
local awardCounter = 0
local wasGrouped = false
local parked = {}
local answeredAt = {}

-- True while the RC companion is the loot path. A missing predicate means
-- this file loaded without the companion, and the listeners keep working.
local function RCActive()
    local RC = KART.RC
    if RC and RC.IsActive and not RC.IsActive() then return false end
    return true
end

function LH.ResetAwardState()
    stash = nil
    wipe(rowOfEntry)
    wasRunning = false
    runningFellAt = 0
    awardCounter = 0
    wasGrouped = false
    for k in pairs(parked) do parked[k] = nil end
    for k in pairs(answeredAt) do answeredAt[k] = nil end
end

-- RC's own loot log leaves test awards out. RC ends a test right after its last award,
-- so ask while the award is being made.
local function RCTestMode()
    local addon = _G.RCLootCouncil
    return addon and addon.testMode and true or false
end

local function EntryOf(session)
    local ml = _G.RCLootCouncilML
    local loot = ml and ml.lootTable
    local entry = type(loot) == "table" and session ~= nil and loot[session]
    return type(entry) == "table" and entry or nil
end

local function MLRunning()
    local ml = _G.RCLootCouncilML
    return ml and ml.running and true or false
end

function LH.PollRunning()
    local running = MLRunning()
    if wasRunning and not running then runningFellAt = GetTime() + GATE_GRACE end
    wasRunning = running
    return running
end

local function InstanceFields()
    local name, _, difficultyID, difficultyName, _, _, _, mapID = GetInstanceInfo()
    if difficultyID == 0 then return nil, nil, nil, nil end
    return name, mapID, difficultyName, difficultyID
end

local function ColorOf(color)
    if type(color) ~= "table" then return nil end
    local r = color.r or color[1]
    local g = color.g or color[2]
    local b = color.b or color[3]
    if not (r and g and b) then return nil end
    return { r = r, g = g, b = b }
end

local function NewId()
    awardCounter = (awardCounter + 1) % 0x1000
    return string.format("%d-%d", time(), awardCounter)
end

-- Fields RC's own JSON export reads off the history entry. Copied from the
-- RCMLLootHistorySend table so a later export matches that file.
local function CopyHistoryFields(into, history)
    if type(history) ~= "table" then return end
    local boss = KAUtil.ReadableString(history.boss)
    if boss then into.boss = boss end
    if history.class then into.class = history.class end
    local color = ColorOf(history.color)
    if color then into.color = color end
    if history.id then into.rcId = history.id end
    if history.date then into.dateStr = history.date end
    if history.time then into.timeStr = history.time end
    if history.votes ~= nil then into.votes = history.votes end
    if history.itemReplaced1 then into.gear1 = history.itemReplaced1 end
    if history.itemReplaced2 then into.gear2 = history.itemReplaced2 end
    if history.responseID ~= nil then into.responseID = history.responseID end
    if history.isAwardReason ~= nil then into.isAwardReason = history.isAwardReason and true or false end
    if type(history.note) == "string" and history.note ~= "" then into.note = history.note end
    if history.owner then into.owner = history.owner end
    if history.instance then into.instanceLabel = history.instance end
    if history.response and history.response ~= "" then into.reason = history.response end
end

local function SendRow(row, replacedId)
    local payload = LH.EncodeRow(row)
    if replacedId then
        KASC:Send("LH_REPL:" .. replacedId .. LH.SEP .. payload, nil, nil, { guaranteed = true })
    else
        KASC:Send("LH_ADD:" .. payload, nil, nil, { guaranteed = true })
    end
end

function LH.Flush()
    if not RCActive() then return end
    local pending = stash
    stash = nil
    if not pending then return end
    LH.PollRunning()
    local _, epoch = LH.EnsureStore()
    local instance, instanceID, difficulty, difficultyID = InstanceFields()
    local earlier, replaced = pending.entry and rowOfEntry[pending.entry], nil
    for i = #KART_LootHistory, 1, -1 do
        if earlier and KART_LootHistory[i].id == earlier then
            replaced = earlier
            table.remove(KART_LootHistory, i)
            break
        end
    end
    local row = {
        id = NewId(),
        epoch = epoch,
        time = GetServerTime(),
        item = pending.item or "",
        winner = pending.winner or "",
        reason = pending.reason or "",
        boss = pending.boss,
        class = pending.class,
        color = pending.color,
        difficulty = difficulty or "",
        difficultyID = difficultyID,
        instance = instance,
        instanceID = instanceID,
        session = pending.session,
        votes = pending.votes,
        gear1 = pending.gear1,
        gear2 = pending.gear2,
        responseID = pending.responseID,
        isAwardReason = pending.isAwardReason and true or false,
        note = pending.note,
        owner = pending.owner,
        dateStr = pending.dateStr,
        timeStr = pending.timeStr,
        instanceLabel = pending.instanceLabel,
        exported = false,
    }
    if pending.rcId then row.id = pending.rcId end
    LH.Put(row)
    if pending.entry then rowOfEntry[pending.entry] = row.id end
    SendRow(row, replaced)
    LH._loggedThisCall = true
    print("|cffffd100KART:|r " .. (row.winner or "") .. " " .. (row.item or ""))
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
end

function LH.OnAwardSuccess(session, winner, status, link, responseText)
    if not RCActive() or RCTestMode() then return end
    -- An award of this same frame is still waiting. RC has already sent its history fields.
    LH.Flush()
    stash = {
        session = session,
        entry = EntryOf(session),
        winner = winner or "",
        item = link or "",
        reason = responseText or "",
        status = status,
    }
    C_Timer.After(0, LH.Flush)
end

function LH.OnHistorySend(history, winner, session)
    if not RCActive() then return end
    history = history or {}
    local item = history.lootWon or ""
    local same = stash and stash.session == session and session ~= nil
        and stash.winner == (winner or "")
        and stash.item == item
    if same then
        CopyHistoryFields(stash, history)
        LH._loggedThisCall = true
        return
    end
    -- A bonus roll or auto-award is its own row. Leave a council award that is still
    -- waiting for the next frame in the stash.
    LH.PollRunning()
    local _, epoch = LH.EnsureStore()
    local instance, instanceID, difficulty, difficultyID = InstanceFields()
    local row = {
        id = NewId(),
        epoch = epoch,
        time = GetServerTime(),
        item = item,
        winner = winner or "",
        reason = history.response or "",
        boss = KAUtil.ReadableString(history.boss),
        class = history.class,
        color = ColorOf(history.color),
        difficulty = difficulty or "",
        difficultyID = difficultyID,
        instance = instance,
        instanceID = instanceID,
        session = session,
        votes = history.votes,
        gear1 = history.itemReplaced1,
        gear2 = history.itemReplaced2,
        responseID = history.responseID,
        isAwardReason = history.isAwardReason and true or false,
        note = type(history.note) == "string" and history.note or nil,
        owner = history.owner,
        dateStr = history.date,
        timeStr = history.time,
        instanceLabel = history.instance,
        exported = false,
    }
    if history.id then row.id = history.id end
    LH.Put(row)
    SendRow(row, nil)
    LH._loggedThisCall = true
    print("|cffffd100KART:|r " .. (row.winner or "") .. " " .. (row.item or ""))
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
end

-- RC drops the history event when logging is off or the award reason says log = false.
-- Session awards are already stashed by RCMLAwardSuccess and flushed on their own.
-- Everything else (bonus roll, personal loot, auto award) is written here from the
-- arguments, before we care whether RC kept the row.
local function ApplyTrackToStash(boss, reason, responseID, candData, owner)
    local plain = KAUtil.ReadableString(boss)
    if plain and not stash.boss then stash.boss = plain end
    if type(reason) == "table" then
        if reason.text and reason.text ~= "" then stash.reason = reason.text end
        stash.isAwardReason = true
        stash.responseID = reason.sort and (reason.sort - 400) or responseID
        stash.color = ColorOf(reason.color) or stash.color
    elseif responseID ~= nil then
        stash.responseID = responseID
    end
    if type(candData) == "table" then
        if candData.votes ~= nil then stash.votes = candData.votes end
        if type(candData.note) == "string" and candData.note ~= "" then stash.note = candData.note end
    end
    if owner and not stash.owner then stash.owner = owner end
end

local function TrackHistoryArgs(item, boss, reason, responseID, candData, owner)
    local responseText, responseId, isReason = "", responseID, false
    if type(reason) == "table" then
        responseText = reason.text or ""
        isReason = true
        if reason.sort then responseId = reason.sort - 400 end
    elseif type(responseID) == "string" then
        responseText = responseID
    end
    return {
        lootWon = item,
        boss = KAUtil.ReadableString(boss),
        response = responseText,
        responseID = responseId,
        isAwardReason = isReason,
        color = type(reason) == "table" and reason.color or nil,
        votes = type(candData) == "table" and candData.votes or nil,
        note = type(candData) == "table" and candData.note or nil,
        owner = owner,
    }
end

function LH.OnTrackWithoutHistory(winner, link, responseID, boss, reason, session, candData, owner)
    if not RCActive() or RCTestMode() then return end
    local item = link or ""
    if stash and session ~= nil and stash.session == session
        and stash.winner == (winner or "") and stash.item == item then
        ApplyTrackToStash(boss, reason, responseID, candData, owner)
        return
    end
    LH.OnHistorySend(TrackHistoryArgs(item, boss, reason, responseID, candData, owner), winner, session)
end

function LH.HookTrackAndLog(ml)
    if not ml or type(ml.TrackAndLogLoot) ~= "function" then return end
    if ml.TrackAndLogLoot == LH._trackWrapper then return end
    local orig = ml.TrackAndLogLoot
    local function wrapper(self, winner, link, responseID, boss, reason, session, candData, owner)
        if not RCActive() then
            return orig(self, winner, link, responseID, boss, reason, session, candData, owner)
        end
        LH._loggedThisCall = false
        local ok, result = pcall(orig, self, winner, link, responseID, boss, reason, session, candData, owner)
        if not LH._loggedThisCall then
            -- Our own row. pcall already dropped RC's stack. Level 0 below
            -- keeps the text and RC's location; the error window sees this wrapper.
            KAUtil.CallReported(LH.OnTrackWithoutHistory, winner, link, responseID, boss, reason, session, candData, owner)
        end
        if not ok then error(result, 0) end
        return result
    end
    LH._trackWrapper = wrapper
    ml.TrackAndLogLoot = wrapper
end

local function UnitForSender(fullName)
    if type(fullName) ~= "string" or not KAUtil.IsFullNameInGroup(fullName) then return nil end
    local wantName, wantRealm = fullName:match("^([^%-]+)%-?(.*)$")
    if not wantName then return nil end
    wantName = KAUtil.CaseFold(wantName)
    wantRealm = KAUtil.CanonRealm(wantRealm)
    local ownRealm = KAUtil.CanonRealm(GetRealmName())
    for unit in KAUtil.EachGroupUnit() do
        local name, realm = UnitName(unit)
        if name and KAUtil.CaseFold(name) == wantName then
            local have = KAUtil.CanonRealm(realm)
            if have == "" then have = ownRealm end
            local want = wantRealm == "" and ownRealm or wantRealm
            if want == have then return unit end
        end
    end
end

function LH.SenderMayLog(ctx)
    local unit = ctx and UnitForSender(ctx.sender)
    if not unit then return false end
    return KART.UnitLeads(unit) or KART.UnitAssists(unit)
end

local function SenderIsLeader(ctx)
    local unit = ctx and UnitForSender(ctx.sender)
    return unit and KART.UnitLeads(unit) or false
end

function LH.AcceptAdd(payload, ctx)
    if not RCActive() then return end
    if not LH.SenderMayLog(ctx) then return end
    local row = LH.DecodeRow(payload)
    if not row or not row.id or LH.RowBeforeCutoff(row) or LH.IsDeleted(row.id) then return end
    LH.Put(row)
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
end

function LH.AcceptRepl(payload, ctx)
    if not RCActive() then return end
    if not LH.SenderMayLog(ctx) then return end
    local parts = LH.Split(payload, LH.SEP)
    local oldId = parts[1]
    if not oldId or oldId == "" then return end
    table.remove(parts, 1)
    local row = LH.DecodeRow(table.concat(parts, LH.SEP))
    if not row or not row.id or LH.RowBeforeCutoff(row) or LH.IsDeleted(row.id) then return end
    LH.EnsureStore()
    for i = #KART_LootHistory, 1, -1 do
        if KART_LootHistory[i].id == oldId then
            table.remove(KART_LootHistory, i)
            break
        end
    end
    LH.Put(row)
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
end

-- Drops what the clear covers. A clear can arrive after an award that was made
-- later, so a row younger than the clear moves to the new epoch. An epoch that
-- is still an old count has no time to compare, and everything below it goes.
local FIRST_TIME_EPOCH = 1000000000
local function DropBelow(epoch)
    KART_LootHistoryEpoch = epoch
    for i = #KART_LootHistory, 1, -1 do
        local row = KART_LootHistory[i]
        if (row.epoch or 1) < epoch then
            if epoch >= FIRST_TIME_EPOCH and (row.time or 0) > epoch then
                row.epoch = epoch
            else
                table.remove(KART_LootHistory, i)
            end
        end
    end
end

-- Runs on both paths. Only the leader's word counts.
function LH.AcceptEpoch(payload, ctx)
    local epoch = tonumber(payload)
    if not epoch or not SenderIsLeader(ctx) then return end
    local _, mine = LH.EnsureStore()
    if epoch <= mine then return end
    DropBelow(epoch)
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
end

function LH.DeleteEntry(id)
    LH.Forget(id)
    if RCActive() and (KART.UnitLeads("player") or KART.UnitAssists("player")) then
        KASC:Send("LH_DEL:" .. id, nil, nil, { guaranteed = true })
    end
end

function LH.AcceptDelete(payload, ctx)
    if not RCActive() then return end
    if not LH.SenderMayLog(ctx) then return end
    local id = payload and payload:match("^([^" .. LH.SEP .. "]+)")
    if not id or id == "" then return end
    LH.Forget(id)
end

-- The new epoch is the server time, not a count. Counts drift apart between
-- clients, and one that is ahead would refuse the clear. Rows carry the server
-- time too: a computer clock that runs ahead would put them after the clear.
-- The leader's own store is emptied outright, because nothing here is late.
function LH.Clear()
    if not KART.UnitLeads("player") then return false end
    local _, epoch = LH.EnsureStore()
    local nextEpoch = math.max(epoch + 1, GetServerTime())
    KART_LootHistoryEpoch = nextEpoch
    wipe(KART_LootHistory)
    KASC:Send("LH_EPOCH:" .. nextEpoch, nil, nil, { guaranteed = true })
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
    return true
end

function LH.CatchUpRows(sinceTime)
    local _, epoch = LH.EnsureStore()
    local now = GetServerTime()
    local rows = {}
    sinceTime = sinceTime or 0
    for _, row in ipairs(KART_LootHistory) do
        local when = row.time or 0
        if (row.epoch or 1) == epoch and when > sinceTime and (now - when) <= MAX_AGE
            and not LH.RowBeforeCutoff(row) then
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b) return (a.time or 0) < (b.time or 0) end)
    while #rows > MAX_BATCH do table.remove(rows, 1) end
    return rows
end

local function NewestTime()
    local _, epoch = LH.EnsureStore()
    local newest = 0
    for _, row in ipairs(KART_LootHistory) do
        if (row.epoch or 1) == epoch and (row.time or 0) > newest then newest = row.time end
    end
    return newest
end

function LH.RequestSync()
    if not RCActive() then return end
    local _, epoch = LH.EnsureStore()
    KASC:Send(string.format("LH_REQ:%d%s%d%s%d", epoch, LH.SEP, LH.Checksum(), LH.SEP, NewestTime()),
        nil, nil, { prio = "BULK", guaranteed = true })
end

function LH.OnGroupUpdate()
    local grouped = IsInGroup() or IsInRaid()
    if grouped and not wasGrouped and RCActive() then LH.RequestSync() end
    wasGrouped = grouped and true or false
end

local function GateOpen()
    LH.PollRunning()
    if MLRunning() then return false end
    return GetTime() >= (runningFellAt or 0)
end

local function Answer(payload, sender)
    local theirEpoch, theirSum, sinceTime = payload:match("^(%d+)" .. LH.SEP .. "(%d+)" .. LH.SEP .. "(%d+)$")
    theirEpoch, theirSum, sinceTime = tonumber(theirEpoch), tonumber(theirSum), tonumber(sinceTime)
    if not theirEpoch then return end
    local _, myEpoch = LH.EnsureStore()
    if theirEpoch ~= myEpoch then
        KASC:Send("LH_EPOCH:" .. myEpoch, "WHISPER", sender, { prio = "BULK", guaranteed = true })
    end
    if theirEpoch > myEpoch then
        if SenderIsLeader({ sender = sender }) then
            LH.AcceptEpoch(tostring(theirEpoch), { sender = sender })
        end
        return
    end
    if theirEpoch == myEpoch and theirSum == LH.Checksum() then return end
    local rows = LH.CatchUpRows(sinceTime)
    if #rows == 0 then return end
    local encoded = {}
    for i, row in ipairs(rows) do encoded[i] = LH.EncodeRow(row) end
    KASC:Send(string.format("LH_BATCH:%d%s%d%s%s", myEpoch, LH.SEP, #rows, LH.SEP, table.concat(encoded, LH.ROW_SEP)),
        "WHISPER", sender, { prio = "BULK", guaranteed = true })
    answeredAt[sender] = GetTime()
end

local function Release(sender)
    local entry = parked[sender]
    if not entry then return end
    if GateOpen() or (GetTime() - entry.at) >= GATE_MAX_PARK then
        parked[sender] = nil
        if KAUtil.IsFullNameInGroup(sender) then Answer(entry.payload, sender) end
        return
    end
    C_Timer.After(1, function() Release(sender) end)
end

function LH.HandleRequest(payload, ctx)
    if not RCActive() then return end
    if not (ctx and ctx.sender and payload and payload:match("^%d+" .. LH.SEP .. "%d+" .. LH.SEP .. "%d+$")) then
        return
    end
    if not KAUtil.IsFullNameInGroup(ctx.sender) then return end
    local last = answeredAt[ctx.sender]
    if last and (GetTime() - last) < ANSWER_COOLDOWN then return end
    if not GateOpen() then
        local existing = parked[ctx.sender]
        if existing then
            existing.payload = payload
        else
            parked[ctx.sender] = { payload = payload, at = GetTime() }
            C_Timer.After(1, function() Release(ctx.sender) end)
        end
        return
    end
    Answer(payload, ctx.sender)
end

function LH.AcceptBatch(payload, ctx)
    if not RCActive() then return end
    if not LH.SenderMayLog(ctx) then return end
    local epochText, countText, rest = payload:match("^(%d+)" .. LH.SEP .. "(%d+)" .. LH.SEP .. "(.*)$")
    local epoch, count = tonumber(epochText), tonumber(countText)
    if not epoch or not count then return end
    local _, mine = LH.EnsureStore()
    if epoch < mine then return end
    if epoch > mine then
        if not SenderIsLeader(ctx) then return end
        LH.AcceptEpoch(tostring(epoch), ctx)
    end
    if not rest or rest == "" then return end
    local n = 0
    for piece in (rest .. LH.ROW_SEP):gmatch("(.-)" .. LH.ROW_SEP) do
        if n >= count or n >= MAX_BATCH then break end
        local row = LH.DecodeRow(piece)
        if row and row.id and not LH.RowBeforeCutoff(row) and not LH.IsDeleted(row.id) then LH.Put(row) end
        n = n + 1
    end
    -- Catch-up comes in runs. LH.RelayoutSoon lays out once after the run.
    if LH.RelayoutSoon then LH.RelayoutSoon() end
end

function LH.RegisterRC(target)
    if LH._rcListening or not target or not target.RegisterMessage then return end
    target:RegisterMessage("RCMLAwardSuccess", function(_, session, winner, status, link, responseText)
        LH.OnAwardSuccess(session, winner, status, link, responseText)
    end)
    target:RegisterMessage("RCMLLootHistorySend", function(_, history, winner, _, _, _, session)
        LH.OnHistorySend(history, winner, session)
    end)
    LH.HookTrackAndLog(_G.RCLootCouncilML)
    LH._rcListening = true
end

function LH.TryBindRC()
    if not _G.RCLootCouncil then return end
    local AceEvent = LibStub("AceEvent-3.0", true)
    if AceEvent and not LH._rcListening then
        local listener = {}
        AceEvent:Embed(listener)
        LH.RegisterRC(listener)
    end
    LH.HookTrackAndLog(_G.RCLootCouncilML)
end

function LH.InstallEvents()
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("ADDON_LOADED")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:SetScript("OnEvent", function(_, event, name)
        if event == "GROUP_ROSTER_UPDATE" then
            LH.OnGroupUpdate()
            return
        end
        if event == "PLAYER_LOGIN" or name == "RCLootCouncil" then
            LH.TryBindRC()
        end
    end)
    LH.eventFrame = frame
    LH.TryBindRC()
end

KASC:RegisterMessage("LH_ADD", { payload = true, group = true }, LH.AcceptAdd)
KASC:RegisterMessage("LH_REPL", { payload = true, group = true }, LH.AcceptRepl)
KASC:RegisterMessage("LH_REQ", { payload = true, group = true }, LH.HandleRequest)
KASC:RegisterMessage("LH_BATCH", { payload = true, group = true }, LH.AcceptBatch)
KASC:RegisterMessage("LH_EPOCH", { payload = true, group = true }, LH.AcceptEpoch)
KASC:RegisterMessage("LH_DEL", { payload = true, group = true }, LH.AcceptDelete)

LH.InstallEvents()

