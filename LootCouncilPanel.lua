-- Council panel. Its own frame, not a MainFrame tab. The left rail is the
-- drops. The right side is the selected drop and one row per raider. The pen
-- sits in the header. Award, correct, take-back, history and end sit on one bar.
-- History stays after the session ends. A test opens the preview, not the store.
-- A row click picks that person. Changing the drop clears the person.
-- The first open drop is selected when the current one is gone.
-- Correct and take-back are the writer's even off the session list, and a
-- council member's by the same ask. A ballot stays on that list.
-- End asks first when a drop is still open. Neither button starts a
-- takeover timer, and neither one changes who holds the items.
-- Escape and the close button hide the panel. They do not leave the bar,
-- and they do not write lcPanelMin. Only the minimize button does. A hide
-- while UIParent is hidden is the same hide. The vote window is separate:
-- its close still minimizes while an answer is missing.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCPanel = KART.LCPanel or {}
local Panel = KART.LCPanel
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, closeBtn, minBtn, headerLine, body
local progressBadge, penBtn, penBadge
local dropRail, dropRailTitle, dropScroll, dropChild
local dropHead, dropHeadIcon, dropHeadName, dropHeadMeta, dropHeadStatus
local tableCard, tableHead, tableScroll, scrollChild
local actionDiv, hint
local awardBtn, endBtn, ballotBtn, correctBtn, takeBtn, historyBtn
local headByKey = {}
local handPool, handByGuid = {}, {}
local rowPool, rowByGuid = {}, {}
local dropPool, dropByKey = {}, {}
local pick
local sortKey, sortDir = "answer", 1
local hintKind
local copyByKey = {}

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

-- Friz Quadrata has no check or dropdown glyph. The marks are texture escapes
-- from LCWindows.CheckIcon and LCWindows.DropArrow.
local function MarkSize()
    local windows = KART.LCWindows
    local m = windows and windows.Metrics and windows.Metrics()
    local h = type(m) == "table" and m.lineH
    if type(h) ~= "number" then return nil end
    return h
end

local function CheckMark()
    local windows = KART.LCWindows
    if windows and windows.CheckIcon then return windows.CheckIcon(MarkSize()) end
    return ""
end

local function DropMark()
    local windows = KART.LCWindows
    if windows and windows.DropArrow then return windows.DropArrow(MarkSize()) end
    return ""
end

-- Sort marks stay smaller than the line so Los, Tier and Votes still fit.
-- Down is DropArrow. Up is the matching scroll texture. Friz Quadrata has
-- neither triangle. UI-ChatIcon-ScrollUp-Up is Blizzard_Shared_StoreUITemplates.xml.
local UP_ARROW = "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up"

local function SortSize()
    local windows = KART.LCWindows
    local m = windows and windows.Metrics and windows.Metrics()
    local h = type(m) == "table" and m.lineH
    if type(h) ~= "number" then h = 12 end
    return math.max(10, h - 2)
end

local function IconText(path, size)
    local n = tonumber(size)
    if not n or n < 1 then n = 14 end
    n = math.floor(n)
    if n < 1 then n = 14 end
    return "|T" .. path .. ":" .. n .. "|t"
end

local function SortMark(down)
    local size = SortSize()
    local windows = KART.LCWindows
    if down and windows and windows.DropArrow then return windows.DropArrow(size) end
    if not down and windows and windows.UpArrow then return windows.UpArrow(size) end
    local path = UP_ARROW
    if down then path = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up" end
    return IconText(path, size)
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

-- The council, or with the allVote rule anyone the open event listed.
-- Open sessions only. Without a rule this is InCouncil on an open session.
local function CanVote(state)
    local me = UnitGUID("player")
    if not (LC and LC.MayVote and me) then return false end
    return LC.MayVote(state, me) == true
end

local function BallotHas(row, guid)
    return LCSession and LCSession.BallotHas and LCSession.BallotHas(row, guid) or false
end

local function MyBallot(state, dropKey)
    local me = UnitGUID("player")
    local by = state and state.ballots and state.ballots[dropKey]
    return by and me and by[me] or nil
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

-- The session's answer texts, as the vote window shows them.
local function AnswerLabels(state)
    local list
    local vote = KART.LCVote
    if vote and vote.Labels then
        list = vote.Labels()
    elseif LC and LC.ButtonsFromHash then
        list = LC.ButtonsFromHash(state and state.sheetHash)
    end
    if type(list) ~= "table" then return {} end
    return list
end

