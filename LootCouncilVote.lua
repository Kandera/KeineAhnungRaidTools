-- Vote window. It reads LCSession.state and sends CL_ANSWER. It does not
-- keep its own vote table. Two copies of one item are one card and two events.
-- The pass index stays 1 until the sheet carries a button list (LC4). The
-- transmog index stays empty until that list exists. No response countdown.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCVote = KART.LCVote or {}
local Vote = KART.LCVote
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, noteBox, noteLabel, autoBox, autoLabel
local cardPool = {}

local function Text(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

local function Plain(value)
    if type(value) ~= "string" then return "" end
    return (value:gsub("|", "||"))
end

-- LC4: index 1 is the pass until the published sheet names its buttons.
function Vote.PassIndex()
    return 1
end

-- The sheet is still { council, distributor }. There is no transmog button
-- to read, so this stays empty rather than picking a number.
function Vote.TransmogIndex()
    return nil
end

local function State()
    if LC and LC.State then return LC.State() end
    return nil
end

local function DropList(state)
    local order, seen = {}, {}
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if not ev.skipped and ev.kind == "CL_OPENED" and type(ev.drops) == "table" then
            for d = 1, #ev.drops do
                local drop = ev.drops[d]
                local key
                if type(drop) == "table" then
                    if LCSession and LCSession.DropKey
                        and type(drop.itemID) == "number" and type(drop.copy) == "number" then
                        key = LCSession.DropKey(drop.itemID, drop.copy, ev.encounter, ev.killedAt)
                    end
                    if type(key) ~= "string" then key = drop.dropKey end
                end
                if type(key) == "string" and key ~= "" and not seen[key] then
                    seen[key] = true
                    order[#order + 1] = key
                end
            end
        end
    end
    return order
end

function Vote.Cards(state)
    local out, byItem = {}, {}
    if type(state) ~= "table" or type(state.drops) ~= "table" then return out end
    local order = DropList(state)
    for i = 1, #order do
        local key = order[i]
        local drop = state.drops[key]
        if type(drop) == "table" then
            local id = drop.itemID or key
            local card = byItem[id]
            if not card then
                card = { itemID = drop.itemID, keys = {} }
                byItem[id] = card
                out[#out + 1] = card
            end
            card.keys[#card.keys + 1] = key
        end
    end
    return out
end

local function NextNo(state, dropKey, me)
    local by = state.answers and state.answers[dropKey]
    local row = by and by[me]
    local n = row and row.senderNo or 0
    if type(n) ~= "number" or n < 0 then n = 0 end
    return n + 1
end

local function SendCard(card, index)
    if not (KART_Settings and KART_Settings.kartCouncilActive == true) then return end
    if not LC or not LC.SendFree or type(card) ~= "table" then return end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    local me = UnitGUID("player")
    if not state or state.closed or not me or type(index) ~= "number" then return end
    local note = noteBox and noteBox:GetText() or ""
    if note == "" then note = nil end
    local keys = card.keys or {}
    for i = 1, #keys do
        local dropKey = keys[i]
        if state.drops and state.drops[dropKey] then
            LC.SendFree({
                kind = "CL_ANSWER",
                dropKey = dropKey,
                playerGUID = me,
                senderGUID = me,
                senderNo = NextNo(state, dropKey, me),
                index = index,
                note = note,
            })
        end
    end
    Vote.Refresh()
end

local function TakeRow(i)
    local row = cardPool[i]
    if row then return row end
    row = CreateFrame("Button", nil, frame)
    row:SetSize(360, 18)
    row.text = row:CreateFontString()
    row.text:SetPoint("LEFT", 4, 0)
    row.btn = CreateFrame("Button", nil, row)
    row.btn:SetSize(72, 18)
    row.btn:SetPoint("RIGHT", -4, 0)
    row.btn.label = row.btn:CreateFontString()
    row.btn.label:SetPoint("CENTER")
    row.btn:SetScript("OnClick", function()
        SendCard(row.card, Vote.PassIndex())
    end)
    cardPool[i] = row
    return row
end

function Vote.Refresh()
    if not frame then return end
    local state = State()
    local shown = Vote.Cards(state)
    local me = UnitGUID("player")
    for i = 1, #shown do
        local row = TakeRow(i)
        local card = shown[i]
        row.card = card
        local bits = {}
        for k = 1, #card.keys do
            local key = card.keys[k]
            local answers = state and state.answers and state.answers[key]
            local mine = answers and me and answers[me]
            local mark = mine and mine.index or "-"
            local note = mine and mine.note or ""
            bits[k] = key .. "=" .. tostring(mark)
            if note ~= "" then bits[k] = bits[k] .. " " .. Plain(note) end
        end
        row.text:SetText(table.concat(bits, " "))
        row.btn.label:SetText(Text("LC_BTN_PASS"))
        row:Show()
    end
    for i = #shown + 1, #cardPool do
        cardPool[i]:Hide()
    end
    if autoBox then
        autoBox:SetChecked(not (KART_Settings and KART_Settings.lcAutoPass == false))
    end
end

function Vote.Shown()
    local state = State()
    local cards = Vote.Cards(state)
    local me = UnitGUID("player")
    for i = 1, #cards do
        local card = cards[i]
        local marks = {}
        for k = 1, #card.keys do
            local key = card.keys[k]
            local answers = state and state.answers and state.answers[key]
            local mine = answers and me and answers[me]
            marks[k] = mine and mine.index or nil
        end
        card.answers = marks
    end
    return cards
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

-- Measure every text height, then place the whole column, in this one call.
function Vote.Layout(token)
    Vote.token = token
    if not frame then return end
    local y = 8
    local base = LineHeight(title, 12)
    y = Place(title, y, base)
    y = Place(noteLabel, y, LineHeight(noteLabel, base))
    y = Place(noteBox, y, LineHeight(noteBox, base))
    y = Place(autoBox, y, LineHeight(autoLabel, base))
    for i = 1, #cardPool do
        local row = cardPool[i]
        if row:IsShown() then
            y = Place(row, y, LineHeight(row.text, base))
        end
    end
    frame:SetHeight(y + 8)
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "KART_LCVote", UIParent, "BackdropTemplate")
    frame:SetSize(400, 120)
    frame:SetPoint("CENTER", 0, 80)
    title = frame:CreateFontString()
    title:SetText(Text("LC_VOTE_TITLE"))
    noteLabel = frame:CreateFontString()
    noteLabel:SetText(Text("LC_LBL_NOTE"))
    noteBox = CreateFrame("EditBox", nil, frame)
    noteBox:SetSize(360, 18)
    noteBox:SetAutoFocus(false)
    autoBox = CreateFrame("CheckButton", nil, frame)
    autoBox:SetSize(18, 18)
    autoLabel = autoBox:CreateFontString()
    autoLabel:SetPoint("LEFT", autoBox, "RIGHT", 6, 0)
    autoLabel:SetText(Text("LC_LBL_AUTOPASS"))
    -- KAUI stores GetChecked from OnClick. SetChecked during a refresh does not
    -- fire this script, so the setting changes only on a click.
    autoBox:SetScript("OnClick", function(self)
        if not KART_Settings then return end
        KART_Settings.lcAutoPass = self:GetChecked() and true or false
    end)
    frame:Hide()
end

function Vote.Show()
    Build()
    Vote.Refresh()
    frame:Show()
    if KART.LCWindows and KART.LCWindows.Layout then
        KART.LCWindows.Layout()
    else
        Vote.Layout(0)
    end
end

function Vote.Note()
    return noteBox
end

function Vote.AutoBox()
    return autoBox
end

function Vote.CardButton(i)
    local row = cardPool[i]
    return row and row.btn or nil
end

function Vote.CardText(i)
    local row = cardPool[i]
    return row and row.text and row.text:GetText() or nil
end
