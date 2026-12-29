-- All candidates of an item in the loot history: who stores them, that the history and
-- its export stay as they are, that they go with their row, and the window.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR, MERRIT, CORVIN, ALRIC, SINJA = "Player-1096-0A1B2C3D", "Player-1096-0A1B2C3E",
    "Player-1096-0A1B2C3F", "Player-1096-0A1B2C40", "Player-1096-0A1B2C41"
local ITEM, ENC = 249301, 3204
local LINK = "|cff0070dd|Hitem:249301::::::::80:250::6:1:1:::::|h[Cloak]|h|r"
local HEAD, LEGS = 271528, 271527

local sim, bramor, _, alric = F.NewRaid({
    "LootCouncilSession.lua", "LootHistory.lua", "LootHistoryRC.lua", "LootCouncilComms.lua",
    "LootCouncilRelevance.lua", "LootCouncilWindows.lua", "LootCouncilTrade.lua", "LootCouncilLoot.lua",
    "LootCouncilVote.lua", "LootCouncilTier.lua", "LootCouncilWishlist.lua", "LootCouncilPanel.lua",
    "LootCouncilCandidates.lua", "LootCouncilTest.lua",
})
local merrit, corvin, sinja = sim.byName.Merrit, sim.byName.Corvin, sim.byName.Sinja
local prevItems, prevTip, prevClick = KARTTEST.items, _G.GameTooltip, _G.IsModifiedClick
local prevHandle, prevShift = _G.HandleModifiedItemClick, KARTTEST.modifiers.shift
KARTTEST.items = {}

local function drain()
    for _, client in ipairs(sim.clients) do
        if client.CTL then client.CTL.avail = client.CTL.BURST end
    end
    KARTTEST.AdvanceTime(0.5)
end

local function send(client, ev)
    local ok
    RaidSim.As(client, function() ok = client.KART.LC.Broadcast(ev) end)
    T.eq(ok, true, ev.kind .. " is sent")
    drain()
end

local function free(client, ev)
    RaidSim.As(client, function() T.eq(client.KART.LC.SendFree(ev), true, ev.kind .. " is sent") end)
    drain()
end

local function ask(dropKey, guid, action, why)
    RaidSim.As(bramor, function() T.eq(bramor.KART.LC.AskAward(dropKey, guid, action, why), true, "the lead's click is taken") end)
    drain()
end

local at = 5000
local function key(copy) return bramor.KART.LCSession.DropKey(ITEM, copy, ENC, at) end

-- Five raiders: two real answers, two passes, one who never answers.
local function open(id)
    at = at + 1
    send(bramor, {
        kind = "CL_OPENED", logNo = 1, generation = 1, sessionId = id, encounter = ENC, killedAt = at,
        drops = { { itemID = ITEM, copy = 1, link = LINK }, { itemID = ITEM, copy = 2, link = LINK } },
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA }, writer = BRAMOR,
        sheetHash = "1:" .. BRAMOR .. ":::" .. ALRIC,
    })
    free(corvin, { kind = "CL_ANSWER", dropKey = key(1), index = 3, senderNo = 1, note = "a|b\tc\nd" })
    free(sinja, { kind = "CL_ANSWER", dropKey = key(1), index = 2, senderNo = 1 })
    free(merrit, { kind = "CL_ANSWER", dropKey = key(1), index = 1, senderNo = 1 })
    free(alric, { kind = "CL_ANSWER", dropKey = key(1), index = 1, senderNo = 1 })
    free(alric, { kind = "CL_BALLOT", dropKey = key(1), candidate = CORVIN, playerGUID = ALRIC,
        senderGUID = ALRIC, senderNo = 1 })
end

local function read(client, id)
    local rows, passed
    RaidSim.As(client, function() rows, passed = client.KART.LCCandidates.Read(id) end)
    return rows, passed
end

local function names(client, id)
    local rows = read(client, id)
    if not rows then return nil end
    local out = {}
    for i, row in ipairs(rows) do out[i] = row.name end
    return table.concat(out, " ")
end

local function count(client)
    local n = 0
    for _ in pairs(client.env.KART_LCCandidates) do n = n + 1 end
    return n
end

