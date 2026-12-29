local KASC = LibStub("KASC-1.0")
KASC:Init("KART")

local savedKart = _G.KART
local savedHistory = _G.KART_LootHistory
local savedEpoch = _G.KART_LootHistoryEpoch
local savedCouncil = _G.RCLootCouncil
local savedMl = _G.RCLootCouncilML

local KART = {}
_G.KART = KART
KART.UnitLeads = function(unit) return UnitIsGroupLeader(unit) end
KART.UnitAssists = function(unit) return UnitIsGroupAssistant(unit) end

local chunk = assert(loadstring(assert(io.open("LootHistory.lua", "r")):read("*a"), "@LootHistory.lua"))
chunk("KeineAhnungRaidTools", KART)
local rcChunk = assert(loadstring(assert(io.open("LootHistoryRC.lua", "r")):read("*a"), "@LootHistoryRC.lua"))
rcChunk("KeineAhnungRaidTools", KART)
local LH = KART.LH

local rosterBefore = KARTTEST.SnapshotRoster()
local activeBefore = KARTTEST.activeUnit

-- Later files replace the transport. RaidSim's sender errors when no client is active, and
-- ChatThrottleLib swallows that, so a send looks successful and never reaches KARTTEST.sent.
-- This file is single-client: put the recording stub back, open the restriction gate, and
-- give the throttle budget room because nothing here despools a queue.
local sendBefore = _G.C_ChatInfo.SendAddonMessage
_G.C_ChatInfo.SendAddonMessage = function(prefix, msg, channel, target)
    KARTTEST.sent[#KARTTEST.sent + 1] = { prefix = prefix, msg = msg, channel = channel, target = target }
    return 0
end
KARTTEST.SetRestriction(1, 0)
KARTTEST.SetRestriction(2, 0)
ChatThrottleLib.avail = 999999
ChatThrottleLib.bQueueing = false

local function SentWith(prefix)
    local hits = {}
    for _, sent in ipairs(KARTTEST.sent) do
        if type(sent.msg) == "string" and string.find(sent.msg, prefix, 1, true) then
            hits[#hits + 1] = sent
        end
    end
    return hits
end

local function Ctx(name)
    return { sender = name .. "-TarrenMill", shortName = name }
end

local function SeedRow(id, epoch, winner)
    return LH.EncodeRow({
        id = id, epoch = epoch, time = 1787097600 + 20, dateStr = "2026/09/22",
        item = "item:" .. id, winner = winner,
        reason = "Mainspec", boss = "Vorasius", difficulty = "Mythic", difficultyID = 16,
        instance = "The Voidspire", instanceID = 2912, session = 1,
    })
end

-- Store and codec ------------------------------------------------------------------------
_G.KART_LootHistory = nil
_G.KART_LootHistoryEpoch = nil
local history, epoch = LH.EnsureStore()
T.eq(type(history), "table", "missing history becomes a table")
T.eq(epoch, 1, "missing epoch becomes 1")
_G.KART_LootHistory = "bad"
_G.KART_LootHistoryEpoch = "bad"
history, epoch = LH.EnsureStore()
T.eq(type(history), "table", "a non-table history is replaced")
T.eq(epoch, 1, "a non-number epoch is replaced")

local row = {
    id = "10-001", epoch = 1, time = 10, item = "|cffa335ee|Hitem:12345::::::::::::|h[Blade]|h|r",
    winner = "Ann", reason = "Mainspec", boss = "Vorasius", class = "WARRIOR",
    color = { r = 0.2, g = 0.8, b = 0.2 }, difficulty = "Mythic", difficultyID = 16,
    instance = "The Voidspire", instanceID = 2912, session = 3,
}
local again = LH.DecodeRow(LH.EncodeRow(row))
T.eq(again.item, row.item, "an item link survives the field split")
T.eq(again.boss, "Vorasius", "boss round-trips")
T.eq(again.color.r, 0.2, "color r round-trips")
T.eq(again.session, 3, "session round-trips")
T.eq(again.difficultyID, 16, "difficulty id round-trips")

_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
LH.Put(row)
LH.Put({ id = "10-001", epoch = 1, time = 11, item = "x", winner = "Bob" })
T.eq(#KART_LootHistory, 1, "the same award id is one row")

_G.KART_LootHistory = {}
LH.Put({ id = "10-001", epoch = 1, time = 10, item = "blade", winner = "Ann" })
LH.Put({ id = "9-001", epoch = 1, time = 9, item = "y", winner = "Cat" })
LH.Put({ id = "8-001", epoch = 2, time = 8, item = "z", winner = "Ann" })
local visible = LH.VisibleRows("ann")
T.eq(#visible, 1, "the name filter is the current epoch only")
T.eq(visible[1].winner, "Ann", "the current epoch's Ann is the visible row")

local sumA = LH.Checksum()
LH.Put({ id = "7-001", epoch = 1, time = 7, item = "q", winner = "Dan" })
local sumB = LH.Checksum()
T.eq(sumA ~= sumB, true, "a new id changes the checksum")
KART_LootHistory[1], KART_LootHistory[#KART_LootHistory] =
    KART_LootHistory[#KART_LootHistory], KART_LootHistory[1]
T.eq(LH.Checksum(), sumB, "checksum follows the set of ids, not insertion order")

-- Award flush -----------------------------------------------------------------------------
local function ResetLog()
    _G.KART_LootHistory = {}
    _G.KART_LootHistoryEpoch = 1
    _G.RCLootCouncilML = { running = false }
    KARTTEST.ClearSent()
    LH.ResetAwardState()
end

ResetLog()
RCLootCouncilML.running = true
LH.OnAwardSuccess(2, "Ann", "normal", "|cffa335ee|Hitem:12345::::::::::::|h[Blade]|h|r", "Mainspec")
LH.OnHistorySend({
    lootWon = "|cffa335ee|Hitem:12345::::::::::::|h[Blade]|h|r",
    boss = "Vorasius", class = "WARRIOR", color = { r = 1, g = 0, b = 0 },
}, "Ann", 2)
T.eq(#KART_LootHistory, 0, "the row waits until the next frame")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "award success plus history event is one row")
T.eq(KART_LootHistory[1].boss, "Vorasius", "the history event supplies the boss")
T.eq(KART_LootHistory[1].winner, "Ann", "the winner is the awarded player")
T.eq(KART_LootHistory[1].reason, "Mainspec", "the response text is the reason")
T.eq(#SentWith("LH_ADD:"), 1, "the row is broadcast as LH_ADD")

ResetLog()
RCLootCouncilML.running = true
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Free")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "an award with no history event is still stored")
T.eq(KART_LootHistory[1].reason, "Free", "a log=false reason is kept")

ResetLog()
LH.OnHistorySend({ lootWon = "item:bonus", boss = "Bonus" }, "Bob", nil)
T.eq(#KART_LootHistory, 1, "a history event with no stashed award is its own row")
T.eq(KART_LootHistory[1].boss, "Bonus", "the standalone history event keeps its boss")

ResetLog()
RCLootCouncilML.running = true
RCLootCouncilML.lootTable = { { link = "item:1" } }
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Mainspec")
KARTTEST.AdvanceTime(0)
local firstId = KART_LootHistory[1].id
LH.OnAwardSuccess(1, "Bob", "normal", "item:1", "Offspec")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "a re-award of the same loot table entry replaces the row")
T.eq(KART_LootHistory[1].winner, "Bob", "the replacement winner is the new one")
local repl = SentWith("LH_REPL:")
T.eq(#repl, 1, "re-award broadcasts LH_REPL")
T.truthy(repl[1].msg:find(firstId, 1, true) ~= nil, "LH_REPL names the replaced id")

-- Sessions, reloads and two copies of an item: tests/test_loot_history_rc.lua.

-- RC returns before it emits a history event. The row is still ours.
do
    local ml = { TrackAndLogLoot = function() return nil end }
    LH.HookTrackAndLog(ml)
    _G.KART_LootHistory = {}
    _G.KART_LootHistoryEpoch = 1
    LH.ResetAwardState()
    ml:TrackAndLogLoot("Ann", "item:bonus", "BONUSROLL", "Boss", nil, nil, nil, "Ann")
    T.eq(#KART_LootHistory, 1, "a bonus roll is logged when RC's history event never fires")
    T.eq(KART_LootHistory[1].responseID, "BONUSROLL", "the bonus roll keeps its response id")
    _G.KART_LootHistory = {}
    LH.ResetAwardState()
    _G.RCLootCouncilML = { running = true }
    LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Free")
    ml:TrackAndLogLoot("Ann", "item:1", 1, "Boss", { text = "Free", log = false, sort = 403 }, 1)
    KARTTEST.AdvanceTime(0)
    T.eq(#KART_LootHistory, 1, "an award RC refuses to log is still one KART row")
    T.eq(KART_LootHistory[1].reason, "Free", "the reason RC skipped is the one we kept")
end

-- A KART fault in the track hook reaches the error handler. RC's own track error
-- still leaves the call, without this file's name in front of it.
do
    local reported = {}
    local printed = {}
    local prevHandler = geterrorhandler
    local prevPrint = print
    geterrorhandler = function()
        return function(err) reported[#reported + 1] = err end
    end
    print = function(...)
        printed[#printed + 1] = tostring((...))
    end
    local savedTrack = LH.OnTrackWithoutHistory
    local function trackBoom() error("kart track once") end
    LH.OnTrackWithoutHistory = trackBoom
    local ml = { TrackAndLogLoot = function() return "kept" end }
    LH.HookTrackAndLog(ml)
    local trackOk, trackResult = pcall(ml.TrackAndLogLoot, ml, "Ann", "item:k", 1, "Boss")
    pcall(ml.TrackAndLogLoot, ml, "Ann", "item:k", 1, "Boss")
    LH.OnTrackWithoutHistory = savedTrack
    local kartPrints = #printed
    local rcMl = { TrackAndLogLoot = function() error("rc track plain") end }
    LH.HookTrackAndLog(rcMl)
    local rcOk, rcErr = pcall(rcMl.TrackAndLogLoot, rcMl, "Ann", "item:r", 1, "Boss")
    print = prevPrint
    geterrorhandler = prevHandler
    T.eq(trackOk, true, "a KART history error leaves RC's track")
    T.eq(trackResult, "kept", "RC's track result still returns")
    T.eq(#reported, 1, "a KART history error reaches the error handler")
    T.truthy(type(reported[1]) == "string" and reported[1]:find("kart track once", 1, true),
        "the handler receives the history error")
    T.eq(kartPrints, 0, "a KART history error is not printed")
    T.eq(rcOk, false, "RC's TrackAndLogLoot error still leaves the call")
    T.truthy(type(rcErr) == "string" and not rcErr:find("LootHistoryRC.lua", 1, true),
        "RC's track error is not attributed to KART")
end

-- Authority and epoch ---------------------------------------------------------------------
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Aide", guid = "Player-1-BBBB", assist = true },
    { name = "Raider", guid = "Player-1-CCCC" },
})
KARTTEST.activeUnit = "raid2"

_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
LH.AcceptAdd(SeedRow("a1", 1, "Ann"), Ctx("Raider"))
T.eq(#KART_LootHistory, 0, "a raider who is not an assistant cannot append")
LH.AcceptAdd(SeedRow("a1", 1, "Ann"), Ctx("Aide"))
T.eq(#KART_LootHistory, 1, "an assistant can append")
LH.AcceptAdd(SeedRow("a1", 1, "Ann"), Ctx("Aide"))
T.eq(#KART_LootHistory, 1, "the same id from the wire is still one row")

LH.AcceptRepl("a1\001" .. SeedRow("a2", 1, "Bob"), Ctx("Aide"))
T.eq(#KART_LootHistory, 1, "a replacement removes only the named id")
T.eq(KART_LootHistory[1].id, "a2", "the new id is the one in the replacement")
T.eq(KART_LootHistory[1].winner, "Bob", "the replacement carries the new winner")
LH.Put({ id = "old-week", epoch = 1, time = 1, item = "item:a2", winner = "Ann" })
LH.AcceptRepl("a2\001" .. SeedRow("a3", 1, "Cat"), Ctx("Lead"))
T.eq(#KART_LootHistory, 2, "a different id with the same item stays")

LH.AcceptEpoch("2", Ctx("Aide"))
T.eq(KART_LootHistoryEpoch, 1, "an assistant cannot bump the epoch")
LH.AcceptEpoch("2", Ctx("Lead"))
T.eq(KART_LootHistoryEpoch, 2, "the leader's higher epoch is stored")
T.eq(#KART_LootHistory, 0, "rows from a lower epoch are deleted")
T.eq(LH.Checksum(), 0, "deleted ids leave the checksum")

KARTTEST.activeUnit = "raid1"
local clearedFrom = GetServerTime()
T.eq(LH.Clear(), true, "the leader can clear")
T.truthy(KART_LootHistoryEpoch >= clearedFrom, "clear stores the server time as the epoch")
local firstClear = KART_LootHistoryEpoch
LH.Clear()
T.truthy(KART_LootHistoryEpoch > firstClear, "a second clear in the same second still counts up")

-- A computer clock that runs ahead must not carry a fresh award over the clear.
do
    local realTime = _G.time
    local server = GetServerTime
    local serverNow = server()
    _G.GetServerTime = function() return serverNow end
    _G.time = function(...) return select("#", ...) > 0 and realTime(...) or serverNow + 600 end
    _G.KART_LootHistory = {}
    _G.KART_LootHistoryEpoch = 1
    LH.OnHistorySend({ lootWon = "item:77", boss = "Boss" }, "Ann", nil)
    T.eq(#KART_LootHistory, 1, "the award is logged")
    T.eq(KART_LootHistory[1].time, serverNow, "with the server time")
    LH.OnAwardSuccess(1, "Bob", "normal", "item:78", "Mainspec")
    KARTTEST.AdvanceTime(0)
    T.eq(#KART_LootHistory, 2, "the second award is logged")
    T.eq(KART_LootHistory[2].time, serverNow, "with the server time as well")
    -- A row an assistant logged with a clock that is ahead.
    LH.Put({ id = "ahead", epoch = 1, time = serverNow + 600, item = "item:79", winner = "Cat" })
    LH.Clear()
    T.eq(#KART_LootHistory, 0, "the leader's own clear keeps nothing")
    _G.time, _G.GetServerTime = realTime, server
end

-- Catch-up --------------------------------------------------------------------------------
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Aide", guid = "Player-1-BBBB", assist = true },
})
KARTTEST.activeUnit = "raid1"
_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
_G.RCLootCouncilML = { running = true }
LH.ResetAwardState()
LH.PollRunning()
for i = 1, 3 do
    LH.Put({ id = "k" .. i, epoch = 1, time = 1787097600 + 1000 + i, item = "i",
             winner = "A", reason = "M", dateStr = "2026/08/20" })
end
LH.Put({ id = "ancient", epoch = 1, time = time() - (15 * 24 * 60 * 60), item = "i",
         winner = "A", reason = "M" })

KARTTEST.ClearSent()
LH.HandleRequest(string.format("%d\001%d\001%d", 1, 0, 0), Ctx("Aide"))
T.eq(#SentWith("LH_BATCH:"), 0, "a request during a running session is not answered yet")
KARTTEST.AdvanceTime(30)
LH.HandleRequest(string.format("%d\001%d\001%d", 1, 0, 0), Ctx("Aide"))
KARTTEST.AdvanceTime(29)
T.eq(#SentWith("LH_BATCH:"), 0, "a repeat request does not push the 60 second cap out")
KARTTEST.AdvanceTime(2)
local parkedAnswer = SentWith("LH_BATCH:")
T.eq(#parkedAnswer, 1, "the parked request is answered once 60 seconds have passed")
T.eq(parkedAnswer[1].channel, "WHISPER", "the catch-up answer is a whisper")
T.eq(parkedAnswer[1].target, "Aide-TarrenMill", "the whisper goes to the asker")

local function BatchRowCount(msg)
    local payload = string.sub(msg, 10)
    local countText, rest = payload:match("^%d+\001(%d+)\001(.*)$")
    if not countText then return 0, 0 end
    if rest == "" then return 0, tonumber(countText) end
    local n = 1
    for _ in rest:gmatch("\002") do n = n + 1 end
    return n, tonumber(countText)
end
local n, count = BatchRowCount(parkedAnswer[1].msg)
T.eq(n, 3, "the answer drops the 15 day row")
T.eq(count, 3, "the batch count matches the rows")

RCLootCouncilML.running = false
LH.PollRunning()
KARTTEST.ClearSent()
LH.ResetAwardState()
_G.RCLootCouncilML = { running = false }
LH.PollRunning()
KARTTEST.AdvanceTime(5)
LH.HandleRequest(string.format("%d\001%d\001%d", 1, LH.Checksum(), 0), Ctx("Aide"))
T.eq(#KARTTEST.sent, 0, "a matching checksum is not answered")

for i = 1, 151 do
    LH.Put({ id = "n" .. i, epoch = 1, time = 1787097600 + 200000 - i, item = "i",
             winner = "A", reason = "M", dateStr = "2026/08/21" })
end
T.eq(#LH.CatchUpRows(0), 150, "a catch-up answer stops at 150 rows")
local oldestKept = LH.CatchUpRows(0)[1]
T.truthy((oldestKept.time or 0) > time() - (15 * 24 * 60 * 60), "the kept rows are inside 14 days")

_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 2
local body = {}
for i = 1, 3 do
    body[#body + 1] = LH.EncodeRow({ id = "low" .. i, epoch = 1, time = time(), item = "i",
                                      winner = "A", reason = "M" })
end
LH.AcceptBatch("1\0013\001" .. table.concat(body, "\002"), Ctx("Aide"))
T.eq(#KART_LootHistory, 0, "a lower epoch batch is discarded")

_G.KART_LootHistory = { { id = "old", epoch = 1, time = 1, item = "x", winner = "Ann" } }
_G.KART_LootHistoryEpoch = 1
local newer = LH.EncodeRow({ id = "new", epoch = 2, time = 1787097600 + 10, item = "y",
                              winner = "Bob", reason = "M", dateStr = "2026/08/19" })
LH.AcceptBatch("2\0011\001" .. newer, Ctx("Aide"))
T.eq(KART_LootHistoryEpoch, 1, "an assistant's higher epoch batch is discarded")
LH.AcceptBatch("2\0011\001" .. newer, Ctx("Lead"))
T.eq(KART_LootHistoryEpoch, 2, "the leader's higher epoch batch is adopted")
T.eq(#KART_LootHistory, 1, "the adopted batch replaces the old epoch")
T.eq(KART_LootHistory[1].id, "new", "the adopted row is the one in the batch")

_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
_G.RCLootCouncilML = { running = true }
LH.ResetAwardState()
LH.PollRunning()
LH.Put({ id = "recent", epoch = 1, time = 1787097600 + 5000, item = "i", winner = "A",
         reason = "M", dateStr = "2026/08/20" })
RCLootCouncilML.running = false
LH.PollRunning()
KARTTEST.ClearSent()
LH.HandleRequest(string.format("%d\001%d\001%d", 1, 0, 0), Ctx("Aide"))
T.eq(#SentWith("LH_BATCH:"), 0, "the gate stays shut for 5 seconds after the session ends")
KARTTEST.AdvanceTime(5)
T.eq(#SentWith("LH_BATCH:"), 1, "the parked request is answered once the grace ends")

-- RC listener -----------------------------------------------------------------------------
local registered = {}
LH.RegisterRC({
    RegisterMessage = function(_, message, fn) registered[message] = fn end,
})
T.eq(type(registered.RCMLAwardSuccess), "function", "the award event is registered")
T.eq(type(registered.RCMLLootHistorySend), "function", "the history event is registered")
_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
_G.RCLootCouncilML = { running = true }
LH.ResetAwardState()
registered.RCMLAwardSuccess(nil, 4, "Ann", "normal", "item:4", "Mainspec")
registered.RCMLLootHistorySend(nil, {
    lootWon = "item:4", boss = "Chimaerus", votes = 3,
    itemReplaced1 = "Old Helm", itemReplaced2 = "Old Helm 2",
    response = "Mainspec", responseID = 1, isAwardReason = false,
    note = "bis", owner = "Lead-TarrenMill", id = "1785001000-7",
    date = "2026/09/22", time = "18:00:00", instance = "The Voidspire-Mythic",
    class = "WARRIOR",
}, "Ann", nil, "Chimaerus", nil, 4, nil)
KARTTEST.AdvanceTime(0)
local stored = KART_LootHistory[1]
T.eq(stored and stored.boss, "Chimaerus", "the RC message shape reaches the store")
T.eq(stored.votes, 3, "RC vote count is kept")
T.eq(stored.gear1, "Old Helm", "replaced gear is kept")
T.eq(stored.note, "bis", "the council note is kept")
T.eq(stored.owner, "Lead-TarrenMill", "the item owner is kept")
T.eq(stored.id, "1785001000-7", "the export id is RC's history id")
local json = LH.BuildRCLootCouncilJSON({ stored })
T.truthy(json:find('"votes":3', 1, true) ~= nil, "JSON votes match RC")
T.truthy(json:find('"id":"1785001000-7"', 1, true) ~= nil, "JSON id matches RC")
T.truthy(json:find('"instance":"The Voidspire-Mythic"', 1, true) ~= nil, "JSON instance is name-difficulty")
T.truthy(json:find('"gear1":"Old Helm"', 1, true) ~= nil, "JSON gear1 matches RC")
T.truthy(json:find('"note":"bis"', 1, true) ~= nil, "JSON note matches RC")
T.truthy(json:find('"date":"2026/09/22"', 1, true) ~= nil, "JSON date is RC's date string")
T.truthy(json:find('"owner":"Lead-TarrenMill"', 1, true) ~= nil, "JSON owner matches RC")
T.truthy(json:find('"servertime":"1785001000"', 1, true) ~= nil, "JSON servertime is the id prefix")

KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Aide", guid = "Player-1-BBBB", assist = true },
})
KARTTEST.activeUnit = "raid2"
_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
LH.AcceptAdd(LH.EncodeRow({
    id = "too-old", epoch = 1, time = 1787097600 - 10, dateStr = "2026/08/18",
    item = "Old", winner = "Ann", reason = "Mainspec",
}), Ctx("Aide"))
T.eq(#KART_LootHistory, 0, "a synced row from before 19 Aug 2026 is dropped")
LH.AcceptAdd(LH.EncodeRow({
    id = "on-day", epoch = 1, time = 1787097600 + 10, dateStr = "2026/08/19",
    item = "New", winner = "Ann", reason = "Mainspec",
}), Ctx("Aide"))
T.eq(#KART_LootHistory, 1, "a synced row from 19 Aug 2026 is kept")
LH.Put({ id = "stale", epoch = 1, time = 1787097600 - 50, dateStr = "2026/08/01",
         item = "Stale", winner = "Ann", reason = "Mainspec" })
local caught = LH.CatchUpRows(0)
T.eq(#caught, 1, "catch-up does not send rows from before the cutoff")
T.eq(caught[1].id, "on-day", "catch-up sends the row on the cutoff day")

LH.filters.search = "bob"
LH.filters.playerIds = nil
LH.filters.reason = nil
_G.KART_LootHistory = {
    { id = "by-item", epoch = 1, time = 1787097600 + 1, dateStr = "2026/08/19",
      item = "Blade", winner = "Ann", reason = "" },
    { id = "by-name", epoch = 1, time = 1787097600 + 2, dateStr = "2026/08/19",
      item = "Helm", winner = "Bob", reason = "" },
}
local found = LH.FilteredEntries()
T.eq(#found, 1, "search matches a winner name")
T.eq(found[1].id, "by-name", "the name hit is Bob's row")
LH.filters.search = "blade"
found = LH.FilteredEntries()
T.eq(#found, 1, "search still matches an item")
T.eq(found[1].id, "by-item", "the item hit is the blade")
LH.filters.search = ""

LH.filters.hideBonus = true
_G.KART_LootHistory = {
    { id = "won", epoch = 1, time = 1787097600 + 1, dateStr = "2026/08/19",
      item = "Blade", winner = "Ann", reason = "Mainspec", responseID = 1 },
    { id = "bonus", epoch = 1, time = 1787097600 + 2, dateStr = "2026/08/19",
      item = "Trinket", winner = "Ann", reason = "Bonus Loot", responseID = "BONUSROLL" },
}
found = LH.FilteredEntries()
T.eq(#found, 1, "hiding bonus rolls drops them from the list")
T.eq(found[1].id, "won", "the council award stays visible")
LH.filters.hideBonus = false
found = LH.FilteredEntries()
T.eq(#found, 2, "bonus rolls show again when the filter is off")

_G.KART_LootHistory = {
    { id = "keep-me", epoch = 1, time = 1787097600 + 5, dateStr = "2026/08/20",
      item = "Helm", winner = "Ann", reason = "Mainspec", note = "bis" },
    { id = "drop-me", epoch = 1, time = 1787097600 + 6, dateStr = "2026/08/20",
      item = "Blade", winner = "Bob", reason = "Offspec", note = "no" },
}
_G.KART_LootHistoryEpoch = 1
_G.KART_LootHistoryDeleted = nil
LH.Forget("drop-me")
T.eq(#KART_LootHistory, 1, "one row is deleted")
T.eq(KART_LootHistory[1].id, "keep-me", "the other row stays")
T.eq(KART_LootHistory[1].note, "bis", "the note stays on the remaining row")
T.eq(LH.IsDeleted("drop-me"), true, "the deleted id is remembered")
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Aide", guid = "Player-1-BBBB", assist = true },
    { name = "Raider", guid = "Player-1-CCCC" },
})
KARTTEST.activeUnit = "raid2"
LH.AcceptAdd(LH.EncodeRow({
    id = "drop-me", epoch = 1, time = 1787097600 + 6, dateStr = "2026/08/20",
    item = "Blade", winner = "Bob", reason = "Offspec",
}), Ctx("Aide"))
T.eq(#KART_LootHistory, 1, "a deleted id is not synced back")
LH.AcceptDelete("keep-me", Ctx("Raider"))
T.eq(#KART_LootHistory, 1, "a raider cannot delete someone else's row")
LH.AcceptDelete("keep-me", Ctx("Aide"))
T.eq(#KART_LootHistory, 0, "an assistant can delete a row for the raid")

_G.KART_LootHistory = {
    { id = "old-award", epoch = 1, time = 1787097600 - 100, dateStr = "2026/08/01",
      item = "|Hitem:9|h[Old]|h", winner = "Ann-TarrenMill", reason = "Mainspec" },
    { id = "new-award", epoch = 1, time = 1787097600 + 50, dateStr = "2026/09/01",
      item = "|Hitem:9|h[New]|h", winner = "Ann-TarrenMill", reason = "Offspec", color = { r = 0, g = 1, b = 0 } },
    { id = "other", epoch = 1, time = 1787097600 + 60, dateStr = "2026/09/02",
      item = "|Hitem:8|h[Helm]|h", winner = "Bob-TarrenMill", reason = "Mainspec" },
    { id = "bonus", epoch = 1, time = 1787097600 + 70, dateStr = "2026/09/03",
      item = "|Hitem:9|h[Bonus]|h", winner = "Ann-TarrenMill", reason = "Bonus Loot",
      responseID = "BONUSROLL" },
    { id = "banked", epoch = 1, time = 1787097600 + 80, dateStr = "2026/09/04",
      item = "|Hitem:7|h[Banked]|h", winner = "Ann-TarrenMill", reason = "Banking",
      responseID = 2, isAwardReason = true },
}
_G.KART_LootHistoryEpoch = 1
local recent = LH.RecentFor("Ann", 5)
T.eq(#recent, 1, "recent awards skip the cutoff, bonus loot, and award reasons like Banking")
T.eq(recent[1].reason, "Offspec", "the kept award is the newer one")
-- A council row names the nickname, and the character beside it.
table.insert(_G.KART_LootHistory, { id = "k9c1e3204t1787097690", epoch = 1, time = 1787097600 + 90,
    item = "|Hitem:9|h[New]|h", winner = "Nia", player = "Ann-TarrenMill", reason = "Offspec" })
T.eq(LH.DecodeRow(LH.EncodeRow(KART_LootHistory[#KART_LootHistory])).player, "Ann-TarrenMill",
    "the sync sends the character name along")
T.eq(LH.RecentFor("Ann-TarrenMill", 5)[1].dateStr, date("%Y/%m/%d", 1787097690), "a council award has its date")
T.truthy(LH.BuildRCLootCouncilJSON({ KART_LootHistory[#KART_LootHistory] })
    :find('"time":"' .. date("%H:%M:%S", 1787097690) .. '"', 1, true), "and the export its local time")
LH.filters.search = "ann-tarr"
T.eq(LH.FilteredEntries()[1].winner, "Nia", "the search finds a nickname by the character")
LH.filters.search = ""
do
    -- Two characters of one person: the RC rows are newer, the council rows name both.
    local kept = _G.KART_LootHistory
    _G.KART_LootHistory = {
        { id = "a", time = 1787097600 + 4, item = "x", winner = "Main-Realm", reason = "BiS" },
        { id = "b", time = 1787097600 + 3, item = "x", winner = "Alt-Realm", reason = "BiS" },
        { id = "c", time = 1787097600 + 2, item = "x", winner = "Max", player = "Main-Realm", reason = "BiS" },
        { id = "d", time = 1787097600 + 1, item = "x", winner = "Max", player = "Alt-Realm", reason = "BiS" },
    }
    local people = LH.GetUniquePlayers()
    T.eq(#people, 1, "both characters are one person in the filter")
    T.eq(people[1].label, "Max", "under the nickname")
    LH.filters.playerIds = people[1].ids
    T.eq(#LH.FilteredEntries(), 4, "and the filter shows all of their rows")
    LH.filters.playerIds = nil
    _G.KART_LootHistory = kept
end
T.eq(#LH.RecentFor("Ann-TarrenMill", 5), 2, "a council award counts for the character behind the nickname")
T.is_nil(LH.WinnersOf("|Hitem:9|h[New]|h")["Nia"], "RCLootCouncil gets no nickname to look up")
do
    local both
    for _, person in ipairs(LH.GetUniquePlayers()) do
        T.truthy(person.label ~= "Ann-TarrenMill", "the character is not a second person in the filter")
        if person.label == "Nia" then both = person.ids end
    end
    T.truthy(both and both["Nia"] and both["Ann-TarrenMill"], "one entry finds the rows of both paths")
end
T.truthy(LH.BuildRCLootCouncilJSON({ KART_LootHistory[#KART_LootHistory] })
    :find('"id":"1787097690-901"', 1, true), "a council row is exported with an id of RC's form")
table.remove(_G.KART_LootHistory)
local winners = LH.WinnersOf("|cffa335ee|Hitem:9:::::::::|h[New]|h")
T.eq(winners["Ann-TarrenMill"] and winners["Ann-TarrenMill"][1].response, "Offspec",
    "winners of an item come from KART, matched by item id")
T.is_nil(winners["Bob-TarrenMill"], "a different item is not a winner of this one")
T.eq(#winners["Ann-TarrenMill"], 1, "bonus loot is not listed as an award of this item")

-- The vote tooltip calls RecentFor and WinnersOf on every hover, over the
-- whole log. Each stored text is mapped once, not once per row per hover.
do
    local saved = _G.KART_LootHistory
    local big = {}
    local texts = { "Bonus Loot", "Personal Loot - Non tradeable", "BiS Overall", "" }
    for i = 1, 2000 do
        big[i] = { id = "cost-" .. i, epoch = 1, time = 1787097600 + i,
            item = "|Hitem:" .. (i % 40) .. "|h[X]|h", winner = "W" .. (i % 9) .. "-TarrenMill",
            reason = texts[i % #texts + 1] .. (i % 3 == 0 and " " or "") }
    end
    _G.KART_LootHistory = big
    local KAUtil = LibStub("KAUtil-1.0")
    local fold, calls = KAUtil.CaseFold, 0
    KAUtil.CaseFold = function(text) calls = calls + 1 return fold(text) end
    for _ = 1, 3 do
        LH.RecentFor("W4", 5)
        LH.WinnersOf("|Hitem:7|h[X]|h")
    end
    KAUtil.CaseFold = fold
    T.eq(calls <= 2 * #texts, true, "three hovers map each stored reason text once")
    -- The group colors are counted only for a row that shows a mapped name.
    local groupColors, counted = LH.ReasonGroupColors, 0
    LH.ReasonGroupColors = function(rows) counted = counted + 1 return groupColors(rows) end
    big[#big + 1] = { id = "cost-clean", epoch = 1, time = 1787097600 + 5000,
        item = "|Hitem:99|h[X]|h", winner = "Clean-TarrenMill", reason = "BiS Overall" }
    LH.RecentFor("Clean", 5)
    LH.WinnersOf("|Hitem:99|h[X]|h")
    T.eq(counted, 0, "a clean reason does not count the group colors")
    LH.RecentFor("W4", 5)
    LH.WinnersOf("|Hitem:7|h[X]|h")
    T.eq(counted, 2, "a mapped reason counts them once per call")
    LH.ReasonGroupColors = groupColors
    -- Past the memo's cap the map still answers.
    for i = 1, 600 do LH.DisplayReason("Free text " .. i) end
    T.eq(LH.DisplayReason(" Bonus Loot "), "BonusLoot", "the map answers after the memo is full")
    T.eq(LH.DisplayReason("Free text 7"), "Free text 7", "a clean free text stays itself")
    _G.KART_LootHistory = saved
end

ResetLog()
KARTTEST.SetUnit("raid1", { name = "Bob", realm = KARTTEST.realm })
KARTTEST.tradePartnerUnit = "raid1"
KARTTEST.FireEvent("TRADE_SHOW")
KARTTEST.FireEvent("TRADE_PLAYER_ITEM_CHANGED", 1)
KARTTEST.FireEvent("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE, "trade complete")
T.eq(#KART_LootHistory, 0, "a completed trade writes nothing; the row comes from RC")
KARTTEST.tradePartnerUnit = nil

local companion = assert(io.open("RCCompanion.lua", "r")):read("*a")
T.truthy(not companion:find("LH_ADD", 1, true), "the companion award wrap does not send history")
T.truthy(not companion:find("OnAwardSuccess", 1, true), "the companion award wrap does not record history")

-- Off means off. The view stays; RC capture and LH_* sync do not write.
local previousRC = KART.RC
KART.RC = { IsActive = function() return false end }
ResetLog()
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Aide", guid = "Player-1-BBBB", assist = true },
})
KARTTEST.activeUnit = "raid1"
local sentBefore = #KARTTEST.sent
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Mainspec")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 0, "an inactive companion does not capture an award")
LH.OnHistorySend({ lootWon = "item:2", boss = "Boss" }, "Bob", nil)
T.eq(#KART_LootHistory, 0, "an inactive companion does not capture a history event")
local ml = {
    running = true,
    TrackAndLogLoot = function() end,
}
LH.HookTrackAndLog(ml)
ml:TrackAndLogLoot("Ann", "item:3", "Mainspec", "Boss", nil, 1)
T.eq(#KART_LootHistory, 0, "an inactive companion does not capture TrackAndLog")
LH.OnTrackWithoutHistory("Ann", "item:4", "Mainspec", "Boss", nil, 1)
T.eq(#KART_LootHistory, 0, "an inactive companion does not capture a track without history")
LH.AcceptAdd(LH.EncodeRow({
    id = "quiet", epoch = 1, time = 1787097600 + 20, dateStr = "2026/09/22",
    item = "item:quiet", winner = "Ann", reason = "Mainspec",
}), Ctx("Aide"))
T.eq(#KART_LootHistory, 0, "an inactive companion does not apply LH_ADD")
LH.OnGroupUpdate()
T.eq(#KARTTEST.sent, sentBefore, "an inactive companion does not send LH_*")
KART.RC = previousRC
ResetLog()
RCLootCouncilML.running = true
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Mainspec")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "clearing the switch lets RC capture write again")

-- OnTrackWithoutHistory, characterized before the named-step split.
ResetLog()
RCLootCouncilML.running = true
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Free")
T.eq(#KART_LootHistory, 0, "the award is still only a stash")
LH.OnTrackWithoutHistory("Ann", "item:1", 1, "Boss",
    { text = "Free", sort = 403, color = { r = 0.2, g = 0.4, b = 0.6 } },
    1, { votes = 3, note = "bis" }, "Ann")
T.eq(#KART_LootHistory, 0, "a matching stash returns before a new row is written")
LH.OnTrackWithoutHistory("Ann", "item:1", 8, "OtherBoss",
    { text = "Other" }, 1, { note = "" }, "Eve")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "the matching tracks flush as the one stashed award")
T.eq(KART_LootHistory[1].boss, "Boss", "a later track does not replace a boss the stash already has")
T.eq(KART_LootHistory[1].owner, "Ann", "a later track does not replace an owner the stash already has")
T.eq(KART_LootHistory[1].reason, "Other", "a later reason text does replace the stash reason")
T.eq(KART_LootHistory[1].note, "bis", "an empty note does not replace the stash note")
T.eq(KART_LootHistory[1].votes, 3, "a track without votes leaves the stash votes")
T.eq(KART_LootHistory[1].responseID, 8, "a reason table without sort stores the response id argument")
T.eq(KART_LootHistory[1].isAwardReason, true, "a reason table marks the stash as an award reason")
T.eq(KART_LootHistory[1].color.r, 0.2, "the first track's color stays when the second reason has none")

-- ApplyTrackToStash's non-table branch. A reason table is the path above. A string is not
-- a table, so the response id argument is what gets stored, and the stash reason stays.
ResetLog()
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Free")
LH.OnTrackWithoutHistory("Ann", "item:1", 7, "Boss", "not-a-reason", 1, "not-a-candidate")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "a non-table reason still flushes the stashed award")
T.eq(KART_LootHistory[1].responseID, 7, "a non-table reason stores the response id argument")
T.eq(KART_LootHistory[1].reason, "Free", "a non-table reason leaves the stashed reason text")
T.eq(KART_LootHistory[1].isAwardReason, false, "a non-table reason does not mark an award reason")

ResetLog()
LH.OnTrackWithoutHistory("Bob", "item:bonus", 7, "BonusBoss",
    { text = "Bonus", sort = 410, color = { 1, 0, 0 } },
    nil, { votes = 1, note = "keep" }, "Bob")
T.eq(#KART_LootHistory, 1, "a track with no matching stash writes its own row")
T.eq(KART_LootHistory[1].winner, "Bob", "the standalone track keeps the winner")
T.eq(KART_LootHistory[1].item, "item:bonus", "the standalone track keeps the item")
T.eq(KART_LootHistory[1].boss, "BonusBoss", "the standalone track keeps the boss")
T.eq(KART_LootHistory[1].reason, "Bonus", "a reason table's text is the row reason")
T.eq(KART_LootHistory[1].responseID, 10, "reason.sort - 400 is the row response id")
T.eq(KART_LootHistory[1].isAwardReason, true, "a reason table sets isAwardReason")
T.eq(KART_LootHistory[1].votes, 1, "candidate votes are stored on the row")
T.eq(KART_LootHistory[1].note, "keep", "a candidate note is stored on the row")
T.eq(KART_LootHistory[1].owner, "Bob", "the track owner is stored on the row")
T.eq(KART_LootHistory[1].color.r, 1, "a color array's first channel is red")
T.eq(KART_LootHistory[1].color.g, 0, "a color array's second channel is green")

ResetLog()
LH.OnTrackWithoutHistory("Cat", "item:9", "BONUSROLL", "Boss", nil, nil, nil, nil)
T.eq(KART_LootHistory[1].reason, "BONUSROLL", "a string response id is the reason text")
T.eq(KART_LootHistory[1].responseID, "BONUSROLL", "a string response id stays the response id")
T.eq(KART_LootHistory[1].isAwardReason, false, "a string response id is not an award reason")

-- A secret or non-string boss from RC is dropped. The source table is not rewritten.
ResetLog()
local secretBoss = "HiddenBoss"
KARTTEST.secretValues[secretBoss] = true
local secretHistory = { lootWon = "item:secret", boss = secretBoss }
LH.OnHistorySend(secretHistory, "Ann", nil)
T.eq(#KART_LootHistory, 1, "a secret boss still stores the history row")
T.is_nil(KART_LootHistory[1].boss, "a secret boss is stored as nil")
T.eq(secretHistory.boss, secretBoss, "OnHistorySend does not rewrite the RC history table")

ResetLog()
RCLootCouncilML.running = true
LH.OnAwardSuccess(1, "Ann", "normal", "item:1", "Free")
LH.OnTrackWithoutHistory("Ann", "item:1", 1, "Boss", nil, 1)
LH.OnHistorySend({ lootWon = "item:1", boss = secretBoss }, "Ann", 1)
KARTTEST.AdvanceTime(0)
T.eq(KART_LootHistory[1].boss, "Boss", "a secret history boss does not clear a boss the stash already has")

ResetLog()
LH.OnTrackWithoutHistory("Ann", "item:tracksecret", 1, secretBoss, nil, nil)
T.eq(#KART_LootHistory, 1, "a secret boss on a track without history still stores the row")
T.is_nil(KART_LootHistory[1].boss, "a secret boss on a track without history is stored as nil")

-- M4: RCMLAwardSuccess stashes a session with no boss. A secret boss on that track
-- must stay nil when the stash is flushed, and must not become the stored name.
ResetLog()
RCLootCouncilML.running = true
registered.RCMLAwardSuccess(nil, 9, "Ann", "normal", "item:m4", "Mainspec")
T.eq(#KART_LootHistory, 0, "RCMLAwardSuccess leaves the award in the stash")
LH.OnTrackWithoutHistory("Ann", "item:m4", 1, secretBoss, nil, 9)
LH.Flush()
T.eq(#KART_LootHistory, 1, "flushing the stashed award stores one row")
T.is_nil(KART_LootHistory[1].boss, "a secret boss on a stash that had none stays nil")
KARTTEST.AdvanceTime(0)
T.eq(#KART_LootHistory, 1, "the award timer does not write a second row")
KARTTEST.secretValues[secretBoss] = nil

ResetLog()
LH.OnHistorySend({ lootWon = "item:num", boss = 12 }, "Ann", nil)
T.is_nil(KART_LootHistory[1].boss, "a non-string boss is stored as nil")

ResetLog()
LH.OnHistorySend({ lootWon = "item:empty", boss = "" }, "Ann", nil)
T.eq(KART_LootHistory[1].boss, "", "an empty boss string is kept")

-- LH.Refresh, characterized before the named-step split.
KART.L = KART.L or {}
KART.L.LH_COUNT_FORMAT = "%d of %d entries"
KART.L.LH_PAGE_INDICATOR = "Page %d / %d"
KART.UI = KART.UI or {}
function KART.UI:RegisterLabel() end
function KART.UI:GetRowStripeColor() return 0.2, 0.2, 0.2 end
function KART.UI:AccentColor() return 1, 0.5, 0 end

LH.historyWindow = nil
LH.Refresh()
T.eq(LH.historyWindow, nil, "refresh without a window returns")

local function HistoryLabel()
    return CreateFrame("Frame")
end
local function HistoryButton()
    local b = CreateFrame("Button")
    b.text = CreateFrame("Frame")
    return b
end
local window = {
    countText = HistoryLabel(),
    emptyLabel = HistoryLabel(),
    scrollFrame = CreateFrame("Frame"),
    scrollChild = CreateFrame("Frame"),
    pageIndicator = HistoryLabel(),
    prevPageBtn = HistoryButton(),
    nextPageBtn = HistoryButton(),
    rows = {},
}
LH.historyWindow = window
LH.filters.player, LH.filters.playerIds, LH.filters.reason = nil, nil, nil
LH.filters.search, LH.filters.hideBonus = "", false
LH.currentPage = 4
LH._lastFilterSig = nil
_G.KART_LootHistory = {}
_G.KART_LootHistoryEpoch = 1
LH.Refresh()
T.eq(window.countText:GetText(), "0 of 0 entries", "an empty log counts zero of zero")
T.eq(window.emptyLabel:IsShown(), true, "an empty log shows the empty label")
T.eq(LH.currentPage, 1, "a changed filter signature snaps back to page 1")
T.eq(window.pageIndicator:IsShown(), false, "a single page hides the pager")

local link = "|cffa335ee|Hitem:4242::::::::::::|h[Blade]|h|r"
local tint = { r = 0.2, g = 0.4, b = 0.6 }
_G.KART_LootHistory = {
    {
        id = "old", epoch = 1, time = 1787097600, item = "", winner = "Bob",
        difficulty = "", responseID = nil,
    },
    {
        id = "new", epoch = 1, time = 1787097700, item = link, winner = "Ann",
        class = "WARRIOR", reason = "Mainspec", color = tint, note = "a|b",
        difficulty = "Mythic",
    },
}
window.pageSize = 1
LH._lastFilterSig = nil
LH.Refresh()
T.eq(window.countText:GetText(), "2 of 2 entries", "both rows pass an empty filter")
T.eq(window.emptyLabel:IsShown(), false, "a non-empty page hides the empty label")
T.eq(window.pageIndicator:GetText(), "Page 1 / 2", "page size 1 of two rows is two pages")
T.eq(window.prevPageBtn.text:GetTextColor(), 0.35, "page 1 dims the previous button")
T.eq(window.nextPageBtn.text:GetTextColor(), 1, "page 1 leaves the next button lit")
local newest = window.rows[1]
T.eq(newest.playerText:GetText(), "Ann", "page 1 paints the newest row")
T.eq(newest.playerText:GetTextColor(), RAID_CLASS_COLORS.WARRIOR.r, "the name uses the class color")
do
    local prev = _G.C_ClassColor
    _G.C_ClassColor = {
        GetClassColor = function(token)
            if token == "WARRIOR" then return { r = 0.11, g = 0.22, b = 0.33 } end
        end,
    }
    LH.Refresh()
    T.eq(window.rows[1].playerText:GetTextColor(), 0.11, "the name follows C_ClassColor")
    _G.C_ClassColor = prev
    LH.Refresh()
end
T.eq(newest.itemText:GetText(), link, "a real item link is shown as itself")
T.eq(newest.icon:IsShown(), true, "a real item link shows the icon")
T.eq(newest.icon:GetTexture(), "Interface\\Icons\\INV_Misc_QuestionMark",
    "an unknown item id still gets the question-mark icon")
T.eq(newest.reasonText:GetText(), string.format("|cff%02x%02x%02x%s|r",
    math.floor(tint.r * 255), math.floor(tint.g * 255), math.floor(tint.b * 255), "Mainspec"),
    "a colored reason uses the same hex the row paints")
T.eq(newest.noteText:GetText(), "a||b", "a note pipe is escaped for the font string")
T.eq(newest.note, "a|b", "the raw note stays on the row for the tooltip")
T.eq(newest.difficultyText:GetText(), "Mythic", "a stored difficulty is shown")
T.eq(newest.dateText:GetText(), date("%d.%m %H:%M", 1787097700), "the date uses the row's time")
local stripeA = select(4, newest.bg:GetColorTexture())
T.eq(stripeA, 0.1, "an odd row uses the lighter stripe")

window.rows[2] = CreateFrame("Frame")
window.rows[2]:Show()
LH.currentPage = 1
LH.Refresh()
T.eq(window.rows[2]:IsShown(), false, "a row past the page is hidden")

LH.currentPage = 2
LH.Refresh()
T.eq(window.rows[1].playerText:GetText(), "Bob", "page 2 paints the older row")
T.eq(window.rows[1].itemText:GetText(), "???", "an empty item paints ???")
T.eq(window.rows[1].icon:IsShown(), false, "an empty item hides the icon")
T.eq(window.rows[1].reasonText:GetText(), "No Reason", "a missing reason is No Reason")
T.eq(window.rows[1].playerText:GetTextColor(), 0.8, "a row without a class uses the grey name")
T.eq(window.rows[1].difficultyText:GetText(), "—", "a missing difficulty paints an em dash")
T.eq(window.prevPageBtn.text:GetTextColor(), 1, "page 2 lights the previous button")
T.eq(window.nextPageBtn.text:GetTextColor(), 0.35, "the last page dims the next button")

local pipedLink = "|cffa335ee|Hitem:7::::::::::::|h[A|B]|h|r"
_G.KART_LootHistory[2].winner = "An|n"
_G.KART_LootHistory[2].item = pipedLink
_G.KART_LootHistory[1].winner = "Bo|b"
_G.KART_LootHistory[1].item = "Sword|Tip"
_G.KART_LootHistory[1].reason = "Ne|ed"
_G.KART_LootHistory[1].color = tint
LH.currentPage = 1
LH.Refresh()
T.eq(window.rows[1].playerText:GetText(), "An||n", "a pipe in the winner is escaped")
T.eq(window.rows[1].itemText:GetText(), pipedLink, "a real item link stays raw")
LH.currentPage = 2
LH.Refresh()
T.eq(window.rows[1].playerText:GetText(), "Bo||b", "a pipe in the older winner is escaped")
T.eq(window.rows[1].itemText:GetText(), "Sword||Tip", "a pipe in a non-link item is escaped")
T.eq(window.rows[1].reasonText:GetText(), string.format("|cff%02x%02x%02x%s|r",
    math.floor(tint.r * 255), math.floor(tint.g * 255), math.floor(tint.b * 255), "Ne||ed"),
    "a pipe in the reason stays inside the color")

LH.filters.search = "no-such-item"
LH.Refresh()
T.eq(LH.currentPage, 1, "changing the search snaps back to page 1")
T.eq(window.countText:GetText(), "0 of 2 entries", "the count is filtered against the whole log")
T.eq(window.emptyLabel:IsShown(), true, "a filter that matches nothing shows the empty label")
LH.filters.search = ""

-- Max's live counts name these strings: Bonus Loot 380, BONUSROLL 19,
-- Bonusbeute 5, Personal Loot - Non tradeable 126, PL 3, empty 6, and one
-- English wait. One row each is enough. Two Bonus Loot rows make that
-- color the group color. RC's German personal-loot lines (Locale/deDE.lua
-- 516-517) are PersoLoot like the English ones.
local gold = { r = 1, g = 0.8, b = 0 }
local dark = { r = 0.2, g = 0.2, b = 0.2 }
local blue = { r = 0.2, g = 0.4, b = 0.9 }
local green = { r = 0.1, g = 0.7, b = 0.2 }
local sources = {
    { reason = "Bonus Loot", color = gold, shown = "BonusLoot" },
    { reason = "Bonus Loot", color = gold, shown = "BonusLoot" },
    { reason = "BONUSROLL", color = dark, shown = "BonusLoot" },
    { reason = "Bonusbeute", shown = "BonusLoot" },
    { reason = "bonus loot", shown = "BonusLoot" },
    { reason = "  Bonus Loot  ", shown = "BonusLoot" },
    { reason = "BoNuSbEuTe", shown = "BonusLoot" },
    { reason = "Personal Loot - Non tradeable", shown = "PersoLoot" },
    { reason = "PL", shown = "PersoLoot" },
    { reason = "Personal Loot - Rejected Trade", shown = "PersoLoot" },
    { reason = "", shown = "No Reason" },
    { reason = nil, shown = "No Reason" },
    { reason = "Candidate is selecting response, please wait", shown = "No Reason" },
    { reason = "Kandidat wählt die Antwort aus, bitte warten", shown = "No Reason" },
    { reason = "BiS Overall", color = gold, shown = "BiS Overall" },
    { reason = "BiS Overall", color = blue, shown = "BiS Overall" },
    { reason = "Mainspec", color = green, shown = "Mainspec" },
    { reason = "Upgrade", color = gold, shown = "Upgrade" },
    { reason = "Upgrade", color = blue, shown = "Upgrade" },
    { reason = "Persönliche Beute – Nicht handelbar", shown = "PersoLoot" },
    { reason = "Persönliche Beute – Handel abgelehnt", shown = "PersoLoot" },
    { reason = "PERSÖNLICHE BEUTE – NICHT HANDELBAR", shown = "PersoLoot" },
}
local log, nBonus, nNone = {}, 0, 0
for i = 1, #sources do
    local src = sources[i]
    if src.shown == "BonusLoot" then nBonus = nBonus + 1 end
    if src.shown == "No Reason" then nNone = nNone + 1 end
    log[i] = {
        id = "reason-" .. i, epoch = 1, time = 1787097600 + i,
        item = "Blade", winner = "P" .. i, reason = src.reason, color = src.color,
    }
end
_G.KART_LootHistory = log
window.rows = {}
window.pageSize = 40
LH.filters.player, LH.filters.playerIds, LH.filters.reason = nil, nil, nil
LH.filters.search, LH.filters.hideBonus = "", false
LH._lastFilterSig = nil
LH.currentPage = 1
LH.Refresh()
local function paintedReason(shown, color)
    if not color then return shown end
    return string.format("|cff%02x%02x%02x%s|r",
        math.floor(color.r * 255), math.floor(color.g * 255), math.floor(color.b * 255), shown)
end
local function rowFor(winner)
    for slot = 1, #window.rows do
        local painted = window.rows[slot]
        if painted and painted:IsShown() and painted.playerText:GetText() == winner then
            return painted
        end
    end
end
for i = 1, #sources do
    local src = sources[i]
    local painted = rowFor("P" .. i)
    -- Only the three mapped names share a color. A clean reason keeps its own.
    local groupColor = (src.shown == "BonusLoot") and gold or src.color
    T.truthy(painted, "a mapped reason paints a row")
    if painted then
        T.eq(painted.reasonText:GetText(), paintedReason(src.shown, groupColor),
            "the row shows " .. src.shown)
    end
    if src.reason == nil then
        T.is_nil(KART_LootHistory[i].reason, "a missing reason stays unset in the log")
    else
        T.eq(KART_LootHistory[i].reason, src.reason, "the stored reason stays raw")
    end
end
T.eq(table.concat(LH.GetUniqueReasons(), "|"),
    "BiS Overall|BonusLoot|Mainspec|No Reason|PersoLoot|Upgrade",
    "the reason menu shows the collapsed names")
-- A filter does not change a group's color. Only the dark BONUSROLL row is
-- left, and it still paints the gold of the most common bonus source.
LH.filters.search = "p3"
LH._lastFilterSig = nil
LH.Refresh()
T.eq(window.countText:GetText(), string.format("1 of %d entries", #sources),
    "the search leaves only the BONUSROLL row")
T.eq(window.rows[1].reasonText:GetText(), paintedReason("BonusLoot", gold),
    "a filtered bonus row keeps the group color of the whole log")
LH.filters.search = ""
-- The vote tooltip shares the rule: a clean reason keeps its own color,
-- a mapped one takes the group color.
local tipUpgrade = LH.RecentFor("P19", 5)[1]
T.eq(tipUpgrade and tipUpgrade.color, blue, "the vote tooltip keeps a clean reason's own color")
local tipPerso = LH.RecentFor("P9", 5)[1]
T.eq(tipPerso and tipPerso.reason, "PersoLoot", "the vote tooltip shows the mapped name")
LH.filters.reason = "BonusLoot"
LH._lastFilterSig = nil
LH.Refresh()
T.eq(window.countText:GetText(), string.format("%d of %d entries", nBonus, #sources),
    "the bonus filter keeps every bonus source")
local bonusJson = LH.BuildRCLootCouncilJSON({ log[1] })
T.truthy(bonusJson:find('"response":"BonusLoot"', 1, true), "JSON maps bonus loot")
T.eq(bonusJson:find('"response":"Bonus Loot"', 1, true), nil,
    "JSON does not export the raw bonus text")
local persoJson = LH.BuildRCLootCouncilJSON({ log[8] })
T.truthy(persoJson:find('"response":"PersoLoot"', 1, true), "JSON maps personal loot")
LH.filters.reason = "No Reason"
LH._lastFilterSig = nil
LH.Refresh()
T.eq(window.countText:GetText(), string.format("%d of %d entries", nNone, #sources),
    "the empty filter keeps a blank reason and both wait lines")
LH.filters.reason = "PersoLoot"
LH._lastFilterSig = nil
LH.Refresh()
T.eq(window.countText:GetText(), string.format("6 of %d entries", #sources),
    "the PersoLoot filter keeps the English and the German lines")
local germanJson = LH.BuildRCLootCouncilJSON({ log[20] })
T.truthy(germanJson:find('"response":"PersoLoot"', 1, true), "JSON maps the German personal loot line")
-- The export maps the reason and keeps the response id raw.
local rawIdJson = LH.BuildRCLootCouncilJSON({
    { id = "raw-id", epoch = 1, time = 1787097600, item = "Blade", winner = "Ann",
      reason = "Bonus Loot", responseID = "BONUSROLL" },
})
T.truthy(rawIdJson:find('"response":"BonusLoot"', 1, true), "JSON maps the bonus reason")
T.truthy(rawIdJson:find('"responseID":"BONUSROLL"', 1, true), "JSON keeps the response id raw")
LH.filters.reason = nil
LH.filters.search = ""
LH._lastFilterSig = nil
LH.historyWindow = nil

-- A layout pass that throws does not leave the guard set: the next pass
-- runs again instead of returning early.
local exportBefore = LH.exportDialog
local passes = 0
LH.historyWindow, LH.exportDialog = setmetatable({}, { __index = function()
    passes = passes + 1
    error("broken window")
end }), nil
pcall(LH.Layout)
T.eq(passes, 1, "a broken window throws inside the layout pass")
pcall(LH.Layout)
T.eq(passes, 2, "the next layout pass runs again")
LH.historyWindow, LH.exportDialog = nil, exportBefore

KARTTEST.RestoreRoster(rosterBefore)
KARTTEST.activeUnit = activeBefore
_G.C_ChatInfo.SendAddonMessage = sendBefore
_G.KART_LootHistory = savedHistory
_G.KART_LootHistoryEpoch = savedEpoch
_G.RCLootCouncil = savedCouncil
_G.RCLootCouncilML = savedMl
_G.KART = savedKart
