-- luacheck: globals print
-- Solo test session, one window at a time, and one client reading.
-- The switch stays where it was. Nothing is saved and nothing is announced.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local VESTMENT = 268235
local CINCTURE = 268216
local CLEAVER = 268208
local SKULL = 268229
_G.INVTYPE_NON_EQUIP_IGNORE = ""
local CURIO = 270909
local HELM = "|cnIQ4:|Hitem:268229::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Skullguard of the Risen Sacrifice]|h|r"
local BELT = "|cnIQ4:|Hitem:211999::::::::90:250::1:1:1::::::|h[Spare Belt]|h|r"
local RAIDER = "Player-1096-0C0A7E01"
local OUTSIDER = "Player-1096-0C0A7E04"
local LAST = "Player-1096-0C0A7E06"
local FILES = {
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilBags.lua",
    "LootCouncilVote.lua",
    "LootCouncilTier.lua",
    "LootCouncilWishlist.lua",
    "LootCouncilPanel.lua",
    "LootCouncilProbe.lua",
    "LootCouncilTest.lua",
}

local sim, bramor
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
    local function add(id, name, classID, subclassID, equipLoc, link, setID)
        KARTTEST.AddItem({
            id = id, name = name, link = link, classID = classID, subclassID = subclassID,
            equipLoc = equipLoc, bind = 1, quality = 4, ilvl = 200, setID = setID,
        })
    end
    -- The live client names no slot for it: the global string is empty.
    add(CURIO, "Slumbering Coil Curio", 15, 0, "INVTYPE_NON_EQUIP_IGNORE",
        "|cnIQ4:|Hitem:270909::::::::90:250::6:2:13707:13335:1:28:7359:::::|h[Slumbering Coil Curio]|h|r")
    -- Three pieces of one real set.
    add(271526, "Shoulders", 4, 2, "INVTYPE_SHOULDER", "item:271526", 2057)
    add(271527, "Legs", 4, 2, "INVTYPE_LEGS", "item:271527", 2057)
    add(271529, "Gloves", 4, 2, "INVTYPE_HAND", "item:271529", 2057)
    add(SKULL, "Skullguard of the Risen Sacrifice", 4, 4, "INVTYPE_HEAD", HELM, 1980)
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

local function historyShown()
    local lh = bramor and bramor.KART and bramor.KART.LH
    local window = lh and lh.historyWindow
    return window and window.IsShown and window:IsShown() and true or false
end

-- The harness seeds an empty account table. A test must not put this character in it.
local function savedRow()
    local saved = rawget(bramor.env, "KART_LCSession")
    local by = type(saved) == "table" and saved.byGuid or nil
    if type(by) ~= "table" then return nil end
    return by[bramor.guid]
end

local function bootSolo()
    KARTTEST.realm = "TarrenMill"
    KARTTEST.now = 1000
    KARTTEST.timers = {}
    KARTTEST.solo = {}
    KARTTEST.popups = {}
    local raid = RaidSim.New({
        {
            name = "Bramor", realm = "TarrenMill", guid = "Player-1096-0A1B2C3D",
            class = "DEATHKNIGHT", leader = true, locale = "deDE",
        },
    }, FILES)
    RaidSim.Install(raid)
    return raid, raid.byName.Bramor
end

local function prefixes(name)
    local events = bramor.AceComm and bramor.AceComm.callbacks and bramor.AceComm.callbacks.events
    local bucket = events and events[name]
    local n = 0
    if type(bucket) == "table" then
        for _ in pairs(bucket) do n = n + 1 end
    end
    return n
end

local function deliver(prefix, text, sender)
    local events = bramor.AceComm.callbacks and bramor.AceComm.callbacks.events
    local bucket = events and events[prefix]
    RaidSim.As(bramor, function()
        if type(bucket) ~= "table" then return end
        for _, fn in pairs(bucket) do
            fn(prefix, text, "RAID", sender)
        end
    end)
end

local function encode(kind, body)
    local text
    RaidSim.As(bramor, function()
        text = bramor.KART.LC.Encode(kind, body, bramor.guid, nil)
    end)
    return text
end

local function hasKart(rows)
    if type(rows) ~= "table" then return false end
    for i = 1, #rows do
        local row = rows[i]
        if type(row) == "table" then
            if type(row.winner) == "string" and row.winner:find("KartRaider", 1, true) then return true end
            if type(row.player) == "string" and row.player:find("KartRaider", 1, true) then return true end
        end
    end
    return false
end

local function stop()
    capture()
    slash("council test stop")
    release()
end

local prevGuild = KARTTEST.inGuildGroup
local savedSlot
local savedWaist

local function restore()
    release()
    _G.GetLocale = realLocale
    if bramor then bramor.env.WowUtilsAPI = nil end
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
    KARTTEST.inGuildGroup = prevGuild
    if savedSlot ~= nil or KARTTEST.inventory[1] == HELM then
        KARTTEST.inventory[1] = savedSlot
    end
    if savedWaist ~= nil or KARTTEST.inventory[6] == BELT then
        KARTTEST.inventory[6] = savedWaist
    end
end

