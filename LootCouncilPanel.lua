-- Council window. Its own frame, not a MainFrame tab. It reads answers,
-- ballots, loadouts and lots. A drop click picks the item. Each raider of
-- that drop is one row of left-aligned columns: name, answer, votes, lot,
-- worn links, a shortened note, and the holder clock. Rows sort by the
-- answer, then by name. A row click picks that person. Award, vote and
-- correct use that pair. Changing the drop clears the person. The pen is
-- the same list, inside the scroll, not one button per raider on the frame.
-- An award click asks state.writer. End session and the pen click are the
-- writer's. Correct and take-back are the writer's even off the session
-- list, and a council member's by the same ask. A ballot stays on that list.
-- Neither button starts a takeover timer, and neither one changes who holds
-- the items.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCPanel = KART.LCPanel or {}
local Panel = KART.LCPanel
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, body, awarded, awardBtn, endBtn
local ballotBtn, correctBtn, takeBtn
local scroll, scrollChild
local handPool = {}
local handByGuid = {}
local rowPool = {}
local rowByGuid = {}
local dropPool = {}
local dropByKey = {}
local pick

local VIEW_ROWS = 8

-- The row follows the font that UpdateStyles applied, plus padding so the
-- next row does not sit on the glyphs. A column is the measure once one
-- exists; the body label is the same size before that. Four pixels is the
-- minimum padding. A missing measure stays the old 18.
local ROW_PAD = 4
local function RowHeight()
    local sample = body
    local first = rowPool[1]
    local col = first and first.cols and first.cols.name
    if col then sample = col end
    local h = sample and sample.GetStringHeight and sample:GetStringHeight()
    if type(h) ~= "number" or h < 1 then return 18 end
    return h + ROW_PAD
end

