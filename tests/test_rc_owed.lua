dofile("tests/rc_stub.lua")

local savedKart = _G.KART
local savedSettings = _G.KART_Settings
local savedCouncil = _G.RCLootCouncil
local savedMl = _G.RCLootCouncilML

local env = setmetatable({}, { __index = _G })
local KART = {}
env.KART = KART
_G.KART = KART
_G.KART_Settings = {}
local function LoadAddonFile(path)
    local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
    setfenv(chunk, env)
    chunk("KeineAhnungRaidTools", KART)
end
LoadAddonFile("RCCompanion.lua")
LoadAddonFile("RCOwed.lua")
local RC = KART.RC

local LINK = "|cffa335ee|Hitem:19019::::::::80:::::::::|h[Thunderfury]|h|r"
local LINK2 = "|cffa335ee|Hitem:17182::::::::80:::::::::|h[Sulfuras]|h|r"
-- Same drop as LINK after uniqueId/level/spec are stripped — what GetTradeTargetItemLink
-- returns once the item is in the winner's trade slots.
local LINK_TRADED = "|cffa335ee|Hitem:19019:::::::4242:80:256:::::::::|h[Thunderfury]|h|r"

local function AsBob()
    KARTTEST.SetRaid({
        { name = "Lead", guid = "Player-1-AAAA", leader = true },
        { name = "Bob",  guid = "Player-1-BBBB" },
        { name = "Ann",  guid = "Player-1-CCCC" },
    })
    KARTTEST.activeUnit = "raid2"
end

local function ResetOwed()
    _G.KART_Settings = _G.KART_Settings or {}
    KART_Settings.rcShowOwedReminder = true
    KARTTEST.inCombat = false
    KARTTEST.rcLootTable = { [1] = { link = LINK }, [2] = { link = LINK2 } }
    KARTTEST.initiatedTrades = {}
    KARTTEST.inRange = {}
    KARTTEST.tradeTargetItems = {}
    RC.EnableOwed()
    local store = RC.EnsureOwedStore()
    wipe(store.items)
    store.dismissed = false
    store.schemaVersion = 1
end

KARTTEST.InstallRC()
KART.L = KART.L or {}
AsBob()
ResetOwed()

RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 1, "winner records the awarded item")
T.eq(RC.OwedItems()[1].link, LINK, "owed row keeps the loot-table link")
T.eq(RC.OwedItems()[1].trader, "Lead-TarrenMill", "owed row names the trader")
T.eq(RC.OwedShouldShow(), true, "winner sees the owed window")

local leadSnap = KARTTEST.activeUnit
KARTTEST.activeUnit = "raid1"
ResetOwed()
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 0, "trader does not get a winner owed row")
T.eq(RC.OwedShouldShow(), false, "trader does not open the winner window")
KARTTEST.activeUnit = leadSnap
ResetOwed()

