-- Council window. Its own frame, not a MainFrame tab. It reads answers,
-- ballots, loadouts and lots. A row shows the item link and a character's
-- name. An award click asks state.writer. End session and the pen click are
-- the writer's. A council member who holds the pen can correct or take an
-- award back. Anyone else in the council can vote, and that click sends
-- neither. Neither button starts a takeover timer, and neither one changes
-- who holds the items.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCPanel = KART.LCPanel or {}
local Panel = KART.LCPanel
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, body, awarded, awardBtn, endBtn
local ballotBtn, correctBtn, takeBtn
local handPool = {}
local handByGuid = {}
local dropPool = {}
local dropByKey = {}
local pick

local function Text(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

local function On()
    return KART_Settings and KART_Settings.kartCouncilActive == true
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
    if type(winnerGUID) ~= "string" then
        pick = { dropKey = dropKey, winnerGUID = pick and pick.winnerGUID }
        return
    end
    pick = { dropKey = dropKey, winnerGUID = winnerGUID }
end

function Panel.Selected()
    if not pick then return nil end
    return pick.dropKey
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

local function TakeHand(i)
    local btn = handPool[i]
    if btn then return btn end
    btn = KART.UI:CreateModernButton(frame, "")
    btn.label = btn.text
    btn:SetSize(360, 18)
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
    btn = KART.UI:CreateModernButton(frame, "")
    btn.label = btn.text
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

-- The pen and the session list both have to match. A council member who
-- does not hold the pen gets no request kind: the click stops here.
local function WriterAct()
    if not On() or not LC or not LC.Broadcast then return nil end
    if LC.OnClick then LC.OnClick() end
    local state = State()
    if not AmWriter(state) or not InCouncil(state) then return nil end
    if not pick or type(pick.dropKey) ~= "string" then return nil end
    return state
end

local function OrderedBase(state, kind)
    return {
        kind = kind,
        logNo = (state.logNo or 0) + 1,
        generation = state.generation,
        sessionId = state.sessionId,
        dropKey = pick.dropKey,
    }
end

local function TakeBack()
    local state = WriterAct()
    if not state then return false end
    return LC.Broadcast(OrderedBase(state, "CL_TAKEN_BACK")) == true
end

local function Correct()
    local state = WriterAct()
    if not state or type(pick.winnerGUID) ~= "string" then return false end
    local ev = OrderedBase(state, "CL_CORRECTED")
    ev.winnerGUID = pick.winnerGUID
    return LC.Broadcast(ev) == true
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

local function PaintDrops(state)
    dropByKey = {}
    local list = DropKeys(state)
    for i = 1, #list do
        local key = list[i]
        local btn = TakeDrop(i)
        btn.dropKey = key
        dropByKey[key] = btn
        btn.label:SetText(ItemOf(state, key))
        btn:Show()
    end
    for i = #list + 1, #dropPool do
        dropPool[i]:Hide()
    end
end

local function PaintHands(state, writer)
    handByGuid = {}
    local list = RaidList(state)
    local shown = 0
    local me = UnitGUID("player")
    for i = 1, #list do
        local guid = list[i]
        if guid ~= me then
            shown = shown + 1
            local btn = TakeHand(shown)
            btn.guid = guid
            handByGuid[guid] = btn
            btn.label:SetText(Text("LC_BTN_HAND") .. " " .. Person(guid))
            if writer then btn:Show() else btn:Hide() end
        end
    end
    for i = shown + 1, #handPool do
        handPool[i]:Hide()
    end
end

local function ShowCouncilActions(council, open)
    if council and open then
        ballotBtn:Show()
        correctBtn:Show()
        takeBtn:Show()
        return
    end
    ballotBtn:Hide()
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
    if open then awardBtn:Enable() else awardBtn:Disable() end
    if writer then endBtn:Enable() else endBtn:Disable() end
    awardBtn.label:SetText(Text("LC_BTN_AWARD"))
    endBtn.label:SetText(Text("LC_BTN_END"))
    ballotBtn.label:SetText(Text("LC_BTN_BALLOT"))
    correctBtn.label:SetText(Text("LC_BTN_CORRECT"))
    takeBtn.label:SetText(Text("LC_BTN_TAKEBACK"))
    ShowCouncilActions(InCouncil(state), open)
    PaintDrops(state)
    PaintHands(state, writer)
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

function Panel.Layout(token)
    Panel.token = token
    if not frame then return end
    local y = 8
    local base = LineHeight(title, 12)
    y = Place(title, y, base)
    if awarded:IsShown() then y = Place(awarded, y, LineHeight(awarded, base)) end
    for i = 1, #dropPool do
        local dropBtn = dropPool[i]
        if dropBtn:IsShown() then y = Place(dropBtn, y, LineHeight(dropBtn.label, base)) end
    end
    y = Place(body, y, LineHeight(body, base))
    y = Place(awardBtn, y, LineHeight(awardBtn.label, base))
    if ballotBtn:IsShown() then y = Place(ballotBtn, y, LineHeight(ballotBtn.label, base)) end
    if correctBtn:IsShown() then y = Place(correctBtn, y, LineHeight(correctBtn.label, base)) end
    if takeBtn:IsShown() then y = Place(takeBtn, y, LineHeight(takeBtn.label, base)) end
    y = Place(endBtn, y, LineHeight(endBtn.label, base))
    for i = 1, #handPool do
        local btn = handPool[i]
        if btn:IsShown() then
            y = Place(btn, y, LineHeight(btn.label, base))
        end
    end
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
    if not (KART_Settings and KART_Settings.kartCouncilActive == true) then return end
    if KART.LCVote and KART.LCVote.Show then KART.LCVote.Show() end
    local lc = KART.LC
    local state = lc and lc.State and lc.State()
    local me = UnitGUID("player")
    if lc and lc.InSessionCouncil and lc.InSessionCouncil(me, state) then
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

-- The slash opens all three. Session open does not: the trade window stays put,
-- and the panel opens only for the session council.
function KART.LCWindows.Open()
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
        if text:lower() == "council" then KART.LCWindows.Open() end
    end
end
