-- luacheck: globals print
-- Solo test session, one window at a time, and one client reading.
-- The switch stays where it was. Nothing is saved and nothing is announced.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local VESTMENT = 268235
local CINCTURE = 268216
local CLEAVER = 268208
local SKULL = 268229
local RAIDER = "Player-1096-0C0A7E01"
local FILES = {
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilVote.lua",
    "LootCouncilPanel.lua",
    "LootCouncilProbe.lua",
    "LootCouncilTest.lua",
}

local bramor
local lines = {}
local realPrint = print
local realAward
local awardCalls = 0
local realLocale = _G.GetLocale

local function slash(text)
    RaidSim.As(bramor, function()
        bramor.env.SlashCmdList.KART(text)
    end)
end

local function capture()
    lines = {}
    print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
        lines[#lines + 1] = table.concat(parts, "\t")
    end
end

local function release()
    print = realPrint
end

local function saw(fragment)
    for i = 1, #lines do
        if lines[i]:find(fragment, 1, true) then return true end
    end
    return false
end

local function seed()
    local function add(id, name, classID, subclassID, equipLoc, link)
        KARTTEST.AddItem({
            id = id, name = name, link = link, classID = classID, subclassID = subclassID,
            equipLoc = equipLoc, bind = 1, quality = 4, ilvl = 200,
        })
    end
    add(SKULL, "Skullguard of the Risen Sacrifice", 4, 4, "INVTYPE_HEAD",
        "|cnIQ4:|Hitem:268229::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Skullguard of the Risen Sacrifice]|h|r")
    add(VESTMENT, "Vestment of the Awakening", 4, 1, "INVTYPE_ROBE",
        "|cnIQ4:|Hitem:268235::::::::90:250::6:4:42:13662:13335:12849::::::|h[Vestment of the Awakening]|h|r")
    add(CLEAVER, "Strongblood's Ceremonial Cleaver", 2, 1, "INVTYPE_WEAPON",
        "|cnIQ4:|Hitem:268208::::::::90:250::6:3:6652:13335:12849::::::|h[Strongblood's Ceremonial Cleaver]|h|r")
    add(CINCTURE, "Cursed Reliquary Cincture", 4, 4, "INVTYPE_WAIST",
        "|cnIQ4:|Hitem:268216::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Cursed Reliquary Cincture]|h|r")
end

local function dropKey(state, itemID)
    local drops = state and state.drops or {}
    for key, drop in pairs(drops) do
        if type(drop) == "table" and drop.itemID == itemID then return key end
    end
    return nil
end

local function answerOf(state, itemID, guid)
    local key = dropKey(state, itemID)
    local rows = key and state.answers and state.answers[key]
    return rows and rows[guid] or nil
end

local function nkeys(t)
    local n = 0
    if type(t) == "table" then
        for _ in pairs(t) do n = n + 1 end
    end
    return n
end

local function historyCount()
    local store = rawget(bramor.env, "KART_LootHistory")
    return type(store) == "table" and #store or 0
end

-- The harness seeds an empty account table. A test must not put this character in it.
local function savedRow()
    local saved = rawget(bramor.env, "KART_LCSession")
    local by = type(saved) == "table" and saved.byGuid or nil
    if type(by) ~= "table" then return nil end
    return by[bramor.guid]
end

local function stop()
    capture()
    slash("council test stop")
    release()
end

local function restore()
    release()
    _G.GetLocale = realLocale
    if bramor and bramor.KART and bramor.KART.RC and realAward then
        bramor.KART.RC.RequestAward = realAward
    end
    if bramor and bramor.member then
        KARTTEST.solo[bramor.unit] = nil
        if bramor.env and bramor.env.KART_Settings then
            bramor.env.KART_Settings.kartCouncilActive = false
            RaidSim.As(bramor, function()
                if bramor.KART.LC and bramor.KART.LC.SyncBound then bramor.KART.LC.SyncBound() end
            end)
        end
        if bramor.KART.LC and bramor.KART.LC.Reset then bramor.KART.LC.Reset() end
        if bramor.KART.LCLoot and bramor.KART.LCLoot.Reset then bramor.KART.LCLoot.Reset() end
        if bramor.KART.LCTest and bramor.KART.LCTest.Stop then bramor.KART.LCTest.Stop() end
    end
    KARTTEST.confirmedRolls = KARTTEST.confirmedRolls or {}
end

local ok, err = xpcall(function()
    bramor = select(2, F.NewRaid(FILES))
    seed()
    KARTTEST.solo[bramor.unit] = true
    KARTTEST.lootRolls = {}
    local rollsBefore = #KARTTEST.lootRolls
    local chatBefore = #KARTTEST.chat
    local confirmedBefore = #(KARTTEST.confirmedRolls or {})
    local flagBefore = bramor.env.KART_Settings.kartCouncilActive
    realAward = bramor.KART.RC.RequestAward
    bramor.KART.RC.RequestAward = function(...)
        awardCalls = awardCalls + 1
        return realAward(...)
    end

    _G.GetLocale = function() return "deDE" end
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    end)
    bramor.env.KART_Probe = { schemaVersion = 2, leftover = true }
    capture()
    slash("probe")
    release()
    local probe = bramor.env.KART_Probe
    T.eq(type(probe), "table", "the probe writes a row")
    T.eq(probe.schemaVersion, 1, "an unknown schema is replaced")
    T.is_nil(probe.leftover, "the old row is not merged")
    T.eq(type(probe.at), "number", "the probe stores the time")
    T.eq(probe.locale, "deDE", "the probe stores the locale")
    T.eq(type(probe.client), "string", "the probe stores the client")
    T.eq(probe.cbor and probe.cbor.ok, true, "the stub round-trips the thin tables")
    T.eq(probe.font and probe.font.setText, true, "SetText on a fontless line is caught")
    T.is_nil(probe.font.height, "a fontless line has no height here")
    T.eq(type(probe.linkWidth), "number", "a link has a width")
    T.eq(type(probe.card and probe.card.width), "number", "the card line has a width")
    T.is_nil(probe.card.unbounded, "this harness has no unbounded width")
    T.eq(probe.letters and probe.letters.max, 120, "the letter cap is stored")
    T.is_nil(probe.letters.inserted, "this harness has no Insert")
    T.eq(probe.confirmLootRoll, "raid-only", "a roll confirm is not attempted")
    T.eq(#(KARTTEST.confirmedRolls or {}), confirmedBefore, "ConfirmLootRoll was not called")
    T.eq(type(probe.login), "table", "login was copied into the row")
    T.eq(type(probe.realm and probe.realm.name), "string", "the realm field is filled")
    _G.GetLocale = realLocale

    capture()
    slash("council test")
    release()
    KARTTEST.AdvanceTime(0.3)
    local state = bramor.KART.LC.State()
    T.truthy(saw("Testsession offen (4 Items)."), "the start line names four items")
    T.eq(bramor.KART.LCTest.Driving(), true, "the test is driving")
    T.eq(bramor.env.KART_Settings.kartCouncilActive, false, "the switch stays off")
    T.eq(flagBefore, false, "the switch started off")
    T.is_nil(savedRow(), "the test writes no saved session")
    T.eq(#KARTTEST.chat, chatBefore, "the test sends no raid chat")
    T.eq(awardCalls, 0, "the test does not ask RC to award")
    T.eq(#KARTTEST.lootRolls, rollsBefore, "the switch off does not roll")
    T.eq(bramor.KART.LCVote.IsShown(), true, "the vote window opens")
    T.eq(bramor.KART.LCPanel.IsShown(), true, "the panel opens")
    T.eq(bramor.KART.LCTrade.IsShown(), false, "the trade window stays closed")
    T.eq(nkeys(state.drops), 4, "four drops are open")
    T.eq(answerOf(state, VESTMENT, bramor.guid).index, 1, "cloth is an automatic pass")
    T.is_nil(answerOf(state, CINCTURE, bramor.guid), "plate the player can wear stays open")
    T.truthy(answerOf(state, CLEAVER, RAIDER), "a placeholder answered")
    local cleaver = dropKey(state, CLEAVER)
    local note = state.answers[cleaver][RAIDER].note
    T.eq(#note, 240, "the long note is clipped to 120 characters")
    T.eq(#bramor.KART.LCTest.Payloads() > 0, true, "the loopback saw a payload")
    RaidSim.As(bramor, function()
        bramor.KART.LCSession.Write(bramor.KART.LC.State(), nil)
    end)
    T.is_nil(savedRow(), "a write during the test still saves nothing")

    local sessionId = state.sessionId
    capture()
    slash("council test")
    release()
    T.truthy(saw("Es ist schon eine Session offen."), "a second test is refused")
    T.eq(bramor.KART.LC.State().sessionId, sessionId, "the open test stays")

    capture()
    slash("council status")
    release()
    T.truthy(saw("Schalter aus"), "the status line names the switch")
    T.truthy(saw("Test an"), "the status line names the test")
    T.truthy(saw("Session offen"), "the status line names the session")
    T.truthy(saw("0 von 4 vergeben"), "nothing is awarded yet")

    stop()
    T.truthy(saw("Testsession geschlossen."), "stop names the close")
    T.eq(bramor.KART.LCTest.Driving(), false, "stop ends the test")
    T.eq(bramor.KART.LC.State().closed, true, "the session is closed")
    T.eq(bramor.env.KART_Settings.kartCouncilActive, false, "stop leaves the switch off")
    T.eq(bramor.KART.LCVote.IsShown(), false, "stop hides the vote window")
    T.eq(bramor.KART.LCPanel.IsShown(), false, "stop hides the panel")
    KARTTEST.AdvanceTime(0.3)
    T.eq(bramor.KART.LCVote.IsShown(), false, "the delayed refresh does not reopen the vote window")

    capture()
    slash("council test 9")
    release()
    T.eq(nkeys(bramor.KART.LC.State().drops), 8, "the item count stops at eight")
    stop()

    slash("council test vote")
    KARTTEST.AdvanceTime(0.3)
    T.eq(bramor.KART.LCVote.IsShown(), true, "one view opens the vote window")
    T.eq(bramor.KART.LCPanel.IsShown(), false, "one view leaves the panel closed")
    T.eq(bramor.KART.LCTrade.IsShown(), false, "one view leaves the trade window closed")
    stop()

    slash("council test panel")
    KARTTEST.AdvanceTime(0.3)
    T.eq(bramor.KART.LCPanel.IsShown(), true, "one view opens the panel")
    T.eq(bramor.KART.LCVote.IsShown(), false, "the vote window stays closed")
    stop()

    local stored = historyCount()
    slash("council test trade")
    local traded = bramor.KART.LC.State()
    local rows = bramor.KART.LCTrade.Rows(traded, bramor.guid)
    T.eq(#rows.trade, 2, "two wins of one raider are two trade lines")
    T.eq(bramor.KART.LCTrade.IsShown(), true, "the trade view opens the trade window")
    T.eq(bramor.KART.LCVote.IsShown(), false, "the trade view leaves the vote window closed")
    T.eq(historyCount(), stored, "a test award is not stored")
    T.eq(awardCalls, 0, "a test award does not call RC")
    T.eq(#KARTTEST.chat, chatBefore, "a test award sends no chat")
    T.is_nil(savedRow(), "a test award writes no saved session")
    stop()

    slash("council test history")
    local preview = bramor.KART.LH.VisibleRows()
    T.eq(#preview, 2, "the history view is the two placeholders")
    T.eq(preview[1] and preview[1].winner, "KartRaider01", "the placeholder is the winner")
    T.eq(bramor.KART.LH.historyWindow and bramor.KART.LH.historyWindow:IsShown(), true,
        "the history window opens")
    T.eq(historyCount(), stored, "the preview is not stored")
    T.eq(bramor.KART.LCVote.IsShown(), false, "the history view leaves the vote window closed")
    stop()
    T.eq(bramor.KART.LH.historyWindow:IsShown(), false, "stop closes the history window")

    bramor.env.KART_Settings.kartCouncilActive = true
    RaidSim.As(bramor, function() bramor.KART.LC.SyncBound() end)
    capture()
    slash("council test")
    release()
    KARTTEST.AdvanceTime(0.3)
    T.eq(bramor.KART.LCTest.Driving(), true, "a test also runs while the switch is on")
    T.eq(bramor.env.KART_Settings.kartCouncilActive, true, "that test does not change the switch")
    T.is_nil(savedRow(), "the switch being on still does not save the test")
    stop()
    T.eq(bramor.env.KART_Settings.kartCouncilActive, true, "stopping the test leaves the switch on")

    KARTTEST.solo[bramor.unit] = nil
    local realId = "real-session-1"
    local opened
    RaidSim.As(bramor, function()
        opened = bramor.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = realId,
            encounter = 3470,
            killedAt = GetServerTime(),
            writer = bramor.guid,
            drops = { { itemID = SKULL, copy = 1 } },
            raid = { bramor.guid },
        })
    end)
    T.eq(opened, true, "a real session opens")
    T.eq(bramor.KART.LC.State().sessionId, realId, "the real session is current")
    capture()
    slash("council test")
    release()
    T.truthy(saw("Es ist schon eine Session offen."), "a real session refuses the test")
    T.eq(bramor.KART.LCTest.Driving(), false, "the refused test is not driving")
    T.eq(bramor.KART.LC.State().sessionId, realId, "the real session is unchanged")
    T.eq(bramor.KART.LC.State().test, nil, "the real session is not marked as a test")
    T.eq(#KARTTEST.lootRolls, rollsBefore, "the whole test kit rolls nothing")
end, debug.traceback)

restore()
if not ok then error(err, 0) end