RC.HandleOwedAward(1, "Bob-TarrenMill", "Bob-TarrenMill")
T.eq(#RC.OwedItems(), 0, "winning your own item is not owed")

RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
KART_Settings.rcShowOwedReminder = false
T.eq(#RC.OwedItems(), 1, "the off switch still keeps the owed list")
T.eq(RC.OwedShouldShow(), false, "the off switch hides the window")
T.eq(RC.OpenOwedWindow(), false, "/kart owed respects the off switch")

KART_Settings.rcShowOwedReminder = true
RC.DismissOwed()
T.eq(RC.OwedShouldShow(), false, "closing the window keeps it closed")
T.eq(RC.OpenOwedWindow(), true, "/kart owed reopens a dismissed list")

RC.DismissOwed()
RC.HandleOwedAward(2, "Bob-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 2, "a second session is a second owed row")
T.eq(RC.OwedShouldShow(), true, "a new win reopens a dismissed window")

RC.HandleOwedAward(1, "Ann-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 1, "re-award to someone else drops our row for that session")
T.eq(RC.OwedItems()[1].session, 2, "the other session stays owed")

RC.HandleOwedIncomingLinks({ LINK2 })
T.eq(#RC.OwedItems(), 0, "receiving the item in trade clears the owed row")

ResetOwed()
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
RC.HandleOwedIncomingLinks({ LINK_TRADED })
T.eq(#RC.OwedItems(), 0, "a traded link whose uniqueId differs from the award still clears the owed row")

ResetOwed()
KARTTEST.rcLootTable = { [1] = { link = LINK }, [2] = { link = LINK } }
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
RC.HandleOwedAward(2, "Bob-TarrenMill", "Lead-TarrenMill")
RC.HandleOwedIncomingLinks({ LINK_TRADED })
T.eq(#RC.OwedItems(), 1, "receiving one copy of a duplicated drop leaves the other owed")

ResetOwed()
local MIDNIGHT = "|cffa335ee|Hitem:249326::::::::80:268::14:8:11946,10390,12043,10255,1540," ..
    "10879,11996:::::|h[Gloombind]|h|r"
local MIDNIGHT_TRADED = "|cffa335ee|Hitem:249326:::::::77:80:268::14:8:11946,10390,12043,10255,1540," ..
    "10879,11996:::::|h[Gloombind]|h|r"
KARTTEST.rcLootTable = { [1] = { link = MIDNIGHT } }
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
RC.HandleOwedIncomingLinks({ MIDNIGHT_TRADED })
T.eq(#RC.OwedItems(), 0, "a Midnight bonus-list link still clears when uniqueId differs")

ResetOwed()
KARTTEST.inCombat = true
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 1, "an award in combat is still recorded")
T.eq(RC.OwedShouldShow(), false, "the window does not pop in combat")
KARTTEST.inCombat = false
RC.OnOwedOutOfCombat()
T.eq(RC.OwedShouldShow(), true, "the window appears after combat if still owed")

ResetOwed()
RC.EnableOwed()
RCLootCouncil.TradeUI:OnAwardReceived(1, "Bob-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 1, "TradeUI OnAwardReceived hook records a win")

KARTTEST.inRange["Lead"] = true
T.eq(RC.TryTradeOwed(1), true, "a click in range opens trade with the trader")
T.eq(KARTTEST.initiatedTrades[1], "Lead", "InitiateTrade uses the short trader name")

RCLootCouncil.TradeUI.isTrading = true
KARTTEST.initiatedTrades = {}
T.eq(RC.TryTradeOwed(1), false, "owed does not InitiateTrade while a trade is already open")
T.eq(#KARTTEST.initiatedTrades, 0, "and does not call InitiateTrade")
RCLootCouncil.TradeUI.isTrading = false

ResetOwed()
RC.EnableOwed()
local origLink = GetTradeTargetItemLink
_G.GetTradeTargetItemLink = function() error("secret trade link") end
local ok = pcall(function()
    RCLootCouncil.TradeUI:OnEvent_UI_INFO_MESSAGE("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE)
end)
_G.GetTradeTargetItemLink = origLink
T.eq(ok, true, "RC TRADE_COMPLETE still runs when a trade link is secret")

AsBob()
ResetOwed()
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
KARTTEST.tradeTargetItems = { LINK }
RCLootCouncil.TradeUI:OnEvent_UI_INFO_MESSAGE("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE)
T.eq(#RC.OwedItems(), 0, "a completed trade still clears the owed row via RC's handler")

ResetOwed()
RC.EnableOwed()
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
KARTTEST.tradeTargetItems = { LINK_TRADED }
KARTTEST.FireEvent("TRADE_TARGET_ITEM_CHANGED", 1)
KARTTEST.tradeTargetItems = {}
RCLootCouncil.TradeUI:OnEvent_UI_INFO_MESSAGE("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE)
T.eq(#RC.OwedItems(), 0, "a trade whose slot links are gone at TRADE_COMPLETE still clears from the earlier snapshot")

-- RC numbers every session from 1 again. The loot table is replaced per boss and emptied at
-- the end of the session, and a re-award after that names only the number.
do
    local HELM = "|cffa335ee|Hitem:19364::::::::80:::::::::|h[Ashkandi]|h|r"
    local function award(session, winner)
        RCLootCouncil.TradeUI:OnAwardReceived(session, winner, "Lead-TarrenMill")
    end
    local function owed()
        local out = {}
        for _, row in ipairs(RC.OwedItems()) do out[#out + 1] = row.link or "?" end
        return table.concat(out, ",")
    end
    ResetOwed()
    KARTTEST.rcLootTable = { { link = LINK } }
    award(1, "Bob-TarrenMill")
    KARTTEST.rcLootTable = {}
    KARTTEST.rcLootTable = { { link = LINK2 }, { link = HELM } }
    award(1, "Ann-TarrenMill")
    T.eq(owed(), LINK, "the next boss's session 1 leaves the item of the last boss owed")
    award(1, "Bob-TarrenMill")
    T.eq(owed(), LINK .. "," .. LINK2, "a win at the same number is a second reminder")
    award(1, "Bob-TarrenMill")
    T.eq(owed(), LINK .. "," .. LINK2, "the same award again adds nothing")
    KARTTEST.rcLootTable = {}
    award(1, "Bob-TarrenMill")
    T.eq(owed(), LINK .. "," .. LINK2, "an award after the session ended still knows its item")
    award(1, "Ann-TarrenMill")
    T.eq(owed(), LINK, "a re-award after the session ended removes that boss's item only")

    -- Boss 2's item went to Ann from the start. Its late re-award is not about boss 1.
    award(1, "Lead-TarrenMill")
    T.eq(owed(), LINK, "a late re-award between others leaves the older item owed")

    -- "Award later": the first word about that drop comes after its session has ended.
    KARTTEST.rcLootTable = { { link = HELM }, { link = LINK2 } }
    award(2, "Ann-TarrenMill")
    KARTTEST.rcLootTable = {}
    award(1, "Ann-TarrenMill")
    T.eq(owed(), LINK, "an item awarded only after the session leaves the older one owed")

    -- After a reload only the saved rows know the item. The newest one with the number is meant.
    ResetOwed()
    KARTTEST.rcLootTable = {}
    local items = RC.OwedItems()
    items[1] = { session = 7, link = LINK, trader = "Lead-TarrenMill" }
    items[2] = { session = 7, link = LINK2, trader = "Lead-TarrenMill" }
    RCLootCouncil.TradeUI:OnAwardReceived(7, "Bob-TarrenMill", "Ann-TarrenMill")
    T.eq(owed(), LINK .. "," .. LINK2, "after a reload a re-award keeps the item")
    T.eq(RC.OwedItems()[2].trader, "Ann-TarrenMill", "and takes the new trader")
    award(7, "Ann-TarrenMill")
    T.eq(owed(), LINK, "after a reload a re-award to someone else removes the newest one")

    -- 4.7.0 saved a row without its item when the session had already ended.
    RC.OwedItems()[1].link = nil
    award(7, "Ann-TarrenMill")
    T.eq(#RC.OwedItems(), 0, "a saved row without an item still goes by its number")
end

-- Each owed hook reports its own fault once and returns to RC.
do
    local reported = {}
    local prevHandler = geterrorhandler
    geterrorhandler = function()
        return function(err) reported[#reported + 1] = err end
    end
    local function faults(tag)
        local n = 0
        for i = 1, #reported do
            if type(reported[i]) == "string" and reported[i]:find(tag, 1, true) then n = n + 1 end
        end
        return n
    end
    local savedAward = RC.HandleOwedAward
    local function awardBoom() error("owed award once") end
    RC.HandleOwedAward = awardBoom
    local awardOk = pcall(function()
        RCLootCouncil.TradeUI:OnAwardReceived(1, "Bob-TarrenMill", "Lead-TarrenMill")
    end)
    pcall(function()
        RCLootCouncil.TradeUI:OnAwardReceived(1, "Bob-TarrenMill", "Lead-TarrenMill")
    end)
    RC.HandleOwedAward = savedAward
    T.eq(awardOk, true, "a KART owed-award error leaves RC's award hook")
    T.eq(faults("owed award once"), 1, "an owed-award error is reported once per session")

    ResetOwed()
    KARTTEST.tradeTargetItems = { LINK }
    KARTTEST.FireEvent("TRADE_TARGET_ITEM_CHANGED", 1)
    KARTTEST.tradeTargetItems = {}
    local savedLinks = RC.HandleOwedIncomingLinks
    local function linksBoom() error("owed links once") end
    RC.HandleOwedIncomingLinks = linksBoom
    local linksOk = pcall(function()
        RCLootCouncil.TradeUI:OnEvent_UI_INFO_MESSAGE("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE)
    end)
    pcall(function()
        RCLootCouncil.TradeUI:OnEvent_UI_INFO_MESSAGE("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE)
    end)
    RC.HandleOwedIncomingLinks = savedLinks
    T.eq(linksOk, true, "a KART owed-links error leaves RC's trade-complete hook")
    T.eq(faults("owed links once"), 1, "an owed-links error is reported once per session")

    local savedWipe = wipe
    local function changedBoom() error("owed snap changed") end
    wipe = changedBoom
    local changedOk = pcall(function() KARTTEST.FireEvent("TRADE_TARGET_ITEM_CHANGED", 1) end)
    pcall(function() KARTTEST.FireEvent("TRADE_TARGET_ITEM_CHANGED", 1) end)
    wipe = savedWipe
    T.eq(changedOk, true, "a snapshot error on a slot change leaves the event")
    T.eq(faults("owed snap changed"), 1, "a slot-change snapshot error is reported once")

    local continued = false
    local savedIncoming = RC.HandleOwedIncomingLinks
    RC.HandleOwedIncomingLinks = function() continued = true end
    local completeWipes = 0
    wipe = function(t)
        completeWipes = completeWipes + 1
        if completeWipes == 1 then error("owed snap complete") end
        return savedWipe(t)
    end
    local completeOk = pcall(function()
        RCLootCouncil.TradeUI:OnEvent_UI_INFO_MESSAGE("UI_INFO_MESSAGE", _G.LE_GAME_ERR_TRADE_COMPLETE)
    end)
    wipe = savedWipe
    RC.HandleOwedIncomingLinks = savedIncoming
    T.eq(completeOk, true, "a snapshot error at trade complete leaves RC's hook")
    T.eq(continued, true, "trade complete still hands the links over after a snapshot error")
    T.eq(faults("owed snap complete"), 1, "a trade-complete snapshot error is reported once")
    geterrorhandler = prevHandler
end

local store = RC.EnsureOwedStore()
store.schemaVersion = nil
store.items = "nope"
store.leftover = true
RC.EnableOwed()
T.eq(RC.EnsureOwedStore().schemaVersion, 1, "a shapeless store is rebuilt")
T.eq(type(RC.EnsureOwedStore().items), "table", "rebuilt store has an items list")

KART_Settings.kartCouncilActive = true
ResetOwed()
RC.HandleOwedAward(1, "Bob-TarrenMill", "Lead-TarrenMill")
T.eq(#RC.OwedItems(), 0, "an inactive companion does not add an owed row")
T.eq(RC.OpenOwedWindow(), false, "an inactive companion does not open the owed window")
T.eq(RC.TryTradeOwed(1), false, "an inactive companion does not start an owed trade")
KARTTEST.tradeTargetItems = { LINK }
KARTTEST.FireEvent("TRADE_TARGET_ITEM_CHANGED", 1)
T.eq(#RC.OwedItems(), 0, "an inactive companion ignores a trade snapshot")
KART_Settings.kartCouncilActive = nil
_G.KART_Settings = savedSettings
_G.KART = savedKart
_G.RCLootCouncil = savedCouncil
_G.RCLootCouncilML = savedMl
