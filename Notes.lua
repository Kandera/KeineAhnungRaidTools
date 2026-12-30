local addonName, KART = ...
KART.NT = KART.NT or {}
local NT = KART.NT

NT.DIFFICULTY_NAMES = { [14] = "Normal", [15] = "Heroic", [16] = "Mythic" }
NT.DIFFICULTY_IDS = { Normal = 14, Heroic = 15, Mythic = 16 }
NT.VALID_DIFFICULTY = { [14] = true, [15] = true, [16] = true }

-- What the client reports, as a note difficulty. 233 is the flexible Mythic raid
-- (15 to 25 players); it uses the Mythic notes. Anything else passes through.
function NT.NoteDifficulty(difficultyID)
    if difficultyID == 233 then return 16 end
    return difficultyID
end

-- Sequence logic and the NSRT adapter. KASC sync and the event frame are NotesSync.lua.
-- They register at file load, whether or not the notes panel (NotesUI.lua) is built.

-- =====================================================================
--  Sequence: header, cursor, generation, order, who sends
-- =====================================================================

local function djb2(str)
    local h = 5381
    for i = 1, #str do
        h = (h * 33 + str:byte(i)) % 4294967296
    end
    return string.format("%08x", h)
end

function NT.Checksum(str)
    return djb2(str or "")
end

function NT.ParseNoteHeader(str)
    if type(str) ~= "string" then return nil end
    local first = str:match("^[^\n]*") or ""
    local enc = tonumber(first:match("EncounterID:(%d+)"))
    local diff = first:match("Difficulty:([^;\n]+)")
    local name = first:match("Name:([^;\n]+)")
    if diff then diff = (diff:match("^%s*(.-)%s*$")) end
    if name then name = (name:match("^%s*(.-)%s*$")) end
    return enc, diff, name
end

-- List labels: EJ names have no difficulty; Reloe extra-instance names often already
-- end in " - Heroic". Strip a Normal/Heroic/Mythic suffix, then pin the list difficulty.
function NT.DisplayBossName(name, difficultyName)
    name = tostring(name or "")
    if name == "" then return name end
    -- Lua 5.1 patterns have no |; Reloe names are "Nymrissa - Heroic".
    local base = name:match("^(.*) %- Normal%s*$")
        or name:match("^(.*) %- Heroic%s*$")
        or name:match("^(.*) %- Mythic%s*$")
    if base and base ~= "" then name = base end
    if not difficultyName or difficultyName == "" then return name end
    return name .. " - " .. difficultyName
end

function NT.NextAfter(order, skipped, killedEncID)
    skipped = skipped or {}
    local seen = false
    for _, id in ipairs(order or {}) do
        if seen and not skipped[id] then return id end
        if id == killedEncID then seen = true end
    end
    return nil
end

function NT.AurasSecret()
    local fn = C_Secrets and C_Secrets.ShouldAurasBeSecret
    if not fn then return false end
    local ok, secret = pcall(fn)
    return ok and secret and true or false
end

function NT.ShouldEnqueueKill(kill)
    return kill ~= nil and kill ~= 0
end

function NT.ShouldEnqueueZone(prevVisit, newVisit, instanceType, difficultyID, isLead)
    if not isLead then return false end
    if instanceType ~= "raid" then return false end
    if not NT.VALID_DIFFICULTY[NT.NoteDifficulty(difficultyID)] then return false end
    if not newVisit then return false end
    return prevVisit ~= newVisit
end

-- Leave (open world / wrong difficulty) drops the visit so a later re-enter is new.
-- Must run even when the module is off, otherwise hearth-while-disabled sticks the token.
function NT.ClearVisitIfLeftRaid()
    if not KART_Settings then return false end
    local _, instanceType, difficultyID = GetInstanceInfo()
    if instanceType ~= "raid" or not NT.VALID_DIFFICULTY[NT.NoteDifficulty(difficultyID)] then
        NT.lastVisit = nil
        KART_Settings.ntLastVisit = 0
        NT._queueShareCursor = nil
        return true
    end
    return false
end

function NT.AcceptGeneration(localGen, incomingGen)
    localGen = tonumber(localGen) or 0
    incomingGen = tonumber(incomingGen) or 0
    return incomingGen > localGen
end

function NT.BumpGeneration(localGen, lastReceived)
    local a = tonumber(localGen) or 0
    local b = tonumber(lastReceived) or 0
    if b > a then a = b end
    return a + 1
end

