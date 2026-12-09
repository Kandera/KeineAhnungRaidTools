-- Council panel. Its own frame, not a MainFrame tab. The left rail is the
-- drops. The right side is the selected drop and one row per raider. The pen
-- sits in the header. Award, correct, take-back and end sit on one bar.
-- A row click picks that person. Changing the drop clears the person.
-- The first open drop is selected when the current one is gone.
-- Correct and take-back are the writer's even off the session list, and a
-- council member's by the same ask. A ballot stays on that list.
-- End asks first when a drop is still open. Neither button starts a
-- takeover timer, and neither one changes who holds the items.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCPanel = KART.LCPanel or {}
local Panel = KART.LCPanel
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, closeBtn, minBtn, headerLine, measure, body
local progressBadge, penBtn, penBadge
local dropRail, dropRailTitle, dropScroll, dropChild
local dropHead, dropHeadIcon, dropHeadName, dropHeadMeta, dropHeadStatus
local tableCard, tableHead, tableScroll, scrollChild
local actionDiv, hint
local awardBtn, endBtn, ballotBtn, correctBtn, takeBtn
local headByKey = {}
local handPool, handByGuid = {}, {}
local rowPool, rowByGuid = {}, {}
local dropPool, dropByKey = {}, {}
local pick
local sortKey, sortDir = "answer", 1
local hintKind

local POPUP = "KART_LC_END_CONFIRM"
local PIXEL = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
}
-- 118+96+98+112+46+34+42+46 = 592. The hidden hold column is not in that sum.
local COLS = {
    { key = "name", w = 118, align = "LEFT", sort = true, label = "LC_COL_NAME" },
    { key = "answer", w = 96, align = "LEFT", sort = true, label = "LC_COL_ANSWER" },
    { key = "note", w = 98, align = "LEFT", sort = false, label = "LC_COL_NOTE" },
    { key = "gear", w = 112, align = "LEFT", sort = true, label = "LC_COL_GEAR" },
    { key = "tier", w = 46, align = "CENTER", sort = true, label = "LC_COL_TIER" },
    { key = "lot", w = 34, align = "RIGHT", sort = true, label = "LC_COL_LOT" },
    { key = "vote", w = 42, align = "CENTER", sort = true, label = "LC_COL_VOTES" },
    { key = "mine", w = 46, align = "CENTER", sort = false, label = "LC_COL_MINE" },
}
local COL_W, COL_X = {}, {}
do
    local x = 0
    for i = 1, #COLS do
        local col = COLS[i]
        COL_W[col.key] = col.w
        COL_X[col.key] = x
        x = x + col.w
    end
end
-- math.floor is Core/Lua/math.lua:134. Six pixels is one harness character.
local NOTE_CAP = math.floor(COL_W.note / 6)

