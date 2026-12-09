-- Council window. Its own frame, not a MainFrame tab. It reads answers,
-- ballots, loadouts and lots. An award click asks state.writer. End session
-- and the pen click are the writer's. Neither one starts a takeover timer,
-- and neither one changes who holds the items.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCPanel = KART.LCPanel or {}
local Panel = KART.LCPanel
local LC = KART.LC
local LCSession = KART.LCSession

local frame, title, body, awardBtn, endBtn
local handPool = {}
local handByGuid = {}
local pick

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
    if type(dropKey) ~= "string" or type(winnerGUID) ~= "string" then
        pick = nil
        return
    end
    pick = { dropKey = dropKey, winnerGUID = winnerGUID }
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

local function BodyLine(state)
    local view = Panel.View()
    local n = 0
    for _ in pairs(view.answers) do n = n + 1 end
    local lot = "no"
    if type(view.lots) == "table" then lot = "yes" end
    local gear = 0
    for _ in pairs(view.loadouts) do gear = gear + 1 end
    local ballots = 0
    for _ in pairs(view.ballots) do ballots = ballots + 1 end
    local writer = state and state.writer or ""
    return Text("LC_PANEL_TITLE") .. " " .. tostring(n) .. " " .. lot
        .. " " .. tostring(gear) .. " " .. tostring(ballots) .. " " .. Plain(writer)
end

function Panel.Refresh()
    if not frame then return end
    local state = State()
    body:SetText(BodyLine(state))
    local writer = AmWriter(state)
    if state and not state.closed then awardBtn:Enable() else awardBtn:Disable() end
    if writer then endBtn:Enable() else endBtn:Disable() end
    awardBtn.label:SetText(Text("LC_BTN_AWARD"))
    endBtn.label:SetText(Text("LC_BTN_END"))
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
            btn.label:SetText(Text("LC_BTN_HAND") .. " " .. Plain(guid))
            if writer then btn:Show() else btn:Hide() end
        end
    end
    for i = shown + 1, #handPool do
        handPool[i]:Hide()
    end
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
    y = Place(body, y, LineHeight(body, base))
    y = Place(awardBtn, y, LineHeight(awardBtn.label, base))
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