function NT.InstanceKey(mapId, difficultyID)
    return tostring(mapId or 0) .. ":" .. tostring(difficultyID or 0)
end

function NT.EnsureShape(settings)
    if not settings then return end
    if settings.ntModuleEnabled == nil then settings.ntModuleEnabled = false end
    settings.ntOperatorName = settings.ntOperatorName or ""
    settings.ntOrderByInstance = settings.ntOrderByInstance or {}
    if settings.ntLastVisit == nil then settings.ntLastVisit = 0 end
    if settings.ntGeneration == nil then settings.ntGeneration = 0 end
    settings.ntEditor = settings.ntEditor or ""
end

function NT.LocalGeneration()
    if KART_Settings then
        local g = tonumber(KART_Settings.ntGeneration)
        if g then return g end
    end
    return tonumber(NT.generation) or 0
end

local function escapeUI(s)
    return tostring(s or ""):gsub("|", "||")
end

-- Sync and the panel print through this. The helper stays with PlayerPrint.
NT.escapeUI = escapeUI

function NT.PlayerPrint(msg)
    print(escapeUI(msg))
end

local function bumpAndPublish()
    if not KART_Settings then return end
    -- Spec: checksum is the cursor note that would be sent, not the last sent body.
    local cursor = tonumber(KART_Settings.ntCursor) or 0
    local _, diff = NT.RaidMapDiff()
    local diffName = NT.DIFFICULTY_NAMES[diff]
    local noteName = (cursor ~= 0 and diffName) and NT.NoteNameForEncounter(cursor, diffName) or nil
    KART_Settings.ntChecksum = (noteName and NT.CursorChecksum(noteName)) or ""
    if NT.LocalMayPublishState() then
        local nextGen = NT.BumpGeneration(NT.generation or 0, KART_Settings.ntGeneration)
        NT.generation = nextGen
        KART_Settings.ntGeneration = nextGen
        local name = UnitName("player")
        if name then KART_Settings.ntEditor = name end
        NT.PublishState()
    end
    if NT.RefreshBossList then NT.RefreshBossList() end
    if NT.statusLabel and NT.RefreshStatus then NT.RefreshStatus() end
end

-- SetOrder publishes from here. NotesSync.lua calls NT.bumpAndPublish.
NT.bumpAndPublish = bumpAndPublish

function NT.SetOrder(mapKey, order)
    if not KART_Settings or not mapKey then return end
    NT.EnsureShape(KART_Settings)
    local bag = KART_Settings.ntOrderByInstance[mapKey]
    if not bag then
        bag = { order = {}, skipped = {} }
        KART_Settings.ntOrderByInstance[mapKey] = bag
    end
    local copy = {}
    for i, id in ipairs(order or {}) do copy[i] = id end
    bag.order = copy
    bag.skipped = bag.skipped or {}
    bumpAndPublish()
end

function NT.SetSkipped(mapKey, encID, skipped)
    if not KART_Settings or not mapKey or not encID then return end
    NT.EnsureShape(KART_Settings)
    local bag = KART_Settings.ntOrderByInstance[mapKey]
    if not bag then
        bag = { order = {}, skipped = {} }
        KART_Settings.ntOrderByInstance[mapKey] = bag
    end
    bag.skipped = bag.skipped or {}
    if skipped then
        bag.skipped[encID] = true
    else
        bag.skipped[encID] = nil
    end
    if skipped and tonumber(KART_Settings.ntCursor) == encID then
        KART_Settings.ntCursor = NT.ResolveSendableCursor(encID) or 0
    end
    bumpAndPublish()
end

-- Tonight's start. Does not skip earlier bosses; they stay on the list.
-- Town (no group): anyone may set it locally. In a group: lead or operator.
function NT.SetCursor(encID)
    if not KART_Settings or not encID then return end
    if not NT.LocalMayPublishState() and IsInGroup() then return end
    NT.EnsureShape(KART_Settings)
    encID = tonumber(encID)
    if not encID then return end
    if tonumber(KART_Settings.ntCursor) == encID then return end
    KART_Settings.ntCursor = encID
    bumpAndPublish()
end

-- InstanceDocumentation.lua.annotated.lua:145-151. No secret mark. Environment All.
-- Outside a notes-valid raid this is only the difficulty. The map stays inferred,
-- and nothing here is written into the published stand. Solo, the setting is
-- only the player's own (Wiki.lua:7264 IsInGroup), so the note majority stays.
local function GroupRaidDifficulty()
    if type(GetRaidDifficultyID) ~= "function" then return nil end
    if not IsInGroup() then return nil end
    local diff = GetRaidDifficultyID()
    local util = LibStub and LibStub("KAUtil-1.0", true)
    if util and util.IsSecret(diff) then return nil end
    diff = NT.NoteDifficulty(tonumber(diff))
    if not NT.VALID_DIFFICULTY[diff] then return nil end
    return diff
