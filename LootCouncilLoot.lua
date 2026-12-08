local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCLoot = KART.LCLoot or {}
local LCLoot = KART.LCLoot
local LC = KART.LC
local LCSession = KART.LCSession
local Rel = KART.LCRelevance
local KAUtil = LibStub("KAUtil-1.0")

-- The kill's drop list, the queue, and the Blizzard roll.
-- ENCOUNTER_END on a kill reads C_LootHistory. The distributor numbers council
-- drops and queues the kill. Nothing here opens a session by itself.
-- START_LOOT_ROLL never opens one. The item holder rolls Need, or Greed when
-- Need is refused, and never Pass. Everyone else passes only when every safety
-- check holds. One line names the reason, once per kill.
-- No visible frame. The listener is registered at load and returns while the
-- council switch is off, before any roll, council event, or timer.

local TTL = 3 * 3600
local READS = 8
local RESCAN = { 3, 8, 20 }

local queue = {}
local openKill
local epoch = 0
local warned = false
local pending = {}

local function CouncilOn()
    return KART_Settings and KART_Settings.kartCouncilActive == true
end

local function AmWriter()
    return LC.Writer and LC.Writer() == UnitGUID("player")
end

local function ItemID(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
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

-- nil means at least one row is not loaded yet, so the list is not numbered.
-- An empty array means the list is known and has no council drops.
local function CouncilRows(raw)
    local rows = {}
    for i = 1, #raw do
        local take = Rel.CouncilLink(raw[i] and raw[i].itemHyperlink)
        if take == nil then return nil end
        if take then rows[#rows + 1] = raw[i] end
    end
    return rows
end

local function Numbered(rows, encounterID, killedAt)
    local seen, drops = {}, {}
    for i = 1, #rows do
        local itemID = ItemID(rows[i].itemHyperlink)
        if itemID then
            seen[itemID] = (seen[itemID] or 0) + 1
            local key = LCSession.DropKey(itemID, seen[itemID], encounterID, killedAt)
            if key then
                drops[#drops + 1] = {
                    key = key,
                    itemID = itemID,
                    copy = seen[itemID],
                    playerGUID = WinnerGUID(rows[i]),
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

-- A later read fills a missing winner. It does not add drops and does not
-- replace a GUID that is already recorded.
local function FillWinners(kill, drops)
    local byKey = {}
    for i = 1, #drops do byKey[drops[i].key] = drops[i] end
    for i = 1, #kill.drops do
        local have = kill.drops[i]
        local fresh = byKey[have.key]
        if fresh and fresh.playerGUID and not have.playerGUID then
            have.playerGUID = fresh.playerGUID
            if kill == openKill then EmitHeld(have) end
        end
    end
end

local function Rescan(encounterID, killedAt)
    if not AmWriter() then return end
    local kill = FindKill(encounterID, killedAt)
    if not kill then return end
    local raw = ReadDrops(encounterID)
    if not raw or #raw == 0 then return end
    local rows = CouncilRows(raw)
    if not rows then return end
    FillWinners(kill, Numbered(rows, encounterID, killedAt))
end

local function Stage(encounterID, killedAt, rows)
    local existing = FindKill(encounterID, killedAt)
    local drops = Numbered(rows, encounterID, killedAt)
    if existing then
        FillWinners(existing, drops)
        return
    end
    if #drops == 0 then return end
    queue[#queue + 1] = { encounterID = encounterID, killedAt = killedAt, drops = drops }
    for i = 1, #RESCAN do
        local delay = RESCAN[i]
        After(delay, function() Rescan(encounterID, killedAt) end)
    end
end

local function TryRead(encounterID, killedAt, attempt)
    if not CouncilOn() or not AmWriter() then return end
    local raw = ReadDrops(encounterID)
    if raw and #raw > 0 then
        local rows = CouncilRows(raw)
        -- A known list is staged once, even when every row is outside the council.
        -- nil means a row is not loaded yet, so the same kill is read again.
        if rows then
            Stage(encounterID, killedAt, rows)
            return
        end
    end
    local nextAttempt = attempt + 1
    if nextAttempt >= READS then return end
    After(math.min(1 + nextAttempt, 4), function()
        TryRead(encounterID, killedAt, nextAttempt)
    end)
end

local function OnEncounterEnd(encounterID, _, _, _, success)
    warned = false
    if success ~= 1 or type(encounterID) ~= "number" then return end
    if not AmWriter() then return end
    TryRead(encounterID, GetServerTime(), 0)
end

local function HolderGUID()
    for unit in KAUtil.EachGroupUnit() do
        if UnitIsGroupLeader(unit) then return UnitGUID(unit) end
    end
    return nil
end

local function SameInstance(holderGUID)
    if not IsInInstance() then return false end
    local token = holderGUID and UnitTokenFromGUID(holderGUID) or nil
    if not token then return false end
    local _, _, _, mine = UnitPosition("player")
    local _, _, _, theirs = UnitPosition(token)
    if type(mine) ~= "number" or type(theirs) ~= "number" then return false end
    return mine == theirs
end

local function PassReason(holderGUID)
    if not KART_Settings or KART_Settings.lcAutoPass ~= true then return "auto-pass is off" end
    if not IsInGuildGroup() then return "this is not a guild group" end
    local token = holderGUID and UnitTokenFromGUID(holderGUID) or nil
    if not token or not UnitIsConnected(token) then return "the item holder is offline" end
    if not SameInstance(holderGUID) then return "not in the same instance" end
    return nil
end

local function NoteSkip(reason)
    if warned or not reason then return end
    warned = true
    print("|cff00ff00KART:|r not auto-passing: " .. reason)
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
    local link = GetLootRollItemLink(rollID)
    local could = Rel.CouncilLink(link)
    if could == nil then
        local itemID = ItemID(link)
        if itemID then ArmLoad(rollID, link) end
        return
    end
    if could ~= true then return end
    if UnitIsGroupLeader("player") then
        local _, _, _, _, _, canNeed, canGreed = GetLootRollItemInfo(rollID)
        if canNeed then
            RollOnLoot(rollID, LOOT_ROLL_TYPE_NEED)
        elseif canGreed then
            RollOnLoot(rollID, LOOT_ROLL_TYPE_GREED)
        end
        return
    end
    local reason = PassReason(HolderGUID())
    if not reason then
        RollOnLoot(rollID, LOOT_ROLL_TYPE_PASS)
    else
        NoteSkip(reason)
    end
    Rel.MaybeAnswer(link)
end

local function OnRoll(rollID)
    LCLoot.Decide(rollID)
end

local function OnEvent(_, event, ...)
    if not CouncilOn() then return end
    if event == "ENCOUNTER_END" then
        OnEncounterEnd(...)
    elseif event == "START_LOOT_ROLL" then
        OnRoll(...)
    end
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", OnEvent)
frame:RegisterEvent("ENCOUNTER_END")
frame:RegisterEvent("START_LOOT_ROLL")

local function Prune()
    local now = GetServerTime()
    local alive = {}
    for i = 1, #queue do
        local kill = queue[i]
        if now < kill.killedAt + TTL then alive[#alive + 1] = kill end
    end
    queue = alive
end

local function SessionOpen()
    local state = LC.State()
    return (state and state.sessionId and not state.closed) and true or false
end

local function RaidGUIDs()
    local out = {}
    for unit in KAUtil.EachGroupUnit() do
        local guid = UnitGUID(unit)
        if type(guid) == "string" and guid ~= "" then out[#out + 1] = guid end
    end
    return out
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

-- Takes the oldest living kill. Refuses while a session is open. A failed
-- open puts that kill back. CL_ENDED does not start the next one.
function LCLoot.Start()
    if not CouncilOn() or not AmWriter() then return false end
    Prune()
    if SessionOpen() then return false end
    local kill = table.remove(queue, 1)
    if not kill then return false end
    openKill = kill
    local drops = {}
    for i = 1, #kill.drops do
        drops[i] = { itemID = kill.drops[i].itemID, copy = kill.drops[i].copy }
    end
    local me = UnitGUID("player")
    local ok = LC.Broadcast({
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = "e" .. kill.encounterID .. "t" .. kill.killedAt,
        encounter = kill.encounterID,
        killedAt = kill.killedAt,
        drops = drops,
        raid = RaidGUIDs(),
        writer = me,
    })
    if not ok then
        table.insert(queue, 1, kill)
        openKill = nil
        return false
    end
    for i = 1, #kill.drops do EmitHeld(kill.drops[i]) end
    return true
end

function LCLoot.Reset()
    epoch = epoch + 1
    queue = {}
    openKill = nil
    warned = false
    pending = {}
end
