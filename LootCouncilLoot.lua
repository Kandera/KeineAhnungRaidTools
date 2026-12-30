local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCLoot = KART.LCLoot or {}
local LCLoot = KART.LCLoot
local LC = KART.LC
local LCSession = KART.LCSession
local Rel = KART.LCRelevance
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")

-- The kill's drop list, the queue, and the Blizzard roll.
-- ENCOUNTER_END on a kill reads C_LootHistory until the list stands still. The
-- distributor numbers council drops, queues the kill and opens its session. A kill
-- that finds a session still open waits, and opens when that one ends.
-- START_LOOT_ROLL never opens one and never writes a council answer.
-- The item holder rolls Need, then Transmog, then Greed, and only in a
-- guild raid instance. Transmog replaces the Greed button. The holder never Passes.
-- Everyone else passes only when every safety check holds. One line names
-- the reason, once per kill.
-- No visible frame. The listener registers only while the switch is on.
-- While it is off there is no roll, no council event, and no timer.
-- LOOT_HISTORY_UPDATE_DROP and _ENCOUNTER read the kill's list as soon as they arrive.
-- The raid leader reads for a kill that waits. For the open session its writer reads,
-- who can be an officer, or the raid leader from before a lead change.
-- The one who rolled for the raid also reports the copies in his own bags, for a roll
-- result nobody read and for the trade time that only his bags know.
-- An event only reads earlier. The timers below always run as the net.
-- Waiting kills are saved with the session on logout. A reload arms one
-- three-second read when a winner is still missing, and only for the distributor,
-- and one three-second start when a kill is waiting.

local TTL = 3 * 3600
local READS = 8
local RESCAN = { 3, 8, 20 }
-- GroupLootFrame stores rollTime on the timer and reads GetLootRollTimeLeft against
-- that same range (GroupLootFrame.lua.annotated.lua:114 and :248). The review treats
-- the unit as milliseconds. The wait is that value in seconds, plus two, at most 300.
-- Whether the live event is actually milliseconds stays unmeasured.
local WINDOW_CAP = 300
-- Transmog has no LOOT_ROLL_TYPE_* name in Constants.lua.annotated.lua:140-143.
-- The button passes its id to RollOnLoot (GroupLootFrame.xml:7). The transmog
-- button's id is 4 (GroupLootFrame.xml:413). Disenchant stays 3 and is not used.
local ROLL_TRANSMOG = 4
local ROLL_DELAY = 0.05

local queue = {}
local openKill
local epoch = 0
local warned = false
local pending = {}
local rolledByMe = {}
local reading
-- The last kill of each encounter, also one the council does not collect. The game
-- keeps one list per encounter, and it is that kill's.
local lastKill = {}
-- The rows an encounter's list already had at its pull, by RowID.
local atPull = {}
-- Why a waiting kill did not open. Each reason is told once, until one opens.
local waitTold = {}
-- The retry under the chat lock is running.
local lockTimer = false
-- A kill whose ENCOUNTER_END read chain still has a reread scheduled.
local chained = {}
-- Kills whose missing-drops line is already in chat. A kill that queues nothing
-- is read again on every history event.
local missingTold = {}
-- Set only when CL_GEAR actually left this client. A restricted open still
-- stores the snapshot locally and leaves this false, so the next click can send it.
local gearWired = {}
-- The drops this client has reported, by drop key.
local reported = {}
-- The report behind the last session, bag or chat event is still to come.
local reportTimer = false

local CouncilOn = LCSession.CouncilOn

-- The test keeps the flag off. Gear still has to leave through SendGear.
local function TestDriving()
    local test = KART.LCTest
    return test ~= nil and test.Driving ~= nil and test.Driving() == true
end

local function AmWriter()
    return LC.Writer and LC.Writer() == UnitGUID("player")
end

-- A secret id must not reach the loot-history readers. Their arguments are
-- AllowedWhenUntainted (LootHistoryDocumentation.lua.annotated.lua:46 and :61).
local function PlainNumber(value)
    if KAUtil.IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

local function WinnerGUID(row)
    local winner = row and row.winner
    if type(winner) ~= "table" then return nil end
    if type(winner.playerGUID) ~= "string" or winner.playerGUID == "" then return nil end
    return winner.playerGUID
end

local function ReadDrops(encounterID)
    if not C_LootHistory or not C_LootHistory.GetSortedDropsForEncounter then return nil end
    local ok, drops = pcall(C_LootHistory.GetSortedDropsForEncounter, encounterID)
    if not ok or type(drops) ~= "table" then return nil end
    return drops
end

-- The game's number of a drop in the list. 12.1 renamed lootListID to lootListKey.
-- KART's own field keeps the old name, in a session and on the wire.
local function ListID(row)
    if not row then return nil end
    return PlainNumber(row.lootListKey) or PlainNumber(row.lootListID)
end

-- The same drop has the same id, item and roll start. The start is only compared
-- for equality: its unit is not documented (LootHistoryDocumentation.lua:159).
-- nil when one of them cannot be read. Such a row always counts as new, because
-- nobody says that an id is never used again for a later kill.
local function RowID(row)
    local id = ListID(row)
    local item = row and KAUtil.ItemID(row.itemHyperlink)
    local start = row and PlainNumber(row.startTime)
    if not id or not item or not start or start == 0 then return nil end
    return id .. ":" .. item .. ":" .. start
end

-- What the list shows at the pull belongs to an earlier kill of that boss.
local function OnEncounterStart(encounterID)
    encounterID = PlainNumber(encounterID)
    if not encounterID then return end
    local raw, seen = ReadDrops(encounterID) or {}, {}
    for i = 1, #raw do
        local id = RowID(raw[i])
        if id then seen[id] = true end
    end
    atPull[encounterID] = seen
end