end

-- Local GetInstanceInfo when that is a notes-valid raid; otherwise the published stand.
function NT.RaidMapDiff()
    local _, instanceType, diff = GetInstanceInfo()
    local mapId = select(8, GetInstanceInfo())
    diff = NT.NoteDifficulty(diff)
    if instanceType == "raid" and NT.VALID_DIFFICULTY[diff] then
        if KART_Settings then
            KART_Settings.ntMapId = mapId
            KART_Settings.ntDiff = diff
        end
        return mapId, diff
    end
    if KART_Settings then
        local standMap = tonumber(KART_Settings.ntMapId) or 0
        local standDiff = tonumber(KART_Settings.ntDiff) or 0
        if standMap ~= 0 and NT.VALID_DIFFICULTY[standDiff] then
            return standMap, standDiff
        end
    end
    -- Operator in town before anyone zones in: pick the current-tier raid
    -- whose encounters overlap imported NSRT notes (not the world-boss journal).
    -- 1-boss lairs may have no EJ raid overlap — still use the note difficulty
    -- so AppendMissingNoteIds can populate the list (map stays unpublished).
    -- The group's raid difficulty replaces that difficulty guess only.
    local infMap, infDiff = NT.InferRaidStand()
    local chosen = GroupRaidDifficulty() or infDiff
    if infMap and NT.VALID_DIFFICULTY[chosen] then
        return infMap, chosen
    end
    if NT.VALID_DIFFICULTY[chosen] then
        return 0, chosen
    end
    return mapId, diff
end

-- Live instance stamps ntMapId/ntDiff; Infer does not. Flush/Share wait for this.
function NT.HasPublishedStand(settings)
    settings = settings or KART_Settings
    if type(settings) ~= "table" then return false end
    local standMap = tonumber(settings.ntMapId) or 0
    local standDiff = tonumber(settings.ntDiff) or 0
    return standMap ~= 0 and NT.VALID_DIFFICULTY[standDiff] == true
end

function NT.CurrentMapKey()
    local mapId, diff = NT.RaidMapDiff()
    return NT.InstanceKey(mapId, diff)
end

