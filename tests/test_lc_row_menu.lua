-- The candidate row menu: Change answer (a council member sets a raider's answer)
-- and Award as (Disenchant, Banking, Nothing). Merrit writes and is not in the
-- council. Alric is the council. Sinja, Corvin and Bramor are raiders; Bramor
-- also holds the items.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"

local ENC = 3311
local AT = 7000
local SESSION = "row-menu"
local HASH = "1:" .. MERRIT .. ":::" .. ALRIC
local ITEMS = { 250101, 250102, 250103, 250104, 250105, 250106, 250107 }

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilVote.lua",
    "LootCouncilTier.lua",
    "LootCouncilPanel.lua",
    "LootHistoryRC.lua",
})
local sinja = sim.byName.Sinja

local function key(n)
    return bramor.KART.LCSession.DropKey(ITEMS[n], 1, ENC, AT)
end
local keyA, keyB, keyC, keyD, keyE = key(1), key(2), key(3), key(4), key(5)
local keyF, keyG = key(6), key(7)

local function refill()
    for _, client in ipairs(sim.clients) do
        local ctl = client.CTL
        if ctl then
            ctl.HardThrottlingBeginTime = -math.huge
            ctl.avail = ctl.BURST
            ctl.bQueueing = false
        end
    end
end

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
    end
end

local function answerOn(client, dropKey, guid)
    local state = client.KART.LC.State()
    local by = state and state.answers and state.answers[dropKey]
    return by and by[guid]
end

local function awardOn(client, dropKey)
    return client.KART.LCSession.Award(client.KART.LC.State(), dropKey)
end

-- Right-click the candidate row. Returns the menu, or nil when none opened.
local function menuOn(client, dropKey, guid)
    KARTTEST.lastMenu = nil
    RaidSim.As(client, function()
        local panel = client.KART.LCPanel
        panel.Show()
        panel.Select(dropKey)
        panel.Refresh()
        local row = panel.CandidateRow(guid)
        T.truthy(row, "the panel lists the candidate")
        if row then row:GetScript("OnClick")(row, "RightButton") end
    end)
    return KARTTEST.lastMenu
end

local function click(client, label)
    refill()
    local hit
    RaidSim.As(client, function() hit = KARTTEST.ClickMenu(label) end)
    return hit
end

