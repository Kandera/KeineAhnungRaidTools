-- Vote window. One card per item, one note per card, answers as chips.
-- It reads LCSession.state and sends CL_ANSWER. It does not keep its own
-- vote table. Two copies of one item are one card and two events.
-- Pass is always answer 1. There is no response countdown and no auto-pass
-- checkbox: that switch lives on the loot tab.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCVote = KART.LCVote or {}
local Vote = KART.LCVote
local LC = KART.LC
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")
local LCWindows = KART.LCWindows

local frame
local cardPool = {}
local SendCard

local CARD_NOTE = (LCSession and LCSession.NOTE_MAX) or 120
local CARD_GAP = 8
local CARD_PAD = 8
local ZONE_GAP = 6
local CHIP_GAP = 4
local VOTE_MIN_H = 150
local VOTE_MAX_H = 452

local function Text(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

local function NoteCap(text)
    if type(text) ~= "string" or text == "" then return "" end
    return (KAUtil.Utf8Prefix(text, CARD_NOTE))
end

local State = LC.State

function Vote.PassIndex()
    return LC.PassIndex()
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
        out[i] = (list[i]:gsub("|", "||"))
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

local function BoxNote(row)
    local box = row and row.noteBox
    if not box or not box.GetText then return nil end
    local note = box:GetText() or ""
    if note == "" then return nil end
    return note
end

-- An unsent note survives a layout caused by someone else's answer.
-- It lives until this card is sent, or the session id changes.
-- A layout SetText must not count as typing. EditBox:SetText is
-- EditBox.lua:347. Whether that call fires OnTextChanged is unbelegt.
-- wanted is the answer a raider clicked that still needs a note. It is sent
-- once the note is written.
local noteDrafts = { session = nil, text = {}, wanted = {} }
local paintingNote = false

local function CardId(card)
    local keys = card and card.keys
    if type(keys) ~= "table" then return nil end
    local id = keys[1]
    if type(id) ~= "string" or id == "" then return nil end
    return id
end

local function KeepDrafts(state)
    local id = state and state.sessionId
    if noteDrafts.session == id then return end
    noteDrafts.session = id
    noteDrafts.text = {}
    noteDrafts.wanted = {}
end

-- The sheet can ask for a note on an answer (LC.RulesFromHash). Pass never does.
local function NeedsNote(state, index)
    if type(index) ~= "number" or index <= Vote.PassIndex() then return false end
    if not state or not LC.RulesFromHash then return false end
    return LC.RulesFromHash(state.sheetHash)["note" .. (index - 1)] == true
end

local function Blank(note)
    return type(note) ~= "string" or KAUtil.TrimString(note) == ""
end

local function Wanted(state, card)
    KeepDrafts(state)
    local id = CardId(card)
    return id and noteDrafts.wanted[id] or nil
end

local function SetWanted(card, index)
    local id = CardId(card)
    if id then noteDrafts.wanted[id] = index end
end

local function RememberDraft(box)
    if paintingNote then return end
    local row = box and box.row
    local id = CardId(row and row.card)
    if not id then return end
    KeepDrafts(State())
    noteDrafts.text[id] = box:GetText() or ""
end

local function ForgetDraft(card)
    local id = CardId(card)
    if not id then return end
    noteDrafts.text[id] = nil
    noteDrafts.wanted[id] = nil
end

local function DraftText(state, card)
    KeepDrafts(state)
    local id = CardId(card)
    if not id then return nil end
    return noteDrafts.text[id]
end

-- senderNo on the row is whoever arrived last. The next number for this
-- character is the one stored under their own GUID.
SendCard = function(row, index)
    if not (KART.LC and KART.LC.ViewOn and KART.LC.ViewOn()) then return end
    if not LC or not LC.SendFree or type(row) ~= "table" then return end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    local me = UnitGUID("player")
    local data = row.card or row
    if not state or state.closed or not me or type(index) ~= "number" then return end
    if type(data) ~= "table" then return end
    local note = BoxNote(row)
    if NeedsNote(state, index) and Blank(note) then
        KeepDrafts(state)
        SetWanted(data, index)
        Vote.Refresh()
        if row.noteBox and row.noteBox.SetFocus then row.noteBox:SetFocus() end
        return
    end
    local keys = data.keys or {}
    local sent = false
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
            sent = true
        end
    end
    if sent then ForgetDraft(data) end
    Vote.Refresh()
end

local function FirstAnswer(state, card, me)
    local keys = card and card.keys or {}
    for i = 1, #keys do
        local answers = state and state.answers and state.answers[keys[i]]
        local mine = answers and me and answers[me]
        if type(mine) == "table" and type(mine.index) == "number" then return mine end
    end
    return nil
end

local function FirstDrop(state, card)
    local keys = card and card.keys or {}
    for i = 1, #keys do
        local drop = state and state.drops and state.drops[keys[i]]
        if type(drop) == "table" then return drop end
    end
    return nil
end

local function CardHead(state, card)
    if not LC or not LC.ItemText or type(card) ~= "table" then return "" end
    local keys = card.keys or {}
    local fallback = ""
    for i = 1, #keys do
        local drop = state and state.drops and state.drops[keys[i]]
        if type(drop) == "table" and type(drop.link) == "string" and drop.link ~= "" then
            return drop.link
        end
        if fallback == "" then fallback = LC.ItemText(drop) end
    end
    return fallback
end

local function AutoPass(link)
    local rel = KART.LCRelevance
    if not rel or not rel.Usable or type(link) ~= "string" or link == "" then return false end
    return rel.Usable(link) == false
end

-- The localized slot name is the global string of the same name (INVTYPE_*).
-- That global has no single annotation page (unbelegt).
local function SlotName(equipLoc)
    if type(equipLoc) ~= "string" or equipLoc == "" then return "" end
    local named = _G[equipLoc]
    if type(named) == "string" and named ~= "" then return named end
    return ""
end

local function MetaLine(drop)
    if type(drop) ~= "table" or not C_Item or not C_Item.GetItemInfo then return "" end
    local link = drop.link
    if type(link) ~= "string" or link == "" then
        if type(drop.itemID) ~= "number" then return "" end
        link = "item:" .. drop.itemID
    end
    -- 7th itemSubType, 9th itemEquipLoc (ItemDocumentation.lua:227 and :229).
    local _, _, _, _, _, _, subType, _, equipLoc = C_Item.GetItemInfo(link)
    local parts = {}
    local slot = SlotName(equipLoc)
    if slot ~= "" then parts[#parts + 1] = slot end
    if type(subType) == "string" and subType ~= "" then parts[#parts + 1] = subType end
    local head = table.concat(parts, " · ")
    local level = KAUtil.ItemLevel(link)
    if type(level) == "number" then
        if head ~= "" then return head .. " · ilvl " .. level end
        return "ilvl " .. level
    end
    return head
end

-- string.format is Core/Lua/string.lua:69.
local function StatusText(labels, mine, auto)
    if mine and type(mine.index) == "number" and mine.index ~= Vote.PassIndex() then
        local word = type(labels) == "table" and labels[mine.index - 1] or nil
        if type(word) ~= "string" or word == "" then word = Text("LC_VOTE_OPEN") end
        return string.format(Text("LC_VOTE_CHOSEN"), word), false
    end
    if auto then return Text("LC_VOTE_AUTOPASS"), true end
    if mine and mine.index == Vote.PassIndex() then
        return string.format(Text("LC_VOTE_CHOSEN"), Text("LC_BTN_PASS")), false
    end
    return Text("LC_VOTE_OPEN"), false
end

-- Idle chips stay dark. Only transmog keeps a tint, and only on the border.
-- A chosen chip is already the accent color from PaintChip.
local function TintChip(btn, index, state)
    if not btn or btn.chipOn then
        if btn then btn.tooltipText = nil end
        return
    end
    if btn.SetBackdropBorderColor then
        btn:SetBackdropBorderColor(0.22, 0.24, 0.28, 1)
    end
    btn.tooltipText = nil
    if NeedsNote(state, index) then
        btn.tooltipText = Text("LC_VOTE_NOTE_TIP")
        if btn.SetBackdropBorderColor and Wanted(state, btn.row and btn.row.card) == index then
            local warn = KART.WARNING or { 0.90, 0.70, 0.20 }
            btn:SetBackdropBorderColor(warn[1], warn[2], warn[3], 1)
            return
        end
    end
    if index ~= Vote.TransmogIndex() then return end
    if btn.SetBackdropBorderColor then
        btn:SetBackdropBorderColor(0.55, 0.38, 0.78, 0.8)
    end
    local more = btn.tooltipText and (" " .. btn.tooltipText) or ""
    btn.tooltipText = Text("LC_VOTE_TRANSMOG_TIP") .. more
end

local function HideRow(row)
    if not row then return end
    if row.pass then row.pass:Hide() end
    local answers = row.answers
    if answers then
        for i = 1, #answers do answers[i]:Hide() end
    end
    if row.noteBox then row.noteBox:Hide() end
    if row.noteHint then row.noteHint:Hide() end
    if row.icon then row.icon:Hide() end
    if row.name then row.name:Hide() end
    if row.meta then row.meta:Hide() end
    if row.status then row.status:Hide() end
    if row.copy then row.copy:Hide() end
    if row.btnZone then row.btnZone:Hide() end
    if row.accent then row.accent:Hide() end
    row:Hide()
end

local function Chain(widget, script, after)
    local prev = widget:GetScript(script)
    widget:SetScript(script, function(self, ...)
        if prev then prev(self, ...) end
        after(self)
    end)
end

local function HintShown(box)
    local hint = box and box.hint
    if not hint then return end
    local text = box:GetText() or ""
    hint:SetShown(text == "")
end

local function ResendNote(box)
    local row = box and box.row
    if not row then return end
    local state = State()
    local blank = Blank(BoxNote(row))
    local wanted = Wanted(state, row.card)
    if wanted then
        if not blank then SendCard(row, wanted) end
        return
    end
    local mine = FirstAnswer(state, row.card, UnitGUID("player"))
    if type(mine) ~= "table" or type(mine.index) ~= "number" then return end
    if blank and NeedsNote(state, mine.index) then
        -- The answer stands with its note, so the box shows that note again.
        ForgetDraft(row.card)
        Vote.Refresh()
        return
    end
    SendCard(row, mine.index)
end

local function TakeChip(parent, row)
    local btn = KART.UI:CreateToggleChip(parent, "")
    btn.label = btn.text
    btn.row = row
    btn._lcKind = "button"
    if btn.text then btn.text._lcKind = "text" end
    -- CreateToggleChip leaves the hover color in place unless Refresh
    -- repaints. PaintChip restores on or off, then TintChip puts the
    -- idle border back, including the transmog edge.
    btn.Refresh = function(self)
        self:PaintChip(self.chipOn)
        TintChip(self, self.index, State())
    end
    btn:SetScript("OnClick", function(self)
        SendCard(self.row, self.index)
    end)
    return btn
end

local function TakeCard(i)
    local row = cardPool[i]
    if row then return row end
    local parent = frame.scrollChild or frame
    row = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    local ui = KART.UI
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(row, {
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        row:SetBackdropColor(0.08, 0.08, 0.09, 0.92)
        row:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
    end
    row.accent = row:CreateTexture(nil, "ARTWORK")
    if ui and ui.RegisterAccentTexture then
        ui:RegisterAccentTexture(row.accent, 1)
    elseif row.accent.SetColorTexture and ui and ui.AccentColor then
        local r, g, b = ui:AccentColor()
        row.accent:SetColorTexture(r, g, b, 1)
    end
    row.icon = LCWindows.CreateItemIcon(row, 34)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name._lcKind = "text"
    if row.name.SetJustifyH then row.name:SetJustifyH("LEFT") end
    if ui and ui.RegisterLabel then ui:RegisterLabel(row.name) end
    row.meta = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.meta._lcKind = "text"
    if row.meta.SetJustifyH then row.meta:SetJustifyH("LEFT") end
    if row.meta.SetTextColor then row.meta:SetTextColor(0.62, 0.64, 0.68) end
    if ui and ui.RegisterLabel then ui:RegisterLabel(row.meta) end
    row.status = LCWindows.CreateBadge(row)
    row.btnZone = CreateFrame("Frame", nil, row)
    row.btnZone.text = row.name
    row.text = row.name
    row.pass = TakeChip(row.btnZone, row)
    row.pass.index = 1
    row.answers = {}
    row.noteBox = ui:CreateStyledEditBox(row)
    row.noteBox.row = row
    row.noteBox._lcKind = "edit"
    if row.noteBox.SetMaxLetters then row.noteBox:SetMaxLetters(CARD_NOTE) end
    row.noteBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.noteHint = row.noteBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.noteHint._lcKind = "text"
    row.noteBox.hint = row.noteHint
    if row.noteHint.SetTextColor then row.noteHint:SetTextColor(0.42, 0.44, 0.48) end
    if ui and ui.RegisterLabel then ui:RegisterLabel(row.noteHint) end
    row.noteHint:SetText(Text("LC_VOTE_NOTE_HINT"))
    Chain(row.noteBox, "OnTextChanged", function(box)
        HintShown(box)
        RememberDraft(box)
    end)
    -- The hint stays while a clicked answer waits for this note: it says why.
    Chain(row.noteBox, "OnEditFocusGained", function(box)
        if box.hint and not Wanted(State(), row.card) then box.hint:Hide() end
    end)
    Chain(row.noteBox, "OnEditFocusLost", function(box)
        HintShown(box)
        ResendNote(box)
    end)
    cardPool[i] = row
    return row
end

local function EnsureAnswers(row, n)
    local zone = row.btnZone
    for i = #row.answers + 1, n do
        row.answers[i] = TakeChip(zone, row)
    end
end

local function PaintChips(row, labels, selected, auto)
    local passOn = selected == Vote.PassIndex() or (auto and (selected == nil or selected == Vote.PassIndex()))
    row.pass.label:SetText(Text("LC_BTN_PASS"))
    row.pass:PaintChip(passOn)
    local state = State()
    TintChip(row.pass, 1, state)
    row.pass:Show()
    EnsureAnswers(row, #labels)
    for i = 1, #labels do
        local btn = row.answers[i]
        btn.index = i + 1
        btn.label:SetText(labels[i])
        btn:PaintChip(selected == btn.index)
        TintChip(btn, btn.index, state)
        btn:Show()
    end
    for i = #labels + 1, #row.answers do
        row.answers[i]:Hide()
    end
end

local function ChipWidth(btn, zoneW)
    local label = btn and btn.label
    local tw = label and LCWindows.TextWidth(label) or 0
    if type(tw) ~= "number" or tw < 1 then tw = 24 end
    local w = math.max(52, tw + 16)
    if w > zoneW then w = zoneW end
    return w
end

local function ShownChips(row)
    local list = {}
    local answers = row.answers
    if answers then
        for i = 1, #answers do
            if answers[i]:IsShown() then list[#list + 1] = answers[i] end
        end
    end
    if row.pass and row.pass:IsShown() then list[#list + 1] = row.pass end
    return list
end

local function PlaceChips(row, zoneW, btnH)
    local zone = row.btnZone
    local chips = ShownChips(row)
    local x, line = 0, 0
    for i = 1, #chips do
        local btn = chips[i]
        local w = ChipWidth(btn, zoneW)
        if x > 0 and x + w > zoneW then
            line = line + 1
            x = 0
        end
        btn:ClearAllPoints()
        btn:SetSize(w, btnH)
        btn:SetPoint("TOPLEFT", zone, "TOPLEFT", x, -line * (btnH + CHIP_GAP))
        if btn.label then
            local cap = w - 8
            if cap < 1 then cap = 1 end
            LCWindows.FitText(btn.label, cap, btn.label:GetStringHeight())
        end
        x = x + w + CHIP_GAP
    end
    local rows = 0
    if #chips > 0 then rows = line + 1 end
    local h = 0
    if rows > 0 then h = rows * (btnH + CHIP_GAP) - CHIP_GAP end
    zone:SetSize(zoneW, math.max(h, 1))
    return h
end

local function PlaceHead(row, m, cardW, badgeW)
    local nameLeft = CARD_PAD + 34 + CARD_PAD
    local nameW = cardW - CARD_PAD - badgeW - CARD_PAD - nameLeft
    if nameW < 40 then nameW = 40 end
    row.icon:ClearAllPoints()
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", CARD_PAD, -CARD_PAD)
    row.icon:SetSize(34, 34)
    row.icon:Show()
    row.status:ClearAllPoints()
    row.status:SetPoint("TOPRIGHT", row, "TOPRIGHT", -CARD_PAD, -CARD_PAD)
    row.status:Show()
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", CARD_PAD, -1)
    LCWindows.FitText(row.name, nameW, m.lineH)
    row.name:Show()
    row.meta:ClearAllPoints()
    row.meta:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    LCWindows.FitText(row.meta, nameW, m.subH)
    row.meta:Show()
    return math.max(34, m.lineH + 2 + m.subH)
end

local function PlaceNote(row, m, headH, zoneH, zoneW)
    local box = row.noteBox
    local y = -(CARD_PAD + headH + ZONE_GAP + zoneH + ZONE_GAP)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", row, "TOPLEFT", CARD_PAD, y)
    box:SetSize(zoneW, m.editH)
    box:Show()
    local hint = row.noteHint
    hint:ClearAllPoints()
    hint:SetPoint("LEFT", box, "LEFT", 10, 0)
    LCWindows.FitText(hint, math.max(zoneW - 20, 1), m.lineH)
    HintShown(box)
    return m.editH
end

local function PaintCopy(row, n)
    if not row.icon or not row.icon.SetMark then return end
    if n <= 1 then
        row.icon:SetMark(nil)
        return
    end
    row.icon:SetMark("×" .. n)
end

local function StatusPaint(dim, chosen)
    if dim then
        local warn = KART.WARNING or { 0.90, 0.70, 0.20 }
        return warn[1], warn[2], warn[3], 0.20, Text("LC_VOTE_AUTOPASS_TIP")
    end
    if type(chosen) == "number" then
        local r, g, b = 0.45, 0.55, 0.85
        if KART.UI and KART.UI.AccentColor then r, g, b = KART.UI:AccentColor() end
        return r, g, b, 0.25, nil
    end
    return 0.35, 0.37, 0.42, 0.20, nil
end

local function PaintCardEdge(row, dim, answered)
    if not row.SetBackdropBorderColor then return end
    if answered and not dim then
        local r, g, b = 0.45, 0.55, 0.85
        if KART.UI and KART.UI.AccentColor then r, g, b = KART.UI:AccentColor() end
        row:SetBackdropBorderColor(r, g, b, 0.45)
        return
    end
    row:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
end

local function PaintHint(row, word)
    local hint = row.noteHint
    if not word then
        hint:SetText(Text("LC_VOTE_NOTE_HINT"))
        hint:SetTextColor(0.42, 0.44, 0.48)
        return
    end
    local warn = KART.WARNING or { 0.90, 0.70, 0.20 }
    hint:SetText(string.format(Text("LC_VOTE_NOTE_NEEDED"), word))
    hint:SetTextColor(warn[1], warn[2], warn[3])
end

-- wanted is a clicked answer that waits for its note.
local function PaintStatus(row, labels, mine, dim, wanted)
    PaintHint(row, wanted and labels[wanted - 1])
    if wanted then
        local r, g, b, a = StatusPaint(true)
        row.status.tooltipText = Text("LC_VOTE_NOTE_TIP")
        row.status:SetBadge(Text("LC_VOTE_NOTE_MISSING"), r, g, b, a)
        return
    end
    local r, g, b, a, tip = StatusPaint(dim, mine and mine.index)
    row.status.tooltipText = tip
    row.status:SetBadge(StatusText(labels, mine, dim), r, g, b, a)
end

local function PlaceCard(row, m, cardW, y)
    local data = row.card
    local state = State()
    local me = UnitGUID("player")
    local labels = Vote.Labels()
    local drop = FirstDrop(state, data)
    local link = drop and drop.link or nil
    local head = CardHead(state, data)
    local mine = FirstAnswer(state, data, me)
    local auto = AutoPass(link)
    local chosen = mine and mine.index or nil
    local dim = auto and (chosen == nil or chosen == Vote.PassIndex())
    row.name:SetText(head)
    row.meta:SetText(MetaLine(drop))
    row.icon:SetItem(link)
    row.status.badgeH = m.badgeH
    PaintStatus(row, labels, mine, dim, Wanted(state, data))
    PaintCopy(row, #(data.keys or {}))
    PaintChips(row, labels, chosen, dim)
    local box = row.noteBox
    local focused = box.HasFocus and box:HasFocus() == true
    if not focused then
        local note = DraftText(state, data)
        if note == nil then note = mine and mine.note or "" end
        paintingNote = true
        box:SetText(NoteCap(type(note) == "string" and note or ""))
        paintingNote = false
    end
    HintShown(box)
    PaintCardEdge(row, dim, mine ~= nil)
    -- Region:SetAlpha is Region.lua:45. A full card stays up, only dimmed.
    row:SetAlpha(dim and 0.78 or 1)
    if row.accent then
        row.accent:SetShown(mine ~= nil and not dim)
    end
    local badgeW = row.status:GetWidth() or 0
    if badgeW < 1 then badgeW = 40 end
    local headH = PlaceHead(row, m, cardW, badgeW)
    local zoneW = cardW - CARD_PAD * 2
    if zoneW < 40 then zoneW = 40 end
    local zone = row.btnZone
    zone:ClearAllPoints()
    zone:SetPoint("TOPLEFT", row, "TOPLEFT", CARD_PAD, -(CARD_PAD + headH + ZONE_GAP))
    local zoneH = PlaceChips(row, zoneW, m.btnH)
    zone:SetSize(zoneW, math.max(zoneH, 1))
    PlaceNote(row, m, headH, zoneH, zoneW)
    local cardH = CARD_PAD + headH + ZONE_GAP + zoneH + ZONE_GAP + m.editH + CARD_PAD
    local child = frame.scrollChild or frame
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
    row:SetSize(cardW, cardH)
    row:Show()
    row.btnZone:Show()
    if row.accent then
        row.accent:ClearAllPoints()
        row.accent:SetWidth(3)
        row.accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
        row.accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    end
    return cardH
end

local function FooterWanted()
    if not KART_Settings or KART_Settings.lcAutoPass ~= false then return false end
    if KART.UnitLeads and KART.UnitLeads("player") == true then return false end
    return true
end

local function FooterHeight(m, on)
    if not on then return 0 end
    if m.headerH >= 40 then return 68 end
    return 42
end

local function PlaceFooter(m)
    local foot = frame.warnFooter
    local btn = frame.settingsBtn
    local on = FooterWanted()
    local h = FooterHeight(m, on)
    if not on then
        if foot then foot:Hide() end
        if btn then btn:Hide() end
        if frame.warnText then frame.warnText:Hide() end
        return 0
    end
    foot:ClearAllPoints()
    foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 8)
    foot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 8)
    foot:SetHeight(h)
    foot:Show()
    local label = btn.text
    label:SetText(Text("LC_VOTE_SETTINGS"))
    local tw = LCWindows.TextWidth(label)
    if type(tw) ~= "number" or tw < 1 then tw = 40 end
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", foot, "RIGHT", -6, 0)
    btn:SetSize(tw + 16, m.btnH)
    LCWindows.FitText(label, tw, label:GetStringHeight())
    btn:Show()
    local warn = frame.warnText
    warn:SetText(Text("LC_VOTE_WARN"))
    warn:ClearAllPoints()
    warn:SetPoint("LEFT", foot, "LEFT", 10, 0)
    warn:SetPoint("RIGHT", btn, "LEFT", -8, 0)
    warn:SetHeight(math.max(h - 12, m.lineH))
    if warn.SetWordWrap then warn:SetWordWrap(true) end
    if warn.SetJustifyH then warn:SetJustifyH("LEFT") end
    warn:Show()
    return h
end

local function ProgressText(state, shown, me, short)
    local answered = 0
    for i = 1, #shown do
        if FirstAnswer(state, shown[i], me) then answered = answered + 1 end
    end
    local key = short and "LC_VOTE_ANSWERED_SHORT" or "LC_VOTE_ANSWERED"
    return string.format(Text(key), answered, #shown)
end

local function TestSession(state)
    if type(state) ~= "table" then return false end
    if state.test == true then return true end
    local test = KART.LCTest
    if not test or not test.Active or test.Active() ~= true then return false end
    local id = test.TestId and test.TestId()
    return type(id) == "string" and state.sessionId == id
end

local function PlaceTestTag(minimized, testing)
    local tag = frame.testTag
    if not tag then return 0 end
    if not testing then
        tag:Hide()
        return 0
    end
    if tag.SetFont then tag:SetFont("Fonts\\FRIZQT__.TTF", 10, "") end
    tag:SetText(minimized and "[T]" or "[TEST]")
    tag:Show()
end

-- True while this character still owes an answer on an open session.
-- A finished list, or a session that has ended, is not owed.
local function OwesAnswer()
    local state = State()
    if type(state) ~= "table" or state.closed then return false end
    local shown = Vote.Cards(state)
    local me = UnitGUID("player")
    for i = 1, #shown do
        if not FirstAnswer(state, shown[i], me) then return true end
    end
    return false
end

Vote.OwesAnswer = OwesAnswer

local function SyncGlyph(minimized)
    local btn = frame.minBtn
    if btn and btn.text then
        btn.text:SetText(minimized and "+" or "–")
        LCWindows.FitText(btn.text, 16)
        btn.tooltipText = Text(minimized and "LC_TIP_RESTORE" or "LC_TIP_MIN")
    end
    local closeBtn = frame.close
    if not closeBtn then return end
    if closeBtn.text then LCWindows.FitText(closeBtn.text, 16) end
    closeBtn.tooltipText = Text(LCWindows.CloseKeepsBar(frame) and "LC_TIP_VOTE_MIN" or "LC_TIP_VOTE_CLOSE")
end

local function PlaceHeader(m, minimized, state, shown)
    LCWindows.PlaceHeaderButtons(frame, m.headerH)
    LCWindows.PaintBorder(frame, minimized)
    SyncGlyph(minimized)
    local testing = TestSession(state)
    local short = minimized or testing or m.headerH >= 40
    local badge = frame.progressBadge
    if badge then
        local me = UnitGUID("player")
        local answered, total = 0, #shown
        for i = 1, total do
            if FirstAnswer(state, shown[i], me) then answered = answered + 1 end
        end
        local r, g, b, a = 0.62, 0.64, 0.68, 0.35
        if total > 0 and answered == total then
            local okc = KART.SUCCESS or { 0.35, 0.75, 0.35 }
            r, g, b, a = okc[1], okc[2], okc[3], 0.22
        end
        badge.badgeH = m.badgeH
        badge.tooltipText = nil
        badge:SetBadge(ProgressText(state, shown, me, short), r, g, b, a)
        badge:ClearAllPoints()
        if frame.minBtn then badge:SetPoint("RIGHT", frame.minBtn, "LEFT", -8, 0) end
        badge:Show()
    end
    PlaceTestTag(minimized, testing)
    local title = frame.title
    if title then
        title:ClearAllPoints()
        title:SetPoint("LEFT", frame, "TOPLEFT", 14, -m.headerH / 2)
        title:SetText(Text("LC_VOTE_TITLE"))
        title:Show()
        local room
        local left = title.GetLeft and title:GetLeft()
        local edge = badge and badge.GetLeft and badge:GetLeft()
        if type(left) == "number" and type(edge) == "number" then
            room = edge - left - 6
        end
        local tag = testing and frame.testTag or nil
        LCWindows.FitTitle(title, tag, room, m.lineH)
    end
    if testing and frame.testTag and title then
        frame.testTag:ClearAllPoints()
        frame.testTag:SetPoint("LEFT", title, "RIGHT", 6, 0)
    end
    LCWindows.MoveHeaderLine(frame, m.headerH)
    if frame.headerLine then frame.headerLine:SetShown(not minimized) end
end

local function HideBodies()
    if frame.scroll then frame.scroll:Hide() end
    if frame.warnFooter then frame.warnFooter:Hide() end
    if frame.settingsBtn then frame.settingsBtn:Hide() end
    if frame.warnText then frame.warnText:Hide() end
    if frame.noteLabel then frame.noteLabel:Hide() end
    if frame.headerLine then frame.headerLine:Hide() end
    if frame.penBtn then frame.penBtn:Hide() end
    for i = 1, #cardPool do HideRow(cardPool[i]) end
end

local function CardWidth()
    local scroll = frame.scroll
    local w = scroll and scroll.GetWidth and scroll:GetWidth() or 0
    if type(w) ~= "number" or w < 40 then w = (frame:GetWidth() or 460) - 24 end
    local inner = w - 14
    if inner < 40 then inner = 422 end
    return inner
end

local function PlaceScroll(m, bottom)
    local scroll = frame.scroll
    if not scroll then return end
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -(m.headerH + CARD_GAP))
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, bottom)
end

local function PlaceEmpty(m)
    local note = frame.noteLabel
    if not note then return end
    note:ClearAllPoints()
    note:SetPoint("TOP", frame, "TOP", 0, -(m.headerH + 24))
    note:SetText(Text("LC_VOTE_EMPTY"))
    LCWindows.FitText(note, LCWindows.TextWidth(note), m.lineH)
    note:Show()
end

local function LayoutCards(m, shown)
    local cardW = CardWidth()
    local y = 0
    for i = 1, #shown do
        local row = TakeCard(i)
        row.card = shown[i]
        local h = PlaceCard(row, m, cardW, y)
        y = y + h + CARD_GAP
    end
    for i = #shown + 1, #cardPool do HideRow(cardPool[i]) end
    if #shown == 0 then return 0 end
    return y - CARD_GAP
end

local function ApplyHeight(m, contentH, footerH, hasCards)
    local bottom = 8
    if footerH > 0 then bottom = footerH + 14 end
    local h = m.headerH + CARD_GAP + contentH + bottom
    if not hasCards then h = VOTE_MIN_H end
    if h < VOTE_MIN_H then h = VOTE_MIN_H end
    if h > VOTE_MAX_H then h = VOTE_MAX_H end
    frame:SetSize(frame._lcWidth or 460, h)
    return bottom
end

function Vote.Layout(token)
    Vote.token = token
    Vote.layouts = (Vote.layouts or 0) + 1
    if not frame then return end
    local m = LCWindows.Metrics()
    local state = State()
    local shown = Vote.Cards(state)
    local minimized = LCWindows.Minimized(frame)
    -- The title cap reads the badge's left edge, so the frame already has
    -- the width this pass will keep. Minimized is the narrow width.
    if minimized then
        frame:SetSize(LCWindows.MinWidth(frame, m), m.headerH)
    else
        frame:SetWidth(frame._lcWidth or 460)
    end
    PlaceHeader(m, minimized, state, shown)
    if minimized then
        HideBodies()
        return
    end
    local footerH = PlaceFooter(m)
    local bottom = ApplyHeight(m, 0, footerH, #shown > 0)
    PlaceScroll(m, bottom)
    if #shown == 0 then
        if frame.scroll then frame.scroll:Hide() end
        for i = 1, #cardPool do HideRow(cardPool[i]) end
        PlaceEmpty(m)
        return
    end
    if frame.noteLabel then frame.noteLabel:Hide() end
    if frame.scroll then frame.scroll:Show() end
    local contentH = LayoutCards(m, shown)
    bottom = ApplyHeight(m, contentH, footerH, true)
    PlaceScroll(m, bottom)
    if frame.scroll and frame.scroll.UpdateScrollVisibility then
        LCWindows.TopFor(frame.scroll, state and state.sessionId)
        frame.scroll:UpdateScrollVisibility(contentH)
    end
end

local function OpenSettings()
    if KART.MainFrame and KART.MainFrame.Show then KART.MainFrame:Show() end
    if KART.ShowTab then KART.ShowTab(5) end
end

local function BuildFooter()
    local foot = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    foot._lcKind = nil
    local ui = KART.UI
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(foot, {
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        foot:SetBackdropColor(0.90, 0.70, 0.20, 0.08)
        foot:SetBackdropBorderColor(0.90, 0.70, 0.20, 0.45)
    end
    local bar = foot:CreateTexture(nil, "ARTWORK")
    local warnColor = KART.WARNING or { 0.90, 0.70, 0.20 }
    if bar.SetColorTexture then bar:SetColorTexture(warnColor[1], warnColor[2], warnColor[3], 1) end
    bar:SetWidth(3)
    bar:SetPoint("TOPLEFT", foot, "TOPLEFT", 0, 0)
    bar:SetPoint("BOTTOMLEFT", foot, "BOTTOMLEFT", 0, 0)
    foot.text = foot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    foot.text._lcKind = "text"
    if foot.text.SetTextColor then
        foot.text:SetTextColor(warnColor[1], warnColor[2], warnColor[3])
    end
    if ui and ui.RegisterLabel then ui:RegisterLabel(foot.text) end
    frame.warnText = foot.text
    frame.warnFooter = foot
    local btn = ui:CreateModernButton(foot, Text("LC_VOTE_SETTINGS"))
    btn.label = btn.text
    btn._lcKind = "button"
    if btn.text then btn.text._lcKind = "text" end
    btn:SetScript("OnClick", OpenSettings)
    frame.settingsBtn = btn
    foot:Hide()
    btn:Hide()
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "KART_LCVote", UIParent, "BackdropTemplate")
    frame._lcMinKey = "lcVoteMin"
    frame._lcPosKey = "lcVotePos"
    frame._lcDefX = -658
    frame._lcDefY = 352
    frame._lcMinW13 = 280
    frame._lcMinW20 = 340
    frame._lcWidth = 460
    frame._lcDesign = true
    frame._lcRelayout = function() Vote.Layout(Vote.token or 0) end
    frame._lcPending = OwesAnswer
    frame._lcBarStays = true
    LCWindows.Dress(frame, { titleKey = "LC_VOTE_TITLE" })
    frame.testTag = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.testTag._lcKind = "text"
    if frame.testTag.SetFont then frame.testTag:SetFont("Fonts\\FRIZQT__.TTF", 10, "") end
    if frame.testTag.SetTextColor then frame.testTag:SetTextColor(0.55, 0.58, 0.62) end
    frame.testTag:Hide()
    frame.progressBadge = LCWindows.CreateBadge(frame)
    local scroll, child = KART.UI:CreateScrollArea(frame, nil, { trackWidth = 14, alpha = 0.6 })
    scroll._lcKind = "scroll"
    frame.scroll = scroll
    frame.scrollChild = child
    frame.noteLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.noteLabel._lcKind = "text"
    if frame.noteLabel.SetJustifyH then frame.noteLabel:SetJustifyH("CENTER") end
    KART.UI:RegisterLabel(frame.noteLabel, "LC_VOTE_EMPTY")
    frame.noteLabel:SetText(Text("LC_VOTE_EMPTY"))
    BuildFooter()
    frame:Hide()
end

function Vote.Refresh()
    if not frame then return end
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

function Vote.IsShown()
    return frame and frame:IsShown() or false
end

function Vote.Hide()
    if frame then frame:Hide() end
end

function Vote.Show()
    Build()
    frame._lcBar = nil
    LCWindows.PlaceDefault(frame)
    Vote.Refresh()
    frame:Show()
    if LCWindows.Layout then
        LCWindows.Layout()
    else
        Vote.Layout(0)
    end
end

function Vote.Note()
    for i = 1, #cardPool do
        local row = cardPool[i]
        if row:IsShown() and row.noteBox then return row.noteBox end
    end
    return nil
end

function Vote.CardFrame(i)
    return cardPool[i]
end

function Vote.CardButton(i)
    local row = cardPool[i]
    return row and row.pass or nil
end

function Vote.AnswerButton(card, answerIndex)
    local row = cardPool[card]
    if not row or type(answerIndex) ~= "number" then return nil end
    if answerIndex == Vote.PassIndex() then return row.pass end
    local answers = row.answers
    return answers and answers[answerIndex - 1] or nil
end

function Vote.CardText(i)
    local row = cardPool[i]
    if not row or not row.name then return nil end
    local name = row.name:GetText() or ""
    local status = row.status and row.status.text and row.status.text:GetText() or ""
    local note = row.noteBox and row.noteBox:GetText() or ""
    note = (note:gsub("|", "||"))
    return name .. " " .. status .. " " .. note
end

function Vote.Window()
    return frame
end
