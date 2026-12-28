-- The council named by Northern Sky nickname, from the lead's field to a counted vote.
-- The leader types nicknames. The GUIDs travel, so only the leader has to see them.
-- A nickname can also arrive after the sheet went out: a new raider, or a new alt.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"

-- NSRT's own answers (NickNames.lua, NSAPI:GetName and UpdateNickNameDisplay): the character
-- name when no nickname is known, and one callback per nickname. Its RegisterCallback wrapper
-- always passes a fourth argument, so the handler gets that one first. The registry is the
-- shipped CallbackHandler, the library NSRT uses.
local nicks = {}
local registry = {}
local events = LibStub("CallbackHandler-1.0"):New(registry)
local savedNSAPI = _G.NSAPI
_G.NSAPI = {
    GetName = function(_, unit)
        local guid = UnitGUID(unit)
        return guid and nicks[guid] or (UnitName(unit))
    end,
    RegisterCallback = function(target, event, callback, owner)
        return registry.RegisterCallback(target, event, callback, owner)
    end,
}

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilLoot.lua",
})
local sinja, corvin = sim.byName.Sinja, sim.byName.Corvin
-- Alric runs without Northern Sky.
alric.env.NSAPI = false

local function sheets() return #RaidSim.Sent(sim, "KA_SHEET") end
local function council(client)
    local saved = client.env.KART_Settings.lcSheet
    return saved and saved.councilList or {}
end
local function wait(seconds)
    for _, client in ipairs(sim.clients) do client.CTL.avail = client.CTL.BURST end
    KARTTEST.AdvanceTime(seconds)
end
local function learn(guid, nick)
    nicks[guid] = nick
    RaidSim.As(bramor, function()
        events:Fire("NSRT_NICKNAME_UPDATED", false, "raid1", "x", "y", nil, nick)
    end)
end