-- The rows of the last kill. Empty while the game still shows the earlier one.
local function OwnRows(encounterID)
    local raw, seen, own = ReadDrops(encounterID) or {}, atPull[encounterID] or {}, {}
    for i = 1, #raw do
        local id = RowID(raw[i])
        if not id or not seen[id] then own[#own + 1] = raw[i] end
    end
    return own
end

-- Rows this kill will number. promote is the last read: an unknown bind is
-- then council loot, and an item that is still unloaded is too, because there
-- is no further read. Earlier reads return nil so the kill waits.
-- A row that is known to be outside the council is left out and does not wait.
-- A row whose link gives no item id cannot be numbered. It is counted in
-- missing, so the chat line does not call it counted.
local function Classify(raw, promote)
    local rows, unclear, missing = {}, {}, 0
    for i = 1, #raw do
        local row = raw[i]
        local fate = Rel.RowFate(row and row.itemHyperlink)
        if fate == "council" then
            rows[#rows + 1] = row
        elseif fate == "unbound" or fate == "unread" then
            if not promote then return nil end
            local id = KAUtil.ItemID(row and row.itemHyperlink)
            if id then
                rows[#rows + 1] = row
                unclear[#unclear + 1] = tostring(id)
            else
                missing = missing + 1
            end
        end
    end
    return rows, unclear, missing
end

-- One row at a time. An unread row is skipped. It does not hide the others.
local function KnownRows(raw)
    local rows = {}
    for i = 1, #raw do
        local row = raw[i]
        local fate = Rel.RowFate(row and row.itemHyperlink)
        if fate == "council" or fate == "unbound" then
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- A list id two rows share tells neither apart, so both go by item and copy.
local function Numbered(rows, encounterID, killedAt)
    local seen, drops, uses = {}, {}, {}
    for i = 1, #rows do
        local id = ListID(rows[i])
        if id then uses[id] = (uses[id] or 0) + 1 end
    end
    for i = 1, #rows do
        local itemID = KAUtil.ItemID(rows[i].itemHyperlink)
        if itemID then
            seen[itemID] = (seen[itemID] or 0) + 1
            local key = LCSession.DropKey(itemID, seen[itemID], encounterID, killedAt)
            if key then
                local listID = ListID(rows[i])
                local link = rows[i].itemHyperlink
                if type(link) ~= "string" or link == "" then link = nil end
                drops[#drops + 1] = {
                    key = key,
                    itemID = itemID,
                    copy = seen[itemID],
                    playerGUID = WinnerGUID(rows[i]),
                    lootListID = uses[listID] == 1 and listID or nil,
                    link = link,
                }
            end
        end
    end
    return drops
end

local function FindKill(encounterID, killedAt)
    if openKill and openKill.encounterID == encounterID and openKill.killedAt == killedAt then
        return openKill
    end
    for i = 1, #queue do
        local kill = queue[i]
        if kill.encounterID == encounterID and kill.killedAt == killedAt then return kill end
    end
    return nil
end

local function After(delay, fn)
    local token = epoch
    C_Timer.After(delay, function()
        if token ~= epoch or not CouncilOn() then return end
        fn()
    end)
end

local function KillKey(encounterID, killedAt)
    return tostring(encounterID) .. ":" .. tostring(killedAt)
end

-- The event carries an encounter id only. The kill clock is the one this
-- client already stored for that encounter.
local function KilledAtFor(encounterID)
    local kill = lastKill[encounterID]
    if kill then return kill.killedAt end
    -- Loaded from before a reload.
    if openKill and openKill.encounterID == encounterID then
        return openKill.killedAt
    end
    local at
    for i = 1, #queue do
        if queue[i].encounterID == encounterID then at = queue[i].killedAt end
    end
    return at
end

local function EmitHeld(drop)
    if not drop or not drop.playerGUID then return end
    local state = LC.State()
    if not state or state.closed or not state.sessionId then return end
    if not state.drops or not state.drops[drop.key] then return end
    if LCSession.Held(state, drop.key) then return end
    LC.Broadcast({
        kind = "CL_HELD",
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
        dropKey = drop.key,
        playerGUID = drop.playerGUID,
    })
end

local function MatchDrop(have, drops)
    if type(have.lootListID) == "number" then
        for i = 1, #drops do
            if drops[i].lootListID == have.lootListID then return drops[i] end
        end
        return nil
    end
    for i = 1, #drops do
        if drops[i].key == have.key then return drops[i] end
    end
    return nil
end

-- A later read fills a missing winner. It does not add drops and does not
-- replace a GUID that is already recorded. lootListID wins when the drop
-- was numbered from one. itemID plus copy is only the fallback.
local function FillWinners(kill, drops)
    for i = 1, #kill.drops do
        local have = kill.drops[i]
        local fresh = MatchDrop(have, drops)
        if fresh and fresh.playerGUID and not have.playerGUID then
            have.playerGUID = fresh.playerGUID
            if kill == openKill then EmitHeld(have) end
        end
    end
end

local function Rescan(encounterID, killedAt)
    if not AmWriter() then return end
    -- The boss died again since, so the list is the later kill's.
    local latest = lastKill[encounterID]
    if latest and latest.killedAt ~= killedAt then return end
    local kill = FindKill(encounterID, killedAt)
    if not kill then return end
    local raw = ReadDrops(encounterID)
    if not raw or #raw == 0 then return end
    FillWinners(kill, Numbered(KnownRows(raw), encounterID, killedAt))
end

local function RaidGUIDs()
    local out = {}
    for unit in KAUtil.EachGroupUnit() do
        local guid = UnitGUID(unit)
        if type(guid) == "string" and guid ~= "" then out[#out + 1] = guid end
    end
    return out
end

-- Blizzard's yes needs most of the raid to be from the guild and comes from the
-- server. Half of the raid by KART's own count is a guild raid with guests.
local function GuildGroup()
    if IsInGuildGroup() then return true end
    local all, ours = 0, 0
    for unit in KAUtil.EachGroupUnit() do
        all = all + 1
        if UnitIsInMyGuild(unit) then ours = ours + 1 end
    end
    return ours * 2 >= all
end

-- Why the raid leader does not collect this group's council loot, or nil when
-- he does. His own roll and everyone else's pass ask here. The kill asks the
-- same three questions, but takes its time over the guild (TryRead).
local function NotCollected()
    local L = KART.L or {}
    if not IsInRaid() then return L.LC_PASS_NOT_RAID or "raid" end
    if not GuildGroup() then return L.LC_PASS_NOT_GUILD or "guild" end
    if not IsInInstance() then return L.LC_PASS_NOT_INSTANCE or "instance" end
    return nil
end

local function Stage(encounterID, killedAt, rows, place)
    local existing = FindKill(encounterID, killedAt)
    local drops = Numbered(rows, encounterID, killedAt)
    if existing then
        FillWinners(existing, drops)
        return
    end
    if #drops == 0 then return end
    queue[#queue + 1] = {
        encounterID = encounterID,
        killedAt = killedAt,
        drops = drops,
        raid = RaidGUIDs(),
        place = place,
    }
    for i = 1, #RESCAN do
        local delay = RESCAN[i]
        After(delay, function() Rescan(encounterID, killedAt) end)
    end
    LCLoot.Start()
end

-- The chat line of a refused start. key keeps a repeat of the same reason quiet.
local function TellOnce(key, labelKey, ...)
    local label = KART.L and KART.L[labelKey]
    if type(label) ~= "string" or waitTold[key] then return end
    waitTold[key] = true
    print("|cff00ff00KART:|r " .. string.format(label, ...))
end

local function NoteUnclear(ids)
    local label = KART.L and KART.L.LC_UNCLEAR_DROPS
    if type(label) ~= "string" or #ids == 0 then return end
    print("|cff00ff00KART:|r " .. string.format(label, table.concat(ids, ", ")))
end

local function NoteMissing(killKey, count)
    local label = KART.L and KART.L.LC_UNREAD_DROPS
    if type(label) ~= "string" or count == 0 or missingTold[killKey] then return end
    missingTold[killKey] = true
    print("|cff00ff00KART:|r " .. string.format(label, count))
end

-- One line for every kill that opens no session, unlike the waits above.
local function SkipKill(kill)
    if reading == kill then reading = nil end
    local L = KART.L
    if not L or type(L.LC_KILL_SKIPPED) ~= "string" then return end
    print("|cff00ff00KART:|r " .. string.format(L.LC_KILL_SKIPPED, L.LC_PASS_NOT_GUILD))
end

-- The guild answer can lag behind the kill: the server sends it
-- (GUILD_PARTY_STATE_UPDATED, Event.lua:688). Every read asks again until it was
-- yes once, and only the last read drops the kill.
-- The drops are fixed once the kill is staged, so a list has to show the same
-- number of rows twice in a row first. The last read takes what is there.
local function TryRead(kill, attempt)
    local encounterID, killedAt = kill.encounterID, kill.killedAt
    chained[KillKey(encounterID, killedAt)] = nil
    if not CouncilOn() or not AmWriter() then return end
    -- All three questions again: a yes outside is about the next group.
    kill.guild = kill.guild or not NotCollected()
    local last = attempt + 1 >= READS
    local raw = OwnRows(encounterID)
    local settled = #raw == kill.count or last
    kill.count = #raw
    if kill.guild and settled and #raw > 0 then
        local rows, unclear, missing = Classify(raw, last)
        -- A known list is staged once, even when every row is outside the council.
        -- nil means a row is not loaded yet, so the same kill is read again.
        if rows then
            NoteUnclear(unclear)
            NoteMissing(KillKey(encounterID, killedAt), missing)
            -- Before Stage, which can open the session. A list without council
            -- drops is not staged, so a later event may still read it again.
            kill.staged = #rows > 0
            Stage(encounterID, killedAt, rows, kill.place)
            return
        end
    end
    if last then
        if not kill.guild then SkipKill(kill) end
        return
    end
    chained[KillKey(encounterID, killedAt)] = true
    After(math.min(2 + attempt, 4), function() TryRead(kill, attempt + 1) end)
end

-- Boss, raid and difficulty for the loot history. Read at the kill: later the lead may
-- stand outside. The history of every client gets the same words through CL_OPENED.
local function KillPlace(boss)
    local instance, _, difficultyID, difficulty, _, _, _, instanceID = GetInstanceInfo()
    return {
        boss = KAUtil.ReadableString(boss), instance = instance, instanceID = instanceID,
        difficulty = difficulty, difficultyID = difficultyID,
    }
end

local function OnEncounterEnd(encounterID, encounterName, _, _, success)
    warned = false
    if success ~= 1 or type(encounterID) ~= "number" then return end
    -- A late history event of this kill must not land on an earlier kill of
    -- the same boss, which is what LFR after the raid would do.
    reading = nil
    local kill = { encounterID = encounterID, killedAt = GetServerTime() }
    lastKill[encounterID] = kill
    if not AmWriter() or not IsInRaid() or not IsInInstance() then return end
    kill.place = KillPlace(encounterName)
    reading = kill
    TryRead(reading, 0)
end

local function HolderGUID()
    for unit in KAUtil.EachGroupUnit() do
        if UnitIsGroupLeader(unit) then return UnitGUID(unit) end
    end
    return nil
end

-- A secret or a missing token is not passed on to the unit calls.
local function HolderToken(holderGUID)
    if type(holderGUID) ~= "string" or holderGUID == "" then return nil end
    local token = UnitTokenFromGUID(holderGUID)
    if KAUtil.IsSecret(token) or token == nil then return nil end
    return token
end

local function SameInstance(token)
    if not IsInInstance() then return false end
    local _, _, _, mine = UnitPosition("player")
    local _, _, _, theirs = UnitPosition(token)
    if type(mine) ~= "number" or type(theirs) ~= "number" then return false end
    return mine == theirs
end

local function PassReason(holderGUID)
    local L = KART.L or {}
    if not KART_Settings or KART_Settings.lcAutoPass ~= true then return L.LC_PASS_OFF end
    local none = NotCollected()
    if none then return none end
    local token = HolderToken(holderGUID)
    if not token then return L.LC_PASS_HOLDER_UNKNOWN end
    if not UnitIsConnected(token) then return L.LC_PASS_HOLDER_OFFLINE end
    if not SameInstance(token) then return L.LC_PASS_NOT_INSTANCE end
    return nil
end

local function NoteSkip(reason)
    if warned or type(reason) ~= "string" or reason == "" then return end
    warned = true
    local label = KART.L and KART.L.LC_PASS_SKIPPED
    if type(label) ~= "string" then return end
    print("|cff00ff00KART:|r " .. string.format(label, reason))
end

local function ArmLoad(rollID, link)
    if pending[rollID] then return end
    pending[rollID] = true
    local token = epoch
    Item:CreateFromItemLink(link):ContinueOnItemLoad(function()
        -- Still pending while Decide runs, so a link that is loaded and still
        -- unreadable cannot arm the same roll again on this stack.
        if token ~= epoch or not CouncilOn() then
            pending[rollID] = nil
            return
        end
        LCLoot.Decide(rollID)
        pending[rollID] = nil
    end)
end

-- The holder never passes a council item. Everyone else passes only when the
-- item is council loot and every safety check holds. nil waits for the item
-- and writes nothing. false leaves the window alone.
function LCLoot.Decide(rollID)
    if not CouncilOn() then return end
    local link = Rel.RollLink(rollID)
    local could = Rel.CouncilLink(link)
    if could == nil then
        local itemID = KAUtil.ItemID(link)
        if itemID then ArmLoad(rollID, link) end
        return
    end
    if could ~= true then return end
    if UnitIsGroupLeader("player") then
        if NotCollected() then return end
        local _, _, _, _, _, canNeed, canGreed, _, _, _, _, _, canTransmog =
            GetLootRollItemInfo(rollID)
        -- GroupLootFrame.lua:194-198. canTransmog hides Greed, so Greed is
        -- the roll only when that button is the one on screen.
        local rollType
        if canNeed then
            rollType = LOOT_ROLL_TYPE_NEED
        elseif canTransmog then
            rollType = ROLL_TRANSMOG
        elseif canGreed then
            rollType = LOOT_ROLL_TYPE_GREED
        end
        if not rollType then return end
        rolledByMe[rollID] = { roll = rollType, link = link }
        RollOnLoot(rollID, rollType)
        return
    end
    local reason = PassReason(HolderGUID())
    if not reason then
        RollOnLoot(rollID, LOOT_ROLL_TYPE_PASS)
    else
        NoteSkip(reason)
    end
end

local function OnRoll(rollID, rollTime)
    if AmWriter() and reading and not reading.window
        and type(rollTime) == "number" and rollTime > 0 then
        reading.window = true
        local enc, at = reading.encounterID, reading.killedAt
        local delay = rollTime / 1000 + 2
        if delay > WINDOW_CAP then delay = WINDOW_CAP end
        After(delay, function() Rescan(enc, at) end)
    end
    -- Not inside the event: Blizzard's roll frame may hear it after KART, and a
    -- frame that opens for a roll that is already over would stay up.
    After(ROLL_DELAY, function() LCLoot.Decide(rollID) end)
end

-- Need, Greed, or Transmog that this client rolled on this same link. The
-- entry goes away once that confirm is done. CANCEL_LOOT_ROLL drops it too:
-- Blizzard reuses the roll id. The popup stays: hiding it from here taints
-- StaticPopup_CollapseTable while another dialog is open (StaticPopup.lua:74-82).
local function OnConfirm(rollID, rollType)
    local mine = rolledByMe[rollID]
    if type(mine) ~= "table" then return end
    if mine.roll ~= LOOT_ROLL_TYPE_NEED and mine.roll ~= LOOT_ROLL_TYPE_GREED
        and mine.roll ~= ROLL_TRANSMOG then return end
    if rollType ~= mine.roll then return end
    if type(mine.link) ~= "string" or Rel.RollLink(rollID) ~= mine.link then return end
    rolledByMe[rollID] = nil
    -- ConfirmLootRoll is Wiki.lua:3567. pcall is Core/Lua/basic.lua:179.
    pcall(ConfirmLootRoll, rollID, rollType)
end

local function OnCancel(rollID)
    rolledByMe[rollID] = nil
end

-- Session drops have no playerGUID. The winner is the held record in the log.
local function SessionUnread()
    local state = LC.State()
    if not state or state.closed or not state.sessionId then return false end
    if type(state.drops) ~= "table" then return false end
    for key, drop in pairs(state.drops) do
        if type(key) == "string" and type(drop) == "table" and not LCSession.Held(state, key) then
            return true
        end
    end
    return false
end

-- The open session's writer reads from the log. He may have no kill of his own: after
-- a reload openKill is nil, and an officer with the pen never had one.
-- lootListID wins, the same rule as FillWinners. The hold keeps the key
-- stored on the session. A missing id falls back to that key.
local function RereadOpen()
    if not SessionUnread() then return end
    local state = LC.State()
    if state.writer ~= UnitGUID("player") then return end
    if type(state.encounter) ~= "number" or type(state.killedAt) ~= "number" then return end
    -- The boss died again since, so the list is the later kill's.
    local latest = lastKill[state.encounter]
    if latest and latest.killedAt ~= state.killedAt then return end
    local raw = ReadDrops(state.encounter)
    if not raw or #raw == 0 then return end
    local fresh = Numbered(KnownRows(raw), state.encounter, state.killedAt)
    for key, have in pairs(state.drops) do
        if type(key) == "string" and type(have) == "table" and not LCSession.Held(state, key) then
            local probe = have
            if type(have.key) ~= "string" then
                probe = { key = key, lootListID = have.lootListID }
            end
            local match = MatchDrop(probe, fresh)
            if match and match.playerGUID then
                EmitHeld({ key = key, playerGUID = match.playerGUID })
            end
        end
    end
end

-- An event on a kill that is not staged yet. While the ENCOUNTER_END chain
-- still rereads, the event does nothing: only the chain stages, so a list
-- that is still growing is not staged half. A chain that already ended is
-- started again.
local function ReadUnstaged(encounterID, killedAt)
    if chained[KillKey(encounterID, killedAt)] then return end
    -- Any other kill is staged, was opened before, or is not the council's.
    if reading and reading.killedAt == killedAt and not reading.staged then TryRead(reading, 0) end
end

-- Both list events. The one for a single drop reads the whole list too: one row
-- alone does not say which copy of an item it is.
local function OnHistory(encounterID)
    if not AmWriter() then return end
    encounterID = PlainNumber(encounterID)
    if not encounterID then return end
    local killedAt = KilledAtFor(encounterID)
    if not killedAt then return end
    if FindKill(encounterID, killedAt) then
        Rescan(encounterID, killedAt)
        return
    end
    ReadUnstaged(encounterID, killedAt)
end

-- A list event. Its boss does not matter: the read is of the open session's list.
local function ReadForOpen(encounterID)
    if PlainNumber(encounterID) then RereadOpen() end
end

local function StartSoon(delay)
    if #queue == 0 then return end
    After(delay, function() LCLoot.Start() end)
end

local function OnEvent(_, event, ...)
    if event == "ENCOUNTER_END" or event == "START_LOOT_ROLL" then
        local test = KART.LCTest
        if test and test.Abort then test.Abort() end
    end
    if not CouncilOn() then return end
    if event == "ENCOUNTER_START" then
        OnEncounterStart(...)
    elseif event == "ENCOUNTER_END" then
        OnEncounterEnd(...)
    elseif event == "START_LOOT_ROLL" then
        OnRoll(...)
    elseif event == "CONFIRM_LOOT_ROLL" then
        OnConfirm(...)
    elseif event == "CANCEL_LOOT_ROLL" then
        OnCancel(...)
    elseif event == "LOOT_HISTORY_UPDATE_DROP" or event == "LOOT_HISTORY_UPDATE_ENCOUNTER" then
        OnHistory(...)
        ReadForOpen(...)
    elseif event == "BAG_UPDATE_DELAYED" then
        LCLoot.ReportSoon()
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED"
        or event == "GUILD_PARTY_STATE_UPDATED" then
        -- The writer of the open session left, the lead came back, or the server
        -- answered whether this is a guild group.
        StartSoon(1)
    end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", OnEvent)

-- GROUP_ROSTER_UPDATE is Event.lua:669, GUILD_PARTY_STATE_UPDATED is Event.lua:688,
-- PARTY_LEADER_CHANGED is Event.lua:1022, BAG_UPDATE_DELAYED is Event.lua:141.
local LOOT_EVENTS = {
    "ENCOUNTER_START", "ENCOUNTER_END", "START_LOOT_ROLL", "CONFIRM_LOOT_ROLL", "CANCEL_LOOT_ROLL",
    "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "GUILD_PARTY_STATE_UPDATED",
    "BAG_UPDATE_DELAYED",
}
-- Event.lua:914-915. RegisterEvent throws on a name this client does not know,
-- so each new name is its own pcall. The events above stay plain.
local HISTORY_EVENTS = { "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_UPDATE_ENCOUNTER" }

local function BindHistory(on)
    for i = 1, #HISTORY_EVENTS do
        local name = HISTORY_EVENTS[i]
        if on then
            pcall(frame.RegisterEvent, frame, name)
        else
            pcall(frame.UnregisterEvent, frame, name)
        end
    end
end

-- Blizzard's loot window opens by itself on this event and covers the council
-- windows (Blizzard_FrameXML/Mainline/LootHistory.lua:364). While the council is
-- on it does not open by itself. An event another addon already took
-- is left alone and not handed back.
local AUTO_OPEN = "LOOT_HISTORY_GO_TO_ENCOUNTER"
local tookAutoOpen = false

local function HoldBlizzardWindow(on)
    local window = GroupLootHistoryFrame
    if not window then return end
    if on and window:IsEventRegistered(AUTO_OPEN) then
        window:UnregisterEvent(AUTO_OPEN)
        tookAutoOpen = true
    elseif not on and tookAutoOpen then
        window:RegisterEvent(AUTO_OPEN)
        tookAutoOpen = false
    end
end

function LCLoot.Bind(on)
    for i = 1, #LOOT_EVENTS do
        if on then
            frame:RegisterEvent(LOOT_EVENTS[i])
        else
            frame:UnregisterEvent(LOOT_EVENTS[i])
        end
    end
    BindHistory(on)
    HoldBlizzardWindow(on)
end

local function Prune()
    local now = GetServerTime()
    local alive = {}
    for i = 1, #queue do
        local kill = queue[i]
        if now < kill.killedAt + TTL then alive[#alive + 1] = kill end
    end
    queue = alive
end

-- The open session that keeps the next kill waiting. Only its writer can end
-- it, so one whose writer has left the group keeps nothing waiting. An officer
-- who holds the pen and is still here does.
local function OpenSession()
    local state = LC.State()
    if not state or not state.sessionId or state.closed then return nil end
    if state.writer and not LC.InGroup(state.writer) then return nil end
    return state
end

function LCLoot.Queue()
    Prune()
    local out = {}
    for i = 1, #queue do
        local kill = queue[i]
        local keys = {}
        for j = 1, #kill.drops do keys[j] = kill.drops[j].key end
        out[i] = { encounterID = kill.encounterID, killedAt = kill.killedAt, drops = keys }
    end
    return out
end

-- One number per player who was in the raid at the kill. math.random(m, n)
-- is Core/Lua/math.lua:244. A GUID that was not in that raid has no row.
local function DrawLots(kill)
    local lots = {}
    local raid = kill.raid or {}
    for i = 1, #kill.drops do
        local key = kill.drops[i].key
        if type(key) == "string" then
            local row = {}
            for g = 1, #raid do
                local guid = raid[g]
                if type(guid) == "string" and guid ~= "" then
                    row[guid] = math.random(1, 100)
                end
            end
            lots[key] = row
        end
    end
    return lots
end

-- AceComm-3.0.lua:95. One addon chunk is 255 bytes. Larger opens leave the
-- lots table for the following CL_LOTS.
local CHUNK = 255

local function Opened(kill, drops, lots)
    return {
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = "e" .. kill.encounterID .. "t" .. kill.killedAt,
        encounter = kill.encounterID,
        killedAt = kill.killedAt,
        drops = drops,
        raid = kill.raid or {},
        writer = UnitGUID("player"),
        sheetHash = LC.SheetHash and LC.SheetHash() or nil,
        lots = lots,
        place = kill.place,
    }
end

local function OpenFits(body, author)
    local ok, text = pcall(LC.Encode, "CL_OPENED", body, author, nil)
    return ok and type(text) == "string" and #text <= CHUNK
end

-- True when the oldest waiting kill may open now. Otherwise one chat line says
-- what it waits for: there is no button, so a silent wait looks like lost loot.
local function MayStart()
    local open = OpenSession()
    if open then
        TellOnce("session", "LC_WAIT_SESSION", (LC.PersonName(open.writer):gsub("|", "||")))
        return false
    end
    if not IsInRaid() then
        TellOnce("raid", "LC_WAIT_GROUP", KART.L.LC_PASS_NOT_RAID)
        return false
    end
    -- The kill was the guild raid's when it was read. Outside an instance the raid
    -- may still hand out what it already collected; inside one, this can be LFR.
    local why = IsInInstance() and NotCollected()
    if why then
        TellOnce("group", "LC_WAIT_GROUP", why)
        return false
    end
    -- No readable leader is a roster that is still loading. Its event tries again.
    if not LC.Writer() then return false end
    if not AmWriter() then
        TellOnce("lead", "LC_WAIT_LEAD", (LC.LeaderName():gsub("|", "||")))
        return false
    end
    return true
end

-- A session opened under the chat lock is lost to the raid when the leader
-- reloads before the lock ends, so the kill stays in the saved queue until then.
-- The lock can end without an event, so one timer asks again.
local function Locked()
    if not KASC.CommsRestricted() then return false end
    if lockTimer then return true end
    lockTimer = true
    C_Timer.After(2, function()
        lockTimer = false
        LCLoot.Start()
    end)
    return true
end

-- The open itself, for a kill of the queue and for the raid leader's bags.
local function Open(kill)
    openKill = kill
    local drops = {}
    for i = 1, #kill.drops do
        local src = kill.drops[i]
        local row = { itemID = src.itemID, copy = src.copy }
        if type(src.lootListID) == "number" then row.lootListID = src.lootListID end
        if type(src.link) == "string" and src.link ~= "" then row.link = src.link end
        drops[i] = row
    end
    local me = UnitGUID("player")
    local lots = DrawLots(kill)
    local body = Opened(kill, drops, lots)
    local inline = OpenFits(body, me)
    if not inline then body.lots = nil end
    local ok, why = LC.Broadcast(body)
    if not ok then
        openKill = nil
        return false, why
    end
    waitTold = {}
    if not inline then
        local state = LC.State()
        LC.Broadcast({
            kind = "CL_LOTS",
            logNo = (state and state.logNo or 0) + 1,
            generation = state and state.generation or 1,
            sessionId = state and state.sessionId or body.sessionId,
            lots = lots,
        })
    end
    for i = 1, #kill.drops do EmitHeld(kill.drops[i]) end
    -- A roll that ended while someone else led the raid is only in the list.
    RereadOpen()
    return true
end

-- Opens the oldest living kill. Every way to a session comes through here: a
-- kill that was just staged, a session that ended, a login or reload with a
-- waiting kill, and a roster or lead change while one waits. A failed open puts
-- the kill back. The raid list is the one stored when the kill was read.
function LCLoot.Start()
    if not CouncilOn() then return false end
    -- The solo test ends its own session through the same log.
    local test = KART.LCTest
    if test and test.Active and test.Active() then return false end
    Prune()
    if #queue == 0 or not MayStart() or Locked() then return false end
    local kill = table.remove(queue, 1)
    local ok, why = Open(kill)
    if not ok then
        table.insert(queue, 1, kill)
        TellOnce("failed", "LC_WAIT_FAILED", tostring(why))
    end
    return ok
end

function LCLoot.Reset()
    epoch = epoch + 1
    queue = {}
    openKill = nil
    warned = false
    pending = {}
    rolledByMe = {}
    reading = nil
    lastKill = {}
    atPull = {}
    chained = {}
    missingTold = {}
    waitTold = {}
    gearWired = {}
    reported = {}
    if Rel.Reset then Rel.Reset() end
end

local function CopyDrops(src)
    local drops = {}
    if type(src) ~= "table" then return drops end
    for i = 1, #src do
        local drop = src[i]
        if type(drop) == "table" then
            local link = drop.link
            if type(link) ~= "string" or link == "" then link = nil end
            drops[#drops + 1] = {
                key = drop.key,
                itemID = drop.itemID,
                copy = drop.copy,
                playerGUID = drop.playerGUID,
                lootListID = drop.lootListID,
                link = link,
            }
        end
    end
    return drops
end

local function CopyRaid(src)
    local raid = {}
    if type(src) ~= "table" then return raid end
    for i = 1, #src do raid[i] = src[i] end
    return raid
end

local function CopyKill(kill)
    return {
        encounterID = kill.encounterID,
        killedAt = kill.killedAt,
        drops = CopyDrops(kill.drops),
        raid = CopyRaid(kill.raid),
        place = kill.place,
    }
end

-- The waiting kills only. The open session lives in the log.
function LCLoot.Export()
    local out = {}
    for i = 1, #queue do out[i] = CopyKill(queue[i]) end
    return out
end

function LCLoot.Install(rows)
    queue = {}
    if type(rows) ~= "table" then return end
    for i = 1, #rows do
        local kill = rows[i]
        if type(kill) == "table" and type(kill.killedAt) == "number"
            and type(kill.encounterID) == "number" then
            queue[#queue + 1] = CopyKill(kill)
        end
    end
end

local function MissingWinner(kill)
    local drops = kill and kill.drops
    if type(drops) ~= "table" then return false end
    for i = 1, #drops do
        local drop = drops[i]
        if type(drop) == "table" and not drop.playerGUID then return true end
    end
    return false
end

-- The drops this client can still tell the writer about, in a fixed order. Only the one
-- who rolled for the raid is asked: the raid leader who opened the session, or the one now.
local function Unreported()
    local out = {}
    local state = LC.State()
    if not CouncilOn() or not state or state.closed or not state.sessionId or state.test then return out end
    local me = UnitGUID("player")
    local first = state.log[1]
    if not UnitIsGroupLeader("player") and not (first and first.writer == me) then return out end
    for key, drop in pairs(state.drops) do
        local hold = LCSession.Held(state, key)
        if not reported[key] and (not hold or hold.playerGUID == me and not hold.deadline) then
            out[#out + 1] = drop
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

-- One timer for every kill that still has no winner. Not the {3, 8, 20} series.
-- LC.Load calls this after the session and the queue are both in place.
-- The bags are read after the same pause, and by whoever holds the copies.
-- A waiting kill opens after the same pause: at login the roster is not in yet.
function LCLoot.ArmReloadRead()
    StartSoon(3)
    if not CouncilOn() then return end
    local waiting = #Unreported() > 0
    for i = 1, #queue do
        waiting = waiting or AmWriter() and MissingWinner(queue[i])
    end
    local state = LC.State()
    local mine = state and state.writer == UnitGUID("player") and SessionUnread()
    if not waiting and not mine then return end
    After(3, function()
        for i = 1, #queue do
            local kill = queue[i]
            if MissingWinner(kill) then Rescan(kill.encounterID, kill.killedAt) end
        end
        RereadOpen()
        LCLoot.ReportHeld()
    end)
end

-- Constants.lua.annotated.lua:153-172. The harness has no INVSLOT_* globals.
-- Tier is head, shoulder, chest, legs, hands. Gear is those slots plus the
-- equip slots of the drops. Finger, trinket and weapon read both slots.
local TIER_SLOTS = { 1, 3, 5, 7, 10 }
local EQUIP_SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_SHIELD = { 17 },
    -- Slot 18 left in 6.0. KART 3.x already read bows, guns, crossbows and wands from 16.
    INVTYPE_RANGED = { 16 },
    INVTYPE_RANGEDRIGHT = { 16 },
}

-- ItemDocumentation.lua:251. The fourth return is itemEquipLoc.
-- The panel reads the worn links of these slots. It does not send them again.
function LCLoot.EquipSlots(itemID)
    if type(itemID) ~= "number" then return nil end
    if not C_Item or not C_Item.GetItemInfoInstant then return nil end
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(itemID)
    if type(equipLoc) ~= "string" then return nil end
    return EQUIP_SLOTS[equipLoc]
end

local function MarkSlots(seen, list)
    if not list then return end
    for i = 1, #list do seen[list[i]] = true end
end

local function GearSlots(state)
    local seen = {}
    MarkSlots(seen, TIER_SLOTS)
    if not state or type(state.drops) ~= "table" then return seen end
    if not C_Item or not C_Item.GetItemInfoInstant then return seen end
    for _, drop in pairs(state.drops) do
        if type(drop) == "table" and type(drop.itemID) == "number" then
            -- ItemDocumentation.lua:251. The fourth return is itemEquipLoc.
            local _, _, _, equipLoc = C_Item.GetItemInfoInstant(drop.itemID)
            if type(equipLoc) == "string" then MarkSlots(seen, EQUIP_SLOTS[equipLoc]) end
        end
    end
    return seen
end

local function WornLinks(seen)
    local gear = {}
    if not GetInventoryItemLink then return gear end
    for slot in pairs(seen) do
        -- Wiki.lua:5076.
        local link = GetInventoryItemLink("player", slot)
        if type(link) == "string" and link ~= "" then gear[slot] = link end
    end
    return gear
end

local function TierLinks(gear)
    local tier = {}
    for i = 1, #TIER_SLOTS do
        local slot = TIER_SLOTS[i]
        if gear[slot] then tier[slot] = gear[slot] end
    end
    return tier
end

-- SpecializationInfoDocumentation.lua:80 and :100. Absent API leaves spec empty.
local function ReadSpec()
    local api = C_SpecializationInfo
    if not api or not api.GetSpecialization or not api.GetSpecializationInfo then return nil end
    local index = api.GetSpecialization()
    if type(index) ~= "number" then return nil end
    local specID = api.GetSpecializationInfo(index)
    if type(specID) ~= "number" or specID == 0 then return nil end
    return specID
end

local function GearEvent(state, senderNo)
    local gear = WornLinks(GearSlots(state))
    return {
        kind = "CL_GEAR",
        senderNo = senderNo,
        spec = ReadSpec(),
        tier = TierLinks(gear),
        gear = gear,
    }
end

-- Once per open, from every client who applied it. Sim stays empty until a
-- number is already on hand. No Droptimizer file and no extra channel.
-- A restriction keeps the local row and does not count as sent.
function LCLoot.SendGear()
    -- Same snapshot as a real open. The test loopback is the wire, so AceComm stays quiet.
    if not CouncilOn() and not TestDriving() then return false end
    local state = LC.State()
    if not state or state.closed or not state.sessionId then return false end
    local restricted = KASC.CommsRestricted()
    local ok = LC.SendFree(GearEvent(state, 1))
    if ok and not restricted then gearWired[state.sessionId] = true end
    return ok
end

-- The writer who opened during a restriction. The click sends the snapshot
-- that never left. A later senderNo wins over the local row from that open.
function LCLoot.EnsureGear()
    if not CouncilOn() or KASC.CommsRestricted() then return false end
    local state = LC.State()
    local me = UnitGUID("player")
    if not state or state.closed or not state.sessionId or state.writer ~= me then return false end
    if gearWired[state.sessionId] then return false end
    local row = state.loadouts and state.loadouts[me]
    local no = 1
    if type(row) == "table" and type(row.senderNo) == "number" and row.senderNo >= 1 then
        no = row.senderNo + 1
    end
    local ok = LC.SendFree(GearEvent(state, no))
    if ok then gearWired[state.sessionId] = true end
    return ok
end

-- A test session keeps its copies on LCTest. Every other session reads the bags.
local function TestRows()
    local state = LC.State()
    if type(state) ~= "table" or state.test ~= true then return nil end
    local test = KART.LCTest
    local rows = test and test.Copies and test.Copies()
    if type(rows) ~= "table" then return nil end
    return rows
end

local function BagCount(bag)
    local rows = TestRows()
    if rows then
        if bag == 0 then return #rows end
        return 0
    end
    if not C_Container or not C_Container.GetContainerNumSlots then return nil end
    return C_Container.GetContainerNumSlots(bag) -- ContainerDocumentation.lua:121
end

local function BagLink(bag, slot)
    local rows = TestRows()
    if rows then
        local row = bag == 0 and rows[slot]
        if type(row) ~= "table" then return nil end
        return row.link
    end
    if not C_Container or not C_Container.GetContainerItemLink then return nil end
    return C_Container.GetContainerItemLink(bag, slot) -- :81
end

local function Tradable(bag, slot)
    local trade = KART.LCTrade
    return trade ~= nil and trade.CanTrade ~= nil and trade.CanTrade(bag, slot) == true
end

-- Why /kart loot opens nothing now, or nil. No guild question: the raid leader asks for it.
function LCLoot.BagsRefusal()
    local L = KART.L
    if not CouncilOn() then return L.LC_COUNCIL_OFF end
    if not IsInRaid() or not AmWriter() then return L.LC_LOOT_LEAD end
    if OpenSession() then return L.LC_LOOT_SESSION end
    -- Its session has the same items.
    if reading and chained[KillKey(reading.encounterID, reading.killedAt)] then return L.LC_LOOT_COMING end
    if KASC.CommsRestricted() then return L.LC_LOOT_LOCKED end
    return nil
end

-- What a kill would have collected, from the own bags, without the items of an award that
-- still waits for its trade.
function LCLoot.BagItems()
    local waiting, out = KART.LCTrade.WaitingSlots(), {}
    for bag = 0, 4 do
        for slot = 1, BagCount(bag) or 0 do
            local link = BagLink(bag, slot)
            if not waiting[bag * 1000 + slot] and Rel.CouncilLink(link) and Tradable(bag, slot) then
                out[#out + 1] = { link = link }
            end
        end
    end
    return out
end

-- An ordinary session of encounter 0, held by whoever opens it.
function LCLoot.OpenBags(items)
    local listed, now = {}, GetServerTime()
    for i = 1, #items do listed[i] = { itemHyperlink = items[i].link } end
    local drops = Numbered(listed, 0, now)
    for i = 1, #drops do drops[i].playerGUID = UnitGUID("player") end
    return Open({ encounterID = 0, killedAt = now, drops = drops, raid = RaidGUIDs() })
end

local function OtherDrop(link, drops)
    for _, drop in pairs(drops) do
        if KAUtil.SameItem(link, drop.link) then return true end
    end
    return false
end

-- The order in which a drop's copy is looked for. "exact" is the drop's own link and can still
-- be traded. "other" is another variant of the item that can: nobody has compared the link of the
-- loot list with the bag link in the client yet (the roll link matches, by RC's log), and a copy
-- no drop of the session matches is most likely this one. "bound" is the own link that can no
-- longer be traded, an old copy or a late one. It is only shown, never traded.
-- Several drops go through it pass by pass, so no drop takes the exact copy of another.
LCLoot.BAG_PASSES = { "exact", "other", "bound" }

-- One pass, or all of them without `pass`. `used` is keyed by bag * 1000 + slot so two
-- identical drops do not share one bag slot. `drops` are the drops whose variants "other"
-- leaves alone.
function LCLoot.FindBag(itemID, want, used, drops, pass)
    if not pass then
        for i = 1, #LCLoot.BAG_PASSES do
            local bag, slot = LCLoot.FindBag(itemID, want, used, drops, LCLoot.BAG_PASSES[i])
            if bag then return bag, slot end
        end
        return nil
    end
    -- Enum.BagIndex Backpack = 0 through Bag_4 = 4 (Enum.lua:633-637).
    for bag = 0, 4 do
        for slot = 1, BagCount(bag) or 0 do
            local id = bag * 1000 + slot
            local link = not (used and used[id]) and BagLink(bag, slot)
            if link and KAUtil.ItemID(link) == itemID then
                local fits
                if pass == "other" then
                    fits = not OtherDrop(link, drops or {})
                else
                    fits = KAUtil.SameItem(link, want)
                end
                if fits and Tradable(bag, slot) == (pass ~= "bound") then
                    if used then used[id] = true end
                    return bag, slot
                end
            end
        end
    end
    return nil
end

-- The holder reports the copy in their own bags, with its trade time. Confirming a roll
-- does not send this. History still writes the first hold when it already knows a winner.
-- A copy that cannot be traded is an old one and says nothing about this drop.
function LCLoot.ReportSelf(dropKey)
    if not CouncilOn() or not LC.SendReport then return false end
    local state = LC.State()
    local drop = state and state.drops and state.drops[dropKey]
    if type(drop) ~= "table" or type(drop.itemID) ~= "number" then return false end
    local bag, slot = LCLoot.FindBag(drop.itemID, drop.link, nil, state.drops)
    if not bag or not Tradable(bag, slot) then return false end
    return LC.SendReport({
        dropKey = dropKey,
        playerGUID = UnitGUID("player"),
        reading = KART.LCTrade.TradeReading(bag, slot),
    })
end

-- Sends what the log does not know yet about the copies in the own bags. It runs when a
-- session opens, a hold arrives, the bags change, the chat lock ends and once after a
-- reload. Every drop is sent once; under the chat lock nothing is.
function LCLoot.ReportHeld()
    local open = Unreported()
    if #open == 0 then return end
    local state = LC.State()
    -- Without a hold in the log only the exact copy counts: another variant may be from
    -- anywhere. Two equal drops and one copy do not say which of them it is, so both wait.
    local used, found, short = {}, {}, {}
    -- A copy of a drop he already holds is that drop, until he hands it over.
    local me, gone = UnitGUID("player"), state.tradeHanded or {}
    for key, drop in pairs(state.drops) do
        local hold = LCSession.Held(state, key)
        if hold and hold.playerGUID == me and not gone[key] then
            LCLoot.FindBag(drop.itemID, drop.link, used, nil, "exact")
        end
    end
    for i = 1, #open do
        local drop = open[i]
        if not LCSession.Held(state, drop.key) then
            found[i] = LCLoot.FindBag(drop.itemID, drop.link, used, nil, "exact") ~= nil
            if not found[i] then short[#short + 1] = drop end
        end
    end
    for i = 1, #open do
        local drop = open[i]
        if found[i] == nil or found[i] and not OtherDrop(drop.link, short) then
            if LCLoot.ReportSelf(drop.key) then reported[drop.key] = true end
        end
    end
end

-- One second later, so items and list events that arrive together are one report, and
-- the loot list, which names the winner of each copy, is read first.
function LCLoot.ReportSoon()
    if reportTimer or #Unreported() == 0 then return end
    reportTimer = true
    C_Timer.After(1, function()
        reportTimer = false
        LCLoot.ReportHeld()
    end)
end

-- Comms calls this after an ordered event is applied and sent.
function LCLoot.OnOrdered(kind)
    if kind == "CL_WRITER" then RereadOpen() end
    if kind == "CL_OPENED" or kind == "CL_HELD" then LCLoot.ReportSoon() end
end

-- The bags do not change again just because the chat opens.
KASC:WhenChatOpens(function() LCLoot.ReportSoon() end)

if LC.SyncBound then LC.SyncBound() end