local function Text(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

local function On()
    return KART.LC and KART.LC.ViewOn and KART.LC.ViewOn() or false
end

local function State()
    if LC and LC.State then return LC.State() end
    return nil
end

local function AmWriter(state)
    local me = UnitGUID("player")
    return state and me and state.writer == me and not state.closed
end

function Panel.View()
    local state = State()
    local lots
    if LCSession and LCSession.Lots then lots = LCSession.Lots(state) end
    return {
        answers = state and state.answers or {},
        ballots = state and state.ballots or {},
        loadouts = state and state.loadouts or {},
        lots = lots,
    }
end

function Panel.Select(dropKey, winnerGUID)
    if type(dropKey) ~= "string" then
        pick = nil
        return
    end
    if type(winnerGUID) == "string" then
        pick = { dropKey = dropKey, winnerGUID = winnerGUID }
        return
    end
    local kept
    if pick and pick.dropKey == dropKey then kept = pick.winnerGUID end
    pick = { dropKey = dropKey, winnerGUID = kept }
end

function Panel.Selected()
    if not pick then return nil end
    return pick.dropKey
end

function Panel.SelectedWinner()
    if not pick then return nil end
    return pick.winnerGUID
end

local function AskSelected()
    if not On() or not pick or not LC or not LC.AskAward then return end
    if LC.OnClick then LC.OnClick() end
    LC.AskAward(pick.dropKey, pick.winnerGUID)
    Panel.Refresh()
end

function Panel.EndSession()
    if not On() or not LC or not LC.Broadcast then return false end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    if not AmWriter(state) then return false end
    return LC.Broadcast({
        kind = "CL_ENDED",
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
    })
end

function Panel.Hand(guid)
    if not On() or not LC or not LC.Broadcast then return false end
    if type(guid) ~= "string" or guid == "" then return false end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    local me = UnitGUID("player")
    if not AmWriter(state) or guid == me then return false end
    if not state.raid or not state.raid[guid] then return false end
    return LC.Broadcast({
        kind = "CL_WRITER",
        logNo = (state.logNo or 0) + 1,
        generation = (state.generation or 0) + 1,
        sessionId = state.sessionId,
        writer = guid,
    })
end

local function Person(guid)
    local name = LC and LC.PersonName and LC.PersonName(guid) or ""
    if name == "" then name = type(guid) == "string" and guid or "" end
    return (name:gsub("|", "||"))
end

local function ItemOf(state, dropKey)
    local drop = state and state.drops and state.drops[dropKey]
    if LC and LC.ItemText then return LC.ItemText(drop) end
    return ""
end

local function InCouncil(state)
    local me = UnitGUID("player")
    if not (LC and LC.InSessionCouncil and me) then return false end
    return LC.InSessionCouncil(me, state) == true
end

local function KeyOf(ev, drop)
    if type(drop) ~= "table" then return nil end
    local key
    if LCSession and LCSession.DropKey
        and type(drop.itemID) == "number" and type(drop.copy) == "number" then
        key = LCSession.DropKey(drop.itemID, drop.copy, ev.encounter, ev.killedAt)
    end
    if type(key) ~= "string" then key = drop.dropKey end
    if type(key) ~= "string" or key == "" then return nil end
    return key
end

local function DropKeys(state)
    local order, seen = {}, {}
    local log = state and state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.kind == "CL_OPENED" and type(ev.drops) == "table" then
            for d = 1, #ev.drops do
                local key = KeyOf(ev, ev.drops[d])
                if key and not seen[key] then
                    seen[key] = true
                    order[#order + 1] = key
                end
            end
        end
    end
    return order
end

local function RaidList(state)
    local list = {}
    local raid = state and state.raid or {}
    for guid in pairs(raid) do
        list[#list + 1] = guid
    end
    table.sort(list)
    return list
end

local function AnswerWord(state, index)
    if index == 1 then return Text("LC_BTN_PASS") end
    if type(index) ~= "number" or index < 2 then return "" end
    local list
    local vote = KART.LCVote
    if vote and vote.Labels then
        list = vote.Labels()
    elseif LC and LC.ButtonsFromHash then
        list = LC.ButtonsFromHash(state and state.sheetHash)
    end
    local word = type(list) == "table" and list[index - 1] or nil
    if type(word) ~= "string" then return "" end
    return word
end

local function NoteText(row)
    local note = row and row.note
    if type(note) ~= "string" or note == "" then return "" end
    return (note:gsub("|", "||"))
end

local function VoteText(state, dropKey, guid)
    local by = state and state.ballots and state.ballots[dropKey]
    if type(by) ~= "table" then return "0" end
    local names = {}
    for voter, row in pairs(by) do
        if type(row) == "table" and row.candidate == guid then
            names[#names + 1] = Person(voter)
        end
    end
    table.sort(names)
    if #names == 0 then return "0" end
    return tostring(#names) .. " " .. table.concat(names, " ")
end

-- math.floor is Core/Lua/math.lua:134. A missing lot stays blank.
local function LotText(state, dropKey, guid)
    if not LCSession or not LCSession.Lots then return "" end
    local lots = LCSession.Lots(state)
    local by = type(lots) == "table" and lots[dropKey] or nil
    local n = type(by) == "table" and by[guid] or nil
    if type(n) ~= "number" then return "" end
    return tostring(math.floor(n))
end

local function GearText(state, dropKey, guid)
    local loot = KART.LCLoot
    if not loot or not loot.EquipSlots then return "" end
    local drop = state and state.drops and state.drops[dropKey]
    local slots = loot.EquipSlots(drop and drop.itemID)
    if type(slots) ~= "table" then return "" end
    local load = state.loadouts and state.loadouts[guid]
    local gear = type(load) == "table" and load.gear or nil
    if type(gear) ~= "table" then return "" end
    local bits = {}
    for i = 1, #slots do
        local link = gear[slots[i]]
        if type(link) == "string" and link ~= "" then bits[#bits + 1] = link end
    end
    return table.concat(bits, " ")
end

-- GetServerTime is SystemTimeDocumentation.lua:14. The clock is the same
-- h:mm / m:ss the trade window uses. No deadline says the person holds it.
local function HoldText(state, dropKey, guid)
    if not LCSession or not LCSession.Held then return "" end
    local held = LCSession.Held(state, dropKey)
    if type(held) ~= "table" or held.playerGUID ~= guid then return "" end
    if type(held.deadline) ~= "number" then return Text("LC_COL_HELD") end
    local now = GetServerTime()
    if type(now) ~= "number" then return Text("LC_COL_HELD") end
    local trade = KART.LCTrade
    local shown = trade and trade.FormatLeft and trade.FormatLeft(held.deadline - now)
    if type(shown) ~= "string" or shown == "" then return Text("LC_COL_HELD") end
    return shown
end

-- FontString:SetJustifyH is FontString.lua:182.
-- Widths sum to 394 on the 400-wide row. Gear holds two short links.
-- The note cap is the column width at 6px per character.
-- math.floor is Core/Lua/math.lua:134.
local COL_W = { name = 70, answer = 64, vote = 52, lot = 28, gear = 80, note = 60, hold = 40 }
local COL_ORDER = { "name", "answer", "vote", "lot", "gear", "note", "hold" }
local COL_X = {}
do
    local x = 4
    for i = 1, #COL_ORDER do
        local key = COL_ORDER[i]
        COL_X[key] = x
        x = x + COL_W[key]
    end
end

-- Ten characters fit the note column. The cut counts UTF-8 characters
-- before `|` is doubled. A cut that would end on one `|` drops it.
-- There is no utf8 library. string.byte is Core/Lua/string.lua:26.
-- string.sub is string.lua:169. string.gsub is string.lua:104.
local NOTE_CAP = math.floor(COL_W.note / 6)

local function Utf8Prefix(text, cap)
    local n, i, last = 0, 1, 0
    while i <= #text and n < cap do
        local b = text:byte(i)
        local w = 1
        if b >= 240 then w = 4
        elseif b >= 224 then w = 3
        elseif b >= 192 then w = 2
        end
        if i + w - 1 > #text then break end
        last = i + w - 1
        i = last + 1
        n = n + 1
    end
    return text:sub(1, last), i <= #text
end

local function CutNote(text)
    if type(text) ~= "string" or text == "" then return "" end
    local prefix, cut = Utf8Prefix(text, NOTE_CAP)
    if not cut then return (prefix:gsub("|", "||")) end
    if prefix:sub(-1) == "|" then prefix = prefix:sub(1, -2) end
    return (prefix:gsub("|", "||")) .. "..."
end

-- Pass and a missing answer share one bucket, after every real answer.
local function AnswerRank(state, dropKey, guid)
    local answers = state and state.answers and state.answers[dropKey]
    local row = answers and answers[guid]
    local index = type(row) == "table" and row.index or nil
    if type(index) ~= "number" or index < 2 then return 1000 end
    return index
end

local function CandidateOrder(state, dropKey)
    local list = {}
    local raid = state and state.raid or {}
    for guid in pairs(raid) do
        list[#list + 1] = guid
    end
    table.sort(list, function(a, b)
        local ra, rb = AnswerRank(state, dropKey, a), AnswerRank(state, dropKey, b)
        if ra ~= rb then return ra < rb end
        local na, nb = Person(a), Person(b)
        if na ~= nb then return na < nb end
        return a < b
    end)
    return list
end

local function PaintRow(btn, state, dropKey, guid)
    local answers = state and state.answers and state.answers[dropKey]
    local mine = answers and answers[guid]
    local raw = mine and mine.note
    if type(raw) ~= "string" then raw = "" end
    btn.fullNote = NoteText(mine)
    btn.label:SetText("")
    local cols = btn.cols
    cols.name:SetText(Person(guid))
    cols.answer:SetText(AnswerWord(state, mine and mine.index))
    cols.vote:SetText(VoteText(state, dropKey, guid))
    cols.lot:SetText(LotText(state, dropKey, guid))
    cols.gear:SetText(GearText(state, dropKey, guid))
    cols.note:SetText(CutNote(raw))
    cols.hold:SetText(HoldText(state, dropKey, guid))
end

local function PlaceIn(widget, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
    widget:SetHeight(RowHeight())
    return y + RowHeight()
end

local function HideRest(pool, shown)
    for i = shown + 1, #pool do
        pool[i]:Hide()
    end
end

local function BindColumns(btn)
    local cols = {}
    for i = 1, #COL_ORDER do
        local key = COL_ORDER[i]
        -- A bare FontString errors on GetStringHeight. SetPoint is
        -- ScriptRegionResizing.lua:63. SetWidth is ScriptRegionResizing.lua:77.
        -- FontString:SetWordWrap is FontString.lua:245.
        -- GameTooltip:SetText is GameTooltip.lua:190.
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        fs:SetWidth(COL_W[key])
        fs:SetPoint("TOPLEFT", btn, "TOPLEFT", COL_X[key], -2)
        if KART.UI and KART.UI.RegisterLabel then KART.UI:RegisterLabel(fs) end
        cols[key] = fs
    end
    btn.cols = cols
    btn.fullNote = ""
    -- The note FontString does not receive the mouse. A hook on the row
    -- runs after the chip's own enter, which only recolors.
    -- HookScript is ScriptRegion.lua:117.
    -- GameTooltip:SetOwner is GameTooltip.lua:171.
    btn:HookScript("OnEnter", function(self)
        if type(self.fullNote) ~= "string" or self.fullNote == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.fullNote)
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- CreateToggleChip's OnLeave calls Refresh. Without it, leaving a selected
-- row would keep the hover tint. The chip color is the selection.
local function KeepChip(self)
    self:PaintChip(self.chipOn)
end

local function TakeRow(i)
    local btn = rowPool[i]
    if btn then return btn end
    btn = KART.UI:CreateToggleChip(scrollChild, "")
    btn.label = btn.text
    btn.Refresh = KeepChip
    btn:SetSize(400, RowHeight())
    btn:SetScript("OnClick", function()
        Panel.Select(btn.dropKey, btn.guid)
        Panel.Refresh()
    end)
    BindColumns(btn)
    rowPool[i] = btn
    return btn
end

local function TakeHand(i)
    local btn = handPool[i]
    if btn then return btn end
    btn = KART.UI:CreateModernButton(scrollChild, "")
    btn.label = btn.text
    btn:SetSize(400, RowHeight())
    btn:SetScript("OnClick", function()
        Panel.Hand(btn.guid)
        Panel.Refresh()
    end)
    handPool[i] = btn
    return btn
end

local function TakeDrop(i)
    local btn = dropPool[i]
    if btn then return btn end
    btn = KART.UI:CreateToggleChip(frame, "")
    btn.label = btn.text
    btn.Refresh = KeepChip
    btn:SetSize(400, 18)
    btn:SetScript("OnClick", function()
        Panel.Select(btn.dropKey)
        Panel.Refresh()
    end)
    dropPool[i] = btn
    return btn
end

local function NextBallot(state, dropKey, me)
    local by = state.ballots and state.ballots[dropKey]
    local row = by and by[me]
    local n = row and row.senderNo or 0
    if type(n) ~= "number" or n < 0 then n = 0 end
    return n + 1
end

-- A vote names the selected person on the selected drop. The session list
-- is the gate. A character outside it sends nothing.
local function SendBallot()
    if not On() or not pick or not LC or not LC.SendFree then return false end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    local me = UnitGUID("player")
    if not state or state.closed or not me or not InCouncil(state) then return false end
    if type(pick.dropKey) ~= "string" or type(pick.winnerGUID) ~= "string" then return false end
    return LC.SendFree({
        kind = "CL_BALLOT",
        dropKey = pick.dropKey,
        candidate = pick.winnerGUID,
        playerGUID = me,
        senderGUID = me,
        senderNo = NextBallot(state, pick.dropKey, me),
    }) == true
end

-- Correct and take-back ask the writer. The writer writes the log. A council
-- member who does not hold the pen whispers CL_ASK. The ballot stays a vote.
local function AskedDrop()
    if not On() or not pick or not LC or not LC.AskAward then return nil end
    if LC.OnClick then LC.OnClick() end
    if type(pick.dropKey) ~= "string" then return nil end
    return pick.dropKey
end

local function TakeBack()
    local drop = AskedDrop()
    if not drop then return false end
    return LC.AskAward(drop, nil, "takeback") == true
end

local function Correct()
    local drop = AskedDrop()
    if not drop or type(pick.winnerGUID) ~= "string" then return false end
    return LC.AskAward(drop, pick.winnerGUID, "correct") == true
end

-- string.format is Core/Lua/string.lua:69. The name is read from this
-- client's own log. There is no reply.
local function AwardedLine(state)
    if not pick or type(pick.dropKey) ~= "string" then return "" end
    if not LCSession or not LCSession.Award then return "" end
    local award = LCSession.Award(state, pick.dropKey)
    if not award or type(award.winnerGUID) ~= "string" then return "" end
    return string.format(Text("LC_ALREADY"), Person(award.winnerGUID))
end

local function AnswerCount(state)
    local n = 0
    local answers = state and state.answers or {}
    for _, by in pairs(answers) do
        if type(by) == "table" then
            for _ in pairs(by) do n = n + 1 end
        end
    end
    return n
end

local function BodyLine(state)
    return Person(state and state.writer) .. " " .. tostring(AnswerCount(state))
end

-- CreateToggleChip paints the accent while on and the resting chip while off.
-- LockHighlight has no texture on these buttons, so it stays invisible.
local function Mark(btn, on)
    if btn and btn.PaintChip then btn:PaintChip(on and true or false) end
end

local function PaintDrops(state)
    dropByKey = {}
    local list = DropKeys(state)
    for i = 1, #list do
        local key = list[i]
        local btn = TakeDrop(i)
        btn.dropKey = key
        dropByKey[key] = btn
        btn.label:SetText(ItemOf(state, key))
        Mark(btn, pick and pick.dropKey == key)
        btn:Show()
    end
    for i = #list + 1, #dropPool do
        dropPool[i]:Hide()
    end
end

local function PaintCandidates(state, dropKey)
    rowByGuid = {}
    if type(dropKey) ~= "string" then
        HideRest(rowPool, 0)
        return 0
    end
    local raid = CandidateOrder(state, dropKey)
    for i = 1, #raid do
        local guid = raid[i]
        local btn = TakeRow(i)
        btn.guid = guid
        btn.dropKey = dropKey
        rowByGuid[guid] = btn
        PaintRow(btn, state, dropKey, guid)
        Mark(btn, pick and pick.dropKey == dropKey and pick.winnerGUID == guid)
        btn:Show()
        PlaceIn(btn, (i - 1) * RowHeight())
    end
    HideRest(rowPool, #raid)
    return #raid
end

local function PaintHands(state, writer, y0)
    handByGuid = {}
    local raid = RaidList(state)
    local me = UnitGUID("player")
    local shown = 0
    for i = 1, #raid do
        local guid = raid[i]
        if guid ~= me then
            shown = shown + 1
            local btn = TakeHand(shown)
            btn.guid = guid
            handByGuid[guid] = btn
            btn.label:SetText(Text("LC_BTN_HAND") .. " " .. Person(guid))
            if writer then
                btn:Show()
                PlaceIn(btn, y0 + (shown - 1) * RowHeight())
            else
                btn:Hide()
            end
        end
    end
    HideRest(handPool, shown)
    if writer then return shown end
    return 0
end

local function FitScroll(n)
    if not scroll or not scrollChild then return end
    scrollChild:SetWidth(400)
    scrollChild:SetHeight(math.max(n * RowHeight(), 1))
    local view = math.min(n, VIEW_ROWS) * RowHeight()
    scroll:SetHeight(view)
    if view > 0 then scroll:Show() else scroll:Hide() end
end

local function PaintPeople(state, writer)
    local rows = PaintCandidates(state, pick and pick.dropKey)
    local hands = PaintHands(state, writer, rows * RowHeight())
    FitScroll(rows + hands)
end

local function ShowCouncilActions(writer, council, open)
    if open and council then
        ballotBtn:Show()
    else
        ballotBtn:Hide()
    end
    local ask = open and (writer or council)
    if ask then
        awardBtn:Show()
        correctBtn:Show()
        takeBtn:Show()
        return
    end
    awardBtn:Hide()
    correctBtn:Hide()
    takeBtn:Hide()
end

function Panel.Refresh()
    if not frame then return end
    local state = State()
    local line = AwardedLine(state)
    if line ~= "" then
        awarded:SetText(line)
        awarded:Show()
    else
        awarded:SetText("")
        awarded:Hide()
    end
    body:SetText(BodyLine(state))
    local writer = AmWriter(state)
    local open = state and not state.closed
    if open and (writer or InCouncil(state)) then
        awardBtn:Enable()
    else
        awardBtn:Disable()
    end
    if writer then endBtn:Enable() else endBtn:Disable() end
    awardBtn.label:SetText(Text("LC_BTN_AWARD"))
    endBtn.label:SetText(Text("LC_BTN_END"))
    ballotBtn.label:SetText(Text("LC_BTN_BALLOT"))
    correctBtn.label:SetText(Text("LC_BTN_CORRECT"))
    takeBtn.label:SetText(Text("LC_BTN_TAKEBACK"))
    ShowCouncilActions(writer, InCouncil(state), open)
    PaintDrops(state)
    PaintPeople(state, writer)
    Panel.Layout(Panel.token or 0)
end

function Panel.BodyText()
    return body and body:GetText() or nil
end

function Panel.AwardButton()
    return awardBtn
end

function Panel.EndButton()
    return endBtn
end

function Panel.HandButton(guid)
    return handByGuid[guid]
end

function Panel.CandidateRow(guid)
    return rowByGuid[guid]
end

function Panel.ScrollFrame()
    return scroll
end

function Panel.ScrollChild()
    return scrollChild
end

function Panel.DropButton(dropKey)
    return dropByKey[dropKey]
end

function Panel.BallotButton()
    return ballotBtn
end

function Panel.CorrectButton()
    return correctBtn
end

function Panel.TakeButton()
    return takeBtn
end

function Panel.AwardedText()
    if not awarded or not awarded:IsShown() then return "" end
    return awarded:GetText() or ""
end

local function Place(widget, y, h)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -y)
    widget:SetHeight(h)
    return y + h + 4
end

local function LineHeight(widget, fallback)
    local h = widget and widget.GetStringHeight and widget:GetStringHeight()
    if type(h) ~= "number" or h < 1 then return fallback end
    return h
end

-- UpdateStyles calls Layout, not Refresh. Place the rows that are already
-- showing at the new height and refit the scroll. Do not paint them again.
local function RelayoutRows()
    local n, h = 0, RowHeight()
    for i = 1, #rowPool do
        local btn = rowPool[i]
        if btn:IsShown() then
            n = n + 1
            PlaceIn(btn, (n - 1) * h)
        end
    end
    for i = 1, #handPool do
        local btn = handPool[i]
        if btn:IsShown() then
            n = n + 1
            PlaceIn(btn, (n - 1) * h)
        end
    end
    FitScroll(n)
end

function Panel.Layout(token)
    Panel.token = token
    Panel.layouts = (Panel.layouts or 0) + 1
    if not frame then return end
    RelayoutRows()
    local y = 8
    local base = LineHeight(title, 12)
    y = Place(title, y, base)
    if awarded:IsShown() then y = Place(awarded, y, LineHeight(awarded, base)) end
    for i = 1, #dropPool do
        local dropBtn = dropPool[i]
        if dropBtn:IsShown() then y = Place(dropBtn, y, LineHeight(dropBtn.label, base)) end
    end
    y = Place(body, y, LineHeight(body, base))
    if scroll and scroll:IsShown() then y = Place(scroll, y, scroll:GetHeight()) end
    if awardBtn:IsShown() then y = Place(awardBtn, y, LineHeight(awardBtn.label, base)) end
    if ballotBtn:IsShown() then y = Place(ballotBtn, y, LineHeight(ballotBtn.label, base)) end
    if correctBtn:IsShown() then y = Place(correctBtn, y, LineHeight(correctBtn.label, base)) end
    if takeBtn:IsShown() then y = Place(takeBtn, y, LineHeight(takeBtn.label, base)) end
    y = Place(endBtn, y, LineHeight(endBtn.label, base))
    frame:SetHeight(y + 8)
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "KART_LCPanel", UIParent, "BackdropTemplate")
    frame:SetSize(420, 160)
    frame:SetPoint("CENTER", 40, 40)
    if KART.LCWindows and KART.LCWindows.Dress then KART.LCWindows.Dress(frame) end
    title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetText(Text("LC_PANEL_TITLE"))
    KART.UI:RegisterHeading(title, "LC_PANEL_TITLE")
    frame.title = title
    body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    KART.UI:RegisterLabel(body)
    frame.body = body
    scroll = CreateFrame("ScrollFrame", "KART_LCPanelScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetSize(400, RowHeight())
    scrollChild = CreateFrame("Frame", nil, scroll)
    scrollChild:SetSize(400, RowHeight())
    scroll:SetScrollChild(scrollChild)
    if KART.UI and KART.UI.StripScrollbarTextures then
        KART.UI:StripScrollbarTextures(scroll)
    end
    scroll:Hide()
    awarded = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    KART.UI:RegisterLabel(awarded)
    awarded:Hide()
    awardBtn = KART.UI:CreateModernButton(frame, Text("LC_BTN_AWARD"))
    awardBtn.label = awardBtn.text
    awardBtn:SetSize(120, 18)
    awardBtn:SetScript("OnClick", AskSelected)
    endBtn = KART.UI:CreateModernButton(frame, Text("LC_BTN_END"))
    endBtn.label = endBtn.text
    endBtn:SetSize(160, 18)
    endBtn:SetScript("OnClick", function()
        Panel.EndSession()
        Panel.Refresh()
    end)
    ballotBtn = KART.UI:CreateModernButton(frame, Text("LC_BTN_BALLOT"))
    ballotBtn.label = ballotBtn.text
    ballotBtn:SetSize(120, 18)
    ballotBtn:SetScript("OnClick", function()
        SendBallot()
        Panel.Refresh()
    end)
    correctBtn = KART.UI:CreateModernButton(frame, Text("LC_BTN_CORRECT"))
    correctBtn.label = correctBtn.text
    correctBtn:SetSize(120, 18)
    correctBtn:SetScript("OnClick", function()
        Correct()
        Panel.Refresh()
    end)
    takeBtn = KART.UI:CreateModernButton(frame, Text("LC_BTN_TAKEBACK"))
    takeBtn.label = takeBtn.text
    takeBtn:SetSize(140, 18)
    takeBtn:SetScript("OnClick", function()
        TakeBack()
        Panel.Refresh()
    end)
    frame:Hide()
end

function Panel.IsShown()
    return frame and frame:IsShown() or false
end

function Panel.Hide()
    if frame then frame:Hide() end
end

function Panel.Show()
    Build()
    Panel.Refresh()
    frame:Show()
    if KART.LCWindows and KART.LCWindows.Layout then
        KART.LCWindows.Layout()
    else
        Panel.Layout(0)
    end
end

-- One pass for the vote, the panel and the trade window, after the font swap.
KART.LCWindows = KART.LCWindows or {}

function KART.LCWindows.OnOpen()
    if not (KART.LC and KART.LC.ViewOn and KART.LC.ViewOn()) then return end
    if KART.LCVote and KART.LCVote.Show then KART.LCVote.Show() end
    local lc = KART.LC
    local state = lc and lc.State and lc.State()
    local me = UnitGUID("player")
    local writer = type(state) == "table" and state.writer == me
    local council = lc and lc.InSessionCouncil and lc.InSessionCouncil(me, state)
    if writer or council then
        if KART.LCPanel and KART.LCPanel.Show then KART.LCPanel.Show() end
    end
end

function KART.LCWindows.OnEnd()
    if KART.LCVote and KART.LCVote.Hide then KART.LCVote.Hide() end
end

function KART.LCWindows.RefreshShown()
    local function kick(mod)
        if mod and mod.IsShown and mod.IsShown() and mod.Refresh then mod.Refresh() end
    end
    kick(KART.LCVote)
    kick(KART.LCPanel)
    kick(KART.LCTrade)
end

-- The slash opens all three while the council is on. While it is off, one hint
-- and no window. print is Core/Lua/basic.lua:189. Session open does not use
-- this: the trade window stays put, and the panel opens for the council and
-- for the distributor even when that character is not on the list.
function KART.LCWindows.Open()
    if not (KART.LC and KART.LC.ViewOn and KART.LC.ViewOn()) then
        print(KART.L.LC_COUNCIL_OFF)
        return
    end
    if KART.LCVote and KART.LCVote.Show then KART.LCVote.Show() end
    if KART.LCPanel and KART.LCPanel.Show then KART.LCPanel.Show() end
    if KART.LCTrade and KART.LCTrade.Show then KART.LCTrade.Show() end
end

function KART.LCWindows.Layout()
    local token = (KART.LCWindows.passes or 0) + 1
    KART.LCWindows.passes = token
    if KART.LCVote and KART.LCVote.Layout then KART.LCVote.Layout(token) end
    if KART.LCPanel and KART.LCPanel.Layout then KART.LCPanel.Layout(token) end
    if KART.LCTrade and KART.LCTrade.Layout then KART.LCTrade.Layout(token) end
end

if KART.RegisterModule then
    KART.RegisterModule("council", { OnStyleUpdate = KART.LCWindows.Layout })
end

-- The sim does not load Core.lua, so the slash table has no handler yet.
-- In the game Core owns it and the branch below is not installed.
if SlashCmdList and not SlashCmdList.KART then
    local KAUtil = LibStub("KAUtil-1.0")
    SlashCmdList.KART = function(msg)
        local text = msg or ""
        if KAUtil and KAUtil.TrimString then text = KAUtil.TrimString(text) end
        local lower = text:lower()
        if lower == "probe" then
            if KART.LCProbe and KART.LCProbe.Run then KART.LCProbe.Run() end
            return
        end
        if lower == "council" then
            KART.LCWindows.Open()
            return
        end
        if lower:sub(1, 8) == "council " then
            local rest = lower:sub(9)
            if rest == "resetpos" then
                if KART.LCWindows and KART.LCWindows.ResetPos then KART.LCWindows.ResetPos() end
                return
            end
            if KART.LCTest and KART.LCTest.Command then KART.LCTest.Command(rest) end
        end
    end
end
