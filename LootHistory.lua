-- Loot history store, filter, window, and JSON export.
-- The window and the export dialog use the shared council frame.
-- RC capture and the LH_* sync live in LootHistoryRC.lua, which loads next.
local addonName, KART = ...
if KART.IS_FOREVER then return end
KART.LH = KART.LH or {}
local LH = KART.LH
local KAUtil = LibStub("KAUtil-1.0")
local KAUI = LibStub("KAUI-1.0")
local KASC = LibStub("KASC-1.0")

LH.filters = { player = nil, playerIds = nil, reason = nil, search = "", hideBonus = false }

-- Drops, and refuses to import or sync, anything from before this morning.
-- 19 Aug 2026 00:00:00 UTC. RC stores dates as YYYY/MM/DD, which sorts as text.
local HISTORY_CUTOFF_DATE = "2026/08/19"
local HISTORY_CUTOFF_UNIX = 1787097600

local function BeforeCutoff(dateStr, unixTime)
    if type(dateStr) == "string" and dateStr:match("^%d%d%d%d/%d%d/%d%d$") then
        return dateStr < HISTORY_CUTOFF_DATE
    end
    if type(unixTime) == "number" then
        return unixTime < HISTORY_CUTOFF_UNIX
    end
    return false
end

function LH.RowBeforeCutoff(row)
    if type(row) ~= "table" then return false end
    return BeforeCutoff(row.dateStr, row.time)
end

local MAX_STORE = 5000
local SEP = "\001"
local ROW_SEP = "\002"
-- The RC sync file builds the same wire strings. Encode and decode stay here.
LH.SEP = SEP
LH.ROW_SEP = ROW_SEP
local ROW_FIELDS = {
    "id", "epoch", "time", "item", "winner", "reason", "boss", "class",
    "colorR", "colorG", "colorB", "difficulty", "difficultyID", "instance", "instanceID", "session",
    "votes", "gear1", "gear2", "responseID", "isAwardReason", "note", "owner",
    "dateStr", "timeStr", "instanceLabel",
}
local ROW_MIN = 16


