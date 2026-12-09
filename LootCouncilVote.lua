-- Vote window. It reads LCSession.state and sends CL_ANSWER. It does not
-- keep its own vote table. Two copies of one item are one card and two events.
-- An open session paints the buttons frozen in its sheet hash. Pass is always
-- answer 1. The transmog mark is one of the other buttons, or none.
-- No response countdown.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCVote = KART.LCVote or {}
local Vote = KART.LCVote
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, noteBox, noteLabel, autoBox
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

-- Same border the history export uses. Copied here rather than shared: the
-- three council windows are the only callers, and the table is not logic.
local WINDOW_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
}

KART.LCWindows = KART.LCWindows or {}

function KART.LCWindows.Dress(window)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:SetClampedToScreen(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    local ui = KART.UI
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(window, WINDOW_BACKDROP)
        window:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
        window:SetBackdropBorderColor(0, 0, 0, 1)
    end
    if ui and ui.CreateHeaderIconButton then
        window.close = ui:CreateHeaderIconButton(window, "×", function() window:Hide() end)
        window.close:SetPoint("TOPRIGHT", -4, -4)
    end
end

local function Button(parent, text, onClick)
    local btn = KART.UI:CreateModernButton(parent, text or "")
    btn.label = btn.text
    if onClick then btn:SetScript("OnClick", onClick) end
    return btn
end

function Vote.PassIndex()
    return LC.PassIndex()
end

local function State()
    if LC and LC.State then return LC.State() end
    return nil
end

-- The session's own hash wins, including after it has closed, and even when
-- that hash names no buttons. No session, or a closed one with no hash: the
-- live sheet, which is the built-in list when none was published.
local function SessionButtons()
    local state = State()
    if state and LC and LC.ButtonsFromHash
        and (not state.closed or type(state.sheetHash) == "string") then
        return LC.ButtonsFromHash(state.sheetHash)
    end
    if LC and LC.SheetButtons then return LC.SheetButtons() end
    return { "BIS", "Upgrade", "Offspec", "Other", "Transmog" }, 5
end

function Vote.TransmogIndex()
    local _, mark = SessionButtons()
    if type(mark) ~= "number" then return nil end
    return mark + 1
end

-- The hash stores the English words. A missing list is that default, so the
-- window may translate it. A list the distributor actually set is painted as
-- stored, pipes doubled, and is not run through the locale.
local BUILTIN_WORDS = { "BIS", "Upgrade", "Offspec", "Other", "Transmog" }
local BUILTIN_KEYS = {
    "LC_BTN_BIS", "LC_BTN_UPGRADE", "LC_BTN_OFFSPEC", "LC_BTN_OTHER", "LC_BTN_TRANSMOG",
}

local function BuiltIn(list, mark)
    if mark ~= 5 or type(list) ~= "table" or #list ~= #BUILTIN_WORDS then return false end
    for i = 1, #BUILTIN_WORDS do
        if list[i] ~= BUILTIN_WORDS[i] then return false end
    end
    return true
end

function Vote.Labels()
    local list, mark = SessionButtons()
    local out = {}
    if BuiltIn(list, mark) then
        for i = 1, #list do
            out[i] = Text(BUILTIN_KEYS[i])
        end
        return out
    end
    if type(list) ~= "table" then return out end
    for i = 1, #list do
        out[i] = Plain(list[i])
    end
    return out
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

-- senderNo on the row is whoever arrived last. The next number for this
-- character is the one stored under their own GUID.
local function NextNo(state, dropKey, me)
    local by = state.answers and state.answers[dropKey]
    local row = by and by[me]
    local n = 0
    if type(row) == "table" then
        local mine = row.senderNos and row.senderNos[me]
        if type(mine) == "number" then
            n = mine
        elseif row.senderGUID == me and type(row.senderNo) == "number" then
            n = row.senderNo
        end
    end
    if n < 0 then n = 0 end
    return n + 1
end

local function SendCard(card, index)
    if not (KART.LC and KART.LC.ViewOn and KART.LC.ViewOn()) then return end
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

local function TakeAnswer(row, i)
    row.answers = row.answers or {}
    local btn = row.answers[i]
    if btn then return btn end
    btn = Button(row, "", function()
        SendCard(row.card, btn.index)
    end)
    btn:SetSize(64, 18)
    row.answers[i] = btn
    return btn
end

local function PaintAnswers(row, labels)
    for i = 1, #labels do
        local btn = TakeAnswer(row, i)
        btn.index = i + 1
        btn.label:SetText(labels[i])
        btn:Show()
    end
    local answers = row.answers
    if answers then
        for i = #labels + 1, #answers do
            answers[i]:Hide()
        end
    end
end

local function TakeRow(i)
    local row = cardPool[i]
    if row then return row end
    row = CreateFrame("Button", nil, frame)
    row:SetSize(360, 18)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- The text hangs from the top. A wrapped button line starts 18 below
    -- and must not sit under a vertically centered line.
    -- SetPoint is ScriptRegionResizing.lua:63.
    row.text:SetPoint("TOPLEFT", 4, -2)
    if row.text.SetWordWrap then row.text:SetWordWrap(false) end
    -- The template centers the line. PlaceButtons starts at the left edge
    -- of this width, so a centered line sits under the buttons.
    -- FontString:SetJustifyH is FontString.lua:182.
    row.text:SetJustifyH("LEFT")
    KART.UI:RegisterLabel(row.text)
    row.btn = Button(row, Text("LC_BTN_PASS"), function()
        SendCard(row.card, Vote.PassIndex())
    end)
    row.btn:SetSize(72, 18)
    row.btn:SetPoint("RIGHT", -4, 0)
    cardPool[i] = row
    return row
end

-- The item link is never shortened. Only the note is, once, by character,
-- before `|` is doubled. A cut that would end on one `|` drops it.
-- There is no width loop and no utf8 library.
-- string.byte is Core/Lua/string.lua:26. string.sub is string.lua:169.
-- string.gsub is string.lua:104.
local CARD_NOTE = (LCSession and LCSession.NOTE_MAX) or 120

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

local function CutCardNote(text)
    if type(text) ~= "string" or text == "" then return "" end
    local prefix, cut = Utf8Prefix(text, CARD_NOTE)
    if not cut then return (prefix:gsub("|", "||")) end
    if prefix:sub(-1) == "|" then prefix = prefix:sub(1, -2) end
    return (prefix:gsub("|", "||")) .. "..."
end

local function MarkOf(mine, labels)
    if type(mine) ~= "table" or type(mine.index) ~= "number" then return "-" end
    if mine.index == Vote.PassIndex() then return Text("LC_BTN_PASS") end
    local word = type(labels) == "table" and labels[mine.index - 1] or nil
    if type(word) == "string" and word ~= "" then return word end
    return "-"
end

local function CardHead(state, card)
    if not LC or not LC.ItemText or type(state) ~= "table" or type(card) ~= "table" then
        return ""
    end
    local keys = card.keys or {}
    local fallback = ""
    for i = 1, #keys do
        local drop = state.drops and state.drops[keys[i]]
        if type(drop) == "table" and type(drop.link) == "string" and drop.link ~= "" then
            return drop.link
        end
        if fallback == "" then fallback = LC.ItemText(drop) end
    end
    return fallback
end

-- The first copy that has an answer. Two copies of one item are one card,
-- so the answer and the note are drawn once.
local function FirstAnswer(state, card, me)
    local keys = card and card.keys or {}
    for i = 1, #keys do
        local answers = state and state.answers and state.answers[keys[i]]
        local mine = answers and me and answers[me]
        if type(mine) == "table" and type(mine.index) == "number" then return mine end
    end
    return nil
end

local function CardLine(state, card, labels, me)
    local text = CardHead(state, card)
    local mine = FirstAnswer(state, card, me)
    local tail = MarkOf(mine, labels)
    local note = mine and mine.note or ""
    if type(note) == "string" and note ~= "" then
        local cut = CutCardNote(note)
        if cut ~= "" then tail = tail .. " " .. cut end
    end
    if text == "" then return tail end
    return text .. " " .. tail
end

function Vote.Refresh()
    if not frame then return end
    local state = State()
    local shown = Vote.Cards(state)
    local labels = Vote.Labels()
    local me = UnitGUID("player")
    for i = 1, #shown do
        local row = TakeRow(i)
        local card = shown[i]
        row.card = card
        row.text:SetText(CardLine(state, card, labels, me))
        row.linkWidth = row.text:GetStringWidth() or 0
        row.btn.label:SetText(Text("LC_BTN_PASS"))
        PaintAnswers(row, labels)
        row:Show()
    end
    for i = #shown + 1, #cardPool do
        cardPool[i]:Hide()
    end
    if autoBox then
        autoBox:SetChecked(not (KART_Settings and KART_Settings.lcAutoPass == false))
        local L = KART.L or {}
        local tip = L.LC_DESC_AUTOPASS or L.LC_LBL_AUTOPASS
        -- UnitIsGroupLeader is UnitDocumentation.lua:714.
        if UnitIsGroupLeader("player") and type(L.LC_AUTOPASS_LEAD) == "string" then
            tip = (tip or "") .. "\n" .. L.LC_AUTOPASS_LEAD
        end
        autoBox.tooltipText = tip
    end
    Vote.Layout(Vote.token or 0)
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

local function ButtonWidth(btn)
    local label = btn and btn.label
    local w = label and label.GetStringWidth and label:GetStringWidth() or 0
    if type(w) ~= "number" or w < 1 then w = 24 end
    return w + 16
end

local function ShownButtons(row)
    local list = {}
    if row.btn and row.btn:IsShown() then list[#list + 1] = row.btn end
    local answers = row.answers
    if type(answers) ~= "table" then return list end
    for i = 1, #answers do
        if answers[i]:IsShown() then list[#list + 1] = answers[i] end
    end
    return list
end

-- The first line starts to the right of the whole card text, not only the
-- link. A button that would pass the row wraps, including the first one.
-- GetStringWidth is FontString.lua:115.
local function PlaceButtons(row)
    local rowW = row:GetWidth()
    if rowW < 40 then rowW = 360 end
    local buttons = ShownButtons(row)
    local textW = row.text and row.text.GetStringWidth and row.text:GetStringWidth() or 0
    if type(textW) ~= "number" then textW = 0 end
    local x0 = 4 + textW + 4
    local line, x = 0, x0
    if x0 > rowW - 40 then
        line, x = 1, 4
    end
    for i = 1, #buttons do
        local btn = buttons[i]
        local w = ButtonWidth(btn)
        if w > rowW - 8 then w = rowW - 8 end
        if x > 4 and x + w > rowW - 4 then
            line = line + 1
            x = 4
        end
        btn:ClearAllPoints()
        btn:SetSize(w, 18)
        btn:SetPoint("TOPLEFT", row, "TOPLEFT", x, -line * 18)
        x = x + w + 4
    end
    if #buttons == 0 then return 0 end
    return (line + 1) * 18
end

-- Measure every text height, then place the whole column, in this one call.
function Vote.Layout(token)
    Vote.token = token
    Vote.layouts = (Vote.layouts or 0) + 1
    if not frame then return end
    local y = 8
    local base = LineHeight(title, 12)
    y = Place(title, y, base)
    y = Place(noteLabel, y, LineHeight(noteLabel, base))
    -- The edit box has no GetStringHeight. The label above it is the measure.
    y = Place(noteBox, y, LineHeight(noteLabel, base))
    y = Place(autoBox, y, LineHeight(autoBox.text, base))
    local inner = frame:GetWidth() - 16
    if inner < 40 then inner = 360 end
    local state = State()
    local labels = Vote.Labels()
    local me = UnitGUID("player")
    for i = 1, #cardPool do
        local row = cardPool[i]
        if row:IsShown() then
            row:SetWidth(inner)
            -- Clip the line visually. The string stays whole, so a smaller
            -- font paints the raw line again instead of the previous cut.
            -- FontString:SetWordWrap is FontString.lua:245.
            -- SetWidth is ScriptRegionResizing.lua:77.
            local cap = inner - 64
            if cap < 1 then cap = 1 end
            if row.text then
                if row.text.SetWordWrap then row.text:SetWordWrap(false) end
                if row.text.SetWidth then row.text:SetWidth(cap) end
                row.text:SetText(CardLine(state, row.card, labels, me))
            end
            local buttons = PlaceButtons(row)
            local textH = LineHeight(row.text, base)
            if textH > buttons then buttons = textH end
            y = Place(row, y, buttons)
        end
    end
    frame:SetHeight(y + 8)
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "KART_LCVote", UIParent, "BackdropTemplate")
    frame:SetSize(400, 120)
    frame:SetPoint("CENTER", 0, 80)
    KART.LCWindows.Dress(frame)
    title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetText(Text("LC_VOTE_TITLE"))
    KART.UI:RegisterHeading(title, "LC_VOTE_TITLE")
    frame.title = title
    noteLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    noteLabel:SetText(Text("LC_LBL_NOTE"))
    KART.UI:RegisterLabel(noteLabel, "LC_LBL_NOTE")
    frame.noteLabel = noteLabel
    noteBox = KART.UI:CreateStyledEditBox(frame)
    noteBox:SetSize(360, 18)
    -- EditBox:SetMaxLetters is EditBox.lua:297. The receiver cuts to the same count.
    if noteBox.SetMaxLetters then
        noteBox:SetMaxLetters(LCSession and LCSession.NOTE_MAX or 120)
    end
    noteBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    frame.note = noteBox
    -- KAUI stores GetChecked from OnClick. SetChecked during a refresh does not
    -- fire this script, so the setting changes only on a click.
    autoBox = KART.UI:CreateSettingsCheckbox(frame, {
        store = function() return KART_Settings end,
        key = "lcAutoPass",
        labelKey = "LC_LBL_AUTOPASS",
        y = 0,
    })
    frame:Hide()
end

function Vote.IsShown()
    return frame and frame:IsShown() or false
end

function Vote.Hide()
    if frame then frame:Hide() end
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

-- Answer 1 is the pass button. The configured texts follow it.
function Vote.AnswerButton(card, answerIndex)
    local row = cardPool[card]
    if not row or type(answerIndex) ~= "number" then return nil end
    if answerIndex == Vote.PassIndex() then return row.btn end
    local answers = row.answers
    return answers and answers[answerIndex - 1] or nil
end

function Vote.CardText(i)
    local row = cardPool[i]
    return row and row.text and row.text:GetText() or nil
end

function Vote.Window()
    return frame
end