local function labelsOf(node)
    local out = {}
    for _, entry in ipairs((node or {}).entries or {}) do
        if entry.kind == "button" then out[#out + 1] = entry.text end
    end
    return table.concat(out, "|")
end

local function answer(client, dropKey, index, no, note)
    refill()
    local ok
    RaidSim.As(client, function()
        ok = client.KART.LC.SendFree({
            kind = "CL_ANSWER", dropKey = dropKey, index = index, senderNo = no, note = note,
        })
    end)
    return ok
end

local function deliver(to, kind, body, from, fromName, channel)
    local msg = from.KART.LC.Encode(kind, body, from.guid, to.guid)
    RaidSim.As(to, function()
        local frame = to.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", msg, channel, fromName)
    end)
end

local function historyRow(client, dropKey)
    local store = client.env.KART_LootHistory or {}
    for i = 1, #store do
        if store[i].id == dropKey then return store[i] end
    end
    return nil
end

local function exported(client, dropKey)
    local row = historyRow(client, dropKey)
    if not row then return "" end
    local json
    RaidSim.As(client, function() json = client.KART.LH.BuildRCLootCouncilJSON({ row }) end)
    return json or ""
end

local savedLockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
local savedTipSet = GameTooltip.SetText

local function restore()
    if C_ChatInfo then C_ChatInfo.InChatMessagingLockdown = savedLockdown end
    GameTooltip.SetText = savedTipSet
    for _, client in ipairs(sim.clients) do
        if client.KART.LCLoot and client.KART.LCLoot.Reset then client.KART.LCLoot.Reset() end
        client.env.KART_Settings.kartCouncilActive = false
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
    end
end

local ok, err = xpcall(function()
    local started = os.clock()
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.rcCouncilMembers = "Alric"
        client.env.KART_Settings.lcAutoPass = false
        client.KART.LC.Reset()
    end
    RaidSim.ClearLog(sim)
    flag(true)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = MERRIT })
    end
    refill()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "row menu: the leader publishes the council")
    end)
    local drops = {}
    for i = 1, #ITEMS do drops[i] = { itemID = ITEMS[i], copy = 1 } end
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = SESSION,
            encounter = ENC, killedAt = AT, drops = drops,
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT, sheetHash = HASH,
        }), true, "row menu: the writer opens the session")
    end)
    T.eq(alric.KART.LC.State().sessionId, SESSION, "row menu: the council member has the session")

    -- Sinja answers three times. Her own number is 3 before anyone else writes.
    T.eq(answer(sinja, keyA, 2, 1, "need it"), true, "Sinja answers")
    T.eq(answer(sinja, keyA, 4, 2, "need it"), true, "Sinja answers again")
    T.eq(answer(sinja, keyA, 3, 3, "need it"), true, "Sinja settles on Upgrade")
    T.eq(answerOn(merrit, keyA, SINJA).index, 3, "the writer sees Upgrade")

    -- ===== Menu per role -------------------------------------------------------------
    local menu = menuOn(alric, keyA, SINJA)
    T.eq(labelsOf(menu), "Cast a vote|Change answer|Award (Upgrade)|Award as",
        "a council member gets vote, change answer, award, and award as")
    local change = KARTTEST.MenuEntry("Change answer")
    T.eq(labelsOf(change), "BIS|Upgrade|Offspec|Other|Transmog|Pass",
        "change answer lists the sheet buttons in order, then Pass")
    local marked = {}
    for _, entry in ipairs(change.entries) do
        if entry.IsSelected() then marked[#marked + 1] = entry.text end
    end
    T.eq(table.concat(marked, "|"), "Upgrade", "change answer marks the current answer")
    T.eq(labelsOf(KARTTEST.MenuEntry("Award as")), "Disenchant|Banking|Nothing",
        "award as offers the three fixed reasons")

    local L = merrit.KART.L
    menu = menuOn(merrit, keyA, SINJA)
    T.eq(labelsOf(menu), string.format(L.LC_MENU_AWARD, L.LC_BTN_UPGRADE) .. "|" .. L.LC_MENU_AWARD_AS,
        "the writer outside the council gets award and award as, not change answer")
    T.is_nil(KARTTEST.MenuEntry(L.LC_MENU_CHANGE_ANSWER), "the writer has no change answer")

    T.is_nil(menuOn(sinja, keyA, CORVIN), "a raider outside the council gets no menu")
    T.is_nil(menuOn(bramor, keyA, SINJA), "the holder outside the council gets no menu")

    -- ===== Change answer -------------------------------------------------------------
    local sent = #RaidSim.Sent(sim, "CL_ANSWER")
    menuOn(alric, keyA, SINJA)
    T.eq(click(alric, "Offspec"), true, "the council member picks Offspec")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), sent + 1, "one answer goes out")
    for _, client in ipairs({ merrit, sinja, bramor, alric }) do
        local row = answerOn(client, keyA, SINJA)
        T.eq(row and row.index, 4, "every client has Offspec for Sinja")
        T.eq(row and row.note, "need it", "Sinja's note stays")
        T.eq(row and row.senderGUID, ALRIC, "the row names Alric as the sender")
    end
    T.eq(answerOn(merrit, keyA, SINJA).senderNos[SINJA], 3, "Sinja's own number is kept")
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Refresh()
        local row = alric.KART.LCPanel.CandidateRow(SINJA)
        T.eq(row.cols.answer:GetText(), "Offspec*", "the answer carries the set-by star")
        T.eq(row.tipLines.answer and row.tipLines.answer[1], "Answer set by Alric",
            "the answer tip names the setter")
        local hit
        for _, kid in ipairs({ row:GetChildren() }) do
            if kid.tipKey == "answer" then hit = kid end
        end
        T.truthy(hit, "the answer column has a tooltip area")
        if hit then
            hit:GetScript("OnEnter")(hit)
            T.eq(GameTooltip:GetText(), "Answer set by Alric", "hovering the answer shows the setter")
            hit:GetScript("OnLeave")()
        end
        T.eq(alric.KART.LCPanel.CandidateRow(CORVIN).tipLines.answer, nil,
            "a row nobody else set has no set-by tip")
    end)
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Refresh()
        T.eq(merrit.KART.LCPanel.CandidateRow(SINJA).tipLines.answer[1],
            string.format(L.LC_PANEL_ANSWER_BY, "Alric"), "the German tip names the setter too")
    end)

    menuOn(alric, keyA, SINJA)
    T.eq(click(alric, "Pass"), true, "the council member can set Pass")
    T.eq(answerOn(merrit, keyA, SINJA).index, 1, "Pass arrives")
    T.eq(answerOn(merrit, keyA, SINJA).note, "need it", "the note survives a second change")
    T.eq(answerOn(merrit, keyA, SINJA).senderNos[ALRIC], 2, "Alric's own number counts up")

    -- Sinja answers again with her own next number, and the last arrival wins.
    T.eq(answer(sinja, keyA, 3, 4, "need it"), true, "Sinja answers after the change")
    T.eq(answerOn(merrit, keyA, SINJA).index, 3, "her new answer wins")
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Refresh()
        local row = alric.KART.LCPanel.CandidateRow(SINJA)
        T.eq(row.cols.answer:GetText(), "Upgrade", "her own answer has no star")
        T.is_nil(row.tipLines.answer, "and no set-by tip")
    end)

    -- Corvin never answered drop B. The change starts his row with no note.
    menuOn(alric, keyB, CORVIN)
    T.eq(click(alric, "BIS"), true, "the council member answers for Corvin")
    T.eq(answerOn(merrit, keyB, CORVIN).index, 2, "Corvin has BIS")
    T.is_nil(answerOn(merrit, keyB, CORVIN).note, "a fresh row has no note")

    -- ===== Non-council sender --------------------------------------------------------
    RaidSim.As(sinja, function()
        local okSend, why = sinja.KART.LC.SendFree({
            kind = "CL_ANSWER", dropKey = keyB, playerGUID = CORVIN, senderNo = 1, index = 5,
        })
        T.eq(okSend, false, "a raider cannot set someone else's answer")
        T.eq(why, "foreign", "the reducer names the foreign sender")
    end)
    deliver(merrit, "CL_ANSWER", {
        kind = "CL_ANSWER", dropKey = keyB, playerGUID = CORVIN, senderGUID = SINJA,
        senderNo = 9, index = 5,
    }, sinja, "Sinja-TarrenMill", "RAID")
    T.eq(answerOn(merrit, keyB, CORVIN).index, 2, "a forged answer from a raider is dropped")
    deliver(merrit, "CL_ANSWER", {
        kind = "CL_ANSWER", dropKey = keyB, playerGUID = CORVIN, senderGUID = ALRIC,
        senderNo = 9, index = 2,
    }, alric, "Alric-TarrenMill", "RAID")
    T.eq(answerOn(merrit, keyB, CORVIN).senderNos[ALRIC], 9,
        "the same shape from the council member lands")
    RaidSim.As(merrit, function()
        local okSend, why = merrit.KART.LC.SendFree({
            kind = "CL_ANSWER", dropKey = keyB, playerGUID = CORVIN, senderNo = 1, index = 5,
        })
        T.eq(okSend, false, "the writer outside the council cannot set an answer")
        T.eq(why, "foreign", "the writer is a foreign sender for answers")
    end)

    -- A restriction would keep the change on this panel alone.
    sent = #RaidSim.Sent(sim, "CL_ANSWER")
    menuOn(alric, keyB, CORVIN)
    C_ChatInfo.InChatMessagingLockdown = function() return true end
    click(alric, "Other")
    C_ChatInfo.InChatMessagingLockdown = savedLockdown
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), sent, "a restricted change sends nothing")
    T.eq(answerOn(alric, keyB, CORVIN).index, 2, "a restricted change leaves the row")

    -- ===== Award as ------------------------------------------------------------------
    -- The writer clicks directly: Sinja, who answered Upgrade, as Banking.
    local given = #RaidSim.Sent(sim, "CL_GIVEN")
    menuOn(merrit, keyA, SINJA)
    T.eq(click(merrit, L.LC_REASON_BANKING), true, "the writer awards as Banking")
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given + 1, "the writer writes the award")
    T.eq(#RaidSim.Sent(sim, "CL_ASK"), 0, "the writer does not whisper himself")
    for _, client in ipairs({ merrit, alric, bramor, sinja }) do
        local award = awardOn(client, keyA)
        T.eq(award and award.winnerGUID, SINJA, "Sinja wins drop A")
        T.eq(award and award.reason, "Banking", "the reason is Banking")
    end
    T.eq(awardOn(merrit, keyA).answer, 3, "the award keeps Sinja's answer index")
    T.eq(historyRow(merrit, keyA) and historyRow(merrit, keyA).reason, "Banking",
        "history stores Banking")
    T.truthy(exported(merrit, keyA):find('"response":"Banking"', 1, true),
        "the export shows Banking")

    -- A council member asks: Corvin, whose answer Alric set to BIS, as Disenchant.
    menuOn(alric, keyB, CORVIN)
    T.eq(click(alric, "Disenchant"), true, "the council member awards as Disenchant")
    local asks = RaidSim.Sent(sim, "CL_ASK")
    local env = alric.KART.LC.Decode(asks[#asks].msg)
    T.eq(env.body.why, "disenchant", "the ask carries the reason key")
    T.is_nil(env.body.action, "a give still omits the action")
    T.eq(awardOn(merrit, keyB).reason, "Disenchant", "the writer writes Disenchant")
    T.eq(awardOn(alric, keyB).reason, "Disenchant", "the asker sees Disenchant")
    T.eq(historyRow(bramor, keyB) and historyRow(bramor, keyB).reason, "Disenchant",
        "history stores Disenchant")

    -- Sinja passed on drop C. Pass has no answer text; Nothing still stands.
    T.eq(answer(sinja, keyC, 1, 1), true, "Sinja passes on drop C")
    menuOn(alric, keyC, SINJA)
    T.eq(click(alric, "Nothing"), true, "the council member awards a pass as Nothing")
    T.eq(awardOn(merrit, keyC) and awardOn(merrit, keyC).winnerGUID, SINJA, "a passer can win")
    T.eq(awardOn(merrit, keyC).reason, "Nothing", "the reason is Nothing")
    T.truthy(exported(merrit, keyC):find('"response":"Nothing"', 1, true),
        "the export shows Nothing")

    -- Bramor never answered drop D. He takes it to the bank himself.
    T.is_nil(answerOn(merrit, keyD, BRAMOR), "Bramor has no answer on drop D")
    menuOn(alric, keyD, BRAMOR)
    T.eq(click(alric, "Banking"), true, "a person without an answer can be awarded as Banking")
    T.eq(awardOn(merrit, keyD) and awardOn(merrit, keyD).winnerGUID, BRAMOR, "Bramor wins drop D")
    T.eq(awardOn(merrit, keyD).reason, "Banking", "the reason is Banking")

    -- ===== Correct as ----------------------------------------------------------------
    menu = menuOn(alric, keyA, SINJA)
    T.eq(labelsOf(menu), "Cast a vote|Change answer|Correct to Sinja|Correct as|Take the award back",
        "an awarded drop offers correct as")
    T.eq(labelsOf(KARTTEST.MenuEntry("Correct as")), "Disenchant|Banking|Nothing",
        "correct as offers the three fixed reasons")
    T.eq(click(alric, "Disenchant"), true, "the council member corrects the reason only")
    asks = RaidSim.Sent(sim, "CL_ASK")
    env = alric.KART.LC.Decode(asks[#asks].msg)
    T.eq(env.body.action, "correct", "the ask is a correction")
    T.eq(env.body.why, "disenchant", "the correction carries the key")
    T.eq(awardOn(merrit, keyA).winnerGUID, SINJA, "the winner stays Sinja")
    T.eq(awardOn(merrit, keyA).reason, "Disenchant", "the reason becomes Disenchant")
    T.eq(historyRow(merrit, keyA).reason, "Disenchant", "history follows the correction")
    T.truthy(exported(merrit, keyA):find('"response":"Disenchant"', 1, true),
        "the export follows the correction")

    menuOn(merrit, keyB, SINJA)
    T.eq(click(merrit, L.LC_REASON_NOTHING), true, "the writer corrects to Sinja as Nothing")
    T.eq(awardOn(alric, keyB).winnerGUID, SINJA, "drop B moves to Sinja")
    T.eq(awardOn(alric, keyB).reason, "Nothing", "with Nothing")
    T.eq(historyRow(alric, keyB).winner, "Sinja", "history names Sinja")
    T.eq(historyRow(alric, keyB).reason, "Nothing", "history stores Nothing")

    menuOn(alric, keyB, CORVIN)
    T.eq(click(alric, "Correct to Corvin"), true, "a plain correction back to Corvin")
    T.eq(awardOn(merrit, keyB).reason, "BIS", "a plain correction uses the answer again")

    -- ===== Invalid why ---------------------------------------------------------------
    T.eq(answer(sinja, keyE, 2, 1), true, "Sinja answers BIS on drop E")
    deliver(merrit, "CL_ASK", {
        kind = "CL_ASK", dropKey = keyE, winnerGUID = SINJA, sessionId = SESSION, why = "junk",
    }, alric, "Alric-TarrenMill", "WHISPER")
    T.eq(awardOn(merrit, keyE) and awardOn(merrit, keyE).reason, "BIS",
        "an unknown key falls back to the answer")
    deliver(merrit, "CL_ASK", {
        kind = "CL_ASK", action = "correct", dropKey = keyE, winnerGUID = SINJA,
        sessionId = SESSION, why = 42,
    }, alric, "Alric-TarrenMill", "WHISPER")
    T.eq(awardOn(merrit, keyE).reason, "BIS", "a number is not a reason key")
    deliver(merrit, "CL_ASK", {
        kind = "CL_ASK", action = "correct", dropKey = keyE, winnerGUID = SINJA,
        sessionId = SESSION, why = "Banking",
    }, alric, "Alric-TarrenMill", "WHISPER")
    T.eq(awardOn(merrit, keyE).reason, "BIS", "the English word is not a key")
    deliver(merrit, "CL_ASK", {
        kind = "CL_ASK", action = "correct", dropKey = keyE, winnerGUID = SINJA,
        sessionId = SESSION, why = "banking",
    }, alric, "Alric-TarrenMill", "WHISPER")
    T.eq(awardOn(merrit, keyE).reason, "Banking", "the key itself is taken")
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.AskAward(keyE, SINJA, "correct", "junk"), true,
            "the writer may correct with an unknown key")
    end)
    T.eq(awardOn(merrit, keyE).reason, "BIS", "the writer's unknown key keeps the answer")
    local before = #RaidSim.Sent(sim, "CL_ASK")
    refill()
    RaidSim.As(alric, function()
        alric.KART.LC.AskAward(keyE, SINJA, "correct", "junk")
    end)
    asks = RaidSim.Sent(sim, "CL_ASK")
    T.eq(#asks, before + 1, "the council member's ask still goes out")
    T.is_nil(alric.KART.LC.Decode(asks[#asks].msg).body.why, "an unknown key stays off the wire")
    refill()
    RaidSim.As(alric, function()
        alric.KART.LC.AskAward(keyE, nil, "takeback", "banking")
    end)
    asks = RaidSim.Sent(sim, "CL_ASK")
    T.is_nil(alric.KART.LC.Decode(asks[#asks].msg).body.why, "a take-back carries no key")
    T.is_nil(awardOn(merrit, keyE), "the take-back lands")

    -- A menu opened before someone else awarded still says Award as. Its click
    -- is refused like the plain Award, and does not become a correction.
    menuOn(alric, keyE, SINJA)
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.AskAward(keyE, CORVIN), true, "the writer awards drop E to Corvin")
    end)
    before = #RaidSim.Sent(sim, "CL_ASK")
    click(alric, "Banking")
    T.eq(#RaidSim.Sent(sim, "CL_ASK"), before, "the stale award as sends nothing")
    T.eq(awardOn(merrit, keyE).winnerGUID, CORVIN, "Corvin keeps drop E")
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.AskAward(keyE, nil, "takeback"), true, "the writer takes drop E back")
    end)

    -- The usual case: the writer is also on the council and banks the item himself.
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LCPanel.Hand(ALRIC), true, "the writer hands the pen to the council member")
    end)
    T.eq(merrit.KART.LC.State().writer, ALRIC, "Alric writes now")
    menu = menuOn(alric, keyE, ALRIC)
    T.eq(labelsOf(menu), "Cast a vote|Change answer|Award|Award as",
        "a writing council member gets all four entries on his own row")
    before = #RaidSim.Sent(sim, "CL_ASK")
    given = #RaidSim.Sent(sim, "CL_GIVEN")
    T.eq(click(alric, "Banking"), true, "he awards himself as Banking")
    T.eq(#RaidSim.Sent(sim, "CL_ASK"), before, "the writer asks nobody")
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given + 1, "the award is written directly")
    T.eq(awardOn(merrit, keyE).winnerGUID, ALRIC, "Alric wins drop E")
    T.eq(awardOn(merrit, keyE).reason, "Banking", "as Banking")

    -- ===== Stale pooled row ----------------------------------------------------------
    -- The menu row is a pooled button. An answer that arrives while the menu is
    -- open re-sorts the panel and puts someone else into that button. Every
    -- entry must still act on the person the menu was opened for.
    local numbers = {}
    local others = { corvin = sim.byName.Corvin, bramor = bramor, merrit = merrit }
    local cycle = { "corvin", "bramor", "merrit" }
    local turn = 0
    local function moveAway(row)
        for _ = 1, 12 do
            turn = turn + 1
            local name = cycle[(turn - 1) % #cycle + 1]
            numbers[name] = (numbers[name] or 0) + 1
            -- BIS sorts above Sinja and Pass below her, so each flip crosses her.
            answer(others[name], keyF, (numbers[name] % 2 == 0) and 1 or 2, numbers[name])
            KARTTEST.AdvanceTime(0.5)
            if row.guid ~= SINJA then return true end
        end
        return false
    end
    local function staleMenu(label)
        menuOn(alric, keyF, SINJA)
        local row
        RaidSim.As(alric, function() row = alric.KART.LCPanel.CandidateRow(SINJA) end)
        T.eq(moveAway(row), true, label .. ": an incoming answer moves someone else into the row")
        return row.guid
    end
    T.eq(answer(sinja, keyF, 2, 1, "mine"), true, "Sinja answers BIS on drop F")

    local occupant = staleMenu("change answer")
    T.eq(click(alric, "Transmog"), true, "the stale change answer clicks")
    T.eq(answerOn(merrit, keyF, SINJA).index, 6, "Sinja's answer changes")
    T.eq(answerOn(merrit, keyF, SINJA).senderGUID, ALRIC, "Alric set Sinja's answer")
    local moved = answerOn(merrit, keyF, occupant)
    T.eq(moved and moved.senderGUID, occupant, "the person now in that row keeps his own answer")

    staleMenu("award as")
    T.eq(click(alric, "Banking"), true, "the stale award as clicks")
    T.eq(awardOn(merrit, keyF) and awardOn(merrit, keyF).winnerGUID, SINJA, "award as gives Sinja the drop")

    staleMenu("take back")
    T.eq(click(alric, "Take the award back"), true, "the stale take back clicks")
    T.is_nil(awardOn(merrit, keyF), "the take-back lands")
    RaidSim.As(alric, function()
        T.eq(alric.KART.LCPanel.SelectedWinner(), SINJA, "the take-back selects Sinja")
    end)

    staleMenu("award")
    T.eq(click(alric, "Award (Transmog)"), true, "the stale award clicks")
    T.eq(awardOn(merrit, keyF) and awardOn(merrit, keyF).winnerGUID, SINJA, "the plain award goes to Sinja")

    refill()
    RaidSim.As(alric, function() alric.KART.LC.AskAward(keyF, CORVIN, "correct") end)
    T.eq(awardOn(merrit, keyF).winnerGUID, CORVIN, "Corvin holds drop F for the next check")
    staleMenu("correct")
    T.eq(click(alric, "Correct to Sinja"), true, "the stale correct clicks")
    T.eq(awardOn(merrit, keyF).winnerGUID, SINJA, "the correction goes to Sinja")

    refill()
    RaidSim.As(alric, function() alric.KART.LC.AskAward(keyF, CORVIN, "correct") end)
    staleMenu("correct as")
    T.eq(click(alric, "Nothing"), true, "the stale correct as clicks")
    T.eq(awardOn(merrit, keyF).winnerGUID, SINJA, "correct as goes to Sinja")
    T.eq(awardOn(merrit, keyF).reason, "Nothing", "with Nothing")

    staleMenu("vote")
    T.eq(click(alric, "Cast a vote"), true, "the stale vote entry clicks")
    T.eq(merrit.KART.LC.State().ballots[keyF][ALRIC].candidate, SINJA, "the vote goes to Sinja")


    -- ===== Own answer, and the raider's vote button after a change -----------------
    menuOn(alric, keyG, ALRIC)
    T.eq(click(alric, "Upgrade"), true, "Alric changes his own answer")
    T.eq(answerOn(merrit, keyG, ALRIC).index, 3, "his answer is Upgrade")
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Refresh()
        local row = alric.KART.LCPanel.CandidateRow(ALRIC)
        T.eq(row.cols.answer:GetText(), "Upgrade", "his own change has no star")
        T.is_nil(row.tipLines.answer, "and no set-by tip")
    end)

    T.eq(answer(sinja, keyG, 2, 1), true, "Sinja answers BIS on drop G")
    menuOn(alric, keyG, SINJA)
    T.eq(click(alric, "Offspec"), true, "the council member changes it to Offspec")
    T.eq(answerOn(sinja, keyG, SINJA).senderGUID, ALRIC, "Sinja's client sees Alric's change")
    sent = #RaidSim.Sent(sim, "CL_ANSWER")
    refill()
    RaidSim.As(sinja, function()
        local vote = sinja.KART.LCVote
        vote.Show()
        vote.Refresh()
        local at
        for i, card in ipairs(vote.Cards(sinja.KART.LC.State())) do
            for _, k in ipairs(card.keys) do
                if k == keyG then at = i end
            end
        end
        T.truthy(at, "Sinja's vote window has a card for drop G")
        local chip = at and vote.AnswerButton(at, 5)
        T.truthy(chip, "the card has the Other chip")
        if chip then chip:Click() end
        vote.Hide()
    end)
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), sent + 1, "the vote button sends one answer")
    T.eq(answerOn(merrit, keyG, SINJA).index, 5, "her vote button answer wins")
    T.eq(answerOn(merrit, keyG, SINJA).senderGUID, SINJA, "the row is hers again")
    T.eq(answerOn(merrit, keyG, SINJA).senderNos[SINJA], 2, "her vote button took her own next number")

    -- ===== History: award reasons are not wins --------------------------------------
    local banked = historyRow(merrit, keyD)
    T.eq(banked and banked.isAwardReason, true, "a Banking row is an award reason")
    T.eq(banked and banked.responseID, 2, "Banking is RC's award reason 2")
    T.truthy(exported(merrit, keyD):find('"isAwardReason":"true"', 1, true),
        "the export marks Banking as an award reason")
    T.truthy(exported(merrit, keyD):find('"responseID":"2"', 1, true),
        "the export numbers Banking like RC")
    T.eq(historyRow(merrit, keyC).responseID, 3, "Nothing is award reason 3, like RC's Free")
    T.eq(historyRow(merrit, keyF).responseID, 3, "a correction to Nothing renumbers the row")
    T.eq(historyRow(merrit, keyF).isAwardReason, true, "and marks it as an award reason")
    T.eq(historyRow(merrit, keyB).reason, "BIS", "drop B was corrected back to an answer")
    T.is_nil(historyRow(merrit, keyB).isAwardReason, "an answer reason is not an award reason")
    T.is_nil(historyRow(merrit, keyB).responseID, "and has no award number")
    T.truthy(exported(merrit, keyB):find('"isAwardReason":"false"', 1, true),
        "the export leaves an answer unmarked")
    -- The window and the "All" export show the stored rows of the current session too.
    RaidSim.As(merrit, function()
        local LH = merrit.KART.LH
        T.eq(merrit.KART.LC.State().sessionId, SESSION, "the session is still current")
        local function liveEntry(id)
            for _, e in ipairs(LH.FilteredEntries()) do
                if e.id == id then return e end
            end
        end
        local function jsonOf(id)
            local all = LH.BuildRCLootCouncilJSON()
            for obj in all:gmatch("{[^{}]*}") do
                local item, copy, at = id:match("^k(%d+)c(%d+)e%d+t(%d+)$")
                if obj:find('"id":"' .. at .. "-" .. (item * 100 + copy) .. '"', 1, true) then return obj end
            end
            return ""
        end
        local liveBank = liveEntry(keyD)
        T.truthy(liveBank and liveBank == historyRow(merrit, keyD), "drop D is the stored row")
        T.eq(liveBank and liveBank.isAwardReason, true, "the live Banking give is an award reason")
        T.eq(liveBank and liveBank.responseID, 2, "the live Banking give is number 2")
        local corrected = liveEntry(keyF)
        T.truthy(corrected and corrected == historyRow(merrit, keyF), "drop F is the stored row")
        T.eq(corrected and corrected.isAwardReason, true, "the live correction to Nothing is an award reason")
        T.eq(corrected and corrected.responseID, 3, "the live correction to Nothing is number 3")
        local plain = liveEntry(keyB)
        T.is_nil(plain and plain.isAwardReason, "a live answer reason is not an award reason")
        T.truthy(jsonOf(keyD):find('"isAwardReason":"true"', 1, true), "the All export marks the Banking give")
        T.truthy(jsonOf(keyD):find('"responseID":"2"', 1, true), "the All export numbers the Banking give")
        T.truthy(jsonOf(keyF):find('"isAwardReason":"true"', 1, true), "the All export marks the correction")
        T.truthy(jsonOf(keyF):find('"responseID":"3"', 1, true), "the All export numbers the correction")
        T.truthy(jsonOf(keyB):find('"isAwardReason":"false"', 1, true), "the All export leaves BIS unmarked")
    end)

    -- ===== Custom sheet buttons ------------------------------------------------------
    for _, client in ipairs(sim.clients) do client.KART.LC.Reset() end
    RaidSim.ClearLog(sim)
    refill()
    local customHash = "1:" .. MERRIT .. ":Need,Greed,Minor::" .. ALRIC
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "row-menu-custom",
            encounter = ENC, killedAt = AT + 1, drops = { { itemID = ITEMS[1], copy = 1 } },
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT, sheetHash = customHash,
        }), true, "a session with custom buttons opens")
    end)
    local customKey = bramor.KART.LCSession.DropKey(ITEMS[1], 1, ENC, AT + 1)
    menuOn(alric, customKey, SINJA)
    T.eq(labelsOf(KARTTEST.MenuEntry("Change answer")), "Need|Greed|Minor|Pass",
        "change answer lists the custom buttons in order, then Pass")
    T.eq(click(alric, "Greed"), true, "the council member picks Greed")
    T.eq(answerOn(merrit, customKey, SINJA).index, 3, "Greed is answer 3")

    -- ===== Pipes in a note and a button text -------------------------------------------
    -- Both are typed by a player. A single pipe starts an escape code in the client.
    local function openPlain(id, at, count, sheetHash)
        local list, ids = {}, {}
        for i = 1, count do
            list[i] = { itemID = ITEMS[i], copy = 1 }
            ids[i] = bramor.KART.LCSession.DropKey(ITEMS[i], 1, ENC, at)
        end
        refill()
        RaidSim.As(merrit, function()
            T.eq(merrit.KART.LC.Broadcast({
                kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = id,
                encounter = ENC, killedAt = at, drops = list,
                raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
                writer = MERRIT, sheetHash = sheetHash,
            }), true, id .. " opens")
        end)
        return ids
    end
    for _, client in ipairs(sim.clients) do client.KART.LC.Reset() end
    local piped = openPlain("row-menu-pipe", AT + 2, 1, "1:" .. MERRIT .. ":Ne|cffed,Greed::" .. ALRIC)
    T.eq(answer(sinja, piped[1], 2, 1, "a|cffff0000b"), true, "Sinja writes a note with a pipe")
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.AskAward(piped[1], SINJA), true, "the piped answer is awarded")
    end)
    RaidSim.As(alric, function()
        local panel = alric.KART.LCPanel
        panel.Show()
        panel.Select(piped[1])
        panel.Refresh()
        local row = panel.CandidateRow(SINJA)
        local savedAdd = GameTooltip.AddLine
        local tip = {}
        GameTooltip.AddLine = function(_, ...) tip = { ... } end
        for _, hook in ipairs(row:GetScriptHooks("OnEnter")) do hook(row) end
        GameTooltip.AddLine = savedAdd
        T.eq(tip[1], "a||cffff0000b", "the note tooltip escapes the pipe")
        T.eq(tip[2], 1, "the note tooltip stays white")
        T.eq(tip[5], true, "the note tooltip still wraps")
        T.eq(panel.Window().dropHeadStatus.text:GetText(),
            string.format(alric.KART.L.LC_PANEL_AWARDED_WHY, "Sinja", "Ne||cffed"),
            "the awarded badge escapes the pipe")
        panel.Hide()
    end)

    -- ===== Answers under the chat lock ---------------------------------------------------
    -- The lock and the wake-up event are the client's. Nothing here calls the send.
    local function lock(on)
        C_ChatInfo.InChatMessagingLockdown = on and function() return true end or savedLockdown
    end
    local function wake(client, event, ...)
        refill()
        RaidSim.As(client, KARTTEST.FireEvent, event, ...)
    end
    local function press(client, card, index, note)
        refill()
        RaidSim.As(client, function()
            local vote = client.KART.LCVote
            vote.Show()
            if note then vote.CardFrame(card).noteBox:SetText(note) end
            vote.AnswerButton(card, index):Click()
            vote.Hide()
        end)
    end
    for _, client in ipairs(sim.clients) do client.KART.LC.Reset() end
    local locked = openPlain("row-menu-locked", GetServerTime(), 3, HASH)
    press(sinja, 1, 2)
    RaidSim.ClearLog(sim)
    lock(true)
    press(sinja, 2, 2)
    press(sinja, 2, 3, "for later")
    T.eq(answerOn(sinja, locked[2], SINJA).index, 3, "the locked answer shows for Sinja")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 0, "a locked chat sends no answer")
    T.is_nil(answerOn(alric, locked[2], SINJA), "the council does not have it yet")
    lock(false)
    wake(sinja, "PLAYER_REGEN_ENABLED")
    local late = answerOn(alric, locked[2], SINJA)
    T.eq(late and late.index, 3, "the council gets the latest answer once the chat opens")
    T.eq(late and late.note, "for later", "the note comes along")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 1, "one send, and only for what did not go out")
    wake(sinja, "PLAYER_REGEN_ENABLED")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 1, "the next fight does not send it again")

    -- A reload during the fight keeps the answer and still sends it once.
    lock(true)
    press(sinja, 2, 4)
    RaidSim.As(sinja, function()
        sinja.KART.LCSession.Write(sinja.KART.LC.State(), nil)
        sinja.KART.LC.Reset()
        sinja.KART.LC.Load()
        sinja.KART.LC.SetSheet({ distributor = MERRIT })
    end)
    lock(false)
    wake(sinja, "PLAYER_REGEN_ENABLED")
    wake(sinja, "PLAYER_REGEN_ENABLED")
    late = answerOn(alric, locked[2], SINJA)
    T.eq(late and late.index, 4, "an answer from before the reload reaches the council")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 2, "and is sent once")

    -- The session ends before Sinja's chat opens.
    lock(true)
    press(sinja, 3, 2)
    lock(false)
    refill()
    RaidSim.As(merrit, function()
        local state = merrit.KART.LC.State()
        merrit.KART.LC.Broadcast({
            kind = "CL_ENDED", logNo = state.logNo + 1, generation = state.generation,
            sessionId = state.sessionId,
        })
    end)
    T.eq(sinja.KART.LC.State().closed, true, "the session is closed for Sinja")
    wake(sinja, "PLAYER_REGEN_ENABLED")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 2, "a closed session gets no late answer")

    for _, client in ipairs(sim.clients) do client.KART.LC.Reset() end
    -- Most fights end without a session.
    local savedHandler, reported = geterrorhandler, nil
    geterrorhandler = function() return function(msg) reported = msg end end
    wake(sinja, "PLAYER_REGEN_ENABLED")
    geterrorhandler = savedHandler
    T.is_nil(reported, "a chat that opens without a session raises nothing")

    -- The writer opens and answers under the lock. The open has to leave first.
    lock(true)
    locked = openPlain("row-menu-locked-open", AT + 4, 1, HASH)
    press(merrit, 1, 2)
    T.is_nil(alric.KART.LC.State(), "the locked open has not left")
    lock(false)
    wake(merrit, "ENCOUNTER_END", ENC, "Boss", 16, 20, 1)
    T.eq(alric.KART.LC.State() and alric.KART.LC.State().sessionId, "row-menu-locked-open",
        "the held open arrives")
    late = answerOn(alric, locked[1], MERRIT)
    T.eq(late and late.index, 2, "the writer's answer arrives after his open")

    T.eq(os.clock() - started < 5, true, "the row menu block stays under five seconds")
end, debug.traceback)
restore()
if not ok then error(err, 0) end
