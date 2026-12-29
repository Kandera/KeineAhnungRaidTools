local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCTest = KART.LCTest or {}
local Test = KART.LCTest
local LC = KART.LC
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")

-- A solo session through the one send site. Placeholder names stay in this
-- file. Nothing here writes the saved history, the export, or KART_LCSession,
-- and nothing here flips kartCouncilActive or registers a prefix.

local ENC = 3470
local DEFAULT_N = 5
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
local fillToken = 0
local copies = {}

local DROPS = {
    { id = 268229, link = "|cnIQ4:|Hitem:268229::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Skullguard of the Risen Sacrifice]|h|r" },
    { id = 268235, link = "|cnIQ4:|Hitem:268235::::::::90:250::6:4:42:13662:13335:12849::::::|h[Vestment of the Awakening]|h|r" },
    { id = 268208, link = "|cnIQ4:|Hitem:268208::::::::90:250::6:3:6652:13335:12849::::::|h[Strongblood's Ceremonial Cleaver]|h|r" },
    { id = 268216, link = "|cnIQ4:|Hitem:268216::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Cursed Reliquary Cincture]|h|r" },
    { id = 270909, link = "|cnIQ4:|Hitem:270909::::::::90:250::6:2:13707:13335:1:28:7359:::::|h[Slumbering Coil Curio]|h|r" },
}

-- Head and chest are tier slots. The cleaver fills both weapon slots.
-- The cincture is the waist. A drop that is not open adds neither.
local WORN = {
    [DROPS[1].id] = { slots = { 1 }, tier = { 1 } },
    [DROPS[2].id] = { slots = { 5 }, tier = { 5 } },
    [DROPS[3].id] = { slots = { 16, 17 } },
    [DROPS[4].id] = { slots = { 6 } },
}

-- Real pieces of one set, so the curio completes the 2-set of the first
-- placeholder and the 4-set of the second.
local TIER = {
    { [3] = 271526 },
    { [3] = 271526, [7] = 271527, [10] = 271529 },
}

-- Fixed stand-in classes. A live raider still comes from UnitClass.
local RAIDERS = {
    { name = "KartRaider01", guid = "Player-1096-0C0A7E01", class = "DEATHKNIGHT" },
    { name = "KartRaider02", guid = "Player-1096-0C0A7E02", class = "MAGE" },
    { name = "KartRaider03", guid = "Player-1096-0C0A7E03", class = "PRIEST" },
    { name = "KartRaider04", guid = "Player-1096-0C0A7E04", class = "PALADIN" },
    { name = "KartRaider05", guid = "Player-1096-0C0A7E05", class = "ROGUE" },
    { name = "KartRaider06", guid = "Player-1096-0C0A7E06", class = "SHAMAN" },
}

-- The labels WowUtils ships, by priority.
local WISHES = { "Best in Slot", "Major Upgrade", "Sidegrade", "Catalyst Only", "Do not want" }

-- The player plus the first three placeholders. The other three only answer.
local COUNCIL_N = 3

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

function Test.ClassFile(guid)
    if not driving or type(guid) ~= "string" then return nil end
    for i = 1, #RAIDERS do
        local row = RAIDERS[i]
        if row.guid == guid then return row.class end
    end
    return nil
end

