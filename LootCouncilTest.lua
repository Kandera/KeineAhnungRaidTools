local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCTest = KART.LCTest or {}
local Test = KART.LCTest
local LC = KART.LC
local LCSession = KART.LCSession

-- A solo session through the one send site. Placeholder names stay in this
-- file. Nothing here writes the saved history, the export, or KART_LCSession,
-- and nothing here flips kartCouncilActive or registers a prefix.

local ENC = 3470
local DEFAULT_N = 4
local MAX_N = 8
local driving = false
local opening = false
local quiet = false
local testId
local parkedId
local names = {}
local preview
local payloads = {}
local seq = 0
local historyOpen = false

local DROPS = {
    { id = 268229, link = "|cnIQ4:|Hitem:268229::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Skullguard of the Risen Sacrifice]|h|r" },
    { id = 268235, link = "|cnIQ4:|Hitem:268235::::::::90:250::6:4:42:13662:13335:12849::::::|h[Vestment of the Awakening]|h|r" },
    { id = 268208, link = "|cnIQ4:|Hitem:268208::::::::90:250::6:3:6652:13335:12849::::::|h[Strongblood's Ceremonial Cleaver]|h|r" },
    { id = 268216, link = "|cnIQ4:|Hitem:268216::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Cursed Reliquary Cincture]|h|r" },
}

local RAIDERS = {
    { name = "KartRaider01", guid = "Player-1096-0C0A7E01" },
    { name = "KartRaider02", guid = "Player-1096-0C0A7E02" },
    { name = "KartRaider03", guid = "Player-1096-0C0A7E03" },
    { name = "KartRaider04", guid = "Player-1096-0C0A7E04" },
    { name = "KartRaider05", guid = "Player-1096-0C0A7E05" },
    { name = "KartRaider06", guid = "Player-1096-0C0A7E06" },
}

function Test.Driving()
    if not driving then return false end
    -- The open applies before SendRaw, and state.test is set only after that
    -- broadcast returns. opening keeps the open itself on the loopback.
    -- A closed test is still this session until Abort, so the end stays here too.
    if opening then return true end
    local state = LC and LC.State and LC.State()
    return type(state) == "table" and state.test == true
end

-- The save looks at this flag, including during opening, before state.test exists.
function Test.Active()
    return driving
end

function Test.TestId()
    if type(testId) ~= "string" or testId == "" then return nil end
    return testId
end

function Test.ParkedId()
    if type(parkedId) ~= "string" or parkedId == "" then return nil end
    return parkedId
end

function Test.Quiet()
    return quiet
end

function Test.NameOf(guid)
    if not driving then return nil end
    local name = names[guid]
    if type(name) ~= "string" or name == "" then return nil end
    return name
end

function Test.PreviewRows()
    if not driving or type(preview) ~= "table" then return nil end
    return preview
end

function Test.Payloads()
    return payloads
end

