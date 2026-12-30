-- The four council rules on the sheet: announce, allView, allVote, multiVote.
-- Each rule off is the council as it ran before them. Merrit writes and is not
-- on the council (deDE client, so the English chat line is proven). Alric is
-- the council. Sinja and Corvin are raiders. Bramor leads and holds the items.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"

local ENC = 3313
local ITEMS = { 251101, 251102, 251103, 251104 }
local RAID = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA }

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
local corvin = sim.byName.Corvin

-- The council-only hash every rule test builds on: path on, Merrit named,
-- built-in buttons, Alric the council.
local BASE = "1:" .. MERRIT .. "::" .. ALRIC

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

local function link(itemID, name)
    return "|cffa335ee|Hitem:" .. itemID .. "::::::::80:::::|h[" .. name .. "]|h|r"
end

-- A session per scenario. at is the kill time, which keeps every drop key apart.
local function open(id, at, hash, raid, links, keepPanels)
    local drops = {}
    for i = 1, #ITEMS do
        drops[i] = { itemID = ITEMS[i], copy = 1, link = links and links[i] or link(ITEMS[i], "Drop " .. i) }
    end
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function()
            client.KART.LC.Reset()
            if not keepPanels and client.KART.LCPanel.Hide then client.KART.LCPanel.Hide() end
        end)
    end
    refill()
    local ok
    RaidSim.As(merrit, function()
        ok = merrit.KART.LC.Broadcast({
            kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = id,
            encounter = ENC, killedAt = at, drops = drops,
            raid = raid or RAID, writer = MERRIT, sheetHash = hash,
        })
    end)
    T.eq(ok, true, "rules: " .. id .. " opens")
    local keys = {}
    for i = 1, #ITEMS do keys[i] = merrit.KART.LCSession.DropKey(ITEMS[i], 1, ENC, at) end
    return keys
end

local function stateOf(client) return client.KART.LC.State() end

local function ballotOf(client, dropKey, voter)
    local state = stateOf(client)
    local by = state and state.ballots and state.ballots[dropKey]
    return by and by[voter]
end

local function picksOf(client, dropKey, voter)
    local row = ballotOf(client, dropKey, voter)
    local list = client.KART.LCSession.BallotPicks(row)
    table.sort(list)
    return table.concat(list, ",")
end

local function vote(client, body)
    refill()
    local ok, why
    body.kind = "CL_BALLOT"
    RaidSim.As(client, function() ok, why = client.KART.LC.SendFree(body) end)
    return ok, why
end

-- The panel's own click path: select the row, press the chip.
local function chip(client, dropKey, guid)
    refill()
    RaidSim.As(client, function()
        local panel = client.KART.LCPanel
        panel.Show()
        panel.Select(dropKey)
        panel.Refresh()
        local row = panel.CandidateRow(guid)
        T.truthy(row, "rules: the panel lists the candidate")
        if row then row.mine:GetScript("OnClick")(row.mine) end
    end)
end