local function AnswerWord(state, index)
    if index == 1 then return Text("LC_BTN_PASS") end
    if type(index) ~= "number" or index < 2 then return "" end
    local list = AnswerLabels(state)
    local word = list[index - 1]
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
        if BallotHas(row, guid) then
            names[#names + 1] = { text = Person(voter), guid = voter }
        end
    end
    table.sort(names, function(a, b) return a.text < b.text end)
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

-- Bonus level first. GetItemInfo's fourth return is only the base level.
local function ItemLevel(link)
    if type(link) ~= "string" or link == "" or not C_Item then return nil end
    if C_Item.GetDetailedItemLevelInfo then
        local detailed = C_Item.GetDetailedItemLevelInfo(link)
        if type(detailed) == "number" then return detailed end
    end
    if not C_Item.GetItemInfo then return nil end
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

-- The enabled award button keeps the accent edge. A disabled one stays black.
local function PaintAwardEdge()
    if not awardBtn or not awardBtn.SetBackdropBorderColor then return end
    if awardBtn:IsEnabled() then
        local r, g, b = 1, 1, 1
        local ui = UI()
        if ui and ui.AccentColor then r, g, b = ui:AccentColor() end
        awardBtn:SetBackdropBorderColor(r, g, b, 1)
    else
        awardBtn:SetBackdropBorderColor(0, 0, 0, 1)
    end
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
    PaintAwardEdge()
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
    -- The menu can stay open while that person leaves.
    if state.test ~= true and not LC.InGroup(guid) then return false end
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

-- A click on a candidate who already has my vote takes it back; otherwise it
-- votes. One candidate travels as candidate, the ballot as before the rules.
-- The multiVote rule adds to the set, and any set of 0 or several is picks.
local function BallotFor(state, dropKey, guid)
    local row = MyBallot(state, dropKey)
    local had = LCSession.BallotPicks(row)
    if BallotHas(row, guid) then
        local left = {}
        for i = 1, #had do
            if had[i] ~= guid then left[#left + 1] = had[i] end
        end
        return nil, left
    end
    local rules = LC.RulesFromHash and LC.RulesFromHash(state.sheetHash) or {}
    if not rules.multiVote then return guid, nil end
    had[#had + 1] = guid
    return nil, had
end

local function SendBallot()
    if not On() or not pick or not LC or not LC.SendFree then return false end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    local me = UnitGUID("player")
    if not state or state.closed or not me or not CanVote(state) then return false end
    if type(pick.dropKey) ~= "string" or type(pick.winnerGUID) ~= "string" then return false end
    local candidate, picks = BallotFor(state, pick.dropKey, pick.winnerGUID)
    -- No vote left travels as cleared, not as an empty picks table.
    local cleared
    if picks and #picks == 0 then
        picks, cleared = nil, true
    end
    return LC.SendFree({
        kind = "CL_BALLOT",
        dropKey = pick.dropKey,
        candidate = candidate,
        picks = picks,
        cleared = cleared,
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

-- Award as: gives an open drop, or corrects an awarded one, with a fixed reason.
-- The writer checks the reason key again; an unknown one keeps the answer.
-- awarded is what the menu showed. An award that lands while the menu is open
-- makes this give fail like the plain Award, not turn into a correction.
local function AwardAs(why, awarded)
    local drop = AskedDrop()
    if not drop or type(pick.winnerGUID) ~= "string" then return false end
    local action = awarded and "correct" or nil
    return LC.AskAward(drop, pick.winnerGUID, action, why) == true
end

-- The next number for my own GUID on this person's answer row. senderNo on
-- the row is whoever arrived last; senderNos keeps each sender's own count.
local function NextAnswerNo(row, me)
    local n = 0
    if type(row) == "table" then
        local mine = type(row.senderNos) == "table" and row.senderNos[me]
        if type(mine) == "number" then
            n = mine
        elseif row.senderGUID == me and type(row.senderNo) == "number" then
            n = row.senderNo
        end
    end
    if n < 0 then n = 0 end
    return n + 1
end

-- A council member sets someone's answer. The note stays the raider's own.
-- TakeAnswer takes a sender other than the player only from the session list.
-- The raider can answer again later; the last arrival wins.
local function ChangeAnswer(dropKey, guid, index)
    if not On() or not LC or not LC.SendFree then return false end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    local me = UnitGUID("player")
    if not state or state.closed or not me or not InCouncil(state) then return false end
    -- SendFree keeps a restricted answer locally and sends nothing. For
    -- someone else's row that would be a change only this panel sees.
    local kasc = LibStub("KASC-1.0", true)
    if kasc and kasc.CommsRestricted and kasc.CommsRestricted() then return false end
    if type(dropKey) ~= "string" or not (state.drops and state.drops[dropKey]) then return false end
    if type(guid) ~= "string" or type(index) ~= "number" then return false end
    local by = state.answers and state.answers[dropKey]
    local current = by and by[guid]
    local note = type(current) == "table" and current.note or nil
    if type(note) ~= "string" or note == "" then note = nil end
    return LC.SendFree({
        kind = "CL_ANSWER",
        dropKey = dropKey,
        playerGUID = guid,
        senderGUID = me,
        senderNo = NextAnswerNo(current, me),
        index = index,
        note = note,
    }) == true
end

-- ===== Metrics =====
-- LCWindows measures a set font as size + 2. Content 13 is lineH 15.
-- The wide panel is the 20px step, when headerH reaches 40.

local function Metrics()
    local windows = KART.LCWindows
    local m = windows.Metrics()
    m.panelW = 840
    m.panelH = (m.headerH >= 40) and 600 or 560
    local minW = windows.MinWidth(frame, m)
    if type(minW) ~= "number" or minW < 1 then
        minW = (m.headerH >= 40) and 360 or 300
    end
    m.minW = minW
    return m
end

local function Accent()
    local ui = UI()
    if ui and ui.AccentColor then return ui:AccentColor() end
    return 1, 1, 1
end

local function ClassToken(guid)
    local kasc = LibStub("KASC-1.0", true)
    local id = kasc and kasc.Identity
    local unit = id and id.FindUnitForKey and id.FindUnitForKey(guid)
    if unit and UnitClass then
        local _, token = UnitClass(unit)
        if type(token) == "string" and token ~= "" then return token end
    end
    local test = KART.LCTest
    if test and test.ClassFile then
        local token = test.ClassFile(guid)
        if type(token) == "string" and token ~= "" then return token end
    end
    return nil
end

local function ClassColor(guid)
    local util = LibStub("KAUtil-1.0", true)
    if util and util.ClassColor then
        local r, g, b = util.ClassColor(ClassToken(guid))
        if r then return r, g, b end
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
    local windows = KART.LCWindows
    if windows and windows.ModifiedItemClick then
        windows.ModifiedItemClick(link)
        return
    end
    if type(link) ~= "string" or link == "" then return end
    if type(IsShiftKeyDown) ~= "function" or not IsShiftKeyDown() then return end
    if type(ChatEdit_InsertLink) == "function" then ChatEdit_InsertLink(link) end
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
    local badge = KART.LCWindows.CreateBadge(parent)
    badge.badgeH = KART.LCWindows.Metrics().badgeH
    return badge
end

local function PaintBadge(badge, text, r, g, b, a)
    if not badge then return end
    local m = KART.LCWindows.Metrics()
    badge.badgeH = m.badgeH
    badge._lcR, badge._lcG, badge._lcB = r, g, b
    badge._lcA = a or 0.22
    badge:SetBadge(text, r, g, b, badge._lcA)
end

local function FitBadge(badge, m)
    if not badge or not badge._lcR or not badge.SetBadge then return end
    badge.badgeH = m.badgeH
    local text = badge.text and badge.text.GetText and badge.text:GetText() or ""
    badge:SetBadge(text, badge._lcR, badge._lcG, badge._lcB, badge._lcA)
end

-- SetMark arrives with the next basis. Until then a corner string does the same job.
local function MakeIcon(parent, size)
    local icon = KART.LCWindows.CreateItemIcon(parent, size)
    if icon.SetMark then return icon end
    local mark = icon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mark:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
    mark:SetJustifyH("RIGHT")
    local ui = UI()
    if ui and ui.RegisterLabel then ui:RegisterLabel(mark) end
    function icon:SetMark(text)
        mark:SetText(text or "")
    end
    return icon
end

local function MakeScroll(parent, name)
    local scroll, child, thumb = UI():CreateScrollArea(parent, name, {
        trackWidth = 14, thumbWidth = 6, thumbHeight = 28, alpha = 0.6,
    })
    scroll._lcKind = "scroll"
    -- The scroll child is not placed by SetScrollChild. Without a point the
    -- rows have no rectangle, in the harness and on a real frame.
    child:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
    return scroll, child, thumb
end

local function Clip(fs)
    if not fs then return end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    fs._lcKind = "text"
end

local function Use(widget, on)
    if not widget then return end
    widget._lcLive = on and true or false
    if on then widget:Show() else widget:Hide() end
end

local function ShowLive(list)
    for i = 1, #list do
        local widget = list[i]
        if widget then
            if widget._lcLive then widget:Show() else widget:Hide() end
        end
    end
end

local function HideWidgets(list)
    for i = 1, #list do
        if list[i] then list[i]:Hide() end
    end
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

local function RememberEscape()
    if frame._lcEscape then return end
    if KART.RegisterEscapeFrame then
        frame._lcEscape = true
        KART.RegisterEscapeFrame(frame)
        return
    end
    if type(UISpecialFrames) ~= "table" then return end
    tInsertUnique(UISpecialFrames, "KART_LCPanel")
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
    if widget.won then
        local s = KART.SUCCESS or { 0.35, 0.75, 0.35 }
        widget:SetBackdropColor(s[1], s[2], s[3], 0.14)
        widget:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
        return
    end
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

local function BindTip(btn, fs, key)
    -- A FontString has no SetScript. The first candidate row would error
    -- with "attempt to call method 'SetScript' (a nil value)".
    local hit = CreateFrame("Frame", nil, btn)
    hit:SetAllPoints(fs)
    hit:EnableMouse(true)
    hit.tipKey = key
    hit:SetScript("OnEnter", function(self)
        btn.hot = true
        PaintSelect(btn, btn.picked)
        local lines = btn.tipLines and btn.tipLines[key]
        if type(lines) ~= "table" or #lines == 0 then return end
        if not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- GameTooltip:SetText is GameTooltip.lua:190. The last argument wraps.
        local function parts(line)
            if type(line) == "table" then
                return line.text or "", line.r or 1, line.g or 1, line.b or 1
            end
            return line, 1, 1, 1
        end
        local text, r, g, b = parts(lines[1])
        if GameTooltip.SetText then GameTooltip:SetText(text, r, g, b, nil, true) end
        if GameTooltip.AddLine then
            for i = 2, #lines do
                text, r, g, b = parts(lines[i])
                GameTooltip:AddLine(text, r, g, b, true)
            end
        end
        if GameTooltip.Show then GameTooltip:Show() end
    end)
    hit:SetScript("OnLeave", function()
        btn.hot = false
        PaintSelect(btn, btn.picked)
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    hit:SetScript("OnMouseUp", function(_, button)
        if btn.Click then btn:Click(button) end
    end)
end

local function BindColumns(btn)
    local cols = {}
    local ui = UI()
    for i = 1, #COLS do
        local col = COLS[i]
        if col.key ~= "mine" then
            local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetJustifyH(col.align)
            Clip(fs)
            fs:SetWidth(col.w - 8)
            fs:SetPoint("LEFT", btn, "LEFT", COL_X[col.key] + 4, 0)
            if ui and ui.RegisterLabel then ui:RegisterLabel(fs) end
            if col.key == "name" or col.key == "tier" or col.key == "vote"
                or col.key == "answer" then
                BindTip(btn, fs, col.key)
            end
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
    Clip(btn.label)
    -- The columns own the visible text. An unanchored label still counts as
    -- a widget and has no rectangle.
    btn.label:Hide()
    if ui and ui.RegisterLabel then ui:RegisterLabel(btn.label) end
end

-- Known levels become icon + ilvl pairs. An unknown link stays the raw text.
local function PaintGear(btn, links)
    btn.gearLinks = links
    btn.gearIlvl = {}
    local known = #links > 0
    for i = 1, #links do
        local ilvl = ItemLevel(links[i])
        if not ilvl then
            known = false
            break
        end
        btn.gearIlvl[i] = ilvl
    end
    btn.gearKnown = known
    for i = 1, 2 do
        local icon = btn.gearIcons[i]
        if icon and type(links[i]) == "string" then icon:SetItem(links[i]) end
        local level = btn.gearLevels and btn.gearLevels[i]
        if level and btn.gearIlvl[i] then level:SetText(tostring(btn.gearIlvl[i])) end
    end
    local cols = btn.cols
    if known then
        cols.gear:SetText("")
        return
    end
    if #links > 0 then
        cols.gear:SetText(table.concat(links, " "))
    else
        cols.gear:SetText(Text("LC_DASH"))
    end
end

local TIER_TIP = {
    { slot = 1, token = "INVTYPE_HEAD" },
    { slot = 3, token = "INVTYPE_SHOULDER" },
    { slot = 5, token = "INVTYPE_CHEST" },
    { slot = 7, token = "INVTYPE_LEGS" },
    { slot = 10, token = "INVTYPE_HAND" },
}

local function UnitOf(guid)
    local kasc = LibStub("KASC-1.0", true)
    local id = kasc and kasc.Identity
    if id and id.FindUnitForKey then return id.FindUnitForKey(guid) end
    return nil
end

-- GetSpecializationInfoByID is Wiki.lua:6650. The second return is the name.
-- A spec id is a number. Anything else is dropped. The name is masked
-- before a tooltip reads it. An empty or unreadable name stays off the tip.
local function SpecName(specID)
    if type(specID) ~= "number" then return nil end
    if type(GetSpecializationInfoByID) ~= "function" then return nil end
    local name = select(2, GetSpecializationInfoByID(specID))
    local util = LibStub("KAUtil-1.0", true)
    if not util or not util.ReadableString then return nil end
    name = util.ReadableString(name)
    if name == nil or name == "" then return nil end
    return name
end

local function NameLines(state, dropKey, guid)
    local lines = {}
    local load = state and state.loadouts and state.loadouts[guid]
    local specName = SpecName(type(load) == "table" and load.spec)
    if specName then lines[#lines + 1] = specName end
    local unit = UnitOf(guid)
    if unit and UnitClass then
        local className = UnitClass(unit)
        if type(className) == "string" and className ~= "" then
            lines[#lines + 1] = className
        end
    end
    local lot = LotNumber(state, dropKey, guid)
    if lot then lines[#lines + 1] = tostring(lot) end
    if #lines == 0 then return nil end
    return lines
end

local function TierLines(state, guid)
    local load = state and state.loadouts and state.loadouts[guid]
    local tier = type(load) == "table" and load.tier or nil
    local lines = {}
    for i = 1, #TIER_TIP do
        local row = TIER_TIP[i]
        local label = _G[row.token]
        if type(label) ~= "string" or label == "" then label = row.token end
        local link = type(tier) == "table" and tier[row.slot] or nil
        local shown = Text("LC_DASH")
        if type(link) == "string" and link ~= "" then
            local ilvl = ItemLevel(link)
            shown = ilvl and (tostring(ilvl)) or link
        end
        lines[#lines + 1] = label .. ": " .. shown
    end
    return lines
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
    local who = {}
    for i = 1, #names do
        local row = names[i]
        row.r, row.g, row.b = ClassColor(row.guid)
        who[i] = row.text
    end
    cols.vote:SetText(tostring(#names))
    cols.vote.names = names
    cols.vote.who = table.concat(who, " ")
    if #names > 0 then
        local vr, vg, vb = Accent()
        cols.vote:SetTextColor(vr, vg, vb)
    else
        cols.vote:SetTextColor(0.62, 0.64, 0.68)
    end
    cols.hold:SetText(HoldText(state, dropKey, guid))
end

local function PaintMine(btn, state, dropKey, guid)
    if not CanVote(state) then
        btn.mine:Hide()
        return
    end
    btn.mine:Show()
    local on = BallotHas(MyBallot(state, dropKey), guid)
    btn.mine.text:SetText(on and CheckMark() or "+")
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
    btn.won = won and true or false
    local name = Person(guid)
    if won then name = CheckMark() .. " " .. name end
    cols.name:SetText(name)
    local nr, ng, nb = ClassColor(guid)
    cols.name:SetTextColor(nr, ng, nb)
    local index = mine and mine.index
    local word = AnswerWord(state, index)
    if word == "" then word = Text("LC_PANEL_WAITING") end
    -- A council member set this answer. The star points at the tooltip.
    local setBy = type(mine) == "table" and type(mine.senderGUID) == "string"
        and mine.senderGUID ~= guid and mine.senderGUID or nil
    if setBy and word ~= "" then word = word .. "*" end
    cols.answer:SetText(word)
    local ar, ag, ab = AnswerColor(index)
    cols.answer:SetTextColor(ar, ag, ab)
    local note = CutNote(raw)
    if note == "" then note = Text("LC_DASH") end
    cols.note:SetText(note)
    PaintGear(btn, GearLinks(state, dropKey, guid))
    PaintFacts(btn, state, dropKey, guid)
    PaintMine(btn, state, dropKey, guid)
    local names = cols.vote.names
    btn.tipLines = {
        name = NameLines(state, dropKey, guid),
        tier = TierLines(state, guid),
        vote = (type(names) == "table" and #names > 0) and names or nil,
        answer = setBy and { string.format(Text("LC_PANEL_ANSWER_BY"), Person(setBy)) } or nil,
    }
end

-- Every entry below takes dropKey and guid frozen when the menu opened. The
-- row is a pooled button: an answer or ballot that arrives while the menu is
-- open repaints and re-sorts the rows, and row.guid then names someone else.

-- Change answer: the sheet's buttons in their order, then Pass when the vote
-- window offers it. The current answer is the selected radio.
-- SharedMenuDescriptionProxy:CreateRadio is SharedMenuDescriptionProxy.lua:52.
local function AddChangeAnswer(root, state, dropKey, guid)
    local sub = root:CreateButton(Text("LC_MENU_CHANGE_ANSWER"))
    local function current()
        local now = State()
        local by = now and now.answers and now.answers[dropKey]
        local mine = by and by[guid]
        return type(mine) == "table" and mine.index or nil
    end
    local function isSelected(index) return current() == index end
    local function setSelected(index)
        ChangeAnswer(dropKey, guid, index)
        Panel.Refresh()
    end
    local labels = AnswerLabels(state)
    for i = 1, #labels do
        local word = labels[i]
        if type(word) == "string" and word ~= "" then
            sub:CreateRadio(word, isSelected, setSelected, i + 1)
        end
    end
    local vote = KART.LCVote
    local pass = vote and vote.PassIndex and vote.PassIndex()
    if type(pass) == "number" then
        sub:CreateRadio(Text("LC_BTN_PASS"), isSelected, setSelected, pass)
    end
end

-- Award as: give the open drop, or correct the awarded one, with a fixed reason.
local function AddAwardAs(root, dropKey, guid, awarded)
    local list = LC and LC.AwardReasons and LC.AwardReasons() or {}
    if #list == 0 then return end
    local sub = root:CreateButton(Text(awarded and "LC_MENU_CORRECT_AS" or "LC_MENU_AWARD_AS"))
    for i = 1, #list do
        local why = list[i]
        sub:CreateButton(Text("LC_REASON_" .. string.upper(why)), function()
            Panel.Select(dropKey, guid)
            AwardAs(why, awarded)
            Panel.Refresh()
        end)
    end
end

-- Vote, or take the vote back when this candidate already has it.
local function AddBallotEntry(root, state, dropKey, guid)
    local key = BallotHas(MyBallot(state, dropKey), guid) and "LC_MENU_UNVOTE" or "LC_MENU_VOTE"
    root:CreateButton(Text(key), function()
        Panel.Select(dropKey, guid)
        SendBallot()
        Panel.Refresh()
    end)
end

-- A voter the allVote rule let in gets the vote and nothing else. Change
-- answer stays the council's, and the award entries the council's and the
-- writer's. Without a rule CanVote is InCouncil here: the menu is as before.
local function OpenRowMenu(row)
    local state = State()
    if not state or state.closed then return end
    local asks = AmWriter(state) or InCouncil(state)
    local votes = CanVote(state)
    if not (asks or votes) then return end
    if not MenuUtil or not MenuUtil.CreateContextMenu then return end
    local dropKey, guid = row.dropKey, row.guid
    if type(dropKey) ~= "string" or type(guid) ~= "string" then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        local answers = state.answers and state.answers[dropKey]
        local mine = answers and answers[guid]
        local word = AnswerWord(state, mine and mine.index)
        local awarded = AwardOf(state, dropKey) and true or false
        if votes then AddBallotEntry(root, state, dropKey, guid) end
        -- TakeAnswer accepts another sender only from the session list,
        -- so a writer outside the council does not get this entry.
        if InCouncil(state) then AddChangeAnswer(root, state, dropKey, guid) end
        if not asks then return end
        -- Award uses the candidate's answer as the reason. Award as picks a
        -- fixed one (Disenchant, Banking, Nothing) instead.
        if not awarded then
            local awardLabel = Text("LC_BTN_AWARD")
            if word ~= "" then
                awardLabel = string.format(Text("LC_MENU_AWARD"), word)
            end
            root:CreateButton(awardLabel, function()
                Panel.Select(dropKey, guid)
                AskSelected()
            end)
            AddAwardAs(root, dropKey, guid, false)
            return
        end
        root:CreateButton(string.format(Text("LC_MENU_CORRECT"), Person(guid)), function()
            Panel.Select(dropKey, guid)
            Correct()
            Panel.Refresh()
        end)
        AddAwardAs(root, dropKey, guid, true)
        root:CreateButton(Text("LC_MENU_TAKE"), function()
            Panel.Select(dropKey, guid)
            TakeBack()
            Panel.Refresh()
        end)
    end)
end

local function TakeRow(i)
    local btn = rowPool[i]
    if btn then return btn end
    btn = CreateFrame("Button", nil, scrollChild, "BackdropTemplate")
    btn._lcKind = "button"
    btn:SetSize(592, 26)
    PaintBackdrop(btn, 0.06, 0.06, 0.07, 0.9)
    btn.bar = btn:CreateTexture(nil, "ARTWORK")
    btn.bar:SetWidth(2)
    btn.bar:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    btn.bar:Hide()
    BindColumns(btn)
    local ui = UI()
    btn.gearIcons, btn.gearLevels = {}, {}
    for n = 1, 2 do
        local icon = MakeIcon(btn, 20)
        icon:Hide()
        btn.gearIcons[n] = icon
        local level = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        level:SetJustifyH("LEFT")
        Clip(level)
        level:SetTextColor(0.92, 0.92, 0.94)
        if ui and ui.RegisterLabel then ui:RegisterLabel(level) end
        level:Hide()
        btn.gearLevels[n] = level
    end
    btn.mine = ui:CreateToggleChip(btn, "")
    btn.mine._lcKind = "button"
    if btn.mine.text then btn.mine.text._lcKind = "text" end
    btn.mine:SetSize(36, 20)
    Anchor(btn.mine, "LEFT", btn, "LEFT", COL_X.mine + 5, 0)
    -- CreateToggleChip restores the idle color only when Refresh exists.
    btn.mine.Refresh = function(self)
        if self.PaintChip then self:PaintChip(self.chipOn) end
    end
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
    -- GameTooltip:SetText is GameTooltip.lua:190. AddLine is GameTooltip.lua:76.
    -- The title is the name. The note is white and wraps, so it stays in the tip.
    btn:HookScript("OnEnter", function(self)
        if type(self.fullNote) ~= "string" or self.fullNote == "" then return end
        if not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local name = Person(self.guid)
        if name == "" then name = " " end
        if GameTooltip.SetText then GameTooltip:SetText(name, 1, 1, 1) end
        if GameTooltip.AddLine then GameTooltip:AddLine((self.fullNote:gsub("|", "||")), 1, 1, 1, true) end
        if GameTooltip.Show then GameTooltip:Show() end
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
    btn._lcKind = "button"
    btn.label = btn.text
    if btn.text then btn.text._lcKind = "text" end
    btn:SetSize(120, 24)
    btn._lcLive = false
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
    btn._lcKind = "button"
    btn:SetSize(162, 46)
    PaintBackdrop(btn, 0.06, 0.06, 0.07, 0.9)
    btn.bar = btn:CreateTexture(nil, "ARTWORK")
    btn.bar:SetWidth(3)
    btn.bar:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    btn.bar:Hide()
    btn.icon = MakeIcon(btn, 32)
    Anchor(btn.icon, "LEFT", btn, "LEFT", 8, 0)
    -- The icon is its own button, so a click on it never reaches the row.
    -- Its own click already inserts through ModifiedItemClick. Selection
    -- uses the same chat-link key: that click inserts and does not select.
    -- Shift alone selects once the new click exists. Without it, shift
    -- still inserts and leaves the selection alone.
    btn.icon:HookScript("OnClick", function()
        local windows = KART.LCWindows
        local linked
        if windows and windows.ModifiedItemClick
            and type(IsModifiedClick) == "function"
            and type(HandleModifiedItemClick) == "function" then
            linked = IsModifiedClick("CHATLINK")
        elseif type(IsShiftKeyDown) == "function" then
            linked = IsShiftKeyDown()
        end
        if linked then return end
        Panel.Select(btn.dropKey)
        Panel.Refresh()
    end)
    local ui = UI()
    btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.label:SetJustifyH("LEFT")
    Clip(btn.label)
    btn.label:SetWidth(110)
    btn.label:SetPoint("TOPLEFT", btn, "TOPLEFT", 46, -8)
    btn.status = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.status:SetJustifyH("LEFT")
    Clip(btn.status)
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
        pool[i]._lcLive = false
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
        return CheckMark() .. " " .. Person(award.winnerGUID)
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
            reason = reason:gsub("|", "||")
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
        local award = AwardOf(state, key)
        if type(award) == "table" then
            local s = KART.SUCCESS or { 0.35, 0.75, 0.35 }
            btn.status:SetTextColor(s[1], s[2], s[3])
        else
            btn.status:SetTextColor(0.62, 0.64, 0.68)
        end
        btn.icon:SetItem(link)
        if btn.icon.SetMark then btn.icon:SetMark(marks[key] or "") end
        btn.picked = pick and pick.dropKey == key or false
        btn.stripe = false
        btn.won = false
        PaintSelect(btn, btn.picked)
        btn._lcLive = true
        btn:Show()
    end
    copyByKey = marks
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
        btn._lcLive = true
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
        btn._lcLive = false
        btn:Hide()
    end
    HideRest(handPool, #list)
end

-- The raid list is the one from the kill. Someone who has left since cannot
-- write, and nobody could take the lead back from them. The solo test's
-- raiders are not in a group.
local function PenGroups(state)
    local council, rest = {}, {}
    local raid = state and state.raid or {}
    local me = UnitGUID("player")
    for guid in pairs(raid) do
        if guid ~= me and (state.test == true or LC.InGroup(guid)) then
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
    return council, rest
end

local function AddPenButtons(root, list)
    for i = 1, #list do
        local guid = list[i]
        root:CreateButton(Person(guid), function()
            Panel.Hand(guid)
            Panel.Refresh()
        end)
    end
end

local function OpenPenMenu(owner)
    local state = State()
    if not AmWriter(state) or not MenuUtil or not MenuUtil.CreateContextMenu then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local council, rest = PenGroups(state)
        local split = #council > 0 and #rest > 0
        if split and root.CreateTitle then root:CreateTitle(Text("LC_MENU_COUNCIL")) end
        AddPenButtons(root, council)
        if split and root.CreateDivider then root:CreateDivider() end
        if split and root.CreateTitle then root:CreateTitle(Text("LC_MENU_RAID")) end
        AddPenButtons(root, rest)
    end)
end

local function PaintPen(state)
    local name = Person(state and state.writer)
    local label = string.format(Text("LC_PANEL_PEN"), name)
    penBtn.label:SetText(label .. " " .. DropMark())
    PaintBadge(penBadge, label, 0.35, 0.37, 0.42, 0.30)
    local writer = AmWriter(state)
    local open = state and not state.closed
    Use(penBtn, writer and open)
    Use(penBadge, state and not (writer and open))
end

local function PaintProgress(state, keys)
    local n, total = 0, #keys
    for i = 1, total do
        if AwardOf(state, keys[i]) then n = n + 1 end
    end
    local key = frame.minimized and "LC_PANEL_PROGRESS_SHORT" or "LC_PANEL_PROGRESS"
    local r, g, b, a = 0.35, 0.37, 0.42, 0.22
    if total > 0 and n == total then
        local s = KART.SUCCESS or { 0.35, 0.75, 0.35 }
        r, g, b, a = s[1], s[2], s[3], 0.22
    end
    PaintBadge(progressBadge, string.format(Text(key), n, total), r, g, b, a)
    Use(progressBadge, state and true)
end

local function ApplyHint(state, open, writer, council)
    -- A voter the allVote rule let in is not view-only.
    council = council or CanVote(state)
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
    Use(hint, hintKind ~= nil)
end

-- A running test must not open the stored history. PreviewRows is empty
-- until the test kit fills it, so the kit's opener does that and shows it.
local function OnHistoryClick()
    local test = KART.LCTest
    if test and test.Driving and test.Driving() and test.OpenPreview then
        test.OpenPreview()
        return
    end
    local lh = KART.LH
    if lh and lh.Toggle then lh.Toggle() end
end

local function ApplyButtons(state)
    local open = state and not state.closed and true or false
    local writer = AmWriter(state)
    local council = InCouncil(state)
    local ask = open and (writer or council)
    Use(ballotBtn, CanVote(state))
    Use(awardBtn, ask)
    Use(correctBtn, ask)
    Use(takeBtn, ask)
    Use(endBtn, writer)
    Use(historyBtn, true)
    local unvote = pick and BallotHas(MyBallot(state, pick.dropKey), pick.winnerGUID)
    ballotBtn.label:SetText(Text(unvote and "LC_BTN_UNVOTE" or "LC_BTN_BALLOT"))
    awardBtn.label:SetText(Text("LC_BTN_AWARD"))
    correctBtn.label:SetText(Text("LC_BTN_CORRECT"))
    takeBtn.label:SetText(Text("LC_BTN_TAKEBACK"))
    endBtn.label:SetText(Text("LC_BTN_END"))
    historyBtn.label:SetText(Text("LC_BTN_HISTORY"))
    historyBtn.tooltipText = Text("LC_TIP_HISTORY")
    SyncButtons(state)
    ApplyHint(state, open, writer, council)
end

-- A raider who only watches has no vote column. The writer outside the
-- council keeps the header, as before the rules.
local function WatchOnly(state)
    if type(state) ~= "table" or not state.sessionId or state.closed then return false end
    return not (AmWriter(state) or InCouncil(state) or CanVote(state))
end

local function PaintHeaders()
    local ar, ag, ab = Accent()
    local watching = WatchOnly(State())
    for i = 1, #COLS do
        local col = COLS[i]
        local btn = headByKey[col.key]
        local label = Text(col.label)
        if watching and col.key == "mine" then label = "" end
        local active = col.sort and col.key == sortKey
        if active then
            label = label .. " " .. SortMark(sortDir < 0)
            btn.label:SetTextColor(ar, ag, ab)
        else
            btn.label:SetTextColor(0.62, 0.64, 0.68)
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
    if dropHeadIcon.SetMark then dropHeadIcon:SetMark(copyByKey[dropKey] or "") end
    dropHeadIcon:Show()
    local text, color = HeadStatus(state, dropKey)
    local r, g, b = 0.35, 0.55, 0.85
    if type(color) == "table" then r, g, b = color[1], color[2], color[3] end
    PaintBadge(dropHeadStatus, text, r, g, b, 0.30)
    dropHeadStatus:Show()
end

-- ===== Layout =====
-- UpdateStyles calls Layout, not Refresh. Move what is already showing.
-- Paint the accent again from the fields the rows already store. A full
-- Refresh would rebuild the list.

local function PlaceGear(btn, m)
    local cols = btn.cols
    local known = btn.gearKnown and true or false
    for i = 1, 2 do
        local icon = btn.gearIcons[i]
        local level = btn.gearLevels[i]
        local ilvl = known and btn.gearIlvl[i]
        if ilvl and icon and level then
            local x = COL_X.gear + (i - 1) * 56
            icon:SetSize(20, 20)
            Anchor(icon, "LEFT", btn, "LEFT", x, 0)
            icon:Show()
            level:SetSize(32, m.lineH)
            Anchor(level, "LEFT", btn, "LEFT", x + 23, 0)
            level:Show()
        else
            if icon then icon:Hide() end
            if level then level:Hide() end
        end
    end
    if known then
        cols.gear:Hide()
        return
    end
    cols.gear:Show()
    cols.gear:SetSize(COL_W.gear - 8, m.lineH)
end

local function FitRow(btn, m)
    local cols = btn.cols
    for i = 1, #COLS do
        local col = COLS[i]
        local fs = cols[col.key]
        if fs then fs:SetSize(col.w - 8, m.lineH) end
    end
    local chip = btn.mine
    if chip then
        local sh = 12
        if chip.text and chip.text.GetStringHeight then sh = chip.text:GetStringHeight() end
        local h = math.max(20, sh + 6)
        if h > m.rowH - 2 then h = m.rowH - 2 end
        chip:SetSize(36, h)
    end
    PlaceGear(btn, m)
end

local function RelayoutRows(m)
    local n = 0
    for i = 1, #rowPool do
        local btn = rowPool[i]
        if btn:IsShown() then
            n = n + 1
            Anchor(btn, "TOPLEFT", scrollChild, "TOPLEFT", 0, -(n - 1) * m.rowH)
            btn:SetSize(592, m.rowH)
            if btn.bar then btn.bar:SetHeight(m.rowH) end
            FitRow(btn, m)
        end
    end
    scrollChild:SetWidth(592)
    local content = n * m.rowH
    if content < 1 then content = 1 end
    tableScroll:UpdateScrollVisibility(content)
end

local function PlaceDropText(btn, m)
    local block = m.lineH + 2 + m.subH
    local pad = (m.dropRowH - block) / 2
    if pad < 2 then pad = 2 end
    local textW = 162 - 46 - 6
    btn.label:SetSize(textW, m.lineH)
    Anchor(btn.label, "TOPLEFT", btn, "TOPLEFT", 46, -pad)
    btn.status:SetSize(textW, m.subH)
    Anchor(btn.status, "TOPLEFT", btn.label, "BOTTOMLEFT", 0, -2)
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
            PlaceDropText(btn, m)
        end
    end
    dropChild:SetWidth(162)
    local content = n * step
    if content < 1 then content = 1 end
    dropScroll:UpdateScrollVisibility(content)
end

local function FitAction(btn, m, pad)
    btn:SetHeight(m.btnH)
    btn:SetWidth(60)
    local ui = UI()
    if ui and ui.FitButtonToLabel then ui:FitButtonToLabel(btn, pad) end
    local w = btn:GetWidth() or 60
    if w > 200 then btn:SetWidth(200) end
    -- The label is centered and unsized, so its box stays the full string.
    -- Capping the button alone lets "Stift: Merrit" plus the arrow draw
    -- through the minimize glyph and the progress pill.
    local label = btn.label or btn.text
    if label then
        local inner = (btn:GetWidth() or 60) - 8
        if inner < 1 then inner = 1 end
        KART.LCWindows.FitText(label, inner, m.lineH)
    end
end

local function CapTitle(m, anchor)
    KART.LCWindows.CapTitle(title, anchor, 6, m.lineH, 0)
end

local function PlaceHeader(m)
    ApplyTitle()
    Clip(title)
    Anchor(title, "LEFT", frame, "TOPLEFT", 14, -m.headerH / 2)
    KART.LCWindows.PlaceHeaderButtons(frame, m.headerH)
    closeBtn:SetSize(26, 26)
    minBtn:SetSize(26, 26)
    if minBtn.text then minBtn.text:SetText(frame.minimized and "+" or "–") end
    minBtn.tooltipText = Text(frame.minimized and "LC_TIP_RESTORE" or "LC_TIP_MIN")
    if closeBtn then
        closeBtn.tooltipText = Text("BTN_CLOSE")
    end
    FitBadge(progressBadge, m)
    FitBadge(penBadge, m)
    local penAnchor = minBtn
    if penBtn:IsShown() then
        FitAction(penBtn, m, 28)
        Anchor(penBtn, "RIGHT", minBtn, "LEFT", -8, 0)
        penAnchor = penBtn
    elseif penBadge:IsShown() then
        Anchor(penBadge, "RIGHT", minBtn, "LEFT", -8, 0)
        penAnchor = penBadge
    end
    if progressBadge:IsShown() then
        Anchor(progressBadge, "RIGHT", penAnchor, "LEFT", -8, 0)
    end
    local capAnchor = progressBadge:IsShown() and progressBadge or penAnchor
    CapTitle(m, capAnchor)
end

local function HideBody()
    HideWidgets({
        dropRail, dropScroll, dropHead, tableCard, tableHead, tableScroll,
        actionDiv, hint, headerLine, penBtn, penBadge,
        ballotBtn, awardBtn, correctBtn, takeBtn, historyBtn, endBtn,
    })
    HideWidgets(rowPool)
    HideWidgets(dropPool)
end

local function FrameBorder(minimized)
    KART.LCWindows.PaintBorder(frame, minimized)
end

local function PlaceMin(m)
    frame:SetSize(m.minW, m.headerH)
    FrameBorder(true)
    HideBody()
    if progressBadge._lcLive then progressBadge:Show() end
    PlaceHeader(m)
    KART.LCWindows.SetEscape(frame, false)
end

local ACTION_GAP = 8
local ACTION_INSET = 12

local function ShownActions()
    local left, right = {}, {}
    local src = { ballotBtn, awardBtn, correctBtn, takeBtn }
    for i = 1, #src do
        if src[i]:IsShown() then left[#left + 1] = src[i] end
    end
    if historyBtn:IsShown() then right[#right + 1] = historyBtn end
    if endBtn:IsShown() then right[#right + 1] = endBtn end
    return left, right
end

local function RowWidth(list)
    local w = 0
    for i = 1, #list do w = w + (list[i]:GetWidth() or 0) end
    if #list > 1 then w = w + ACTION_GAP * (#list - 1) end
    return w
end

local function ShrinkRow(list, budget, m)
    if #list == 0 or RowWidth(list) <= budget then return end
    local gaps = ACTION_GAP * (#list - 1)
    local room = budget - gaps
    if room < #list then return end
    local each = math.floor(room / #list)
    if each < 1 then each = 1 end
    for i = 1, #list do
        local btn = list[i]
        if (btn:GetWidth() or 0) > each then
            btn:SetWidth(each)
            local label = btn.label or btn.text
            local inner = each - 8
            if inner < 1 then inner = 1 end
            KART.LCWindows.FitText(label, inner, m.lineH)
        end
    end
end

local function PlaceActions(m)
    local left, right = ShownActions()
    for i = 1, #left do FitAction(left[i], m, 20) end
    for i = 1, #right do FitAction(right[i], m, 20) end
    local inner = m.panelW - ACTION_INSET * 2
    local split = (#left > 0 and #right > 0) and ACTION_GAP or 0
    local leftBudget = inner - RowWidth(right) - split
    if leftBudget < 1 then leftBudget = 1 end
    ShrinkRow(left, leftBudget, m)
    local rightBudget = inner - RowWidth(left) - split
    if #left == 0 then rightBudget = inner end
    ShrinkRow(right, rightBudget, m)
    local x = ACTION_INSET
    for i = 1, #left do
        local btn = left[i]
        Anchor(btn, "BOTTOMLEFT", frame, "BOTTOMLEFT", x, 8)
        x = x + (btn:GetWidth() or 0) + ACTION_GAP
    end
    -- Right list is history then end, so the last one sits in the corner.
    local edge = ACTION_INSET
    for i = #right, 1, -1 do
        local btn = right[i]
        Anchor(btn, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -edge, 8)
        edge = edge + (btn:GetWidth() or 0) + ACTION_GAP
    end
    actionDiv:Show()
    Anchor(actionDiv, "BOTTOMLEFT", frame, "BOTTOMLEFT", 12, m.actionBarH)
    actionDiv:SetWidth(m.panelW - 24)
    UI():PinPixelLine(actionDiv)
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

local function PlaceDropHead(m)
    FitBadge(dropHeadStatus, m)
    Anchor(dropHeadIcon, "LEFT", dropHead, "LEFT", 10, 0)
    dropHeadIcon:SetSize(36, 36)
    Anchor(dropHeadStatus, "RIGHT", dropHead, "RIGHT", -10, 0)
    local statusW = dropHeadStatus:IsShown() and (dropHeadStatus:GetWidth() or 0) or 0
    local nameW = 618 - 10 - 36 - 10 - statusW - 20
    if nameW < 1 then nameW = 1 end
    dropHeadName:SetSize(nameW, m.lineH)
    Anchor(dropHeadName, "TOPLEFT", dropHeadIcon, "TOPRIGHT", 10, -2)
    dropHeadMeta:SetSize(nameW, m.subH)
    Anchor(dropHeadMeta, "TOPLEFT", dropHeadName, "BOTTOMLEFT", 0, -3)
end

local function RestoreBody()
    dropRail:Show()
    dropScroll:Show()
    dropHead:Show()
    tableCard:Show()
    tableHead:Show()
    tableScroll:Show()
    headerLine:Show()
    ShowLive({
        penBtn, penBadge, hint, progressBadge,
        ballotBtn, awardBtn, correctBtn, takeBtn, historyBtn, endBtn,
    })
    ShowLive(rowPool)
    ShowLive(dropPool)
end

local function PlaceHint(m)
    if not hint._lcLive then return end
    hint:Show()
    if hintKind == "empty" then
        Anchor(hint, "TOPLEFT", tableCard, "TOPLEFT", 12, -m.tableHeadH - 8)
    else
        Anchor(hint, "BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 12)
    end
    hint:SetSize(400, m.lineH)
end

local function PlaceNormal(m)
    frame:SetSize(m.panelW, m.panelH)
    FrameBorder(false)
    RestoreBody()
    PlaceHeader(m)
    KART.LCWindows.MoveHeaderLine(frame, m.headerH)
    local top = m.headerH + 10
    local railH = m.panelH - top - m.actionBarH - 10
    if railH < 1 then railH = 1 end
    Anchor(dropRail, "TOPLEFT", frame, "TOPLEFT", 12, -top)
    dropRail:SetSize(188, railH)
    Anchor(dropRailTitle, "TOPLEFT", dropRail, "TOPLEFT", 8, -6)
    dropRailTitle:SetSize(172, m.lineH)
    local titleH = 6 + m.lineH + 4
    Anchor(dropScroll, "TOPLEFT", dropRail, "TOPLEFT", 4, -titleH)
    dropScroll:SetSize(180, math.max(railH - titleH - 4, 1))
    Anchor(dropHead, "TOPLEFT", dropRail, "TOPRIGHT", 10, 0)
    dropHead:SetSize(618, m.dropHeadH)
    PlaceDropHead(m)
    local tableH = railH - m.dropHeadH - 8
    if tableH < 1 then tableH = 1 end
    Anchor(tableCard, "TOPLEFT", dropHead, "BOTTOMLEFT", 0, -8)
    tableCard:SetSize(618, tableH)
    Anchor(tableHead, "TOPLEFT", tableCard, "TOPLEFT", 0, 0)
    tableHead:SetSize(618, m.tableHeadH)
    PlaceColumns(m)
    Anchor(tableScroll, "TOPLEFT", tableCard, "TOPLEFT", 8, -m.tableHeadH)
    tableScroll:SetSize(606, math.max(tableH - m.tableHeadH - 4, 1))
    PlaceActions(m)
    PlaceHint(m)
    KART.LCWindows.SetEscape(frame, true)
end

local function RepaintAccent()
    local state = State()
    PaintHeaders()
    for i = 1, #rowPool do
        local btn = rowPool[i]
        if btn:IsShown() then
            PaintSelect(btn, btn.picked)
            if type(btn.guid) == "string" and type(btn.dropKey) == "string" then
                PaintFacts(btn, state, btn.dropKey, btn.guid)
                PaintMine(btn, state, btn.dropKey, btn.guid)
            end
        end
    end
    for i = 1, #dropPool do
        local btn = dropPool[i]
        if btn:IsShown() then PaintSelect(btn, btn.picked) end
    end
    PaintAwardEdge()
end

function Panel.Layout(token)
    Panel.token = token
    Panel.layouts = (Panel.layouts or 0) + 1
    if not frame then return end
    frame.minimized = KART.LCWindows.Minimized(frame)
    local m = Metrics()
    PaintProgress(State(), DropKeys(State()))
    if frame.minimized then
        PlaceMin(m)
    else
        PlaceNormal(m)
    end
    RelayoutDrops(m)
    RelayoutRows(m)
    RepaintAccent()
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

-- Escape hides through UISpecialFrames. The close button hides too.
-- Neither leaves the bar, and neither writes lcPanelMin. Only the
-- minimize button saves that. A hide while UIParent is hidden is the
-- same hide: no bar, no saved flag.
local function OnCloseClick()
    if not frame or not frame:IsShown() then return end
    frame:Hide()
end

local function AlignHead(label, btn, align, width)
    label:ClearAllPoints()
    if align == "RIGHT" then
        label:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    elseif align == "CENTER" then
        label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    else
        label:SetPoint("LEFT", btn, "LEFT", 4, 0)
    end
    label:SetWidth(width - 8)
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "KART_LCPanel", UIParent, "BackdropTemplate")
    frame:SetSize(840, 560)
    frame.minimized = Settings().lcPanelMin and true or false
    frame._lcMinKey = "lcPanelMin"
    frame._lcPosKey = "lcPanelPos"
    frame._lcDefX = -182
    frame._lcDefY = 352
    frame._lcMinW13 = 300
    frame._lcMinW20 = 360
    frame._lcWidth = 840
    frame._lcDesign = true
    frame._lcRelayout = function() Panel.Layout(Panel.token or 0) end
    KART.LCWindows.Dress(frame, {
        titleKey = "LC_PANEL_TITLE",
        posKey = "lcPanelPos",
        minKey = "lcPanelMin",
        minWidth13 = 300,
        minWidth20 = 360,
        width = 840,
        anchor = { x = -182, y = 352 },
        escape = true,
    })
    title = frame.title
    closeBtn = frame.closeBtn or frame.close
    minBtn = frame.minBtn
    headerLine = frame.headerLine
    Clip(title)
    RememberEscape()
    if closeBtn then
        closeBtn:SetScript("OnClick", OnCloseClick)
    end
    local ui = UI()
    body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if ui and ui.RegisterLabel then ui:RegisterLabel(body) end
    body:Hide()
    progressBadge = MakeBadge(frame)
    penBtn = ui:CreateModernButton(frame, "")
    penBtn.label = penBtn.text
    penBtn._lcKind = "button"
    if penBtn.text then penBtn.text._lcKind = "text" end
    penBtn:SetScript("OnClick", function(self) OpenPenMenu(self) end)
    penBadge = MakeBadge(frame)
    penBtn:Hide()
    penBadge:Hide()
    dropRail = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    PaintBackdrop(dropRail, 0.06, 0.06, 0.07, 0.90)
    dropRailTitle = dropRail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropRailTitle:SetJustifyH("LEFT")
    dropRailTitle:SetTextColor(0.62, 0.64, 0.68)
    Clip(dropRailTitle)
    if ui and ui.RegisterLabel then ui:RegisterLabel(dropRailTitle) end
    dropScroll, dropChild = MakeScroll(dropRail, "KART_LCPanelDrops")
    dropHead = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    PaintBackdrop(dropHead, 0.08, 0.08, 0.09, 0.92)
    dropHeadIcon = MakeIcon(dropHead, 36)
    dropHeadName = dropHead:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropHeadName:SetJustifyH("LEFT")
    dropHeadMeta = dropHead:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropHeadMeta:SetJustifyH("LEFT")
    dropHeadMeta:SetTextColor(0.62, 0.64, 0.68)
    Clip(dropHeadName)
    Clip(dropHeadMeta)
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
        btn._lcKind = "button"
        btn.label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        btn.label:SetJustifyH(col.align)
        btn.label:SetTextColor(0.62, 0.64, 0.68)
        AlignHead(btn.label, btn, col.align, col.w)
        Clip(btn.label)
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
    Clip(hint)
    if ui and ui.RegisterLabel then ui:RegisterLabel(hint) end
    hint:Hide()
    local function action(parentText, handler)
        local btn = ui:CreateModernButton(frame, parentText)
        btn.label = btn.text
        btn._lcKind = "button"
        if btn.text then btn.text._lcKind = "text" end
        btn:SetHeight(24)
        btn:SetScript("OnClick", handler)
        return btn
    end
    ballotBtn = action(Text("LC_BTN_BALLOT"), function()
        SendBallot()
        Panel.Refresh()
    end)
    awardBtn = action(Text("LC_BTN_AWARD"), AskSelected)
    correctBtn = action(Text("LC_BTN_CORRECT"), function()
        Correct()
        Panel.Refresh()
    end)
    takeBtn = action(Text("LC_BTN_TAKEBACK"), function()
        TakeBack()
        Panel.Refresh()
    end)
    endBtn = action(Text("LC_BTN_END"), OnEndClick)
    historyBtn = ui:LocaleButton(frame, "LC_BTN_HISTORY", "LC_TIP_HISTORY")
    historyBtn.label = historyBtn.text
    historyBtn._lcKind = "button"
    if historyBtn.text then historyBtn.text._lcKind = "text" end
    historyBtn:SetHeight(24)
    historyBtn:SetScript("OnClick", OnHistoryClick)
    local danger = KART.DANGER or { 0.85, 0.30, 0.30 }
    endBtn:HookScript("OnEnter", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(danger[1], danger[2], danger[3], 1)
        end
    end)
    endBtn:HookScript("OnLeave", function(self)
        if self.SetBackdropBorderColor then
            self:SetBackdropBorderColor(0, 0, 0, 1)
        end
    end)
    frame.dropRail = dropRail
    frame.dropHead = dropHead
    frame.dropHeadStatus = dropHeadStatus
    frame.dropScroll = dropScroll
    frame.tableCard = tableCard
    frame.tableScroll = tableScroll
    frame.actionDiv = actionDiv
    frame.progressBadge = progressBadge
    frame.penBtn = penBtn
    frame.penBadge = penBadge
    if ui and ui.RegisterLocaleRefresher then
        ui:RegisterLocaleRefresher(function()
            if frame and frame:IsShown() then Panel.Refresh() end
        end)
    end
    EnsurePopup()
    -- CreateFrame leaves the frame shown. This hide only parks it.
    frame:Hide()
end

function Panel.Refresh()
    if not frame then return end
    frame.minimized = KART.LCWindows.Minimized(frame)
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
function Panel.HistoryButton() return historyBtn end
function Panel.BallotButton() return ballotBtn end
function Panel.CorrectButton() return correctBtn end
function Panel.TakeButton() return takeBtn end
function Panel.PenButton() return penBtn end
function Panel.Window() return frame end
function Panel.MinButton() return minBtn end
function Panel.CloseButton() return closeBtn end

function Panel.HandButton(guid)
    return handByGuid[guid]
end

function Panel.HeaderButton(key)
    return headByKey[key]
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
    if not frame or not frame:IsShown() then return end
    frame:Hide()
end

function Panel.Show()
    Build()
    KART.LCWindows.PlaceDefault(frame)
    Panel.Refresh()
    frame:Show()
    if KART.LCWindows and KART.LCWindows.Layout then
        KART.LCWindows.Layout()
    else
        Panel.Layout(0)
    end
end

-- OnOpen, OnEnd, and RefreshShown are the dispatcher in LootCouncilWindows.
KART.LCWindows = KART.LCWindows or {}

-- With a session, the slash shows the panel to whom the session shows it, and
-- to the raid lead, who holds the items. With the allView rule off a raider
-- outside the council gets the vote and trade windows only (Max, 2026-12-24).
-- No session is the empty panel, as before.
local function SlashSeesPanel()
    local state = State()
    if type(state) ~= "table" or not state.sessionId then return true end
    local me = UnitGUID("player")
    if LC and LC.MayViewPanel and LC.MayViewPanel(state, me) then return true end
    return LC and LC.MayEditSheet and LC.MayEditSheet() == true or false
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
    if KART.LCPanel and KART.LCPanel.Show and SlashSeesPanel() then KART.LCPanel.Show() end
    if KART.LCTrade and KART.LCTrade.Show then KART.LCTrade.Show() end
end

function KART.LCWindows.Layout()
    local token = (KART.LCWindows.passes or 0) + 1
    KART.LCWindows.passes = token
    if KART.LCVote and KART.LCVote.Layout then KART.LCVote.Layout(token) end
    if KART.LCPanel and KART.LCPanel.Layout then KART.LCPanel.Layout(token) end
    if KART.LCTrade and KART.LCTrade.Layout then KART.LCTrade.Layout(token) end
    if KART.LH and KART.LH.Layout then KART.LH.Layout() end
    if KART.LCBags and KART.LCBags.Layout then KART.LCBags.Layout() end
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
        if lower == "probe" or lower:sub(1, 6) == "probe " then
            if KART.TradeProbe and KART.TradeProbe.Command and KART.TradeProbe.Command(lower) then
                return
            end
            if lower == "probe" and KART.LCProbe and KART.LCProbe.Run then KART.LCProbe.Run() end
            return
        end
        if lower == "loot" and KART.LCBags then
            KART.LCBags.Command()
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
