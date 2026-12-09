-- Stufe 6b: the vote window, the council panel, and the trade window.
-- They draw the session log. No countdown and no TRADE_*.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"

local ENC = 3204
local GEAR_ENC = 3205
local AT = 5000
local TWIN = 249301
local OTHER = 249302
local GEAR_ITEM = 249303
local CLOCK = 120
local LINK = "|cff0070dd|Hitem:249301::::::::80:250::11:1:1:::::|h[Plate]|h|r"

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilVote.lua",
    "LootCouncilPanel.lua",
    "LootHistoryRC.lua",
})
local sinja = sim.byName.Sinja

local function key(itemID, copy, enc, at)
    return "k" .. itemID .. "c" .. copy .. "e" .. enc .. "t" .. at
end

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
        end)
    end
end

local function sheet(distributor)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = distributor })
    end
end

local function refill()
    for _, client in ipairs(sim.clients) do
        local ctl = client.CTL
        if ctl then
            ctl.HardThrottlingBeginTime = -math.huge
            ctl.avail = ctl.BURST
            ctl.bQueueing = false
            if ctl.Frame then ctl.Frame:Hide() end
            if ctl.Prio then
                for _, prio in pairs(ctl.Prio) do
                    prio.ByName = {}
                    prio.avail = 0
                    if prio.Ring then prio.Ring.pos = nil end
                    if prio.Blocked then prio.Blocked.pos = nil end
                end
            end
        end
    end
end

local function reset()
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
        client.KART.LCLoot.Reset()
    end
    RaidSim.ClearLog(sim)
end

local function style(client)
    local found = false
    RaidSim.As(client, function()
        local list = client.KART._modules or {}
        for i = 1, #list do
            local row = list[i]
            if row.name == "council" and row.hooks and row.hooks.OnStyleUpdate then
                row.hooks.OnStyleUpdate()
                found = true
            end
        end
    end)
    return found
end

local function gearFrom(guid)
    local n, no, prefix = 0, nil, nil
    for _, entry in ipairs(RaidSim.Sent(sim, "CL_GEAR")) do
        local env = merrit.KART.LC.Decode(entry.msg)
        if env and env.sender == guid then
            n = n + 1
            no = env.body and env.body.senderNo
            prefix = entry.prefix
        end
    end
    return n, no, prefix
end