local lines = {}
bramor.env.print = function(msg) lines[#lines + 1] = tostring(msg) end
local function said(text)
    local n = 0
    for _, line in ipairs(lines) do if line:find(text, 1, true) then n = n + 1 end end
    return n
end

local ok, err = xpcall(function()
    -- ===== Known nicknames: the field, the sheet, the vote -------------------------------
    nicks[ALRIC] = "Ricky"
    nicks[SINJA] = "Éclair"
    local lead = bramor.env.KART_Settings
    lead.rcCouncilMembers = "ricky; éCLAIR"
    lead.lcSheet = { council = true, own = true }
    RaidSim.As(bramor, function() bramor.KART.RC.OnRosterUpdate() end)
    T.eq(sheets(), 1, "the forming raid gets one sheet")
    T.eq(said("Council: 2 von 2 im Raid."), 1, "the lead reads that every name was found")
    for _, client in ipairs({ merrit, corvin, alric, sinja }) do
        T.deep_eq(council(client), { ALRIC, SINJA },
            "the nicknames reach " .. client.name .. " as players")
    end

    local hash
    RaidSim.As(bramor, function() hash = bramor.KART.LC.SheetHash() end)
    local LCSession = bramor.KART.LCSession
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.Broadcast({
            kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "nick",
            encounter = 3313, killedAt = 7000,
            drops = { { itemID = 251101, copy = 1, link = "|cffa335ee|Hitem:251101::::::::80:::::|h[Drop]|h|r" } },
            raid = { UnitGUID("player"), MERRIT, CORVIN, ALRIC, SINJA },
            writer = UnitGUID("player"), sheetHash = hash,
        }), true, "the session opens")
    end)
    local drop = LCSession.DropKey(251101, 1, 3313, 7000)
    wait(1)
    local function vote(client)
        local sent
        RaidSim.As(client, function()
            sent = client.KART.LC.SendFree({
                kind = "CL_BALLOT", dropKey = drop, candidate = CORVIN, senderNo = 1,
            })
        end)
        return sent
    end
    T.eq(vote(alric), true, "a member without Northern Sky votes")
    T.eq(vote(sinja), true, "a member named by an accented nickname votes")
    T.eq(vote(corvin), false, "a raider who is not on the list does not")
    wait(1)
    for _, client in ipairs({ bramor, merrit, alric }) do
        local by = client.KART.LC.State().ballots[drop] or {}
        T.truthy(by[ALRIC] and by[SINJA], client.name .. " counts both votes")
        T.is_nil(by[CORVIN], client.name .. " counts nobody else")
    end
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function() client.KART.LC.Reset() end)
    end

    -- ===== A nickname that arrives after the sheet ----------------------------------------
    lead.rcCouncilMembers = "Ricky;Eclair;Corvi"
    nicks[SINJA] = nil
    wait(10)
    RaidSim.As(bramor, function()
        bramor.KART.LC.PublishSheet({ council = true, own = true })
        bramor.KART.WatchNicknames()
        bramor.KART.WatchNicknames()
    end)
    T.deep_eq(council(merrit), { ALRIC }, "an unknown nickname is left off the sheet")
    local registered = 0
    for _ in pairs(events.events.NSRT_NICKNAME_UPDATED) do registered = registered + 1 end
    T.eq(registered, 1, "a second registration does not add a second listener")

    lines = {}
    RaidSim.As(bramor, function() bramor.KART.RC.NoteSheetDone() end)
    T.eq(said("Council: 1 von 3 im Raid. Es fehlt: Eclair, Corvi"), 1, "a send by hand names who is missing")
    RaidSim.As(bramor, function() bramor.KART.RC.NoteCouncilNames() end)
    T.eq(said("Council:"), 1, "an automatic send does not repeat it")
    RaidSim.As(bramor, function() bramor.KART.RC.NoteSheetDone() end)
    T.eq(said("Council:"), 2, "a second send by hand does")

    -- A pipe in a typed name must not start a UI escape in chat.
    lead.rcCouncilMembers = "Ricky;|cffX"
    RaidSim.As(bramor, function() bramor.KART.RC.NoteCouncilNames(true) end)
    T.eq(said("Es fehlt: ||cffX"), 1, "a pipe in a missing name is escaped")
    -- A five-man group: no sheet goes out, so nothing is said. The next raid says it again.
    lead.rcCouncilMembers = "Ricky;Eclair;Corvi"
    KARTTEST.SetGroupIsRaid(false)
    lines = {}
    RaidSim.As(bramor, function() bramor.KART.LC.ConsiderAutoSend() end)
    T.eq(#lines, 0, "a party reads no council line")
    KARTTEST.SetGroupIsRaid(true)
    RaidSim.As(bramor, function() bramor.KART.LC.ConsiderAutoSend() end)
    T.eq(said("Council: 1 von 3 im Raid."), 1, "the next raid reads it")

    local before = sheets()
    learn(MERRIT, "Nobody")
    wait(10)
    T.eq(sheets(), before, "a nickname outside the field sends nothing")

    learn(SINJA, "Eclair")
    learn(CORVIN, "Corvi")
    wait(10)
    T.eq(sheets(), before + 1, "two late nicknames cost one sheet")
    T.deep_eq(council(merrit), { ALRIC, SINJA, CORVIN }, "and both players are on it")
    T.eq(said("Council: 3 von 3 im Raid."), 1, "and the lead reads that they were found")
    wait(10)
    T.eq(sheets(), before + 1, "and it is not sent again")

    -- No callback at all: the next roster event finds the name too.
    lead.rcCouncilMembers = "Ricky;Merry"
    RaidSim.As(bramor, function() bramor.KART.LC.PublishSheet({ council = true, own = true }) end)
    nicks[MERRIT] = "Merry"
    before = sheets()
    RaidSim.As(bramor, function() bramor.KART.RC.OnRosterUpdate() end)
    wait(10)
    T.eq(sheets(), before + 1, "a roster event picks up a late nickname")
    T.deep_eq(council(corvin), { ALRIC, MERRIT }, "and the raid has the player")

    -- Combat holds it. Leaving combat sends it.
    lead.rcCouncilMembers = "Ricky;Merry;Late"
    before = sheets()
    KARTTEST.inCombat = true
    learn(SINJA, "Late")
    wait(10)
    T.eq(sheets(), before, "combat holds the sheet")
    KARTTEST.inCombat = false
    RaidSim.As(bramor, function() bramor.KART.LC.FlushAutoSend() end)
    T.eq(sheets(), before + 1, "leaving combat sends it")
    T.deep_eq(council(corvin), { ALRIC, MERRIT, SINJA }, "with the late name")

    -- The automatic send is the lead's own switch, and a raider never sends.
    lead.lcAutoSendSheet = false
    lead.rcCouncilMembers = "Ricky;Merry;Late;Corvi2"
    learn(CORVIN, "Corvi2")
    wait(10)
    T.eq(sheets(), before + 1, "a lead who sends by hand is not overruled")
    lead.lcAutoSendSheet = true
    merrit.env.KART_Settings.rcCouncilMembers = "Corvi2"
    RaidSim.As(merrit, function() merrit.KART.RC.OnRosterUpdate() end)
    wait(10)
    T.eq(sheets(), before + 1, "a raider's own field sends nothing")

    -- A new lead forwards the sheet that arrived, once, and not the names in their own field.
    RaidSim.Promote(sim, "Merrit")
    local merritLines = {}
    merrit.env.print = function(msg) merritLines[#merritLines + 1] = tostring(msg) end
    RaidSim.As(merrit, function() merrit.KART.RC.OnRosterUpdate() end)
    wait(10)
    RaidSim.As(merrit, function() merrit.KART.RC.OnRosterUpdate() end)
    wait(10)
    T.eq(sheets(), before + 2, "a new lead forwards the sheet once")
    T.eq(#merritLines, 0, "and reads nothing about their own field")
    merrit.env.print = nil
    T.deep_eq(council(corvin), { ALRIC, MERRIT, SINJA }, "with the list it came with")
    T.eq(lead.lcSheet.own, true, "the first lead's sheet is still theirs")
    T.is_nil(lead.lcSheet.receivedAt, "and does not age")
    T.eq(merrit.env.KART_Settings.lcSheet.own, false, "and is a received one for the new lead")

    -- The lead comes back: a nickname that arrived meanwhile is added without a click.
    RaidSim.Promote(sim, "Bramor")
    lead.rcCouncilMembers = "Ricky;Merry;Late;Corvi3"
    before = sheets()
    RaidSim.As(bramor, function() bramor.KART.RC.OnRosterUpdate() end)
    wait(10)
    T.eq(sheets(), before + 1, "the returning lead sends once")
    learn(CORVIN, "Corvi3")
    wait(10)
    T.eq(sheets(), before + 2, "and once more for a late nickname")
    T.deep_eq(council(merrit), { ALRIC, MERRIT, SINJA, CORVIN }, "with the late player")

    -- Handed over and not taken back: the raid ends, the sheet and its path stay.
    RaidSim.Promote(sim, "Merrit")
    RaidSim.As(merrit, function() merrit.KART.RC.OnRosterUpdate() end)
    wait(10)
    KARTTEST.SetGroupIsRaid(false)
    RaidSim.As(bramor, function() bramor.KART.LC.ConsiderAutoSend() end)
    T.truthy(lead.lcSheet and lead.lcSheet.council, "the first lead keeps the sheet after the raid")
    T.eq(lead.kartCouncilActive, true, "and the council path")
    KARTTEST.SetGroupIsRaid(true)

    -- The same with every field filled, sent the way the button sends it.
    RaidSim.Promote(sim, "Bramor")
    RaidSim.As(merrit, function() merrit.KART.RC.OnRosterUpdate() end)
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishAsDistributor({
            council = true, own = true, rules = 13, transmog = 3,
            buttons = { "BiS, now: 100%", "Größer", "Mog" },
        }), true, "a full sheet goes out")
    end)
    wait(10)
    RaidSim.Promote(sim, "Merrit")
    before = sheets()
    RaidSim.As(merrit, function() merrit.KART.RC.OnRosterUpdate() end)
    wait(10)
    T.eq(sheets(), before + 1, "the new lead forwards the full sheet")
    T.eq(lead.lcSheet.own, true, "a full sheet comes back as the first lead's own")
    T.eq(lead.lcSheet.transmog, 3, "with its transmog mark")

    -- Each field on its own decides whose sheet it is.
    local function forward(field, value)
        local spec = {
            council = true, own = false, keepCouncil = true, rules = 13, transmog = 3,
            buttons = { "One", "Two", "Three" }, councilList = { ALRIC, SINJA },
        }
        RaidSim.Promote(sim, "Bramor")
        RaidSim.As(bramor, function()
            spec.own = true
            bramor.KART.LC.PublishSheet(spec)
            spec.own = false
        end)
        wait(2)
        RaidSim.Promote(sim, "Merrit")
        if field then spec[field] = value end
        RaidSim.As(merrit, function() merrit.KART.LC.PublishSheet(spec) end)
        wait(2)
        return lead.lcSheet.own
    end
    T.eq(forward(), true, "an unchanged sheet stays the first lead's")
    T.eq(forward("rules", 5), false, "a changed rule does not")
    T.eq(forward("transmog", 2), false, "a changed transmog mark does not")
    T.eq(forward("buttons", { "One", "Two", "Four" }), false, "a changed button does not")
    T.eq(forward("councilList", { ALRIC }), false, "a changed council does not")
    T.eq(forward("council", false), false, "a changed path does not")

    -- A damaged saved row is replaced by the next sheet, not an error.
    lead.lcSheet = { council = true, own = true, councilList = { 5 }, buttons = { {} } }
    RaidSim.As(merrit, function() merrit.KART.LC.PublishSheet({ council = true, own = true }) end)
    wait(2)
    T.eq(lead.lcSheet.own, false, "a damaged row takes the next sheet")
    T.is_nil(lead.lcSheet.buttons, "and is gone")

    -- One changed field and it is the new lead's sheet, dropped with the raid.
    RaidSim.As(bramor, function() bramor.KART.LC.ConsiderAutoSend() end)
    RaidSim.As(merrit, function()
        merrit.KART.LC.PublishSheet({ council = true, own = true, rules = 1 })
    end)
    wait(10)
    T.eq(lead.lcSheet.rules, 1, "the new lead's change arrives")
    T.eq(lead.lcSheet.own, false, "and the sheet is theirs")
    KARTTEST.SetGroupIsRaid(false)
    RaidSim.As(bramor, function() bramor.KART.LC.ConsiderAutoSend() end)
    T.is_nil(lead.lcSheet, "a received sheet still ends with the raid")
    KARTTEST.SetGroupIsRaid(true)
    RaidSim.Promote(sim, "Bramor")

    -- ===== The RC path -----------------------------------------------------------------------
    for _, client in ipairs(sim.clients) do client.env.KART_Settings.kartCouncilActive = false end
    lead.lcSheet = { council = false, own = true }
    lines = {}
    RaidSim.As(bramor, function() bramor.KART.RC.NoteCouncilNames(true) end)
    T.eq(#lines, 0, "the RC path does not print the KART line")
    local pushes = 0
    local rc = bramor.KART.RC
    local savedLoaded, savedAddon, savedMl = rc.IsRCLoaded, rc.GetAddon, _G.RCLootCouncilML
    local addon = { db = { profile = { council = {} } } }
    rc.IsRCLoaded = function() return true end
    rc.GetAddon = function() return addon end
    _G.RCLootCouncilML = {
        UpdateGroupCouncil = function() end,
        SendCouncil = function() pushes = pushes + 1 end,
    }
    lead.rcCouncilMembers = "Ricky;Newbie"
    -- The first pass on this path sends the off sheet, and turning the path off is a roster pass.
    RaidSim.As(bramor, function() rc.OnRosterUpdate() end)
    wait(10)
    pushes = 0
    RaidSim.As(bramor, function() rc.PushCouncilToRC() end)
    T.deep_eq(addon.db.profile.council, { ALRIC }, "RC has the known nickname")
    learn(MERRIT, "Someone")
    wait(10)
    T.eq(pushes, 1, "an unrelated nickname does not push RC's council")
    learn(CORVIN, "Newbie")
    wait(10)
    T.eq(pushes, 2, "a late nickname pushes RC's council once")
    T.deep_eq(addon.db.profile.council, { ALRIC, CORVIN }, "with the late player")
    rc.IsRCLoaded, rc.GetAddon, _G.RCLootCouncilML = savedLoaded, savedAddon, savedMl

    -- ===== Auto-promote ---------------------------------------------------------------------
    lead.promoteNames = "Helper"
    KARTTEST.promoted = {}
    RaidSim.As(bramor, function() bramor.KART.UpdateCache() end)
    local passes, promote = 0, bramor.KART.HandleAutoPromote
    bramor.KART.HandleAutoPromote = function() passes = passes + 1 return promote() end
    learn(MERRIT, "Other")
    learn(SINJA, "Helper")
    wait(10)
    bramor.KART.HandleAutoPromote = promote
    T.eq(passes, 1, "a burst of nicknames is one pass")
    T.eq(#KARTTEST.promoted, 1, "a late nickname on the promote list gets assistant")

    -- An NSRT without the callback, and none at all.
    bramor.env.NSAPI = { GetName = _G.NSAPI.GetName }
    RaidSim.As(bramor, function() bramor.KART.WatchNicknames() end)
    bramor.env.NSAPI = false
    RaidSim.As(bramor, function() bramor.KART.WatchNicknames() end)
end, debug.traceback)

KARTTEST.inCombat = false
_G.NSAPI = savedNSAPI
for _, client in ipairs(sim.clients) do
    client.KART.LCLoot.Reset()
    client.env.KART_Settings.kartCouncilActive = false
    client.env.KART_Settings.lcSheet = nil
    RaidSim.As(client, function() client.KART.LC.SyncBound() end)
end
if not ok then error(err, 0) end