local ok, err = xpcall(function()
    sim, bramor = bootSolo()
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
        bramor.KART.LCProbe.NoteAddonLoaded()
    end)
    bramor.env.KART_Probe = { schemaVersion = 2, leftover = true }
    capture()
    slash("probe")
    T.eq(lines[#lines], bramor.KART.L.PROBE_SAVED, "probe says the reading is saved")
    release()
    local probe = bramor.env.KART_Probe
    T.eq(type(probe), "table", "the probe writes a row")
    T.eq(probe.schemaVersion, 1, "an unknown schema is replaced")
    T.is_nil(probe.leftover, "the old row is not merged")
    T.eq(type(probe.at), "number", "the probe stores the time")
    T.eq(probe.locale, "deDE", "the probe stores the locale")
    T.eq(type(probe.client), "string", "the probe stores the client")
    T.eq(probe.cbor and probe.cbor.ok, true, "the stub round-trips the thin tables")
    T.eq(probe.font and probe.font.setText, false, "SetText on a fontless line errors")
    T.is_nil(probe.font.height, "a fontless line has no height here")
    local unknownOk = pcall(function()
        UIParent:CreateFontString(nil, "OVERLAY", "NotAFont")
    end)
    T.eq(unknownOk, false, "an unknown font template errors")
    local emptyOk = pcall(function()
        UIParent:CreateFontString(nil, "OVERLAY", "")
    end)
    T.eq(emptyOk, false, "an empty font template errors")
    local bareOk = pcall(function()
        UIParent:CreateFontString(nil, "OVERLAY")
    end)
    T.eq(bareOk, true, "a font string without a template is legal")
    local knownOk, known = pcall(function()
        return UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    end)
    T.eq(knownOk, true, "a known font template is legal")
    local badObject = known and pcall(function() known:SetFontObject("NotAFont") end)
    T.eq(badObject, false, "an unknown font object errors")
    local emptyObject = known and pcall(function() known:SetFontObject("") end)
    T.eq(emptyObject, false, "an empty font object errors")
    if known then known:SetFontObject(nil) end
    local cleared = known and pcall(function() known:SetText("x") end)
    T.eq(cleared, false, "clearing the font object leaves the line without a font")
    T.eq(type(probe.linkWidth), "number", "a link has a width")
    -- The card line is anchored and shown, then read on the next frame.
    KARTTEST.AdvanceTime(0)
    T.eq(type(probe.card and probe.card.width), "number", "the card line has a width")
    T.eq(type(probe.card.unbounded), "number", "the card line records the full width")
    T.eq(probe.card.width <= 120, true, "a wrapped-off line reports at most its box")
    T.eq(probe.card.unbounded > probe.card.width, true, "the unbounded width is the full string")
    -- The card line is a region of the gauge parent on UIParent. Both stay
    -- shown until publish hides them. IsShown is ScriptRegion.lua:179.
    local function probeCard()
        local children = { UIParent:GetChildren() }
        for i = 1, #children do
            local child = children[i]
            if child.GetRegions then
                local regions = { child:GetRegions() }
                for j = 1, #regions do
                    local region = regions[j]
                    if region.GetText and region:GetText()
                        == "KartRaider01 BIS note that is wider than the card" then
                        return child, region
                    end
                end
            end
        end
    end
    local host, cardLine = probeCard()
    T.eq(host ~= nil, true, "the probe card has a parent on UIParent")
    T.eq(cardLine and cardLine.IsShown and cardLine:IsShown(), false,
        "the probe card line is hidden after the reading")
    T.eq(host and host.IsShown and host:IsShown(), false,
        "the probe card parent is hidden after the reading")
    T.eq(probe.letters and probe.letters.max, 120, "the letter cap is stored")
    T.is_nil(probe.letters.inserted, "this harness has no Insert")
    T.eq(probe.confirmLootRoll, "raid-only", "a roll confirm is not attempted")
    T.eq(#(KARTTEST.confirmedRolls or {}), confirmedBefore, "ConfirmLootRoll was not called")
    T.eq(type(probe.login), "table", "login was copied into the row")
    T.eq(type(probe.realm and probe.realm.name), "string", "the realm field is filled")
    T.eq(probe.inRaidAtLoad, false, "ADDON_LOADED outside a raid records that")
    T.eq(probe.inRaidAtEnter, false, "PLAYER_ENTERING_WORLD records IsInRaid")
    T.eq(probe.login.inRaid, false, "the login snapshot records IsInRaid")
    T.is_nil(probe.inRaidAtRoster, "no roster update has been recorded yet")
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("GROUP_ROSTER_UPDATE")
    end)
    capture()
    slash("probe")
    release()
    T.eq(bramor.env.KART_Probe.inRaidAtRoster, false,
        "the first roster update outside a raid records that")
    KARTTEST.solo[bramor.unit] = nil
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("GROUP_ROSTER_UPDATE")
    end)
    capture()
    slash("probe")
    release()
    T.eq(bramor.env.KART_Probe.inRaidAtRoster, false,
        "a later roster update does not replace the first reading")
    RaidSim.As(bramor, function() bramor.KART.LCProbe.NoteAddonLoaded() end)
    capture()
    slash("probe")
    release()
    T.eq(bramor.env.KART_Probe.inRaidAtLoad, true, "ADDON_LOADED inside a raid records that")
    KARTTEST.solo[bramor.unit] = true
    _G.GetLocale = realLocale

    local secret = "You may trade this item with players that were also eligible to loot this item for the next SECRET"
    KARTTEST.AddItem({
        id = 99001, name = secret, link = "item:99001", classID = 4, subclassID = 4,
        equipLoc = "INVTYPE_HEAD", bind = 1, quality = 4, ilvl = 1,
    })
    KARTTEST.bags = { [0] = { "item:99001" } }
    KARTTEST.secretValues[secret] = true
    local prevSecret = _G.issecretvalue
    _G.issecretvalue = function(value)
        return KARTTEST.secretValues[value] == true
    end
    slash("probe")
    local again = bramor.env.KART_Probe
    T.eq(again and again.schemaVersion, 1, "a secret tooltip still stores the row")
    T.eq(again.tradeLine and again.tradeLine.secret, true, "a secret trade line is marked secret")
    T.is_nil(again.tradeLine.line, "a secret trade line is not stored")
    T.eq(again.tradeLine.secrets, 1, "a secret trade line is counted")
    T.eq(again.cbor and again.cbor.ok, true, "the other measurements still ran")
    T.eq(again.confirmLootRoll, "raid-only", "a secret line still does not roll")

    local otherSecret = "A secret item name"
    KARTTEST.AddItem({
        id = 99002, name = otherSecret, link = "item:99002", classID = 4, subclassID = 4,
        equipLoc = "INVTYPE_HEAD", bind = 1, quality = 4, ilvl = 1,
    })
    KARTTEST.AddItem({
        id = 99003, name = "Plain Helm", link = "item:99003", classID = 4, subclassID = 4,
        equipLoc = "INVTYPE_HEAD", bind = 1, quality = 4, ilvl = 1,
    })
    KARTTEST.secretValues[otherSecret] = true
    KARTTEST.bags = { [0] = { "item:99002", "item:99003" } }
    KARTTEST.bagTradeTime["item:99003"] = 3661
    slash("probe")
    local kept = bramor.env.KART_Probe
    T.eq(kept.tradeLine and kept.tradeLine.secret, false, "a secret name does not hide a later trade line")
    T.eq(type(kept.tradeLine.line) == "string" and kept.tradeLine.line:find("You may trade", 1, true) ~= nil, true,
        "the scan keeps looking after a secret line")
    T.eq(kept.tradeLine.secrets, 1, "the secret name is counted")

    KARTTEST.bags = {}
    KARTTEST.bagTradeTime["item:99003"] = nil
    KARTTEST.secretValues[BIND_TRADE_TIME_REMAINING] = true
    slash("probe")
    local hidden = bramor.env.KART_Probe
    T.eq(hidden.tradeLine and hidden.tradeLine.secret, true, "a secret trade pattern marks the search")
    T.is_nil(hidden.tradeLine.line, "a secret trade pattern is not searched")
    _G.issecretvalue = prevSecret
    KARTTEST.secretValues[secret] = nil
    KARTTEST.secretValues[otherSecret] = nil
    KARTTEST.secretValues[BIND_TRADE_TIME_REMAINING] = nil
    KARTTEST.bags = {}

    local function namesCommands(text)
        return type(text) == "string"
            and text:find("/kart council test [n]", 1, true) ~= nil
            and text:find("/kart council test vote||panel||trade||history", 1, true) ~= nil
            and text:find("/kart council stop", 1, true) ~= nil
    end
    T.eq(namesCommands(bramor.KART.L_enUS.HELP_COUNCIL_TEST), true,
        "the English help names the test commands")
    T.eq(namesCommands(bramor.KART.L_deDE.HELP_COUNCIL_TEST), true,
        "the German help names the test commands")
    T.eq(namesCommands(bramor.KART.L_enUS.LC_TEST_STARTED), true,
        "the English start line names the commands")
    T.eq(namesCommands(bramor.KART.L_deDE.LC_TEST_STARTED), true,
        "the German start line names the commands")
    T.eq(bramor.KART.L_enUS.HELP_COUNCIL:find("reopen", 1, true) ~= nil, true,
        "the English help reopens the windows")
    T.eq(bramor.KART.L_deDE.HELP_COUNCIL:find("wieder", 1, true) ~= nil, true,
        "the German help reopens the windows")
    T.is_nil(bramor.KART.L_enUS.LC_TEST_BUSY:find("council stop", 1, true),
        "the English refusal does not name stop")
    T.is_nil(bramor.KART.L_deDE.LC_TEST_BUSY:find("council stop", 1, true),
        "the German refusal does not name stop")
    T.eq(bramor.KART.L_deDE.LC_TEST_BUSY:find("Eine echte Session läuft", 1, true) ~= nil, true,
        "the German refusal names a real session")

    local function snapFns(api)
        local ids = {}
        if type(api) ~= "table" then return ids end
        for key, value in pairs(api) do
            if type(value) == "function" then ids[key] = value end
        end
        return ids
    end
    local containerFns = snapFns(C_Container)
    local tooltipFns = snapFns(C_TooltipInfo)
    local packBefore = C_Container.GetContainerNumSlots(0)
    local function bagsSame(label)
        for key, value in pairs(containerFns) do
            T.eq(C_Container[key], value, label .. " C_Container." .. key)
        end
        for key, value in pairs(tooltipFns) do
            T.eq(C_TooltipInfo[key], value, label .. " C_TooltipInfo." .. key)
        end
        T.eq(C_Container.GetContainerNumSlots(0), packBefore, label .. " backpack size")
    end

    savedSlot = KARTTEST.inventory[1]
    savedWaist = KARTTEST.inventory[6]
    KARTTEST.inventory[1] = HELM
    KARTTEST.inventory[6] = BELT
    local sentAtOpen = #(KARTTEST.sent or {})
    capture()
    slash("council test")
    release()
    KARTTEST.AdvanceTime(0.3)
    local state = bramor.KART.LC.State()
    T.truthy(saw("Testsession offen (5 Items)."), "the start line names five items")
    T.truthy(saw("/kart council test [n]"), "the start line names the counted test")
    T.truthy(saw("/kart council test vote||panel||trade||history"), "the start line names one window")
    T.truthy(saw("/kart council stop"), "the start line names stop")
    T.eq(#(KARTTEST.sent or {}), sentAtOpen, "the test open sends no addon message")
    local mine = state.loadouts[bramor.guid]
    T.eq(mine and mine.gear and mine.gear[1], HELM, "the test sends the player's own head")
    T.eq(mine and mine.tier and mine.tier[1], HELM, "the test sends the player's own tier")
    T.eq(mine and mine.spec, 71, "the own snapshot uses the real spec")
    local skullKey = dropKey(state, SKULL)
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Select(skullKey)
        bramor.KART.LCPanel.Refresh()
    end)
    local ownRow = bramor.KART.LCPanel.CandidateRow(bramor.guid)
    T.eq(ownRow and ownRow.gearLinks and ownRow.gearLinks[1], HELM,
        "the own row shows the worn head")
    T.eq(ownRow and ownRow.cols.tier:GetText(), "1/5", "the own row shows the tier count")
    local tierTip = ownRow and ownRow.tipLines and ownRow.tipLines.tier and ownRow.tipLines.tier[1]
    T.eq(type(tierTip) == "string" and tierTip:find("—", 1, true) == nil, true,
        "the own tier tip names the head")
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
    T.eq(nkeys(state.drops), 5, "five drops are open")
    T.eq(answerOf(state, VESTMENT, bramor.guid).index, 1, "cloth is an automatic pass")
    T.is_nil(answerOf(state, CINCTURE, bramor.guid), "plate the player can wear stays open")
    T.eq(#bramor.KART.LCTest.Payloads() > 0, true, "the loopback saw a payload")
    local wired = #bramor.KART.LCTest.Payloads()
    local sentAtFill = #(KARTTEST.sent or {})
    KARTTEST.AdvanceTime(8)
    state = bramor.KART.LC.State()
    T.eq(#bramor.KART.LCTest.Payloads(), wired, "placeholders stay off the wire")
    T.eq(#(KARTTEST.sent or {}), sentAtFill, "placeholders send no addon message")
    local waiting = 0
    for key in pairs(state.drops) do
        local rows = state.answers and state.answers[key]
        T.eq(nkeys(rows) >= 5, true, "each drop has at least five answers")
        if not (rows and rows[LAST]) then waiting = waiting + 1 end
    end
    T.eq(waiting, 1, "one placeholder leaves one drop waiting")
    RaidSim.As(bramor, function()
        local panel, L = bramor.KART.LCPanel, bramor.KART.L
        local second = "Player-1096-0C0A7E02"
        local function tier(guid)
            local row = panel.CandidateRow(guid)
            return row.cols.tier, row.tipLines.tier
        end
        local function green(cell)
            local r, g, b = cell:GetTextColor()
            return r == 0.35 and g == 0.78 and b == 0.50
        end
        panel.Select(dropKey(state, SKULL))
        panel.Refresh()
        local cell, tip = tier(RAIDER)
        T.eq(cell:GetText(), "1/5", "another drop shows the number of pieces")
        T.eq(green(cell), false, "in the usual color")
        T.eq(#tip, 5, "with the five slots in the tooltip")
        panel.Select(dropKey(state, CURIO))
        panel.Refresh()
        cell, tip = tier(RAIDER)
        T.eq(cell:GetText(), "1>2", "the curio completes the 2-set of the first placeholder")
        T.eq(green(cell), true, "the cell stands out")
        T.eq(#tip, 6, "the tooltip has one more line")
        local curio, single = dropKey(state, CURIO), L.LC_PANEL_ANSWER_ONE
        local answers = state.answers[curio]
        local function status(count)
            state.answers[curio] = {}
            for i = 1, count do state.answers[curio][i] = {} end
            L.LC_PANEL_ANSWER_ONE = "a single answer"
            panel.Refresh()
            L.LC_PANEL_ANSWER_ONE, state.answers[curio] = single, answers
            return panel.DropButton(curio).status:GetText()
        end
        T.eq(status(1), L.LC_PANEL_OPEN .. " · a single answer", "one answer has its own text")
        T.eq(status(2), L.LC_PANEL_OPEN .. " · 2 Antw.", "two have the number")
        panel.Refresh()
        T.eq(panel.DropMeta():find("ilvl", 1, true), 1, "an item without a slot starts with its level")
        T.eq(tip[1].text, string.format(L.LC_TIER_COMPLETES, 2), "which says so")
        cell, tip = tier(second)
        T.eq(cell:GetText(), "3>4", "and the 4-set of the second one")
        T.eq(tip[1].text, "Macht das 4er-Set voll", "in the player's language")
        T.eq(tier(LAST):GetText(), "0/5", "who wears no set piece has none")
        panel.HeaderButton("tier"):Click()
        local one, two = panel.CandidateRow(RAIDER), panel.CandidateRow(second)
        T.eq(two:GetTop() > one:GetTop() and one:GetTop() > panel.CandidateRow(LAST):GetTop(), true,
            "the column still sorts by the number of pieces")
        panel.HeaderButton("answer"):Click()
    end)
    local PLACE = {
        ["Player-1096-0C0A7E01"] = "DEATHKNIGHT",
        ["Player-1096-0C0A7E02"] = "MAGE",
        ["Player-1096-0C0A7E03"] = "PRIEST",
        ["Player-1096-0C0A7E04"] = "PALADIN",
        ["Player-1096-0C0A7E05"] = "ROGUE",
        ["Player-1096-0C0A7E06"] = "SHAMAN",
    }
    local NAME_CLASS = {
        KartRaider01 = "DEATHKNIGHT", KartRaider02 = "MAGE", KartRaider03 = "PRIEST",
        KartRaider04 = "PALADIN", KartRaider05 = "ROGUE", KartRaider06 = "SHAMAN",
    }
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Refresh()
        local hues = {}
        for guid, token in pairs(PLACE) do
            T.eq(bramor.KART.LCTest.ClassFile(guid), token, token .. " is the stand-in class")
            local row = bramor.KART.LCPanel.CandidateRow(guid)
            T.truthy(row and row.cols and row.cols.name, token .. " has a name column")
            if row and row.cols and row.cols.name then
                local r, g, b = row.cols.name:GetTextColor()
                local want = RAID_CLASS_COLORS[token]
                T.eq(r, want.r, token .. " name uses the class red")
                T.eq(g, want.g, token .. " name uses the class green")
                T.eq(b, want.b, token .. " name uses the class blue")
                hues[r] = true
            end
        end
        local hueCount = 0
        for _ in pairs(hues) do hueCount = hueCount + 1 end
        T.eq(hueCount, 6, "the six stand-ins use six colors")
        local voted, voteRow
        for guid in pairs(PLACE) do
            local row = bramor.KART.LCPanel.CandidateRow(guid)
            local tips = row and row.tipLines and row.tipLines.vote
            if type(tips) == "table" and #tips > 0 then
                voted = tips
                voteRow = row
                break
            end
        end
        T.truthy(voted, "a stand-in has a vote tooltip")
        if not voted or not voteRow then return end
        local function matches(line)
            local token = type(line) == "table" and NAME_CLASS[line.text]
            if not token then return false end
            local want = RAID_CLASS_COLORS[token]
            return line.r == want.r and line.g == want.g and line.b == want.b
        end
        local stored = false
        for i = 1, #voted do
            if matches(voted[i]) then stored = true end
        end
        T.eq(stored, true, "the vote tooltip stores a stand-in in class color")
        local kids = { voteRow:GetChildren() }
        local hit
        for i = 1, #kids do
            if kids[i].tipKey == "vote" then hit = kids[i] end
        end
        T.truthy(hit and hit.GetScript and hit:GetScript("OnEnter"), "the vote column has a tip")
        if not hit or not hit.GetScript("OnEnter") then return end
        local seen = {}
        local prevSet, prevAdd = GameTooltip.SetText, GameTooltip.AddLine
        GameTooltip.SetText = function(_, text, r, g, b)
            seen[#seen + 1] = { text = text, r = r, g = g, b = b }
        end
        GameTooltip.AddLine = function(_, text, r, g, b)
            seen[#seen + 1] = { text = text, r = r, g = g, b = b }
        end
        hit:GetScript("OnEnter")(hit)
        GameTooltip.SetText, GameTooltip.AddLine = prevSet, prevAdd
        local painted = false
        for i = 1, #seen do
            if matches(seen[i]) then painted = true end
        end
        T.eq(painted, true, "the vote tooltip paints a stand-in in class color")
    end)
    T.truthy(answerOf(state, CLEAVER, RAIDER), "a placeholder answered")
    local secondAnswer = answerOf(state, CLEAVER, "Player-1096-0C0A7E02")
    T.eq(answerOf(state, CLEAVER, RAIDER).index ~= secondAnswer.index, true,
        "two placeholders pick different answers")
    local worn = state.loadouts[RAIDER]
    T.is_nil(worn.gear and worn.gear[1], "the head slot is not the drop")
    T.is_nil(worn.gear[2], "gear stays a sparse slot map")
    T.is_nil(worn.gear[5], "an empty chest stays empty")
    T.eq(worn.gear[6], BELT, "the waist slot wears the player's other belt")
    T.is_nil(worn.gear[16], "an empty weapon slot stays empty")
    T.is_nil(worn.tier and worn.tier[1], "tier does not repeat the head drop")
    T.is_nil(worn.tier and worn.tier[5], "tier does not repeat the chest drop")
    local slotOf = {
        [SKULL] = { 1 },
        [VESTMENT] = { 5 },
        [CLEAVER] = { 16, 17 },
        [CINCTURE] = { 6 },
    }
    for person = 1, 6 do
        local guid = string.format("Player-1096-0C0A7E%02d", person)
        local row = state.loadouts[guid]
        for itemID, slots in pairs(slotOf) do
            local drop = state.drops[dropKey(state, itemID)]
            for s = 1, #slots do
                local got = row and row.gear and row.gear[slots[s]]
                T.eq(got ~= drop.link, true, "a placeholder gear link is not the drop")
            end
        end
    end
    local skullNow = dropKey(state, SKULL)
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Select(skullNow)
        bramor.KART.LCPanel.Refresh()
    end)
    local placeRow = bramor.KART.LCPanel.CandidateRow(RAIDER)
    T.eq(placeRow and placeRow.cols.gear:GetText(), bramor.KART.L.LC_DASH,
        "the placeholder head is a dash")
    T.eq(#(placeRow.gearLinks or {}), 0, "the placeholder head has no gear link")
    local councilVote = {
        ["Player-1096-0C0A7E01"] = true,
        ["Player-1096-0C0A7E02"] = true,
        ["Player-1096-0C0A7E03"] = true,
    }
    for key in pairs(state.drops) do
        local votes = state.ballots and state.ballots[key] or {}
        local voteCount = 0
        for guid in pairs(votes) do
            voteCount = voteCount + 1
            T.eq(councilVote[guid], true, "a vote comes from a council placeholder")
        end
        T.eq(voteCount, 3, "three council placeholders vote")
    end
    local cleaver = dropKey(state, CLEAVER)
    RaidSim.As(bramor, function()
        local LC = bramor.KART.LC
        local text = LC.Encode("CL_BALLOT", {
            kind = "CL_BALLOT",
            dropKey = cleaver,
            playerGUID = OUTSIDER,
            senderNo = 1,
            candidate = RAIDER,
        }, OUTSIDER, nil)
        LC.AcceptWire(text, "RAID", "KartRaider04", OUTSIDER)
    end)
    state = bramor.KART.LC.State()
    local outside = state.ballots and state.ballots[cleaver]
    T.is_nil(outside and outside[OUTSIDER], "a ballot from outside the council is dropped")
    local note = state.answers[cleaver][RAIDER].note
    T.eq(#note, 240, "the long note is clipped to 120 characters")
    RaidSim.As(bramor, function()
        bramor.KART.LCSession.Write(bramor.KART.LC.State(), nil)
    end)
    T.is_nil(savedRow(), "a write during the test still saves nothing")

    local sessionId = state.sessionId
    capture()
    slash("council test")
    release()
    T.truthy(saw("Testsession offen (5 Items)."), "a running test is replaced")
    T.eq(saw("Eine echte Session läuft."), false, "a running test is not a real session")
    T.eq(bramor.KART.LC.State().sessionId == sessionId, false, "the replacement is a new session")
    T.is_nil(bramor.KART.LC.State(sessionId), "the replaced test session is gone")
    T.eq(bramor.KART.LCTest.Driving(), true, "the replacement is driving")

    -- × in a test follows the live rule: one bar per window, the vote bar stays.
    KARTTEST.AdvanceTime(0.3)
    RaidSim.As(bramor, function()
        local windows = bramor.KART.LCWindows
        local vote, panel = bramor.KART.LCVote.Window(), bramor.KART.LCPanel.Window()
        T.eq(vote:IsShown() and panel:IsShown(), true, "the test shows both windows")
        vote.close:Click()
        panel.close:Click()
        T.eq(vote:IsShown() and windows.Minimized(vote), true, "× leaves the vote bar in a test")
        T.eq(panel:IsShown() and windows.Minimized(panel), true, "× leaves the panel bar in a test")
        vote.close:Click()
        panel.close:Click()
        T.eq(vote:IsShown(), true, "the vote bar stays in a test")
        T.eq(panel:IsShown(), false, "× on the bar closes the panel in a test")
        bramor.env.SlashCmdList.KART("council")
        T.eq(panel:IsShown(), true, "the slash opens the panel in a test")
        T.eq(windows.Minimized(vote) or windows.Minimized(panel), false,
            "the slash opens both windows full in a test")
        bramor.KART.LCTrade.Hide()
    end)

    capture()
    slash("council status")
    release()
    T.truthy(saw("Schalter aus"), "the status line names the switch")
    T.truthy(saw("Test an"), "the status line names the test")
    T.truthy(saw("Session offen"), "the status line names the session")
    T.truthy(saw("0 von 5 vergeben"), "nothing is awarded yet")

    state = bramor.KART.LC.State()
    local awardKeys = {}
    for key in pairs(state.drops) do awardKeys[#awardKeys + 1] = key end
    table.sort(awardKeys)
    local openCount, readyLines, shownLines, paintedReady = 0, 0, 0, 0
    RaidSim.As(bramor, function()
        for i = 1, #awardKeys do
            bramor.KART.LCPanel.Select(awardKeys[i], RAIDER)
            bramor.KART.LCPanel.AwardButton():Click()
        end
        openCount = bramor.KART.LCTrade.OpenCount()
        for i = 1, #awardKeys do
            if bramor.KART.LCTrade.RowStatus(awardKeys[i]) == "ready" then
                readyLines = readyLines + 1
            end
        end
        local card = bramor.KART.LCTrade.CardFrame(1)
        local nr, ng, nb
        if card and card.name then nr, ng, nb = card.name:GetTextColor() end
        local dk = RAID_CLASS_COLORS.DEATHKNIGHT
        T.eq(nr, dk and dk.r, "the trade card uses the stand-in class red")
        T.eq(ng, dk and dk.g, "the trade card uses the stand-in class green")
        T.eq(nb, dk and dk.b, "the trade card uses the stand-in class blue")
        local rows = bramor.KART.LCTrade.RowTexts()
        shownLines = #rows
        for i = 1, #rows do
            local row = rows[i]
            if row.status == bramor.KART.L.LC_TRADE_READY
                and type(row.name) == "string" and row.name ~= "" then
                paintedReady = paintedReady + 1
            end
        end
    end)
    state = bramor.KART.LC.State()
    local awardedRows = bramor.KART.LCTrade.Rows(state, bramor.guid)
    T.eq(#awardedRows.trade, 5, "five panel awards are five trade lines")
    T.eq(bramor.KART.LCTrade.IsShown(), true, "the trade window shows the five lines")
    T.eq(openCount, 5, "the trade window counts five open lines")
    T.eq(readyLines, 5, "each planted copy is ready to trade")
    T.eq(bramor.KART.L.LC_TRADE_READY, "Bereit", "the ready status says Bereit")
    T.eq(bramor.KART.L.LC_VOTE_TITLE, "Loot", "the vote window is titled Loot in German too")
    T.eq(shownLines, 5, "the trade window paints five lines")
    T.eq(paintedReady, 5, "each painted row names its item and says Bereit")
    T.eq(bramor.KART.LCTrade.IsShown(), true,
        "an award to a placeholder opens the trade window")
    local handoff = false
    RaidSim.As(bramor, function()
        local btn = bramor.KART.LCTrade.TradeButton(1)
        handoff = btn and btn:IsEnabled() or false
        bramor.KART.LCTrade.Hide()
    end)
    T.eq(handoff, false, "the handoff stays out of reach in a test")
    T.eq(bramor.KART.LCTrade.IsShown(), false, "the close button hides the trade window")
    slash("council")
    T.eq(bramor.KART.LCTrade.IsShown(), true,
        "council reopens the trade window while a line is open")
    KARTTEST.AdvanceTime(4)
    T.eq(bramor.KART.LCTrade.IsShown(), true,
        "a test trade window stays open past three seconds")
    RaidSim.As(bramor, function()
        local window = bramor.KART.LCTrade.Frame()
        window.close:Click()
        T.eq(window:IsShown() and bramor.KART.LCWindows.Minimized(window), true,
            "× leaves the trade bar in a test too")
        window.close:Click()
        T.eq(window:IsShown(), false, "× on the bar closes it in a test too")
        bramor.KART.LCTrade.Show()
    end)
    bagsSame("an open test")

    stop()
    T.eq(bramor.KART.LCTrade.IsShown(), false, "stop closes the trade window")
    slash("council test")
    -- test_lc_replay.lua loads raidsim again, so AcceptPopup reads that copy's
    -- dialog table. This client's confirm is the one the click just showed.
    local endAsked = false
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.EndButton():Click()
        for i = #KARTTEST.popups, 1, -1 do
            local row = KARTTEST.popups[i]
            if row.which == "KART_LC_END_CONFIRM" and row.owner == KARTTEST.activeUnit then
                table.remove(KARTTEST.popups, i)
                endAsked = true
                break
            end
        end
        local dlg = bramor.env.StaticPopupDialogs and bramor.env.StaticPopupDialogs.KART_LC_END_CONFIRM
        if dlg and dlg.OnAccept then dlg.OnAccept() end
    end)
    T.eq(endAsked, true, "ending with open drops asks first")
    T.eq(bramor.KART.LC.State().closed, true, "the panel ends the test session")
    T.eq(bramor.KART.LCTest.Driving(), true, "ending the session leaves the test armed")
    bagsSame("a closed test")
    local endedId = bramor.KART.LC.State().sessionId
    capture()
    slash("council test")
    release()
    T.truthy(saw("Testsession offen (5 Items)."), "an ended test does not block the next one")
    T.eq(saw("Eine echte Session läuft."), false, "an ended test is not called a real session")
    T.eq(bramor.KART.LC.State().closed, false, "the new test is open")
    T.eq(bramor.KART.LC.State().sessionId == endedId, false, "the new test is a new session")

    stop()
    T.truthy(saw("Testsession geschlossen."), "stop names the close")
    T.eq(bramor.KART.LCTest.Driving(), false, "stop ends the test")
    bagsSame("a stopped test")
    T.is_nil(bramor.KART.LC.State(), "stop removes the test session")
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
    local panelHistory = bramor.KART.LCPanel.HistoryButton()
    T.eq(panelHistory and panelHistory:IsShown(), true, "the test panel shows history")
    T.eq(panelHistory.label:GetText(), "Historie", "the test panel captions history in german")
    local beforeClick = historyCount()
    RaidSim.As(bramor, function() panelHistory:Click() end)
    local fromPanel = bramor.KART.LH.VisibleRows()
    T.eq(#fromPanel, 2, "the panel button opens the two placeholders")
    T.eq(fromPanel[1] and fromPanel[1].winner, "KartRaider01", "the panel preview names the winner")
    T.eq(bramor.KART.LH.historyWindow and bramor.KART.LH.historyWindow:IsShown(), true,
        "the panel button shows the history window")
    T.eq(historyCount(), beforeClick, "the panel preview is not stored")
    T.eq(bramor.KART.LCPanel.IsShown(), true, "the panel stays open beside the preview")
    stop()
    T.eq(bramor.KART.LH.historyWindow:IsShown(), false, "stop closes the preview the panel opened")

    local stored = historyCount()
    RaidSim.ClearLog(sim)
    slash("council test trade")
    local traded = bramor.KART.LC.State()
    local rows = bramor.KART.LCTrade.Rows(traded, bramor.guid)
    T.eq(#rows.trade, 2, "two wins of one raider are two trade lines")
    T.eq(bramor.KART.LCTrade.IsShown(), true, "the trade view opens the trade window")
    T.eq(bramor.KART.LCVote.IsShown(), false, "the trade view leaves the vote window closed")
    for i, row in ipairs(rows.trade) do
        T.eq(row.deadline and row.deadline - GetServerTime(), 14400, "test line " .. i .. " has its trade time")
    end
    T.eq(bramor.KART.LCTrade.RowTexts()[1].clock, "4h 00m", "and the window shows it running")
    KARTTEST.AdvanceTime(1)
    T.eq(#sim.log, 0, "the trade view sends nothing")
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

    slash("council test history")
    RaidSim.As(bramor, function() bramor.KART.LH.historyWindow:Hide() end)
    T.eq(historyShown(), false, "the close button hides the preview")
    stop()
    T.eq(historyShown(), false, "stop leaves a closed preview closed")

    slash("council test history")
    RaidSim.As(bramor, function() bramor.KART.LH.Toggle() end)
    T.eq(historyShown(), false, "toggle hides the preview")
    slash("council test vote")
    T.eq(historyShown(), false, "the vote view leaves a closed preview closed")
    stop()

    slash("council test history")
    RaidSim.As(bramor, function()
        bramor.KART.LH.historyWindow:Hide()
        bramor.KART.LCTest.Abort()
    end)
    T.eq(historyShown(), false, "abort leaves a closed preview closed")

    -- The Loot tab button's click is LH.Toggle and nothing else.
    RaidSim.As(bramor, function()
        local toggle = bramor.KART.LH.Toggle
        if historyShown() then toggle() end
        toggle()
    end)
    T.eq(historyShown(), true, "the loot tab opens the stored history")
    slash("council test panel")
    T.eq(historyShown(), true, "a test panel leaves the player's history open")
    stop()
    T.eq(historyShown(), true, "stop leaves the player's history open")
    RaidSim.As(bramor, function() bramor.KART.LH.Toggle() end)
    T.eq(historyShown(), false, "the loot tab closes the stored history again")

    T.eq(prefixes("KARTCL"), 0, "a test with the switch off leaves no KARTCL handler")
    T.eq(prefixes("KARTCLB"), 0, "a test with the switch off leaves no KARTCLB handler")

    bramor.env.KART_Settings.lcSheet = { council = false, distributor = bramor.guid }
    slash("council test")
    T.eq(bramor.KART.LCTest.Driving(), true, "the distributor test is driving")
    T.eq(bramor.env.KART_Settings.kartCouncilActive, false, "the distributor test leaves the switch off")
    local published
    RaidSim.As(bramor, function()
        published = bramor.KART.LC.PublishSheet({ council = false, distributor = bramor.guid })
    end)
    T.eq(published, true, "the saved distributor publishes an off sheet")
    T.eq(bramor.KART.LCTest.Driving(), true, "the off sheet leaves the test running")
    T.eq(prefixes("KARTCL"), 0, "an off sheet during a test registers no KARTCL handler")
    T.eq(prefixes("KARTCLB"), 0, "an off sheet during a test registers no KARTCLB handler")
    T.eq(bramor.env.KART_Settings.kartCouncilActive, false, "the off sheet leaves the switch off")
    stop()

    bramor.env.KART_Settings.kartCouncilActive = true
    RaidSim.As(bramor, function() bramor.KART.LC.SyncBound() end)
    capture()
    slash("council test")
    release()
    KARTTEST.AdvanceTime(0.3)
    T.eq(bramor.KART.LCTest.Driving(), true, "a test also runs while the switch is on")
    T.eq(bramor.env.KART_Settings.kartCouncilActive, true, "that test does not change the switch")
    T.is_nil(savedRow(), "the switch being on still does not save the test")
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
    end)
    T.is_nil(savedRow(), "logout during a test saves nothing")
    stop()
    T.eq(bramor.env.KART_Settings.kartCouncilActive, true, "stopping the test leaves the switch on")

    KARTTEST.solo[bramor.unit] = nil
    capture()
    slash("council test")
    release()
    T.truthy(saw("Du bist in einer Gruppe."), "a group refuses the test")
    T.eq(bramor.KART.LCTest.Driving(), false, "the refused group test is not driving")
    T.is_nil(bramor.KART.LC.State(), "a group refusal opens nothing")

    local realId = "real-session-1"
    local other = "Player-1096-0B00B00B"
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
            drops = { { itemID = SKULL, copy = 1, link = "|cnIQ4:|Hitem:268229::::::::90:250::6:5:6652:13696:13662:13335:12849::::::|h[Skullguard of the Risen Sacrifice]|h|r" } },
            raid = { bramor.guid, other },
        })
    end)
    T.eq(opened, true, "a real session opens")
    T.eq(bramor.KART.LC.State().sessionId, realId, "the real session is current")
    capture()
    slash("council test")
    release()
    T.truthy(saw("Eine echte Session läuft."), "a real session refuses the test")
    T.eq(saw("council stop"), false, "the refusal does not name council stop")
    T.eq(bramor.KART.LCTest.Driving(), false, "the refused test is not driving")
    T.eq(bramor.KART.LC.State().sessionId, realId, "the real session is unchanged")
    T.eq(bramor.KART.LC.State().test, nil, "the real session is not marked as a test")

    local realKey = dropKey(bramor.KART.LC.State(), SKULL)
    local asked
    RaidSim.As(bramor, function()
        asked = bramor.KART.LC.AskAward(realKey, other)
        local cur = bramor.KART.LC.State()
        bramor.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = (cur.logNo or 0) + 1,
            generation = cur.generation,
            sessionId = cur.sessionId,
            dropKey = realKey,
            playerGUID = bramor.guid,
        })
        cur = bramor.KART.LC.State()
        bramor.KART.LC.Broadcast({
            kind = "CL_ENDED",
            logNo = (cur.logNo or 0) + 1,
            generation = cur.generation,
            sessionId = cur.sessionId,
        })
    end)
    T.eq(asked, true, "the real session awards someone else")
    T.eq(bramor.KART.LC.State().closed, true, "the real session is closed")
    T.eq(#bramor.KART.LCTrade.Rows(bramor.KART.LC.State(), bramor.guid).trade, 1,
        "the closed session has a trade line")

    KARTTEST.solo[bramor.unit] = true
    slash("council test trade")
    T.eq(bramor.KART.LC.State().test, true, "the trade view is the test")
    T.eq(#bramor.KART.LCTrade.CarryExport(), 0, "a test start does not carry the parked session")
    -- An older carried row is not listed during a test, and is not read
    -- against the test copies.
    local testCopy = bramor.KART.LCTest.Copies()[1]
    local testLink = testCopy and testCopy.link
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        trade.CarryInstall({ {
            dropKey = "carried-under-test", sessionId = "older", killedAt = GetServerTime(),
            itemID = tonumber(tostring(testLink):match("item:(%d+)")) or 1, link = testLink,
            winnerGUID = other, holderGUID = bramor.guid,
        } })
        local listed = false
        for _, row in ipairs(trade.Shown().trade) do
            if row.dropKey == "carried-under-test" then listed = true end
        end
        T.eq(listed, false, "a test lists no carried row")
        T.is_nil(trade.RowStatus("carried-under-test"), "a carried row is not ready against the test copies")
        trade.CarryInstall(nil)
    end)
    local testSession = bramor.KART.LC.State().sessionId
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
    end)
    local parked = savedRow()
    T.eq(type(parked) == "table" and parked.session and parked.session.sessionId, realId,
        "logout during a test saves the parked session")
    T.is_nil(parked.session.test, "logout does not save the test mark")
    T.is_nil(parked.carry, "logout during a test saves no carried rows")
    T.eq(parked.session.sessionId == testSession, false, "logout does not save the test session")
    bramor.KART.LC.Reset()
    RaidSim.As(bramor, function()
        bramor.KART.LC.Load()
    end)
    local loaded = bramor.KART.LC.State()
    T.eq(loaded and loaded.sessionId, realId, "load restores the parked session")
    T.eq(#bramor.KART.LCTrade.Rows(loaded, bramor.guid).trade, 1,
        "the parked trade line survives the reload")
    stop()
    local back = bramor.KART.LC.State()
    T.eq(back and back.sessionId, realId, "stop restores the real session")
    T.eq(bramor.KART.LCTest.Driving(), false, "stop leaves the test")
    local visible = bramor.KART.LH.VisibleRows()
    T.eq(hasKart(visible), false, "the history has no KartRaider")
    T.eq(#visible >= 1, true, "the real award is in the history")
    local json = bramor.KART.LH.BuildRCLootCouncilJSON(visible)
    T.eq(type(json) == "string" and json:find("KartRaider", 1, true) ~= nil, false,
        "the export has no KartRaider")
    local tradeRows = bramor.KART.LCTrade.Rows(back, bramor.guid)
    T.eq(#tradeRows.trade, 1, "the real trade line is back")
    T.eq(tradeRows.trade[1].winnerGUID, other, "the trade line is not a placeholder")
    RaidSim.As(bramor, function()
        T.eq(#bramor.KART.LCTrade.Shown().trade, 1, "the real trade line is listed once after the test")
    end)
    T.eq(#KARTTEST.lootRolls, rollsBefore, "the test kit has not rolled yet")

    bramor.KART.LC.Reset()
    KARTTEST.solo[bramor.unit] = true
    slash("council test")
    local duringId = bramor.KART.LC.State().sessionId
    local sentBefore = #RaidSim.Sent(sim, "CL_ENDED")
    local payloadsBefore = #bramor.KART.LCTest.Payloads()
    KARTTEST.solo[bramor.unit] = nil
    capture()
    deliver("KARTCL", encode("CL_OPENED", {
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = "real-during-test",
        encounter = 3470,
        killedAt = GetServerTime(),
        writer = bramor.guid,
        drops = { { itemID = SKULL, copy = 1 } },
        raid = { bramor.guid },
    }), "Bramor-TarrenMill")
    release()
    T.truthy(saw("Testsession geschlossen."), "a real open says the test closed")
    T.eq(bramor.KART.LCTest.Driving(), false, "a real open ends the test")
    T.eq(bramor.KART.LC.State().sessionId, "real-during-test", "the real session is current")
    T.is_nil(bramor.KART.LC.State().test, "the real session is not a test")
    T.is_nil(bramor.KART.LC.State(duringId), "the test session is gone")
    T.eq(#RaidSim.Sent(sim, "CL_ENDED"), sentBefore, "ending the test sends nothing")
    T.eq(#bramor.KART.LCTest.Payloads(), payloadsBefore, "ending the test loops nothing back")
    local answerKey = dropKey(bramor.KART.LC.State(), SKULL)
    deliver("KARTCL", encode("CL_ANSWER", {
        kind = "CL_ANSWER",
        dropKey = answerKey,
        playerGUID = bramor.guid,
        senderGUID = bramor.guid,
        senderNo = 1,
        index = 2,
    }), "Bramor-TarrenMill")
    T.eq(bramor.KART.LC.State().answers[answerKey][bramor.guid].index, 2,
        "the writer's answer lands on the real session")

    bramor.KART.LC.Reset()
    KARTTEST.solo[bramor.unit] = true
    slash("council test")
    T.eq(bramor.KART.LCTest.Driving(), true, "the roll test is driving")
    KARTTEST.solo[bramor.unit] = nil
    KARTTEST.inGuildGroup = true
    if KARTTEST.instance then KARTTEST.instance.instanceType = "raid" end
    KARTTEST.rolls[268208] = {
        link = "|cnIQ4:|Hitem:268208::::::::90:250::6:3:6652:13335:12849::::::|h[Strongblood's Ceremonial Cleaver]|h|r",
        canNeed = true, canGreed = true, canTransmog = false,
    }
    capture()
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", 268208, 0, nil)
    end)
    KARTTEST.AdvanceTime(0.05)
    release()
    T.truthy(saw("Testsession geschlossen."), "a loot roll says the test closed")
    T.eq(bramor.KART.LCTest.Driving(), false, "a loot roll ends the test")
    T.eq(#KARTTEST.lootRolls, rollsBefore + 1, "the roll is a normal roll")
    T.eq(KARTTEST.lootRolls[#KARTTEST.lootRolls].rollType, LOOT_ROLL_TYPE_NEED,
        "the holder needs the cleaver")

    bramor.KART.LC.Reset()
    KARTTEST.solo[bramor.unit] = true
    slash("council test")
    capture()
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("GROUP_ROSTER_UPDATE")
    end)
    release()
    T.eq(bramor.KART.LCTest.Driving(), true, "a roster update outside a group leaves the test")
    T.eq(saw("Testsession geschlossen."), false, "that update says nothing")
    local quietBefore = #bramor.KART.LCTest.Payloads()
    KARTTEST.solo[bramor.unit] = nil
    capture()
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("GROUP_ROSTER_UPDATE")
    end)
    release()
    T.eq(bramor.KART.LCTest.Driving(), false, "a roster update ends the test")
    T.eq(#bramor.KART.LCTest.Payloads(), quietBefore, "the roster end sends nothing")
    T.truthy(saw("Testsession geschlossen."), "the roster end says the test closed")

    bramor.KART.LC.Reset()
    if bramor.KART.LCLoot.Reset then bramor.KART.LCLoot.Reset() end
    -- Solo has no raid leader, so a real open is refused. The leader is in the group.
    KARTTEST.solo[bramor.unit] = nil
    KARTTEST.inventory[1] = HELM
    bramor.env.KART_Settings.kartCouncilActive = true
    RaidSim.As(bramor, function() bramor.KART.LC.SyncBound() end)
    -- Earlier opens in this file can leave a bulk snapshot queued. A quiet
    -- client sends at once, which is what Boot gives every client.
    KARTTEST.AdvanceTime(6)
    if bramor.CTL then
        bramor.CTL.avail = bramor.CTL.BURST
        bramor.CTL.HardThrottlingBeginTime = -math.huge
    end
    local gearBefore = #RaidSim.Sent(sim, "CL_GEAR")
    local realGear
    RaidSim.As(bramor, function()
        realGear = bramor.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "real-own-gear",
            encounter = 3470,
            killedAt = GetServerTime(),
            writer = bramor.guid,
            drops = { { itemID = SKULL, copy = 1, link = HELM } },
            raid = { bramor.guid },
            sheetHash = bramor.KART.LC.HashWithCouncil({ bramor.guid }),
        })
    end)
    T.eq(realGear, true, "the writer opens a real session")
    KARTTEST.AdvanceTime(0.3)
    local realState = bramor.KART.LC.State()
    T.is_nil(realState and realState.test, "the real session is not a test")
    local ownGear = realState and realState.loadouts and realState.loadouts[bramor.guid]
    T.eq(ownGear and ownGear.gear and ownGear.gear[1], HELM, "the writer stores his own head")
    T.eq(ownGear and ownGear.tier and ownGear.tier[1], HELM, "the writer stores his own tier")
    T.eq(ownGear and ownGear.spec, 71, "the writer stores his own spec")
    T.eq(#RaidSim.Sent(sim, "CL_GEAR") > gearBefore, true, "the real open sends the gear")
    local gearKey = dropKey(realState or {}, SKULL)
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Show()
        bramor.KART.LCPanel.Select(gearKey)
        bramor.KART.LCPanel.Refresh()
    end)
    local writerRow = bramor.KART.LCPanel.CandidateRow(bramor.guid)
    T.eq(writerRow and writerRow.gearLinks and writerRow.gearLinks[1], HELM,
        "the writer's own row shows the worn head")
    T.eq(writerRow and writerRow.cols.tier:GetText(), "1/5",
        "the writer's own row shows the tier count")
    local writerTip = writerRow and writerRow.tipLines and writerRow.tipLines.tier
        and writerRow.tipLines.tier[1]
    T.eq(type(writerTip) == "string" and writerTip:find("—", 1, true) == nil, true,
        "the writer's tier tip names the head")
    bramor.env.KART_Settings.kartCouncilActive = false
    KARTTEST.solo[bramor.unit] = true
    RaidSim.As(bramor, function() bramor.KART.LC.SyncBound() end)
    bramor.KART.LC.Reset()
    KARTTEST.inventory[1] = savedSlot

    -- ===== /kart council test loot: the window of /kart loot with the test copies =======
    local function pick()
        local L, bags = bramor.KART.L, bramor.KART.LCBags
        local function shown()
            local w = bags.Window()
            return w ~= nil and w:IsShown()
        end
        local function press(find)
            RaidSim.As(bramor, function() KARTTEST.Click(find()) end)
        end
        local saved = savedRow()
        RaidSim.ClearLog(sim)
        capture()
        KARTTEST.solo[bramor.unit] = nil
        slash("council test loot")
        release()
        T.truthy(saw(L.LC_TEST_GROUP), "in a group the test does not start")
        T.eq(shown(), false, "and shows no window")
        KARTTEST.solo[bramor.unit] = true
        capture()
        slash("loot")
        T.truthy(saw(L.LC_COUNCIL_OFF), "the real command needs the council")
        slash("council test 2")
        slash("council test loot")
        release()
        T.eq(bramor.KART.LCTest.Driving(), false, "a running test ends first")
        T.eq(shown(), true, "alone the window shows with the switch off")
        local out
        for i = 1, 4 do
            if bags.Row(i).icon.link:find("item:" .. CLEAVER, 1, true) then out = i end
        end
        press(function() return bags.Row(out) end)
        press(function() return bags.Window().openBtn end)
        KARTTEST.AdvanceTime(1)
        local picked = bramor.KART.LC.State()
        T.eq(picked and picked.test, true, "the button opens a test session")
        T.eq(nkeys(picked.drops), 4, "with what stayed chosen")
        T.is_nil(dropKey(picked, CLEAVER), "and without the deselected item")
        local hold = bramor.KART.LCSession.Held(picked, next(picked.drops))
        T.eq(hold and type(hold.deadline), "number", "an item nobody won yet has its trade time too")
        T.eq(shown(), false, "the window closes")
        T.eq(#sim.log, 0, "nothing is sent")
        T.eq(savedRow(), saved, "and nothing is saved")
        stop()
    end
    pick()

    -- ===== The wish column in a test: placeholders are made up, the player is real =======
    local function wishes()
        local panel, me = bramor.KART.LCPanel, bramor.guid
        local function start()
            capture()
            slash("council test")
            release()
            RaidSim.As(bramor, function()
                panel.Select(dropKey(bramor.KART.LC.State(), SKULL))
                panel.Refresh()
            end)
        end
        local function cell(guid) return panel.CandidateRow(guid).cols.wish:GetText() end
        start()
        T.eq(panel.Window():GetWidth(), 940, "a test shows the wish column without WowUtils")
        T.eq(cell(RAIDER), "Best in Slot", "the first placeholder has a wish")
        local tip = panel.CandidateRow(RAIDER).tipLines.wish
        T.eq(tip[2], "Kart 1", "with a note in the tooltip")
        T.eq(tip[3], string.format(bramor.KART.L.LC_WISH_SIM_AGE, 2.5, 3), "and a sim with its age")
        T.eq(cell(LAST), "", "the last one has none for this drop")
        T.eq(cell(me), "", "the player has none without WowUtils")

        -- The player's own head and chest are lent to the other placeholders.
        KARTTEST.AddItem({ id = 271440, name = "Own chest", classID = 4, subclassID = 4,
            equipLoc = "INVTYPE_CHEST", bind = 1, quality = 4, ilvl = 200, setID = 2055 })
        local head, chest = KARTTEST.inventory[1], KARTTEST.inventory[5]
        KARTTEST.inventory[1] = HELM
        KARTTEST.inventory[5] = KARTTEST.items[271440].link
        start()
        KARTTEST.AdvanceTime(8)
        RaidSim.As(bramor, function()
            panel.Select(dropKey(bramor.KART.LC.State(), CURIO))
            panel.Refresh()
        end)
        T.eq(panel.CandidateRow(RAIDER).cols.tier:GetText(), "1>2", "the player's own tier does not hide the hint")
        T.truthy(bramor.KART.LC.State().loadouts[me].tier[1], "the player also wears an older helm")
        T.eq(panel.CandidateRow(me).cols.tier:GetText(), "1/5", "which is no piece of the newer set")
        KARTTEST.inventory[1], KARTTEST.inventory[5] = head, chest

        local guids = {}
        bramor.env.WowUtilsAPI = {
            GetWishlist = function(guid)
                guids[#guids + 1] = guid
                return { a = { itemId = SKULL, difficultyId = 16, priorityId = 2, priority = "Mine" } }
            end,
            GetDroptimizers = function(guid)
                guids[#guids + 1] = guid
                return nil
            end,
        }
        start()
        T.eq(cell(me), "Mine", "the player's own wish is the real one")
        T.eq(cell(RAIDER), "Best in Slot", "the placeholder stays made up")
        T.eq(table.concat(guids, " "), me .. " " .. me, "WowUtils is asked for the player only")
        stop()
        bramor.env.WowUtilsAPI = nil
        T.eq(bramor.KART.LCWishlist.Any({ sessionId = "real", raid = { [RAIDER] = true } }), false,
            "after the test nothing made up is left")
    end
    wishes()
end, debug.traceback)

restore()
if not ok then error(err, 0) end