function NT.Move(i, j)
    if not KART_Settings then return end
    local key = NT._listMapKey or NT.CurrentMapKey()
    if not key then return end
    NT.EnsureShape(KART_Settings)
    local bag = KART_Settings.ntOrderByInstance[key]
    if not bag or not bag.order then return end
    local ia, ib = i, j
    local idA = NT._visibleIds and NT._visibleIds[i]
    local idB = NT._visibleIds and NT._visibleIds[j]
    if idA and idB then
        local function ensure(id)
            for _, x in ipairs(bag.order) do
                if x == id then return end
            end
            bag.order[#bag.order + 1] = id
        end
        ensure(idA)
        ensure(idB)
        ia, ib = nil, nil
        for idx, id in ipairs(bag.order) do
            if id == idA then ia = idx end
            if id == idB then ib = idx end
        end
    end
    if not ia or not ib or ia == ib then return end
    local item = table.remove(bag.order, ia)
    if not item then return end
    table.insert(bag.order, ib, item)
    NT.SetOrder(key, bag.order)
end

-- Last EJ tier is Mythic+; current expansion raids are numTiers-1 (AutoNote / RC).
local function ejRaidTier()
    if type(EJ_GetNumTiers) ~= "function" then return nil end
    local num = EJ_GetNumTiers() or 0
    if num <= 0 then return nil end
    return num > 1 and (num - 1) or num
end

local function ejEncounters(journalId)
    local out = {}
    if not journalId or journalId == 0 then return out end
    if type(EJ_GetEncounterInfoByIndex) ~= "function" then return out end
    if type(EJ_SelectInstance) == "function" then EJ_SelectInstance(journalId) end
    local i = 1
    while true do
        local name, _, _, _, _, _, dungeonEncounterID = EJ_GetEncounterInfoByIndex(i, journalId)
        if not name then break end
        if dungeonEncounterID then
            out[#out + 1] = { id = dungeonEncounterID, name = name }
        end
        i = i + 1
    end
    return out
end

-- No live raid and no published stand: difficulty from imported notes, map from
-- the current-tier EJ raid with the most matching encounter IDs. Index 1 is world bosses.
-- When notes exist but no EJ map scores (1-boss lair, other raid), still return the
-- difficulty so the list can AppendMissing; second return is nil for the map.
function NT.InferRaidStand() -- luacheck: ignore 561
    local counts = { Normal = 0, Heroic = 0, Mythic = 0 }
    if type(NSRT) == "table" and type(NSRT.Reminders) == "table" then
        for _, body in pairs(NSRT.Reminders) do
            if type(body) == "string" then
                local _, diff = NT.ParseNoteHeader(body)
                if diff and counts[diff] then counts[diff] = counts[diff] + 1 end
            end
        end
    end
    local bestName, bestN = nil, 0
    local prefer = { "Mythic", "Heroic", "Normal" }
    for i = 1, #prefer do
        local name = prefer[i]
        if counts[name] > bestN then
            bestName, bestN = name, counts[name]
        end
    end
    if not bestName then return nil end
    local diffId = NT.DIFFICULTY_IDS[bestName]
    local noteSet = {}
    if type(NSRT) == "table" and type(NSRT.Reminders) == "table" then
        for _, body in pairs(NSRT.Reminders) do
            if type(body) == "string" then
                local enc, diff = NT.ParseNoteHeader(body)
                if enc and diff == bestName then noteSet[enc] = true end
            end
        end
    end
    local tier = ejRaidTier()
    if not tier or type(EJ_GetInstanceByIndex) ~= "function" then
        return nil, diffId
    end
    if type(EJ_SelectTier) == "function" then EJ_SelectTier(tier) end
    local bestMap, bestScore = nil, 0
    local idx = 2
    while true do
        local instId = EJ_GetInstanceByIndex(idx, true)
        if not instId then break end
        local score = 0
        local encs = ejEncounters(instId)
        for n = 1, #encs do
            if noteSet[encs[n].id] then score = score + 1 end
        end
        if score > bestScore then
            local mapId = type(EJ_GetInstanceInfo) == "function" and select(10, EJ_GetInstanceInfo(instId)) or nil
            if mapId and mapId ~= 0 then
                bestScore = score
                bestMap = mapId
            end
        end
        idx = idx + 1
    end
    if not bestMap or bestScore == 0 then
        return nil, diffId
    end
    return bestMap, diffId
end

-- Tests inject NT._encountersForMap; live clients walk the Encounter Journal.
-- Do not numeric-sort encounter IDs: EJ / injected order is kill order.
function NT.EncountersFromEJ()
    local out = {}
    if type(EJ_GetNumTiers) ~= "function" or type(EJ_GetEncounterInfoByIndex) ~= "function" then
        return out
    end
    local mapId = NT.RaidMapDiff()
    if not mapId or mapId == 0 then return out end
    local journalId
    if type(EJ_GetInstanceForMap) == "function" then
        journalId = EJ_GetInstanceForMap(mapId)
    end
    if (not journalId or journalId == 0) and type(EJ_GetInstanceByIndex) == "function" then
        local tier = ejRaidTier()
        if tier and type(EJ_SelectTier) == "function" then EJ_SelectTier(tier) end
        local idx = 1
        while true do
            local instId = EJ_GetInstanceByIndex(idx, true)
            if not instId then break end
            local infoMap
            if type(EJ_GetInstanceInfo) == "function" then
                infoMap = select(10, EJ_GetInstanceInfo(instId))
            end
            if mapId and infoMap == mapId then
                journalId = instId
                break
            end
            idx = idx + 1
        end
    end
    if not journalId or journalId == 0 then return out end
    return ejEncounters(journalId)
end

function NT.EncountersForMap()
    if type(NT._encountersForMap) == "function" then
        return NT._encountersForMap() or {}
    end
    return NT.EncountersFromEJ()
end

-- Notes whose encounter is not in this map's EJ (other raid, or a 1-boss lair)
-- still belong on the list. The night may interleave two raids; do not filter
-- those ids out. Reviewed 2026-08-28: docs/REVIEW-DECISIONS.md.
function NT.AppendMissingNoteIds(order, difficultyName)
    local seen = {}
    local out = {}
    for _, id in ipairs(order or {}) do
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    if not difficultyName then return out end
    for _, n in ipairs(NT.ListSharedNotes(difficultyName)) do
        local id = n.encID
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    return out
end

function NT.DefaultEncounterOrder()
    local list = NT.EncountersForMap()
    local order = {}
    for _, enc in ipairs(list) do
        if enc.id then
            order[#order + 1] = enc.id
        end
    end
    local _, diff = NT.RaidMapDiff()
    return NT.AppendMissingNoteIds(order, NT.DIFFICULTY_NAMES[diff])
end

-- ActiveReminder matching this encounter wins; otherwise first sorted name.
-- Reviewed 2026-08-28: NSRT has no import order. See docs/REVIEW-DECISIONS.md.
function NT.NoteNameForEncounter(encID, difficultyName)
    if not encID or not difficultyName then return nil end
    if type(NSRT) == "table" and type(NSRT.ActiveReminder) == "string" and NSRT.ActiveReminder ~= "" then
        local body = NT.NoteBody(NSRT.ActiveReminder)
        if body then
            local enc, diff = NT.ParseNoteHeader(body)
            if enc == encID and diff == difficultyName then
                return NSRT.ActiveReminder
            end
        end
    end
    for _, n in ipairs(NT.ListSharedNotes(difficultyName)) do
        if n.encID == encID then return n.name end
    end
    return nil
end

-- wipeAll: a new library (import / delete). Last night's drag bags must not survive.
-- Clear the published stand too: a leftover Mythic stand with a fresh Heroic paste
-- would filter the list to empty ("No further note") until someone zones in.
function NT.ResetOrder(resetCursor, wipeAll)
    if not KART_Settings then return end
    NT.EnsureShape(KART_Settings)
    if wipeAll then
        KART_Settings.ntOrderByInstance = {}
        NT._listMapKey = nil
        KART_Settings.ntMapId = 0
        KART_Settings.ntDiff = 0
    end
    local key = NT._listMapKey or NT.CurrentMapKey()
    KART_Settings.ntOrderByInstance[key] = {
        order = NT.DefaultEncounterOrder(),
        skipped = {},
    }
    if resetCursor then
        KART_Settings.ntCursor = 0
    end
    bumpAndPublish()
end

function NT.MatchOperator(operatorName, unitName, realm, nickname)
    if not operatorName or operatorName == "" or not unitName then return false end
    local KAUtil = LibStub("KAUtil-1.0")
    local fold = function(s) return KAUtil.CaseFold(s) end
    local want = fold(operatorName)
    if want == fold(unitName) then return true end
    if nickname and want == fold(nickname) then return true end
    if realm and realm ~= "" then
        local qualified = fold(unitName) .. "-" .. fold(realm)
        local canon = fold(unitName) .. "-" .. KAUtil.CanonRealm(realm)
        if want == qualified or want == canon then return true end
        -- operator typed with a space in the realm
        if want == fold(unitName .. "-" .. realm) then return true end
        local opBase, opRealm = operatorName:match("^(.-)%-(.+)$")
        if opBase and opRealm then
            local opCanon = fold(opBase) .. "-" .. KAUtil.CanonRealm(opRealm)
            if opCanon == qualified or opCanon == canon then return true end
        end
    end
    return false
end

function NT.ChooseSender(opts)
    if not opts or opts.moduleEnabled == false or not opts.hasNote then return nil end
    local opOk = opts.operatorPresent and opts.operatorAssist and opts.operatorKart and opts.checksumMatch
    if opOk then return "operator" end
    if opts.isLead then return "lead" end
    return nil
end

-- =====================================================================
--  NSRT adapter (globals at call time — OptionalDep may load after this file)
-- =====================================================================

function NT.HasNSRT()
    return type(NSRT) == "table"
end

function NT.NoteBody(name)
    if type(name) ~= "string" or name == "" then return nil end
    if type(NSRT) ~= "table" or type(NSRT.Reminders) ~= "table" then return nil end
    local body = NSRT.Reminders[name]
    if type(body) ~= "string" or body == "" then return nil end
    return body
end

function NT.ListSharedNotes(difficultyName)
    local out = {}
    if type(NSRT) ~= "table" or type(NSRT.Reminders) ~= "table" then return out end
    local names = {}
    for name, body in pairs(NSRT.Reminders) do
        if type(name) == "string" and type(body) == "string" then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        local body = NSRT.Reminders[name]
        local enc, diff = NT.ParseNoteHeader(body)
        if enc and diff == difficultyName then
            out[#out + 1] = { name = name, encID = enc, body = body }
        end
    end
    return out
end

-- Paste box: Reloe's shared import on this client. Does not put the body on KASC.
function NT.ImportReminderText(str)
    if type(str) ~= "string" then str = "" end
    str = str:match("^%s*(.-)%s*$") or ""
    if str == "" then return "empty" end
    local n = 0
    for _ in str:gmatch("EncounterID:") do
        n = n + 1
    end
    if n == 0 then return "parse" end
    local NSI = NorthernSkyRaidTools
    if type(NSI) ~= "table" or type(NSI.ImportFullReminderString) ~= "function" then
        return "no_nsrt"
    end
    local ok = pcall(NSI.ImportFullReminderString, NSI, str, false, false)
    if not ok then return "no_nsrt" end
    -- A new paste is a new library. Do not keep last night's drag order.
    NT.ResetOrder(true, true)
    -- NSRT keeps the notes the paste does not mention. The invite library does too.
    local WU = KART.WU
    if WU and type(WU.MergeImportedText) == "function" then
        WU.MergeImportedText(str)
    end
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
    if NT.RefreshStatus then NT.RefreshStatus() end
    return "ok", n
end

function NT.ClearImportEditBox()
    if NT.ImportEditBox and NT.ImportEditBox.SetText then
        NT.ImportEditBox:SetText("")
    end
end

function NT.DeleteSharedNotes()
    local NSI = NorthernSkyRaidTools
    if type(NSI) ~= "table" or type(NSI.RemoveReminder) ~= "function" then
        return "no_nsrt"
    end
    local names = {}
    if type(NSI.GetAllReminderNames) == "function" then
        local ok, list = pcall(NSI.GetAllReminderNames, NSI, false)
        if ok and type(list) == "table" then
            for i = 1, #list do
                local entry = list[i]
                local name = type(entry) == "table" and entry.name or entry
                if type(name) == "string" then names[#names + 1] = name end
            end
        end
    end
    if #names == 0 and type(NSRT) == "table" and type(NSRT.Reminders) == "table" then
        for name in pairs(NSRT.Reminders) do
            if type(name) == "string" then names[#names + 1] = name end
        end
    end
    if #names == 0 then
        NT.ClearImportEditBox()
        return "empty"
    end
    for i = 1, #names do
        pcall(NSI.RemoveReminder, NSI, names[i], false)
    end
    if type(NSI.UpdateReminderFrame) == "function" then
        pcall(NSI.UpdateReminderFrame, NSI, true)
    end
    NT.ResetOrder(true, true)
    if NT.RefreshStatus then NT.RefreshStatus() end
    NT.ClearImportEditBox()
    return "ok", #names
end

if KART.UI and KART.UI.RegisterStaticPopup then
    KART.UI:RegisterStaticPopup("KART_NT_DELETE_CONFIRM", {
        text = (KART.L and KART.L.NT_DELETE_CONFIRM)
            or "Delete all shared notes from Northern Sky on this character?",
        button1 = YES,
        button2 = NO,
        OnAccept = function()
            local Lx = KART.L or {}
            local status, n = NT.DeleteSharedNotes()
            local msg
            if status == "ok" then
                msg = string.format(Lx.NT_STATUS_DELETED or "%d", n or 0)
            elseif status == "empty" then
                msg = Lx.NT_STATUS_DELETE_EMPTY or ""
            else
                msg = Lx.NT_STATUS_NO_NSRT or ""
            end
            if NT.importStatusLabel and NT.importStatusLabel.SetText then
                NT.importStatusLabel:SetText(escapeUI(msg))
            end
            if NT.SetStatus then NT.SetStatus(msg) end
            if msg ~= "" then NT.PlayerPrint(msg) end
        end,
    })
end

function NT.Share(name)
    local NSI = NorthernSkyRaidTools
    if type(NSI) ~= "table" then return false end
    if type(NSI.SetReminder) ~= "function" or type(NSI.Broadcast) ~= "function" then return false end
    if type(NSRT) ~= "table" or type(NSRT.Reminders) ~= "table" then return false end
    local body = NSRT.Reminders[name]
    if type(body) ~= "string" or body == "" then return false end
    local okSet = pcall(NSI.SetReminder, NSI, name)
    if not okSet then return false end
    local okSend = pcall(NSI.Broadcast, NSI, "NSI_REM_SHARE", "RAID", NSRT.Reminders[name], nil, true)
    if not okSend then return false end
    NT.pendingFlush = nil
    return true
end

function NT.CursorChecksum(name)
    local body = NT.NoteBody(name)
    if not body then return nil end
    return NT.Checksum(body)
end