local function tradeLines(client)
    local out = {}
    RaidSim.As(client, function()
        client.KART.LCTrade.Show()
        for i = 1, 8 do
            local line = client.KART.LCTrade.LineText(i)
            if line then out[#out + 1] = line end
        end
    end)
    return out
end

local function seen(rows, winner)
    for i = 1, #rows do
        if rows[i].winner == winner then return true end
    end
    return false
end

local function restore()
    if C_ChatInfo then C_ChatInfo.InChatMessagingLockdown = nil end
    KARTTEST.bags = {}
    KARTTEST.bagTradeTime = {}
    if not sim then return end
    for _, client in ipairs(sim.clients) do
        if client.KART.LCLoot and client.KART.LCLoot.Reset then
            client.KART.LCLoot.Reset()
        end
        if client.env.KART_Settings then
            client.env.KART_Settings.kartCouncilActive = false
        end
        if client.KART.LC and client.KART.LC.SyncBound then
            RaidSim.As(client, function() client.KART.LC.SyncBound() end)
        end
    end
end

local ok, err = xpcall(function()
    local started = os.clock()
    local keyA = key(TWIN, 1, ENC, AT)
    local keyB = key(TWIN, 2, ENC, AT)
    local keyC = key(OTHER, 1, ENC, AT)
    local state, rows, lines, asks, env
    local before, after, clock, given, passes
    local n, no, prefix

    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.rcCouncilMembers = "Alric"
        client.env.KART_Settings.lcAutoPass = true
    end
    flag(true)
    sheet(MERRIT)
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-win",
            encounter = ENC,
            killedAt = AT,
            drops = {
                { itemID = TWIN, copy = 1, link = LINK },
                { itemID = TWIN, copy = 2 },
                { itemID = OTHER, copy = 1 },
            },
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT,
        }), true, "the distributor opens the window session")
    end)

    RaidSim.As(alric, function()
        alric.KART.LCVote.Show()
        alric.KART.LCPanel.Show()
        alric.KART.LCTrade.Show()
    end)
    passes = alric.KART.LCWindows.passes
    T.eq(style(alric), true, "UpdateStyles reaches the council windows")
    T.eq(alric.KART.LCWindows.passes, passes + 1, "one style pass lays out every window")
    T.eq(alric.KART.LCVote.token, alric.KART.LCWindows.passes, "the vote window took that pass")
    T.eq(alric.KART.LCPanel.token, alric.KART.LCWindows.passes, "the panel took that pass")
    T.eq(alric.KART.LCTrade.token, alric.KART.LCWindows.passes, "the trade window took that pass")

    -- The harness click does not toggle a check button. The client would have
    -- flipped it already; the handler reads that state.
    RaidSim.As(alric, function()
        local box = alric.KART.LCVote.AutoBox()
        T.eq(box:GetChecked(), true, "the personal pass starts on")
        box:SetChecked(false)
        box:Click()
        T.eq(alric.env.KART_Settings.lcAutoPass, false, "the box turns the personal pass off")
        T.eq(alric.env.KART_Settings.kartCouncilActive, true, "the box leaves the council switch")
        box:SetChecked(true)
        box:Click()
        T.eq(alric.env.KART_Settings.lcAutoPass, true, "the box turns the personal pass on")
        T.eq(alric.env.KART_Settings.kartCouncilActive, true, "the box still leaves the council switch")
    end)

    RaidSim.As(alric, function()
        alric.KART.LCVote.Show()
        T.eq(alric.KART.LCVote.PassIndex(), 1, "pass stays index 1")
        T.is_nil(alric.KART.LCVote.TransmogIndex(), "transmog has no sheet button yet")
        local cards = alric.KART.LCVote.Cards(alric.KART.LC.State())
        T.eq(#cards, 2, "two items are two cards")
        T.eq(#cards[1].keys, 2, "two copies are one card")
        alric.KART.LCVote.Note():SetText("a|b")
        before = #RaidSim.Sent(sim, "CL_ANSWER")
        alric.KART.LCVote.CardButton(1):Click()
    end)
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER") - before, 2, "one card sends two answers")
    state = alric.KART.LC.State()
    T.eq(state.answers[keyA][ALRIC].index, 1, "the first copy is a pass")
    T.eq(state.answers[keyA][ALRIC].note, "a|b", "the note is the typed text")
    T.eq(state.answers[keyA][ALRIC].senderNo, 1, "the first copy is sender 1")
    T.eq(state.answers[keyB][ALRIC].index, 1, "the second copy is a pass")
    T.eq(state.answers[keyB][ALRIC].note, "a|b", "the second copy carries the note")
    T.eq(state.answers[keyB][ALRIC].senderNo, 1, "the second copy is its own sender 1")
    T.truthy(alric.KART.LCVote.CardText(1):find("a||b", 1, true), "the window escapes the pipe")
    T.eq(alric.KART.LCVote.CardButton(1).label:GetText(), "Pass", "an English client says Pass")
    RaidSim.As(bramor, function() bramor.KART.LCVote.Show() end)
    T.eq(bramor.KART.LCVote.CardButton(1).label:GetText(), "Passen", "a German client says Passen")

    RaidSim.As(alric, function()
        T.eq(alric.KART.LC.SendFree({
            kind = "CL_BALLOT",
            dropKey = keyA,
            candidate = SINJA,
            senderNo = 1,
        }), true, "a council member's ballot is accepted")
    end)
    state = alric.KART.LC.State()
    T.eq(state.ballots[keyA][ALRIC].candidate, SINJA, "the ballot names Sinja")
    local view = alric.KART.LCPanel.View()
    T.eq(view.ballots, state.ballots, "the panel reads the log's ballots")
    T.eq(view.answers, state.answers, "the panel reads the log's answers")
    T.eq(view.loadouts, state.loadouts, "the panel reads the log's gear")
    T.eq(view.lots, alric.KART.LCSession.Lots(state), "the panel reads the log's lots")

    RaidSim.As(alric, function() alric.KART.LCPanel.Show() end)
    T.eq(alric.KART.LCPanel.AwardButton():IsEnabled(), true, "a raider can ask for an award")
    T.eq(alric.KART.LCPanel.EndButton():IsEnabled(), false, "a raider cannot end the session")
    T.eq(alric.KART.LCPanel.HandButton(MERRIT):IsShown(), false, "a raider cannot hand the pen")

    given = #RaidSim.Sent(sim, "CL_GIVEN")
    RaidSim.As(sinja, function()
        sinja.KART.LCPanel.Show()
        sinja.KART.LCPanel.Select(keyA, SINJA)
        sinja.KART.LCPanel.AwardButton():Click()
    end)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given, "someone outside the council does not award")

    local function award(dropKey)
        RaidSim.As(alric, function()
            alric.KART.LCPanel.Select(dropKey, SINJA)
            alric.KART.LCPanel.AwardButton():Click()
        end)
    end
    award(keyA)
    asks = RaidSim.Sent(sim, "CL_ASK")
    env = alric.KART.LC.Decode(asks[#asks].msg)
    T.eq(asks[#asks].channel, "WHISPER", "the ask is a whisper")
    T.eq(asks[#asks].target, "Merrit", "the ask names the writer")
    T.eq(env.dest, MERRIT, "the ask is addressed to the writer")
    T.eq(env.body.dropKey, keyA, "the ask names the drop")
    T.eq(env.body.winnerGUID, SINJA, "the ask names the winner")
    award(keyB)
    award(keyC)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN") - given, 3, "three asks become three awards")
    state = merrit.KART.LC.State()
    T.eq(merrit.KART.LCSession.Award(state, keyA).holderGUID, BRAMOR, "the award names the holder")
    T.eq(merrit.KART.LCSession.Award(state, keyA).winnerGUID, SINJA, "the award names Sinja")
    T.eq(merrit.KART.LCSession.Award(state, keyA).awardedBy, ALRIC, "the award records who asked")
    T.eq(merrit.KART.LCSession.Award(state, keyC).holderGUID, BRAMOR, "the third award names the holder")

    KARTTEST.bags[0] = { LINK }
    KARTTEST.bagTradeTime[LINK] = CLOCK
    before = GetServerTime()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LCLoot.ReportSelf(keyA), true, "the holder reports the bag")
    end)
    after = GetServerTime()
    state = merrit.KART.LC.State()
    clock = merrit.KART.LCSession.Held(state, keyA)
    clock = clock and clock.deadline
    T.truthy(type(clock) == "number" and clock >= before + CLOCK and clock <= after + CLOCK,
        "the bag clock is the server time plus the remaining seconds")
    refill()
    RaidSim.As(merrit, function()
        state = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = state.logNo + 1,
            generation = state.generation,
            sessionId = state.sessionId,
            dropKey = keyB,
            playerGUID = BRAMOR,
            deadline = AT + 14400,
        }), true, "an unparsed line is the kill plus four hours")
        state = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = state.logNo + 1,
            generation = state.generation,
            sessionId = state.sessionId,
            dropKey = keyC,
            playerGUID = BRAMOR,
        }), true, "a missing line has no deadline")
    end)

    lines = tradeLines(bramor)
    T.eq(#lines, 3, "the holder sees three reminders")
    T.truthy(lines[1]:find(tostring(clock), 1, true), "the parsed clock is on the reminder")
    T.truthy(lines[2]:find(tostring(AT + 14400), 1, true), "the four-hour clock is on the reminder")
    T.eq(lines[3], bramor.KART.L.LC_TRADE_REMIND .. " " .. keyC, "a missing clock stays empty")
    T.eq(lines[1] and lines[1]:find("7200", 1, true) or nil, nil, "the parsed reminder is not two hours")
    T.eq(lines[2] and lines[2]:find("7200", 1, true) or nil, nil, "four hours is not written as two")
    T.eq(lines[3] and lines[3]:find("7200", 1, true) or nil, nil, "the empty clock is not two hours")
    lines = tradeLines(sinja)
    T.eq(#lines, 3, "the winner sees three debts")
    T.eq(lines[1], sinja.KART.L.LC_TRADE_OWED .. " " .. BRAMOR .. " " .. keyA,
        "the debt names the holder")
    T.eq(lines[3], sinja.KART.L.LC_TRADE_OWED .. " " .. BRAMOR .. " " .. keyC,
        "the third debt names the holder")
    lines = tradeLines(merrit)
    T.eq(#lines, 0, "the distributor sees no trade and no debt")

    RaidSim.As(bramor, function()
        local _, epoch = bramor.KART.LH.EnsureStore()
        bramor.KART.LH.Put({
            id = "rc-bobby", winner = "Bobby", time = 1, epoch = epoch, item = "x",
        })
        rows = bramor.KART.LH.VisibleRows()
    end)
    T.eq(seen(rows, "Bobby"), false, "the council view hides the RC row")
    T.eq(seen(rows, SINJA), true, "the council view shows the live winner")
    RaidSim.As(bramor, function()
        bramor.env.KART_Settings.rcCouncilMigrated = nil
        bramor.KART.RC.Enable()
        T.eq(bramor.env.KART_Settings.rcCouncilMigrated, true,
            "enable still migrates while the council is on")
        T.eq(bramor.KART.RC.IsActive(), false, "the council path keeps RC inactive")
    end)

    state = merrit.KART.LC.State()
    before = state.generation
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Show()
        T.eq(merrit.KART.LCPanel.Hand(ALRIC), true, "the writer hands the pen on")
        T.eq(merrit.KART.LCPanel.EndSession(), false, "the previous writer cannot end")
    end)
    state = merrit.KART.LC.State()
    T.eq(state.writer, ALRIC, "the pen is Alric's")
    T.eq(state.generation, before + 1, "handing the pen advances the generation")
    T.eq(merrit.KART.LCSession.Award(state, keyA).holderGUID, BRAMOR,
        "the hand does not change the holder")
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Show()
        alric.KART.LCPanel.EndButton():Click()
    end)
    state = alric.KART.LC.State()
    T.eq(state.closed, true, "the new writer ends the session")
    T.eq(state.generation, before + 1, "the end uses the new generation")
    T.eq(alric.KART.LCSession.Award(state, keyA).holderGUID, BRAMOR,
        "ending does not change the holder")

    reset()
    refill()
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-gear",
            encounter = GEAR_ENC,
            killedAt = 6000,
            drops = { { itemID = GEAR_ITEM, copy = 1 } },
            raid = { BRAMOR, MERRIT, ALRIC, SINJA },
            writer = MERRIT,
        }), true, "the gear session opens during lockdown")
    end)
    state = merrit.KART.LC.State()
    T.eq(state.loadouts[MERRIT].senderNo, 1, "the local gear row is sender 1")
    n = gearFrom(MERRIT)
    T.eq(n, 0, "lockdown sends no gear from the writer")
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    refill()
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Show()
        merrit.KART.LCPanel.EndButton():Click()
    end)
    n, no, prefix = gearFrom(MERRIT)
    T.eq(n, 1, "the click sends the writer's gear once")
    T.eq(no, 2, "the click uses the next sender number")
    T.eq(prefix, "KARTCLB", "gear stays on the bulk prefix")
    T.eq(merrit.KART.LC.State().loadouts[MERRIT].senderNo, 2, "the local row advances")

    flag(false)
    RaidSim.As(bramor, function()
        rows = bramor.KART.LH.VisibleRows()
    end)
    T.eq(seen(rows, "Bobby"), true, "the RC row returns when the council is off")

    if os.getenv("KART_LC_UI_TIME") then
        print(string.format("lc-ui %.4fs", os.clock() - started))
    end
end, debug.traceback)

restore()
if not ok then error(err, 0) end