local function Text(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

local function UI()
    return KART.UI
end

local function KA()
    return LibStub("KAUI-1.0")
end

local function On()
    return KART.LC and KART.LC.ViewOn and KART.LC.ViewOn() or false
end

local function State()
    if LC and LC.State then return LC.State() end
    return nil
end

local function Settings()
    if type(KART_Settings) ~= "table" then KART_Settings = {} end
    return KART_Settings
end

local function AmWriter(state)
    local me = UnitGUID("player")
    return state and me and state.writer == me and not state.closed or false
end

local function InCouncil(state)
    local me = UnitGUID("player")
    if not (LC and LC.InSessionCouncil and me) then return false end
    return LC.InSessionCouncil(me, state) == true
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

local function AwardOf(state, dropKey)
    if not LCSession or not LCSession.Award or type(dropKey) ~= "string" then return nil end
    return LCSession.Award(state, dropKey)
end

local function OpenDropCount(state)
    local keys = DropKeys(state)
    local n = 0
    for i = 1, #keys do
        if not AwardOf(state, keys[i]) then n = n + 1 end
    end
    return n
end

-- ===== Text columns =====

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

-- There is no utf8 library. string.byte is Core/Lua/string.lua:26.
-- string.sub is string.lua:169. A cut that would end on one `|` drops it,
-- so the escaped display never ends on a single pipe.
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

local function VoteNames(state, dropKey, guid)
    local names = {}
    local by = state and state.ballots and state.ballots[dropKey]
    if type(by) ~= "table" then return names end
    for voter, row in pairs(by) do
        if type(row) == "table" and row.candidate == guid then
            names[#names + 1] = Person(voter)
        end
    end
    table.sort(names)
    return names
end

local function LotNumber(state, dropKey, guid)
    if not LCSession or not LCSession.Lots then return nil end
    local lots = LCSession.Lots(state)
    local by = type(lots) == "table" and lots[dropKey] or nil
    local n = type(by) == "table" and by[guid] or nil
    if type(n) ~= "number" then return nil end
    return math.floor(n)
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

local function GearLinks(state, dropKey, guid)
    local bits = {}
    local loot = KART.LCLoot
    if not loot or not loot.EquipSlots then return bits end
    local drop = state and state.drops and state.drops[dropKey]
    local slots = loot.EquipSlots(drop and drop.itemID)
    if type(slots) ~= "table" then return bits end
    local load = state.loadouts and state.loadouts[guid]
    local gear = type(load) == "table" and load.gear or nil
    if type(gear) ~= "table" then return bits end
    for i = 1, #slots do
        local link = gear[slots[i]]
        if type(link) == "string" and link ~= "" then bits[#bits + 1] = link end
    end
    return bits
end

-- C_Item.GetItemInfo's fourth return is the base item level. A miss stays nil.
local function ItemLevel(link)
    if type(link) ~= "string" or not C_Item or not C_Item.GetItemInfo then return nil end
    local _, _, _, ilvl = C_Item.GetItemInfo(link)
    if type(ilvl) ~= "number" then return nil end
    return ilvl
end

local function TierNumber(state, guid)
    local load = state and state.loadouts and state.loadouts[guid]
    local tier = type(load) == "table" and load.tier or nil
    if type(tier) ~= "table" then return nil end
    local n = 0
    for _, link in pairs(tier) do
        if type(link) == "string" and link ~= "" then n = n + 1 end
    end
    return n
end

-- Waiting is 900. Pass is 1000 and stays last. A real answer keeps its index.
local function AnswerRank(state, dropKey, guid)
    local answers = state and state.answers and state.answers[dropKey]
    local row = answers and answers[guid]
    local index = type(row) == "table" and row.index or nil
    if index == nil then return 900 end
    if index == 1 then return 1000 end
    if type(index) ~= "number" or index < 2 then return 900 end
    return index
end

local function SortValue(state, dropKey, guid)
    if sortKey == "name" then return Person(guid) end
    if sortKey == "vote" then return #VoteNames(state, dropKey, guid) end
    if sortKey == "lot" then return LotNumber(state, dropKey, guid) or -1 end
    if sortKey == "tier" then return TierNumber(state, guid) or -1 end
    if sortKey == "gear" then
        local links = GearLinks(state, dropKey, guid)
        local worst
        for i = 1, #links do
            local ilvl = ItemLevel(links[i])
            if ilvl and (not worst or ilvl < worst) then worst = ilvl end
        end
        return worst or 99999
    end
    return AnswerRank(state, dropKey, guid)
end

local function SortLess(state, dropKey, a, b)
    local ka, kb = SortValue(state, dropKey, a), SortValue(state, dropKey, b)
    if ka ~= kb then
        if sortDir < 0 then return ka > kb end
        return ka < kb
    end
    if sortKey ~= "vote" then
        local va = #VoteNames(state, dropKey, a)
        local vb = #VoteNames(state, dropKey, b)
        if va ~= vb then return va > vb end
    end
    if sortKey ~= "name" then
        local na, nb = Person(a), Person(b)
        if na ~= nb then return na < nb end
    end
    return a < b
end

local function CandidateOrder(state, dropKey)
    local list = {}
    local raid = state and state.raid or {}
    for guid in pairs(raid) do
        list[#list + 1] = guid
    end
    table.sort(list, function(a, b)
        return SortLess(state, dropKey, a, b)
    end)
    return list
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

local function DropAnswerCount(state, dropKey)
    local by = state and state.answers and state.answers[dropKey]
    if type(by) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(by) do n = n + 1 end
    return n
end

local function BodyLine(state)
    return Person(state and state.writer) .. " " .. tostring(AnswerCount(state))
end

-- string.format is Core/Lua/string.lua:69.
local function AwardedLine(state)
    if not pick or type(pick.dropKey) ~= "string" then return "" end
    local award = AwardOf(state, pick.dropKey)
    if not award or type(award.winnerGUID) ~= "string" then return "" end
    return string.format(Text("LC_ALREADY"), Person(award.winnerGUID))
end

-- ===== Actions =====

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

local function WinnerSelected()
    return pick and type(pick.winnerGUID) == "string"
end

local function SyncButtons(state)
    if not awardBtn then return end
    local winner = WinnerSelected()
    local awarded = pick and AwardOf(state, pick.dropKey) and true or false
    if ballotBtn:IsShown() and winner then ballotBtn:Enable() else ballotBtn:Disable() end
    if awardBtn:IsShown() and winner and not awarded then awardBtn:Enable() else awardBtn:Disable() end
    if correctBtn:IsShown() and winner and awarded then correctBtn:Enable() else correctBtn:Disable() end
    if takeBtn:IsShown() and awarded then takeBtn:Enable() else takeBtn:Disable() end
    if endBtn:IsShown() then endBtn:Enable() else endBtn:Disable() end
    if awardBtn:IsEnabled() and awardBtn.SetBackdropBorderColor then
        local r, g, b = 1, 1, 1
        local ui = UI()
        if ui and ui.AccentColor then r, g, b = ui:AccentColor() end
        awardBtn:SetBackdropBorderColor(r, g, b, 1)
    end
end

function Panel.Select(dropKey, winnerGUID)
    if type(dropKey) ~= "string" then
        pick = nil
    elseif type(winnerGUID) == "string" then
        pick = { dropKey = dropKey, winnerGUID = winnerGUID }
    else
        local kept
        if pick and pick.dropKey == dropKey then kept = pick.winnerGUID end
        pick = { dropKey = dropKey, winnerGUID = kept }
    end
    if frame then SyncButtons(State()) end
end

function Panel.Selected()
    if not pick then return nil end
    return pick.dropKey
end

function Panel.SelectedWinner()
    if not pick then return nil end
    return pick.winnerGUID
end

-- The first open drop, once the current key is gone. A chosen person stays.
local function EnsurePick(state)
    local keys = DropKeys(state)
    if #keys == 0 then
        pick = nil
        return
    end
    if pick and type(pick.dropKey) == "string" then
        for i = 1, #keys do
            if keys[i] == pick.dropKey then return end
        end
    end
    local chosen = keys[1]
    for i = 1, #keys do
        if not AwardOf(state, keys[i]) then
            chosen = keys[i]
            break
        end
    end
    pick = { dropKey = chosen }
end

local function AskSelected()
    if not On() or not pick or not LC or not LC.AskAward then return end
    if LC.OnClick then LC.OnClick() end
    LC.AskAward(pick.dropKey, pick.winnerGUID)
    Panel.Refresh()
end

local function BroadcastEnd()
    local state = State()
    if not AmWriter(state) or not LC or not LC.Broadcast then return false end
    return LC.Broadcast({
        kind = "CL_ENDED",
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
    })
end

function Panel.EndSession()
    if not On() or not LC or not LC.Broadcast then return false end
    if LC.OnClick then LC.OnClick() end
    return BroadcastEnd()
end

local function OnEndClick()
    local state = State()
    if AmWriter(state) and OpenDropCount(state) > 0 then
        if LC and LC.OnClick then LC.OnClick() end
        local dlg = StaticPopupDialogs and StaticPopupDialogs[POPUP]
        if dlg then dlg.text = Text("LC_PANEL_END_ASK") end
        StaticPopup_Show(POPUP)
        return
    end
    Panel.EndSession()
    Panel.Refresh()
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

local function NextBallot(state, dropKey, me)
    local by = state.ballots and state.ballots[dropKey]
    local row = by and by[me]
    local n = row and row.senderNo or 0
    if type(n) ~= "number" or n < 0 then n = 0 end
    return n + 1
end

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

-- ===== Metrics =====
-- GetStringHeight is the font size once a template or SetFont exists.
-- The illustrated 14/22 px assume a live font. The formula is the rule.

local function LineOf(fs, fallback)
    if not fs or not fs.GetStringHeight then return fallback end
    local ok, h = pcall(fs.GetStringHeight, fs)
    if not ok or type(h) ~= "number" or h < 1 then return fallback end
    return math.ceil(h)
end

local function Metrics()
    local lineH = LineOf(measure, 13)
    local subH = math.max(11, lineH - 2)
    local btnLine = LineOf(ballotBtn and ballotBtn.text, 12)
    local btnH = math.max(24, btnLine + 10)
    local wide = lineH >= 18
    return {
        lineH = lineH,
        subH = subH,
        headerH = math.max(34, lineH + 18),
        btnH = btnH,
        rowH = math.max(26, lineH + 8),
        tableHeadH = math.max(24, lineH + 10),
        dropRowH = math.max(46, lineH + subH + 16),
        dropHeadH = math.max(58, lineH + subH + 26),
        actionBarH = math.max(40, btnH + 16),
        panelW = 840,
        panelH = wide and 600 or 560,
        minW = wide and 360 or 300,
    }
end

local function Accent()
    local ui = UI()
    if ui and ui.AccentColor then return ui:AccentColor() end
    return 1, 1, 1
end

local function ClassColor(guid)
    local kasc = LibStub("KASC-1.0", true)
    local id = kasc and kasc.Identity
    local unit = id and id.FindUnitForKey and id.FindUnitForKey(guid)
    if unit and UnitClass then
        local _, token = UnitClass(unit)
        local row = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
        if type(row) == "table" and type(row.r) == "number" then
            return row.r, row.g, row.b
        end
    end
    return 0.92, 0.92, 0.94
end

local function AnswerColor(index)
    local vote = KART.LCVote
    if index == 2 then
        local ka = KA()
        local r, g, b = Accent()
        if ka and ka.Lighten then return ka.Lighten(r, g, b, 0.25) end
        return r, g, b
    end
    if index == 3 then return 0.35, 0.78, 0.50 end
    if index == 4 then return 0.90, 0.70, 0.20 end
    if type(index) == "number" and index >= 5 then
        if vote and vote.TransmogIndex and vote.TransmogIndex() == index then
            return 0.72, 0.56, 0.90
        end
        return 0.68, 0.72, 0.78
    end
    if index == 1 then return 0.48, 0.50, 0.54 end
    return 0.42, 0.44, 0.48
end

local function InsertLink(link)
    if type(link) ~= "string" or link == "" then return end
    if type(IsShiftKeyDown) ~= "function" or not IsShiftKeyDown() then return end
    local insert = _G.ChatEdit_InsertLink
    if type(insert) == "function" then insert(link) end
end

-- select(5, C_Item.GetItemInfoInstant) is the icon file id. The harness
-- leaves that return empty, so the question-mark icon stands in.
local function IconFile(link)
    if link and C_Item and C_Item.GetItemInfoInstant then
        local file = select(5, C_Item.GetItemInfoInstant(link))
        if type(file) == "number" then return file end
    end
    return 134400
end

local function WidgetChild(owner, key, globalName)
    local child = owner and owner[key]
    if type(child) == "table" or type(child) == "userdata" then return child end
    local global = globalName and _G[globalName]
    if type(global) == "table" or type(global) == "userdata" then return global end
    return nil
end

local function ChromeReady()
    local windows = KART.LCWindows
    local ui = UI()
    return ui and ui.CreateScrollArea and windows
        and windows.CreateBadge and windows.CreateItemIcon and windows.Dress
end

-- ===== Widgets =====

local function PaintBackdrop(widget, r, g, b, a)
    local ui = UI()
    if ui and ui.SetPixelBackdrop and not widget.kartBackdrop then
        ui:SetPixelBackdrop(widget, PIXEL)
        widget.kartBackdrop = true
    end
    if widget.SetBackdropColor then widget:SetBackdropColor(r, g, b, a) end
    if widget.SetBackdropBorderColor then
        widget:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
    end
end

local function Anchor(widget, point, rel, relPoint, x, y)
    widget:ClearAllPoints()
    widget:SetPoint(point, rel, relPoint, x or 0, y or 0)
end

local function MakeBadge(parent)
    local windows = KART.LCWindows
    if windows and windows.CreateBadge then return windows.CreateBadge(parent) end
    local badge = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    badge:SetHeight(20)
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge.text:SetPoint("CENTER")
    local ui = UI()
    if ui and ui.RegisterLabel then ui:RegisterLabel(badge.text) end
    function badge:SetBadge(text, r, g, b, bgAlpha)
        self.text:SetText(text or "")
        local w = (self.text.GetStringWidth and self.text:GetStringWidth() or 0) + 16
        if w < 20 then w = 20 end
        self:SetSize(w, 20)
        PaintBackdrop(self, r or 0.08, g or 0.08, b or 0.09, bgAlpha or 0.9)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(r or 0.45, g or 0.45, b or 0.45, 1)
        end
    end
    return badge
end

local function MakeIcon(parent, size)
    local windows = KART.LCWindows
    if windows and windows.CreateItemIcon then
        return windows.CreateItemIcon(parent, size)
    end
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(size, size)
    btn.tex = btn:CreateTexture(nil, "ARTWORK")
    btn.tex:SetAllPoints()
    local ka = KA()
    if ka and ka.CropSpellIcon then ka.CropSpellIcon(btn.tex) end
    btn.mark = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.mark:SetPoint("BOTTOMRIGHT", -1, 1)
    local ui = UI()
    if ui and ui.RegisterLabel then ui:RegisterLabel(btn.mark) end
    function btn:SetItem(link)
        self.link = link
        if self.tex and self.tex.SetTexture then self.tex:SetTexture(IconFile(link)) end
    end
    function btn:SetMark(text)
        if self.mark then self.mark:SetText(text or "") end
    end
    btn:SetScript("OnEnter", function(self)
        if type(self.link) ~= "string" or self.link == "" then return end
        if not GameTooltip or not GameTooltip.SetHyperlink then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", function(self)
        InsertLink(self.link)
    end)
    return btn
end

local function AttachScrollBar(scroll, name)
    local bar = WidgetChild(scroll, "ScrollBar", name .. "ScrollBar")
    local thumb
    local ui = UI()
    if bar and ui and ui.StripScrollbarTextures then
        thumb = ui:StripScrollbarTextures(scroll)
    end
    if not bar then
        bar = CreateFrame("Frame", name .. "ScrollBar", scroll)
        bar:SetWidth(14)
        thumb = bar:CreateTexture(nil, "ARTWORK")
        thumb:SetSize(6, 28)
        thumb:SetPoint("TOP", bar, "TOP", 0, -2)
        function bar:GetThumbTexture() return thumb end
        scroll.ScrollBar = bar
    end
    if thumb and ui and ui.RegisterAccentTexture then ui:RegisterAccentTexture(thumb, 0.6) end
    return bar
end

local function MakeScroll(parent, name)
    local ui = UI()
    if ui and ui.CreateScrollArea then
        return ui:CreateScrollArea(parent, name, {
            trackWidth = 14, thumbWidth = 6, thumbHeight = 28, alpha = 0.6,
        })
    end
    local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", nil, scroll)
    scroll:SetScrollChild(child)
    local bar = AttachScrollBar(scroll, name)
    function scroll:UpdateScrollVisibility(contentHeight)
        local h = contentHeight or 0
        if h < 1 then h = 1 end
        child:SetHeight(h)
        if not bar then return end
        Anchor(bar, "TOPRIGHT", self, "TOPRIGHT", 0, 0)
        bar:SetSize(14, math.max(self:GetHeight() or 0, 1))
        if not self:IsShown() or h <= (self:GetHeight() or 0) then
            bar:Hide()
        else
            bar:Show()
        end
    end
    return scroll, child, bar
end

local function ApplyTitle()
    if not title then return end
    local state = State()
    local text = Text("LC_PANEL_TITLE")
    if type(state) == "table" and state.test then
        local key = frame.minimized and "LC_PANEL_TEST_MIN" or "LC_PANEL_TEST"
        text = text .. " " .. Text(key)
    end
    title:SetText(text)
end

local function ToggleMin()
    if not frame then return end
    frame.minimized = not frame.minimized
    Settings().lcPanelMin = frame.minimized and true or false
    Panel.Refresh()
end

local function PlaceSaved()
    local pos = Settings().lcPanelPos
    local ka = KA()
    frame:ClearAllPoints()
    if type(pos) == "table" and ka and ka.IsSavedPosOnScreen
        and ka.IsSavedPosOnScreen(pos.x, pos.y) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
        return
    end
    frame:SetPoint("TOPLEFT", UIParent, "CENTER", -182, 352)
end

local function RememberEscape()
    if KART.RegisterEscapeFrame then
        KART.RegisterEscapeFrame(frame)
        return
    end
    if type(UISpecialFrames) ~= "table" then return end
    for i = 1, #UISpecialFrames do
        if UISpecialFrames[i] == "KART_LCPanel" then return end
    end
    table.insert(UISpecialFrames, "KART_LCPanel")
end

local function DressLocal()
    local ui = UI()
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        self.dragged = true
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetLeft(), self:GetTop()
        if type(x) == "number" and type(y) == "number" then
            Settings().lcPanelPos = { x = x, y = y }
        end
    end)
    frame:SetScript("OnMouseUp", function(self)
        local dragged = self.dragged
        self.dragged = false
        if dragged or not self.minimized then return end
        ToggleMin()
    end)
    if ui and ui.ApplyPopupArtwork then ui:ApplyPopupArtwork(frame) end
    if ui and ui.RegisterStrataFrame then ui:RegisterStrataFrame(frame) end
    if ui and ui.AddShowFade then ui:AddShowFade(frame) end
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(frame, PIXEL)
        frame:SetBackdropColor(0.06, 0.06, 0.07, 0.94)
        frame:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
    end
    title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if ui and ui.RegisterLabel then ui:RegisterLabel(title) end
    frame.title = title
    closeBtn = ui:CreateHeaderIconButton(frame, "×", function() frame:Hide() end)
    frame.closeBtn = closeBtn
    minBtn = ui:CreateHeaderIconButton(frame, "–", ToggleMin)
    frame.minBtn = minBtn
    minBtn:HookScript("OnEnter", function(self)
        if not GameTooltip or not GameTooltip.SetText then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local key = frame.minimized and "LC_TIP_RESTORE" or "LC_TIP_MIN"
        GameTooltip:SetText(Text(key))
        GameTooltip:Show()
    end)
    minBtn:HookScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    headerLine = ui:CreateHeaderLine(frame, -34)
    frame.headerLine = headerLine
    RememberEscape()
    PlaceSaved()
end

local function EnsurePopup()
    if StaticPopupDialogs and StaticPopupDialogs[POPUP] then return end
    local ui = UI()
    local def = {
        text = Text("LC_PANEL_END_ASK"),
        button1 = ACCEPT,
        button2 = CANCEL,
        OnAccept = function()
            BroadcastEnd()
            Panel.Refresh()
        end,
    }
    if ui and ui.RegisterStaticPopup then
        ui:RegisterStaticPopup(POPUP, def)
        return
    end
    StaticPopupDialogs[POPUP] = def
end

-- ===== Rows =====

local function PaintSelect(widget, on)
    local r, g, b = Accent()
    if on then
        local alpha = widget.hot and 0.40 or 0.24
        widget:SetBackdropColor(r, g, b, alpha)
        widget:SetBackdropBorderColor(r, g, b, 1)
        if widget.bar then
            if widget.bar.SetColorTexture then widget.bar:SetColorTexture(r, g, b, 1) end
            widget.bar:Show()
        end
        return
    end
    if widget.bar then widget.bar:Hide() end
    if widget.stripe then
        local ui = UI()
        if ui and ui.GetRowStripeColor then
            local sr, sg, sb = ui:GetRowStripeColor()
            widget:SetBackdropColor(sr, sg, sb, 0.35)
        end
    else
        widget:SetBackdropColor(0.06, 0.06, 0.07, 0.9)
    end
    widget:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
end

local function BindColumns(btn)
    local cols = {}
    local ui = UI()
    for i = 1, #COLS do
        local col = COLS[i]
        if col.key ~= "mine" then
            local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetJustifyH(col.align)
            fs:SetWordWrap(false)
            fs:SetWidth(col.w)
            fs:SetPoint("TOPLEFT", btn, "TOPLEFT", COL_X[col.key], -2)
            if ui and ui.RegisterLabel then ui:RegisterLabel(fs) end
            cols[col.key] = fs
        end
    end
    local hold = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hold:SetWidth(40)
    hold:Hide()
    if ui and ui.RegisterLabel then ui:RegisterLabel(hold) end
    cols.hold = hold
    btn.cols = cols
    btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.label:SetText("")
    if ui and ui.RegisterLabel then ui:RegisterLabel(btn.label) end
end

local function PaintGear(btn, links)
    local cols = btn.cols
    local known = {}
    for i = 1, #links do
        local ilvl = ItemLevel(links[i])
        if ilvl then known[#known + 1] = tostring(ilvl) end
    end
    if #known > 0 then
        cols.gear:SetText(table.concat(known, " "))
    elseif #links > 0 then
        cols.gear:SetText(table.concat(links, " "))
    else
        cols.gear:SetText(Text("LC_DASH"))
    end
    for i = 1, 2 do
        local icon = btn.gearIcons[i]
        local link = links[i]
        if type(link) == "string" then
            icon:SetItem(link)
            icon:Show()
            Anchor(icon, "TOPLEFT", btn, "TOPLEFT", COL_X.gear + (i - 1) * 22, -3)
        else
            icon:Hide()
        end
    end
end

local function PaintFacts(btn, state, dropKey, guid)
    local cols = btn.cols
    local tier = TierNumber(state, guid)
    cols.tier:SetText(tier and (tostring(tier) .. "/5") or Text("LC_DASH"))
    cols.tier:SetTextColor(0.62, 0.64, 0.68)
    local lot = LotNumber(state, dropKey, guid)
    cols.lot:SetText(lot and tostring(lot) or "")
    cols.lot:SetTextColor(0.62, 0.64, 0.68)
    local names = VoteNames(state, dropKey, guid)
    cols.vote:SetText(tostring(#names))
    cols.vote.who = table.concat(names, " ")
    if #names > 0 then
        local vr, vg, vb = Accent()
        cols.vote:SetTextColor(vr, vg, vb)
    else
        cols.vote:SetTextColor(0.62, 0.64, 0.68)
    end
    cols.hold:SetText(HoldText(state, dropKey, guid))
end

local function PaintMine(btn, state, dropKey, guid)
    local open = state and not state.closed
    if not (InCouncil(state) and open) then
        btn.mine:Hide()
        return
    end
    btn.mine:Show()
    local me = UnitGUID("player")
    local by = state.ballots and state.ballots[dropKey]
    local row = by and me and by[me]
    local on = type(row) == "table" and row.candidate == guid
    btn.mine.text:SetText(on and "✓" or "+")
    if btn.mine.PaintChip then btn.mine:PaintChip(on) end
end

local function PaintRow(btn, state, dropKey, guid)
    local answers = state and state.answers and state.answers[dropKey]
    local mine = answers and answers[guid]
    local raw = mine and mine.note
    if type(raw) ~= "string" then raw = "" end
    btn.fullNote = raw
    btn.label:SetText("")
    local cols = btn.cols
    local award = AwardOf(state, dropKey)
    local won = type(award) == "table" and award.winnerGUID == guid
    local name = Person(guid)
    if won then name = "|cff59bf59✓|r " .. name end
    cols.name:SetText(name)
    local nr, ng, nb = ClassColor(guid)
    cols.name:SetTextColor(nr, ng, nb)
    local index = mine and mine.index
    local word = AnswerWord(state, index)
    if word == "" then word = Text("LC_PANEL_WAITING") end
    cols.answer:SetText(word)
    local ar, ag, ab = AnswerColor(index)
    cols.answer:SetTextColor(ar, ag, ab)
    local note = CutNote(raw)
    if note == "" then note = Text("LC_DASH") end
    cols.note:SetText(note)
    PaintGear(btn, GearLinks(state, dropKey, guid))
    PaintFacts(btn, state, dropKey, guid)
    PaintMine(btn, state, dropKey, guid)
end

local function OpenRowMenu(row)
    local state = State()
    if not state or state.closed then return end
    if not (AmWriter(state) or InCouncil(state)) then return end
    if not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        local answers = state.answers and state.answers[row.dropKey]
        local mine = answers and answers[row.guid]
        local word = AnswerWord(state, mine and mine.index)
        local awarded = AwardOf(state, row.dropKey) and true or false
        if InCouncil(state) then
            root:CreateButton(Text("LC_MENU_VOTE"), function()
                Panel.Select(row.dropKey, row.guid)
                SendBallot()
                Panel.Refresh()
            end)
        end
        -- "Award as…" stays out. The stored reason is the candidate's answer.
        if not awarded then
            local awardLabel = Text("LC_BTN_AWARD")
            if word ~= "" then
                awardLabel = string.format(Text("LC_MENU_AWARD"), word)
            end
            root:CreateButton(awardLabel, function()
                Panel.Select(row.dropKey, row.guid)
                AskSelected()
            end)
            return
        end
        root:CreateButton(string.format(Text("LC_MENU_CORRECT"), Person(row.guid)), function()
            Panel.Select(row.dropKey, row.guid)
            Correct()
            Panel.Refresh()
        end)
        root:CreateButton(Text("LC_MENU_TAKE"), function()
            Panel.Select(row.dropKey, row.guid)
            TakeBack()
            Panel.Refresh()
        end)
    end)
end

local function TakeRow(i)
    local btn = rowPool[i]
    if btn then return btn end
    btn = CreateFrame("Button", nil, scrollChild, "BackdropTemplate")
    btn:SetSize(592, 26)
    PaintBackdrop(btn, 0.06, 0.06, 0.07, 0.9)
    btn.bar = btn:CreateTexture(nil, "ARTWORK")
    btn.bar:SetWidth(2)
    btn.bar:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    btn.bar:Hide()
    BindColumns(btn)
    btn.gearIcons = { MakeIcon(btn, 20), MakeIcon(btn, 20) }
    btn.mine = UI():CreateToggleChip(btn, "")
    btn.mine:SetSize(36, 20)
    Anchor(btn.mine, "TOPLEFT", btn, "TOPLEFT", COL_X.mine + 5, -3)
    btn.mine:SetScript("OnClick", function()
        Panel.Select(btn.dropKey, btn.guid)
        SendBallot()
        Panel.Refresh()
    end)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", function(self, mouse)
        if mouse == "RightButton" then
            OpenRowMenu(self)
            return
        end
        Panel.Select(self.dropKey, self.guid)
        Panel.Refresh()
    end)
    btn:SetScript("OnEnter", function(self)
        self.hot = true
        PaintSelect(self, self.picked)
    end)
    btn:SetScript("OnLeave", function(self)
        self.hot = false
        PaintSelect(self, self.picked)
    end)
    -- The note is a hook so the row's own enter only recolors.
    -- HookScript is ScriptRegion.lua:117. GameTooltip:SetOwner is GameTooltip.lua:171.
    -- GameTooltip:SetText is GameTooltip.lua:190.
    btn:HookScript("OnEnter", function(self)
        if type(self.fullNote) ~= "string" or self.fullNote == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.fullNote)
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    btn:Hide()
    rowPool[i] = btn
    return btn
end

local function TakeHand(i)
    local btn = handPool[i]
    if btn then return btn end
    btn = UI():CreateModernButton(frame, "")
    btn.label = btn.text
    btn:SetSize(120, 24)
    btn:Hide()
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
    btn = CreateFrame("Button", nil, dropChild, "BackdropTemplate")
    btn:SetSize(162, 46)
    PaintBackdrop(btn, 0.06, 0.06, 0.07, 0.9)
    btn.bar = btn:CreateTexture(nil, "ARTWORK")
    btn.bar:SetWidth(3)
    btn.bar:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    btn.bar:Hide()
    btn.icon = MakeIcon(btn, 32)
    Anchor(btn.icon, "LEFT", btn, "LEFT", 8, 0)
    local ui = UI()
    btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.label:SetJustifyH("LEFT")
    btn.label:SetWordWrap(false)
    btn.label:SetWidth(110)
    btn.label:SetPoint("TOPLEFT", btn.icon, "TOPRIGHT", 6, -2)
    btn.status = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.status:SetJustifyH("LEFT")
    btn.status:SetWordWrap(false)
    btn.status:SetWidth(110)
    btn.status:SetPoint("TOPLEFT", btn.label, "BOTTOMLEFT", 0, -2)
    if ui and ui.RegisterLabel then
        ui:RegisterLabel(btn.label)
        ui:RegisterLabel(btn.status)
    end
    btn:SetScript("OnClick", function(self)
        InsertLink(self.itemLink)
        Panel.Select(self.dropKey)
        Panel.Refresh()
    end)
    btn:SetScript("OnEnter", function(self)
        self.hot = true
        PaintSelect(self, self.picked)
    end)
    btn:SetScript("OnLeave", function(self)
        self.hot = false
        PaintSelect(self, self.picked)
    end)
    btn:Hide()
    dropPool[i] = btn
    return btn
end

local function HideRest(pool, shown)
    for i = shown + 1, #pool do
        pool[i]:Hide()
    end
end

local function CopyMarks(state, keys)
    local counts, seen, marks = {}, {}, {}
    local drops = state and state.drops or {}
    for i = 1, #keys do
        local drop = drops[keys[i]]
        local id = type(drop) == "table" and drop.itemID or nil
        if type(id) == "number" then counts[id] = (counts[id] or 0) + 1 end
    end
    for i = 1, #keys do
        local drop = drops[keys[i]]
        local id = type(drop) == "table" and drop.itemID or nil
        if type(id) == "number" and (counts[id] or 0) > 1 then
            seen[id] = (seen[id] or 0) + 1
            marks[keys[i]] = "#" .. tostring(seen[id])
        end
    end
    return marks
end

local function DropStatus(state, dropKey)
    local award = AwardOf(state, dropKey)
    if type(award) == "table" and type(award.winnerGUID) == "string" then
        return "✓ " .. Person(award.winnerGUID)
    end
    return Text("LC_PANEL_OPEN") .. " · " .. string.format(Text("LC_PANEL_ANSWERS"), DropAnswerCount(state, dropKey))
end

-- Slot name, item level, holder, clock. A missing piece is a dash, never a guess.
local function MetaLine(state, dropKey)
    local bits = {}
    local drop = state and state.drops and state.drops[dropKey]
    local equip
    if drop and C_Item and C_Item.GetItemInfoInstant then
        equip = select(4, C_Item.GetItemInfoInstant(drop.itemID or drop.link or ""))
    end
    if type(equip) == "string" and equip ~= "" then
        local global = _G[equip]
        bits[#bits + 1] = type(global) == "string" and global or equip
    else
        bits[#bits + 1] = Text("LC_DASH")
    end
    local ilvl = ItemLevel(ItemOf(state, dropKey))
    bits[#bits + 1] = ilvl and ("ilvl " .. tostring(ilvl)) or Text("LC_DASH")
    if LCSession and LCSession.Held then
        local held = LCSession.Held(state, dropKey)
        if type(held) == "table" and type(held.playerGUID) == "string" then
            bits[#bits + 1] = string.format(Text("LC_PANEL_HOLDER"), Person(held.playerGUID))
            if type(held.deadline) == "number" then
                local now = GetServerTime()
                local trade = KART.LCTrade
                local shown
                if type(now) == "number" and trade and trade.FormatLeft then
                    shown = trade.FormatLeft(held.deadline - now)
                end
                if type(shown) == "string" and shown ~= "" then
                    bits[#bits + 1] = string.format(Text("LC_PANEL_LEFT"), shown)
                end
            end
        end
    end
    return table.concat(bits, " · ")
end

local function HeadStatus(state, dropKey)
    local award = AwardOf(state, dropKey)
    if type(award) == "table" and type(award.winnerGUID) == "string" then
        local reason = award.reason
        local name = Person(award.winnerGUID)
        if type(reason) == "string" and reason ~= "" then
            return string.format(Text("LC_PANEL_AWARDED_WHY"), name, reason), KART.SUCCESS
        end
        return string.format(Text("LC_PANEL_AWARDED"), name), KART.SUCCESS
    end
    return Text("LC_PANEL_OPEN"), nil
end

local function PaintDrops(state)
    dropByKey = {}
    local keys = DropKeys(state)
    local marks = CopyMarks(state, keys)
    for i = 1, #keys do
        local key = keys[i]
        local btn = TakeDrop(i)
        btn.dropKey = key
        dropByKey[key] = btn
        local link = ItemOf(state, key)
        btn.itemLink = link
        btn.label:SetText(link)
        btn.status:SetText(DropStatus(state, key))
        btn.icon:SetItem(link)
        btn.icon:SetMark(marks[key] or "")
        btn.picked = pick and pick.dropKey == key or false
        btn.stripe = false
        PaintSelect(btn, btn.picked)
        btn:Show()
    end
    HideRest(dropPool, #keys)
    return keys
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
        btn.stripe = (i % 2 == 0)
        rowByGuid[guid] = btn
        PaintRow(btn, state, dropKey, guid)
        btn.picked = pick and pick.dropKey == dropKey and pick.winnerGUID == guid or false
        PaintSelect(btn, btn.picked)
        btn:Show()
    end
    HideRest(rowPool, #raid)
    return #raid
end

local function PaintHands(state)
    handByGuid = {}
    local list = {}
    local raid = state and state.raid or {}
    local me = UnitGUID("player")
    for guid in pairs(raid) do
        if guid ~= me then list[#list + 1] = guid end
    end
    table.sort(list)
    for i = 1, #list do
        local guid = list[i]
        local btn = TakeHand(i)
        btn.guid = guid
        handByGuid[guid] = btn
        btn.label:SetText(Text("LC_BTN_HAND") .. " " .. Person(guid))
        btn:Hide()
    end
    HideRest(handPool, #list)
end

local function PenTargets(state)
    local council, rest = {}, {}
    local raid = state and state.raid or {}
    local me = UnitGUID("player")
    for guid in pairs(raid) do
        if guid ~= me then
            if LC and LC.InSessionCouncil and LC.InSessionCouncil(guid, state) then
                council[#council + 1] = guid
            else
                rest[#rest + 1] = guid
            end
        end
    end
    local function byName(a, b)
        local na, nb = Person(a), Person(b)
        if na ~= nb then return na < nb end
        return a < b
    end
    table.sort(council, byName)
    table.sort(rest, byName)
    for i = 1, #rest do council[#council + 1] = rest[i] end
    return council
end

local function OpenPenMenu(owner)
    local state = State()
    if not AmWriter(state) or not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local list = PenTargets(state)
        for i = 1, #list do
            local guid = list[i]
            root:CreateButton(Person(guid), function()
                Panel.Hand(guid)
                Panel.Refresh()
            end)
        end
    end)
end

local function PaintPen(state)
    local name = Person(state and state.writer)
    local label = string.format(Text("LC_PANEL_PEN"), name)
    penBtn.label:SetText(label .. " ▾")
    penBadge:SetBadge(label, 0.20, 0.22, 0.26, 0.9)
    local writer = AmWriter(state)
    local live = state and not frame.minimized
    if writer and state and not state.closed and live then
        penBtn:Show()
        penBadge:Hide()
    elseif state and live then
        penBtn:Hide()
        penBadge:Show()
    else
        penBtn:Hide()
        penBadge:Hide()
    end
end

local function PaintProgress(state, keys)
    local n, total = 0, #keys
    for i = 1, total do
        if AwardOf(state, keys[i]) then n = n + 1 end
    end
    local key = frame.minimized and "LC_PANEL_PROGRESS_SHORT" or "LC_PANEL_PROGRESS"
    progressBadge:SetBadge(string.format(Text(key), n, total), 0.20, 0.22, 0.26, 0.9)
    if not state then progressBadge:Hide() else progressBadge:Show() end
end

local function ApplyHint(state, open, writer, council)
    hintKind = nil
    if not state then
        hintKind = "empty"
        hint:SetText(Text("LC_PANEL_EMPTY"))
    elseif not open then
        hintKind = "ended"
        hint:SetText(Text("LC_PANEL_ENDED"))
    elseif not writer and not council then
        hintKind = "view"
        hint:SetText(Text("LC_PANEL_VIEW"))
    end
    if hintKind and not frame.minimized then hint:Show() else hint:Hide() end
end

local function ApplyButtons(state)
    local open = state and not state.closed and true or false
    local writer = AmWriter(state)
    local council = InCouncil(state)
    local ask = open and (writer or council)
    if open and council then ballotBtn:Show() else ballotBtn:Hide() end
    if ask then
        awardBtn:Show()
        correctBtn:Show()
        takeBtn:Show()
    else
        awardBtn:Hide()
        correctBtn:Hide()
        takeBtn:Hide()
    end
    if writer then endBtn:Show() else endBtn:Hide() end
    ballotBtn.label:SetText(Text("LC_BTN_BALLOT"))
    awardBtn.label:SetText(Text("LC_BTN_AWARD"))
    correctBtn.label:SetText(Text("LC_BTN_CORRECT"))
    takeBtn.label:SetText(Text("LC_BTN_TAKEBACK"))
    endBtn.label:SetText(Text("LC_BTN_END"))
    SyncButtons(state)
    ApplyHint(state, open, writer, council)
end

local function PaintHeaders()
    for i = 1, #COLS do
        local col = COLS[i]
        local btn = headByKey[col.key]
        local label = Text(col.label)
        if col.sort and col.key == sortKey then
            label = label .. (sortDir < 0 and " ▼" or " ▲")
        end
        btn.label:SetText(label)
    end
end

local function PaintHead(state, dropKey)
    if type(dropKey) ~= "string" then
        dropHeadName:SetText("")
        dropHeadMeta:SetText("")
        dropHeadStatus:Hide()
        dropHeadIcon:Hide()
        return
    end
    local link = ItemOf(state, dropKey)
    dropHeadName:SetText(link)
    dropHeadMeta:SetText(MetaLine(state, dropKey))
    dropHeadIcon:SetItem(link)
    dropHeadIcon:Show()
    local text, color = HeadStatus(state, dropKey)
    local r, g, b = 0.35, 0.55, 0.85
    if type(color) == "table" then r, g, b = color[1], color[2], color[3] end
    dropHeadStatus:SetBadge(text, r, g, b, 0.35)
    dropHeadStatus:Show()
end

-- ===== Layout =====
-- UpdateStyles calls Layout, not Refresh. Move what is already showing.
-- Do not paint the cells again.

local function RelayoutRows(m)
    local n = 0
    for i = 1, #rowPool do
        local btn = rowPool[i]
        if btn:IsShown() then
            n = n + 1
            Anchor(btn, "TOPLEFT", scrollChild, "TOPLEFT", 0, -(n - 1) * m.rowH)
            btn:SetSize(592, m.rowH)
            if btn.bar then btn.bar:SetHeight(m.rowH) end
        end
    end
    scrollChild:SetWidth(592)
    local content = n * m.rowH
    if content < 1 then content = 1 end
    if tableScroll.UpdateScrollVisibility then
        tableScroll:UpdateScrollVisibility(content)
    else
        scrollChild:SetHeight(content)
    end
end

local function RelayoutDrops(m)
    local n = 0
    local step = m.dropRowH + 4
    for i = 1, #dropPool do
        local btn = dropPool[i]
        if btn:IsShown() then
            n = n + 1
            Anchor(btn, "TOPLEFT", dropChild, "TOPLEFT", 0, -(n - 1) * step)
            btn:SetSize(162, m.dropRowH)
            if btn.bar then btn.bar:SetHeight(m.dropRowH) end
        end
    end
    dropChild:SetWidth(162)
    local content = n * step
    if content < 1 then content = 1 end
    if dropScroll.UpdateScrollVisibility then
        dropScroll:UpdateScrollVisibility(content)
    else
        dropChild:SetHeight(content)
    end
end

local function PlaceHeader(m)
    ApplyTitle()
    Anchor(title, "LEFT", frame, "TOPLEFT", 14, -m.headerH / 2)
    Anchor(closeBtn, "TOPRIGHT", frame, "TOPRIGHT", -6, -4)
    closeBtn:SetSize(26, 26)
    Anchor(minBtn, "RIGHT", closeBtn, "LEFT", -2, 0)
    minBtn:SetSize(26, 26)
    if minBtn.text then minBtn.text:SetText(frame.minimized and "+" or "–") end
    local penAnchor = minBtn
    if penBtn:IsShown() then
        penBtn:SetHeight(m.btnH)
        local ui = UI()
        if ui and ui.FitButtonToLabel then ui:FitButtonToLabel(penBtn, 28) end
        local w = penBtn:GetWidth() or 120
        if w < 120 then w = 120 end
        if w > 200 then w = 200 end
        penBtn:SetWidth(w)
        Anchor(penBtn, "RIGHT", minBtn, "LEFT", -8, 0)
        penAnchor = penBtn
    elseif penBadge:IsShown() then
        Anchor(penBadge, "RIGHT", minBtn, "LEFT", -8, 0)
        penAnchor = penBadge
    end
    if progressBadge:IsShown() then
        Anchor(progressBadge, "RIGHT", penAnchor, "LEFT", -8, 0)
    end
end

local function HideBody()
    dropRail:Hide()
    dropHead:Hide()
    tableCard:Hide()
    tableScroll:Hide()
    actionDiv:Hide()
    hint:Hide()
    headerLine:Hide()
    penBtn:Hide()
    penBadge:Hide()
    ballotBtn:Hide()
    awardBtn:Hide()
    correctBtn:Hide()
    takeBtn:Hide()
    endBtn:Hide()
end

local function PlaceMin(m)
    frame:SetSize(m.minW, m.headerH)
    HideBody()
    PlaceHeader(m)
    if progressBadge:IsShown() then
        Anchor(progressBadge, "RIGHT", minBtn, "LEFT", -8, 0)
    end
end

local function PlaceActions(m)
    local ui = UI()
    local x = 12
    local buttons = { ballotBtn, awardBtn, correctBtn, takeBtn }
    for i = 1, #buttons do
        local btn = buttons[i]
        btn:SetHeight(m.btnH)
        if btn:IsShown() then
            if ui and ui.FitButtonToLabel then ui:FitButtonToLabel(btn, 20) end
            Anchor(btn, "BOTTOMLEFT", frame, "BOTTOMLEFT", x, 8)
            x = x + (btn:GetWidth() or 0) + 8
        end
    end
    endBtn:SetHeight(m.btnH)
    if endBtn:IsShown() then
        if ui and ui.FitButtonToLabel then ui:FitButtonToLabel(endBtn, 20) end
        Anchor(endBtn, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 8)
    end
    actionDiv:Show()
    Anchor(actionDiv, "BOTTOMLEFT", frame, "BOTTOMLEFT", 12, m.actionBarH)
    actionDiv:SetSize(m.panelW - 24, 1)
end

local function PlaceColumns(m)
    local x = 8
    for i = 1, #COLS do
        local col = COLS[i]
        local btn = headByKey[col.key]
        Anchor(btn, "TOPLEFT", tableHead, "TOPLEFT", x, 0)
        btn:SetSize(col.w, m.tableHeadH)
        x = x + col.w
    end
end

local function PlaceNormal(m)
    frame:SetSize(m.panelW, m.panelH)
    PlaceHeader(m)
    headerLine:Show()
    headerLine:ClearAllPoints()
    headerLine:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -m.headerH)
    headerLine:SetSize(m.panelW - 24, 1)
    local top = m.headerH + 10
    local railH = m.panelH - top - m.actionBarH - 10
    if railH < 1 then railH = 1 end
    dropRail:Show()
    Anchor(dropRail, "TOPLEFT", frame, "TOPLEFT", 12, -top)
    dropRail:SetSize(188, railH)
    Anchor(dropRailTitle, "TOPLEFT", dropRail, "TOPLEFT", 8, -6)
    dropRailTitle:SetSize(172, m.lineH)
    local titleH = 6 + m.lineH + 4
    dropScroll:Show()
    Anchor(dropScroll, "TOPLEFT", dropRail, "TOPLEFT", 4, -titleH)
    dropScroll:SetSize(180, math.max(railH - titleH - 4, 1))
    dropHead:Show()
    Anchor(dropHead, "TOPLEFT", dropRail, "TOPRIGHT", 10, 0)
    dropHead:SetSize(618, m.dropHeadH)
    Anchor(dropHeadIcon, "LEFT", dropHead, "LEFT", 10, 0)
    dropHeadIcon:SetSize(36, 36)
    Anchor(dropHeadStatus, "RIGHT", dropHead, "RIGHT", -10, 0)
    Anchor(dropHeadName, "TOPLEFT", dropHeadIcon, "TOPRIGHT", 10, -2)
    dropHeadName:SetSize(340, m.lineH)
    Anchor(dropHeadMeta, "TOPLEFT", dropHeadName, "BOTTOMLEFT", 0, -3)
    dropHeadMeta:SetSize(340, m.subH)
    local tableH = railH - m.dropHeadH - 8
    if tableH < 1 then tableH = 1 end
    tableCard:Show()
    Anchor(tableCard, "TOPLEFT", dropHead, "BOTTOMLEFT", 0, -8)
    tableCard:SetSize(618, tableH)
    Anchor(tableHead, "TOPLEFT", tableCard, "TOPLEFT", 0, 0)
    tableHead:SetSize(618, m.tableHeadH)
    PlaceColumns(m)
    tableScroll:Show()
    Anchor(tableScroll, "TOPLEFT", tableCard, "TOPLEFT", 8, -m.tableHeadH)
    tableScroll:SetSize(606, math.max(tableH - m.tableHeadH - 4, 1))
    PlaceActions(m)
    if hintKind then
        hint:Show()
        if hintKind == "empty" then
            Anchor(hint, "TOPLEFT", tableCard, "TOPLEFT", 12, -m.tableHeadH - 8)
        else
            Anchor(hint, "BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 12)
        end
        hint:SetSize(600, m.lineH)
    end
end

function Panel.Layout(token)
    Panel.token = token
    Panel.layouts = (Panel.layouts or 0) + 1
    if not frame then return end
    local m = Metrics()
    if frame.minimized then
        PlaceMin(m)
    else
        PlaceNormal(m)
    end
    RelayoutDrops(m)
    RelayoutRows(m)
end

-- ===== Build =====

local function ToggleSort(key)
    if sortKey == key then
        sortDir = -sortDir
    else
        sortKey = key
        if key == "vote" or key == "lot" or key == "tier" or key == "gear" then
            sortDir = -1
        else
            sortDir = 1
        end
    end
    Panel.Refresh()
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "KART_LCPanel", UIParent, "BackdropTemplate")
    frame:SetSize(840, 560)
    frame.minimized = Settings().lcPanelMin and true or false
    if ChromeReady() then
        KART.LCWindows.Dress(frame, {
            titleKey = "LC_PANEL_TITLE",
            posKey = "lcPanelPos",
            minKey = "lcPanelMin",
            minWidth13 = 300,
            minWidth20 = 360,
            width = 840,
            anchor = { -182, 352 },
            escape = true,
        })
        title = frame.title
        closeBtn = frame.closeBtn
        minBtn = frame.minBtn
        headerLine = frame.headerLine
    else
        DressLocal()
    end
    local ui = UI()
    measure = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    measure:SetText("Ag")
    if ui and ui.RegisterLabel then ui:RegisterLabel(measure) end
    measure:Hide()
    body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if ui and ui.RegisterLabel then ui:RegisterLabel(body) end
    body:Hide()
    progressBadge = MakeBadge(frame)
    penBtn = ui:CreateModernButton(frame, "")
    penBtn.label = penBtn.text
    penBtn:SetScript("OnClick", function(self) OpenPenMenu(self) end)
    penBadge = MakeBadge(frame)
    penBtn:Hide()
    penBadge:Hide()
    dropRail = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    PaintBackdrop(dropRail, 0.06, 0.06, 0.07, 0.90)
    dropRailTitle = dropRail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropRailTitle:SetJustifyH("LEFT")
    dropRailTitle:SetTextColor(0.62, 0.64, 0.68)
    if ui and ui.RegisterLabel then ui:RegisterLabel(dropRailTitle) end
    dropScroll, dropChild = MakeScroll(dropRail, "KART_LCPanelDrops")
    dropHead = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    PaintBackdrop(dropHead, 0.08, 0.08, 0.09, 0.92)
    dropHeadIcon = MakeIcon(dropHead, 36)
    dropHeadName = dropHead:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropHeadName:SetJustifyH("LEFT")
    dropHeadName:SetWordWrap(false)
    dropHeadMeta = dropHead:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropHeadMeta:SetJustifyH("LEFT")
    dropHeadMeta:SetWordWrap(false)
    dropHeadMeta:SetTextColor(0.62, 0.64, 0.68)
    if ui and ui.RegisterLabel then
        ui:RegisterLabel(dropHeadName)
        ui:RegisterLabel(dropHeadMeta)
    end
    dropHeadStatus = MakeBadge(dropHead)
    tableCard = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    PaintBackdrop(tableCard, 0.06, 0.06, 0.07, 0.90)
    tableHead = CreateFrame("Frame", nil, tableCard, "BackdropTemplate")
    PaintBackdrop(tableHead, 0.05, 0.05, 0.06, 0.95)
    for i = 1, #COLS do
        local col = COLS[i]
        local btn = CreateFrame("Button", nil, tableHead)
        btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        btn.label:SetAllPoints()
        btn.label:SetJustifyH(col.align)
        btn.label:SetTextColor(0.62, 0.64, 0.68)
        if ui and ui.RegisterLabel then ui:RegisterLabel(btn.label) end
        if col.sort then
            btn:SetScript("OnClick", function() ToggleSort(col.key) end)
        end
        headByKey[col.key] = btn
    end
    tableScroll, scrollChild = MakeScroll(tableCard, "KART_LCPanelScroll")
    actionDiv = frame:CreateTexture(nil, "ARTWORK")
    actionDiv:SetColorTexture(0.20, 0.20, 0.24, 1)
    hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(0.62, 0.64, 0.68)
    if ui and ui.RegisterLabel then ui:RegisterLabel(hint) end
    hint:Hide()
    local function action(parentText, handler, width)
        local btn = ui:CreateModernButton(frame, parentText)
        btn.label = btn.text
        btn:SetSize(width, 24)
        btn:SetScript("OnClick", handler)
        return btn
    end
    ballotBtn = action(Text("LC_BTN_BALLOT"), function()
        SendBallot()
        Panel.Refresh()
    end, 120)
    awardBtn = action(Text("LC_BTN_AWARD"), AskSelected, 120)
    correctBtn = action(Text("LC_BTN_CORRECT"), function()
        Correct()
        Panel.Refresh()
    end, 120)
    takeBtn = action(Text("LC_BTN_TAKEBACK"), function()
        TakeBack()
        Panel.Refresh()
    end, 140)
    endBtn = action(Text("LC_BTN_END"), OnEndClick, 160)
    local danger = KART.DANGER or { 0.85, 0.30, 0.30 }
    endBtn:HookScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(danger[1], danger[2], danger[3], 1)
        end
    end)
    frame.dropRail = dropRail
    frame.dropHead = dropHead
    frame.tableCard = tableCard
    frame.tableScroll = tableScroll
    frame.actionDiv = actionDiv
    if ui and ui.RegisterLocaleRefresher then
        ui:RegisterLocaleRefresher(function()
            if frame and frame:IsShown() then Panel.Refresh() end
        end)
    end
    EnsurePopup()
    frame:Hide()
end

function Panel.Refresh()
    if not frame then return end
    local state = State()
    EnsurePick(state)
    if body then body:SetText(BodyLine(state)) end
    local keys = PaintDrops(state)
    dropRailTitle:SetText(string.format(Text("LC_PANEL_DROPS"), #keys))
    PaintHead(state, pick and pick.dropKey)
    PaintCandidates(state, pick and pick.dropKey)
    PaintHands(state)
    PaintPen(state)
    PaintProgress(state, keys)
    PaintHeaders()
    ApplyButtons(state)
    Panel.Layout(Panel.token or 0)
end

function Panel.BodyText()
    return body and body:GetText() or nil
end

function Panel.AwardedText()
    return AwardedLine(State())
end

function Panel.AwardButton() return awardBtn end
function Panel.EndButton() return endBtn end
function Panel.BallotButton() return ballotBtn end
function Panel.CorrectButton() return correctBtn end
function Panel.TakeButton() return takeBtn end
function Panel.PenButton() return penBtn end
function Panel.MinButton() return minBtn end
function Panel.CloseButton() return closeBtn end

function Panel.HandButton(guid)
    return handByGuid[guid]
end

function Panel.CandidateRow(guid)
    return rowByGuid[guid]
end

function Panel.ScrollFrame()
    return tableScroll
end

function Panel.ScrollChild()
    return scrollChild
end

function Panel.DropButton(dropKey)
    return dropByKey[dropKey]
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