-- The one send site calls this instead of AceComm. The text is already the
-- encoded payload. AcceptWire is the real receive path. onSent(nil, 1, 1, true)
-- is the success AceComm reports, so a retry does not arm.
function Test.Loopback(text, onSent)
    if type(text) == "string" then payloads[#payloads + 1] = #text end
    if LC and LC.AcceptWire then
        LC.AcceptWire(text, "RAID", UnitName("player"), UnitGUID("player"))
    end
    if type(onSent) == "function" then onSent(nil, 1, 1, true) end
end

local function Say(line)
    if type(line) ~= "string" then return end
    print(line)
end

local function Busy()
    if driving then return true end
    local state = LC and LC.State and LC.State()
    if type(state) ~= "table" or state.closed or state.test then return false end
    return type(state.sessionId) == "string" and state.sessionId ~= ""
end

local function HideWindows()
    local vote = KART.LCVote
    local panel = KART.LCPanel
    local trade = KART.LCTrade
    if vote and vote.Hide then vote.Hide() end
    if panel and panel.Hide then panel.Hide() end
    if trade and trade.Hide then trade.Hide() end
end

local function HideHistory()
    local lh = KART.LH
    if historyOpen and lh and lh.Toggle then lh.Toggle() end
    historyOpen = false
    preview = nil
end

local function DropList(n)
    local drops, seen = {}, {}
    for i = 1, n do
        local src = DROPS[((i - 1) % #DROPS) + 1]
        seen[src.id] = (seen[src.id] or 0) + 1
        drops[i] = { itemID = src.id, copy = seen[src.id], link = src.link }
    end
    return drops
end

local function People()
    local list = { UnitGUID("player") }
    for i = 1, #RAIDERS do list[#list + 1] = RAIDERS[i].guid end
    return list
end

-- math.random(m, n) is Core/Lua/math.lua:244.
local function Lots(drops, killedAt, raid)
    local lots = {}
    for i = 1, #drops do
        local drop = drops[i]
        local key = LCSession.DropKey(drop.itemID, drop.copy, ENC, killedAt)
        if type(key) == "string" then
            local row = {}
            for g = 1, #raid do
                local guid = raid[g]
                if type(guid) == "string" then row[guid] = math.random(1, 100) end
            end
            lots[key] = row
        end
    end
    return lots
end

local function MarkNames()
    for i = 1, #RAIDERS do names[RAIDERS[i].guid] = RAIDERS[i].name end
end

local function LongNote()
    local parts = {}
    for i = 1, 130 do parts[i] = "ä" end
    return table.concat(parts)
end

local function Inject(kind, body, guid)
    local text = LC.Encode(kind, body, guid, nil)
    if type(text) ~= "string" then return end
    LC.AcceptWire(text, "RAID", names[guid] or guid, guid)
end

local function FillPeople(state)
    local keys = {}
    local drops = state.drops or {}
    for key in pairs(drops) do keys[#keys + 1] = key end
    table.sort(keys)
    local first = keys[1]
    if not first then return end
    local note = LongNote()
    for i = 1, #RAIDERS do
        local guid = RAIDERS[i].guid
        local index = (i % 5) + 2
        local text
        if i == 1 then text = note else text = "Kart note" end
        Inject("CL_ANSWER", {
            kind = "CL_ANSWER",
            dropKey = first,
            playerGUID = guid,
            senderGUID = guid,
            senderNo = 1,
            index = index,
            note = text,
        }, guid)
        Inject("CL_BALLOT", {
            kind = "CL_BALLOT",
            dropKey = first,
            playerGUID = guid,
            senderGUID = guid,
            senderNo = 1,
            candidate = RAIDERS[1].guid,
        }, guid)
        Inject("CL_GEAR", {
            kind = "CL_GEAR",
            playerGUID = guid,
            senderGUID = guid,
            senderNo = 1,
            spec = 250,
            tier = { [5] = DROPS[2].link },
            gear = {
                [6] = DROPS[4].link,
                [16] = DROPS[3].link,
                [17] = DROPS[3].link,
            },
        }, guid)
    end
end

local function OpenBody(n)
    seq = seq + 1
    local killedAt = GetServerTime()
    local me = UnitGUID("player")
    local raid = People()
    local drops = DropList(n)
    return {
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = "test-" .. seq .. "-" .. killedAt,
        encounter = ENC,
        killedAt = killedAt,
        drops = drops,
        raid = raid,
        writer = me,
        sheetHash = LC.HashWithCouncil and LC.HashWithCouncil(raid) or nil,
        lots = Lots(drops, killedAt, raid),
    }
end

local function RememberParked()
    parkedId = nil
    local state = LC and LC.State and LC.State()
    if type(state) ~= "table" or state.test then return end
    if type(state.sessionId) == "string" and state.sessionId ~= "" then
        parkedId = state.sessionId
    end
end

local function GiveUp()
    local junk, prev = testId, parkedId
    driving = false
    opening = false
    testId = nil
    parkedId = nil
    names = {}
    if junk and LC and LC.DropTest then LC.DropTest(junk, prev) end
end

local function Start(n)
    if Busy() then
        Say(KART.L.LC_TEST_BUSY)
        return false
    end
    -- IsInGroup is Wiki.lua:7264. A group is a real raid, so the test does not start.
    if IsInGroup() then
        Say(KART.L.LC_TEST_GROUP)
        return false
    end
    if not LC or not LC.Broadcast or not LCSession or not LCSession.DropKey then return false end
    n = type(n) == "number" and math.floor(n) or DEFAULT_N
    if n < 1 then n = 1 end
    if n > MAX_N then n = MAX_N end
    RememberParked()
    local body = OpenBody(n)
    testId = body.sessionId
    driving = true
    opening = true
    payloads = {}
    MarkNames()
    local ok = LC.Broadcast(body)
    opening = false
    local state = LC.State()
    if not ok or type(state) ~= "table" or state.sessionId ~= testId then
        GiveUp()
        return false
    end
    state.test = true
    FillPeople(state)
    Say(string.format(KART.L.LC_TEST_STARTED, n))
    return true
end

function Test.Abort()
    if not driving and not testId then return end
    local id, prev = testId, parkedId
    driving = false
    opening = false
    quiet = false
    testId = nil
    parkedId = nil
    names = {}
    if id and LC and LC.DropTest then LC.DropTest(id, prev) end
    HideWindows()
    HideHistory()
    -- Local only. Every reason ends here, so the player sees why the windows closed.
    Say(KART.L.LC_TEST_STOPPED)
end

function Test.Stop()
    local state = LC and LC.State and LC.State()
    if driving and type(state) == "table" and state.test and not state.closed then
        LC.Broadcast({
            kind = "CL_ENDED",
            logNo = (state.logNo or 0) + 1,
            generation = state.generation,
            sessionId = state.sessionId,
        })
    end
    Test.Abort()
end

local function Awarded(state)
    local n, total = 0, 0
    local drops = state and state.drops
    if type(drops) ~= "table" or not LCSession or not LCSession.Award then return 0, 0 end
    for key in pairs(drops) do
        total = total + 1
        if LCSession.Award(state, key) then n = n + 1 end
    end
    return n, total
end

function Test.Status()
    local settings = KART_Settings
    local flagOn = settings and settings.kartCouncilActive == true
    local state = LC and LC.State and LC.State()
    local open = type(state) == "table" and type(state.sessionId) == "string"
        and state.sessionId ~= "" and not state.closed
    local awarded, total = Awarded(open and state or nil)
    local writer = "-"
    if open and LC.PersonName then writer = LC.PersonName(state.writer) end
    if writer == "" then writer = "-" end
    local hash = "-"
    if open and type(state.sheetHash) == "string" and state.sheetHash ~= "" then
        hash = state.sheetHash
    end
    local switchWord = KART.L.LC_STATUS_OFF
    if flagOn then switchWord = KART.L.LC_STATUS_ON end
    local testWord = KART.L.LC_STATUS_OFF
    if driving then testWord = KART.L.LC_STATUS_ON end
    local sessionWord = KART.L.LC_STATUS_CLOSED
    if open then sessionWord = KART.L.LC_STATUS_OPEN end
    Say(string.format(KART.L.LC_STATUS_LINE,
        switchWord, testWord, sessionWord, awarded, total, writer, hash))
end

local function SortedKeys(state)
    local keys = {}
    local drops = state and state.drops or {}
    for key in pairs(drops) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

-- Two wins of one raider. The player holds both, so the trade window has one
-- line per drop. CL_GIVEN and CL_HELD go through Broadcast.
local function AwardTwo()
    local state = LC.State()
    if type(state) ~= "table" or not LC.AskAward or not LC.Broadcast then return end
    local me = UnitGUID("player")
    local winner = RAIDERS[1].guid
    local keys = SortedKeys(state)
    local gave = 0
    for i = 1, #keys do
        if gave >= 2 then return end
        if not LCSession.Award(state, keys[i]) then
            if LC.AskAward(keys[i], winner) then
                state = LC.State()
                LC.Broadcast({
                    kind = "CL_HELD",
                    logNo = (state.logNo or 0) + 1,
                    generation = state.generation,
                    sessionId = state.sessionId,
                    dropKey = keys[i],
                    playerGUID = me,
                })
                gave = gave + 1
            end
        end
    end
end

local function ShowHistory()
    preview = {
        {
            id = "kart-preview-1",
            epoch = 1,
            time = GetServerTime(),
            item = DROPS[3].link,
            winner = "KartRaider01",
            player = "KartRaider01-TarrenMill",
            reason = "BIS",
        },
        {
            id = "kart-preview-2",
            epoch = 1,
            time = GetServerTime() - 1,
            item = DROPS[4].link,
            winner = "KartRaider01",
            player = "KartRaider01-TarrenMill",
            reason = "Upgrade",
        },
    }
    local lh = KART.LH
    if lh and lh.Toggle and not historyOpen then
        lh.Toggle()
        historyOpen = true
    elseif lh and lh.Refresh then
        lh.Refresh()
    end
end

local function ShowOne(view)
    if not driving then
        quiet = true
        if not Start(DEFAULT_N) then
            quiet = false
            return
        end
    end
    quiet = true
    HideWindows()
    if view ~= "history" then HideHistory() end
    if view == "vote" then
        if KART.LCVote and KART.LCVote.Show then KART.LCVote.Show() end
    elseif view == "panel" then
        if KART.LCPanel and KART.LCPanel.Show then KART.LCPanel.Show() end
    elseif view == "trade" then
        AwardTwo()
        if KART.LCTrade and KART.LCTrade.Show then KART.LCTrade.Show() end
    elseif view == "history" then
        ShowHistory()
    end
end

function Test.Command(rest)
    local text = type(rest) == "string" and rest:lower() or ""
    if text == "status" then
        Test.Status()
        return
    end
    if text == "stop" or text == "test stop" then
        Test.Stop()
        return
    end
    -- Lua patterns have no alternation. Match the word, then keep the four views.
    local view = text:match("^test%s+(%a+)$")
    if view == "vote" or view == "panel" or view == "trade" or view == "history" then
        ShowOne(view)
        return
    end
    if text == "test" then
        quiet = false
        Start(nil)
        return
    end
    local count = text:match("^test%s+(%d+)$")
    if count then
        quiet = false
        Start(tonumber(count))
        return
    end
end

-- Event.lua:669. Joining a group ends the solo test before any council work.
-- The frame is loaded with the file, including while the switch is off.
local rosterWatch = CreateFrame("Frame")
rosterWatch:SetScript("OnEvent", function()
    if IsInGroup() then Test.Abort() end
end)
rosterWatch:RegisterEvent("GROUP_ROSTER_UPDATE")