function LH.Split(s, sep)
    local out, startAt = {}, 1
    if s == nil then return out end
    while true do
        local a, b = string.find(s, sep, startAt, true)
        if not a then
            out[#out + 1] = string.sub(s, startAt)
            return out
        end
        out[#out + 1] = string.sub(s, startAt, a - 1)
        startAt = b + 1
    end
end

local function EmptyToNil(s)
    if s == nil or s == "" then return nil end
    return s
end


function LH.EnsureStore()
    if type(KART_LootHistory) ~= "table" then KART_LootHistory = {} end
    local epoch = tonumber(KART_LootHistoryEpoch)
    if not epoch then
        epoch = 1
        KART_LootHistoryEpoch = 1
    end
    return KART_LootHistory, epoch
end

-- Who else answered for an item, by the row's id. Its own saved table: the
-- Companion reads KART_LootHistory out of the file, so the rows stay as they are.
function LH.CandidateStore()
    if type(KART_LCCandidates) ~= "table" then KART_LCCandidates = {} end
    return KART_LCCandidates
end

-- Every row leaves the history through here, and its candidates go with it.
function LH.RemoveAt(i)
    local row = table.remove(KART_LootHistory, i)
    if row and row.id then LH.CandidateStore()[row.id] = nil end
end

-- A clear stores its server time as the epoch. An award from before it stays
-- out, also when the session log or a gap reply brings it again. The first
-- epoch is 1, and no award time is that low.
function LH.BeforeClear(at)
    local _, epoch = LH.EnsureStore()
    return type(at) == "number" and at > 0 and at <= epoch
end

function LH.EncodeRow(row)
    row = row or {}
    local color = row.color or {}
    local values = {
        row.id, row.epoch, row.time, row.item, row.winner, row.reason, row.boss, row.class,
        color.r, color.g, color.b, row.difficulty, row.difficultyID, row.instance, row.instanceID,
        row.session, row.votes, row.gear1, row.gear2, row.responseID,
        row.isAwardReason and "1" or "", row.note, row.owner, row.dateStr, row.timeStr, row.instanceLabel,
    }
    local parts = {}
    for i = 1, #ROW_FIELDS do
        local v = values[i]
        parts[i] = v == nil and "" or tostring(v)
    end
    -- Only a council row has it. A row from RCLootCouncil keeps its old form.
    if row.player then parts[#parts + 1] = row.player end
    return table.concat(parts, SEP)
end

function LH.DecodeRow(payload)
    if type(payload) ~= "string" or payload == "" then return nil end
    local parts = LH.Split(payload, SEP)
    if #parts < ROW_MIN then return nil end
    local r = tonumber(parts[9])
    local g = tonumber(parts[10])
    local b = tonumber(parts[11])
    return {
        id = EmptyToNil(parts[1]),
        epoch = tonumber(parts[2]),
        time = tonumber(parts[3]),
        item = parts[4] or "",
        winner = parts[5] or "",
        reason = parts[6] or "",
        boss = EmptyToNil(parts[7]),
        class = EmptyToNil(parts[8]),
        color = (r and g and b) and { r = r, g = g, b = b } or nil,
        difficulty = parts[12] or "",
        difficultyID = tonumber(parts[13]),
        instance = EmptyToNil(parts[14]),
        instanceID = tonumber(parts[15]),
        session = tonumber(parts[16]),
        votes = tonumber(parts[17]),
        gear1 = EmptyToNil(parts[18]),
        gear2 = EmptyToNil(parts[19]),
        responseID = EmptyToNil(parts[20]),
        isAwardReason = parts[21] == "1",
        note = EmptyToNil(parts[22]),
        owner = EmptyToNil(parts[23]),
        dateStr = EmptyToNil(parts[24]),
        timeStr = EmptyToNil(parts[25]),
        instanceLabel = EmptyToNil(parts[26]),
        player = EmptyToNil(parts[27]),
    }
end

local function Trim()
    while #KART_LootHistory > MAX_STORE do
        local oldest, oldestTime = 1, KART_LootHistory[1].time or 0
        for i = 2, #KART_LootHistory do
            local t = KART_LootHistory[i].time or 0
            if t < oldestTime then oldest, oldestTime = i, t end
        end
        LH.RemoveAt(oldest)
    end
end

function LH.Put(row)
    LH.EnsureStore()
    if type(row) ~= "table" or not row.id then return nil end
    for i, existing in ipairs(KART_LootHistory) do
        if existing.id == row.id then
            KART_LootHistory[i] = row
            return row
        end
    end
    KART_LootHistory[#KART_LootHistory + 1] = row
    Trim()
    return row
end

function LH.Checksum()
    local _, epoch = LH.EnsureStore()
    local ids = {}
    for _, row in ipairs(KART_LootHistory) do
        if (row.epoch or 1) == epoch and row.id then ids[#ids + 1] = row.id end
    end
    table.sort(ids)
    local h = 0
    for _, id in ipairs(ids) do
        for i = 1, #id do
            h = (h * 31 + string.byte(id, i)) % 0x7FFFFFFF
        end
    end
    return h
end

local function CouncilOn()
    return KART_Settings and KART_Settings.kartCouncilActive == true
end

local function DropKeyId(id)
    return type(id) == "string" and id:match("^k%d+c%d+e%d+t%d+$") ~= nil
end

local function AwardedAt(state, dropKey)
    local at
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.dropKey == dropKey and ev.kind == "CL_GIVEN" then
            if type(ev.awardedAt) == "number" then at = ev.awardedAt end
        end
    end
    return at or 0
end

function LH.AwardCleared(state, dropKey)
    return LH.BeforeClear(AwardedAt(state, dropKey))
end

local function KeepWinner(row, want)
    local winner = row.winner or ""
    if not want then return true end
    return string.find(KAUtil.CaseFold(winner), want, 1, true) ~= nil
end

-- While the council path is on, only its rows are shown. RC rows stay in the store.
-- A drop the live log no longer awards is hidden. The stored row is the one to show: it
-- was written while the winner was in the group and keeps the name after they left.
local function CouncilRows(filter)
    local _, epoch = LH.EnsureStore()
    local want = filter and filter ~= "" and KAUtil.CaseFold(filter) or nil
    local out, hidden = {}, {}
    local session = KART.LCSession
    local state = KART.LC and KART.LC.State and KART.LC.State()
    if session and session.Award and type(state) == "table" and type(state.drops) == "table" then
        for key in pairs(state.drops) do
            hidden[key] = not session.Award(state, key) or LH.AwardCleared(state, key) or LH.IsDeleted(key)
        end
    end
    for _, row in ipairs(KART_LootHistory) do
        if (row.epoch or 1) == epoch and DropKeyId(row.id) and not hidden[row.id]
            and KeepWinner(row, want) then
            out[#out + 1] = row
        end
    end
    table.sort(out, function(a, b) return (a.time or 0) > (b.time or 0) end)
    return out
end

function LH.VisibleRows(filter)
    local test = KART.LCTest
    local rows = test and test.PreviewRows and test.PreviewRows()
    if type(rows) == "table" then return rows end
    if CouncilOn() then return CouncilRows(filter) end
    local _, epoch = LH.EnsureStore()
    local want = filter and filter ~= "" and KAUtil.CaseFold(filter) or nil
    local out = {}
    for _, row in ipairs(KART_LootHistory) do
        if (row.epoch or 1) == epoch then
            local winner = row.winner or ""
            if not want or string.find(KAUtil.CaseFold(winner), want, 1, true) then
                out[#out + 1] = row
            end
        end
    end
    table.sort(out, function(a, b) return (a.time or 0) > (b.time or 0) end)
    return out
end


function LH.DeletedIds()
    if type(KART_LootHistoryDeleted) ~= "table" then KART_LootHistoryDeleted = {} end
    return KART_LootHistoryDeleted
end

function LH.SameWinner(stored, asked)
    if type(stored) ~= "string" or type(asked) ~= "string" then return false end
    if stored == asked then return true end
    local function short(n)
        return (n:match("^([^%-]+)")) or n
    end
    return short(stored) == short(asked)
end

local function IsBonusEntry(e)
    local id = e and e.responseID
    return id == "BONUSROLL" or id == "BONUS_ROLL"
end

-- One map for the window, the filter, the vote tooltip, and the JSON export.
-- The stored reason stays the raw text. Max's names are fixed, not translated.
local REASON_BONUS = "BonusLoot"
local REASON_PERSO = "PersoLoot"
local REASON_NONE = "No Reason"
local REASON_WAIT = {
    ["candidate is selecting response, please wait"] = true,
    ["kandidat wählt die antwort aus, bitte warten"] = true,
}

-- RC's German "Personal Loot - Non tradeable" and "- Rejected Trade" are
-- "Persönliche Beute – Nicht handelbar" and "– Handel abgelehnt" (RC
-- Locale/deDE.lua:516-517). They are personal loot like the English lines.
local PERSO_DE = KAUtil.CaseFold("Persönliche Beute")

local function ReasonRaw(reason)
    if type(reason) ~= "string" then return "" end
    return (reason:match("^%s*(.-)%s*$")) or ""
end

local function MapReason(reason)
    local raw = ReasonRaw(reason)
    if raw == "" then return REASON_NONE end
    local fold = KAUtil.CaseFold(raw)
    if fold == "bonus loot" or fold == "bonusroll" or fold == "bonus_roll"
        or fold == "bonusbeute" then
        return REASON_BONUS
    end
    if fold == "pl" or (fold and (fold:find("personal loot", 1, true)
        or fold:find(PERSO_DE, 1, true))) then
        return REASON_PERSO
    end
    if fold and REASON_WAIT[fold] then return REASON_NONE end
    return raw
end

-- The vote tooltip maps every row of the log on each hover. The map is pure,
-- so each stored text is mapped once and never goes stale. RC's answers are
-- a short list; the cap only guards against a log full of free text.
local reasonMemo, trimMemo, reasonMemoN = {}, {}, 0

local function Remember(reason)
    if reasonMemoN >= 512 then
        reasonMemo, trimMemo, reasonMemoN = {}, {}, 0
    end
    reasonMemo[reason] = MapReason(reason)
    trimMemo[reason] = ReasonRaw(reason)
    reasonMemoN = reasonMemoN + 1
end

function LH.DisplayReason(reason)
    if type(reason) ~= "string" then return REASON_NONE end
    if not reasonMemo[reason] then Remember(reason) end
    return reasonMemo[reason]
end

-- The stored text without the spaces around it, from the same memo.
local function TrimmedReason(reason)
    if type(reason) ~= "string" then return "" end
    if not trimMemo[reason] then Remember(reason) end
    return trimMemo[reason]
end

local function ReasonChannels(color)
    if type(color) ~= "table" then return nil end
    local r = color.r or color[1]
    local g = color.g or color[2]
    local b = color.b or color[3]
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
    return r, g, b
end

-- Only the three mapped names are groups. A clean reason keeps its own
-- color on every row.
local REASON_GROUPS = { [REASON_BONUS] = true, [REASON_PERSO] = true, [REASON_NONE] = true }

local function CountReasonSource(counts, colors, e, shown)
    local raw = TrimmedReason(e.reason)
    local bucket = counts[shown]
    if not bucket then
        bucket = {}
        counts[shown] = bucket
    end
    bucket[raw] = (bucket[raw] or 0) + 1
    if not colors[raw] then
        local r, g, b = ReasonChannels(e.color)
        if r then colors[raw] = { r = r, g = g, b = b } end
    end
end

-- The group's color is the color of its most common raw text. Callers pass
-- every row, not the filtered ones, so a filter does not change it.
function LH.ReasonGroupColors(rows)
    local counts, colors = {}, {}
    for i = 1, #(rows or {}) do
        local e = rows[i]
        local shown = LH.DisplayReason(e.reason)
        if REASON_GROUPS[shown] then CountReasonSource(counts, colors, e, shown) end
    end
    local out = {}
    for shown, bucket in pairs(counts) do
        local best, bestN, bestColor
        for raw, n in pairs(bucket) do
            local has = colors[raw] and true or false
            local take = not best or n > bestN
            if not take and n == bestN then
                if has and not bestColor then take = true
                elseif has == bestColor and raw < best then take = true end
            end
            if take then
                best, bestN, bestColor = raw, n, has
            end
        end
        if best and colors[best] then out[shown] = colors[best] end
    end
    return out
end

function LH.RecentFor(name, limit)
    LH.EnsureStore()
    limit = limit or 5
    local pool = {}
    for _, e in ipairs(KART_LootHistory) do
        -- An award reason (Disenchant, Banking, ...) is not a win. RC's own
        -- latest-awards list skips it the same way (core.lua GetLootDBStatistics).
        if LH.SameWinner(e.player or e.winner, name) and not IsBonusEntry(e) and not e.isAwardReason
            and not LH.IsDeleted(e.id) and not LH.RowBeforeCutoff(e) then
            pool[#pool + 1] = e
        end
    end
    table.sort(pool, function(a, b) return (a.time or 0) > (b.time or 0) end)
    local out = {}
    local groups
    for i = 1, math.min(limit, #pool) do
        local e = pool[i]
        local shown = LH.DisplayReason(e.reason)
        if REASON_GROUPS[shown] and not groups then
            groups = LH.ReasonGroupColors(KART_LootHistory)
        end
        local group = groups and groups[shown]
        out[i] = {
            item = e.item, reason = shown, dateStr = e.dateStr or date("%Y/%m/%d", e.time or 0),
            color = group or e.color,
        }
    end
    return out
end

function LH.WinnersOf(link)
    local want = type(link) == "string" and link:match("item:(%d+)")
    if not want then return {} end
    LH.EnsureStore()
    local groups
    local out = {}
    for _, e in ipairs(KART_LootHistory) do
        local id = type(e.item) == "string" and e.item:match("item:(%d+)")
        if id == want and not IsBonusEntry(e) and not LH.IsDeleted(e.id) and not LH.RowBeforeCutoff(e) then
            -- RCLootCouncil looks this name up and cannot draw a nickname.
            local name = e.player or e.winner or ""
            local shown = LH.DisplayReason(e.reason)
            if REASON_GROUPS[shown] and not groups then
                groups = LH.ReasonGroupColors(KART_LootHistory)
            end
            local group = groups and groups[shown]
            local color = group or e.color or {}
            out[name] = out[name] or {}
            out[name][#out[name] + 1] = {
                lootWon = e.item,
                response = shown,
                color = { color[1] or color.r or 1, color[2] or color.g or 1, color[3] or color.b or 1 },
            }
        end
    end
    return out
end

function LH.IsDeleted(id)
    return type(id) == "string" and id ~= "" and LH.DeletedIds()[id] == true
end

-- Drops one row and remembers the id, so a later catch-up cannot put it back.
function LH.Forget(id)
    if type(id) ~= "string" or id == "" then return end
    LH.DeletedIds()[id] = true
    LH.EnsureStore()
    for i = #KART_LootHistory, 1, -1 do
        if KART_LootHistory[i].id == id then LH.RemoveAt(i) end
    end
    if LH.RelayoutIfShown then LH.RelayoutIfShown() end
end


function LH.ConfirmDelete(id)
    if type(id) ~= "string" or id == "" or not KART.UI then return end
    if GameTooltip then GameTooltip:Hide() end
    StaticPopupDialogs["KART_LH_DELETE_CONFIRM"].text = KART.L.LH_DELETE_CONFIRM_TEXT
    StaticPopup_Show("KART_LH_DELETE_CONFIRM", nil, nil, id)
end




local function GetItemNameFromLink(link)
    if not link or link == "" then return "" end
    return link:match("%[(.-)%]") or link
end

-- The window, the player list, the reason list and the export read one list.
-- While the council is on, that list is the live log. The store stays the
-- source for the export bookkeeping, which is not this view.
local function HistoryRows()
    local test = KART.LCTest
    local rows = test and test.PreviewRows and test.PreviewRows()
    if type(rows) == "table" then return rows end
    if CouncilOn() then return LH.VisibleRows() end
    return KART_LootHistory or {}
end

-- Applies the window's current player/reason/search filters and returns the matching
-- entries newest-first. Shared by the window renderer and the JSON export, which must
-- always agree on what "currently visible" means.
local function GetFilteredEntries()
    local filtered = {}
    for _, e in ipairs(HistoryRows()) do
        -- filters.playerIds is the SET of identities one person is known by in this log: their
        -- winnerKey (GUID) for entries written since 2.6.0, and their plain display name for
        -- everything older. One person, several ids, because that is what a history spanning the
        -- GUID migration actually contains.
        --
        -- It used to be a single id, and LH.GetUniquePlayers produced one entry per DISTINCT id --
        -- so anybody with history on both sides of that migration appeared in the filter twice under
        -- the same name, and neither of the two showed more than half of what they had won.
        local ids = LH.filters.playerIds
        local matchPlayer = (not ids)
            or (e.winnerKey and e.winnerKey ~= "" and ids[e.winnerKey])
            or (e.winner and ids[e.winner])
        local matchReason = (not LH.filters.reason) or (LH.DisplayReason(e.reason) == LH.filters.reason)
        local responseID = e.responseID
        local isBonus = responseID == "BONUSROLL" or responseID == "BONUS_ROLL"
        local matchBonus = not LH.filters.hideBonus or not isBonus
        local matchSearch = true
        if LH.filters.search ~= "" then
            local itemName = KAUtil.CaseFold(GetItemNameFromLink(e.item))
            local winner = KAUtil.CaseFold((e.winner or "") .. " " .. (e.player or ""))
            matchSearch = itemName:find(LH.filters.search, 1, true) ~= nil
                or winner:find(LH.filters.search, 1, true) ~= nil
        end
        if matchPlayer and matchReason and matchBonus and matchSearch then
            table.insert(filtered, e)
        end
    end
    table.sort(filtered, function(a, b) return (a.time or 0) > (b.time or 0) end)
    return filtered
end

-- The same query under a name outside this file. The export dialog needs to COUNT what "everything"
-- would produce, and a second implementation of the filter rules would drift from this one.
LH.FilteredEntries = GetFilteredEntries

-- Every award still waiting to be exported, newest first.
--
-- Deliberately does NOT go through GetFilteredEntries. "Everything" is a view and may follow the
-- window's player/reason/search filters; this is bookkeeping. A filter-respecting cut would mark only
-- the filtered slice as exported and leave the rest of the same evening looking unexported forever --
-- silently, because the player who set the filter sees a plausible list either way.
--
-- Compared against false rather than tested for truthiness: an entry with no field at all was written
-- before this version and counts as already exported, and `not e.exported` would collapse the two.
function LH.UnexportedEntries()
    local out = {}
    for _, e in ipairs(KART_LootHistory or {}) do
        if e.exported == false then table.insert(out, e) end
    end
    table.sort(out, function(a, b) return (a.time or 0) > (b.time or 0) end)
    return out
end

-- Marks a list as exported. Called from the dialog's button, never from opening it: the addon cannot
-- see whether the text was copied, let alone whether the WoWUtils import succeeded, so the only
-- honest moment is one the player chooses.
--
-- The chat line matters more than it looks. The dialog is about to be closed, and this line is what
-- tells the player later that they really did press the button -- the difference between "I think I
-- exported that" and a record.
-- Only entries at exactly false are marked and counted, for the same three-state reason as
-- LH.UnexportedEntries: an entry with no field already counts as exported, so touching it would count
-- it into a number the New side and the button label never showed -- and the chat line's whole job is
-- to agree with the button that was pressed.
--
-- The line goes out on every press, including the one that finds nothing left to do. Zero is an
-- answer, and a press with no line at all is the one case where the player is left with "I think I
-- pressed it" -- exactly the state this line exists to abolish.
function LH.MarkExported(entries)
    local n = 0
    for _, e in ipairs(entries or {}) do
        if e.exported == false then
            e.exported = true
            n = n + 1
        end
    end
    print("|cffff0000KART:|r " .. string.format(KART.L.LH_EXPORT_MARKED, n))
    LH.Refresh()
end

-- Every entry from `list` that is still present in KART_LootHistory, matched by table identity (not
-- by field, since two unrelated entries can otherwise look identical). This is what keeps the export
-- dialog's stashed f.markable honest at press time: a stashed render can outlive the entries it was
-- rendered from, because TrimHistory's 500-entry cap, the reassignment removal in LH.LogHistory and
-- in LH.HandleHistoryEntry, LH.RemoveHistoryForRoll's revoke path, a raid-wide wipe (LH.ClearHistory)
-- and an adopted epoch (LH.AdoptEpoch) can all drop an entry out of KART_LootHistory while the dialog
-- sits open with a reference to it. Filtering at the one place the list is actually used closes every
-- one of those doors at once, including any opened later, instead of chasing each removal site.
local function StillInHistory(list)
    local present = {}
    for _, e in ipairs(KART_LootHistory or {}) do present[e] = true end
    local out = {}
    for _, e in ipairs(list or {}) do
        if present[e] then table.insert(out, e) end
    end
    return out
end

local function JSONEscape(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub("\"", "\\\""):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
    -- Escape any remaining control characters (U+0000–U+001F) as \u00XX so the output is always
    -- valid JSON even if an item name or reason ever contains a stray control byte.
    s = s:gsub("[%z\1-\31]", function(c) return string.format("\\u%04x", string.byte(c)) end)
    return s
end

local function JSONString(key, value)
    return string.format("\"%s\":\"%s\"", key, JSONEscape(value))
end

local function JSONNumber(key, value)
    return string.format("\"%s\":%d", key, value or 0)
end

-- Canonical English difficulty names for JSON export, keyed by Blizzard difficultyID (see
-- GetInstanceInfo/GetDifficultyInfo). The on-screen column stays localized; only the export is
-- normalized to English so a mixed-language raid still produces one consistent "instance" field.
-- Entries logged before difficultyID was tracked fall back to the stored string. History sync now
-- carries the difficultyID over the wire, so backfilled entries are English-canonical too.
local DIFFICULTY_EN = {
    [1]  = "Normal",          -- 5-player dungeon
    [2]  = "Heroic",          -- 5-player dungeon
    [3]  = "10 Player",       -- legacy raid
    [4]  = "25 Player",       -- legacy raid
    [5]  = "10 Player (Heroic)",
    [6]  = "25 Player (Heroic)",
    [7]  = "LFR",             -- legacy raid finder
    [8]  = "Mythic Keystone",
    [9]  = "40 Player",       -- legacy raid
    [14] = "Normal",          -- raid
    [15] = "Heroic",          -- raid
    [16] = "Mythic",          -- raid
    [17] = "LFR",             -- raid finder
    [23] = "Mythic",          -- 5-player dungeon
    [24] = "Timewalking",     -- dungeon
    [33] = "Timewalking",     -- raid
    [208] = "Delve",
}

-- Canonical English slot names for JSON export, keyed by INVTYPE_* token. Same reasoning as
-- DIFFICULTY_EN above: _G[token] would return the WoW *client-locale* slot name ("Kopf" on a
-- German client), so a mixed-language raid would produce inconsistent "equipLoc" fields. Mapping
-- the locale-independent token to its English name keeps the export English-canonical, matching
-- what an English client's RCLootCouncil export would contain.
local INVTYPE_EN = {
    INVTYPE_HEAD = "Head",
    INVTYPE_NECK = "Neck",
    INVTYPE_SHOULDER = "Shoulder",
    INVTYPE_BODY = "Shirt",
    INVTYPE_CHEST = "Chest",
    INVTYPE_ROBE = "Chest",
    INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs",
    INVTYPE_FEET = "Feet",
    INVTYPE_WRIST = "Wrist",
    INVTYPE_HAND = "Hands",
    INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket",
    INVTYPE_CLOAK = "Back",
    INVTYPE_WEAPON = "One-Hand",
    INVTYPE_SHIELD = "Off Hand",
    INVTYPE_2HWEAPON = "Two-Hand",
    INVTYPE_WEAPONMAINHAND = "Main Hand",
    INVTYPE_WEAPONOFFHAND = "Off Hand",
    INVTYPE_HOLDABLE = "Held In Off-hand",
    INVTYPE_RANGED = "Ranged",
    INVTYPE_RANGEDRIGHT = "Ranged",
    INVTYPE_THROWN = "Thrown",
    INVTYPE_RELIC = "Relic",
    INVTYPE_TABARD = "Tabard",
}

-- Canonical English item subtype for export, keyed by numeric classID/subClassID — locale-
-- independent, unlike C_Item.GetItemInfoInstant's localized itemSubType ("Platte" on a German
-- client). Same English-canonical reasoning as DIFFICULTY_EN/INVTYPE_EN. Covers armor and weapons
-- (the item classes that pass through Loot Council); anything else exports an empty subType rather
-- than leaking a localized name.
local SUBTYPE_EN = {
    [4] = { -- Armor
        [0] = "Miscellaneous", [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate",
        [5] = "Cosmetic", [6] = "Shield",
    },
    [2] = { -- Weapon
        [0] = "Axe", [1] = "Axe", [2] = "Bow", [3] = "Gun", [4] = "Mace", [5] = "Mace",
        [6] = "Polearm", [7] = "Sword", [8] = "Sword", [9] = "Warglaive", [10] = "Staff",
        [13] = "Fist Weapon", [15] = "Dagger", [16] = "Thrown", [18] = "Crossbow", [19] = "Wand",
        [20] = "Fishing Pole",
    },
}

local function SubTypeExport(classID, subClassID)
    local byClass = classID and SUBTYPE_EN[classID]
    return (byClass and subClassID and byClass[subClassID]) or ""
end

-- Localized difficulty name for on-screen display; falls back to the stored string for pre-id entries.
function LH.DifficultyDisplay(e)
    if e.difficultyID then
        local name = GetDifficultyInfo(e.difficultyID)
        if name and name ~= "" then return name end
    end
    return e.difficulty
end

-- Canonical English difficulty name for export; falls back to the stored (possibly localized) string.
function LH.DifficultyExport(e)
    return (e.difficultyID and DIFFICULTY_EN[e.difficultyID]) or e.difficulty or ""
end

-- =====================================================================
--  RCLootCouncil-compatible JSON export
-- =====================================================================
-- RC's ids are "<servertime>-<number>". A council row is known by its drop, so its id is
-- made from that: the same on every client, and the same after a correction.
local function ExportId(id)
    local item, copy, at = tostring(id or ""):match("^k(%d+)c(%d+)e%d+t(%d+)$")
    if not item then return id end
    return string.format("%s-%d", at, item * 100 + copy)
end

-- Mirrors the field set/order RCLootCouncil itself produces via its "Standard JSON output"
-- history export, so the result can be pasted into any tool built to read an RCLootCouncil
-- export (e.g. wowaudit). Field order matches LootHistory:ExportJSON. Values RC did not
-- send (a log=false award never fires RCMLLootHistorySend) stay empty rather than invented.
-- Respects the history window's current player/reason/search filters, same as RCLootCouncil's
-- own export (which only exports what's currently visible).
function LH.BuildRCLootCouncilJSON(entries) -- luacheck: ignore 561
    -- Defaults to what the window is showing, which is what RCLootCouncil's own export does and what
    -- every existing caller expects. The cut passes its own list instead.
    entries = entries or GetFilteredEntries()

    local objects = {}
    for i, e in ipairs(entries) do
        local itemID, subType, equipLoc = 0, "", ""
        if KAUtil.IsRealItemLink(e.item) then
            local id, _, subName, eLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(e.item)
            itemID = id or 0
            subType = (subName and subName ~= "") and subName or SubTypeExport(classID, subClassID)
            equipLoc = (eLoc and _G[eLoc]) or (eLoc and INVTYPE_EN[eLoc]) or ""
        end
        local exportId = ExportId(e.id) or ((e.time or 0) .. "-" .. i)
        local instanceField = e.instanceLabel
        if not instanceField or instanceField == "" then
            if e.instance and e.instance ~= "" then
                instanceField = e.instance .. ((e.difficulty and e.difficulty ~= "") and ("-" .. e.difficulty) or "")
            else
                instanceField = LH.DifficultyExport(e)
            end
        end

        local fields = {
            JSONString("player", e.player or e.winner),
            JSONString("date", e.dateStr or date("%Y/%m/%d", e.time or 0)),
            JSONString("time", e.timeStr or date("%H:%M:%S", e.time or 0)),
            JSONString("id", exportId),
            JSONNumber("itemID", itemID),
            JSONString("itemString", (KAUtil.GetItemString(e.item) or "")),
            JSONString("response", LH.DisplayReason(e.reason)),
            JSONNumber("votes", e.votes or 0),
            JSONString("class", e.class or ""),
            JSONString("instance", instanceField),
            JSONString("boss", e.boss or ""),
            JSONString("gear1", e.gear1 or ""),
            JSONString("gear2", e.gear2 or ""),
            JSONString("responseID", e.responseID ~= nil and tostring(e.responseID) or "0"),
            JSONString("isAwardReason", tostring(e.isAwardReason or false)),
            JSONString("rollType", "normal"),
            JSONString("subType", subType),
            JSONString("equipLoc", equipLoc),
            JSONString("note", e.note or ""),
            JSONString("owner", e.owner or "Unknown"),
            JSONString("itemName", GetItemNameFromLink(e.item)),
            JSONString("servertime", exportId:match("^(%d+)") or tostring(e.time or 0)),
        }
        table.insert(objects, "{" .. table.concat(fields, ",") .. "}")
    end

    return "[" .. table.concat(objects, ",") .. "]"
end

-- Recomputes everything the dialog displays from the history, in one place, so the open path, the tab
-- switch and the post-marking update cannot drift apart.
local FitExportFooter

local function Anchor(widget, point, rel, relPoint, x, y)
    if not widget then return end
    widget:ClearAllPoints()
    widget:SetPoint(point, rel, relPoint, x or 0, y or 0)
end

-- Two pixels of air past the measured line, as the council badge has: at a
-- crooked scale the last glyph sits on a fraction and the client ellipsizes
-- a box that is exactly the string width. maxW still caps it.
local TEXT_AIR = 2

local function AiredWidth(w)
    return math.ceil(w) + TEXT_AIR
end

local function FitInto(fs, maxW, height)
    if not fs then return end
    local windows = KART.LCWindows
    if windows and windows.FitText then
        windows.FitText(fs, maxW, height)
        local full = windows.TextWidth and windows.TextWidth(fs) or 0
        if type(full) == "number" and full >= 1 and fs.SetWidth then
            local want = AiredWidth(full)
            if type(maxW) == "number" and want > maxW then want = maxW end
            if want > (fs:GetWidth() or 0) then fs:SetWidth(want) end
        end
        return
    end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    if fs.SetWidth then fs:SetWidth(maxW) end
end

-- The note already doubled pipes so a color code in free text cannot close
-- the line. Winner, reason, a non-link item, the filter buttons and the
-- filter menus take the same escape. A real item link stays raw, and so do
-- the reason color's own |cff and |r and the menu arrow's |T.
-- Capture stores the raw string; there is no LC_HIST_BATCH filter.
local function EscapePipes(text)
    return (text or ""):gsub("|", "||")
end

local function WithArrow(label, size)
    local windows = KART.LCWindows
    local arrow = windows and windows.DropArrow and windows.DropArrow(size or 14) or ""
    if type(arrow) ~= "string" or arrow == "" then return label or "" end
    return (label or "") .. " " .. arrow
end

-- KAUI sizes button captions by the menu font. The history table follows
-- the content font, so its controls take that font too (CaptionFont), and
-- every control box is derived from the content line here: btnH and
-- actionBarH drop LCWindows' menu-font values for the content line with
-- the council's floors. The copy keeps these keys out of LCWindows.last.
local function HistoryMetrics()
    local windows = KART.LCWindows
    local base = (windows and windows.Metrics and windows.Metrics()) or {}
    local m = {}
    for k, v in pairs(base) do m[k] = v end
    if type(m.lineH) ~= "number" then m.lineH = 14 end
    if type(m.headerH) ~= "number" then m.headerH = 34 end
    if type(m.btnH) ~= "number" then m.btnH = 24 end
    if type(m.editH) ~= "number" then m.editH = 22 end
    if type(m.rowH) ~= "number" then m.rowH = 26 end
    if type(m.tableHeadH) ~= "number" then m.tableHeadH = 24 end
    if type(m.actionBarH) ~= "number" then m.actionBarH = 40 end
    if type(m.badgeH) ~= "number" then m.badgeH = 20 end
    m.btnH = math.max(24, m.lineH + 10)
    m.actionBarH = math.max(40, m.btnH + 16)
    m.arrow = math.max(14, m.lineH)
    m.deleteW = math.max(20, m.lineH + 2)
    m.winW = 840
    m.winH = (m.headerH >= 40) and 600 or 560
    m.minW = (m.headerH >= 40) and 360 or 300
    local frame = LH.historyWindow
    if windows and windows.MinWidth and frame then
        local w = windows.MinWidth(frame, m)
        if type(w) == "number" and w > 1 then m.minW = w end
    end
    return m
end

-- ApplyStyle gives button captions the menu size. The style pass then
-- calls LH.Layout (OnStyleUpdate, LCWindows.Layout), and the layout puts the
-- content size on them before it measures, like the council badge does.
-- FontString:SetFont is FontString.lua:161.
local function CaptionFont(fs)
    local ui = KART.UI
    if not fs or not fs.SetFont or not ui then return end
    local font, size = ui.lastFont, ui.lastContentSize
    if type(font) ~= "string" or font == "" then return end
    if type(size) ~= "number" or size < 1 then return end
    fs:SetFont(font, size, "")
end

local function CaptionFonts(list)
    for i = 1, #list do
        local btn = list[i]
        if btn and btn.text then CaptionFont(btn.text) end
    end
end

-- GetStringWidth stops at the box once wrapping is off (FontString.lua:115).
-- A button that was narrowed would stay narrowed. TextWidth reads the full line.
local function LabelWidth(fs)
    local windows = KART.LCWindows
    if fs and windows and windows.TextWidth then
        local w = windows.TextWidth(fs)
        if type(w) == "number" and w > 0 then return w end
    end
    if fs and fs.GetUnboundedStringWidth then
        local w = fs:GetUnboundedStringWidth()
        if type(w) == "number" and w > 0 then return w end
    end
    return 40
end

local function ButtonWidth(btn, cap, m)
    if not btn then return 0 end
    btn:SetHeight(m.btnH)
    local width = LabelWidth(btn.text) + 16
    if width < 48 then width = 48 end
    if type(cap) == "number" and width > cap then width = cap end
    if width < 1 then width = 1 end
    btn:SetWidth(width)
    local inner = width - 8
    if inner < 1 then inner = 1 end
    FitInto(btn.text, inner, m.lineH)
    return width
end

local function PaintCard(frame, bg, border)
    local ui = KART.UI
    if not frame or not ui then return end
    if ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(frame, {
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
    end
    if frame.SetBackdropColor then frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4]) end
    if frame.SetBackdropBorderColor then
        frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4])
    end
    if ui.ApplyRoundedMask and KAUI and KAUI.CORNER_RADIUS_LG then
        ui:ApplyRoundedMask(frame, KAUI.CORNER_RADIUS_LG)
    end
end

local function AccentBorder(widget, on)
    if not widget or not widget.SetBackdropBorderColor then return end
    if on and KART.UI and KART.UI.AccentColor then
        local r, g, b = KART.UI:AccentColor()
        widget:SetBackdropBorderColor(r, g, b, 1)
        return
    end
    widget:SetBackdropBorderColor(0, 0, 0, 1)
end

-- RC's JSON is one long line. The edit box has to grow with the wrapped
-- text, or the scroll child stays shorter than the viewport and the wheel
-- has nothing to move.
local function ExportLineCount(text, cols)
    if cols < 1 then cols = 1 end
    if text == nil or text == "" then return 1 end
    local lines, i, n = 0, 1, #text
    while i <= n do
        local nl = string.find(text, "\n", i, true)
        local stop = n
        if nl then stop = nl - 1 end
        local span = stop - i + 1
        if span < 1 then span = 1 end
        lines = lines + math.ceil(span / cols)
        if not nl then break end
        i = nl + 1
        if i > n then
            lines = lines + 1
            break
        end
    end
    if lines < 1 then lines = 1 end
    return lines
end

-- The client EditBox has GetFont (Font.lua:78) and no GetStringHeight.
-- A hidden FontString with that font reports the wrapped block. Long JSON
-- tokens have no spaces, so the string has to break inside a word
-- (FontString.lua:192). The box keeps the taller of that measure and the
-- estimate: extra room is empty, a short box cuts the JSON.
local exportProbe

local function ExportProbe()
    if exportProbe then return exportProbe end
    if not UIParent or not UIParent.CreateFontString then return nil end
    local fs = UIParent:CreateFontString(nil, "OVERLAY")
    if not fs then return nil end
    if fs.Hide then fs:Hide() end
    exportProbe = fs
    return fs
end

local function ExportFont(edit)
    if not edit.GetFont then return nil, nil end
    local path, size = edit:GetFont()
    if type(path) ~= "string" or path == "" then path = nil end
    if type(size) ~= "number" or size <= 0 then size = nil end
    return path, size
end

local function MeasureExportBlock(text, boxW, path, size)
    local probe = ExportProbe()
    if not probe or not path or not size then return nil end
    if not probe.SetFont or not probe.SetText or not probe.GetStringHeight then return nil end
    probe:SetFont(path, size, "")
    if probe.SetWordWrap then probe:SetWordWrap(true) end
    if probe.SetNonSpaceWrap then probe:SetNonSpaceWrap(true) end
    if probe.SetWidth then probe:SetWidth(boxW) end
    probe:SetText(text)
    local h = probe:GetStringHeight()
    if type(h) ~= "number" or h <= 1 then return nil end
    return h
end

local function ExportBlockHeight(measured, size, lines)
    local line = 14
    if type(size) == "number" and size > 0 then line = size * 1.2 end
    local fallback = line * lines
    if type(measured) ~= "number" or measured <= 1 then return fallback end
    if measured > fallback then return measured end
    return fallback
end

local function FitExportScrollText(f)
    local edit = f and f.editBox
    local scroll = f and f.scrollFrame
    if not edit or not scroll or not scroll.UpdateScrollVisibility then return end
    local viewW = scroll.GetWidth and scroll:GetWidth() or 0
    if type(viewW) ~= "number" then viewW = 0 end
    local boxW = viewW - 8
    if boxW < 40 then
        boxW = edit.GetWidth and edit:GetWidth() or 40
        if type(boxW) ~= "number" or boxW < 40 then boxW = 40 end
    end
    local path, size = ExportFont(edit)
    local charW = 6
    if size then charW = size * 0.75 end
    if charW < 1 then charW = 1 end
    local cols = math.floor(boxW / charW)
    if cols < 1 then cols = 1 end
    local text = edit:GetText() or ""
    local lines = ExportLineCount(text, cols)
    local measured = MeasureExportBlock(text, boxW, path, size)
    local textH = ExportBlockHeight(measured, size, lines)
    if textH < 20 then textH = 20 end
    edit:SetSize(boxW, textH)
    scroll:UpdateScrollVisibility(textH + 8)
end

function LH.RefreshExportDialog()
    local f = LH.exportDialog
    if not f then return end

    local newOnes  = LH.UnexportedEntries()
    local filtered = LH.FilteredEntries()

    f.btnNew.text:SetText(string.format(KART.L.LH_EXPORT_TAB_NEW, #newOnes))
    f.btnAll.text:SetText(string.format(KART.L.LH_EXPORT_TAB_ALL, #filtered))

    if f.btnNew.PaintChip then
        f.btnNew:PaintChip(f.mode == "new")
        f.btnAll:PaintChip(f.mode ~= "new")
    else
        local r, g, b = KART.UI:AccentColor()
        local active = (f.mode == "new") and f.btnNew or f.btnAll
        local idle = (f.mode == "new") and f.btnAll or f.btnNew
        active:SetBackdropBorderColor(r, g, b, 1)
        idle:SetBackdropBorderColor(0, 0, 0, 1)
    end

    local shown = (f.mode == "new") and newOnes or filtered
    local json  = LH.BuildRCLootCouncilJSON(shown)
    f.editBox.text = json
    f.editBox:SetText(json)
    -- No bounds: Ctrl+C copies the whole JSON, including the part below the viewport.
    if f.editBox.HighlightText then f.editBox:HighlightText() end
    FitExportScrollText(f)

    -- The list the mark button will mark: the one that was actually rendered and counted here, kept
    -- on the frame rather than queried again when the button is pressed. LH.Refresh does not reach
    -- this dialog, so an award logged while it sits open is in neither the JSON on screen nor the
    -- count on the button -- and a fresh query at click time would mark it anyway, recording as
    -- exported something that was never in the text the player copied. What is marked and what was
    -- copied cannot be allowed to drift apart.
    f.markable = newOnes

    -- The count rides in the label so the button cannot be read as "mark everything".
    f.btnMark.text:SetText(string.format(KART.L.LH_EXPORT_MARK, #newOnes))
    f.btnMark:SetShown(f.mode == "new")
    -- Disabled rather than hidden at zero: a button that disappears raises the question of whether it
    -- was missed. Dimming the label too, because the backdrop does not grey itself out.
    if #newOnes > 0 then
        f.btnMark:Enable()
        f.btnMark.text:SetTextColor(1, 1, 1)
        AccentBorder(f.btnMark, f.mode == "new")
    else
        f.btnMark:Disable()
        f.btnMark.text:SetTextColor(0.42, 0.44, 0.48)
        AccentBorder(f.btnMark, false)
    end
    if FitExportFooter then FitExportFooter(f) end
end

function LH.SetExportMode(mode)
    if not LH.exportDialog then return end
    LH.exportDialog.mode = mode
    LH.RefreshExportDialog()
end

-- Hand-rolled dialog, not a StaticPopup: the export text sits in a read-only, pre-selected
-- edit box so the user can Ctrl+C it out. A StaticPopup does not keep that selection. WoW
-- addons have no filesystem access to write a file directly.
local function BuildExportDialog()
    local ui = KART.UI
    local f = CreateFrame("Frame", "KART_LHExportDialog", UIParent, "BackdropTemplate")
    f:SetSize(540, 360)
    f:Hide()
    if ui.RegisterStrataFrame then ui:RegisterStrataFrame(f, true) end
    if ui.ApplyPopupArtwork then ui:ApplyPopupArtwork(f) end
    if ui.AddShowFade then ui:AddShowFade(f) end
    PaintCard(f, { 0.06, 0.06, 0.07, 0.94 }, { 0.18, 0.18, 0.22, 1 })
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
        if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
    end)
    f:SetScript("OnDragStop", function(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        self:StopMovingOrSizing()
    end)
    KART.RegisterEscapeFrame(f)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetJustifyH("LEFT")
    f.title:SetText(KART.L.LH_EXPORT_TITLE)
    ui:RegisterLabel(f.title, "LH_EXPORT_TITLE")

    local closeBtn = ui:CreateHeaderIconButton(f, "×", function() f:Hide() end)
    closeBtn._lcKind = "button"
    if closeBtn.text then closeBtn.text._lcKind = "text" end
    f.close = closeBtn
    f.closeBtn = closeBtn
    ui:CreateHeaderLine(f, -34)

    f.btnNew = ui:CreateToggleChip(f, "")
    f.btnNew._lcKind = "button"
    if f.btnNew.text then f.btnNew.text._lcKind = "text" end
    f.btnNew:SetScript("OnClick", function() LH.SetExportMode("new") end)
    f.btnNew.Refresh = function(self) self:PaintChip(f.mode == "new") end

    f.btnAll = ui:CreateToggleChip(f, "")
    f.btnAll._lcKind = "button"
    if f.btnAll.text then f.btnAll.text._lcKind = "text" end
    f.btnAll:SetScript("OnClick", function() LH.SetExportMode("all") end)
    f.btnAll.Refresh = function(self) self:PaintChip(f.mode ~= "new") end

    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.hint:SetJustifyH("LEFT")
    f.hint:SetText(KART.L.LH_EXPORT_HINT)
    f.hint:SetTextColor(0.62, 0.64, 0.68)
    f.hint:SetWordWrap(true)
    f.hint:SetMaxLines(2)
    ui:RegisterLabel(f.hint, "LH_EXPORT_HINT")

    local scrollBG = CreateFrame("Frame", nil, f, "BackdropTemplate")
    PaintCard(scrollBG, { 0.05, 0.05, 0.06, 0.95 }, { 0.18, 0.18, 0.22, 1 })
    f.scrollBG = scrollBG

    local scroll = ui:CreateScrollArea(scrollBG, nil, { trackWidth = 14, thumbWidth = 6, thumbHeight = 28, alpha = 0.6 })
    scroll._lcKind = "scroll"
    f.scrollFrame = scroll
    f.scrollChild = scroll.child or scroll:GetScrollChild()

    f.editBox = CreateFrame("EditBox", "KART_LHExportEditBox", f.scrollChild)
    f.editBox:SetMultiLine(true)
    f.editBox:SetAutoFocus(false)
    f.editBox:SetFontObject("GameFontHighlightSmall")
    ui:RegisterEditBox(f.editBox)
    f.editBox:SetScript("OnEscapePressed", function() f:Hide() end)
    f.editBox:SetScript("OnTextChanged", function(self)
        if self.text and self:GetText() ~= self.text then
            self:SetText(self.text)
            self:HighlightText()
        end
    end)
    f.editBox:SetScript("OnEditFocusGained", function()
        local r, g, b = ui:AccentColor()
        scrollBG:SetBackdropBorderColor(r, g, b, 1)
    end)
    f.editBox:SetScript("OnEditFocusLost", function()
        scrollBG:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
    end)

    f.actionDiv = f:CreateTexture(nil, "ARTWORK")
    f.actionDiv:SetColorTexture(0.20, 0.20, 0.24, 1)
    ui:PinPixelLine(f.actionDiv)

    f.btnMark = ui:CreateModernButton(f, "")
    f.btnMark._lcKind = "button"
    if f.btnMark.text then f.btnMark.text._lcKind = "text" end
    f.btnMark:SetScript("OnClick", function()
        local markable = f.markable and StillInHistory(f.markable)
        if markable and #markable > 0 then LH.MarkExported(markable) end
        LH.RefreshExportDialog()
    end)

    f.btnClose = ui:CreateModernButton(f, CLOSE) ---@diagnostic disable-line: undefined-global
    f.btnClose._lcKind = "button"
    if f.btnClose.text then f.btnClose.text._lcKind = "text" end
    f.btnClose:SetScript("OnClick", function() f:Hide() end)

    f.mode = "new"
    LH.exportDialog = f
    if KART.UpdateStyles then KART.UpdateStyles() end
    return f
end

function LH.ShowExportDialog()
    if not LH.exportDialog then BuildExportDialog() end
    local f = LH.exportDialog
    f.mode = "new"
    LH.RefreshExportDialog()
    if LH.Layout then LH.Layout() end
    f:Show()
    f.editBox:SetFocus()
    f.editBox:HighlightText()
end


-- Returns the distinct winners as { id, label } entries. `id` is the stable identity (winnerKey
-- GUID when present, else the stored display name for legacy entries) and is what the filter stores;
-- `label` is the current resolved display — NSRT nickname / short name via Identity.ResolveDisplayName
-- — so the same person's entries logged under different display names collapse to one filter option.
-- One entry per PERSON, not per identity. Each carries every id that person is known by in this log:
-- their winnerKey for entries written since the GUID migration (2.6.0) and their display name for
-- everything older. Grouping by the displayed label is what makes the two halves one line in the
-- filter — and grouping by id, as this used to, put the same name in the list twice with half a
-- history behind each.
--
-- `id` is kept as a stable scalar because LH.Refresh builds its page-reset signature out of it; the
-- set beside it is what the filter actually matches on.
-- One entry per person for the history window's player filter.
--
-- Grouped by the DISPLAYED NAME, and that choice has a cost worth stating (B109). Two different
-- people who were ever logged under the same name -- somebody leaves and a later raider brings a
-- character of that name -- collapse into one filter entry showing both their histories.
--
-- Kept that way on purpose: the filter is a list of names a person picks from, so the name is the
-- only axis they can reason about, and grouping by key instead is precisely what B98 was. That bug
-- put ONE raider in the list twice, split their record down the middle, and gave no sign the other
-- half existed -- a wrong answer to the question actually being asked ("what has this person had?").
-- The namesake case answers that question too widely rather than too narrowly, is visible in the
-- rows themselves (they carry dates and items), and needs a name to be reused inside the 500 entries
-- the history keeps at all.
local function JoinGroups(group, other, list, byLabel, byChar)
    if not other or group == other then return end
    for name in pairs(other.ids) do group.ids[name] = true end
    for _, map in ipairs({ byLabel, byChar }) do
        for name, at in pairs(map) do if at == other then map[name] = group end end
    end
    for i = #list, 1, -1 do if list[i] == other then table.remove(list, i) end end
end

function LH.GetUniquePlayers()
    -- byChar joins the nickname of a council row with the character name of an RC row.
    local byLabel, byChar, list = {}, {}, {}
    for _, e in ipairs(HistoryRows()) do
        local key = (e.winnerKey and e.winnerKey ~= "" and e.winnerKey) or nil
        local id = key or e.winner
        if id and id ~= "" then
            local label = e.winner
            if key then
                -- ResolveDisplayName answers with the KEY itself when it cannot place somebody --
                -- which is every raider who has since left the guild, since they are neither in the
                -- group nor in the name cache. Taking that as a label put raw GUIDs in the filter
                -- list ("Player-1096-0A1B2C3D") while the name they were logged under sat unused in
                -- the entry. Only a real answer wins over it.
                local resolved = KASC.Identity.ResolveDisplayName(key)
                if resolved and resolved ~= key and resolved ~= "?" then label = resolved end
            end
            label = label or e.winner or id
            local char = (e.player or e.winner or id):match("^[^%-]+")
            local group, other = byLabel[label] or byChar[char], byChar[char]
            -- The nickname names a second character of one person: both groups are the same one.
            JoinGroups(group, other, list, byLabel, byChar)
            if not group then
                group = { id = id, label = label, ids = {} }
                table.insert(list, group)
            end
            if e.player then group.label = label end
            byLabel[label] = group
            if char and not key then byChar[char] = group end
            group.ids[id] = true
            -- A keyed entry also answers to the name it was logged under, so a later legacy row for
            -- the same person still lands in this group rather than opening a second one.
            if key and e.winner and e.winner ~= "" then group.ids[e.winner] = true end
        end
    end
    table.sort(list, function(a, b) return (a.label or "") < (b.label or "") end)
    return list
end

function LH.GetUniqueReasons()
    local seen, list = {}, {}
    for _, e in ipairs(HistoryRows()) do
        local r = LH.DisplayReason(e.reason)
        if not seen[r] then
            seen[r] = true
            table.insert(list, r)
        end
    end
    table.sort(list)
    return list
end

-- On the RC path a raider who was away is cleared by the next sync. The
-- council path has no such sync, so its text promises only who is here.
function LH.ClearQuestion()
    local L = KART.L
    return (CouncilOn() and L.LH_CLEAR_CONFIRM_KART or L.LH_CLEAR_CONFIRM_TEXT)
        .. "\n\n" .. L.LH_CLEAR_RELOAD_FIRST
end

if KART.UI then
    KART.UI:RegisterStaticPopup("KART_LH_CLEAR_CONFIRM", {
        text = "Really clear loot history?", -- overwritten with LH.ClearQuestion() before show
        button1 = YES,
        button2 = NO,
        OnAccept = function()
            if not LH.Clear() then
                print("|cffff0000KART:|r " .. KART.L.LH_CLEAR_NEEDS_OWNER)
            end
        end,
    })
    KART.UI:RegisterStaticPopup("KART_LH_DELETE_CONFIRM", {
        text = "Delete this loot history entry?",
        button1 = YES,
        button2 = NO,
        OnAccept = function(_, data)
            LH.DeleteEntry(data)
        end,
    })
end

-- =====================================================================
--  Window
-- =====================================================================

local ROW_W = 800
local SCROLL_X = 8
local COL_DATE, COL_PLAYER = 0, 84
local COL_ICON, COL_ITEM = 200, 226
local COL_DIFF, COL_REASON, COL_NOTE = 446, 530, 638
local COL_DELETE = 777

local function WriteScaleBox(slider, pct)
    if not slider or slider.isDragging then return end
    local box = slider.valueText
    if box and box.SetText then box:SetText(tostring(math.floor(pct))) end
end

local function ApplyHistoryScale(f)
    local pct = (KART_Settings and KART_Settings.lcHistoryScale) or 100
    if type(pct) ~= "number" then pct = 100 end
    -- Only a real change re-pins. PixelUtil sized the 1px lines at the old
    -- scale. Every layout passes here (council Show, catch-up, search), and
    -- RefreshPixelBorders touches every pixel backdrop, secure buttons too.
    local want = pct / 100
    local now = f.GetScale and f:GetScale()
    if type(now) ~= "number" or math.abs(now - want) > 1e-6 then
        f:SetScale(want)
        if KART.UI and KART.UI.RefreshPixelBorders then KART.UI:RefreshPixelBorders() end
    end
    -- The slider writes the store from its thumb. A thumb left at the old
    -- percent would put that percent back the next time it moves. The harness
    -- answers GetValue with the frame, so only a real number is safe to read.
    -- The value box is not that thumb. SetValue does not fire OnValueChanged
    -- when the thumb is already there, so the box has to be written here,
    -- including on that early return. A drag owns the box until mouse-up.
    local slider = f.scaleSlider
    if not slider or slider.isDragging then return end
    WriteScaleBox(slider, pct)
    if not slider.GetValue or not slider.SetValue then return end
    local cur = slider:GetValue()
    if type(cur) ~= "number" then return end
    if math.floor(cur) == math.floor(pct) then return end
    slider:SetValue(pct)
end

local function ShowHistoryBody(f, on)
    local list = { f.filterCard, f.tableCard, f.footer, f.headerLine }
    for i = 1, #list do
        if list[i] then list[i]:SetShown(on) end
    end
end

local function FilterBusy()
    local filters = LH.filters
    if filters.player ~= nil then return true end
    if filters.reason ~= nil then return true end
    if filters.search and filters.search ~= "" then return true end
    return filters.hideBonus and true or false
end

local function FilterLabels(f, m)
    local player = f._playerLabel or KART.L.LH_FILTER_ALL_PLAYERS
    local reason = f._reasonLabel or KART.L.LH_FILTER_ALL_REASONS
    local bonus = LH.filters.hideBonus and KART.L.LH_BONUS_SHOW or KART.L.LH_BONUS_HIDE
    local arrow = m and m.arrow
    f.btnPlayer.text:SetText(WithArrow(EscapePipes(player), arrow))
    f.btnReason.text:SetText(WithArrow(EscapePipes(reason), arrow))
    f.btnBonus.text:SetText(bonus)
    f.btnReset.text:SetText(KART.L.LH_BTN_RESET_FILTERS)
end

local function SyncPlaceholder(edit)
    local hold = edit._lcPlaceholder
    if not hold then return end
    local empty = (edit:GetText() or "") == ""
    hold:SetShown((not edit._lcHold) and empty)
end

local function PaintFilters(f)
    if not f.btnPlayer then return end
    local m = HistoryMetrics()
    FilterLabels(f, m)
    local function fit(btn)
        local inner = (btn:GetWidth() or 48) - 8
        if inner < 1 then inner = 1 end
        FitInto(btn.text, inner, m.lineH)
    end
    fit(f.btnPlayer)
    fit(f.btnReason)
    fit(f.btnBonus)
    fit(f.btnReset)
    AccentBorder(f.btnPlayer, LH.filters.player ~= nil)
    AccentBorder(f.btnReason, LH.filters.reason ~= nil)
    if f.btnBonus.PaintChip then f.btnBonus:PaintChip(LH.filters.hideBonus and true or false) end
    if FilterBusy() then
        f.btnReset:Enable()
        f.btnReset.text:SetTextColor(1, 1, 1)
    else
        f.btnReset:Disable()
        f.btnReset.text:SetTextColor(0.42, 0.44, 0.48)
    end
    if f.searchBox then SyncPlaceholder(f.searchBox) end
    if f.btnExport and LH.UnexportedEntries then
        AccentBorder(f.btnExport, #LH.UnexportedEntries() > 0)
    end
end

-- At the default font the columns stay on the 840px plan. Above 13 they
-- take the widest header or cell. Date and difficulty are never the ones
-- that shrink. Player, then item, then reason, then the note give up width
-- down to a floor, and the window stops at the screen.
local ICON_W, DELETE_W = 20, 20
local COL_GAP = 4
local COL_PAD = 8
local COL_FLOOR = 48
local ROW_CHROME = 40

-- The delete column grows with the content line (HistoryMetrics deleteW).
local function RowExtra(widths)
    return ICON_W + (widths.delete or DELETE_W) + COL_GAP * 8
end

local function HistoryFontLarge()
    local ui = KART.UI
    local size = ui and ui.lastContentSize
    return type(size) == "number" and size > 13
end

-- GetScreenWidth is UIParent.lua, in UIParent points. GetLeft is in this
-- frame's own points, the same space as GetWidth and the SetPoint offsets
-- (ScriptRegion:GetRect). Dividing the screen into that space and then
-- subtracting the left edge is the room to the right. Subtracting first
-- treats the left edge as screen points and lets a scaled window past it.
local function ScreenPx()
    if type(GetScreenWidth) == "function" then
        local w = GetScreenWidth()
        if type(w) == "number" and w > 1 then return w end
    end
    local parent = UIParent
    if parent and parent.GetWidth then
        local w = parent:GetWidth()
        if type(w) == "number" and w > 1 then return w end
    end
    return 1365
end

local function FrameBudget(f)
    local scale = 1
    if f and f.GetScale then
        local got = f:GetScale()
        if type(got) == "number" and got > 0 then scale = got end
    end
    local left = 0
    if f and f.GetLeft then
        local got = f:GetLeft()
        if type(got) == "number" and got > 0 then left = got end
    end
    local room = ScreenPx() / scale - left
    if room < 200 then room = 200 end
    return room
end

local function FixedPlan()
    return {
        winW = 840,
        rowW = ROW_W,
        date = { x = COL_DATE, w = 80 },
        player = { x = COL_PLAYER, w = 112 },
        icon = { x = COL_ICON, w = ICON_W },
        item = { x = COL_ITEM, w = 216 },
        diff = { x = COL_DIFF, w = 80 },
        reason = { x = COL_REASON, w = 104 },
        note = { x = COL_NOTE, w = 132 },
        delete = { x = COL_DELETE, w = DELETE_W },
    }
end

local function ColsOf(f)
    if f and f._lcCols then return f._lcCols end
    return FixedPlan()
end

local function MeasureProbe(parent)
    local probe = parent._lcMeasure
    if probe then return probe end
    probe = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    probe:Hide()
    if probe.SetWordWrap then probe:SetWordWrap(false) end
    local ui = KART.UI
    if ui and ui.RegisterLabel then ui:RegisterLabel(probe) end
    parent._lcMeasure = probe
    return probe
end

local function Measured(parent, text)
    local probe = MeasureProbe(parent)
    -- A search lays the window out again, over the whole history. A text is measured once per font.
    local path, size = probe:GetFont()
    local known = parent._lcWidths
    if not known or known.path ~= path or known.size ~= size then
        known = { path = path, size = size, of = {} }
        parent._lcWidths = known
    end
    text = text or ""
    if known.of[text] then return known.of[text] end
    probe:SetText(text)
    local windows = KART.LCWindows
    local w = windows and windows.TextWidth and windows.TextWidth(probe) or LabelWidth(probe)
    if w > 0 then known.of[text] = w end
    return w
end

local function Wider(parent, text, soFar)
    local w = Measured(parent, text)
    if w > soFar then return w end
    return soFar
end

local function HeaderText(head, key)
    local label = head and head["h" .. key]
    if label and label.GetText then return label:GetText() or "" end
    return ""
end

-- The plan measures what the cell paints, escapes included (PaintItemCell,
-- PaintReasonCell, PaintHistoryRow).
local function CellItem(e)
    local item = e and e.item or ""
    if item == "" then return "???" end
    if KAUtil.IsRealItemLink(item) then return item end
    return EscapePipes(item)
end

local function ShownDiff(e)
    local name = LH.DifficultyDisplay(e)
    if type(name) ~= "string" or name == "" then return "—" end
    return name
end

local function ColumnNaturals(f, rows, m)
    local head = f.tableHead
    local cols = {
        delete = m and m.deleteW or DELETE_W,
        date = Measured(f, HeaderText(head, "date")),
        player = Measured(f, HeaderText(head, "player")),
        item = Measured(f, HeaderText(head, "item")),
        diff = Measured(f, HeaderText(head, "diff")),
        reason = Measured(f, HeaderText(head, "reason")),
        note = Measured(f, HeaderText(head, "note")),
    }
    if cols.item > ICON_W + COL_GAP then
        cols.item = cols.item - ICON_W - COL_GAP
    else
        cols.item = 0
    end
    for i = 1, #rows do
        local e = rows[i]
        cols.date = Wider(f, date("%d.%m %H:%M", e.time or 0), cols.date)
        cols.player = Wider(f, EscapePipes(e.winner), cols.player)
        cols.item = Wider(f, CellItem(e), cols.item)
        cols.diff = Wider(f, ShownDiff(e), cols.diff)
        cols.reason = Wider(f, EscapePipes(LH.DisplayReason(e.reason)), cols.reason)
        cols.note = Wider(f, EscapePipes(e.note), cols.note)
    end
    cols.date = cols.date + COL_PAD
    cols.player = cols.player + COL_PAD
    cols.item = cols.item + COL_PAD
    cols.diff = cols.diff + COL_PAD
    cols.reason = cols.reason + COL_PAD
    cols.note = cols.note + COL_PAD
    return cols
end

local function ColumnWindow(cols)
    return cols.date + cols.player + cols.item + cols.diff + cols.reason + cols.note
        + RowExtra(cols) + ROW_CHROME
end

local SHRINK_ORDER = { "player", "item", "reason", "note" }

local function CutColumn(cols, key, budget, floor)
    local over = ColumnWindow(cols) - budget
    if over <= 0 then return end
    local room = cols[key] - floor
    if room <= 0 then return end
    if room > over then room = over end
    cols[key] = cols[key] - room
end

-- Player, then item, then reason, then the note. Date and difficulty stay.
-- The floor is the first stop. What is still past the screen goes down to 1.
local function ShrinkColumns(cols, budget)
    for i = 1, #SHRINK_ORDER do
        CutColumn(cols, SHRINK_ORDER[i], budget, COL_FLOOR)
    end
    if ColumnWindow(cols) <= budget then return end
    for i = 1, #SHRINK_ORDER do
        CutColumn(cols, SHRINK_ORDER[i], budget, 1)
    end
end

local function PackedWidth(widths)
    return widths.date + widths.player + widths.item + widths.diff
        + widths.reason + widths.note + RowExtra(widths)
end

local function LayoutColumns(widths, rowW)
    local packed = PackedWidth(widths)
    local note = widths.note
    if rowW > packed then note = note + (rowW - packed) end
    local plan = { rowW = rowW, winW = rowW + ROW_CHROME }
    local x = 0
    local function put(key, w)
        plan[key] = { x = x, w = w }
        x = x + w + COL_GAP
    end
    put("date", widths.date)
    put("player", widths.player)
    put("icon", ICON_W)
    put("item", widths.item)
    put("diff", widths.diff)
    put("reason", widths.reason)
    put("note", note)
    put("delete", widths.delete or DELETE_W)
    return plan
end

local function ButtonNeed(btn)
    local need = LabelWidth(btn and btn.text) + 16
    if need < 48 then need = 48 end
    return need
end

local function FilterWindowNeed(f, m)
    if not f.btnPlayer then return 840 end
    FilterLabels(f, m)
    local inner = 196 + ButtonNeed(f.btnPlayer) + ButtonNeed(f.btnReason)
        + ButtonNeed(f.btnBonus) + ButtonNeed(f.btnReset) + 6 * 4
    return inner + 16 + 24 + 8
end

-- The footer's own widths at the current font: the scale caption, the value
-- box, both pager buttons, a two-digit page label, export and clear.
local SLIDER_MIN, SLIDER_W, IND_MIN, PAGER_W = 72, 140, 96, 28
local FOOT_GAP = 8

local function FooterNaturals(f, m)
    local slider = f.scaleSlider
    local value = Measured(f, "150") + 12
    if value < 44 then value = 44 end
    local ind = AiredWidth(Measured(f, string.format(KART.L.LH_PAGE_INDICATOR, 88, 88)))
    if ind < IND_MIN then ind = IND_MIN end
    return {
        label = AiredWidth(LabelWidth(slider and slider.title)),
        value = value,
        pager = PAGER_W,
        ind = ind,
        export = ButtonNeed(f.btnExport),
        clear = ButtonNeed(f.btnClear),
    }
end

local function FooterRowNeed(nat, labelW, sliderW, indW, exportW, clearW)
    local left = labelW + 6 + sliderW + FOOT_GAP + nat.value
    local paging = nat.pager + 6 + indW + 6 + nat.pager
    return left + FOOT_GAP + paging + FOOT_GAP + exportW + FOOT_GAP + clearW
end

local function FooterWindowNeed(f, m)
    if not f.footer or not f.scaleSlider or not f.btnExport then return 840 end
    local nat = FooterNaturals(f, m)
    return FooterRowNeed(nat, nat.label, SLIDER_MIN, nat.ind, nat.export, nat.clear) + 24
end

local function HistoryPlan(f, m)
    if not HistoryFontLarge() then return FixedPlan() end
    -- Every row, not the ones the filter found: the columns stay put while somebody types.
    local widths = ColumnNaturals(f, HistoryRows(), m)
    local budget = FrameBudget(f)
    ShrinkColumns(widths, budget)
    local winW = ColumnWindow(widths)
    if winW < 840 and budget >= 840 then winW = 840 end
    if winW > budget then winW = budget end
    local filterW = FilterWindowNeed(f, m)
    if filterW > winW and filterW <= budget then winW = filterW end
    local footW = FooterWindowNeed(f, m)
    if footW > winW and footW <= budget then winW = footW end
    local rowW = winW - ROW_CHROME
    if PackedWidth(widths) > rowW then ShrinkColumns(widths, winW) end
    local packed = PackedWidth(widths)
    if packed + ROW_CHROME <= budget and packed > rowW then
        rowW = packed
        winW = packed + ROW_CHROME
    end
    local plan = LayoutColumns(widths, rowW)
    plan.winW = winW
    return plan
end

local function FitLabelButton(btn, m)
    btn:SetSize(48, m.btnH)
    local ui = KART.UI
    if ui and ui.FitButtonToLabel then ui:FitButtonToLabel(btn, 16) end
    local inner = (btn:GetWidth() or 48) - 8
    if inner < 1 then inner = 1 end
    FitInto(btn.text, inner, m.lineH)
    return btn:GetWidth()
end

local function FilterWidthsSmall(f, m, cardW)
    local inner = cardW - 16
    local gap = 6
    local searchW = 196
    ButtonWidth(f.btnBonus, 180, m)
    ButtonWidth(f.btnReset, 140, m)
    local bonusW = f.btnBonus:GetWidth()
    local resetW = f.btnReset:GetWidth()
    local remain = inner - searchW - bonusW - resetW - gap * 4
    if remain < 96 and searchW > 120 then
        local cut = 96 - remain
        if searchW - cut < 120 then cut = searchW - 120 end
        searchW = searchW - cut
        remain = inner - searchW - bonusW - resetW - gap * 4
    end
    local each = math.floor(remain / 2)
    if each > 144 then each = 144 end
    if each < 48 then each = 48 end
    return searchW, each, each, bonusW, resetW
end

local function FilterWidthsLarge(f, m, cardW)
    local playerW = FitLabelButton(f.btnPlayer, m)
    local reasonW = FitLabelButton(f.btnReason, m)
    local bonusW = FitLabelButton(f.btnBonus, m)
    local resetW = FitLabelButton(f.btnReset, m)
    local searchW = 196
    local used = playerW + reasonW + bonusW + resetW + 6 * 4
    local room = cardW - 16 - used
    if searchW > room then searchW = room end
    if searchW < 48 then searchW = 48 end
    return searchW, playerW, reasonW, bonusW, resetW
end

local function PlaceFilterAnchors(f, m, card, cardH, searchW, playerW, reasonW, bonusW, resetW)
    f.searchBox:SetSize(searchW, m.editH)
    f.btnPlayer:SetSize(playerW, m.btnH)
    f.btnReason:SetSize(reasonW, m.btnH)
    f.btnBonus:SetSize(bonusW, m.btnH)
    f.btnReset:SetSize(resetW, m.btnH)
    FitInto(f.btnPlayer.text, math.max(playerW - 8, 1), m.lineH)
    FitInto(f.btnReason.text, math.max(reasonW - 8, 1), m.lineH)
    local yBtn = -math.floor((cardH - m.btnH) / 2)
    local yEdit = -math.floor((cardH - m.editH) / 2)
    local gap = 6
    local x = 8
    Anchor(f.searchBox, "TOPLEFT", card, "TOPLEFT", x, yEdit)
    x = x + searchW + gap
    Anchor(f.btnPlayer, "TOPLEFT", card, "TOPLEFT", x, yBtn)
    x = x + playerW + gap
    Anchor(f.btnReason, "TOPLEFT", card, "TOPLEFT", x, yBtn)
    x = x + reasonW + gap
    Anchor(f.btnBonus, "TOPLEFT", card, "TOPLEFT", x, yBtn)
    x = x + bonusW + gap
    Anchor(f.btnReset, "TOPLEFT", card, "TOPLEFT", x, yBtn)
    local hold = f.searchBox._lcPlaceholder
    if hold then
        Anchor(hold, "LEFT", f.searchBox, "LEFT", 10, 0)
        FitInto(hold, math.max(searchW - 20, 8), m.lineH)
        hold:SetTextColor(0.55, 0.58, 0.62)
    end
end

local function PlaceFilter(f, m)
    local card = f.filterCard
    local cardH = math.max(m.btnH, m.editH) + 16
    local cardW = m.winW - 24
    Anchor(card, "TOPLEFT", f, "TOPLEFT", 12, -(m.headerH + 8))
    card:SetSize(cardW, cardH)
    FilterLabels(f, m)
    local searchW, playerW, reasonW, bonusW, resetW
    if HistoryFontLarge() then
        searchW, playerW, reasonW, bonusW, resetW = FilterWidthsLarge(f, m, cardW)
    else
        searchW, playerW, reasonW, bonusW, resetW = FilterWidthsSmall(f, m, cardW)
    end
    PlaceFilterAnchors(f, m, card, cardH, searchW, playerW, reasonW, bonusW, resetW)
end

local function HeaderLabel(parent, key, x, width, m)
    local label = parent["h" .. key]
    Anchor(label, "LEFT", parent, "LEFT", x, 0)
    FitInto(label, width, m.lineH)
    label:SetTextColor(0.62, 0.64, 0.68)
end

local function PlaceTable(f, m)
    local cols = ColsOf(f)
    local rowW = cols.rowW or ROW_W
    local top = m.headerH + 8 + (math.max(m.btnH, m.editH) + 16) + 8
    local tableH = m.winH - top - m.actionBarH - 8
    if tableH < m.tableHeadH + m.rowH then tableH = m.tableHeadH + m.rowH end
    local card = f.tableCard
    Anchor(card, "TOPLEFT", f, "TOPLEFT", 12, -top)
    card:SetSize(m.winW - 24, tableH)
    local head = f.tableHead
    Anchor(head, "TOPLEFT", card, "TOPLEFT", 0, 0)
    head:SetSize(m.winW - 24, m.tableHeadH)
    local ox = SCROLL_X
    HeaderLabel(head, "date", ox + cols.date.x + 2, cols.date.w, m)
    HeaderLabel(head, "player", ox + cols.player.x + 2, cols.player.w, m)
    local itemHead = (cols.item.x + cols.item.w) - cols.icon.x
    HeaderLabel(head, "item", ox + cols.icon.x + 2, itemHead, m)
    HeaderLabel(head, "diff", ox + cols.diff.x + 2, cols.diff.w, m)
    HeaderLabel(head, "reason", ox + cols.reason.x + 2, cols.reason.w, m)
    HeaderLabel(head, "note", ox + cols.note.x + 2, cols.note.w, m)
    local scrollH = tableH - m.tableHeadH - 8
    if scrollH < m.rowH then scrollH = m.rowH end
    local scroll = f.scrollFrame
    Anchor(scroll, "TOPLEFT", card, "TOPLEFT", SCROLL_X, -m.tableHeadH)
    scroll:SetSize(rowW, scrollH)
    local child = f.scrollChild
    if child then
        child:ClearAllPoints()
        child:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
        child:SetSize(rowW, scrollH)
    end
    f._lcRowH = m.rowH
    f._lcLineH = m.lineH
    f.pageSize = math.max(1, math.floor(scrollH / m.rowH))
    if f.emptyLabel then
        Anchor(f.emptyLabel, "TOP", child, "TOP", 0, -12)
        FitInto(f.emptyLabel, math.max(rowW - 24, 1), m.lineH)
    end
end

-- Starts from the natural widths. What does not fit takes the scale track
-- first, then the page label's reserve, then export and clear, down to a floor.
local function FooterCaps(nat, inner)
    local labelCap, sliderW, indCap = nat.label, SLIDER_W, nat.ind
    local exportCap, clearCap = nat.export, nat.clear
    local guard = 0
    while FooterRowNeed(nat, labelCap, sliderW, indCap, exportCap, clearCap) > inner and guard < 60 do
        guard = guard + 1
        if sliderW > SLIDER_MIN then sliderW = math.max(SLIDER_MIN, sliderW - 17)
        elseif indCap > 64 then indCap = math.max(64, indCap - 16)
        elseif exportCap > 96 then exportCap = math.max(96, exportCap - 12)
        elseif clearCap > 96 then clearCap = math.max(96, clearCap - 12)
        else break end
    end
    return labelCap, sliderW, indCap, exportCap, clearCap
end

local function PlacePaging(f, m, leftLimit, rightLimit, indCap)
    local prev, nxt, ind = f.prevPageBtn, f.nextPageBtn, f.pageIndicator
    local pagerW = PAGER_W
    prev:SetSize(pagerW, m.btnH)
    nxt:SetSize(pagerW, m.btnH)
    FitInto(prev.text, pagerW - 8, m.lineH)
    FitInto(nxt.text, pagerW - 8, m.lineH)
    FitInto(ind, indCap, m.lineH)
    local group = prev:GetWidth() + 6 + (ind:GetWidth() or indCap) + 6 + nxt:GetWidth()
    local footerW = f.footer:GetWidth() or 0
    local x = math.floor((footerW - group) / 2)
    if x < leftLimit then x = leftLimit end
    if x + group > rightLimit then x = rightLimit - group end
    -- A group wider than the gap used to fall through to x = 0 and cover the scale.
    if x < leftLimit then x = leftLimit end
    Anchor(prev, "BOTTOMLEFT", f.footer, "BOTTOMLEFT", x, 8)
    Anchor(ind, "LEFT", prev, "RIGHT", 6, 0)
    Anchor(nxt, "LEFT", ind, "RIGHT", 6, 0)
end

local function PlaceFooter(f, m)
    local footer = f.footer
    Anchor(footer, "BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    footer:SetSize(m.winW, m.actionBarH)
    local div = f.actionDiv
    if div then
        Anchor(div, "TOPLEFT", footer, "TOPLEFT", 12, 0)
        div:SetWidth(m.winW - 24)
        if KART.UI and KART.UI.PinPixelLine then KART.UI:PinPixelLine(div) end
    end
    local inner = m.winW - 24
    local nat = FooterNaturals(f, m)
    local labelCap, sliderW, indCap, exportCap, clearCap = FooterCaps(nat, inner)
    local slider = f.scaleSlider
    FitInto(slider.title, labelCap, m.lineH)
    local labelW = slider.title:GetWidth() or labelCap
    if labelW < 1 then labelW = 1 end
    local trackY = 8 + m.btnH / 2 - 2
    local sliderX = 12 + labelW + 6
    slider:SetWidth(sliderW)
    Anchor(slider, "BOTTOMLEFT", footer, "BOTTOMLEFT", sliderX, trackY)
    Anchor(slider.title, "RIGHT", slider, "LEFT", -6, 0)
    if slider.valueText then slider.valueText:SetSize(nat.value, m.editH) end
    ButtonWidth(f.btnClear, clearCap, m)
    ButtonWidth(f.btnExport, exportCap, m)
    local clearW = f.btnClear:GetWidth()
    local exportW = f.btnExport:GetWidth()
    Anchor(f.btnClear, "BOTTOMRIGHT", footer, "BOTTOMRIGHT", -12, 8)
    Anchor(f.btnExport, "BOTTOMRIGHT", footer, "BOTTOMRIGHT", -(12 + clearW + 8), 8)
    local leftLimit = sliderX + sliderW + FOOT_GAP + nat.value + FOOT_GAP
    local rightLimit = m.winW - 12 - clearW - 8 - exportW - 8
    f._lcPageLeft = leftLimit
    f._lcPageRight = rightLimit
    f._lcPageBase = {
        left = leftLimit, right = rightLimit,
        slider = sliderW, clear = clearW, export = exportW,
        title = labelW, sliderX = sliderX, trackY = trackY,
    }
    f._lcPageCap = indCap
    f._lcPageMetrics = m
    PlacePaging(f, m, leftLimit, rightLimit, indCap)
end

-- TextWidth is the full line. An empty label is 1, not the 40px stand-in
-- LabelWidth uses when nothing was measured. GetStringWidth would stop at
-- the box and keep a shortened page label short.
local function IndicatorWidth(ind)
    local w = 1
    if not ind then return w end
    local windows = KART.LCWindows
    local got = windows and windows.TextWidth and windows.TextWidth(ind)
    if type(got) == "number" and got >= 1 then return AiredWidth(got) end
    return w
end

local function PageClusterRoom(f, leftLimit, rightLimit)
    local prev, nxt = f.prevPageBtn, f.nextPageBtn
    local prevW = prev and prev.GetWidth and prev:GetWidth() or 28
    local nextW = nxt and nxt.GetWidth and nxt:GetWidth() or 28
    if type(prevW) ~= "number" or prevW < 1 then prevW = 28 end
    if type(nextW) ~= "number" or nextW < 1 then nextW = 28 end
    local room = rightLimit - leftLimit - prevW - nextW - 12
    if room < 1 then room = 1 end
    return room
end

-- "Seite 10 / 32" and "Page 10 / 32" both become "10/32". An already short
-- label is left alone. The numbers are the ones already on the indicator.
local function ShortPageLabel(text)
    if type(text) ~= "string" then return nil end
    local page, pages = text:match("^%D*(%d+)%D+(%d+)%D*$")
    if not page then return nil end
    local short = page .. "/" .. pages
    if short == text then return nil end
    return short
end

local function ClusterNeed(f, indW)
    local prev = f.prevPageBtn
    local nxt = f.nextPageBtn
    local prevW = prev and prev.GetWidth and prev:GetWidth() or 28
    local nextW = nxt and nxt.GetWidth and nxt:GetWidth() or 28
    if type(prevW) ~= "number" or prevW < 1 then prevW = 28 end
    if type(nextW) ~= "number" or nextW < 1 then nextW = 28 end
    return prevW + 6 + indW + 6 + nextW
end

local function ClipButtonText(btn, lineH)
    if not btn or not btn.text then return end
    local inner = (btn:GetWidth() or 1) - 8
    if inner < 1 then inner = 1 end
    FitInto(btn.text, inner, lineH or 14)
end

-- Every refresh starts from the widths PlaceFooter set. Otherwise a long
-- label would keep the scale track and the export buttons narrow for every
-- shorter label after it.
local function RestorePageGap(f, lineH)
    local base = f._lcPageBase
    if not base then return end
    local slider = f.scaleSlider
    local footer = f.footer
    if slider and slider.SetWidth then slider:SetWidth(base.slider) end
    if slider and slider.title and footer and base.title then
        FitInto(slider.title, base.title, lineH or 14)
        Anchor(slider, "BOTTOMLEFT", footer, "BOTTOMLEFT", base.sliderX, base.trackY)
    end
    if f.btnClear and f.btnExport then
        f.btnClear:SetWidth(base.clear)
        f.btnExport:SetWidth(base.export)
        ClipButtonText(f.btnClear, lineH)
        ClipButtonText(f.btnExport, lineH)
        if footer then
            Anchor(f.btnClear, "BOTTOMRIGHT", footer, "BOTTOMRIGHT", -12, 8)
            Anchor(f.btnExport, "BOTTOMRIGHT", footer, "BOTTOMRIGHT", -(12 + base.clear + 8), 8)
        end
    end
    f._lcPageLeft = base.left
    f._lcPageRight = base.right
end

-- The last to give: the scale caption. The track moves left with it.
local function YieldScaleTitle(f, missing, lineH)
    local slider, footer, base = f.scaleSlider, f.footer, f._lcPageBase
    local title = slider and slider.title
    if missing <= 0 or not title or not footer or not base or not base.title then return 0 end
    if base.title <= 1 then return 0 end
    local cut = base.title - 1
    if cut > missing then cut = missing end
    FitInto(title, base.title - cut, lineH or 14)
    Anchor(slider, "BOTTOMLEFT", footer, "BOTTOMLEFT", base.sliderX - cut, base.trackY)
    return cut
end

-- The short page label keeps its measured width. The scale track, the
-- export buttons and last the scale caption give up width so the cluster
-- still clears all of them.
local function OpenPageGap(f, need, lineH)
    local left = f._lcPageLeft or 0
    local right = f._lcPageRight or left
    local missing = need - (right - left)
    if missing <= 0 then return left, right end
    local slider = f.scaleSlider
    local sliderW = slider and slider.GetWidth and slider:GetWidth() or 0
    if type(sliderW) == "number" and sliderW > 1 and slider.SetWidth then
        local cut = sliderW - 1
        if cut > missing then cut = missing end
        slider:SetWidth(sliderW - cut)
        left = left - cut
        missing = missing - cut
    end
    local function shrink(btn)
        if missing <= 0 or not btn or not btn.GetWidth or not btn.SetWidth then return end
        local w = btn:GetWidth()
        if type(w) ~= "number" or w <= 1 then return end
        local cut = w - 1
        if cut > missing then cut = missing end
        btn:SetWidth(w - cut)
        ClipButtonText(btn, lineH)
        missing = missing - cut
    end
    shrink(f.btnExport)
    shrink(f.btnClear)
    left = left - YieldScaleTitle(f, missing, lineH)
    f._lcPageLeft = left
    local footer = f.footer
    if footer and f.btnClear and f.btnExport then
        Anchor(f.btnClear, "BOTTOMRIGHT", footer, "BOTTOMRIGHT", -12, 8)
        local clearW = f.btnClear:GetWidth() or 0
        Anchor(f.btnExport, "BOTTOMRIGHT", footer, "BOTTOMRIGHT", -(12 + clearW + 8), 8)
        local winW = footer:GetWidth() or 0
        if type(winW) == "number" and winW > 0 then
            right = winW - 12 - clearW - 8 - (f.btnExport:GetWidth() or 0) - 8
            f._lcPageRight = right
        end
    end
    return left, right
end

-- Refresh fills in "Seite 1 / N" and fits it here. PlaceHistory runs that
-- Refresh before PlaceFooter, whose PlacePaging caps the label at the
-- footer's reserve, so PlaceHistory fits it once more after the footer.
-- Every fit starts from the full text: an earlier fit against the old
-- footer may have left "1/2". What does not fit becomes "37/39". If the
-- short form still does not fit, the box keeps that width and the
-- neighbours move.
local function FitPageIndicator(f)
    local cap = f._lcPageCap
    local ind = f.pageIndicator
    local m = f._lcPageMetrics
    if not ind or not m or type(cap) ~= "number" then return end
    if type(f._lcPageFull) == "string" then ind:SetText(f._lcPageFull) end
    RestorePageGap(f, m.lineH)
    local leftLimit = f._lcPageLeft or 0
    local rightLimit = f._lcPageRight
    if type(rightLimit) ~= "number" then rightLimit = leftLimit + cap end
    local sw = IndicatorWidth(ind)
    if sw > PageClusterRoom(f, leftLimit, rightLimit) then
        local short = ShortPageLabel(ind:GetText())
        if short then
            ind:SetText(short)
            sw = IndicatorWidth(ind)
        end
    end
    if sw > PageClusterRoom(f, leftLimit, rightLimit) then
        leftLimit, rightLimit = OpenPageGap(f, ClusterNeed(f, sw), m.lineH)
    end
    if sw < 1 then sw = 1 end
    PlacePaging(f, m, leftLimit, rightLimit, sw)
end

local function SyncHistoryGlyph(f, minimized)
    local btn = f.minBtn
    if not btn or not btn.text then return end
    btn.text:SetText(minimized and "+" or "–")
    local key = minimized and "LC_TIP_RESTORE" or "LC_TIP_MIN"
    local pack = KART.L
    local tip = pack and pack[key]
    if type(tip) == "string" then btn.tooltipText = tip end
end

local function PlaceHistoryHeader(f, m, minimized)
    local windows = KART.LCWindows
    SyncHistoryGlyph(f, minimized)
    if windows and windows.PlaceHeaderButtons then
        windows.PlaceHeaderButtons(f, m.headerH)
    end
    if f.close then f.close:SetSize(26, 26) end
    if f.minBtn then f.minBtn:SetSize(26, 26) end
    if windows and windows.FitText then
        if f.close and f.close.text then windows.FitText(f.close.text, 16, 20) end
        if f.minBtn and f.minBtn.text then windows.FitText(f.minBtn.text, 16, 20) end
    end
    local badge = f.countBadge
    if badge and f.minBtn then
        Anchor(badge, "RIGHT", f.minBtn, "LEFT", -8, 0)
    end
    if f.title then
        Anchor(f.title, "LEFT", f, "TOPLEFT", 14, -m.headerH / 2)
        if windows and windows.CapTitle and badge then
            windows.CapTitle(f.title, badge, 6, m.lineH, 0)
        end
    end
    if f.headerLine then
        if minimized then
            f.headerLine:Hide()
        elseif windows and windows.MoveHeaderLine then
            windows.MoveHeaderLine(f, m.headerH)
            f.headerLine:Show()
        end
    end
    if windows and windows.PaintBorder then windows.PaintBorder(f, minimized) end
end

local function PlaceHistory(f)
    if not f or not f._lcHistory then return end
    ApplyHistoryScale(f)
    local m = HistoryMetrics()
    CaptionFonts({
        f.btnPlayer, f.btnReason, f.btnBonus, f.btnReset,
        f.prevPageBtn, f.nextPageBtn, f.btnExport, f.btnClear,
    })
    local windows = KART.LCWindows
    local minimized = windows and windows.Minimized and windows.Minimized(f)
    if minimized then
        f._lcCols = nil
        f:SetSize(m.minW, m.headerH)
    else
        local plan = HistoryPlan(f, m)
        f._lcCols = plan
        if type(plan.winW) == "number" and plan.winW > 1 then m.winW = plan.winW end
        f:SetSize(m.winW, m.winH)
    end
    ShowHistoryBody(f, not minimized)
    if windows and windows.SetEscape then windows.SetEscape(f, not minimized) end
    if not minimized then
        PlaceFilter(f, m)
        PlaceTable(f, m)
    end
    -- Texts (page label, badge, cells) have to exist before the boxes are fitted.
    LH.Refresh()
    if not minimized then
        PlaceFooter(f, m)
        if f.pageIndicator and f.pageIndicator:IsShown() then FitPageIndicator(f) end
    end
    PlaceHistoryHeader(f, m, minimized and true or false)
end

FitExportFooter = function(f)
    if not f or not f.btnClose then return end
    local m = HistoryMetrics()
    local width = f:GetWidth() or 540
    local inner = width - 24
    if inner < 80 then inner = 80 end
    local closeCap = 160
    if inner - closeCap - 8 < 80 then closeCap = 100 end
    local closeW = ButtonWidth(f.btnClose, closeCap, m)
    local markCap = inner - closeW - 8
    if markCap < 48 then markCap = 48 end
    if not f.btnMark then return end
    ButtonWidth(f.btnMark, markCap, m)
    if not f.btnMark:IsShown() then return end
    local sum = f.btnMark:GetWidth() + 8 + f.btnClose:GetWidth()
    if sum <= inner then return end
    local mw = f.btnMark:GetWidth() - (sum - inner)
    if mw < 48 then mw = 48 end
    f.btnMark:SetWidth(mw)
    local innerText = mw - 8
    if innerText < 1 then innerText = 1 end
    FitInto(f.btnMark.text, innerText, m.lineH)
end

local function PlaceExportHeader(f, m, windows)
    if windows and windows.PlaceHeaderButtons then
        windows.PlaceHeaderButtons(f, m.headerH)
    end
    if f.close then
        f.close:SetSize(26, 26)
        -- The glyph is two bytes. Word wrap off keeps the 26px button inside the walker.
        if windows and windows.FitText and f.close.text then
            windows.FitText(f.close.text, 16, 20)
        end
    end
    if not f.title then return end
    Anchor(f.title, "LEFT", f, "TOPLEFT", 14, -m.headerH / 2)
    if windows and windows.CapTitle and f.close then
        windows.CapTitle(f.title, f.close, 6, m.lineH, 0)
    end
end

local function PlaceExportScroll(f, m, width, top, height)
    local hintH = m.lineH * 2
    f.hint:SetWidth(width - 24)
    f.hint:SetHeight(hintH)
    f.hint:SetWordWrap(true)
    f.hint:SetMaxLines(2)
    f.hint:SetTextColor(0.62, 0.64, 0.68)
    Anchor(f.hint, "TOPLEFT", f, "TOPLEFT", 12, -top)
    local y = top + hintH + 8
    local scrollH = height - y - m.actionBarH - 8
    if scrollH < 40 then scrollH = 40 end
    Anchor(f.scrollBG, "TOPLEFT", f, "TOPLEFT", 12, -y)
    f.scrollBG:SetSize(width - 24, scrollH)
    local scroll = f.scrollFrame
    Anchor(scroll, "TOPLEFT", f.scrollBG, "TOPLEFT", 4, -4)
    scroll:SetSize(width - 32, scrollH - 8)
    local child = f.scrollChild
    if child then
        child:ClearAllPoints()
        child:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
        child:SetSize(scroll:GetWidth(), scroll:GetHeight())
    end
    Anchor(f.editBox, "TOPLEFT", child or scroll, "TOPLEFT", 4, -4)
    FitExportScrollText(f)
end

-- 540 at every font where both button rows fit. A larger font widens the
-- dialog to its tabs or its footer, up to the screen.
local EXPORT_W = 540

local function ExportWidth(f)
    local tabs = ButtonNeed(f.btnNew) + 8 + ButtonNeed(f.btnAll)
    -- Mark counts while hidden too: switching tabs does not lay out again.
    local foot = ButtonNeed(f.btnClose)
    if f.btnMark then foot = foot + 8 + ButtonNeed(f.btnMark) end
    local width = math.max(EXPORT_W, tabs + 24, foot + 24)
    local scale = f.GetScale and f:GetScale() or 1
    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
    local room = ScreenPx() / scale
    if width > room then width = math.max(EXPORT_W, room) end
    return math.ceil(width)
end

local function PlaceExport(f)
    if not f or not f.btnNew then return end
    local m = HistoryMetrics()
    CaptionFonts({ f.btnNew, f.btnAll, f.btnMark, f.btnClose })
    local width = ExportWidth(f)
    local height = (m.headerH >= 40) and 400 or 360
    f:SetSize(width, height)
    if f.GetNumPoints and f:GetNumPoints() == 0 then f:SetPoint("CENTER") end
    local windows = KART.LCWindows
    PlaceExportHeader(f, m, windows)
    if f.headerLine and windows and windows.MoveHeaderLine then
        windows.MoveHeaderLine(f, m.headerH)
        f.headerLine:Show()
    end
    -- No cap: ExportWidth already widened the dialog to both tabs.
    ButtonWidth(f.btnNew, nil, m)
    ButtonWidth(f.btnAll, nil, m)
    local y = m.headerH + 8
    Anchor(f.btnNew, "TOPLEFT", f, "TOPLEFT", 12, -y)
    Anchor(f.btnAll, "LEFT", f.btnNew, "RIGHT", 8, 0)
    PlaceExportScroll(f, m, width, y + m.btnH + 8, height)
    if f.actionDiv then
        Anchor(f.actionDiv, "BOTTOMLEFT", f, "BOTTOMLEFT", 12, m.actionBarH)
        f.actionDiv:SetWidth(width - 24)
        if KART.UI and KART.UI.PinPixelLine then KART.UI:PinPixelLine(f.actionDiv) end
    end
    FitExportFooter(f)
    Anchor(f.btnClose, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 8)
    Anchor(f.btnMark, "BOTTOMLEFT", f, "BOTTOMLEFT", 12, 8)
end

-- PlaceHistory calls Refresh. A refresh that laid out again would recurse.
local layingOut = false

function LH.RelayoutIfShown()
    if layingOut then return end
    local f = LH.historyWindow
    if not f or not f.IsShown or not f:IsShown() then return end
    local windows = KART.LCWindows
    if windows and windows.Minimized and windows.Minimized(f) then
        if LH.Refresh then LH.Refresh() end
        return
    end
    if LH.Layout then LH.Layout() end
end

-- Typing in the search and a run of catch-up batches paint at once, but the
-- column plan measures every row (about 70 ms at 5000 rows in the harness).
-- It runs once after 0.25 s without another call. One timer, restarted.
-- C_Timer.NewTimer and its Cancel are UITimerDocumentation.lua:21.
local RELAYOUT_QUIET = 0.25
local relayoutTimer

function LH.RelayoutSoon()
    local f = LH.historyWindow
    if not f or not f.IsShown or not f:IsShown() then return end
    if LH.Refresh then LH.Refresh() end
    if relayoutTimer then relayoutTimer:Cancel() end
    relayoutTimer = C_Timer.NewTimer(RELAYOUT_QUIET, function()
        relayoutTimer = nil
        LH.RelayoutIfShown()
    end)
end

local function PlaceAll()
    if LH.historyWindow then PlaceHistory(LH.historyWindow) end
    if LH.exportDialog then PlaceExport(LH.exportDialog) end
end

-- A throw inside the pass must not leave the guard set, or every later
-- layout would return early until a reload. CallReported hands the error
-- with its stack to the error window and returns.
function LH.Layout()
    if layingOut then return end
    layingOut = true
    KAUtil.CallReported(PlaceAll)
    layingOut = false
end

local function OnSearchChanged(self)
    LH.filters.search = KAUtil.CaseFold(self:GetText() or "")
    LH.RelayoutSoon()
end

local function BuildSearch(f, ui)
    local edit = ui:CreateStyledEditBox(f.filterCard, "KART_LHSearchBox")
    edit:SetMaxLetters(40)
    edit:SetScript("OnTextChanged", OnSearchChanged)
    edit:HookScript("OnEditFocusGained", function(self)
        self._lcHold = true
        SyncPlaceholder(self)
    end)
    edit:HookScript("OnEditFocusLost", function(self)
        self._lcHold = false
        SyncPlaceholder(self)
    end)
    local hold = edit:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hold:SetJustifyH("LEFT")
    hold:SetText(KART.L.LH_SEARCH_LABEL)
    hold:SetTextColor(0.55, 0.58, 0.62)
    ui:RegisterLabel(hold, "LH_SEARCH_LABEL")
    edit._lcPlaceholder = hold
    f.searchBox = edit
end

local function PickPlayer(f, id, ids, label)
    LH.filters.player, LH.filters.playerIds = id, ids
    f._playerLabel = label
    LH.RelayoutIfShown()
end

local function PickReason(f, reason, label)
    LH.filters.reason = reason
    f._reasonLabel = label
    LH.RelayoutIfShown()
end

local function BuildMenus(f, ui)
    local player = ui:CreateModernButton(f.filterCard, KART.L.LH_FILTER_ALL_PLAYERS)
    player._lcKind = "button"
    if player.text then player.text._lcKind = "text" end
    player:SetScript("OnClick", function(self)
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle(KART.L.LH_FILTER_PLAYER)
            root:CreateButton(KART.L.LH_FILTER_ALL_PLAYERS, function()
                PickPlayer(f, nil, nil, nil)
            end)
            for _, p in ipairs(LH.GetUniquePlayers()) do
                root:CreateButton(EscapePipes(p.label), function()
                    PickPlayer(f, p.id, p.ids, p.label)
                end)
            end
        end)
    end)
    f.btnPlayer = player

    local reason = ui:CreateModernButton(f.filterCard, KART.L.LH_FILTER_ALL_REASONS)
    reason._lcKind = "button"
    if reason.text then reason.text._lcKind = "text" end
    reason:SetScript("OnClick", function(self)
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle(KART.L.LH_FILTER_REASON)
            root:CreateButton(KART.L.LH_FILTER_ALL_REASONS, function()
                PickReason(f, nil, nil)
            end)
            for _, r in ipairs(LH.GetUniqueReasons()) do
                root:CreateButton(EscapePipes(r), function()
                    PickReason(f, r, r)
                end)
            end
        end)
    end)
    f.btnReason = reason

    local bonus = ui:CreateToggleChip(f.filterCard, KART.L.LH_BONUS_HIDE)
    bonus._lcKind = "button"
    if bonus.text then bonus.text._lcKind = "text" end
    bonus:SetScript("OnClick", function()
        LH.filters.hideBonus = not LH.filters.hideBonus
        LH.RelayoutIfShown()
    end)
    bonus.Refresh = function(self)
        self:PaintChip(LH.filters.hideBonus and true or false)
    end
    f.btnBonus = bonus

    local reset = ui:CreateModernButton(f.filterCard, KART.L.LH_BTN_RESET_FILTERS)
    reset._lcKind = "button"
    if reset.text then reset.text._lcKind = "text" end
    reset:SetScript("OnClick", function()
        LH.filters.player, LH.filters.playerIds = nil, nil
        LH.filters.reason = nil
        LH.filters.search = ""
        LH.filters.hideBonus = false
        f._playerLabel = nil
        f._reasonLabel = nil
        f.searchBox:SetText("")
        LH.RelayoutIfShown()
    end)
    f.btnReset = reset
end

local function BuildHeadLabel(parent, ui, key, textKey)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetJustifyH("LEFT")
    label:SetText(KART.L[textKey])
    label:SetTextColor(0.62, 0.64, 0.68)
    ui:RegisterLabel(label, textKey)
    parent["h" .. key] = label
end

local function BuildFooter(f, ui)
    local footer = CreateFrame("Frame", nil, f)
    f.footer = footer
    -- Parent the divider to the footer so minimizing hides it with the bar.
    f.actionDiv = footer:CreateTexture(nil, "ARTWORK")
    f.actionDiv:SetColorTexture(0.20, 0.20, 0.24, 1)
    ui:PinPixelLine(f.actionDiv)

    local function ApplyScale()
        -- PlaceHistory applies the scale and then measures. A slider write
        -- during that pass must not lay the window out again.
        if layingOut then return end
        if f.scaleSlider and f.scaleSlider.isDragging then return end
        ApplyHistoryScale(f)
        LH.RelayoutIfShown()
    end
    local slider
    slider = ui:CreateSettingsSlider(footer, {
        name = "KART_LHScaleSlider",
        label = KART.L.LH_SCALE,
        min = 50, max = 150,
        store = function()
            if not KART_Settings then KART_Settings = {} end
            return KART_Settings
        end,
        key = "lcHistoryScale",
        y = 0,
        tooltip = KART.L.LH_SCALE_TIP,
        onChanged = ApplyScale,
    })
    f.scaleSlider = slider
    slider:HookScript("OnMouseUp", function()
        if layingOut then return end
        ApplyHistoryScale(f)
        LH.RelayoutIfShown()
    end)
    slider:SetValue((KART_Settings and KART_Settings.lcHistoryScale) or 100)

    f.prevPageBtn = ui:CreateModernButton(footer, "<")
    f.prevPageBtn._lcKind = "button"
    if f.prevPageBtn.text then f.prevPageBtn.text._lcKind = "text" end
    f.prevPageBtn:SetScript("OnClick", function()
        LH.currentPage = math.max(1, (LH.currentPage or 1) - 1)
        LH.Refresh()
    end)
    f.pageIndicator = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.pageIndicator:SetJustifyH("CENTER")
    f.pageIndicator:SetTextColor(0.62, 0.64, 0.68)
    ui:RegisterLabel(f.pageIndicator)
    f.nextPageBtn = ui:CreateModernButton(footer, ">")
    f.nextPageBtn._lcKind = "button"
    if f.nextPageBtn.text then f.nextPageBtn.text._lcKind = "text" end
    f.nextPageBtn:SetScript("OnClick", function()
        LH.currentPage = (LH.currentPage or 1) + 1
        LH.Refresh()
    end)

    f.btnExport = ui:CreateModernButton(footer, KART.L.LH_BTN_EXPORT_JSON, KART.L.LH_BTN_EXPORT_JSON_TIP)
    f.btnExport._lcKind = "button"
    if f.btnExport.text then f.btnExport.text._lcKind = "text" end
    ui:BindLocale(f.btnExport, "LH_BTN_EXPORT_JSON", "LH_BTN_EXPORT_JSON_TIP")
    f.btnExport:SetScript("OnClick", function() LH.ShowExportDialog() end)
    f.btnClear = ui:CreateModernButton(footer, KART.L.LH_BTN_CLEAR)
    f.btnClear._lcKind = "button"
    if f.btnClear.text then f.btnClear.text._lcKind = "text" end
    ui:BindLocale(f.btnClear, "LH_BTN_CLEAR")
    f.btnClear:SetScript("OnClick", function()
        StaticPopupDialogs["KART_LH_CLEAR_CONFIRM"].text = LH.ClearQuestion()
        StaticPopup_Show("KART_LH_CLEAR_CONFIRM")
    end)
    local danger = KART.DANGER or { 0.85, 0.30, 0.30 }
    f.btnClear:HookScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(danger[1], danger[2], danger[3], 1)
        end
    end)
    f.btnClear:HookScript("OnLeave", function(self)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(0, 0, 0, 1) end
    end)
end

function LH.CreateWindow()
    local ui = KART.UI
    local windows = KART.LCWindows
    local f = CreateFrame("Frame", "KART_LootHistoryFrame", UIParent, "BackdropTemplate")
    f:SetSize(840, 560)
    f._lcHistory = true
    f._lcRelayout = function() LH.Layout() end
    windows.Dress(f, {
        titleKey = "LH_TITLE",
        posKey = "lcHistoryWindowPos",
        minKey = "lcHistoryMin",
        minWidth13 = 300,
        minWidth20 = 360,
        width = 840,
        anchor = { x = -420, y = 280 },
        escape = true,
    })
    f.countBadge = windows.CreateBadge(f)
    f.countText = f.countBadge.text
    f.filterCard = CreateFrame("Frame", nil, f, "BackdropTemplate")
    PaintCard(f.filterCard, { 0.08, 0.08, 0.09, 0.92 }, { 0.18, 0.18, 0.22, 1 })
    BuildSearch(f, ui)
    BuildMenus(f, ui)
    f.tableCard = CreateFrame("Frame", nil, f, "BackdropTemplate")
    PaintCard(f.tableCard, { 0.06, 0.06, 0.07, 0.90 }, { 0.18, 0.18, 0.22, 1 })
    f.tableHead = CreateFrame("Frame", nil, f.tableCard, "BackdropTemplate")
    PaintCard(f.tableHead, { 0.05, 0.05, 0.06, 0.95 }, { 0.18, 0.18, 0.22, 1 })
    BuildHeadLabel(f.tableHead, ui, "date", "LH_COL_DATE")
    BuildHeadLabel(f.tableHead, ui, "player", "LH_COL_PLAYER")
    BuildHeadLabel(f.tableHead, ui, "item", "LH_COL_ITEM")
    BuildHeadLabel(f.tableHead, ui, "diff", "LH_COL_DIFFICULTY")
    BuildHeadLabel(f.tableHead, ui, "reason", "LH_COL_REASON")
    BuildHeadLabel(f.tableHead, ui, "note", "LH_COL_NOTE")
    local scroll = ui:CreateScrollArea(f.tableCard, "KART_LHScroll", {
        trackWidth = 14, thumbWidth = 6, thumbHeight = 28, alpha = 0.6,
    })
    scroll._lcKind = "scroll"
    if scroll.EnableMouseWheel then scroll:EnableMouseWheel(false) end
    f.scrollFrame = scroll
    f.scrollChild = scroll.child or scroll:GetScrollChild()
    f.rows = {}
    f.emptyLabel = f.scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.emptyLabel:SetTextColor(0.55, 0.58, 0.62)
    f.emptyLabel:Hide()
    ui:RegisterLabel(f.emptyLabel)
    BuildFooter(f, ui)
    f:HookScript("OnHide", function()
        if KART.LCCandidates then KART.LCCandidates.Hide() end
    end)
    LH.historyWindow = f
    windows.PlaceDefault(f)
    if windows.Minimized(f) then
        windows.SetMinimized(f, true)
    else
        LH.Layout()
    end
    f:Hide()
    return f
end

-- =====================================================================
--  Refresh / Toggle
-- =====================================================================

local function EnsureHistoryPageSize(f)
    if (not f.pageSize) and f.scrollFrame then
        local h = f.scrollFrame:GetHeight()
        if h and h > 0 then f.pageSize = math.max(1, math.floor(h / 26)) end
    end
end

local function HistoryFilterSignature()
    return (LH.filters.player or "") .. "\1" .. (LH.filters.reason or "") .. "\1"
        .. (LH.filters.search or "") .. "\1" .. (LH.filters.hideBonus and "1" or "0")
end

local function DimPage(btn, on)
    if not btn or not btn.text or not btn.text.SetTextColor then return end
    local c = on and 1 or 0.35
    btn.text:SetTextColor(c, c, c)
    if on and btn.Enable then
        btn:Enable()
    elseif btn.Disable then
        btn:Disable()
    end
end

local function ShowHistoryPageControls(f, totalPages)
    if not f.pageIndicator then return end
    if totalPages > 1 then
        f._lcPageFull = string.format(KART.L.LH_PAGE_INDICATOR, LH.currentPage, totalPages)
        f.pageIndicator:SetText(f._lcPageFull)
        f.pageIndicator:Show()
        FitPageIndicator(f)
        f.prevPageBtn:Show()
        f.nextPageBtn:Show()
        DimPage(f.prevPageBtn, LH.currentPage > 1)
        DimPage(f.nextPageBtn, LH.currentPage < totalPages)
    else
        f.pageIndicator:Hide()
        f.prevPageBtn:Hide()
        f.nextPageBtn:Hide()
        local m = f._lcPageMetrics
        RestorePageGap(f, m and m.lineH)
    end
end

-- A plain click on a row opens its candidates, if it has any. A click with a
-- modifier stays the item's.
local function OpenCandidates(row, button)
    if button ~= "LeftButton" or IsModifierKeyDown() then return end
    KART.LCCandidates.Show(row.entryId, row.itemLink)
end

-- under is true when the tooltip already shows the item or the note.
local function CandidateTip(row, owner, under)
    if not row.hasCandidates then return end
    if under then
        GameTooltip:AddLine(KART.L.LH_TIP_CANDIDATES, KART.UI:AccentColor())
    else
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(KART.L.LH_TIP_CANDIDATES, KART.UI:AccentColor())
    end
    GameTooltip:Show()
end

local function BindItemHit(row)
    row.itemHit = CreateFrame("Frame", nil, row)
    row.itemHit:EnableMouse(true)
    row.itemHit:SetScript("OnEnter", function(self)
        local link = self:GetParent().itemLink
        if not KAUtil.IsRealItemLink(link) then return CandidateTip(row, self) end
        if GameTooltip_SuppressAutomaticCompareItem then
            GameTooltip_SuppressAutomaticCompareItem(GameTooltip)
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(link)
        CandidateTip(row, self, true)
        GameTooltip:Show()
        if TooltipComparisonManager then TooltipComparisonManager:Clear(GameTooltip) end
    end)
    row.itemHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- A modified click follows the player's chat-link, dress-up and expand keys.
    row.itemHit:SetScript("OnMouseUp", function(self, button)
        OpenCandidates(row, button)
        local link = self:GetParent().itemLink
        if not KAUtil.IsRealItemLink(link) then return end
        local windows = KART.LCWindows
        if windows and windows.ModifiedItemClick then
            windows.ModifiedItemClick(link)
        end
    end)
end

local function BindNoteHit(row)
    row.noteHit = CreateFrame("Frame", nil, row)
    row.noteHit:EnableMouse(true)
    row.noteHit:SetScript("OnEnter", function(self)
        local note = self:GetParent().note
        if type(note) ~= "string" or note == "" then return CandidateTip(row, self) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(EscapePipes(note), 1, 1, 1, 1, true)
        CandidateTip(row, self, true)
        GameTooltip:Show()
    end)
    row.noteHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.noteHit:SetScript("OnMouseUp", function(_, button) OpenCandidates(row, button) end)
end

local function BindDelete(row)
    local btn = CreateFrame("Button", nil, row)
    btn:SetSize(20, 20)
    btn:SetPoint("RIGHT", -2, 0)
    btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.text:SetPoint("CENTER")
    btn.text:SetText("×")
    btn.text:SetTextColor(0.55, 0.58, 0.62)
    local restR, restG, restB = 0.55, 0.58, 0.62
    btn:SetScript("OnClick", function(self)
        LH.ConfirmDelete(self:GetParent().entryId)
    end)
    btn:SetScript("OnEnter", function(self)
        local L = KART.L
        local danger = KART.DANGER or { 0.85, 0.30, 0.30 }
        self.text:SetTextColor(danger[1], danger[2], danger[3])
        if not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L.LH_TIP_DELETE, 1, 1, 1, nil, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        self.text:SetTextColor(restR, restG, restB)
        if GameTooltip then GameTooltip:Hide() end
    end)
    row.deleteBtn = btn
end

local function CreateHistoryRow(f)
    local row = CreateFrame("Frame", nil, f.scrollChild)
    row:SetHeight(24)
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    local ui = KART.UI
    local function cell()
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        ui:RegisterLabel(fs)
        fs:SetJustifyH("LEFT")
        return fs
    end
    row.dateText = cell()
    row.playerText = cell()
    row.itemText = cell()
    row.difficultyText = cell()
    row.difficultyText:SetTextColor(0.7, 0.7, 0.7)
    row.reasonText = cell()
    row.noteText = cell()
    row.noteText:SetTextColor(0.75, 0.75, 0.75)
    local windows = KART.LCWindows
    if windows and windows.CreateItemIcon then
        local icon = windows.CreateItemIcon(row, 20)
        icon:EnableMouse(false)
        row.itemIcon = icon
        row.icon = icon.icon
    else
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 166, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    row.dateText:SetPoint("LEFT", 6, 0)
    row.dateText:SetWidth(68)
    row.playerText:SetPoint("LEFT", 76, 0)
    row.playerText:SetWidth(88)
    row.itemText:SetPoint("LEFT", 188, 0)
    row.itemText:SetWidth(176)
    row.itemText:SetWordWrap(false)
    row.difficultyText:SetPoint("LEFT", 368, 0)
    row.difficultyText:SetWidth(68)
    row.reasonText:SetPoint("LEFT", 440, 0)
    row.reasonText:SetWidth(100)
    row.reasonText:SetWordWrap(false)
    row.noteText:SetPoint("LEFT", 548, 0)
    row.noteText:SetPoint("RIGHT", -24, 0)
    row.noteText:SetWordWrap(false)
    BindItemHit(row)
    BindNoteHit(row)
    BindDelete(row)
    row:SetScript("OnMouseUp", OpenCandidates)
    row:SetScript("OnEnter", function(self) CandidateTip(self, self) end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function PlaceRowText(fs, row, x, width, lineH)
    Anchor(fs, "LEFT", row, "LEFT", x, 0)
    FitInto(fs, width, lineH)
end

local function PlaceRowCells(row, f)
    local cols = ColsOf(f)
    local lineH = f._lcLineH or 14
    local rowH = f._lcRowH or 26
    local rowW = cols.rowW or ROW_W
    row:SetSize(rowW, rowH)
    PlaceRowText(row.dateText, row, cols.date.x, cols.date.w, lineH)
    PlaceRowText(row.playerText, row, cols.player.x, cols.player.w, lineH)
    local icon = row.itemIcon or row.icon
    if icon then
        Anchor(icon, "LEFT", row, "LEFT", cols.icon.x, 0)
        icon:SetSize(cols.icon.w, cols.icon.w)
    end
    PlaceRowText(row.itemText, row, cols.item.x, cols.item.w, lineH)
    PlaceRowText(row.difficultyText, row, cols.diff.x, cols.diff.w, lineH)
    PlaceRowText(row.reasonText, row, cols.reason.x, cols.reason.w, lineH)
    PlaceRowText(row.noteText, row, cols.note.x, cols.note.w, lineH)
    if row.deleteBtn then
        local del = row.deleteBtn
        Anchor(del, "LEFT", row, "LEFT", cols.delete.x, 0)
        local delH = math.max(cols.delete.w, lineH + 6)
        if delH > rowH then delH = rowH end
        del:SetSize(cols.delete.w, delH)
        -- The × takes the content font like the cells. Wrap off, one line.
        CaptionFont(del.text)
        FitInto(del.text, cols.delete.w, lineH)
    end
    if row.itemHit then
        local hitW = (cols.item.x + cols.item.w) - cols.icon.x
        if hitW < 1 then hitW = 1 end
        Anchor(row.itemHit, "TOPLEFT", row, "TOPLEFT", cols.icon.x, 0)
        row.itemHit:SetSize(hitW, rowH)
    end
    if row.noteHit then
        Anchor(row.noteHit, "TOPLEFT", row, "TOPLEFT", cols.note.x, 0)
        row.noteHit:SetSize(cols.note.w, rowH)
    end
end

local function ShowRowIcon(row, on, texture)
    if row.itemIcon and row.itemIcon.SetItem then
        row.itemIcon:SetShown(on)
        if on then row.itemIcon:SetItem(row.itemLink, texture) end
    end
    if not row.icon then return end
    if on then
        if texture then row.icon:SetTexture(texture) end
        row.icon:Show()
    else
        row.icon:Hide()
    end
end

local function PaintItemCell(row, e)
    row.itemLink = e.item
    if KAUtil.IsRealItemLink(e.item) then
        local itemID = C_Item.GetItemInfoInstant(e.item)
        local icon = itemID and C_Item.GetItemIconByID(itemID)
        ShowRowIcon(row, true, icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.itemText:SetText(e.item)
    else
        ShowRowIcon(row, false)
        row.itemText:SetText(e.item ~= "" and EscapePipes(e.item) or "???")
    end
end

local function ReasonTint(colors, shown, own)
    local group = colors and colors[shown]
    local c = group or own
    if type(c) ~= "table" then return nil end
    local r = c.r or c[1]
    local g = c.g or c[2]
    local b = c.b or c[3]
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
    return r, g, b
end

-- The stored reason stays raw. The cell, the filter and the export share
-- DisplayReason. A mapped group's color is its most common raw source.
local function PaintReasonCell(row, e, colors)
    local shown = LH.DisplayReason(e.reason)
    local reason = EscapePipes(shown)
    local r, g, b = ReasonTint(colors, shown, e.color)
    if r then
        row.reasonText:SetText(string.format("|cff%02x%02x%02x%s|r",
            math.floor(r * 255), math.floor(g * 255), math.floor(b * 255), reason))
    else
        row.reasonText:SetText(reason)
    end
end

-- The date in the accent color marks a row whose candidates are known. Any other
-- row takes no mouse, as before.
local function PaintCandidateMark(row, e)
    local candidates = KART.LCCandidates
    row.hasCandidates = candidates and candidates.Has(e.id) or false
    row:EnableMouse(row.hasCandidates)
    local r, g, b = 1, 1, 1
    if row.hasCandidates then r, g, b = KART.UI:AccentColor() end
    row.dateText:SetTextColor(r, g, b)
end

local function PaintRowPlace(row, i, f)
    local stride = f._lcRowH or 26
    row:ClearAllPoints()
    if f._lcRowH then
        row:SetPoint("TOPLEFT", f.scrollChild, "TOPLEFT", 0, -(i - 1) * stride)
        PlaceRowCells(row, f)
        return
    end
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
    row:SetPoint("RIGHT", f.scrollChild, "RIGHT", 0, 0)
end

local function PaintHistoryRow(row, e, i, f)
    row:Show()
    local lr, lg, lb = KART.UI:GetRowStripeColor()
    row.bg:SetColorTexture(lr, lg, lb, i % 2 == 0 and 0.35 or 0.1)
    row.dateText:SetText(date("%d.%m %H:%M", e.time or 0))
    local nr, ng, nb = 0.8, 0.8, 0.8
    local cr, cg, cb = KAUtil.ClassColor(e.class)
    if cr then nr, ng, nb = cr, cg, cb end
    row.playerText:SetText(EscapePipes(e.winner))
    row.playerText:SetTextColor(nr, ng, nb)
    PaintCandidateMark(row, e)
    PaintItemCell(row, e)
    local diffName = LH.DifficultyDisplay(e)
    row.difficultyText:SetText((diffName and diffName ~= "") and diffName or "—")
    PaintReasonCell(row, e, f._reasonColors)
    row.entryId = e.id
    row.note = e.note
    row.noteText:SetText(EscapePipes(e.note))
    PaintRowPlace(row, i, f)
end

local function PaintCount(f, filteredCount, total)
    local long = string.format(KART.L.LH_COUNT_FORMAT, filteredCount, total)
    if f.countText and f.countText.SetText then f.countText:SetText(long) end
    local badge = f.countBadge
    if not badge or not badge.SetBadge then return end
    local text = long
    local windows = KART.LCWindows
    if windows and windows.Minimized and windows.Minimized(f) then
        text = string.format("%d/%d", filteredCount, total)
    end
    local r, g, b = 0.62, 0.64, 0.68
    if filteredCount < total and KART.UI and KART.UI.AccentColor then
        r, g, b = KART.UI:AccentColor()
    end
    badge:SetBadge(text, r, g, b, 0.35)
end

local function FillPage(f, filtered, pageSize)
    f.rows = f.rows or {}
    local startIdx = (LH.currentPage - 1) * pageSize
    local pageCount = 0
    for i = 1, pageSize do
        local e = filtered[startIdx + i]
        if not e then break end
        pageCount = i
        local row = f.rows[i]
        if not row then
            row = CreateHistoryRow(f)
            f.rows[i] = row
        end
        PaintHistoryRow(row, e, i, f)
    end
    for i = pageCount + 1, #f.rows do
        if f.rows[i] then f.rows[i]:Hide() end
    end
    return pageCount
end

local function SyncHistoryScroll(f, shown)
    local scroll = f.scrollFrame
    if not scroll or not scroll.UpdateScrollVisibility then return end
    local rowH = f._lcRowH or 26
    local h = shown * rowH
    if h < 1 then h = 1 end
    scroll:UpdateScrollVisibility(h)
end

function LH.Refresh()
    local f = LH.historyWindow
    if not f then return end
    local filtered = GetFilteredEntries()
    f._reasonColors = LH.ReasonGroupColors(HistoryRows())
    local total = #HistoryRows()
    PaintCount(f, #filtered, total)
    if f.emptyLabel then
        f.emptyLabel:SetText(total > 0 and KART.L.LH_NO_MATCH or KART.L.LH_EMPTY)
        f.emptyLabel:SetShown(#filtered == 0)
    end
    EnsureHistoryPageSize(f)
    local pageSize = f.pageSize or 11
    local sig = HistoryFilterSignature()
    if sig ~= LH._lastFilterSig then
        LH.currentPage = 1
        LH._lastFilterSig = sig
    end
    local totalPages = math.max(1, math.ceil(#filtered / pageSize))
    LH.currentPage = math.min(math.max(LH.currentPage or 1, 1), totalPages)
    ShowHistoryPageControls(f, totalPages)
    local shown = FillPage(f, filtered, pageSize)
    if f._lcHistory then
        PaintFilters(f)
        SyncHistoryScroll(f, shown)
    end
    if KART.LCCandidates then KART.LCCandidates.Refresh() end
end

function LH.Toggle()
    if not LH.historyWindow then
        LH.CreateWindow()
        if KART.UpdateStyles then KART.UpdateStyles() end
    end
    local f = LH.historyWindow
    if not f then return end
    if f:IsShown() then
        f:Hide()
    else
        LH.currentPage = 1
        LH.Layout()
        f:Show()
    end
end
