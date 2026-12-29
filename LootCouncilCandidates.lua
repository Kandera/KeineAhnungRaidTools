local addonName, KART = ...
if KART.IS_FOREVER then return end

-- Who else answered for an item of the loot history. An award on the council path
-- stores one text per history row, on the lead's and the council's clients only.
-- Nothing is sent. The store and its deletion are in LootHistory.lua.

KART.LCCandidates = KART.LCCandidates or {}
local Candidates = KART.LCCandidates
local LC = KART.LC
local LCSession = KART.LCSession
local LCWindows = KART.LCWindows
local LCPanel = KART.LCPanel
local KAUtil = LibStub("KAUtil-1.0")

-- ===== Store =====

-- The number of passes, then these fields for each candidate, the winner first.
-- One text per row: 5000 rows stay small, and the file has no line of its own for them.
local SEP = "\t"
local FIELDS = { "name", "class", "answer", "note", "tier", "votes", "wish" }

local function Escape(text)
    return (tostring(text or ""):gsub("|", "||"))
end

local function MayKeep(state)
    local me = UnitGUID("player")
    return KART.UnitLeads("player") or state.writer == me or LC.InSessionCouncil(me, state)
end

local function Sorted(state, dropKey, winner)
    local list, passed = {}, 0
    for guid in pairs(state.raid) do
        local facts = LCPanel.Facts(state, dropKey, guid)
        -- The index comes from the raider's client. As in the panel, only a number counts.
        local answered = type(facts.index) == "number" and facts.index > 1
        if guid == winner or answered then
            facts.guid, facts.name = guid, LC.PersonName(guid)
            facts.rank = guid == winner and 0 or facts.index
            list[#list + 1] = facts
        elseif facts.index == 1 then
            passed = passed + 1
        end
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.votes ~= b.votes then return a.votes > b.votes end
        return a.name < b.name
    end)
    return list, passed
end