-- Every key and value in a fixed order, the way a changed file would show.
local function serialize(value)
    if type(value) ~= "table" then return type(value) .. ":" .. tostring(value) end
    local keys, out = {}, {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. serialize(value[k]) end
    return "{" .. table.concat(out, ",") .. "}"
end

local function export(client)
    local json
    RaidSim.As(client, function()
        json = client.KART.LH.BuildRCLootCouncilJSON(client.KART.LH.UnexportedEntries())
    end)
    return json
end

local ok, err = xpcall(function()
    local function add(id, equipLoc, link, setID)
        KARTTEST.AddItem({ id = id, name = "Item " .. id, link = link, classID = 4, subclassID = 1,
            equipLoc = equipLoc, bind = 1, quality = 4, ilvl = 300, setID = setID })
    end
    -- A cloak: nobody passes by himself.
    add(ITEM, "INVTYPE_CLOAK", LINK)
    add(HEAD, "INVTYPE_HEAD", nil, 2057)
    add(LEGS, "INVTYPE_LEGS", nil, 2057)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = true
        client.env.WowUtilsAPI = {
            GetWishlist = function(guid)
                return guid == CORVIN and { { itemId = ITEM, difficultyId = 16, priority = "Major|Up", priorityId = 2 } }
            end,
            GetDroptimizers = function() return nil end,
        }
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
            client.KART.LC.SetSheet({ distributor = BRAMOR, council = true })
        end)
    end

    -- ===== Who stores what =====
    open("cand-1")
    for _, client in ipairs({ bramor, alric }) do
        client.KART.LC.State().loadouts[CORVIN] = { senderNo = 1,
            tier = { [1] = "item:" .. HEAD, [7] = "item:" .. LEGS } }
    end
    ask(key(1), CORVIN)
    for _, client in ipairs({ bramor, alric }) do
        local rows, passed = read(client, key(1))
        T.eq(names(client, key(1)), "Corvin Sinja", client.name .. " stores the answers, the winner first")
        T.eq(passed, 2, client.name .. " counts the passes")
        local won = rows and rows[1] or {}
        T.eq(won.class, "PALADIN", "with the class")
        T.eq(won.answer, client.KART.L.LC_BTN_UPGRADE, "the answer as this client shows it")
        T.eq(won.note, "a||b c d", "the note, without tabs or line breaks and with its pipe escaped")
        T.eq(won.tier, "2", "the tier pieces")
        T.eq(won.votes, "1", "the votes")
        T.eq(won.wish, "Major||Up", "and the wish")
        T.eq(rows[2].note .. rows[2].wish, "", "without a note or a wish the text is empty")
    end
    for _, client in ipairs({ merrit, corvin, sinja }) do
        T.eq(count(client), 0, client.name .. " is neither lead nor council and stores nothing")
        T.eq(#client.env.KART_LootHistory, 1, "but has the history row")
    end

    -- ===== The history and its export stay as they are =====
    -- Sinja speaks Bramor's language and has no candidates.
    T.eq(serialize(bramor.env.KART_LootHistory), serialize(sinja.env.KART_LootHistory),
        "the stored history is the same with and without candidates")
    local with = export(bramor)
    T.truthy(#with > 100, "there is something to export")
    T.eq(with, export(sinja), "and so is the export")
    local saved = bramor.env.KART_LCCandidates
    bramor.env.KART_LCCandidates = nil
    T.eq(export(bramor), with, "the export does not read the candidates")
    bramor.env.KART_LCCandidates = saved
    local toc = assert(io.open("KeineAhnungRaidTools.toc")):read("*a")
    T.truthy(toc:find("## SavedVariables:[^\n]*KART_LCCandidates"), "the table is saved")

    -- ===== They follow their row =====
    ask(key(1), SINJA, "correct")
    T.eq(names(bramor, key(1)), "Sinja Corvin", "a correction puts the new winner first")
    ask(key(1), MERRIT, "correct", "disenchant")
    T.eq(names(alric, key(1)), "Merrit Sinja Corvin", "a winner who passed is listed")
    T.eq(select(2, read(alric, key(1))), 1, "and not counted as a pass")
    ask(key(1), nil, "takeback")
    T.eq(count(bramor) + count(alric), 0, "a take-back removes them")
    ask(key(1), SINJA)
    ask(key(2), BRAMOR)
    T.eq(names(bramor, key(2)), "Bramor", "a winner without an answer is listed alone")
    T.eq(count(bramor), 2, "both awards have theirs")

    RaidSim.As(bramor, function() bramor.KART.LH.DeleteEntry(key(1)) end)
    T.eq(names(bramor, key(1)), nil, "a deleted row takes them along")
    T.eq(names(bramor, key(2)), "Bramor", "and leaves the other row's")
    ask(key(1), CORVIN, "correct")
    T.eq(count(bramor), 1, "a correction of a deleted row stores none")
    T.eq(names(alric, key(1)), "Corvin Sinja", "whoever kept the row has the correction")

    -- Alric leaves the council. What he had would keep naming the old winner.
    alric.KART.LC.State().sheetHash = "1:" .. BRAMOR .. ":::" .. MERRIT
    ask(key(1), SINJA, "correct")
    T.eq(names(alric, key(1)), nil, "a client that may no longer store them drops them")

    -- The cap drops the oldest row.
    local store = bramor.env.KART_LootHistory
    for i = 1, 4999 do store[#store + 1] = { id = "rc" .. i, epoch = 1, time = 2000000000 } end
    T.eq(count(bramor), 1, "a full history still has them")
    RaidSim.As(bramor, function() bramor.KART.LH.Put({ id = "one-more", epoch = 1, time = 2000000000 }) end)
    T.eq(count(bramor), 0, "the cap removes them with the oldest row")

    -- The leader's clear, on the leader and on a council member.
    bramor.env.KART_LootHistory = {}
    open("cand-2")
    free(merrit, { kind = "CL_ANSWER", dropKey = key(1), index = 2, senderNo = 2 })
    free(alric, { kind = "CL_BALLOT", dropKey = key(1), candidate = SINJA, playerGUID = ALRIC,
        senderGUID = ALRIC, senderNo = 2 })
    ask(key(1), CORVIN)
    T.eq(names(bramor, key(1)), "Corvin Sinja Merrit", "more votes come first among equal answers")
    T.eq(names(bramor, key(1)), names(alric, key(1)), "both have the new award")
    RaidSim.As(bramor, function() T.eq(bramor.KART.LH.Clear(), true, "the leader clears") end)
    drain()
    T.eq(count(bramor), 0, "a clear empties the leader's")
    T.eq(count(alric), 0, "and everyone else's")

    -- ===== Nothing here may stop an award =====
    open("cand-odd")
    free(merrit, { kind = "CL_ANSWER", dropKey = key(1), index = "2", senderNo = 2 })
    ask(key(1), CORVIN)
    T.eq(names(bramor, key(1)), "Corvin Sinja", "an answer that is no number is left out")
    local find, handler, traded = bramor.KART.LCWishlist.Find, _G.geterrorhandler, bramor.KART.LCTrade.OnAward
    local errors, awards = 0, 0
    bramor.KART.LCWishlist.Find = function() error("broken wish") end
    local relayout = bramor.KART.LH.RelayoutSoon
    bramor.KART.LH.RelayoutSoon = function() error("broken paint") end
    bramor.KART.LCTrade.OnAward = function(ev) awards = awards + 1 return traded(ev) end
    _G.geterrorhandler = function() return function() errors = errors + 1 end end
    pcall(ask, key(2), CORVIN)
    bramor.KART.LH.RelayoutSoon = relayout
    bramor.KART.LCWishlist.Find, bramor.KART.LCTrade.OnAward, _G.geterrorhandler = find, traded, handler
    T.eq(#sinja.env.KART_LootHistory, 2, "an error in here does not keep the award from the raid")
    T.eq(awards > 0, true, "nor from the lead's trade window")
    T.eq(errors, 2, "and both reach the error window")

    -- ===== The window =====
    open("cand-3")
    ask(key(1), CORVIN)
    local LH, Cand = bramor.KART.LH, bramor.KART.LCCandidates
    local tip
    _G.GameTooltip = CreateFrame("Frame")
    function GameTooltip:SetText(text) tip = { text } end
    function GameTooltip:SetHyperlink(link) tip = { link } end
    function GameTooltip:AddLine(text) tip[#tip + 1] = text end
    local linked = 0
    _G.IsModifiedClick = function(action) return action == "CHATLINK" and IsShiftKeyDown() end
    _G.HandleModifiedItemClick = function() linked = linked + 1 return true end

    local function up(widget, button)
        RaidSim.As(bramor, function() widget:GetScript("OnMouseUp")(widget, button or "LeftButton") end)
    end
    local function over(widget)
        tip = {}
        RaidSim.As(bramor, function() widget:GetScript("OnEnter")(widget) end)
        return tip[#tip]
    end
    local function shown() return Cand.Window() ~= nil and Cand.Window():IsShown() or false end

    RaidSim.As(bramor, function()
        LH.Put({ id = "k1c1e1t1", epoch = select(2, LH.EnsureStore()), time = 1, item = LINK, winner = "Old", reason = "x" })
        bramor.KART.UI:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = 13, contentSize = 13, accent = { 0, 0.6, 1 } })
        LH.Toggle()
    end)
    local row, plain = LH.historyWindow.rows[1], LH.historyWindow.rows[2]
    local hint = bramor.KART.L.LH_TIP_CANDIDATES
    T.eq(row.entryId, key(1), "the new award is on top")
    local function rgb(...) return table.concat({ ... }, " ", 1, 3) end
    T.eq(rgb(row.dateText:GetTextColor()), rgb(bramor.KART.UI:AccentColor()), "its date is marked")
    T.eq(rgb(plain.dateText:GetTextColor()), "1 1 1", "a row without candidates is not")
    T.eq(row:IsMouseEnabled(), true, "the row takes the click")
    T.eq(plain:IsMouseEnabled(), false, "a row without candidates does not")
    for name, widget in pairs({ row = row, item = row.itemHit, note = row.noteHit }) do
        T.eq(over(widget), hint, "the tooltip names the click: " .. name)
        up(widget, "RightButton")
        T.eq(shown(), false, "a right click does nothing: " .. name)
        up(widget)
        T.eq(shown(), true, "a click opens the candidates: " .. name)
        RaidSim.As(bramor, function() KARTTEST.Click(Cand.Window().close) end)
        T.eq(shown(), false, "the close button closes them: " .. name)
    end
    T.eq(over(plain.itemHit), LINK, "the item tooltip of another row stays as it was")
    up(plain.itemHit)
    T.eq(shown(), false, "and its click opens nothing")
    KARTTEST.modifiers.shift = true
    up(row.itemHit)
    T.eq(linked, 1, "shift still links the item")
    T.eq(shown(), false, "and opens nothing")
    KARTTEST.modifiers.shift = false

    up(row)
    local window, L = Cand.Window(), bramor.KART.L
    local first, second = Cand.Line(1).cells, Cand.Line(2).cells
    T.eq(window.item:GetText(), LINK, "the window names the item")
    T.truthy(first.name:GetText():find("ReadyCheck.*Corvin$"), "the winner is on top with a check mark")
    T.eq(first.name:GetTextColor(), (LibStub("KAUtil-1.0").ClassColor("PALADIN")), "in the class color")
    T.eq(second.name:GetText(), "Sinja", "the others follow without one")
    T.eq(first.votes:GetText(), "1", "with their votes")
    T.eq(first.tier:GetText(), "0/5", "their tier pieces")
    T.eq(second.note:GetText(), L.LC_DASH, "and a dash without a note")
    T.eq(window.passed:GetText(), string.format(L.LH_CANDIDATES_PASSED, 2), "the passes are one number")
    T.eq(over(Cand.Line(1)), "a||b c d", "the tooltip has the full note")
    T.eq(window.minBtn:IsShown(), false, "there is nothing to minimize")
    T.truthy(tIndexOf(UISpecialFrames, "KART_LCCandidatesFrame"), "escape closes it")

    ask(key(1), SINJA, "correct")
    KARTTEST.AdvanceTime(0.3)
    T.truthy(first.name:GetText():find("Sinja$"), "an open window follows a correction")
    ask(key(1), nil, "takeback")
    KARTTEST.AdvanceTime(0.3)
    T.eq(shown(), false, "and closes when its row is gone")

    -- More candidates than fit, long texts, both fonts: columns and lines stay apart.
    local raw = { "20" }
    for i = 1, 14 do
        raw[#raw + 1] = table.concat({ "Raider" .. i, "MAGE", ("Long answer "):rep(3), ("Long note "):rep(12),
            "4", "12", "Best in Slot and more" }, "\t")
    end
    bramor.env.KART_LCCandidates["k1c1e1t1"] = table.concat(raw, "\t")
    for _, size in ipairs({ 13, 20 }) do
        RaidSim.As(bramor, function()
            bramor.KART.UI:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = size, contentSize = size })
            Cand.Show("k1c1e1t1", LINK)
        end)
        local tag = "font " .. size
        T.eq(window:GetRight() - window:GetLeft() <= UIParent:GetWidth(), true, tag .. " fits the screen")
        for _, line in ipairs({ window.head, Cand.Line(1), Cand.Line(14) }) do
            local edge = line:GetLeft()
            for _, col in ipairs({ "name", "answer", "wish", "note", "tier", "votes" }) do
                local cell = line.cells[col]
                T.eq(cell:GetLeft() >= edge, true, tag .. " " .. col .. " starts after its neighbour")
                edge = cell:GetRight()
            end
            T.eq(edge <= window.scroll.track:GetLeft(), true, tag .. " the last column clears the track")
        end
        for col, cell in pairs(window.head.cells) do
            T.eq(cell:GetUnboundedStringWidth() <= cell:GetWidth(), true, tag .. " head " .. col .. " is not cut")
        end
        T.eq(Cand.Line(2):GetTop() <= Cand.Line(1):GetBottom() + 0.01, true, tag .. " lines do not overlap")
        T.eq(window.head:GetBottom() >= window.scroll:GetTop() - 0.01, true, tag .. " the head clears the list")
        T.eq(window.scroll:GetBottom() >= window.passed:GetTop(), true, tag .. " the list clears the last line")
        T.eq(window.passed:GetBottom() >= window:GetBottom(), true, tag .. " the last line is inside")
        T.eq(window.scroll.track:IsShown(), true, tag .. " fourteen candidates scroll")
        T.eq(window.scroll.track:GetRight() <= window:GetRight(), true, tag .. " the track is inside")
    end
    RaidSim.As(bramor, function() LH.Toggle() end)
    T.eq(shown(), false, "closing the history closes them too")

    -- ===== A test session =====
    bramor.env.KART_LCCandidates = {}
    local rowsBefore = serialize(bramor.env.KART_LootHistory)
    for _, client in ipairs(sim.clients) do client.KART.LC.Reset() end
    local inGroup = _G.IsInGroup
    bramor.env.IsInGroup = function() return false end
    RaidSim.As(bramor, function() bramor.KART.LCTest.Command("test history") end)
    row = LH.historyWindow.rows[1]
    T.eq(row.entryId, "kart-preview-1", "the preview is shown")
    up(row)
    T.eq(shown(), true, "its first row opens made-up candidates")
    T.truthy(Cand.Line(1).cells.name:GetText():find("KartRaider01$"), "with the preview's winner on top")
    T.eq(Cand.Line(1).cells.answer:GetText(), "BIS", "and the preview's answer")
    T.eq(LH.historyWindow.rows[2].hasCandidates, false, "the second row has none")
    -- A real award of the test session, through the panel's own path.
    RaidSim.As(bramor, function() bramor.KART.LCTest.Command("test trade") end)
    T.eq(count(bramor), 0, "a test session stores no candidates")
    T.eq(serialize(bramor.env.KART_LootHistory), rowsBefore, "and no row")
    RaidSim.As(bramor, function() bramor.KART.LCTest.Command("stop") end)
    T.eq(shown(), false, "stop closes the window")
    bramor.env.IsInGroup = inGroup
end, debug.traceback)

KARTTEST.items, _G.GameTooltip, _G.IsModifiedClick = prevItems, prevTip, prevClick
_G.HandleModifiedItemClick, KARTTEST.modifiers.shift = prevHandle, prevShift
if not ok then error(err, 0) end