local function menuOn(client, dropKey, guid)
    KARTTEST.lastMenu = nil
    RaidSim.As(client, function()
        local panel = client.KART.LCPanel
        panel.Show()
        panel.Select(dropKey)
        panel.Refresh()
        local row = panel.CandidateRow(guid)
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

-- The last CL_BALLOT on the wire, decoded.
local function lastBallotBody()
    local sent = RaidSim.Sent(sim, "CL_BALLOT")
    local last = sent[#sent]
    local env = last and merrit.KART.LC.Decode(last.msg)
    return env and env.body
end

local function chatLines()
    local out = {}
    for _, line in ipairs(KARTTEST.chat) do out[#out + 1] = line end
    return out
end

local function ask(client, dropKey, guid, action, why)
    refill()
    local ok
    RaidSim.As(client, function() ok = client.KART.LC.AskAward(dropKey, guid, action, why) end)
    return ok
end

local savedLockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown

local function restore()
    if C_ChatInfo then C_ChatInfo.InChatMessagingLockdown = savedLockdown end
    for _, client in ipairs(sim.clients) do
        if client.KART.LCLoot and client.KART.LCLoot.Reset then client.KART.LCLoot.Reset() end
        client.env.KART_Settings.kartCouncilActive = false
        client.env.KART_Settings.lcSheet = nil
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
    end
    KARTTEST.ClearChat()
end

local ok, err = xpcall(function()
    local started = os.clock()
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.rcCouncilMembers = "Alric"
        client.env.KART_Settings.lcAutoPass = false
        client.KART.LC.Reset()
    end
    RaidSim.ClearLog(sim)
    KARTTEST.ClearChat()
    flag(true)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = MERRIT })
    end

    -- ===== Wire and storage ------------------------------------------------------------
    local LC = bramor.KART.LC
    T.is_nil(LC.RulesNumber({}), "no rule is no number")
    T.eq(LC.RulesNumber({ announce = true }), 1, "announce is bit 1")
    T.eq(LC.RulesNumber({ allView = true }), 2, "allView is bit 2")
    T.eq(LC.RulesNumber({ allVote = true }), 6, "allVote brings allView along")
    T.eq(LC.RulesNumber({ multiVote = true }), 8, "multiVote is bit 8")
    T.eq(LC.RulesNumber({ announce = true, allView = true, allVote = true, multiVote = true }), 15,
        "every rule is 15")
    local none = LC.RulesFromHash(BASE)
    T.eq(none.announce or none.allView or none.allVote or none.multiVote, false,
        "a hash without the rules field is every rule off")
    T.eq(LC.RulesFromHash(nil).multiVote, false, "no hash is every rule off")
    T.eq(LC.RulesFromHash(BASE .. ":9").announce, true, "9 reads announce")
    T.eq(LC.RulesFromHash(BASE .. ":9").multiVote, true, "9 reads multiVote")
    T.eq(LC.RulesFromHash(BASE .. ":9").allVote, false, "9 does not read allVote")
    T.eq(LC.RulesFromHash(BASE .. ":1025").announce, false, "1025 is out of range and reads as off")
    T.eq(LC.RulesFromHash(BASE .. ":0").allView, false, "0 reads as off")
    T.eq(LC.CouncilFromHash(BASE .. ":15")[1], ALRIC, "the council reads past the rules field")
    T.eq(#LC.CouncilFromHash(BASE .. ":15"), 1, "the rules field is not a council GUID")
    T.eq(#LC.ButtonsFromHash(BASE .. ":15"), 5, "the buttons read past the rules field")
    local custom = "1:" .. MERRIT .. ":Need,Greed:" .. ALRIC
    T.eq(LC.ButtonsFromHash(custom .. ":4")[2], "Greed", "a custom list reads past the rules field")

    -- The leader sends rules. Every raider stores them; a sheet without rules
    -- is the same text as before the rules.
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT }), true, "a sheet without rules")
    end)
    local plain = LC.SheetHash()
    T.eq(plain:find(":", #("1:" .. MERRIT) + 1, true) ~= nil, true, "the plain sheet carries the council")
    T.eq(select(2, plain:gsub(":", ":")), 3, "a plain sheet is four fields, as before the rules")
    T.is_nil(alric.env.KART_Settings.lcSheet.rules, "a plain sheet stores no rules key")
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT, rules = 13 }), true,
            "a sheet with rules")
    end)
    T.eq(LC.SheetHash(), plain .. ":13", "rules ride as one more field")
    T.eq(#LC.SheetHash() - #plain, 3, "rules cost three bytes on the sheet")
    for _, client in ipairs({ merrit, alric, sinja, corvin }) do
        T.eq(client.env.KART_Settings.lcSheet.rules, 13, "the raider stores the rules " .. client.name)
        T.eq(client.KART.LC.SheetRules().multiVote, true, "the live sheet reads multiVote " .. client.name)
        T.eq(client.KART.LC.SheetRules().allVote, true, "the live sheet reads allVote " .. client.name)
    end
    -- Rules with no buttons and no council: every field before it is written.
    for _, client in ipairs(sim.clients) do client.env.KART_Settings.rcCouncilMembers = "" end
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT, rules = 8 }), true,
            "rules alone")
    end)
    T.eq(LC.SheetHash(), "1:" .. MERRIT .. ":::8", "rules alone leave the other fields empty")
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 8, "a raider parses rules alone")
    T.is_nil(sinja.env.KART_Settings.lcSheet.councilList, "an empty council field stays empty")
    for _, client in ipairs(sim.clients) do client.env.KART_Settings.rcCouncilMembers = "Alric" end
    -- A rules field out of range rejects the whole sheet.
    for _, bad in ipairs({ "0", "1024", "9999" }) do
        refill()
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:1:" .. MERRIT .. ":::" .. bad .. ":77", bramor.KASC:DefaultChannel(),
                nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.eq(sinja.env.KART_Settings.lcSheet.rules, 8, "rules " .. bad .. " are refused")
    end
    -- Saved rules come back after a reload. A broken number is no rule.
    RaidSim.As(sinja, function()
        sinja.env.KART_Settings.lcSheet.rules = 5
        sinja.KART.LC.AdoptSaved()
        T.eq(sinja.KART.LC.SheetRules().announce, true, "a reload reads the saved rules")
        sinja.env.KART_Settings.lcSheet.rules = 2.5
        sinja.KART.LC.AdoptSaved()
        T.eq(sinja.KART.LC.SheetRules().allView, false, "a broken saved number is no rule")
        sinja.env.KART_Settings.lcSheet.rules = 4
        sinja.KART.LC.AdoptSaved()
        T.eq(sinja.KART.LC.SheetRules().allVote, true, "the saved allVote is live")
        sinja.env.KART_Settings.lcSheet.receivedAt = time() - 13 * 3600
        sinja.KART.LC.AdoptSaved()
        T.is_nil(sinja.env.KART_Settings.lcSheet, "an expired received sheet is dropped")
        T.eq(sinja.KART.LC.SheetRules().allVote, false, "an expired sheet drops the rules")
    end)
    -- The automatic resend forwards the saved rules.
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT, rules = 1, own = true }), true,
            "the lead's own sheet with announce")
    end)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 1, "the raid has announce")
    bramor.env.KART_Settings.lcSheet.rules = 9
    local autoBefore = #RaidSim.Sent(sim, "KA_SHEET")
    refill()
    RaidSim.As(bramor, function()
        bramor.env.KART_Settings.lcAutoSendSheet = false
        LC.ConsiderAutoSend()
        bramor.env.KART_Settings.lcAutoSendSheet = nil
        LC.ConsiderAutoSend()
    end)
    T.eq(#RaidSim.Sent(sim, "KA_SHEET"), autoBefore + 1, "the automatic send goes out")
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 9, "the automatic send carries the saved rules")
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT, rules = 1, own = true }), true,
            "back to announce")
    end)
    -- Size: forty council GUIDs plus every rule.
    local forty = {}
    for i = 1, 40 do forty[i] = string.format("Player-1096-%08X", i) end
    local fat = LC.HashWithCouncil(forty)
    T.eq(fat:sub(-2), ":1", "the forty-name hash carries the rules")
    print(string.format("rules: forty-name sheet hash %d bytes", #fat))

    -- ===== Default off: the ballot wire is the old one --------------------------------
    local keys = open("rules-off", 7100, BASE)
    local k1, k2 = keys[1], keys[2]
    local before = #RaidSim.Sent(sim, "CL_BALLOT")
    chip(alric, k1, SINJA)
    T.eq(#RaidSim.Sent(sim, "CL_BALLOT"), before + 1, "off: one ballot goes out")
    local body = lastBallotBody()
    T.eq(body and body.candidate, SINJA, "off: one vote travels as candidate")
    T.is_nil(body and body.picks, "off: one vote has no picks field")
    T.eq(ballotOf(merrit, k1, ALRIC).candidate, SINJA, "off: the stored row is the old shape")
    T.is_nil(ballotOf(merrit, k1, ALRIC).picks, "off: the stored row has no picks")
    chip(alric, k1, CORVIN)
    T.eq(picksOf(merrit, k1, ALRIC), CORVIN, "off: a vote for someone else replaces it")
    T.eq(lastBallotBody().candidate, CORVIN, "off: the replacement is candidate too")
    -- Max, 2026-12-24: clicking your own vote takes it back in both modes.
    chip(alric, k1, CORVIN)
    T.eq(picksOf(merrit, k1, ALRIC), "", "off: clicking my vote takes it back")
    body = lastBallotBody()
    T.is_nil(body.candidate, "off: the take-back has no candidate")
    T.is_nil(body.picks, "off: the take-back carries no picks table")
    T.eq(body.cleared, true, "off: the take-back is the cleared flag")
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Refresh()
        T.eq(alric.KART.LCPanel.CandidateRow(CORVIN).cols.vote:GetText(), "0",
            "off: the taken-back vote no longer counts")
    end)
    -- The cleared flag reaches the receiver with picks missing, as an empty
    -- table might not survive CBOR.
    T.eq(vote(alric, { dropKey = k1, candidate = SINJA, senderNo = 20 }), true, "off: a vote to clear")
    local clearMsg = alric.KART.LC.Encode("CL_BALLOT", {
        kind = "CL_BALLOT", dropKey = k1, cleared = true, senderNo = 21,
    }, ALRIC)
    RaidSim.As(merrit, function() merrit.KART.LC.AcceptWire(clearMsg, "RAID", "Alric") end)
    T.eq(picksOf(merrit, k1, ALRIC), "", "off: cleared without picks takes the vote back")
    T.eq(ballotOf(merrit, k1, ALRIC).senderNo, 21, "off: the cleared row keeps the number")
    T.eq(vote(alric, { dropKey = k1, cleared = true, picks = {}, senderNo = 22 }), true,
        "off: cleared with an empty table lands")
    T.eq(vote(alric, { dropKey = k1, cleared = true, candidate = SINJA, senderNo = 23 }), false,
        "off: cleared with a candidate is refused")
    T.eq(vote(alric, { dropKey = k1, cleared = true, picks = { SINJA }, senderNo = 23 }), false,
        "off: cleared with a pick is refused")
    T.eq(vote(alric, { dropKey = k1, cleared = "yes", senderNo = 23 }), false,
        "off: cleared that is not true is refused")
    -- Several candidates are refused without multiVote.
    T.eq(vote(alric, { dropKey = k2, picks = { SINJA, CORVIN }, senderNo = 1 }), false,
        "off: two picks are refused")
    T.is_nil(ballotOf(alric, k2, ALRIC), "off: the refused set writes no row")
    -- Sinja is not on the council.
    local okS, whyS = vote(sinja, { dropKey = k2, candidate = CORVIN, senderNo = 1 })
    T.eq(okS, false, "off: a raider outside the council cannot vote")
    T.eq(whyS, "foreign", "off: that is a foreign ballot")
    -- The panel is the council's and the writer's.
    KARTTEST.AdvanceTime(0.3)
    T.eq(sinja.KART.LCPanel.IsShown(), false, "off: the open does not show the raider the panel")
    T.eq(alric.KART.LCPanel.IsShown(), true, "off: the council sees the panel")
    T.eq(merrit.KART.LCPanel.IsShown(), true, "off: the writer sees the panel")
    RaidSim.As(sinja, function() sinja.env.SlashCmdList.KART("council") end)
    T.eq(sinja.KART.LCPanel.IsShown(), false, "off: the slash keeps the panel council-only")
    T.eq(sinja.KART.LCVote.IsShown(), true, "off: the slash still shows the vote window")
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Hide()
        bramor.env.SlashCmdList.KART("council")
    end)
    T.eq(bramor.KART.LCPanel.IsShown(), true, "off: the slash shows the raid lead the panel")
    -- No announce without the rule.
    KARTTEST.ClearChat()
    T.eq(ask(merrit, k1, SINJA), true, "off: the writer gives")
    T.eq(#chatLines(), 0, "off: a give without announce posts nothing")

    -- ===== note required -----
    -- 16 is the first answer button, 32 the second. Index 1 is Pass.
    keys = open("rules-note", 7100, BASE .. ":16")
    k1 = keys[1]
    KARTTEST.AdvanceTime(0.3)
    RaidSim.As(sinja, function()
        local view = sinja.KART.LCVote
        local L = sinja.KART.L
        local card = view.CardFrame(1)
        local function mine()
            local row = stateOf(sinja).answers[k1]
            return row and row[SINJA]
        end
        local function leaveBox(text)
            card.noteBox:SetText(text)
            card.noteBox:GetScript("OnTextChanged")(card.noteBox)
            card.noteBox:ClearFocus()
            card.noteBox:GetScript("OnEditFocusLost")(card.noteBox)
        end
        T.eq(view.AnswerButton(1, 2).tooltipText, L.LC_VOTE_NOTE_TIP, "note: the button says so")
        T.is_nil(view.AnswerButton(1, 3).tooltipText, "note: the next button does not")
        view.AnswerButton(1, 2):Click()
        T.is_nil(mine(), "note: a click without a note sends nothing")
        T.eq(card.noteBox:HasFocus(), true, "note: the cursor is in the note")
        T.eq(card.status.text:GetText(), L.LC_VOTE_NOTE_MISSING, "note: the card says what is missing")
        leaveBox("   ")
        T.is_nil(mine(), "note: spaces are no note")
        refill()
        leaveBox("best in slot")
        T.eq(mine() and mine().index, 2, "note: writing the note sends the clicked answer")
        T.eq(mine() and mine().note, "best in slot", "note: with that note")
        leaveBox("")
        T.eq(mine().note, "best in slot", "note: emptying the box keeps the sent note")
        T.eq(card.noteBox:GetText(), "best in slot", "note: and the box shows it again")
        refill()
        leaveBox("")
        view.AnswerButton(1, 3):Click()
        T.eq(mine().index, 3, "note: another answer needs none")
        card.noteBox:SetText("")
        view.AnswerButton(1, 2):Click()
        T.eq(mine().index, 3, "note: going back waits for the note")
        refill()
        view.AnswerButton(1, 1):Click()
        T.eq(mine().index, 1, "note: Pass never needs one")
        T.eq(card.status.text:GetText() ~= L.LC_VOTE_NOTE_MISSING, true, "note: and drops the wait")
    end)
    T.eq(stateOf(alric).answers[k1][SINJA].index, 1, "note: the council has the last answer")

    -- ===== allView ---------------------------------------------------------------------
    keys = open("rules-view", 7200, BASE .. ":2", { BRAMOR, MERRIT, ALRIC, SINJA })
    k1 = keys[1]
    KARTTEST.AdvanceTime(0.3)
    T.eq(sinja.KART.LCPanel.IsShown(), true, "view: the open shows the raider the panel")
    RaidSim.As(sinja, function()
        T.eq(sinja.KART.LCPanel.Pending(), false, "view: a looker-on has nothing left to do")
    end)
    T.eq(corvin.KART.LCPanel.IsShown(), false, "view: a raider not in the open event does not get it")
    RaidSim.As(sinja, function()
        local panel = sinja.KART.LCPanel
        panel.Select(k1, ALRIC)
        panel.Refresh()
        T.eq(panel.BallotButton():IsShown(), false, "view: no vote button")
        T.eq(panel.AwardButton():IsShown(), false, "view: no award button")
        T.eq(panel.CorrectButton():IsShown(), false, "view: no correct button")
        T.eq(panel.TakeButton():IsShown(), false, "view: no take-back button")
        T.eq(panel.EndButton():IsShown(), false, "view: no end button")
        T.eq(panel.PenButton():IsShown(), false, "view: no pen menu")
        T.eq(panel.HistoryButton():IsShown(), true, "view: history stays")
        T.eq(panel.CandidateRow(ALRIC).mine:IsShown(), false, "view: no vote chip")
        T.eq(panel.HeaderButton("mine").label:GetText(), "", "view: no vote column header")
        T.eq(panel.HeaderButton("vote").label:GetText() ~= "", true, "view: the vote count stays")
    end)
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Refresh()
        T.eq(merrit.KART.LCPanel.HeaderButton("mine").label:GetText() ~= "", true,
            "view: the writer outside the council keeps the header")
    end)
    T.is_nil(menuOn(sinja, k1, ALRIC), "view: no row menu")
    T.eq(vote(sinja, { dropKey = k1, candidate = ALRIC, senderNo = 1 }), false,
        "view: viewing is not voting")
    RaidSim.As(corvin, function() corvin.env.SlashCmdList.KART("council") end)
    T.eq(corvin.KART.LCPanel.IsShown(), false, "view: the slash needs a place in the open event")
    RaidSim.As(sinja, function()
        sinja.KART.LCPanel.Hide()
        sinja.env.SlashCmdList.KART("council")
    end)
    T.eq(sinja.KART.LCPanel.IsShown(), true, "view: the slash opens the panel for a raider")

    -- A panel left from the allView session does not show a council-only one.
    T.eq(sinja.KART.LCPanel.IsShown(), true, "view: the raider's panel is still up")
    open("rules-view-after", 7250, BASE, nil, nil, true)
    KARTTEST.AdvanceTime(0.3)
    T.eq(sinja.KART.LCPanel.IsShown(), false, "view: the next council-only open hides it")
    -- A panel opened before the kill does not show a council-only session.
    for _, client in ipairs(sim.clients) do RaidSim.As(client, function() client.KART.LC.Reset() end) end
    RaidSim.As(sinja, function() sinja.env.SlashCmdList.KART("council") end)
    T.eq(sinja.KART.LCPanel.IsShown(), true, "view: with no session the slash shows the empty panel")
    open("rules-view-before", 7260, BASE, nil, nil, true)
    KARTTEST.AdvanceTime(0.3)
    T.eq(sinja.KART.LCPanel.IsShown(), false, "view: the council-only open hides it")
    T.eq(alric.KART.LCPanel.IsShown(), true, "view: the council's panel stays")

    -- ===== allVote ---------------------------------------------------------------------
    keys = open("rules-vote", 7300, BASE .. ":6", { BRAMOR, MERRIT, ALRIC, SINJA })
    k1 = keys[1]
    KARTTEST.AdvanceTime(0.3)
    T.eq(sinja.KART.LCPanel.IsShown(), true, "vote: the open shows the raider the panel")
    RaidSim.As(sinja, function()
        T.eq(sinja.KART.LCPanel.Pending(), true, "vote: a raider who may vote still has something to do")
    end)
    RaidSim.As(sinja, function()
        local panel = sinja.KART.LCPanel
        panel.Select(k1, ALRIC)
        panel.Refresh()
        T.eq(panel.BallotButton():IsShown(), true, "vote: the vote button is there")
        T.eq(panel.AwardButton():IsShown(), false, "vote: still no award button")
        T.eq(panel.TakeButton():IsShown(), false, "vote: still no take-back button")
        T.eq(panel.CandidateRow(ALRIC).mine:IsShown(), true, "vote: the vote chip is there")
    end)
    local L = sinja.KART.L
    T.eq(labelsOf(menuOn(sinja, k1, ALRIC)), L.LC_MENU_VOTE, "vote: the raider's menu is the vote only")
    T.eq(click(sinja, L.LC_MENU_VOTE), true, "vote: the raider votes from the menu")
    for _, client in ipairs({ merrit, alric, bramor }) do
        T.eq(picksOf(client, k1, SINJA), ALRIC, "vote: the raider's vote arrives " .. client.name)
    end
    T.eq(labelsOf(menuOn(sinja, k1, ALRIC)), L.LC_MENU_UNVOTE, "vote: the menu offers the take-back")
    RaidSim.As(sinja, function()
        sinja.KART.LCPanel.Select(k1, ALRIC)
        sinja.KART.LCPanel.Refresh()
        T.eq(sinja.KART.LCPanel.BallotButton().label:GetText(), L.LC_BTN_UNVOTE,
            "vote: the button says remove on my own vote")
    end)
    T.eq(click(sinja, L.LC_MENU_UNVOTE), true, "vote: the raider takes the vote back")
    T.eq(picksOf(merrit, k1, SINJA), "", "vote: the take-back arrives")
    local okC, whyC = vote(corvin, { dropKey = k1, candidate = ALRIC, senderNo = 1 })
    T.eq(okC, false, "vote: a raider outside the open event cannot vote")
    T.eq(whyC, "foreign", "vote: his ballot is foreign")
    -- A forged ballot from Corvin is refused on the writer.
    local forged = corvin.KART.LC.Encode("CL_BALLOT", {
        kind = "CL_BALLOT", dropKey = k1, candidate = ALRIC, senderNo = 9,
    }, CORVIN)
    RaidSim.As(merrit, function()
        merrit.KART.LC.AcceptWire(forged, "RAID", "Corvin")
    end)
    T.is_nil(ballotOf(merrit, k1, CORVIN), "vote: a ballot from outside the raid list is refused")
    -- Awarding stays with the council and the writer.
    local given = #RaidSim.Sent(sim, "CL_GIVEN")
    ask(sinja, k1, ALRIC)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given, "vote: a raider's award ask gives nothing")
    T.is_nil(merrit.KART.LCSession.Award(stateOf(merrit), k1), "vote: the drop stays open")
    -- Corvin is not listed, the writer still writes for the council.
    T.eq(ask(alric, k1, SINJA), true, "vote: the council still asks")
    T.eq(merrit.KART.LCSession.Award(stateOf(merrit), k1).winnerGUID, SINJA, "vote: the council's ask gives")

    -- ===== multiVote -------------------------------------------------------------------
    keys = open("rules-multi", 7400, BASE .. ":8")
    k1, k2 = keys[1], keys[2]
    T.truthy(k2, "multi: a second drop")
    chip(alric, k1, SINJA)
    T.eq(lastBallotBody().picks and #lastBallotBody().picks, 1, "multi: a vote travels as picks")
    chip(alric, k1, CORVIN)
    for _, client in ipairs({ merrit, sinja, bramor, corvin }) do
        T.eq(picksOf(client, k1, ALRIC), table.concat({ CORVIN, SINJA }, ","),
            "multi: both votes arrive " .. client.name)
    end
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Refresh()
        local panel = alric.KART.LCPanel
        T.eq(panel.CandidateRow(SINJA).cols.vote:GetText(), "1", "multi: Sinja counts one vote")
        T.eq(panel.CandidateRow(CORVIN).cols.vote:GetText(), "1", "multi: Corvin counts one vote")
        T.eq(panel.CandidateRow(BRAMOR).cols.vote:GetText(), "0", "multi: Bramor counts none")
        T.eq(panel.CandidateRow(SINJA).mine.text:GetText() ~= "+", true, "multi: Sinja's chip is ticked")
        T.eq(panel.CandidateRow(CORVIN).mine.text:GetText() ~= "+", true, "multi: Corvin's chip is ticked")
    end)
    chip(alric, k1, SINJA)
    T.eq(picksOf(merrit, k1, ALRIC), CORVIN, "multi: clicking a ticked vote takes only that one back")
    -- A lost set heals: number 7 names the whole set, whatever came before.
    T.eq(vote(alric, { dropKey = k1, picks = { SINJA, BRAMOR, SINJA }, senderNo = 7 }), true,
        "multi: a later full set lands")
    T.eq(picksOf(merrit, k1, ALRIC), table.concat({ BRAMOR, SINJA }, ","),
        "multi: the full set replaces the row, a repeat counts once")
    T.eq(vote(alric, { dropKey = k1, picks = {}, senderNo = 8 }), true, "multi: an empty set lands")
    T.eq(picksOf(merrit, k1, ALRIC), "", "multi: an empty set removes every vote")
    T.eq(vote(alric, { dropKey = k1, picks = { SINJA }, senderNo = 8 }), false,
        "multi: an equal number is old")
    T.eq(vote(alric, { dropKey = k1, picks = { "Player-1096-FFFFFFFF" }, senderNo = 9 }), false,
        "multi: a pick outside the raid is refused")
    T.eq(vote(alric, { dropKey = k1, picks = { SINJA }, candidate = SINJA, senderNo = 9 }), false,
        "multi: candidate and picks together are refused")
    T.eq(vote(alric, { dropKey = k1, picks = { [1] = SINJA, [3] = CORVIN }, senderNo = 9 }), false,
        "multi: a sparse set is refused")
    T.eq(vote(sinja, { dropKey = k1, picks = { CORVIN }, senderNo = 1 }), false,
        "multi: voting for all is a separate rule")
    -- Forty picks: the transport bound and the encoded size.
    local fortyRaid = {}
    for i = 1, 40 do fortyRaid[i] = string.format("Player-1096-%08X", i) end
    local wide = merrit.KART.LC.Encode("CL_BALLOT", {
        kind = "CL_BALLOT", dropKey = k1, picks = fortyRaid, senderNo = 10,
        playerGUID = ALRIC, senderGUID = ALRIC,
    }, ALRIC)
    local one = merrit.KART.LC.Encode("CL_BALLOT", {
        kind = "CL_BALLOT", dropKey = k1, candidate = SINJA, senderNo = 10,
        playerGUID = ALRIC, senderGUID = ALRIC,
    }, ALRIC)
    print(string.format("rules: ballot encoded, one candidate %d bytes, forty picks %d bytes", #one, #wide))
    T.truthy(merrit.KART.LC.Decode(wide), "multi: forty picks decode within the envelope bounds")

    -- ===== Freeze per session ----------------------------------------------------------
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT, own = true }), true,
            "freeze: the sheet drops every rule mid-session")
    end)
    T.eq(sinja.KART.LC.SheetRules().multiVote, false, "freeze: the live sheet has no rule")
    T.eq(merrit.KART.LC.RulesFromHash(stateOf(merrit).sheetHash).multiVote, true,
        "freeze: the open session keeps its rules")
    T.eq(vote(alric, { dropKey = k2, picks = { SINJA, CORVIN }, senderNo = 1 }), true,
        "freeze: the open session still takes several votes")
    T.eq(picksOf(merrit, k2, ALRIC), table.concat({ CORVIN, SINJA }, ","),
        "freeze: the writer stores both")
    keys = open("rules-next", 7500, merrit.KART.LC.SheetHash())
    T.eq(vote(alric, { dropKey = keys[1], picks = { SINJA, CORVIN }, senderNo = 1 }), false,
        "freeze: the next session takes the new sheet")

    -- A reload keeps the session's rules: the hash is saved with the session.
    local now = time()
    keys = open("rules-reload", now - 60, BASE .. ":9")
    T.eq(vote(alric, { dropKey = keys[1], picks = { SINJA, CORVIN }, senderNo = 1 }), true,
        "reload: two votes before the reload")
    T.eq(ask(merrit, keys[2], SINJA), true, "reload: the writer gives before the reload")
    KARTTEST.ClearChat()
    for _, client in ipairs({ alric, merrit }) do
        RaidSim.As(client, function()
            client.KART.LCSession.Write(client.KART.LC.State(), nil)
            client.KART.LC.Reset()
            client.KART.LC.Load()
        end)
    end
    T.eq(stateOf(alric) and stateOf(alric).sheetHash, BASE .. ":9", "reload: the session hash comes back")
    T.eq(picksOf(alric, keys[1], ALRIC), table.concat({ CORVIN, SINJA }, ","), "reload: the pick set comes back")
    T.eq(vote(alric, { dropKey = keys[1], picks = { SINJA, BRAMOR }, senderNo = 2 }), true,
        "reload: the restored session still takes several votes")
    T.eq(#chatLines(), 0, "reload: a restored award is not announced again")
    -- The reload also read the saved sheet, which names no writer on the card.
    for _, client in ipairs(sim.clients) do client.KART.LC.SetSheet({ distributor = MERRIT }) end

    -- ===== announce --------------------------------------------------------------------
    local function sized(itemID, total)
        local lead = "|cffa335ee|Hitem:" .. itemID .. "::::::::80:::::|h["
        return lead .. string.rep("W", total - #lead - 5) .. "]|h|r"
    end
    -- 7 + 233 + 9 leaves 6 bytes: " (" + 3 + ")". 7 + 237 + 9 leaves 2.
    local LONG = sized(ITEMS[3], 233)
    local TIGHT = sized(ITEMS[4], 237)
    keys = open("rules-say", 7700, BASE .. ":1", nil, { nil, nil, LONG, TIGHT })
    k1 = keys[1]
    local linkA = link(ITEMS[1], "Drop 1")
    refill()
    RaidSim.As(sinja, function()
        sinja.KART.LC.SendFree({ kind = "CL_ANSWER", dropKey = k1, index = 3, senderNo = 1 })
    end)
    KARTTEST.ClearChat()
    T.eq(ask(alric, k1, SINJA), true, "say: the council asks the writer")
    local lines = chatLines()
    T.eq(#lines, 1, "say: one line for the whole raid")
    T.eq(lines[1] and lines[1].msg, "[KART] " .. linkA .. " -> Sinja (Upgrade)",
        "say: the give in English on a German writer")
    T.eq(lines[1] and lines[1].channel, "RAID", "say: raid chat")
    T.eq(lines[1] and lines[1].by, merrit.unit, "say: the writer posts")
    KARTTEST.ClearChat()
    T.eq(ask(alric, k1, CORVIN, "correct", "banking"), true, "say: the council corrects")
    T.eq(chatLines()[1] and chatLines()[1].msg, "[KART] Corrected: " .. linkA .. " -> Corvin (Banking)",
        "say: the correction")
    KARTTEST.ClearChat()
    T.eq(ask(merrit, k1, nil, "takeback"), true, "say: the writer takes it back")
    T.eq(chatLines()[1] and chatLines()[1].msg, "[KART] Taken back: " .. linkA, "say: the take-back")
    T.eq(#chatLines(), 1, "say: one line for the take-back")
    -- A wire copy of an event already in the log is a duplicate and says nothing.
    KARTTEST.ClearChat()
    local state = stateOf(merrit)
    local again = state.log[#state.log]
    RaidSim.As(merrit, function() merrit.KART.LC.Broadcast(again) end)
    T.eq(#chatLines(), 0, "say: a duplicate is not announced")
    -- The chat lock drops the line. It does not come back after the fight.
    C_ChatInfo.InChatMessagingLockdown = function() return true, 1 end
    KARTTEST.ClearChat()
    -- AskAward sends nothing under the lock; the writer's own give still applies.
    local locked = stateOf(merrit)
    local lockedOk
    RaidSim.As(merrit, function()
        lockedOk = merrit.KART.LC.Broadcast({
            kind = "CL_GIVEN", logNo = locked.logNo + 1, generation = locked.generation,
            sessionId = locked.sessionId, dropKey = k1, winnerGUID = SINJA, holderGUID = BRAMOR,
        })
    end)
    T.eq(lockedOk, true, "say: the writer gives under the lock")
    T.eq(#chatLines(), 0, "say: nothing is posted under the lock")
    C_ChatInfo.InChatMessagingLockdown = savedLockdown
    RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, false) end)
    KARTTEST.AdvanceTime(2)
    T.eq(#chatLines(), 0, "say: a locked give stays dropped after the lock")
    -- 255 bytes: the reason goes first, the link is never cut. Drop 3's link
    -- leaves room for part of the reason; drop 4's leaves none.
    local function giveLong(dropKey, why)
        KARTTEST.ClearChat()
        T.eq(ask(merrit, dropKey, SINJA, nil, why), true, "say: the long link is given")
        return chatLines()[1]
    end
    local cut = giveLong(keys[3], "disenchant")
    T.truthy(cut, "say: the long line still goes out")
    if cut then
        T.eq(#cut.msg, 255, "say: the cut line fills 255 bytes")
        T.eq(cut.refused, false, "say: the client takes the line")
        T.eq(cut.msg:sub(1, 7 + #LONG), "[KART] " .. LONG, "say: the link is whole")
        T.truthy(cut.msg:find(" -> Sinja (Dis", 1, true), "say: the reason is cut, not the name")
    end
    local tight = giveLong(keys[4], "disenchant")
    T.truthy(tight, "say: the tight line still goes out")
    if tight then
        T.eq(#tight.msg <= 255, true, "say: the tight line fits")
        T.eq(tight.msg:sub(1, 7 + #TIGHT), "[KART] " .. TIGHT, "say: the tight link is whole")
        T.eq(tight.msg:find("(", 7 + #TIGHT, true), nil, "say: no room drops the reason")
    end
    -- A cut never splits a UTF-8 character. 7 + 228 + 9 + 3 leaves 8 bytes for
    -- the reason: "Übergr" is 7, and the 8th would be half of the ö.
    local WIDE = sized(ITEMS[1], 228)
    local utf = open("rules-utf8", 7750, "1:" .. MERRIT .. ":Übergröße,Greed:" .. ALRIC .. ":1",
        nil, { WIDE })
    refill()
    RaidSim.As(sinja, function()
        sinja.KART.LC.SendFree({ kind = "CL_ANSWER", dropKey = utf[1], index = 2, senderNo = 1 })
    end)
    KARTTEST.ClearChat()
    T.eq(ask(merrit, utf[1], SINJA), true, "say: the umlaut reason is given")
    T.eq(chatLines()[1] and chatLines()[1].msg, "[KART] " .. WIDE .. " -> Sinja (Übergr)",
        "say: the cut stops before a split character")
    -- A pipe in a button text is not a chat escape.
    local piped = open("rules-pipe", 7755, "1:" .. MERRIT .. ":Bi|cS,Greed:" .. ALRIC .. ":1")
    refill()
    RaidSim.As(sinja, function()
        sinja.KART.LC.SendFree({ kind = "CL_ANSWER", dropKey = piped[1], index = 2, senderNo = 1 })
    end)
    KARTTEST.ClearChat()
    T.eq(ask(merrit, piped[1], SINJA), true, "say: the piped reason is given")
    T.eq(chatLines()[1] and chatLines()[1].msg,
        "[KART] " .. link(ITEMS[1], "Drop 1") .. " -> Sinja (BicS)", "say: the pipe is dropped")
    -- A name cut to nothing leaves the arrow off: 7 + 244 + 4 leaves 0 for Ö.
    local NAMED = sized(ITEMS[2], 243)
    piped = open("rules-name", 7757, BASE .. ":1", nil, { nil, NAMED, sized(ITEMS[3], 260) })
    local realName = merrit.KART.LC.PersonName
    merrit.KART.LC.PersonName = function() return "Ömer" end
    KARTTEST.ClearChat()
    T.eq(ask(merrit, piped[2], SINJA), true, "say: a give with a wide name")
    T.eq(chatLines()[1] and chatLines()[1].msg, "[KART] " .. NAMED, "say: an empty cut name drops the arrow")
    merrit.KART.LC.PersonName = realName
    -- A link longer than the chat line leaves no line, and the give still lands.
    KARTTEST.ClearChat()
    T.eq(ask(merrit, piped[3], SINJA), true, "say: a give with a link over 255 bytes")
    T.eq(#chatLines(), 0, "say: a link that does not fit leaves no line")
    -- A secret name leaves no line.
    local secret = "Sinja-secret"
    KARTTEST.secretValues[secret] = true
    merrit.KART.LC.PersonName = function() return secret end
    KARTTEST.ClearChat()
    T.eq(ask(merrit, piped[1], SINJA), true, "say: a give with a secret name")
    T.eq(#chatLines(), 0, "say: an unreadable name leaves no line")
    KARTTEST.secretValues[secret] = nil
    merrit.KART.LC.PersonName = realName
    -- A throw in the announce never keeps the event off the wire.
    local chatLib = merrit.KAUtil
    local realSend = chatLib.SendChat
    local threw = false
    chatLib.SendChat = function()
        threw = true
        error("announce boom")
    end
    local givenBefore = #RaidSim.Sent(sim, "CL_GIVEN")
    T.eq(ask(merrit, piped[4], SINJA), true, "say: a give whose announce throws")
    T.eq(threw, true, "say: the announce did throw")
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), givenBefore + 1, "say: the give still goes out")
    T.eq(alric.KART.LCSession.Award(stateOf(alric), piped[4]).winnerGUID, SINJA,
        "say: the raid still has the give")
    chatLib.SendChat = realSend
    keys = open("rules-say-2", 7760, BASE .. ":1")
    k2 = keys[2]
    -- A party posts to PARTY. Alone there is no chat.
    T.eq(ask(merrit, keys[3], SINJA), true, "say: a give before the party")
    local savedRaid, savedGroup = merrit.env.IsInRaid, merrit.env.IsInGroup
    merrit.env.IsInRaid = function() return false end
    KARTTEST.ClearChat()
    T.eq(ask(merrit, keys[3], CORVIN, "correct"), true, "say: a correction in a party")
    T.eq(chatLines()[1] and chatLines()[1].channel, "PARTY", "say: a party gets PARTY")
    merrit.env.IsInGroup = function() return false end
    KARTTEST.ClearChat()
    T.eq(ask(merrit, keys[3], nil, "takeback"), true, "say: a take-back alone")
    T.eq(#chatLines(), 0, "say: alone there is no chat line")
    merrit.env.IsInRaid, merrit.env.IsInGroup = savedRaid, savedGroup
    -- The test session posts nothing.
    KARTTEST.ClearChat()
    stateOf(merrit).test = true
    T.eq(ask(merrit, k2, SINJA), true, "say: a test give")
    stateOf(merrit).test = nil
    T.eq(#chatLines(), 0, "say: a test session is not announced")

    -- ===== The loot card ----------------------------------------------------------------
    local function build(client)
        RaidSim.As(client, function()
            client.KART.LootPanel = CreateFrame("Frame", nil, UIParent)
            client.KART.RC.BuildSettingsCard()
        end)
    end
    local function press(client, widget)
        refill()
        RaidSim.As(client, function() widget:GetScript("OnClick")(widget) end)
    end
    local function toggle(client, cb)
        cb:SetChecked(not cb:GetChecked())
        press(client, cb)
    end
    local function topOff(widget)
        local _, _, _, _, y = widget:GetPoint(1)
        return y
    end
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT, own = true }), true,
            "card: start with no rule")
    end)
    build(bramor)
    build(sinja)
    local card = bramor.KART.RC
    local boxes = card.RuleBoxes
    local BL = bramor.KART.L
    T.eq(card.RulesLabel:GetText(), BL.LC_SET_RULES, "card: the rules have a section label")
    T.eq(boxes.announce.text:GetText(), BL.LC_SET_ANNOUNCE, "card: announce label")
    T.eq(boxes.allView.tooltipText, BL.LC_DESC_ALLVIEW, "card: allView tooltip")
    T.eq(boxes.multiVote.tooltipText, BL.LC_DESC_MULTIVOTE, "card: multiVote tooltip")
    T.eq(boxes.allVote:GetChecked(), false, "card: a sheet without rules shows them off")
    T.eq(topOff(boxes.announce) < topOff(card.RulesLabel), true, "card: announce under the label")
    T.eq(topOff(boxes.multiVote) < topOff(boxes.allVote), true, "card: the four in order")
    T.eq(topOff(card.SendCard) < topOff(card.RulesCard), true, "card: send stays under the rules")
    toggle(bramor, boxes.allVote)
    T.eq(boxes.allView:GetChecked(), true, "card: ticking vote-for-all ticks the window for all")
    toggle(bramor, boxes.allView)
    T.eq(boxes.allVote:GetChecked(), false, "card: clearing the window clears vote-for-all")
    toggle(bramor, boxes.allVote)
    toggle(bramor, boxes.multiVote)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, nil, "card: a tick alone sends nothing")
    press(bramor, card.BtnResend)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 14, "card: send carries the ticked rules")
    local sCard = sinja.KART.RC
    T.eq(sCard.RuleBoxes.allVote:GetChecked(), true, "card: a raider's card shows the raid's rules")
    T.eq(sCard.RuleBoxes.announce:GetChecked(), false, "card: an unticked rule shows off")
    T.eq(sCard.RuleBoxes.multiVote:IsEnabled(), false, "card: a foreign sheet locks the rules")
    T.eq(boxes.multiVote:IsEnabled(), true, "card: the lead's rules stay usable")
    -- The path switch sends at once and takes the rules along.
    toggle(bramor, boxes.multiVote)
    toggle(bramor, card.CbPath)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 6, "card: the path click sends the rules too")
    toggle(bramor, card.CbPath)
    -- A reload paints the saved rules, and the next send keeps them.
    RaidSim.As(bramor, function()
        bramor.KART.LC.AdoptSaved()
        card.RefreshSheetControls()
    end)
    T.eq(boxes.allVote:GetChecked(), true, "card: the saved rules paint after a reload")
    press(bramor, card.BtnResend)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 6, "card: a resend after reload keeps the rules")
    -- "Note required" stands beside its answer and travels with the rules. The
    -- raider's window asks for a note on exactly that answer.
    toggle(bramor, card.NoteBoxes[2])
    toggle(bramor, card.NoteBoxes[6])
    press(bramor, card.BtnResend)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 6 + 32,
        "card: the second switch travels, the one beside an empty box does not")
    T.eq(sCard.NoteBoxes[2]:GetChecked(), true, "card: a raider's card shows it")
    T.eq(sCard.NoteBoxes[1]:GetChecked(), false, "card: on that answer only")
    T.eq(sCard.NoteBoxes[2]:IsEnabled(), false, "card: and cannot change it")
    T.eq(card.NoteBoxes[6]:GetChecked(), false, "card: the echo clears the switch without an answer")
    local asks = sinja.KART.LC.RulesFromHash(sinja.KART.LC.SheetHash())
    T.eq(asks.note2, true, "card: the session hash carries it")
    T.eq(sinja.KART.LCVote.Labels()[2], card.ButtonBoxes[2]:GetText(), "card: switch 2 is the second answer")
    toggle(bramor, card.NoteBoxes[2])
    press(bramor, card.BtnResend)
    T.eq(sinja.env.KART_Settings.lcSheet.rules, 6, "card: switched off again")
    -- A bigger font moves the rows and the send button; the old size puts them back.
    local function restyle(size)
        RaidSim.As(bramor, function()
            bramor.KART.UI:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = size })
            for _, row in ipairs(bramor.KART._modules or {}) do
                if row.name == "rc" and row.hooks and row.hooks.OnStyleUpdate then row.hooks.OnStyleUpdate() end
            end
        end)
    end
    restyle(13)
    local small, smallRule = topOff(card.SendCard), topOff(boxes.multiVote)
    restyle(20)
    T.eq(topOff(card.SendCard) < small, true, "card: a larger font moves send down")
    T.eq(topOff(boxes.multiVote) < smallRule, true, "card: a larger font moves the rules down")
    restyle(13)
    T.eq(topOff(card.SendCard), small, "card: the old font puts send back")
    T.eq(topOff(boxes.multiVote), smallRule, "card: the old font puts the rules back")

    -- ===== RC path: nothing from the rules runs ----------------------------------------
    flag(false)
    KARTTEST.ClearChat()
    local offOk, offWhy
    RaidSim.As(merrit, function()
        offOk, offWhy = merrit.KART.LC.Broadcast({
            kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = "rules-rc",
            encounter = ENC, killedAt = 7800, drops = { { itemID = ITEMS[1], copy = 1 } },
            raid = RAID, writer = MERRIT, sheetHash = BASE .. ":15",
        })
    end)
    T.eq(offOk, false, "rc: the council path is off")
    T.eq(offWhy, "off", "rc: Broadcast says off")
    KARTTEST.AdvanceTime(0.3)
    T.eq(#chatLines(), 0, "rc: no chat")
    T.eq(sinja.KART.LCPanel.IsShown(), false, "rc: no panel")

    -- Leaving the raid drops a received sheet and its rules.
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = false, distributor = MERRIT, rules = 6 }), true,
            "leave: a sheet with rules on the RC path")
    end)
    T.eq(sinja.KART.LC.SheetRules().allVote, true, "leave: the raider has the rules")
    local sinjaRaid = sinja.env.IsInRaid
    RaidSim.As(sinja, function()
        sinja.KART.LC.ConsiderAutoSend()
        sinja.env.IsInRaid = function() return false end
        sinja.KART.LC.ConsiderAutoSend()
    end)
    sinja.env.IsInRaid = sinjaRaid
    T.is_nil(sinja.env.KART_Settings.lcSheet, "leave: the received sheet is gone")
    T.eq(sinja.KART.LC.SheetRules().allVote, false, "leave: the rules go with it")

    -- A button text is cut at 24 bytes, never inside an umlaut. The ü would be
    -- bytes 24 and 25. The raid reads the text from the sheet.
    refill()
    RaidSim.As(bramor, function()
        T.eq(LC.PublishSheet({ council = true, distributor = MERRIT,
            buttons = { string.rep("a", 23) .. "über", string.rep("b", 22) .. "über" } }), true,
            "label: a sheet with long umlaut texts")
    end)
    local labels = alric.KART.LC.ButtonsFromHash(alric.KART.LC.SheetHash())
    T.eq(labels[1], string.rep("a", 23), "label: the split ü is left out")
    T.eq(labels[2], string.rep("b", 22) .. "ü", "label: a ü that fits stays")

    local spent = os.clock() - started
    print(string.format("test_lc_sheet_rules: %.2f s", spent))
    T.eq(spent < 5, true, "the rules test stays under five seconds")
end, debug.traceback)
restore()
if not ok then
    T.eq(err, nil, "test_lc_sheet_rules raised")
end