-- Made-up WowUtils data for a placeholder, in the shape of its two getters. The
-- first one also has a note and a sim. nil for everyone else and without a test.
function Test.Wishes(guid)
    if not driving then return nil end
    for i = 1, #RAIDERS do
        if RAIDERS[i].guid == guid then
            local list, sims = {}, nil
            for d = 1, #DROPS do
                local rank = (i + d - 2) % (#WISHES + 1) + 1
                if WISHES[rank] then
                    list[#list + 1] = {
                        itemId = DROPS[d].id, difficultyId = 16,
                        priority = WISHES[rank], priorityId = rank,
                        note = i == 1 and "Kart " .. d or nil,
                    }
                end
            end
            if i == 1 then
                local entry = { gain = 2500, difficultyId = 16 }
                sims = { specs = { [250] = { test = {
                    baseline = 100000, simmedAt = GetServerTime() - 3 * 86400,
                    items = { [DROPS[1].id] = { entry } },
                } } } }
            end
            return { wishlist = list, droptimizers = sims or {} }
        end
    end
    return nil
end

function Test.PreviewRows()
    if not driving or type(preview) ~= "table" then return nil end
    return preview
end

-- The first preview row has candidates, in the shape LootCouncilCandidates.lua stores.
function Test.Candidates(id)
    if id ~= "kart-preview-1" then return nil end
    return table.concat({
        "2",
        "KartRaider01", "DEATHKNIGHT", "BIS", "Kart 1", "3", "2", WISHES[1],
        "KartRaider02", "MAGE", "BIS", "", "1", "1", WISHES[2],
        "KartRaider03", "PRIEST", "Upgrade", "Kart 3", "4", "0", "",
        "KartRaider04", "PALADIN", "Transmog", "", "", "0", WISHES[5],
    }, "\t")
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

-- A running or closed test is replaced. Only a real open session blocks.
local function RealOpen()
    if driving then return false end
    local state = LC and LC.State and LC.State()
    if type(state) ~= "table" or state.closed or state.test then return false end
    return type(state.sessionId) == "string" and state.sessionId ~= ""
end

-- FindBag and the trade tooltip read this while state.test is set. The
-- container API stays the client's own. A row here is not a bag slot.
function Test.Copies()
    local state = LC and LC.State and LC.State()
    if type(state) ~= "table" or state.test ~= true then return nil end
    return copies
end

local function ClearCopies()
    copies = {}
end

local function PlantCopies(state)
    ClearCopies()
    local drops = type(state) == "table" and state.drops or {}
    local pattern = BIND_TRADE_TIME_REMAINING
    local tradeLine = "4 hours"
    if type(pattern) == "string" then
        tradeLine = pattern:gsub("%%%d+%$s", "4 hours"):gsub("%%s", "4 hours")
    end
    local tip = { lines = { { leftText = tradeLine } } }
    for _, drop in pairs(drops) do
        if type(drop) == "table" and type(drop.link) == "string" and drop.link ~= "" then
            copies[#copies + 1] = { link = drop.link, tip = tip }
        end
    end
end

local function HideWindows()
    local vote = KART.LCVote
    local panel = KART.LCPanel
    local trade = KART.LCTrade
    if vote and vote.Hide then vote.Hide() end
    if panel and panel.Hide then panel.Hide() end
    if trade and trade.Hide then trade.Hide() end
end

-- Only a preview this test opened may close. A history the player opened
-- from the Loot tab has the window shown and historyOpen still false.
-- A closed preview stays closed: Toggle on a hidden window would open it.
-- The flag always clears, so a later stop does not inherit the preview.
local function HideHistory()
    local lh = KART.LH
    local window = lh and lh.historyWindow
    local shown = window and window.IsShown and window:IsShown()
    if historyOpen and shown and lh.Toggle then lh.Toggle() end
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

local function CouncilPeople()
    local list = { UnitGUID("player") }
    for i = 1, COUNCIL_N do list[#list + 1] = RAIDERS[i].guid end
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

local function StillFilling(token)
    if token ~= fillToken or not driving then return false end
    local state = LC and LC.State and LC.State()
    return type(state) == "table" and state.test == true and state.sessionId == testId
end

-- C_Timer.After is UITimerDocumentation.lua:8. The callback only injects.
-- It does not broadcast, so a placeholder never reaches the wire.
local function Later(delay, token, fn)
    C_Timer.After(delay, function()
        if not StillFilling(token) then return end
        fn()
    end)
end

local function SortedKeys(state)
    local keys = {}
    local drops = type(state) == "table" and state.drops or {}
    for key in pairs(drops) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

local function TestDeadline()
    return GetServerTime() + KART.LCSession.TRADE_SECONDS
end

-- The player holds every test drop, the way the raid leader holds the copies.
-- Broadcast is the loopback. A later award can then show a trade line.
local function HoldAll(state)
    local me = UnitGUID("player")
    local keys = SortedKeys(state)
    for i = 1, #keys do
        local cur = LC.State()
        if type(cur) ~= "table" then return end
        LC.Broadcast({
            kind = "CL_HELD",
            logNo = (cur.logNo or 0) + 1,
            generation = cur.generation,
            sessionId = cur.sessionId,
            dropKey = keys[i],
            playerGUID = me,
            deadline = TestDeadline(),
        })
    end
end

-- Wiki.lua:5076. A secret value is not a link the panel can show.
local function WornLink(slot)
    if type(GetInventoryItemLink) ~= "function" then return nil end
    local link = KAUtil.ReadableString(GetInventoryItemLink("player", slot))
    if type(link) ~= "string" or link == "" then return nil end
    return link
end

-- The drop itself is never this row's gear. An empty or secret slot stays empty,
-- which the panel paints as a dash.
local function AddWorn(gear, tier, drop)
    local worn = type(drop) == "table" and WORN[drop.itemID]
    if not worn or type(drop.link) ~= "string" then return end
    local function keep(slot)
        local link = WornLink(slot)
        if link and link ~= drop.link then return link end
        return nil
    end
    for i = 1, #worn.slots do
        local link = keep(worn.slots[i])
        if link then gear[worn.slots[i]] = link end
    end
    local slots = worn.tier
    if not slots then return end
    for i = 1, #slots do
        local link = keep(slots[i])
        if link then tier[slots[i]] = link end
    end
end

local function GearBody(person, guid, state)
    local gear, tier = {}, {}
    for _, drop in pairs(state.drops or {}) do AddWorn(gear, tier, drop) end
    if TIER[person] then
        -- Not the player's own pieces: another class set would hide the hint.
        tier = {}
        for slot, id in pairs(TIER[person]) do
            tier[slot] = "item:" .. id .. "::::::::90:250::6:2:13335:12849"
        end
    end
    return {
        kind = "CL_GEAR",
        playerGUID = guid,
        senderGUID = guid,
        senderNo = 1,
        spec = 250,
        tier = tier,
        gear = gear,
    }
end

local function AnswerBody(guid, key, person, dropAt, itemID)
    local text = "Kart " .. person .. " " .. dropAt
    if person == 1 and itemID == DROPS[3].id then text = LongNote() end
    return {
        kind = "CL_ANSWER",
        dropKey = key,
        playerGUID = guid,
        senderGUID = guid,
        senderNo = 1,
        index = ((person + dropAt) % 5) + 2,
        note = text,
    }
end

local function BallotBody(guid, key, person, dropAt)
    local pick = ((person + dropAt - 2) % #RAIDERS) + 1
    return {
        kind = "CL_BALLOT",
        dropKey = key,
        playerGUID = guid,
        senderGUID = guid,
        senderNo = 1,
        candidate = RAIDERS[pick].guid,
    }
end

-- Answers land between 3 s and 8 s so the panel can draw each one.
-- The last placeholder leaves the last drop unanswered.
local function FillPeople(state)
    fillToken = fillToken + 1
    local token = fillToken
    local keys = SortedKeys(state)
    if #keys == 0 then return end
    local jobs = {}
    for i = 1, #RAIDERS do
        local guid = RAIDERS[i].guid
        local gear = GearBody(i, guid, state)
        jobs[#jobs + 1] = function() Inject("CL_GEAR", gear, guid) end
        for d = 1, #keys do
            if i ~= #RAIDERS or d ~= #keys then
                local drop = state.drops[keys[d]]
                local itemID = type(drop) == "table" and drop.itemID
                local answer = AnswerBody(guid, keys[d], i, d, itemID)
                local ballot = i <= COUNCIL_N and BallotBody(guid, keys[d], i, d) or nil
                jobs[#jobs + 1] = function()
                    Inject("CL_ANSWER", answer, guid)
                    if ballot then Inject("CL_BALLOT", ballot, guid) end
                end
            end
        end
    end
    local count = #jobs
    for i = 1, count do
        local delay = 3 + (i - 1) * (5 / count)
        local run = jobs[i]
        Later(delay, token, run)
    end
end

local function OpenBody(drops)
    seq = seq + 1
    local killedAt = GetServerTime()
    local me = UnitGUID("player")
    local raid = People()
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
        sheetHash = LC.HashWithCouncil and LC.HashWithCouncil(CouncilPeople()) or nil,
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
    fillToken = fillToken + 1
    ClearCopies()
    local junk, prev = testId, parkedId
    driving = false
    opening = false
    testId = nil
    parkedId = nil
    names = {}
    if junk and LC and LC.DropTest then LC.DropTest(junk, prev) end
end

local function MayTest()
    if RealOpen() then
        Say(KART.L.LC_TEST_BUSY)
        return false
    end
    -- IsInGroup is Wiki.lua:7264. A group is a real raid, so the test does not start.
    if IsInGroup() then
        Say(KART.L.LC_TEST_GROUP)
        return false
    end
    return true
end

-- drops is what stayed chosen in the /kart loot window. Without it the first n are used.
local function Start(n, drops)
    if not MayTest() then return false end
    if driving then Test.Stop() end
    if not LC or not LC.Broadcast or not LCSession or not LCSession.DropKey then return false end
    n = type(n) == "number" and math.floor(n) or DEFAULT_N
    if n < 1 then n = 1 end
    if n > MAX_N then n = MAX_N end
    RememberParked()
    local body = OpenBody(drops or DropList(n))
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
    -- The open already tried, before this mark existed. This call is the same
    -- builder, once the test is marked, and a repeat sender number is old.
    local loot = KART.LCLoot
    if loot and loot.SendGear then loot.SendGear() end
    PlantCopies(state)
    HoldAll(state)
    FillPeople(state)
    Say(string.format(KART.L.LC_TEST_STARTED, n))
    return true
end

function Test.Abort()
    fillToken = fillToken + 1
    ClearCopies()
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

-- Two wins of one raider. The player already holds every drop. CL_GIVEN and
-- the extra CL_HELD go through Broadcast.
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
                    deadline = TestDeadline(),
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
    if not lh then
        historyOpen = false
        return
    end
    local window = lh.historyWindow
    local shown = window and window.IsShown and window:IsShown()
    if shown then
        if lh.Refresh then lh.Refresh() end
    elseif lh.Toggle then
        lh.Toggle()
    end
    window = lh.historyWindow
    historyOpen = window and window.IsShown and window:IsShown() and true or false
end

-- The panel History button opens the same preview without hiding the panel.
function Test.OpenPreview()
    if not driving then return false end
    ShowHistory()
    return historyOpen
end

-- The window of /kart loot with the test copies. Its button opens the test session.
local function PickLoot()
    if not MayTest() or not KART.LCBags then return end
    if driving then Test.Stop() end
    KART.LCBags.Show(DropList(DEFAULT_N), function(chosen) Start(#chosen, chosen) end)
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
    if view == "loot" then
        quiet = false
        PickLoot()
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