-- Texts are stored the way they are shown. The answer is escaped already.
local function Encode(state, dropKey, winner)
    local list, passed = Sorted(state, dropKey, winner)
    local out = { passed }
    for _, facts in ipairs(list) do
        local wish = KART.LCWishlist.Find(state, dropKey, facts.guid)
        local row = {
            name = Escape(facts.name),
            class = LCWindows.ClassFile(facts.guid),
            answer = facts.answer,
            note = Escape(facts.note),
            tier = facts.tier,
            votes = facts.votes,
            wish = Escape(wish and wish.label),
        }
        for _, key in ipairs(FIELDS) do
            out[#out + 1] = (tostring(row[key] or ""):gsub("%c", " "))
        end
    end
    return table.concat(out, SEP)
end

local function HasRow(id)
    for _, row in ipairs((KART.LH.EnsureStore())) do
        if row.id == id then return true end
    end
    return false
end

-- After an award or a correction went into the history. Without a row there (cleared or
-- deleted) nothing is kept. A client that has left the council drops what it had.
function Candidates.Note(state, id)
    if not state or not HasRow(id) then return end
    local award = LCSession.Award(state, id)
    KART.LH.CandidateStore()[id] = award and MayKeep(state) and Encode(state, id, award.winnerGUID) or nil
end

local function Stored(id)
    local test = KART.LCTest and KART.LCTest.Candidates(id)
    local text = test or id and KART.LH.CandidateStore()[id]
    return type(text) == "string" and text or nil
end

function Candidates.Has(id)
    return Stored(id) ~= nil
end

-- The candidates as rows, and how many passed. nil without data.
function Candidates.Read(id)
    local text = Stored(id)
    if not text then return nil end
    local parts, rows = KART.LH.Split(text, SEP), {}
    for at = 2, #parts - #FIELDS + 1, #FIELDS do
        local row = {}
        for i, key in ipairs(FIELDS) do row[key] = parts[at + i - 1] end
        rows[#rows + 1] = row
    end
    return rows, tonumber(parts[1]) or 0
end

-- ===== Window =====

local PAD, MAX_ROWS = 12, 10
-- Widths at the default font. They grow with it.
local COLS = {
    { key = "name", w = 130, label = "LC_COL_NAME" },
    { key = "answer", w = 110, label = "LC_COL_ANSWER" },
    { key = "wish", w = 110, label = "LC_COL_WISH" },
    { key = "note", w = 170, label = "LC_COL_NOTE" },
    { key = "tier", w = 50, label = "LC_COL_TIER", align = "CENTER" },
    { key = "votes", w = 80, label = "LC_COL_VOTES", align = "CENTER" },
}

local frame, shownId
local lines = {}

local function Label(parent, key)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    KART.UI:RegisterLabel(fs, key)
    return fs
end

local function NewCells(line, isHead)
    line.cells = {}
    for _, col in ipairs(COLS) do
        local cell = Label(line, isHead and col.label)
        cell:SetJustifyH(col.align or "LEFT")
        if isHead then
            cell:SetText(KART.L[col.label])
            cell:SetTextColor(0.62, 0.64, 0.68)
        end
        line.cells[col.key] = cell
    end
    return line
end

-- The columns cut a long note or wish. The tooltip has them in full.
local function ShowTip(line)
    local row = line.row
    if row.note == "" and row.wish == "" then return end
    GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.name, 1, 1, 1)
    if row.wish ~= "" then GameTooltip:AddLine(KART.L.LC_COL_WISH .. ": " .. row.wish, 1, 1, 1, true) end
    if row.note ~= "" then GameTooltip:AddLine(row.note, 1, 1, 1, true) end
    GameTooltip:Show()
end

local function Line(i)
    if lines[i] then return lines[i] end
    local line = NewCells(CreateFrame("Frame", nil, frame.scroll.child))
    line.bg = line:CreateTexture(nil, "BACKGROUND")
    line.bg:SetAllPoints()
    line:EnableMouse(true)
    line:SetScript("OnEnter", ShowTip)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    lines[i] = line
    return line
end

local function PlaceCells(line, widths, m)
    local x = 0
    for _, col in ipairs(COLS) do
        local cell, w = line.cells[col.key], widths[col.key]
        cell:SetShown(w ~= nil)
        if w then
            LCWindows.FitText(cell, w - 8, m.lineH)
            -- The full column, so a centered text is centered.
            cell:SetWidth(w - 8)
            cell:ClearAllPoints()
            cell:SetPoint("LEFT", line, "LEFT", x + 4, 0)
            x = x + w
        end
    end
end

local function PaintLine(line, i, row, m)
    line.row = row
    local dash = KART.L.LC_DASH
    for key, cell in pairs(line.cells) do
        cell:SetText(row[key] ~= "" and row[key] or dash)
        cell:SetTextColor(0.92, 0.92, 0.94)
    end
    if row.tier ~= "" then line.cells.tier:SetText(row.tier .. "/5") end
    local r, g, b = KAUtil.ClassColor(row.class)
    if r then line.cells.name:SetTextColor(r, g, b) end
    if i == 1 then
        line.cells.name:SetText(LCWindows.CheckIcon(m.lineH) .. " " .. row.name)
        local win = KART.SUCCESS
        line.bg:SetColorTexture(win[1], win[2], win[3], 0.20)
    else
        r, g, b = KART.UI:GetRowStripeColor()
        line.bg:SetColorTexture(r, g, b, i % 2 == 0 and 0.35 or 0.1)
    end
end

-- The wish column shows only when somebody had one.
local function Widths(rows, m)
    local wished = false
    for _, row in ipairs(rows) do wished = wished or row.wish ~= "" end
    local widths, total = {}, 0
    for _, col in ipairs(COLS) do
        if col.key ~= "wish" or wished then
            widths[col.key] = math.floor(col.w * math.max(1, m.lineH / 15))
            total = total + widths[col.key]
        end
    end
    return widths, total
end

local function Build()
    frame = CreateFrame("Frame", "KART_LCCandidatesFrame", UIParent, "BackdropTemplate")
    LCWindows.Dress(frame, { titleKey = "LH_CANDIDATES_TITLE", anchor = { x = -330, y = 160 }, escape = true })
    frame.minBtn:Hide()
    -- It opens over the history window, which has the same strata.
    frame:SetToplevel(true)
    frame.icon = LCWindows.CreateItemIcon(frame, 22)
    frame.item = Label(frame)
    frame.head = NewCells(CreateFrame("Frame", nil, frame), true)
    frame.scroll = KART.UI:CreateScrollArea(frame, nil, { trackWidth = 14, alpha = 0.6 })
    frame.scroll._lcKind = "scroll"
    frame.passed = Label(frame)
    frame.passed:SetTextColor(0.62, 0.64, 0.68)
    LCWindows.PlaceDefault(frame)
    frame:Hide()
end

local function Layout(rows, passed)
    local m = LCWindows.Metrics()
    local widths, rowW = Widths(rows, m)
    local listH = #rows * m.rowH
    local viewH = math.min(#rows, MAX_ROWS) * m.rowH
    local headTop = m.headerH + 8 + m.rowH
    local listTop = headTop + m.tableHeadH
    local width = rowW + m.scrollTrackW + 2 * PAD
    frame:SetSize(width, listTop + viewH + 8 + m.lineH + PAD)

    LCWindows.PlaceHeaderButtons(frame, m.headerH)
    LCWindows.MoveHeaderLine(frame, m.headerH)
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", frame, "TOPLEFT", 14, -m.headerH / 2)
    LCWindows.CapTitle(frame.title, frame.close, 6, m.lineH)
    frame.icon:ClearAllPoints()
    frame.icon:SetPoint("LEFT", frame, "TOPLEFT", PAD, -(m.headerH + 4 + m.rowH / 2))
    frame.item:ClearAllPoints()
    frame.item:SetPoint("LEFT", frame.icon, "RIGHT", 8, 0)
    LCWindows.FitText(frame.item, width - 2 * PAD - 30, m.lineH)

    frame.head:ClearAllPoints()
    frame.head:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -headTop)
    frame.head:SetSize(rowW, m.tableHeadH)
    PlaceCells(frame.head, widths, m)
    frame.scroll:ClearAllPoints()
    frame.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -listTop)
    frame.scroll:SetSize(rowW + m.scrollTrackW, viewH)
    frame.scroll:UpdateScrollVisibility(listH)
    for i = 1, math.max(#rows, #lines) do
        local line = Line(i)
        line:SetShown(rows[i] ~= nil)
        if rows[i] then
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", frame.scroll.child, "TOPLEFT", 0, -(i - 1) * m.rowH)
            line:SetSize(rowW, m.rowH)
            PaintLine(line, i, rows[i], m)
            PlaceCells(line, widths, m)
        end
    end

    frame.passed:SetText(string.format(KART.L.LH_CANDIDATES_PASSED, passed))
    frame.passed:ClearAllPoints()
    frame.passed:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD + 4, PAD)
    LCWindows.FitText(frame.passed, width - 2 * PAD - 8, m.lineH)
end

function Candidates.Show(id, item)
    local rows, passed = Candidates.Read(id)
    if not rows then return end
    if not frame then Build() end
    shownId = id
    local link = KAUtil.IsRealItemLink(item) and item or nil
    frame.icon:SetItem(link)
    frame.item:SetText(link or Escape(item))
    Layout(rows, passed)
    frame:Show()
    frame:Raise()
end

function Candidates.Hide()
    if frame then frame:Hide() end
end

-- The history painted itself again: another font, or this row is gone or corrected.
function Candidates.Refresh()
    if not frame or not frame:IsShown() then return end
    local rows, passed = Candidates.Read(shownId)
    if not rows then return frame:Hide() end
    Layout(rows, passed)
end

function Candidates.Window()
    return frame
end

function Candidates.Line(i)
    return lines[i]
end
