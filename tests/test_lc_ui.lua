-- Stufe 6b: the vote window, the council panel, and the trade window.
-- They draw the session log. No countdown and no TRADE_*.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"

local ENC = 3204
local GEAR_ENC = 3205
local AT = 5000
local TWIN = 249301
local OTHER = 249302
local GEAR_ITEM = 249303
local CLOCK = 120
local LINK = "|cff0070dd|Hitem:249301::::::::80:250::11:1:1:::::|h[Plate]|h|r"

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilVote.lua",
    "LootCouncilTier.lua",
    "LootCouncilPanel.lua",
    "LootHistoryRC.lua",
})
local sinja = sim.byName.Sinja
local corvin = sim.byName.Corvin

-- Escape names go through tInsertUnique / tDeleteItem. A second register
-- does not duplicate, and a drop removes every copy.
do
    local frame = CreateFrame("Frame", "KART_N7Escape", UIParent)
    local list = _G.UISpecialFrames
    local function copies(name)
        local n = 0
        for i = 1, #list do
            if list[i] == name then n = n + 1 end
        end
        return n
    end
    RaidSim.As(bramor, function()
        KARTTEST.tInsertUnique = 0
        KARTTEST.tDeleteItem = 0
        bramor.KART.LCWindows.SetEscape(frame, true)
        bramor.KART.LCWindows.SetEscape(frame, true)
        T.eq(copies("KART_N7Escape"), 1, "a second escape register does not duplicate")
        T.eq(KARTTEST.tInsertUnique >= 1, true, "escape register uses tInsertUnique")
        list[#list + 1] = "KART_N7Escape"
        T.eq(copies("KART_N7Escape"), 2, "the probe planted a second copy")
        bramor.KART.LCWindows.SetEscape(frame, false)
        KARTTEST.AdvanceTime(0)
        T.eq(copies("KART_N7Escape"), 0, "dropping escape removes every copy")
        T.eq(KARTTEST.tDeleteItem >= 1, true, "escape drop uses tDeleteItem")
    end)
end

-- MoveHeaderLine must not put a raw 1 back onto a pixel line.
do
    RaidSim.As(bramor, function()
        local saved = KARTTEST.uiScale
        KARTTEST.uiScale = 768 / 1440
        local frame = CreateFrame("Frame", nil, UIParent)
        bramor.KART.UI:CreateHeaderLine(frame, -10)
        bramor.KART.LCWindows.MoveHeaderLine(frame, 36)
        local h = frame.headerLine:GetHeight()
        T.eq(math.abs(h - 4 / 3) < 1e-6, true, "moving a header line keeps one physical pixel")
        T.eq(frame.headerLine:GetSnapToPixelGrid(), false, "moving a header line keeps snapping off")
        KARTTEST.uiScale = saved
    end)
end

-- The history scale slider re-pins its 1px lines. PixelUtil read the old scale.
do
    RaidSim.As(bramor, function()
        local saved = KARTTEST.uiScale
        KARTTEST.uiScale = 768 / 1440
        local LH = bramor.KART.LH
        if not LH.historyWindow then LH.CreateWindow() end
        local f = LH.historyWindow
        local settings = bramor.env.KART_Settings
        local savedPct = settings.lcHistoryScale
        settings.lcHistoryScale = 100
        bramor.KART.UI:RefreshPixelBorders()
        settings.lcHistoryScale = 150
        for _, hook in ipairs(f.scaleSlider:GetScriptHooks("OnMouseUp") or {}) do
            hook(f.scaleSlider)
        end
        T.eq(f:GetScale(), 1.5, "the history slider scales the window")
        local function onePixel(line)
            local want = PixelUtil.GetNearestPixelSize(1, line:GetEffectiveScale(), 1)
            return math.abs(line:GetHeight() - want) < 1e-6
        end
        T.eq(onePixel(f.actionDiv), true, "the history footer divider is one pixel at the new scale")
        T.eq(onePixel(f.headerLine), true, "the history header line is one pixel at the new scale")
        T.eq(f.actionDiv:GetSnapToPixelGrid(), false, "the history footer divider has snapping off")
        -- A plain relayout does not re-pin every pixel border. Only a scale change does.
        local ui = bramor.KART.UI
        local origRefresh = ui.RefreshPixelBorders
        local refreshes = 0
        ui.RefreshPixelBorders = function(...)
            refreshes = refreshes + 1
            return origRefresh(...)
        end
        f:Show()
        LH.Layout()
        LH.Layout()
        T.eq(refreshes, 0, "a history relayout leaves the pixel borders alone")
        settings.lcHistoryScale = 120
        LH.Layout()
        T.eq(refreshes, 1, "a history scale change re-pins the pixel borders once")
        LH.Layout()
        T.eq(refreshes, 1, "the same scale does not re-pin again")
        settings.lcHistoryScale = 150
        LH.Layout()
        f:Hide()
        ui.RefreshPixelBorders = origRefresh
        settings.lcHistoryScale = savedPct
        for _, hook in ipairs(f.scaleSlider:GetScriptHooks("OnMouseUp") or {}) do
            hook(f.scaleSlider)
        end
        KARTTEST.uiScale = saved
        bramor.KART.UI:RefreshPixelBorders()
    end)
end

-- The panel's action divider is a pixel line. A second layout keeps it one pixel.
do
    RaidSim.As(bramor, function()
        local saved = KARTTEST.uiScale
        KARTTEST.uiScale = 768 / 1440
        local panel = bramor.KART.LCPanel
        panel.Show()
        panel.Hide()
        panel.Show()
        local div = panel.Window().actionDiv
        T.eq(math.abs(div:GetHeight() - 4 / 3) < 1e-6, true, "the panel action divider keeps one physical pixel")
        T.eq(div:GetSnapToPixelGrid(), false, "the panel action divider has snapping off")
        panel.Hide()
        KARTTEST.uiScale = saved
        bramor.KART.UI:RefreshPixelBorders()
    end)
end

-- The council-frame history window and its export dialog drag themselves,
-- with no separate handle. A hide mid-drag still stops the move.
local function SelfHideStops(label, frame)
    local start = frame:GetScript("OnDragStart")
    T.truthy(start, label .. " drags itself")
    if not start then return end
    local starts, halts = 0, 0
    local origStart, origStop = frame.StartMoving, frame.StopMovingOrSizing
    frame.StartMoving = function() starts = starts + 1 end
    frame.StopMovingOrSizing = function() halts = halts + 1 end
    local wasShown = frame:IsShown()
    frame:Show()
    local prevDown = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return true end
    start(frame)
    T.eq(starts, 1, label .. " drag moves the window")
    frame:Hide()
    T.eq(halts, 1, label .. " hidden mid-drag stops moving")
    _G.IsMouseButtonDown = prevDown
    frame.StartMoving, frame.StopMovingOrSizing = origStart, origStop
    if wasShown then frame:Show() end
end

RaidSim.As(bramor, function()
    local LH = bramor.KART.LH
    if not LH.historyWindow then LH.CreateWindow() end
    SelfHideStops("the history window", LH.historyWindow)
    LH.ShowExportDialog()
    SelfHideStops("the history export dialog", LH.exportDialog)
end)

local function key(itemID, copy, enc, at)
    return "k" .. itemID .. "c" .. copy .. "e" .. enc .. "t" .. at
end

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
        end)
    end
end

local function sheet(distributor)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = distributor })
    end
end

local function refill()
    for _, client in ipairs(sim.clients) do
        local ctl = client.CTL
        if ctl then
            ctl.HardThrottlingBeginTime = -math.huge
            ctl.avail = ctl.BURST
            ctl.bQueueing = false
            if ctl.Frame then ctl.Frame:Hide() end
            if ctl.Prio then
                for _, prio in pairs(ctl.Prio) do
                    prio.ByName = {}
                    prio.avail = 0
                    if prio.Ring then prio.Ring.pos = nil end
                    if prio.Blocked then prio.Blocked.pos = nil end
                end
            end
        end
    end
end

local function reset()
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
        client.KART.LCLoot.Reset()
    end
    RaidSim.ClearLog(sim)
end

local function style(client)
    local found = false
    RaidSim.As(client, function()
        local list = client.KART._modules or {}
        for i = 1, #list do
            local row = list[i]
            if row.name == "council" and row.hooks and row.hooks.OnStyleUpdate then
                row.hooks.OnStyleUpdate()
                found = true
            end
        end
    end)
    return found
end

local function gearFrom(guid)
    local n, no, prefix = 0, nil, nil
    for _, entry in ipairs(RaidSim.Sent(sim, "CL_GEAR")) do
        local env = merrit.KART.LC.Decode(entry.msg)
        if env and env.sender == guid then
            n = n + 1
            no = env.body and env.body.senderNo
            prefix = entry.prefix
        end
    end
    return n, no, prefix
end

local function tradeRows(client)
    local out
    RaidSim.As(client, function()
        client.KART.LCTrade.Show()
        out = client.KART.LCTrade.RowTexts()
    end)
    return out or {}
end

local function clockText(seconds)
    local left = math.floor(seconds)
    if left < 0 then return nil end
    if left >= 3600 then
        return string.format("%dh %02dm", math.floor(left / 3600), math.floor((left % 3600) / 60))
    end
    return string.format("%d:%02d", math.floor(left / 60), left % 60)
end

local function seen(rows, winner)
    for i = 1, #rows do
        if rows[i].winner == winner then return true end
    end
    return false
end

local function hasId(list, id)
    for i = 1, #list do
        if list[i].id == id then return true end
    end
    return false
end

local savedTipSet = GameTooltip.SetText
local savedTipAdd = GameTooltip.AddLine
local savedTipLines = GameTooltip.TipLines
local savedLockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown

local function restore()
    if C_ChatInfo then C_ChatInfo.InChatMessagingLockdown = savedLockdown end
    GameTooltip.SetText = savedTipSet
    GameTooltip.AddLine = savedTipAdd
    GameTooltip.TipLines = savedTipLines
    KARTTEST.bags = {}
    KARTTEST.bagTradeTime = {}
    if not sim then return end
    for _, client in ipairs(sim.clients) do
        if client.KART.LCLoot and client.KART.LCLoot.Reset then
            client.KART.LCLoot.Reset()
        end
        if client.env.KART_Settings then
            client.env.KART_Settings.kartCouncilActive = false
        end
        if client.KART.LC and client.KART.LC.SyncBound then
            RaidSim.As(client, function() client.KART.LC.SyncBound() end)
        end
    end
end

local ok, err = xpcall(function()
    local started = os.clock()
    local keyA = key(TWIN, 1, ENC, AT)
    local keyB = key(TWIN, 2, ENC, AT)
    local keyC = key(OTHER, 1, ENC, AT)
    local state, rows, lines, asks, env
    local before, after, clock, given, passes
    local n, no, prefix

    -- GameTooltip:AddLine is GameTooltip.lua:76. The stub answers an unknown
    -- method with a no-op, so a wrap flag would otherwise never be visible.
    local tipLines = {}
    local rawTipSet = GameTooltip.SetText
    function GameTooltip:SetText(text, r, g, b, a, wrap)
        tipLines = { { text = text, r = r, g = g, b = b, a = a, wrap = wrap } }
        return rawTipSet(self, text)
    end
    function GameTooltip:AddLine(text, r, g, b, wrap)
        tipLines[#tipLines + 1] = { text = text, r = r, g = g, b = b, wrap = wrap }
    end
    function GameTooltip:TipLines()
        return tipLines
    end

    RaidSim.As(bramor, function()
        local windows = bramor.KART.LCWindows
        local order = {}
        windows.Listen("probe-a", { OnEnd = function() order[#order + 1] = "a" end })
        windows.Listen("probe-b", { OnEnd = function() order[#order + 1] = "b" end })
        windows.OnEnd()
        T.eq(table.concat(order, ","), "a,b", "window listeners run in registration order")
        windows.Listen("probe-a", { OnEnd = function() order[#order + 1] = "A" end })
        windows.OnEnd()
        T.eq(table.concat(order, ","), "a,b,A,b", "the same listener id keeps its place")
        windows.Listen("probe-a", {})
        windows.Listen("probe-b", {})
        T.eq(windows.CheckIcon(14), "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t",
            "the ready-check mark is a texture escape")
        T.eq(windows.DropArrow(), "|TInterface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up:14|t",
            "the dropdown arrow defaults to 14")
        T.eq(windows.CheckIcon(0.4), "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t",
            "a size below 1 uses 14")
    end)

    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.rcCouncilMembers = "Alric"
        client.env.KART_Settings.lcAutoPass = true
    end
    flag(true)
    sheet(MERRIT)
    refill()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the leader publishes the session council")
    end)
    T.eq(merrit.KART.LC.SheetHash(), "1:" .. MERRIT .. ":::" .. ALRIC,
        "the open carries the council list")
    RaidSim.As(alric, function()
        alric.KART.LCVote.Show()
        alric.KART.LCPanel.Show()
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
        })
        alric.KART.LCWindows.Layout()
        local vote = alric.KART.LCVote.Window()
        local panel = alric.env.KART_LCPanel
        T.eq(vote.title:GetNumPoints() > 0, true, "an empty vote window places the title")
        T.eq(vote:GetHeight() > vote.title:GetStringHeight(), true,
            "an empty vote window is taller than its title")
        T.eq(panel.title:GetNumPoints() > 0, true, "an empty panel places the title")
        T.eq(panel:GetHeight() > panel.title:GetStringHeight(), true,
            "an empty panel is taller than its title")
        T.eq(vote.warnFooter:IsShown(), false,
            "a raider with auto-pass on has no warning")
    end)
    RaidSim.As(bramor, function()
        bramor.env.KART_Settings.lcAutoPass = false
        bramor.KART.LCVote.Show()
        T.eq(bramor.KART.LCVote.Window().warnFooter:IsShown(), false,
            "the raid lead has no warning on the vote window")
        bramor.env.KART_Settings.lcAutoPass = true
        bramor.KART.LCVote.Hide()
    end)
    -- Named frames share one global. Put Alric's window back.
    _G.KART_LCVote = alric.KART.LCVote.Window()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-win",
            encounter = ENC,
            killedAt = AT,
            drops = {
                { itemID = TWIN, copy = 1, link = LINK },
                { itemID = TWIN, copy = 2 },
                { itemID = OTHER, copy = 1 },
            },
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT,
            sheetHash = "1:" .. MERRIT .. ":::" .. ALRIC,
        }), true, "the distributor opens the window session")
    end)

    RaidSim.As(alric, function()
        alric.KART.LCVote.Show()
        alric.KART.LCPanel.Show()
        alric.KART.LCTrade.Show()
    end)
    passes = alric.KART.LCWindows.passes
    T.eq(style(alric), true, "UpdateStyles reaches the council windows")
    T.eq(alric.KART.LCWindows.passes, passes + 1, "one style pass lays out every window")
    T.eq(alric.KART.LCVote.token, alric.KART.LCWindows.passes, "the vote window took that pass")
    T.eq(alric.KART.LCPanel.token, alric.KART.LCWindows.passes, "the panel took that pass")
    T.eq(alric.KART.LCTrade.token, alric.KART.LCWindows.passes, "the trade window took that pass")

    local trade = alric.env.KART_LCTrade
    T.eq(trade.title:GetNumPoints() > 0, true, "an empty trade window places the title")
    T.eq(trade:GetHeight(), 110, "an empty trade window keeps the design minimum")
    T.truthy(trade:GetBackdrop(), "the trade window has a backdrop")
    T.eq(trade:IsMovable(), true, "the trade window moves")
    T.eq(trade:IsClampedToScreen(), true, "the trade window stays on screen")
    local note = alric.KART.LCVote.Note()
    T.eq(note:GetMaxLetters(), 120, "the note box stops at 120 letters")
    T.eq(type(note:GetScript("OnEscapePressed")), "function", "escape leaves the note")
    T.eq(type(note:GetScript("OnEnterPressed")), "function", "enter leaves the note")
    trade.close:Click()
    T.eq(trade:IsShown(), false, "the close button hides the trade window")
    RaidSim.As(alric, function()
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
        })
        alric.KART.LCWindows.Layout()
        T.eq(alric.env.KART_LCVote.title:GetStringHeight(), 15, "the title follows the content size")
        T.eq(alric.env.KART_LCVote.noteLabel:GetStringHeight(), 15, "a label follows the content size")
        local bare = alric.env.UIParent:CreateFontString()
        local measured = pcall(function() bare:GetStringHeight() end)
        T.eq(measured, false, "a FontString without a font errors")
        local function scriptDenied(widget, method)
            local ok, err = pcall(function()
                if method == "EnableMouse" then
                    widget:EnableMouse(true)
                elseif method == "HookScript" then
                    widget:HookScript("OnEnter", function() end)
                else
                    widget:SetScript("OnEnter", function() end)
                end
            end)
            local kind = widget:GetObjectType()
            T.eq(ok, false, method .. " is missing on a " .. kind)
            T.eq(type(err) == "string" and err:find("nil value", 1, true) ~= nil, true,
                method .. " on a " .. kind .. " errors like the client")
        end
        scriptDenied(bare, "SetScript")
        scriptDenied(bare, "EnableMouse")
        scriptDenied(bare, "HookScript")
        local bareTex = alric.env.UIParent:CreateTexture()
        scriptDenied(bareTex, "SetScript")
        scriptDenied(bareTex, "EnableMouse")
        scriptDenied(bareTex, "HookScript")
        local vote = alric.KART.LCVote.Window()
        local panel = alric.env.KART_LCPanel
        T.eq(vote.title:GetNumPoints() > 0, true, "the vote window places the title")
        T.eq(vote:GetHeight() > vote.title:GetStringHeight(), true,
            "the vote window is taller than its title")
        T.eq(panel.title:GetNumPoints() > 0, true, "the panel places the title")
        T.eq(panel:GetHeight() > panel.title:GetStringHeight(), true,
            "the panel is taller than its title")
    end)

    RaidSim.As(alric, function()
        alric.env.KART_Settings.lcAutoPass = false
        alric.KART.LCVote.Refresh()
        local vote = alric.KART.LCVote.Window()
        T.eq(vote.warnFooter:IsShown(), true, "a raider sees the warning when auto-pass is off")
        T.truthy((vote.warnText:GetText() or ""):find("Auto-pass is off", 1, true),
            "the warning says auto-pass is off")
        T.eq(vote.settingsBtn:IsShown(), true, "the settings button is shown")
        vote.settingsBtn:Click()
        T.eq(alric.env.KART_Settings.kartCouncilActive, true,
            "the settings button leaves the council switch")
        alric.env.KART_Settings.lcAutoPass = true
        alric.KART.LCVote.Refresh()
        T.eq(vote.warnFooter:IsShown(), false, "auto-pass on hides the warning")
    end)

    -- The open hides a raider's panel without the allView rule (Max, 2026-12-24),
    -- so the open settles before Corvin shows his by hand.
    KARTTEST.AdvanceTime(0.3)
    RaidSim.As(corvin, function() corvin.KART.LCPanel.Show() end)
    KARTTEST.AdvanceTime(0.3)
    local corvinBody = corvin.KART.LCPanel.BodyText()
    RaidSim.As(alric, function()
        alric.KART.LCVote.Show()
        T.eq(alric.KART.LCVote.PassIndex(), 1, "pass stays index 1")
        T.eq(alric.KART.LCVote.TransmogIndex(), 6, "the default list marks Transmog")
        local labels = alric.KART.LCVote.Labels()
        T.eq(#labels, 5, "a missing list shows the five default buttons")
        T.eq(labels[1], "BIS", "the first default button is BIS")
        T.eq(labels[4], "Other", "the fourth default button is Other")
        T.eq(labels[5], "Transmog", "the last default button is Transmog")
        local mog = alric.KART.LCVote.AnswerButton(1, 6)
        T.eq(mog.tooltipText, "Marked as transmog.", "the transmog chip explains itself")
        local edgeR, edgeG = mog:GetBackdropBorderColor()
        T.eq(math.abs((edgeR or 0) - 0.55) < 0.01 and math.abs((edgeG or 0) - 0.38) < 0.01,
            true, "the transmog chip keeps a purple edge")
        T.eq(alric.KART.LCVote.AnswerButton(1, 1).tooltipText, nil,
            "a plain chip has no tooltip")
        local cards = alric.KART.LCVote.Cards(alric.KART.LC.State())
        T.eq(#cards, 2, "two items are two cards")
        T.eq(#cards[1].keys, 2, "two copies are one card")
        alric.KART.LCVote.Note():SetText("a|b")
        before = #RaidSim.Sent(sim, "CL_ANSWER")
        alric.KART.LCVote.CardButton(1):Click()
    end)
    passes = alric.KART.LCVote.layouts or 0
    no = alric.KART.LCPanel.layouts or 0
    n = corvin.KART.LCPanel.layouts or 0
    after = alric.KART.LCTrade.paints or 0
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER") - before, 2, "one card sends two answers")
    KARTTEST.AdvanceTime(0.3)
    T.eq(alric.KART.LCVote.layouts or 0, passes + 1, "one burst lays the vote window out once")
    T.eq(alric.KART.LCPanel.layouts or 0, no + 1, "one burst lays the open panel out once")
    T.eq(corvin.KART.LCPanel.layouts or 0, n + 1, "one burst lays the other panel out once")
    T.eq(alric.KART.LCTrade.paints or 0, after, "a hidden trade window stays still")
    T.eq(corvin.KART.LCPanel.BodyText() == corvinBody, false,
        "an answer refreshes the open panel without Show")
    state = alric.KART.LC.State()
    T.eq(state.answers[keyA][ALRIC].index, 1, "the first copy is a pass")
    T.eq(state.answers[keyA][ALRIC].note, "a|b", "the note is the typed text")
    T.eq(state.answers[keyA][ALRIC].senderNo, 1, "the first copy is sender 1")
    T.eq(state.answers[keyB][ALRIC].index, 1, "the second copy is a pass")
    T.eq(state.answers[keyB][ALRIC].note, "a|b", "the second copy carries the note")
    T.eq(state.answers[keyB][ALRIC].senderNo, 1, "the second copy is its own sender 1")
    RaidSim.As(alric, function()
        local long = string.rep("a", 119) .. "ü" .. "ZZZZ"
        T.eq(alric.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyA,
            index = 1,
            note = long,
            senderNo = 2,
        }), true, "a note past the cap is still an answer")
        T.eq(alric.KART.LC.State().answers[keyA][ALRIC].note, string.rep("a", 119) .. "ü",
            "the sender keeps 120 characters")
        T.eq(merrit.KART.LC.State().answers[keyA][ALRIC].note, string.rep("a", 119) .. "ü",
            "a peer keeps 120 characters")
        T.eq(alric.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyA,
            index = 1,
            note = "a|b",
            senderNo = 3,
        }), true, "the short note replaces the capped one")
        T.eq(alric.KART.LC.State().answers[keyA][ALRIC].note, "a|b",
            "the short note is stored whole")
        T.eq(merrit.KART.LC.State().answers[keyA][ALRIC].note, "a|b",
            "a peer stores the short note whole")
    end)
    -- The two answers spend the burst the later asks still need.
    refill()
    local cardText = alric.KART.LCVote.CardText(1)
    local _, noteCount = cardText:gsub("a||b", "")
    local _, passCount = cardText:gsub("Pass", "")
    T.eq(noteCount, 1, "two copies show the note once")
    T.eq(passCount, 1, "two copies show the answer once")
    RaidSim.As(alric, function()
        local answers = alric.KART.LC.State().answers
        local keptA = answers[keyA][ALRIC]
        local keptB = answers[keyB][ALRIC]
        answers[keyA][ALRIC] = nil
        answers[keyB][ALRIC] = { index = 2, note = "only-second" }
        alric.KART.LCVote.Refresh()
        local second = alric.KART.LCVote.CardText(1)
        T.truthy(second:find("BIS", 1, true), "the second copy's answer is the card")
        T.truthy(second:find("only-second", 1, true), "the second copy's note is the card")
        T.eq(second:find(" -", 1, true), nil, "the unanswered first copy adds no dash")
        T.eq(second:find("Pass", 1, true), nil, "the unanswered first copy is not the card")
        answers[keyA][ALRIC] = keptA
        answers[keyB][ALRIC] = keptB
        alric.KART.LCVote.Refresh()
    end)
    T.truthy(cardText:find("a||b", 1, true), "the window escapes the pipe")
    T.truthy(cardText:find("Pass", 1, true), "the card shows the pass text")
    T.truthy(alric.KART.LCVote.CardText(1):find(LINK, 1, true), "the card shows the item link")
    T.eq(alric.KART.LCVote.CardText(1):find(keyA, 1, true), nil, "the card hides the drop key")
    T.truthy(alric.KART.LCVote.CardText(2):find(tostring(OTHER), 1, true),
        "a copy without a link shows the item id")
    T.eq(alric.KART.LCVote.CardText(2):find(keyC, 1, true), nil, "the second card hides the drop key")
    T.eq(alric.KART.LCVote.CardButton(1).label:GetText(), "Pass", "an English client says Pass")
    T.eq(alric.KART.LCVote.CardButton(1):GetParent().text:GetJustifyH(), "LEFT",
        "the card line is left aligned")
    RaidSim.As(bramor, function() bramor.KART.LCVote.Show() end)
    T.eq(bramor.KART.LCVote.CardButton(1).label:GetText(), "Passen", "a German client says Passen")
    T.eq(bramor.KART.LCVote.Labels()[2], "Aufwertung", "a German client sees the default list in German")
    T.eq(bramor.KART.LCVote.AnswerButton(1, 3).label:GetText(), "Aufwertung",
        "the painted default button is the locale text")

    RaidSim.As(alric, function()
        T.eq(alric.KART.LC.SendFree({
            kind = "CL_BALLOT",
            dropKey = keyA,
            candidate = SINJA,
            senderNo = 1,
        }), true, "a council member's ballot is accepted")
    end)
    state = alric.KART.LC.State()
    T.eq(state.ballots[keyA][ALRIC].candidate, SINJA, "the ballot names Sinja")
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.rcCouncilMembers = ""
    end
    RaidSim.As(alric, function()
        local accepted = alric.KART.LC.SendFree({
            kind = "CL_BALLOT",
            dropKey = keyB,
            candidate = SINJA,
            senderNo = 1,
        })
        T.eq(accepted, true, "an empty local field still accepts the session list")
    end)
    state = alric.KART.LC.State()
    T.eq(state.ballots[keyB][ALRIC].candidate, SINJA, "the session list, not the local field, counted")
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.rcCouncilMembers = "Alric"
    end
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Show()
        alric.KART.LCPanel.Select(keyA, CORVIN)
        alric.KART.LCPanel.BallotButton():Click()
    end)
    state = alric.KART.LC.State()
    T.eq(state.ballots[keyA][ALRIC].candidate, CORVIN, "the ballot button names the selected candidate")
    T.eq(state.ballots[keyA][ALRIC].senderNo, 2, "the ballot button sends the next number")
    T.eq(merrit.KART.LC.State().ballots[keyA][ALRIC].candidate, CORVIN,
        "the writer keeps the ballot")
    local view = alric.KART.LCPanel.View()
    T.eq(view.ballots, state.ballots, "the panel reads the log's ballots")
    T.eq(view.answers, state.answers, "the panel reads the log's answers")
    T.eq(view.loadouts, state.loadouts, "the panel reads the log's gear")
    T.eq(view.lots, alric.KART.LCSession.Lots(state), "the panel reads the log's lots")

    RaidSim.As(corvin, function()
        T.eq(corvin.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyA,
            index = 2,
            senderNo = 1,
        }), true, "Corvin answers the first copy")
    end)
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyA,
            index = 3,
            senderNo = 1,
        }), true, "Merrit answers the first copy")
    end)
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Show()
        alric.KART.LCPanel.DropButton(keyC):Click()
        local dropKey = alric.KART.LCPanel.Selected()
        T.eq(dropKey, keyC, "a click selects that drop")
        alric.KART.LCPanel.DropButton(keyA).icon:Click()
        T.eq(alric.KART.LCPanel.Selected(), keyA, "a click on the drop icon selects the drop")
        KARTTEST.modifiers.shift = true
        alric.KART.LCPanel.DropButton(keyC).icon:Click()
        T.eq(alric.KART.LCPanel.Selected(), keyA, "shift-click on the icon keeps the drop")
        KARTTEST.modifiers.shift = false
        alric.KART.LCPanel.DropButton(keyC):Click()
        T.eq(alric.KART.LCPanel.SelectedWinner(), nil, "a new drop starts with no candidate")
        local row = alric.KART.LCPanel.CandidateRow(SINJA)
        T.truthy(row, "the drop lists Sinja")
        row:Click()
        T.eq(alric.KART.LCPanel.Selected(), keyC, "the row keeps the drop")
        T.eq(alric.KART.LCPanel.SelectedWinner(), SINJA, "the row selects Sinja")
        local function chipOn(widget)
            local _, _, _, a = widget:GetBackdropColor()
            return widget.bar and widget.bar:IsShown() and a == 0.24
        end
        local function chipOff(widget)
            return widget.bar and not widget.bar:IsShown()
        end
        T.eq(chipOn(row), true, "the selected person is marked")
        T.eq(chipOn(alric.KART.LCPanel.DropButton(keyC)), true,
            "the selected drop is marked")
        T.eq(chipOff(alric.KART.LCPanel.DropButton(keyA)), true,
            "another drop is not marked")
        local enter = row:GetScript("OnEnter")
        if enter then enter(row) end
        local _, _, _, hoverA = row:GetBackdropColor()
        T.eq(hoverA == 0.55, false, "hover lightens the selected row")
        local leave = row:GetScript("OnLeave")
        if leave then leave(row) end
        local leftHooks = row:GetScriptHooks("OnLeave")
        if leftHooks then
            for i = 1, #leftHooks do leftHooks[i](row) end
        end
        T.eq(chipOn(row), true, "leaving the row keeps the selection color")
        local br, bg, bb, ba = row:GetBackdropBorderColor()
        T.eq(br == 1 and bg == 1 and bb == 1 and ba == 1, true,
            "the selected row keeps the accent border")
        T.eq(alric.KART.LCPanel.DropButton(keyA).label:GetText(), LINK, "the drop row shows the item link")
        T.eq(alric.KART.LCPanel.DropButton(keyC).label:GetText(), tostring(OTHER),
            "a drop without a link shows the item id")
        local gearLink = "|cff0070dd|Hitem:9::::::::80:::::|h[Worn]|h|r"
        local st = alric.KART.LC.State()
        KARTTEST.equipLocs[TWIN] = "INVTYPE_CHEST"
        st.loadouts[SINJA] = { gear = { [5] = gearLink } }
        st.log[#st.log + 1] = {
            kind = "CL_LOTS", skipped = false,
            lots = { [keyA] = { [SINJA] = 42 } },
        }
        alric.KART.LCPanel.DropButton(keyA):Click()
        T.eq(alric.KART.LCPanel.SelectedWinner(), nil, "changing the drop clears the candidate")
        T.eq(chipOn(alric.KART.LCPanel.DropButton(keyA)), true,
            "the new drop is marked")
        T.eq(chipOff(alric.KART.LCPanel.CandidateRow(SINJA)), true,
            "a new drop clears the person mark")
        local sinjaRow = alric.KART.LCPanel.CandidateRow(SINJA)
        T.eq(sinjaRow.label:GetText(), "", "the row label stays empty")
        local namePoint, _, nameRel, nameX, nameY = sinjaRow.cols.name:GetPoint(1)
        T.eq(namePoint, "LEFT", "the name column hangs on the left")
        T.eq(nameRel, "LEFT", "the name column hangs on the row")
        T.eq(nameX, 4, "the name column starts inset")
        T.eq(nameY, 0, "the name column sits on the row")
        T.eq(sinjaRow.cols.name:GetJustifyH(), "LEFT", "the name column is left aligned")
        T.eq(sinjaRow.cols.name:GetWordWrap(), false, "a column does not wrap")
        T.eq(sinjaRow.cols.name:GetMaxLines(), 1, "a column stays on one line")
        T.eq(sinjaRow.cols.gear:GetWidth() >= 104, true, "the gear column fits two icons")
        T.eq(sinjaRow.cols.note:GetWidth(), math.floor(98 * 13 / 12) - 8, "the note column is as wide as font 13 asks for")
        T.eq(sinjaRow:GetHeight(), math.max(26, sinjaRow.cols.name:GetStringHeight() + 8),
            "the row is the font plus padding")
        T.eq(sinjaRow.cols.gear:GetText(), gearLink, "the row shows the worn item")
        T.eq(sinjaRow.cols.lot:GetText(), "42", "the row shows the lot")
        T.eq(alric.KART.LCPanel.CandidateRow(CORVIN).cols.vote:GetText(), "1",
            "the row counts the votes")
        T.eq(alric.KART.LCPanel.CandidateRow(CORVIN).cols.vote.who, "Alric",
            "the row names who voted")
        local voteTip = alric.KART.LCPanel.CandidateRow(CORVIN).tipLines.vote[1]
        local voteName = type(voteTip) == "table" and voteTip.text or voteTip
        T.eq(voteName, "Alric", "the vote tooltip lists the voter")
        local function listed(tipRows, text)
            if type(tipRows) ~= "table" then return false end
            for i = 1, #tipRows do
                if tipRows[i] == text then return true end
            end
            return false
        end
        local function sinjaNames()
            return alric.KART.LCPanel.CandidateRow(SINJA).tipLines.name
        end
        local function nameHit()
            local kids = { alric.KART.LCPanel.CandidateRow(SINJA):GetChildren() }
            for i = 1, #kids do
                if kids[i].tipKey == "name" then return kids[i] end
            end
        end
        st.loadouts[SINJA].spec = "Blood"
        alric.KART.LCPanel.Refresh()
        T.eq(listed(sinjaNames(), "Blood"), false, "a text spec stays off the name tip")
        st.loadouts[SINJA].spec = 250
        alric.KART.LCPanel.Refresh()
        T.eq(listed(sinjaNames(), "250"), false, "a spec id is not shown raw")
        alric.env.GetSpecializationInfoByID = function(id)
            return id, "Blood", "", 0, "TANK", "DEATHKNIGHT", "Death Knight"
        end
        alric.KART.LCPanel.Refresh()
        T.eq(sinjaNames()[1], "Blood", "a spec id becomes the spec name")
        local hit = nameHit()
        hit:GetScript("OnEnter")(hit)
        T.eq(GameTooltip:GetText(), "Blood", "the name tip shows the spec name")
        T.eq(GameTooltip:TipLines()[1].wrap, true, "the name tip wraps")
        hit:GetScript("OnLeave")()
        st.loadouts[SINJA].spec = "250"
        alric.KART.LCPanel.Refresh()
        T.eq(listed(sinjaNames(), "Blood"), false, "a text spec id is not looked up")
        st.loadouts[SINJA].spec = 250
        alric.env.GetSpecializationInfoByID = function() return 250, "" end
        alric.KART.LCPanel.Refresh()
        T.eq(listed(sinjaNames(), ""), false, "an empty spec name stays off the tip")
        local secret = "HiddenSpec"
        local prevSecret = _G.issecretvalue
        _G.issecretvalue = function(value)
            return KARTTEST.secretValues[value] == true
        end
        KARTTEST.secretValues[secret] = true
        alric.env.GetSpecializationInfoByID = function() return 250, secret end
        alric.KART.LCPanel.Refresh()
        T.eq(listed(sinjaNames(), secret), false, "a secret spec name stays off the tip")
        hit = nameHit()
        hit:GetScript("OnEnter")(hit)
        T.eq(GameTooltip:GetText() == secret, false, "the name tip does not print a secret spec")
        hit:GetScript("OnLeave")()
        KARTTEST.secretValues[secret] = nil
        _G.issecretvalue = prevSecret
        alric.env.GetSpecializationInfoByID = nil
        st.loadouts[SINJA].spec = nil
        alric.KART.LCPanel.Refresh()
        local tierHit
        local kids = { sinjaRow:GetChildren() }
        for i = 1, #kids do
            if kids[i].tipKey == "tier" then tierHit = kids[i] end
        end
        T.truthy(tierHit, "the tier tip sits on a frame")
        local columnScript = pcall(function()
            sinjaRow.cols.tier:SetScript("OnEnter", function() end)
        end)
        T.eq(columnScript, false, "the tier column cannot take a script")
        tierHit:GetScript("OnEnter")(tierHit)
        T.eq(GameTooltip:IsShown(), true, "the tier tip opens from the frame")
        T.eq(GameTooltip:TipLines()[1].wrap, true, "the tier tip wraps its first line")
        T.eq(GameTooltip:TipLines()[2].wrap, true, "the tier tip wraps the next line")
        T.eq(sinjaRow.hot, true, "the row stays hot over the tier text")
        tierHit:GetScript("OnLeave")()
        T.eq(sinjaRow.hot, false, "leaving the tier text clears the row")
        T.eq(GameTooltip:IsShown(), false, "leaving the tier text hides the tip")
        local chip = sinjaRow.mine
        local _, _, _, idleA = chip:GetBackdropColor()
        chip:GetScript("OnEnter")(chip)
        local _, _, _, enteredA = chip:GetBackdropColor()
        chip:GetScript("OnLeave")(chip)
        local _, _, _, leftA = chip:GetBackdropColor()
        T.eq(enteredA == idleA, false, "hover changes the vote chip")
        T.eq(leftA, idleA, "leaving the vote chip restores the idle color")
        local mark = alric.KART.LCWindows.CheckIcon(alric.KART.LCWindows.Metrics().lineH)
        local corvinMine = alric.KART.LCPanel.CandidateRow(CORVIN).mine.text:GetText()
        T.eq(corvinMine, mark, "a lit vote chip uses the ready-check mark")
        T.eq(alric.KART.LCPanel.CandidateRow(SINJA).mine.text:GetText(), "+",
            "an unlit vote chip stays a plus")
        T.eq(corvinMine:find("✓", 1, true), nil, "the vote chip has no check glyph")
        T.eq(alric.KART.LCPanel.CandidateRow(CORVIN).cols.answer:GetText(), "BIS",
            "the row shows Corvin's answer")
        alric.KART.LCPanel.CandidateRow(ALRIC):Click()
        T.eq(alric.KART.LCPanel.SelectedWinner(), ALRIC, "the row selects Alric")
        local alricRow = alric.KART.LCPanel.CandidateRow(ALRIC)
        T.eq(alricRow.cols.answer:GetText(), "Pass", "the row shows the pass text")
        T.eq(alricRow.cols.note:GetText(), "a||b", "the row escapes the note")
        T.eq(alricRow.cols.name:GetText():find(ALRIC, 1, true), nil, "the row hides the guid")
        local mine = st.answers[keyA][ALRIC]
        local keptNote = mine.note
        mine.note = "123456789012345üMORE"
        alric.KART.LCPanel.Refresh()
        local noteCol = alric.KART.LCPanel.CandidateRow(ALRIC).cols.note
        T.eq(noteCol:GetText(), "123456789012345ü...", "a long note is cut on a character")
        T.truthy(noteCol:GetText():find("ü", 1, true), "the umlaut is not split")
        local noteRow = alric.KART.LCPanel.CandidateRow(ALRIC)
        local enterNote = noteRow:GetScript("OnEnter")
        if enterNote then enterNote(noteRow) end
        local noteHooks = noteRow:GetScriptHooks("OnEnter")
        T.truthy(noteHooks and noteHooks[1], "the note tooltip is a row hook")
        for i = 1, #noteHooks do noteHooks[i](noteRow) end
        local tipOwner, tipAnchor = GameTooltip:GetOwner()
        T.eq(tipOwner, noteRow, "the tooltip is owned by the row")
        T.eq(tipAnchor, "ANCHOR_RIGHT", "the tooltip anchors to the right")
        T.eq(GameTooltip:GetText(), noteRow.cols.name:GetText(),
            "the note tooltip titles the name")
        T.eq(GameTooltip:TipLines()[2].text, "123456789012345üMORE",
            "the note tooltip keeps the full text")
        T.eq(GameTooltip:TipLines()[2].wrap, true, "the note tooltip wraps")
        T.eq(GameTooltip:TipLines()[2].r, 1, "the note tooltip is white")
        T.eq(GameTooltip:TipLines()[2].g, 1, "the note tooltip is white")
        T.eq(GameTooltip:TipLines()[2].b, 1, "the note tooltip is white")
        local leaveNote = noteRow:GetScript("OnLeave")
        if leaveNote then leaveNote(noteRow) end
        local leaveHooks = noteRow:GetScriptHooks("OnLeave")
        if leaveHooks then
            for i = 1, #leaveHooks do leaveHooks[i](noteRow) end
        end
        T.eq(GameTooltip:IsShown(), false, "leaving the note hides the tooltip")
        mine.note = "123456789012345|abcdef"
        alric.KART.LCPanel.Refresh()
        noteCol = alric.KART.LCPanel.CandidateRow(ALRIC).cols.note
        T.eq(noteCol:GetText(), "123456789012345...", "a cut does not end on a single pipe")
        T.eq(noteCol:GetText():find("|", 1, true), nil, "the cut prefix has no pipe")
        mine.note = "12345678901234||abcdef"
        alric.KART.LCPanel.Refresh()
        noteCol = alric.KART.LCPanel.CandidateRow(ALRIC).cols.note
        T.eq(noteCol:GetText(), "12345678901234||...", "a cut that ends on two pipes keeps one escaped")
        mine.note = keptNote
        alric.KART.LCPanel.Refresh()
        T.eq(alric.KART.LCPanel.CandidateRow(ALRIC).cols.note:GetText(), "a||b",
            "the short note stays whole")
        local order = { CORVIN, MERRIT, BRAMOR, SINJA, ALRIC }
        local prevY = 1
        for i = 1, #order do
            local _, _, _, _, rowY = alric.KART.LCPanel.CandidateRow(order[i]):GetPoint(1)
            T.eq(rowY < prevY, true, "answer order places row " .. i)
            prevY = rowY
        end
        T.eq(select(5, alric.KART.LCPanel.CandidateRow(CORVIN):GetPoint(1)), 0,
            "the first answer is the first row")
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 20,
        })
        alric.KART.LCWindows.Layout()
        local grown = alric.KART.LCPanel.CandidateRow(SINJA)
        T.eq(grown:GetHeight(), math.max(26, grown.cols.name:GetStringHeight() + 8),
            "a style pass restyles the columns without a refresh")
        T.eq(grown:GetHeight(), 30, "a taller content size grows the row")
        T.eq(select(5, alric.KART.LCPanel.CandidateRow(CORVIN):GetPoint(1)), 0,
            "the first row stays at the top after the style pass")
        T.eq(select(5, alric.KART.LCPanel.CandidateRow(MERRIT):GetPoint(1)), -30,
            "the next row starts under the grown row")
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
        })
        alric.KART.LCWindows.Layout()
        T.eq(alric.KART.LCPanel.CandidateRow(SINJA):GetHeight(), 26,
            "a smaller content size shrinks the row")
        T.eq(select(5, alric.KART.LCPanel.CandidateRow(MERRIT):GetPoint(1)), -26,
            "the next row closes up with the smaller font")
        local function headerLabel(word)
            local card = alric.KART.LCPanel.Window().tableCard
            local heads = { card:GetChildren() }
            for i = 1, #heads do
                local cols = { heads[i]:GetChildren() }
                for j = 1, #cols do
                    local label = cols[j].label
                    local text = label and label:GetText()
                    if type(text) == "string" and text:find(word, 1, true) then
                        return label
                    end
                end
            end
        end
        local accent = { 0.2, 0.55, 0.9 }
        local beforeLayouts = alric.KART.LCPanel.layouts
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
            accent = accent,
        })
        alric.KART.LCWindows.Layout()
        T.eq(alric.KART.LCPanel.layouts, beforeLayouts + 1,
            "an accent change lays the panel out once")
        local picked = alric.KART.LCPanel.CandidateRow(ALRIC)
        local edgeR, edgeG, edgeB = picked:GetBackdropBorderColor()
        T.eq(edgeR == accent[1] and edgeG == accent[2] and edgeB == accent[3], true,
            "the selected row takes the new accent without a refresh")
        local barR, barG, barB = picked.bar:GetColorTexture()
        T.eq(barR == accent[1] and barG == accent[2] and barB == accent[3], true,
            "the selected row bar takes the new accent")
        local quietR, quietG, quietB = alric.KART.LCPanel.CandidateRow(SINJA):GetBackdropBorderColor()
        T.eq(quietR == 0.18 and quietG == 0.18 and quietB == 0.22, true,
            "an idle row keeps the quiet border")
        local voteR, voteG, voteB = alric.KART.LCPanel.CandidateRow(CORVIN).cols.vote:GetTextColor()
        T.eq(voteR == accent[1] and voteG == accent[2] and voteB == accent[3], true,
            "a vote count takes the new accent")
        local idleR, idleG, idleB = alric.KART.LCPanel.CandidateRow(SINJA).cols.vote:GetTextColor()
        T.eq(idleR == 0.62 and idleG == 0.64 and idleB == 0.68, true,
            "a row with no votes stays gray")
        local chipR, chipG, chipB = alric.KART.LCPanel.CandidateRow(CORVIN).mine:GetBackdropBorderColor()
        T.eq(chipR == accent[1] and chipG == accent[2] and chipB == accent[3], true,
            "the lit vote chip takes the new accent")
        local headR, headG, headB = headerLabel("Answer"):GetTextColor()
        T.eq(headR == accent[1] and headG == accent[2] and headB == accent[3], true,
            "the active sort header takes the new accent")
        local noteR, noteG, noteB = headerLabel("Note"):GetTextColor()
        T.eq(noteR == 0.62 and noteG == 0.64 and noteB == 0.68, true,
            "an idle header stays gray")
        local dropR, dropG, dropB = alric.KART.LCPanel.DropButton(keyA):GetBackdropBorderColor()
        T.eq(dropR == accent[1] and dropG == accent[2] and dropB == accent[3], true,
            "the selected drop takes the new accent")
        local awardR, awardG, awardB = alric.KART.LCPanel.AwardButton():GetBackdropBorderColor()
        T.eq(awardR == accent[1] and awardG == accent[2] and awardB == accent[3], true,
            "the enabled award button takes the new accent")
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
            accent = { 1, 1, 1 },
        })
        alric.KART.LCWindows.Layout()
        local lineH = alric.KART.LCWindows.Metrics().lineH
        local sortSize = math.max(10, lineH - 2)
        local upArrow = "|TInterface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up:"
            .. math.floor(sortSize) .. "|t"
        local answerText = headerLabel("Answer"):GetText()
        T.eq(answerText:find(upArrow, 1, true) ~= nil, true,
            "an ascending header uses the up arrow")
        T.eq(answerText:find("▲", 1, true), nil, "an ascending header has no triangle")
        T.eq(answerText:find("▼", 1, true), nil, "an ascending header has no down triangle")
        headerLabel("Answer"):GetParent():Click()
        local downArrow = alric.KART.LCWindows.DropArrow(sortSize)
        local flipped = headerLabel("Answer"):GetText()
        T.eq(flipped:find(downArrow, 1, true) ~= nil, true,
            "a descending header uses the down arrow")
        T.eq(flipped:find("▼", 1, true), nil, "a descending header has no triangle")
        headerLabel("Answer"):GetParent():Click()
        KARTTEST.equipLocs[TWIN] = nil
        st.loadouts[SINJA] = nil
        st.log[#st.log] = nil
    end)
    T.eq(alric.KART.LCPanel.AwardButton():IsShown(), true,
        "a council member sees the award button")
    T.eq(alric.KART.LCPanel.AwardButton():IsEnabled(), true,
        "a council member can ask for an award")
    T.eq(alric.KART.LCPanel.EndButton():IsEnabled(), false, "a raider cannot end the session")
    T.eq(alric.KART.LCPanel.HandButton(MERRIT):IsShown(), false, "a raider cannot hand the pen")
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Show()
        merrit.KART.LCPanel.Select(keyA)
        merrit.KART.LCPanel.Refresh()
        T.eq(merrit.KART.LCPanel.PenButton():IsShown(), true,
            "the writer keeps the pen in the header")
        local penText = merrit.KART.LCPanel.PenButton().label:GetText()
        local arrow = merrit.KART.LCWindows.DropArrow(merrit.KART.LCWindows.Metrics().lineH)
        T.eq(penText:find(arrow, 1, true) ~= nil, true, "the pen ends with the dropdown arrow")
        T.eq(penText:find("▾", 1, true), nil, "the pen has no dropdown glyph")
        local hand = merrit.KART.LCPanel.HandButton(BRAMOR)
        T.truthy(hand, "the pen list still names a raider")
        T.eq(hand:IsShown(), false, "the pen is not a row in the list")
        merrit.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 20,
        })
        merrit.KART.LCWindows.Layout()
        T.eq(hand:IsShown(), false, "a style pass keeps the pen out of the list")
        merrit.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
        })
        merrit.KART.LCWindows.Layout()
        T.eq(merrit.KART.LCPanel.PenButton():IsShown(), true,
            "the smaller font keeps the pen in the header")
    end)
    RaidSim.As(sinja, function()
        local beforeSent = #RaidSim.Sent(sim, "CL_BALLOT")
        sinja.KART.LCPanel.Show()
        sinja.KART.LCPanel.Select(keyA, SINJA)
        local btn = sinja.KART.LCPanel.BallotButton()
        T.eq(btn:IsShown(), false, "a raider outside the council has no ballot button")
        btn:Click()
        T.eq(#RaidSim.Sent(sim, "CL_BALLOT"), beforeSent, "a hidden ballot button sends nothing")
        btn:GetScript("OnClick")(btn)
        T.eq(#RaidSim.Sent(sim, "CL_BALLOT"), beforeSent, "the ballot handler checks the list")
        T.eq(sinja.KART.LC.SendFree({
            kind = "CL_BALLOT",
            dropKey = keyA,
            candidate = SINJA,
            senderNo = 1,
        }), false, "a raider outside the list sends no ballot")
    end)
    T.is_nil(merrit.KART.LC.State().ballots[keyA][SINJA],
        "a raider outside the list leaves no ballot")

    given = #RaidSim.Sent(sim, "CL_GIVEN")
    RaidSim.As(sinja, function()
        sinja.KART.LCPanel.Show()
        sinja.KART.LCPanel.Select(keyA, SINJA)
        T.eq(sinja.KART.LCPanel.AwardButton():IsShown(), false,
            "a raider outside the council has no award button")
        sinja.KART.LCPanel.AwardButton():Click()
    end)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given, "someone outside the council does not award")

    local function award(dropKey)
        RaidSim.As(alric, function()
            alric.KART.LCPanel.Select(dropKey, SINJA)
            alric.KART.LCPanel.AwardButton():Click()
        end)
    end
    asks = alric.KART.LC.Encode("CL_ASK", {
        kind = "CL_ASK", dropKey = keyA, winnerGUID = SINJA,
    }, ALRIC, MERRIT)
    RaidSim.As(merrit, function()
        local frame = merrit.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", asks, "WHISPER", "Alric-TarrenMill")
    end)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given, "an ask without a session is dropped")
    RaidSim.As(alric, function()
        local beforeGiven = #RaidSim.Sent(sim, "CL_GIVEN")
        local forged = alric.KART.LC.Encode("CL_ASK", {
            kind = "CL_ASK", dropKey = keyA, winnerGUID = SINJA,
            sessionId = "ui-win",
        }, ALRIC, ALRIC)
        local frame = alric.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", forged,
            "WHISPER", "Alric-TarrenMill")
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), beforeGiven,
            "a council member who is not the writer drops his own ask")
        T.is_nil(alric.KART.LCSession.Award(alric.KART.LC.State(), keyA),
            "that ask leaves the drop open")
    end)
    RaidSim.As(merrit, function()
        local beforeGiven = #RaidSim.Sent(sim, "CL_GIVEN")
        local forged = merrit.KART.LC.Encode("CL_ASK", {
            kind = "CL_ASK", action = "nope", dropKey = keyA, winnerGUID = SINJA,
            sessionId = "ui-win",
        }, ALRIC, MERRIT)
        local frame = merrit.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", forged,
            "WHISPER", "Alric-TarrenMill")
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), beforeGiven,
            "an unknown action on an open drop does not award")
        T.is_nil(merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyA),
            "that action leaves the drop open")
    end)
    RaidSim.As(alric, function()
        local beforeGiven = #RaidSim.Sent(sim, "CL_GIVEN")
        local forged = alric.KART.LC.Encode("CL_ASK", {
            kind = "CL_ASK", action = "give", dropKey = keyA, winnerGUID = SINJA,
            sessionId = "ui-win",
        }, ALRIC, ALRIC)
        local frame = alric.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", forged,
            "WHISPER", "Alric-TarrenMill")
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), beforeGiven,
            "a listed council member who is not the writer does not award")
        T.is_nil(alric.KART.LCSession.Award(alric.KART.LC.State(), keyA),
            "that whisper leaves the listed session's drop open")
    end)
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LCPanel.Hand(CORVIN), true, "the writer hands the pen to Corvin")
    end)
    RaidSim.As(merrit, function()
        local beforeGiven = #RaidSim.Sent(sim, "CL_GIVEN")
        T.eq(merrit.KART.LC.State().writer, CORVIN, "the pen is Corvin's before the late ask")
        local raced = merrit.KART.LC.Encode("CL_ASK", {
            kind = "CL_ASK", action = "give", dropKey = keyA, winnerGUID = SINJA,
            sessionId = "ui-win",
        }, ALRIC, MERRIT)
        local frame = merrit.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", raced,
            "WHISPER", "Alric-TarrenMill")
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), beforeGiven,
            "an ask to the previous writer does not award")
        T.is_nil(merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyA),
            "the pen race leaves the drop open")
    end)
    RaidSim.As(corvin, function()
        T.eq(corvin.KART.LCPanel.Hand(MERRIT), true, "Corvin hands the pen back")
    end)
    award(keyA)
    RaidSim.As(sinja, function()
        T.eq(sinja.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyB,
            index = 2,
            senderNo = 1,
        }), true, "Sinja answers the second copy")
    end)
    asks = RaidSim.Sent(sim, "CL_ASK")
    env = alric.KART.LC.Decode(asks[#asks].msg)
    T.eq(asks[#asks].channel, "WHISPER", "the ask is a whisper")
    T.eq(asks[#asks].target, "Merrit", "the ask names the writer")
    T.eq(env.dest, MERRIT, "the ask is addressed to the writer")
    T.eq(env.body.dropKey, keyA, "the ask names the drop")
    T.eq(env.body.winnerGUID, SINJA, "the ask names the winner")
    T.is_nil(env.body.action, "a give omits the action")
    award(keyB)
    award(keyC)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN") - given, 3, "three asks become three awards")
    state = merrit.KART.LC.State()
    T.eq(merrit.KART.LCSession.Award(state, keyA).holderGUID, BRAMOR, "the award names the holder")
    do
        local logged
        local log = state.log or {}
        for i = 1, #log do
            local ev = log[i]
            if ev.kind == "CL_GIVEN" and ev.dropKey == keyA and not ev.skipped then
                logged = ev
            end
        end
        T.eq(logged and logged.item, LINK, "the award carries the item link")
        T.is_nil(logged and logged.reason, "an award without an answer omits the button text")
        logged = nil
        for i = 1, #log do
            local ev = log[i]
            if ev.kind == "CL_GIVEN" and ev.dropKey == keyB and not ev.skipped then
                logged = ev
            end
        end
        T.eq(logged and logged.reason, "BIS", "an answered award stores the button text")
    end
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Refresh()
        T.eq(alric.KART.LCPanel.AwardedText(), "Already awarded to Sinja",
            "the asker sees who already won")
        local wonMark = alric.KART.LCWindows.CheckIcon(alric.KART.LCWindows.Metrics().lineH)
        local wonName = alric.KART.LCPanel.CandidateRow(SINJA).cols.name:GetText()
        T.eq(wonName:find(wonMark, 1, true) == 1, true, "the winner's name starts with the ready-check mark")
        T.eq(wonName:find("✓", 1, true), nil, "the winner's name has no check glyph")
        local dropText = alric.KART.LCPanel.DropButton(keyA).status:GetText()
        T.eq(dropText:find(wonMark, 1, true) == 1, true, "an awarded drop starts with the ready-check mark")
        T.eq(dropText:find("✓", 1, true), nil, "the drop status has no check glyph")
    end)
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Show()
        bramor.KART.LCPanel.Select(keyA, SINJA)
        bramor.KART.LCPanel.Refresh()
        T.eq(bramor.KART.LCPanel.AwardedText(), "Schon vergeben an Sinja",
            "a German client reads the awarded line in German")
        T.eq(bramor.KART.LCPanel.CandidateRow(ALRIC).cols.answer:GetText(), "Passen",
            "a German client reads the answer in German")
    end)
    given = #RaidSim.Sent(sim, "CL_GIVEN")
    asks = alric.KART.LC.Encode("CL_ASK", {
        kind = "CL_ASK", dropKey = keyA, winnerGUID = CORVIN, sessionId = "ui-win",
    }, ALRIC, MERRIT)
    RaidSim.As(merrit, function()
        local frame = merrit.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", asks, "WHISPER", "Alric-TarrenMill")
    end)
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), given, "the writer drops a second ask on an awarded drop")
    T.eq(merrit.KART.LCSession.Award(state, keyA).winnerGUID, SINJA, "the award names Sinja")
    T.eq(merrit.KART.LCSession.Award(state, keyA).awardedBy, ALRIC, "the award records who asked")
    T.eq(merrit.KART.LCSession.Award(state, keyC).holderGUID, BRAMOR, "the third award names the holder")

    KARTTEST.bags[0] = { LINK }
    KARTTEST.bagTradeTime[LINK] = CLOCK
    before = GetServerTime()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LCLoot.ReportSelf(keyA), true, "the holder reports the bag")
    end)
    after = GetServerTime()
    state = merrit.KART.LC.State()
    clock = merrit.KART.LCSession.Held(state, keyA)
    clock = clock and clock.deadline
    T.truthy(type(clock) == "number" and clock >= before + CLOCK and clock <= after + CLOCK,
        "the bag clock is the server time plus the remaining seconds")
    refill()
    RaidSim.As(merrit, function()
        state = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = state.logNo + 1,
            generation = state.generation,
            sessionId = state.sessionId,
            dropKey = keyB,
            playerGUID = BRAMOR,
            deadline = AT + 14400,
        }), true, "an unparsed line is the kill plus four hours")
        state = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = state.logNo + 1,
            generation = state.generation,
            sessionId = state.sessionId,
            dropKey = keyC,
            playerGUID = BRAMOR,
        }), true, "a missing line has no deadline")
    end)

    lines = tradeRows(bramor)
    T.eq(#lines, 3, "the holder sees three reminders")
    T.eq(lines[1].name, "Plate", "the reminder shows the item name")
    T.eq(lines[1].clock, clockText(clock - GetServerTime()),
        "the reminder shows the remaining time")
    T.eq(lines[1].status, bramor.KART.L.LC_TRADE_READY, "the reminder is ready")
    T.eq(lines[2].name, tostring(TWIN), "the second reminder shows the item id")
    T.eq(lines[2].clock, bramor.KART.L.LC_TRADE_SHORT, "a deadline already past says so")
    T.eq(lines[3].name, tostring(OTHER), "a missing clock still shows the item id")
    T.eq(lines[3].clock, "—", "a missing clock stays a dash")
    T.eq(lines[1].name:find(keyA, 1, true), nil, "the reminder hides the drop key")
    T.eq(lines[1].clock:find("7200", 1, true), nil, "the parsed reminder is not two hours")
    T.eq(lines[2].name:find("7200", 1, true), nil, "four hours is not written as two")
    T.eq(lines[2].clock:find("7200", 1, true), nil, "the past clock is not two hours")
    T.eq(lines[3].clock:find("7200", 1, true), nil, "the empty clock is not two hours")
    refill()
    RaidSim.As(merrit, function()
        local st = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = st.logNo + 1,
            generation = st.generation,
            sessionId = st.sessionId,
            dropKey = keyB,
            playerGUID = BRAMOR,
            deadline = GetServerTime() + 14400,
        }), true, "a later hold can carry four hours from now")
    end)
    lines = tradeRows(bramor)
    T.eq(lines[2].clock, clockText(
        merrit.KART.LCSession.Held(merrit.KART.LC.State(), keyB).deadline - GetServerTime()),
        "four hours renders as hours and minutes")
    RaidSim.As(bramor, function()
        local first = bramor.KART.LCTrade.RowTexts()[1]
        first = first and first.clock
        local paints = bramor.KART.LCTrade.paints or 0
        KARTTEST.AdvanceTime(1)
        local left = clock - GetServerTime()
        local row = bramor.KART.LCTrade.RowTexts()[1]
        T.eq(row and row.clock, clockText(left), "the tick shows the new remaining time")
        T.eq(row and row.name, "Plate", "the tick keeps the item name")
        T.eq(row.clock == first, false, "the clock moved")
        T.eq((bramor.KART.LCTrade.paints or 0) > paints, true, "an open trade window ticks")
        bramor.KART.LCTrade.Hide()
        paints = bramor.KART.LCTrade.paints or 0
        KARTTEST.AdvanceTime(2)
        T.eq(bramor.KART.LCTrade.paints or 0, paints, "a hidden trade window does not tick")
    end)
    lines = tradeRows(sinja)
    T.eq(#lines, 3, "the winner sees three debts")
    T.eq(lines[1].name, "Plate", "the debt shows the item name")
    T.eq(lines[1].held, sinja.KART.L.LC_TRADE_WAITING, "the debt waits for the handoff")
    T.eq(lines[3].name, tostring(OTHER), "the third debt shows the item")
    T.eq(lines[3].held, sinja.KART.L.LC_TRADE_WAITING, "the third debt waits for the handoff")
    T.eq(lines[1].name:find(BRAMOR, 1, true), nil, "the debt hides the holder guid")
    T.eq(lines[1].name:find(keyA, 1, true), nil, "the debt hides the drop key")
    RaidSim.As(sinja, function()
        local card = sinja.KART.LCTrade.CardFrame(1)
        local title = card and card.name:GetText() or ""
        T.eq(title:find("Bramor", 1, true) ~= nil, true, "the debt names the holder")
    end)
    lines = tradeRows(merrit)
    T.eq(#lines, 0, "the distributor sees no trade and no debt")
    RaidSim.As(sinja, function() sinja.KART.LCTrade.Hide() end)
    RaidSim.As(merrit, function() merrit.KART.LCTrade.Hide() end)
    refill()
    RaidSim.As(merrit, function()
        local st = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_HELD",
            logNo = st.logNo + 1,
            generation = st.generation,
            sessionId = st.sessionId,
            dropKey = keyB,
            playerGUID = BRAMOR,
            deadline = AT + 14400,
        }), true, "the holder row keeps a deadline that is already past")
    end)
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Show()
        bramor.KART.LCPanel.Select(keyA)
        bramor.KART.LCPanel.Refresh()
        local hold = bramor.KART.LCPanel.CandidateRow(BRAMOR).cols.hold
        T.eq(hold:GetText(), clockText(clock - GetServerTime()),
            "the holder row shows the trade clock")
        bramor.KART.LCPanel.Select(keyB)
        bramor.KART.LCPanel.Refresh()
        hold = bramor.KART.LCPanel.CandidateRow(BRAMOR).cols.hold
        T.eq(hold:GetText(), bramor.KART.L.LC_TRADE_EXPIRED,
            "a past deadline says the trade expired")
        bramor.KART.LCPanel.Select(keyC)
        bramor.KART.LCPanel.Refresh()
        hold = bramor.KART.LCPanel.CandidateRow(BRAMOR).cols.hold
        T.eq(hold:GetText(), bramor.KART.L.LC_COL_HELD,
            "a hold without a clock says who holds it")
    end)

    -- A chat-link key that is not shift still inserts. The three item clicks
    -- share one helper. Plain shift does nothing once that key is rebound.
    local savedClick = {
        mod = _G.IsModifiedClick,
        handle = _G.HandleModifiedItemClick,
        insert = _G.ChatEdit_InsertLink,
        shift = KARTTEST.modifiers.shift,
    }
    local function installClick(chatlink)
        local handled, inserted = {}, {}
        KARTTEST.modifiers.shift = false
        _G.IsModifiedClick = function(action) return action == "CHATLINK" and chatlink == true end
        _G.HandleModifiedItemClick = function(link)
            handled[#handled + 1] = link
            return true
        end
        _G.ChatEdit_InsertLink = function(link)
            inserted[#inserted + 1] = link
        end
        return handled, inserted
    end
    local function restoreClick()
        _G.IsModifiedClick = savedClick.mod
        _G.HandleModifiedItemClick = savedClick.handle
        _G.ChatEdit_InsertLink = savedClick.insert
        KARTTEST.modifiers.shift = savedClick.shift
    end
    local handled, inserted = installClick(true)
    RaidSim.As(bramor, function()
        local icon = bramor.KART.LCWindows.CreateItemIcon(UIParent, 34)
        icon:SetItem(LINK)
        icon:GetScript("OnClick")(icon)
        local drop = bramor.KART.LCPanel.DropButton(keyA)
        T.truthy(drop, "the panel drop accepts a click")
        drop:GetScript("OnClick")(drop)
        bramor.KART.LH.CreateWindow()
        bramor.KART.LH.Refresh()
        local hit
        local window = bramor.KART.LH.historyWindow
        local pageRows = window and window.rows or {}
        for i = 1, #pageRows do
            local row = pageRows[i]
            if row.itemHit and row.itemHit.GetScript and row:IsShown()
                and type(row.itemLink) == "string" and row.itemLink:find("|Hitem:", 1, true) then
                hit = row.itemHit
                break
            end
        end
        T.truthy(hit, "the history item accepts a click")
        local click = hit:GetScript("OnMouseUp")
        T.eq(type(click), "function", "the history item has a modifier click")
        if type(click) == "function" then click(hit) end
    end)
    T.eq(#handled, 3, "a rebound chat-link click reaches every item")
    T.eq(handled[1], LINK, "the council icon passes its item link")
    T.eq(#inserted, 0, "a rebound chat-link click skips the shift alias")
    restoreClick()
    handled, inserted = installClick(false)
    KARTTEST.modifiers.shift = true
    RaidSim.As(bramor, function()
        local icon = bramor.KART.LCWindows.CreateItemIcon(UIParent, 34)
        icon:SetItem(LINK)
        icon:GetScript("OnClick")(icon)
    end)
    T.eq(#handled, 0, "shift alone does nothing when chat-link is another key")
    T.eq(#inserted, 0, "shift alone does not use the alias while the new click exists")
    restoreClick()
    _G.IsModifiedClick = nil
    _G.HandleModifiedItemClick = nil
    KARTTEST.modifiers.shift = true
    local legacy = {}
    _G.ChatEdit_InsertLink = function(link) legacy[#legacy + 1] = link end
    RaidSim.As(bramor, function()
        local icon = bramor.KART.LCWindows.CreateItemIcon(UIParent, 34)
        icon:SetItem(LINK)
        icon:GetScript("OnClick")(icon)
    end)
    T.eq(legacy[1], LINK, "without the new click, shift still inserts the link")
    restoreClick()

    -- A coloured stand-in is not an item link. The history click must not
    -- hand it to the modifier helper. A real link still goes through.
    handled = installClick(true)
    RaidSim.As(bramor, function()
        bramor.KART.LH.CreateWindow()
        bramor.KART.LH.Refresh()
        local window = bramor.KART.LH.historyWindow
        local pageRows = window and window.rows or {}
        local hit, real
        for i = 1, #pageRows do
            local row = pageRows[i]
            if row.itemHit and row:IsShown() and type(row.itemLink) == "string"
                and row.itemLink:find("|Hitem:", 1, true) then
                hit = row.itemHit
                real = row.itemLink
                break
            end
        end
        T.truthy(hit, "the history row is still there")
        hit:GetParent().itemLink = "|cff00ff00Fake Item|r"
        hit:GetScript("OnMouseUp")(hit)
        T.eq(#handled, 0, "a coloured name is not inserted")
        hit:GetParent().itemLink = real
        hit:GetScript("OnMouseUp")(hit)
        T.eq(handled[1], real, "a real history link is still inserted")
        bramor.KART.LCPanel.Show()
        bramor.KART.LCPanel.Select(keyA)
        bramor.KART.LCPanel.Refresh()
        local other = bramor.KART.LCPanel.DropButton(keyB)
        T.truthy(other and other.icon, "the other drop has an icon")
        local prior = #handled
        other.icon:Click()
        T.eq(bramor.KART.LCPanel.Selected(), keyA,
            "a chat-link click on the panel icon does not select")
        T.eq(#handled, prior + 1, "a chat-link click on the panel icon still inserts")
    end)
    restoreClick()
    handled = installClick(false)
    KARTTEST.modifiers.shift = true
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Select(keyA)
        bramor.KART.LCPanel.Refresh()
        local other = bramor.KART.LCPanel.DropButton(keyB)
        other.icon:Click()
        T.eq(bramor.KART.LCPanel.Selected(), keyB,
            "shift alone still selects when chat-link is another key")
        T.eq(#handled, 0, "shift alone does not insert from the panel icon")
    end)
    restoreClick()
    _G.IsModifiedClick = nil
    _G.HandleModifiedItemClick = nil
    KARTTEST.modifiers.shift = true
    RaidSim.As(bramor, function()
        bramor.KART.LCPanel.Select(keyA)
        bramor.KART.LCPanel.Refresh()
        local other = bramor.KART.LCPanel.DropButton(keyB)
        other.icon:Click()
        T.eq(bramor.KART.LCPanel.Selected(), keyA,
            "without the new click, shift on the panel icon does not select")
    end)
    restoreClick()
    RaidSim.As(bramor, function()
        if bramor.KART.LH.historyWindow then bramor.KART.LH.historyWindow:Hide() end
    end)

    RaidSim.As(bramor, function()
        local _, epoch = bramor.KART.LH.EnsureStore()
        bramor.KART.LH.Put({
            id = "rc-bobby", winner = "Bobby", time = 1, epoch = epoch, item = "x",
            reason = "rc-only", exported = false,
        })
        local reasons = bramor.KART.LH.GetUniqueReasons()
        local liveBis, liveOnly = false, false
        for i = 1, #reasons do
            if reasons[i] == "BIS" then liveBis = true end
            if reasons[i] == "rc-only" then liveOnly = true end
        end
        T.eq(liveOnly, false, "the live log hides the stored reason")
        T.eq(liveBis, true, "the live log shows the answer text")
        local store = bramor.env.KART_LootHistory
        local kept
        for i = 1, #store do
            if store[i].id == keyA then kept = store[i] end
        end
        T.eq(kept and kept.winner, "Sinja", "the stored winner is the nickname")
        T.eq(kept and kept.player, "Sinja-TarrenMill", "the stored export name keeps the normalized realm")
        T.eq(kept and kept.exported, false, "a panel award starts unexported")
        T.eq(kept.winner:find("Player-", 1, true), nil, "the stored winner is not a guid")
        rows = bramor.KART.LH.VisibleRows()
    end)
    T.eq(seen(rows, "Bobby"), false, "the council view hides the RC row")
    T.eq(seen(rows, "Sinja"), true, "the council view shows the live winner")
    T.eq(seen(rows, "Sinja-TarrenMill"), false, "the window keeps the nickname")
    RaidSim.As(bramor, function()
        local prevNorm = bramor.env.GetNormalizedRealmName
        local prevRealm = bramor.env.GetRealmName
        bramor.env.GetNormalizedRealmName = function() return "TarrenMill" end
        bramor.env.GetRealmName = function() return "Tarren Mill" end
        local named = bramor.KART.LC.ExportName(SINJA)
        T.eq(named, "Sinja-TarrenMill",
            "the own realm keeps the normalized spelling")
        bramor.env.GetNormalizedRealmName = function() return "" end
        named = bramor.KART.LC.ExportName(SINJA)
        bramor.env.GetNormalizedRealmName = prevNorm
        bramor.env.GetRealmName = prevRealm
        T.eq(named, "Sinja-TarrenMill",
            "an empty normalized realm drops the spaces from the raw name")
        bramor.env.GetNormalizedRealmName = function() return "AzjolNerub" end
        bramor.env.GetRealmName = function() return "Azjol-Nerub" end
        named = bramor.KART.LC.ExportName(SINJA)
        T.eq(named, "Sinja-AzjolNerub", "the normalized realm drops the hyphen")
        bramor.env.GetNormalizedRealmName = function() return "" end
        named = bramor.KART.LC.ExportName(SINJA)
        T.eq(named, "Sinja-AzjolNerub", "the raw realm drops its hyphen")
        bramor.env.GetRealmName = function() return "Mal'Ganis" end
        named = bramor.KART.LC.ExportName(SINJA)
        T.eq(named, "Sinja-MalGanis", "the raw realm drops its apostrophe")
        local prevUnit = bramor.env.UnitName
        bramor.env.UnitName = function() return "Sinja", "Outland" end
        bramor.env.UnitFullName = function() return "Sinja", "Blackhand" end
        named = bramor.KART.LC.ExportName(SINJA)
        T.eq(named, "Sinja-Blackhand", "a foreign name keeps UnitFullName's realm")
        bramor.env.UnitName = prevUnit
        bramor.env.UnitFullName = nil
        bramor.env.GetNormalizedRealmName = prevNorm
        bramor.env.GetRealmName = prevRealm
    end)
    RaidSim.As(bramor, function()
        bramor.env.KART_Settings.rcCouncilMigrated = nil
        bramor.KART.RC.Enable()
        T.eq(bramor.env.KART_Settings.rcCouncilMigrated, true,
            "enable still migrates while the council is on")
        T.eq(bramor.KART.RC.IsActive(), false, "the council path keeps RC inactive")
    end)

    state = merrit.KART.LC.State()
    before = state.generation
    refill()
    RaidSim.As(corvin, function()
        T.eq(corvin.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = keyB,
            index = 3,
            senderNo = 1,
        }), true, "Corvin answers the drop that will be corrected")
    end)
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.AskAward(keyB, BRAMOR, "correct"), true,
            "a correction onto a missing answer is written")
        local cleared = merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyB)
        T.eq(cleared.winnerGUID, BRAMOR, "the correction names Bramor")
        T.is_nil(cleared.reason, "a missing answer clears the old reason")
        local clearedSent = RaidSim.Sent(sim, "CL_CORRECTED")
        local clearedEnv = merrit.KART.LC.Decode(clearedSent[#clearedSent].msg)
        T.is_nil(clearedEnv.body.reason, "a missing answer leaves the reason off the event")
        local clearedRow
        local clearedHistory = merrit.env.KART_LootHistory
        for i = 1, #clearedHistory do
            if clearedHistory[i].id == keyB then clearedRow = clearedHistory[i] end
        end
        T.eq(clearedRow and clearedRow.reason, "", "the stored row keeps no reason")
    end)
    RaidSim.As(alric, function()
        local beforeAsk = #RaidSim.Sent(sim, "CL_ASK")
        local beforeCorrect = #RaidSim.Sent(sim, "CL_CORRECTED")
        local keptTime, keptItem
        local prior = alric.env.KART_LootHistory
        for i = 1, #prior do
            if prior[i].id == keyB then
                prior[i].exported = true
                keptTime, keptItem = prior[i].time, prior[i].item
            end
        end
        T.eq(type(keptTime), "number", "the corrected row already has a time")
        local drop = alric.KART.LC.State().drops[keyB]
        local realLink = drop.link
        KARTTEST.AdvanceTime(60)
        drop.link = "item:mutant"
        alric.KART.LCPanel.Show()
        alric.KART.LCPanel.Select(keyB, CORVIN)
        alric.KART.LCPanel.CorrectButton():Click()
        local asksNow = RaidSim.Sent(sim, "CL_ASK")
        T.eq(#asksNow, beforeAsk + 1, "a council member asks the writer to correct")
        T.eq(#RaidSim.Sent(sim, "CL_CORRECTED"), beforeCorrect + 1,
            "the writer turns that ask into a correction")
        local sent = asksNow[#asksNow]
        local decoded = alric.KART.LC.Decode(sent.msg)
        T.eq(sent.channel, "WHISPER", "the correction ask is a whisper")
        T.eq(decoded.body.action, "correct", "the ask names the correction")
        T.eq(decoded.body.sessionId, "ui-win", "the ask names the open session")
        T.eq(decoded.body.dropKey, keyB, "the ask names the drop")
        T.eq(decoded.body.winnerGUID, CORVIN, "the ask names the new winner")
        T.eq(alric.KART.LCSession.Award(alric.KART.LC.State(), keyB).winnerGUID, CORVIN,
            "the correction names Corvin")
        T.eq(alric.KART.LCSession.Award(alric.KART.LC.State(), keyB).reason, "Upgrade",
            "the award adopts the new winner's answer")
        T.eq(alric.KART.LCSession.Award(alric.KART.LC.State(), keyA).winnerGUID, SINJA,
            "the other award stays Sinja's")
        local corrected = RaidSim.Sent(sim, "CL_CORRECTED")
        local carried = alric.KART.LC.Decode(corrected[#corrected].msg)
        T.eq(carried.body.reason, "Upgrade", "the correction carries the answer text")
        local stored
        local history = alric.env.KART_LootHistory
        for i = 1, #history do
            if history[i].id == keyB then stored = history[i] end
        end
        T.eq(stored and stored.winner, "Corvin", "a correction rewrites the stored winner")
        T.eq(stored and stored.player, alric.KART.LC.ExportName(CORVIN),
            "a correction rewrites the stored realm name")
        T.eq(stored and stored.reason, "Upgrade", "a correction rewrites the stored reason")
        T.eq(stored and stored.exported, false, "a correction waits for a new export")
        T.eq(stored and stored.time, keptTime, "a correction keeps the row time")
        T.eq(stored and stored.item, keptItem, "a correction keeps the row item")
        T.eq(stored and stored.item == "item:mutant", false,
            "a correction leaves the mutated link")
        drop.link = realLink
    end)
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Show()
        local beforeCorrect = #RaidSim.Sent(sim, "CL_CORRECTED")
        T.eq(merrit.KART.LC.AskAward(keyA, "Player-1096-0FFFFFFF", "correct"), false,
            "a correction stays inside the raid")
        T.eq(#RaidSim.Sent(sim, "CL_CORRECTED"), beforeCorrect,
            "an outsider is not a correction")
        T.eq(merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyA).winnerGUID, SINJA,
            "the outsider leaves Sinja's award")
        T.eq(merrit.KART.LCPanel.AwardButton():IsShown(), true,
            "the writer keeps the award button off the session list")
        T.eq(merrit.KART.LCPanel.AwardButton():IsEnabled(), false,
            "an awarded drop is not awarded again")
        T.eq(merrit.KART.LCPanel.TakeButton():IsShown(), true,
            "the writer keeps take-back off the session list")
        T.eq(merrit.KART.LCPanel.CorrectButton():IsShown(), true,
            "the writer keeps correct off the session list")
        T.eq(merrit.KART.LCPanel.BallotButton():IsShown(), false,
            "a ballot stays on the session list")
        local beforeAsk = #RaidSim.Sent(sim, "CL_ASK")
        local beforeTake = #RaidSim.Sent(sim, "CL_TAKEN_BACK")
        merrit.KART.LCPanel.Select(keyC, SINJA)
        merrit.KART.LCPanel.TakeButton():Click()
        T.eq(#RaidSim.Sent(sim, "CL_ASK"), beforeAsk,
            "the writer does not whisper her own take-back")
        T.eq(#RaidSim.Sent(sim, "CL_TAKEN_BACK"), beforeTake + 1,
            "the writer takes the award back")
        T.is_nil(merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyC),
            "the take-back clears the award")
        T.eq(hasId(merrit.env.KART_LootHistory, keyC), false,
            "a take-back drops the stored row")
        local function inject(body)
            local msg = merrit.KART.LC.Encode("CL_ASK", body, SINJA, MERRIT)
            local frame = merrit.AceComm.frame
            frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", msg,
                "WHISPER", "Sinja-TarrenMill")
        end
        local givenNow = #RaidSim.Sent(sim, "CL_GIVEN")
        local correctNow = #RaidSim.Sent(sim, "CL_CORRECTED")
        beforeTake = #RaidSim.Sent(sim, "CL_TAKEN_BACK")
        inject({
            kind = "CL_ASK",
            action = "takeback",
            dropKey = keyA,
            sessionId = "ui-win",
        })
        T.eq(#RaidSim.Sent(sim, "CL_TAKEN_BACK"), beforeTake,
            "a raider outside the council does not take an award back")
        inject({
            kind = "CL_ASK",
            action = "nope",
            dropKey = keyC,
            winnerGUID = CORVIN,
            sessionId = "ui-win",
        })
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), givenNow, "an unknown ask does not award")
        T.eq(#RaidSim.Sent(sim, "CL_CORRECTED"), correctNow, "an unknown ask does not correct")
        T.eq(#RaidSim.Sent(sim, "CL_TAKEN_BACK"), beforeTake, "an unknown ask does not take back")
        T.is_nil(merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyC),
            "an unknown ask leaves the open drop open")
        T.eq(merrit.KART.LCSession.Award(merrit.KART.LC.State(), keyA).winnerGUID, SINJA,
            "the forged take-back leaves Sinja's award")
        local child = merrit.KART.LCPanel.ScrollChild()
        local viewport = merrit.KART.LCPanel.ScrollFrame()
        local st = merrit.KART.LC.State()
        local extra = {}
        for i = 1, 10 do
            extra[i] = "Player-1096-000000" .. string.format("%02d", i)
            st.raid[extra[i]] = true
        end
        merrit.KART.LCPanel.Refresh()
        local listed = merrit.KART.LCPanel.CandidateRow(extra[1])
        T.eq(viewport:GetHeight() > 8 * listed:GetHeight(), true,
            "the list shows more than eight rows")
        T.eq(child:GetHeight() > viewport:GetHeight(), true, "the rest sits on the scroll child")
        T.eq(child, viewport:GetScrollChild(), "the rows are the scroll child")
        for i = 1, #extra do st.raid[extra[i]] = nil end
        merrit.KART.LCPanel.Refresh()
        local hand = merrit.KART.LCPanel.HandButton(ALRIC)
        T.truthy(hand.label:GetText():find("Alric", 1, true), "the pen button names the raider")
        T.eq(hand.label:GetText():find(ALRIC, 1, true), nil, "the pen button hides the guid")
        T.eq(merrit.KART.LCPanel.Hand(MERRIT), false, "the pen does not go to the writer")
        T.eq(merrit.KART.LCPanel.Hand("Player-1096-0FFFFFFF"), false,
            "the pen stays inside the raid")
        T.eq(merrit.KART.LCPanel.Hand(ALRIC), true, "the writer hands the pen on")
        T.eq(merrit.KART.LCPanel.EndSession(), false, "the previous writer cannot end")
    end)
    state = merrit.KART.LC.State()
    T.eq(state.writer, ALRIC, "the pen is Alric's")
    T.eq(state.generation, before + 1, "handing the pen advances the generation")
    T.eq(merrit.KART.LCSession.Award(state, keyA).holderGUID, BRAMOR,
        "the hand does not change the holder")
    refill()
    RaidSim.As(alric, function()
        local beforeTake = #RaidSim.Sent(sim, "CL_TAKEN_BACK")
        alric.KART.LCPanel.Show()
        T.eq(alric.KART.LCPanel.TakeButton():IsShown(), true,
            "the new writer still has take-back")
        alric.KART.LCPanel.Select(keyC, SINJA)
        alric.KART.LCPanel.TakeButton():Click()
        T.eq(#RaidSim.Sent(sim, "CL_TAKEN_BACK"), beforeTake,
            "a second take-back sends nothing")
        local live = alric.KART.LH.VisibleRows()
        T.eq(hasId(live, keyC), false, "a take-back hides the row at once")
        T.eq(hasId(live, keyA), true, "the other awards stay on the live log")
        T.is_nil(alric.KART.LCSession.Award(alric.KART.LC.State(), keyC),
            "the take-back clears the award")
        T.eq(alric.KART.LCSession.Award(alric.KART.LC.State(), keyA).winnerGUID, SINJA,
            "the first award is still Sinja's")
        T.eq(alric.KART.LCSession.Award(alric.KART.LC.State(), keyB).winnerGUID, CORVIN,
            "the correction is still Corvin's")
    end)
    RaidSim.As(bramor, function()
        local function label()
            return CreateFrame("Frame")
        end
        local function button()
            local b = CreateFrame("Button")
            b.text = CreateFrame("Frame")
            return b
        end
        T.is_nil(bramor.KART.LCSession.Award(bramor.KART.LC.State(), keyC),
            "the take-back reaches the other clients")
        local filtered = bramor.KART.LH.FilteredEntries()
        T.eq(hasId(filtered, keyC), false, "the history filter follows the take-back")
        T.eq(seen(filtered, "Bobby"), false, "the history filter skips the RC row")
        T.eq(seen(filtered, "Sinja"), true, "the history filter reads the live log")
        local players = bramor.KART.LH.GetUniquePlayers()
        local named = false
        for i = 1, #players do
            T.eq(players[i].label == "Bobby", false, "the player list skips the RC row")
            if players[i].label == "Sinja" then named = true end
        end
        T.eq(named, true, "the player list names the live winner")
        local json = bramor.KART.LH.BuildRCLootCouncilJSON()
        T.truthy(json:find("Sinja", 1, true), "the export reads the live log")
        T.truthy(json:find('"player":"Sinja-TarrenMill"', 1, true),
            "the full export names the character and the realm")
        T.eq(json:find("Bobby", 1, true), nil, "the export skips the RC row")
        local fresh = bramor.KART.LH.UnexportedEntries()
        T.eq(hasId(fresh, "rc-bobby"), true, "the export bookkeeping stays on the store")
        T.eq(hasId(fresh, keyA), true, "a panel award waits in the new export")
        T.eq(hasId(fresh, keyC), false, "a taken-back award is not waiting to export")
        T.eq(hasId(fresh, keyB), true, "a corrected award is still waiting to export")
        local cut = bramor.KART.LH.BuildRCLootCouncilJSON(fresh)
        T.truthy(cut:find('"player":"Sinja-TarrenMill"', 1, true),
            "the new export names the character and the realm")
        T.eq(cut:find(SINJA, 1, true), nil, "the new export does not use the guid")
        local window = {
            countText = label(),
            emptyLabel = label(),
            scrollFrame = CreateFrame("Frame"),
            scrollChild = CreateFrame("Frame"),
            pageIndicator = label(),
            prevPageBtn = button(),
            nextPageBtn = button(),
            rows = {},
            pageSize = 11,
        }
        bramor.KART.LH.historyWindow = window
        bramor.KART.LH.Refresh()
        T.eq(window.countText:GetText(), "2 von 2 Einträgen", "the counter counts the live log")
        bramor.KART.LH.historyWindow = nil
    end)
    RaidSim.As(alric, function()
        alric.KART.LCPanel.Show()
        alric.KART.LCPanel.EndButton():Click()
        KARTTEST.AcceptPopup("KART_LC_END_CONFIRM")
    end)
    state = alric.KART.LC.State()
    T.eq(state.closed, true, "the new writer ends the session")
    T.eq(state.generation, before + 1, "the end uses the new generation")
    T.eq(alric.KART.LCSession.Award(state, keyA).holderGUID, BRAMOR,
        "ending does not change the holder")
    T.eq(alric.KART.LCPanel.IsShown(), true, "the panel is open when the session ends")
    KARTTEST.AdvanceTime(0.3)
    T.eq(alric.KART.LCVote.IsShown(), false, "the end hides the vote window")
    T.eq(alric.KART.LCPanel.IsShown(), true, "the end leaves the panel open")
    T.eq(alric.KART.LCPanel.AwardButton():IsShown(), false,
        "the end hides the award button")
    T.eq(alric.KART.LCPanel.EndButton():IsShown(), false,
        "the end hides end session")
    local historyBtn = alric.KART.LCPanel.HistoryButton()
    T.eq(historyBtn and historyBtn:IsShown(), true, "history stays after the session ends")
    T.eq(historyBtn.tooltipText, alric.KART.L.LC_TIP_HISTORY, "history has a tooltip")
    T.eq(historyBtn.label:GetText(), "History", "history uses the english caption")
    RaidSim.As(alric, function() historyBtn:Click() end)
    T.eq(alric.KART.LH.historyWindow and alric.KART.LH.historyWindow:IsShown(), true,
        "history opens the loot history")
    RaidSim.As(alric, function() alric.KART.LH.Toggle() end)
    T.eq(alric.KART.LH.historyWindow:IsShown(), false, "a second toggle closes the loot history")

    local function laterSession()
        RaidSim.As(merrit, function()
            T.eq(merrit.KART.LC.Broadcast({
                kind = "CL_OPENED",
                logNo = 1,
                generation = 1,
                sessionId = "ui-later",
                encounter = 3211,
                killedAt = 9300,
                drops = { { itemID = 249309, copy = 1 } },
                raid = { BRAMOR, MERRIT },
                writer = MERRIT,
            }), true, "a later session opens on its own drops")
        end)
        KARTTEST.AdvanceTime(0.3)
        RaidSim.As(bramor, function()
            local function rowFor(list, id)
                for i = 1, #list do
                    if list[i].id == id then return list[i] end
                end
            end
            local live = bramor.KART.LH.VisibleRows()
            local keptRow = rowFor(live, keyB)
            T.eq(hasId(live, keyC), false, "a later session does not show a taken-back award")
            T.eq(keptRow and keptRow.winner, "Corvin",
                "a later session keeps the corrected winner")
            T.eq(keptRow and keptRow.player, bramor.KART.LC.ExportName(CORVIN),
                "a later session keeps the corrected realm name")
            T.eq(keptRow and keptRow.reason, "Upgrade",
                "a later session keeps the corrected reason")
            local fresh = bramor.KART.LH.UnexportedEntries()
            T.eq(hasId(fresh, keyC), false, "a taken-back award stays out of the export bookkeeping")
            T.eq(hasId(fresh, keyB), true, "a corrected award stays in the export bookkeeping")
            local filtered = bramor.KART.LH.FilteredEntries()
            T.eq(hasId(filtered, keyC), false, "the history filter keeps a take-back")
            local json = bramor.KART.LH.BuildRCLootCouncilJSON()
            T.eq(json:find(keyC, 1, true), nil, "the export leaves a taken-back drop out")
            T.truthy(json:find(bramor.KART.LC.ExportName(CORVIN), 1, true),
                "the export names the corrected winner")
        end)
    end
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({
            council = true, distributor = MERRIT, buttons = { "Later" },
        }), true, "a sheet after the end publishes")
    end)
    RaidSim.As(alric, function()
        T.eq(alric.env.KART_Settings.lcSheet.buttons[1], "Later",
            "the live sheet took the new word")
        T.eq(alric.KART.LCVote.Labels()[1], "BIS",
            "a closed session keeps the buttons it opened with")
        alric.KART.LCPanel.Select(keyB)
        alric.KART.LCPanel.Refresh()
        T.eq(alric.KART.LCPanel.CandidateRow(SINJA).cols.answer:GetText(), "BIS",
            "the closed panel still names the session answer")
    end)
    laterSession()

    RaidSim.As(alric, function() alric.KART.LCPanel.Hide() end)
    RaidSim.As(sinja, function()
        sinja.KART.LCVote.Hide()
        sinja.KART.LCPanel.Hide()
    end)
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Hide()
        merrit.KART.LCVote.Hide()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-bare",
            encounter = 3207,
            killedAt = 8000,
            drops = { { itemID = 249305, copy = 1 } },
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT,
        }), true, "a session without a council hash opens")
    end)
    KARTTEST.AdvanceTime(0.3)
    T.eq(sinja.KART.LCVote.IsShown(), true, "an open shows the vote window to every raider")
    T.eq(sinja.KART.LCPanel.IsShown(), false, "an open does not show the panel outside the council")
    T.eq(alric.KART.LCVote.IsShown(), true, "an open shows the vote window to a council member")
    T.eq(alric.KART.LCPanel.IsShown(), false, "a session without a council does not open the panel")
    T.eq(merrit.KART.LCPanel.IsShown(), true, "the writer sees the panel even off the list")
    T.eq(merrit.KART.LCVote.IsShown(), true, "the writer sees the vote window")
    RaidSim.As(sinja, function()
        sinja.env.SlashCmdList.KART(" council ")
    end)
    -- Max, 2026-12-24: without the allView rule the slash keeps the panel council-only.
    T.eq(sinja.KART.LCPanel.IsShown(), false, "the slash does not open the panel outside the council")
    T.eq(sinja.KART.LCTrade.IsShown(), true, "the slash opens the trade window")
    T.eq(alric.env.KART_Settings.rcCouncilMembers, "Alric", "the local council field is still set")
    RaidSim.As(alric, function()
        local accepted = alric.KART.LC.SendFree({
            kind = "CL_BALLOT",
            dropKey = key(249305, 1, 3207, 8000),
            candidate = SINJA,
            senderNo = 1,
        })
        T.eq(accepted, false, "a hash without a council rejects the ballot")
    end)
    RaidSim.As(merrit, function()
        local beforeGiven = #RaidSim.Sent(sim, "CL_GIVEN")
        local bareKey = key(249305, 1, 3207, 8000)
        local forged = merrit.KART.LC.Encode("CL_ASK", {
            kind = "CL_ASK", dropKey = bareKey, winnerGUID = SINJA,
            sessionId = "ui-bare",
        }, ALRIC, MERRIT)
        local frame = merrit.AceComm.frame
        frame:GetScript("OnEvent")(frame, "CHAT_MSG_ADDON", "KARTCL", forged,
            "WHISPER", "Alric-TarrenMill")
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), beforeGiven,
            "a raider off the session list does not award")
        T.is_nil(merrit.KART.LCSession.Award(merrit.KART.LC.State(), bareKey),
            "that ask leaves the bare drop open")
    end)

    reset()
    refill()
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-gear",
            encounter = GEAR_ENC,
            killedAt = 6000,
            drops = { { itemID = GEAR_ITEM, copy = 1 } },
            raid = { BRAMOR, MERRIT, ALRIC, SINJA },
            writer = MERRIT,
        }), true, "the gear session opens during lockdown")
    end)
    state = merrit.KART.LC.State()
    T.eq(state.loadouts[MERRIT].senderNo, 1, "the local gear row is sender 1")
    n = gearFrom(MERRIT)
    T.eq(n, 0, "lockdown sends no gear from the writer")
    _G.C_ChatInfo.InChatMessagingLockdown = savedLockdown
    refill()
    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Show()
        merrit.KART.LCPanel.EndButton():Click()
        KARTTEST.AcceptPopup("KART_LC_END_CONFIRM")
    end)
    n, no, prefix = gearFrom(MERRIT)
    T.eq(n, 1, "the click sends the writer's gear once")
    T.eq(no, 2, "the click uses the next sender number")
    T.eq(prefix, "KARTCLB", "gear stays on the bulk prefix")
    T.eq(merrit.KART.LC.State().loadouts[MERRIT].senderNo, 2, "the local row advances")

    local function buttons()
        local BTN = 249304
        local BTN_ENC = 3206
        local BTN_AT = 7000
        local custom = { "Main", "a|b", "x:y,z" }
        local bkey = key(BTN, 1, BTN_ENC, BTN_AT)
        local sent, held, oversized, published, hash, labels

        refill()
        sent = #RaidSim.Sent(sim, "KA_SHEET")
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = { "A", "" },
            }), false, "an empty label is refused")
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT,
                buttons = { "A", "B", "C", "D", "E", "F", "G" },
            }), false, "seven labels are refused")
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = { "Only" }, transmog = 2,
            }), false, "a mark past the list is refused")
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = {},
            }), false, "an empty list is refused")
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT,
                buttons = { "BIS", "Upgrade", "Offspec", "Other", "Transmog" },
                transmog = 5,
            }), true, "the built-in list publishes")
        end)
        T.eq(#RaidSim.Sent(sim, "KA_SHEET"), sent + 1, "only the accepted sheet is sent")
        T.is_nil(alric.env.KART_Settings.lcSheet.buttons, "the default list is not stored")
        T.deep_eq(alric.env.KART_Settings.lcSheet.councilList, { ALRIC },
            "the peer stores the council list")
        T.eq(alric.KART.LC.SheetHash(), "1:" .. MERRIT .. ":::" .. ALRIC,
            "the default hash names the council and no buttons")
        T.eq(alric.KART.LC.PassIndex(), 1, "pass is index 1 on the peer")

        RaidSim.As(bramor, function()
            published = bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT,
                buttons = { string.rep("N", 30) },
            })
        end)
        T.eq(published, true, "a long label publishes")
        T.eq(alric.env.KART_Settings.lcSheet.buttons[1], string.rep("N", 24),
            "the peer stores the label cut to 24")
        T.is_nil(alric.env.KART_Settings.lcSheet.transmog, "that list has no transmog mark")

        RaidSim.As(bramor, function()
            published = bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = custom, transmog = 2,
            })
        end)
        T.eq(published, true, "the custom list publishes")
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom, "the peer stores the custom list")
        T.eq(alric.env.KART_Settings.lcSheet.transmog, 2, "the peer stores the mark")
        hash = alric.KART.LC.SheetHash()
        T.truthy(hash:find("a|b", 1, true), "the hash keeps one pipe")
        T.truthy(hash:find("x%3Ay%2Cz", 1, true), "colon and comma are escaped on the wire")

        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:0:" .. MERRIT .. ":%ZZ:9:77",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.eq(alric.env.KART_Settings.lcSheet.council, true, "a bad list does not flip the sheet")
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom, "a bad list drops the whole sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:1:" .. MERRIT .. ":::%ZZ:78",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.councilList, { ALRIC },
            "a bad council blob drops the whole sheet")
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom, "a bad council blob keeps the buttons")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:0:" .. MERRIT .. ":BIS,:5:79",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom,
            "a trailing comma drops the button sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:1:" .. MERRIT .. ":::" .. ALRIC .. ",:80",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.councilList, { ALRIC },
            "a trailing comma drops the council sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:0:" .. MERRIT .. ":ABCDEFGHIJKLMNOPQRSTUVWXY:1:81",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom,
            "a 25 byte label drops the sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:0:" .. MERRIT .. ":A,B,C,D,E,F,G::82",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom,
            "seven labels drop the sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:1:" .. MERRIT .. ":::Sinja:83",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.councilList, { ALRIC },
            "a council name that is not a player guid drops the sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:1:" .. MERRIT .. ":::Player-" .. string.rep("A", 74) .. ":84",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.councilList, { ALRIC },
            "a council guid longer than 80 bytes drops the sheet")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:0:" .. MERRIT .. ":BIS,Upgrade,::85",
                bramor.KASC:DefaultChannel(), nil, { prio = "NORMAL", guaranteed = true })
        end)
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, custom,
            "a list that ends with a comma drops the sheet")
        T.eq(alric.env.KART_Settings.lcSheet.transmog, 2,
            "a list that ends with a comma keeps the mark")
        RaidSim.As(alric, function()
            local saved = alric.env.KART_Settings.lcSheet
            local kept = saved.councilList
            local beforeHash = alric.KART.LC.SheetHash()
            local torn = { ALRIC, { nested = true }, 7, string.rep("P", 81), "not-a-player" }
            for i = 1, 40 do
                torn[#torn + 1] = string.format("Player-1096-%04X", i)
            end
            saved.councilList = torn
            local loaded = pcall(function() alric.KART.LC.Load() end)
            T.eq(loaded, true, "a torn council list does not throw")
            local walked = alric.KART.LC.SheetHash()
            T.truthy(walked:find(ALRIC, 1, true), "a torn council list keeps Alric")
            T.truthy(walked:find("Player-1096-0027", 1, true),
                "the fortieth name is kept")
            T.eq(walked:find("Player-1096-0028", 1, true), nil,
                "the council list stops at forty names")
            saved.councilList = kept
            alric.KART.LC.Load()
            T.eq(alric.KART.LC.SheetHash(), beforeHash:gsub("^([01]):[^:]*:", "%1::", 1),
                "the saved sheet is restored without the distributor")
            -- The rest of this case still opens under the name that was live.
            alric.KART.LC.SetSheet({ distributor = MERRIT })
            saved.distributor = MERRIT
        end)

        refill()
        RaidSim.As(merrit, function()
            T.eq(merrit.KART.LC.Broadcast({
                kind = "CL_OPENED",
                logNo = 1,
                generation = 1,
                sessionId = "ui-btn",
                encounter = BTN_ENC,
                killedAt = BTN_AT,
                drops = { { itemID = BTN, copy = 1 } },
                raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
                writer = MERRIT,
                sheetHash = hash,
            }), true, "the button session opens on that hash")
        end)
        RaidSim.As(alric, function()
            alric.KART.LCVote.Show()
            alric.KART.LCVote.Note():SetText("")
            labels = alric.KART.LCVote.Labels()
            T.eq(labels[1], "Main", "the window shows the session list")
            T.eq(labels[2], "a||b", "the window doubles the pipe")
            T.eq(labels[3], "x:y,z", "the window shows colon and comma")
            T.eq(alric.KART.LCVote.AnswerButton(1, 3).label:GetText(), "a||b",
                "the painted button doubles the pipe")
            T.eq(alric.KART.LCVote.TransmogIndex(), 3, "the mark is answer 3")
            T.eq(alric.KART.LCVote.PassIndex(), 1, "pass stays index 1 on the custom list")
            T.eq(alric.KART.LCVote.AnswerButton(1, 1).label:GetText(), "Pass",
                "the pass button stays Pass")
            alric.KART.LCVote.AnswerButton(1, 2):Click()
        end)
        state = alric.KART.LC.State()
        T.eq(state.answers[bkey][ALRIC].index, 2, "the first button is answer 2")
        T.eq(state.answers[bkey][ALRIC].senderNo, 1, "that click is sender 1")
        T.is_nil(state.answers[bkey][ALRIC].note, "an empty note is nil")
        RaidSim.As(alric, function()
            alric.KART.LCVote.CardButton(1):Click()
        end)
        state = alric.KART.LC.State()
        T.eq(state.answers[bkey][ALRIC].index, 1, "the pass button sends the fixed index")
        T.eq(state.answers[bkey][ALRIC].senderNo, 2, "the second click is sender 2")
        RaidSim.As(alric, function()
            alric.KART.LCSession.TakeLoose(alric.KART.LC.State(), {
                kind = "CL_ANSWER", dropKey = bkey, playerGUID = ALRIC,
                senderGUID = MERRIT, senderNo = 1, index = 3,
            }, { [MERRIT] = true })
            alric.KART.LCVote.CardButton(1):Click()
        end)
        state = alric.KART.LC.State()
        T.eq(state.answers[bkey][ALRIC].index, 1, "a later click still lands after a council answer")
        T.eq(state.answers[bkey][ALRIC].senderNos[ALRIC], 3,
            "the next number follows this sender, not the last arrival")
        T.eq(state.sheetHash, hash, "the session keeps the hash it opened with")

        RaidSim.As(bramor, function()
            published = bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = { "Later" },
            })
        end)
        T.eq(published, true, "a later list publishes")
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, { "Later" },
            "the peer stores the later list")
        T.eq(alric.KART.LC.State().sheetHash, hash, "the open session keeps its hash")
        RaidSim.As(alric, function()
            alric.KART.LCVote.Show()
            labels = alric.KART.LCVote.Labels()
        end)
        T.eq(labels[1], "Main", "the window keeps the session buttons")
        T.eq(labels[2], "a||b", "the window keeps the escaped pipe")
        T.eq(#labels, 3, "the later list does not resize the window")
        T.eq(alric.KART.LCVote.TransmogIndex(), 3, "the window keeps the session mark")

        local longs = {}
        for i = 1, 6 do longs[i] = string.rep("%", 24) end
        sent = #RaidSim.Sent(sim, "KA_SHEET")
        oversized = sim.oversized and #sim.oversized or 0
        held = bramor.KASC.diag.sendHeldBack
        _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = longs, transmog = 1,
            }), true, "the long list is accepted")
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = longs, transmog = 1,
            }), true, "the same long list is accepted again")
        end)
        T.eq(bramor.KASC.diag.sendHeldBack, held + 2, "the nonce keeps both guaranteed copies")
        T.eq(#RaidSim.Sent(sim, "KA_SHEET"), sent, "lockdown does not send the long sheet")
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, { "Later" },
            "the peer still has the list from before the hold")
        _G.C_ChatInfo.InChatMessagingLockdown = savedLockdown
        refill()
        RaidSim.As(bramor, function()
            bramor.KASC:OnEncounterEnd()
        end)
        T.eq(sim.oversized and #sim.oversized or 0, oversized, "the long sheet is split under 255")
        local sheets = RaidSim.Sent(sim, "KA_SHEET")
        T.eq(#sheets, sent + 2, "both copies leave after the hold")
        T.eq(#sheets[#sheets].msg > 255, true, "the sheet payload is longer than one chunk")
        T.truthy(sheets[#sheets].msg:match(":%d+$"), "the nonce is still the last field")
        T.truthy(sheets[#sheets - 1].msg:match(":%d+$"), "the first copy ends with its nonce")
        T.eq(sheets[#sheets].msg == sheets[#sheets - 1].msg, false, "the two nonces differ")
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, longs, "the peer stores the long list")
        T.eq(alric.env.KART_Settings.lcSheet.transmog, 1, "the peer stores the long list's mark")
        T.eq(#alric.env.KART_Settings.lcSheet.buttons[1], 24, "each long label is 24 bytes")
        RaidSim.As(alric, function()
            alric.KART.LCVote.Show()
            labels = alric.KART.LCVote.Labels()
        end)
        T.eq(labels[1], "Main", "the held sheet does not repaint the open session")

        local wrapLink = "|cff0070dd|Hitem:" .. string.rep("9", 80) .. "|h[A]|h|r"
        RaidSim.As(merrit, function()
            local sheetHash = merrit.KART.LC.SheetHash()
            T.eq(merrit.KART.LC.Broadcast({
                kind = "CL_OPENED",
                logNo = 1,
                generation = 1,
                sessionId = "ui-wrap",
                encounter = 3209,
                killedAt = 9100,
                drops = { { itemID = 249307, copy = 1, link = wrapLink } },
                raid = { BRAMOR, MERRIT, ALRIC },
                writer = MERRIT,
                sheetHash = sheetHash,
            }), true, "the long buttons open on their own session")
        end)
        RaidSim.As(alric, function()
            alric.KART.LCVote.Show()
            local window = alric.KART.LCVote.Window()
            local card = alric.KART.LCVote.CardFrame(1)
            local name = card.name
            local point = name:GetPoint(1)
            T.eq(point, "TOPLEFT", "the item name hangs from the top left")
            T.eq(name:GetWordWrap(), false, "the item name does not wrap")
            T.eq(name:GetStringWidth() < #name:GetText() * 6, true,
                "the measure skips colour and hyperlink codes")
            local function inside(btn, label)
                T.truthy(btn and btn:IsShown(), label .. " is shown")
                T.eq(btn:GetLeft() >= card:GetLeft() - 0.5, true, label .. " stays inside the card")
                T.eq(btn:GetRight() <= card:GetRight() + 0.5, true, label .. " stays inside the card")
                T.eq(btn:GetLeft() >= window:GetLeft() - 0.5, true, label .. " stays inside the window")
                T.eq(btn:GetRight() <= window:GetRight() + 0.5, true, label .. " stays inside the window")
            end
            inside(alric.KART.LCVote.AnswerButton(1, 1), "pass")
            for i = 1, 6 do
                inside(alric.KART.LCVote.AnswerButton(1, i + 1), "answer " .. i)
            end
            local pass = alric.KART.LCVote.AnswerButton(1, 1)
            T.eq(card.btnZone:GetHeight() > pass:GetHeight(), true,
                "the long labels take more than one row")
            local edge = "|cff0070dd|Hitem:1|h" .. string.rep("X", 54) .. "|h|r"
            local st = alric.KART.LC.State()
            for _, drop in pairs(st.drops) do
                if type(drop) == "table" then drop.link = edge end
            end
            alric.KART.LCVote.Refresh()
            name = alric.KART.LCVote.CardFrame(1).name
            local shown = name:GetText()
            T.eq(select(2, shown:gsub("|H", "")), 1, "the long link opens once")
            T.eq(select(2, shown:gsub("|h", "")), 2, "the long link closes both bars")
            T.truthy(shown:find("|h" .. string.rep("X", 54) .. "|h|r", 1, true),
                "the long link is intact")
            T.eq(name:GetWordWrap(), false, "the clipped name does not wrap")
            local longNote = string.rep("n", 500)
            local dropKey
            for dropId in pairs(st.drops) do dropKey = dropId end
            st.answers[dropKey] = st.answers[dropKey] or {}
            st.answers[dropKey][UnitGUID("player")] = { index = 2, note = longNote }
            name:SetText("destroyed")
            alric.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 20,
            })
            alric.KART.LCWindows.Layout()
            local painted = alric.KART.LCVote.CardFrame(1)
            shown = painted.name:GetText()
            T.eq(shown:find("destroyed", 1, true), nil, "layout paints the item name again")
            T.truthy(shown:find("|h" .. string.rep("X", 54) .. "|h|r", 1, true),
                "a 500-character note leaves the link intact")
            T.eq(shown:find(longNote, 1, true), nil, "the item name does not carry the note")
            T.eq(painted.noteBox:GetText(), string.rep("n", 120),
                "the note box keeps 120 characters")
            T.eq(window.progressBadge.text:GetText(), "1/1",
                "a tall header uses the short count")
            alric.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
            })
            alric.KART.LCWindows.Layout()
            T.eq(alric.KART.LCVote.CardFrame(1).name:GetText(), shown,
                "a smaller font sets the same name again")
            T.eq(window.progressBadge.text:GetText(), "1/1 answered",
                "a short header spells out the count")
            T.eq(window.testTag:IsShown(), false, "a live session hides the test tag")
            painted.noteBox:SetFocus()
            painted.noteBox:SetText("half typed")
            painted.noteBox:GetScript("OnTextChanged")(painted.noteBox)
            alric.KART.LCVote.Refresh()
            T.eq(painted.noteBox:GetText(), "half typed", "a focused note is not replaced")
            painted.noteBox:ClearFocus()
            alric.KART.LCVote.Refresh()
            T.eq(painted.noteBox:GetText(), "half typed",
                "an unsent note stays after the focus leaves")
        end)
    end
    buttons()

    RaidSim.As(merrit, function()
        merrit.KART.LCVote.Hide()
        merrit.KART.LCPanel.Hide()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-both",
            encounter = 3208,
            killedAt = 9000,
            drops = { { itemID = 249306, copy = 1 } },
            raid = { BRAMOR, MERRIT, ALRIC, SINJA },
            writer = MERRIT,
        }), true, "an open and an end share one burst")
        local st = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_ENDED",
            logNo = st.logNo + 1,
            generation = st.generation,
            sessionId = st.sessionId,
        }), true, "the end rides in the same burst")
    end)
    KARTTEST.AdvanceTime(0.3)
    T.eq(merrit.KART.LCPanel.IsShown(), true, "the end does not erase the open")
    T.eq(merrit.KART.LCVote.IsShown(), false, "the end still hides the vote window")

    RaidSim.As(merrit, function()
        merrit.KART.LCVote.Hide()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-reset",
            encounter = 3210,
            killedAt = 9200,
            drops = { { itemID = 249308, copy = 1 } },
            raid = { BRAMOR, MERRIT },
            writer = MERRIT,
        }), true, "a reset can still see an open")
    end)
    RaidSim.As(merrit, function()
        merrit.KART.LC.Reset()
    end)
    KARTTEST.AdvanceTime(0.3)
    T.eq(merrit.KART.LCVote.IsShown(), false, "a reset forgets the open")

    reset()
    refill()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the close session uses the default buttons")
    end)
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-vote-close",
            encounter = 3211,
            killedAt = 9300,
            drops = {
                { itemID = 249311, copy = 1 },
                { itemID = 249312, copy = 1 },
                { itemID = 249313, copy = 1 },
                { itemID = 249314, copy = 1 },
            },
            raid = { BRAMOR, MERRIT, ALRIC },
            writer = MERRIT,
            sheetHash = merrit.KART.LC.SheetHash(),
        }), true, "four drops open for the close button")
    end)
    RaidSim.As(alric, function()
        local en = alric.KART.L
        local de = bramor.KART.L
        local samples = {
            string.format(en.LC_PANEL_PROGRESS, 1, 4),
            string.format(de.LC_PANEL_PROGRESS, 1, 4),
            en.LC_PANEL_OPEN,
            de.LC_PANEL_OPEN,
            string.format(en.LC_PANEL_AWARDED, "Sinja-TarrenMill"),
            string.format(de.LC_PANEL_AWARDED, "Sinja-TarrenMill"),
            string.format(en.LC_VOTE_ANSWERED, 1, 4),
            string.format(de.LC_VOTE_ANSWERED, 1, 4),
            string.format(en.LC_VOTE_CHOSEN, en.LC_BTN_UPGRADE),
            string.format(en.LC_VOTE_CHOSEN, en.LC_BTN_OFFSPEC),
            string.format(de.LC_VOTE_CHOSEN, de.LC_BTN_UPGRADE),
            string.format(de.LC_VOTE_CHOSEN, de.LC_BTN_OFFSPEC),
        }
        local function fitBadge(size, text, label)
            alric.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = size,
            })
            local badge = alric.KART.LCWindows.CreateBadge(UIParent)
            badge.maxW = 40
            badge:SetBadge(text, 0.35, 0.75, 0.35, 0.22)
            local tw = badge.text:GetUnboundedStringWidth()
            local want = tw + 16
            if want < badge:GetHeight() then want = badge:GetHeight() end
            T.eq(math.abs(badge:GetWidth() - want) <= 0.5, true,
                label .. " at " .. size .. " is the text plus padding")
            T.eq(badge.text:GetWidth() + 0.5 >= tw, true,
                label .. " at " .. size .. " is not clipped")
            badge:Hide()
        end
        for i = 1, #samples do
            fitBadge(13, samples[i], "badge " .. i)
            fitBadge(20, samples[i], "badge " .. i)
        end
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 15, contentSize = 13,
        })
        alric.KART.LCVote.Show()
        local keys = {}
        local drops = alric.KART.LC.State().drops or {}
        for id in pairs(drops) do keys[#keys + 1] = id end
        table.sort(keys)
        T.eq(#keys, 4, "the close session has four drops")
        for i = 1, 2 do
            T.eq(alric.KART.LC.SendFree({
                kind = "CL_ANSWER",
                dropKey = keys[i],
                index = 3,
                note = "",
                senderNo = 1,
            }), true, "answer " .. i .. " is an upgrade")
        end
        alric.KART.LCVote.Refresh()
        local named = false
        for i = 1, 4 do
            local card = alric.KART.LCVote.CardFrame(i)
            local status = card and card.status
            local written = status and status.text and status.text:GetText() or ""
            if written:find("Upgrade", 1, true) then
                named = true
                local tw = status.text:GetUnboundedStringWidth()
                T.eq(tw <= status:GetWidth() + 0.5, true, "the vote badge holds Upgrade")
                T.truthy(written:find("|T", 1, true), "the vote badge keeps the ready-check mark")
            end
        end
        T.eq(named, true, "a card shows the chosen upgrade")
        local window = alric.KART.LCVote.Window()
        T.eq(window.title:GetText(), "Loot", "the vote window is titled Loot")
        T.eq(window.close.tooltipText, en.LC_TIP_VOTE_MIN,
            "close says it will minimize while answers are missing")
        window.close:GetScript("OnClick")(window)
        T.eq(alric.KART.LCVote.IsShown(), true, "unanswered drops keep the vote window")
        T.eq(alric.KART.LCWindows.Minimized(window), true, "close minimizes the vote window")
        T.eq(window.progressBadge.text:GetText(), "2/4", "the bar keeps the short count")
        T.eq(window.scroll:IsShown(), false, "the minimized vote window hides the cards")
        alric.KART.LCPanel.Show()
        local panel = alric.KART.LCPanel.Window()
        panel.close:GetScript("OnClick")(panel)
        T.eq(alric.KART.LCPanel.IsShown(), true, "an open drop keeps the panel")
        T.eq(alric.KART.LCWindows.Minimized(panel), true, "the panel close leaves the bar")
        T.eq(alric.env.KART_Settings.lcPanelMin ~= true, true,
            "the panel close does not save the minimize")
        alric.KART.LCWindows.SetMinimized(panel, false)
        alric.KART.LCPanel.Hide()
        alric.KART.LCTrade.Show()
        local tradeFrame = alric.KART.LCTrade.Frame()
        tradeFrame.close:GetScript("OnClick")(tradeFrame)
        T.eq(alric.KART.LCTrade.IsShown(), false, "the trade close button still closes")
        for i = 3, 4 do
            T.eq(alric.KART.LC.SendFree({
                kind = "CL_ANSWER",
                dropKey = keys[i],
                index = 3,
                note = "",
                senderNo = 1,
            }), true, "answer " .. i .. " finishes the list")
        end
        alric.KART.LCVote.Refresh()
        T.eq(window.close.tooltipText, en.LC_TIP_VOTE_CLOSE,
            "close says it will close once every drop is answered")
        window.close:GetScript("OnClick")(window)
        T.eq(alric.KART.LCVote.IsShown(), false, "a finished vote closes")
    end)
    reset()
    refill()
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "ui-vote-ended",
            encounter = 3212,
            killedAt = 9400,
            drops = {
                { itemID = 249315, copy = 1 },
                { itemID = 249316, copy = 1 },
            },
            raid = { BRAMOR, MERRIT, ALRIC },
            writer = MERRIT,
            sheetHash = merrit.KART.LC.SheetHash(),
        }), true, "a second session opens with two drops")
        local st = merrit.KART.LC.State()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_ENDED",
            logNo = st.logNo + 1,
            generation = st.generation,
            sessionId = st.sessionId,
        }), true, "the second session ends with a drop still open")
    end)
    KARTTEST.AdvanceTime(0.3)
    RaidSim.As(alric, function()
        alric.KART.LCVote.Show()
        local window = alric.KART.LCVote.Window()
        T.eq(window.close.tooltipText, alric.KART.L.LC_TIP_VOTE_CLOSE,
            "close says it will close after the session ends")
        window.close:GetScript("OnClick")(window)
        T.eq(alric.KART.LCVote.IsShown(), false, "a closed session really closes")
        alric.KART.LCWindows.SetMinimized(window, false)
    end)

    do
        local HEAD = 249310
        local HELM = "|cff0070dd|Hitem:249310::::::::80:250::11:1:1:::::|h[Helm]|h|r"
        local ALT = "|cff0070dd|Hitem:249311::::::::80:250::11:1:1:::::|h[OtherHelm]|h|r"
        local keptHelm = KARTTEST.inventory[1]
        local keptLoc = KARTTEST.equipLocs[HEAD]
        KARTTEST.inventory[1] = HELM
        KARTTEST.equipLocs[HEAD] = "INVTYPE_HEAD"
        -- Only a piece of a set counts in the tier column. No armor type, so nobody passes.
        for id, link in pairs({ [HEAD] = HELM, [HEAD + 1] = ALT }) do
            KARTTEST.AddItem({ id = id, name = "Helm", link = link, classID = 4, subclassID = 0,
                equipLoc = "INVTYPE_HEAD", bind = 1, quality = 4, ilvl = 200, setID = 1980 })
        end
        reset()
        refill()
        for _, client in ipairs(sim.clients) do
            client.env.KART_Settings.lcPanelMin = false
        end
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
                "the live session publishes the council again")
        end)
        local hash = merrit.KART.LC.SheetHash()
        RaidSim.As(merrit, function()
            T.eq(merrit.KART.LC.Broadcast({
                kind = "CL_OPENED",
                logNo = 1,
                generation = 1,
                sessionId = "ui-own",
                encounter = 3212,
                killedAt = 9400,
                drops = {
                    { itemID = HEAD, copy = 1 },
                    { itemID = HEAD, copy = 2 },
                    { itemID = HEAD, copy = 3 },
                },
                raid = { BRAMOR, MERRIT, ALRIC, SINJA },
                writer = MERRIT,
                sheetHash = hash,
            }), true, "the own-row session opens")
        end)
        KARTTEST.AdvanceTime(0.3)
        local ownKey = key(HEAD, 1, 3212, 9400)
        local function ownRow(client, guid)
            local row
            RaidSim.As(client, function()
                client.env.KART_Settings.lcPanelMin = false
                local windows = client.KART.LCWindows
                if windows.SetMinimized then windows.SetMinimized(client.KART.LCPanel.Window(), false) end
                client.KART.LCPanel.Show()
                client.KART.LCPanel.Select(ownKey)
                client.KART.LCPanel.Refresh()
                row = client.KART.LCPanel.CandidateRow(guid)
            end)
            return row
        end
        local function showsOwnGear(client, guid, who)
            local row = ownRow(client, guid)
            T.truthy(row, who .. " has a row")
            if not row then return end
            local dash = client.KART.L.LC_DASH
            T.eq(row.gearLinks and row.gearLinks[1], HELM, who .. " wears the helm on their own row")
            T.eq(row.cols.gear:GetText() == dash, false, who .. " does not show a dash for gear")
            T.eq(row.cols.tier:GetText(), "1/5", who .. " counts the tier piece")
            T.eq(row.cols.tier:GetText() == dash, false, who .. " does not show a dash for tier")
        end
        showsOwnGear(merrit, MERRIT, "the writer")
        showsOwnGear(alric, ALRIC, "a council member")

        RaidSim.As(alric, function()
            local window = alric.KART.LCPanel.Window()
            local badge = window.progressBadge
            local titleRight = window.title:GetRight()
            local badgeLeft = badge:GetLeft()
            T.eq(type(titleRight) == "number" and type(badgeLeft) == "number"
                and titleRight <= badgeLeft + 0.5, true,
                "the progress badge is placed before the title is capped")
            local status = window.dropHeadStatus
            T.is_nil(status.maxW, "the drop status badge is not capped")
            if status and status.text and status.GetWidth then
                local textW = status.text:GetStringWidth() or 0
                T.eq(status:GetWidth() >= textW, true, "the status badge fits its text")
            end
            badge.tooltipText = "Awarded to someone with a very long note"
            badge:GetScript("OnEnter")(badge)
            T.eq(GameTooltip:TipLines()[1].wrap, true, "a panel badge tip wraps")
            badge:GetScript("OnLeave")()
            badge.tooltipText = nil
            local voteBadge = alric.KART.LCVote.Window().progressBadge
            voteBadge.tooltipText = "Your class cannot use this item, and the line is long"
            voteBadge:GetScript("OnEnter")(voteBadge)
            T.eq(GameTooltip:TipLines()[1].wrap, true, "a vote badge tip wraps")
            voteBadge:GetScript("OnLeave")()
            voteBadge.tooltipText = nil
            alric.KART.LCTrade.Show()
            local tradeBadge = alric.KART.LCTrade.Frame().progressBadge
            tradeBadge.tooltipText = "No tradeable item in your bags, said at length"
            tradeBadge:GetScript("OnEnter")(tradeBadge)
            T.eq(GameTooltip:TipLines()[1].wrap, true, "a trade tip wraps")
            tradeBadge:GetScript("OnLeave")()
            tradeBadge.tooltipText = nil
        end)

        local answerWord
        RaidSim.As(alric, function()
            alric.KART.LCPanel.Select(ownKey)
            alric.KART.LCPanel.Refresh()
            answerWord = alric.KART.LCVote.Labels()[1]
            local painted = alric.KART.LCPanel.CandidateRow(SINJA)
            T.eq(painted.cols.answer:GetText(), alric.KART.L.LC_PANEL_WAITING,
                "Sinja is waiting before the late answer")
            T.eq(painted.gearLinks and painted.gearLinks[1], HELM,
                "Sinja's row shows the open snapshot")
        end)
        local gearNo = 1
        local prior = alric.KART.LC.State().loadouts[SINJA]
        if type(prior) == "table" and type(prior.senderNo) == "number" then
            gearNo = prior.senderNo + 1
        end
        RaidSim.As(sinja, function()
            T.eq(sinja.KART.LC.SendFree({
                kind = "CL_ANSWER",
                dropKey = ownKey,
                index = 2,
                note = "late",
                senderNo = 1,
            }), true, "Sinja answers the selected drop late")
            T.eq(sinja.KART.LC.SendFree({
                kind = "CL_GEAR",
                senderNo = gearNo,
                tier = { [1] = ALT },
                gear = { [1] = ALT },
            }), true, "Sinja sends a later helm")
        end)
        RaidSim.As(alric, function()
            local painted = alric.KART.LCPanel.CandidateRow(SINJA)
            T.eq(painted.cols.answer:GetText(), alric.KART.L.LC_PANEL_WAITING,
                "the open panel waits for the trailing refresh")
            T.eq(painted.gearLinks and painted.gearLinks[1], HELM,
                "the open panel keeps the old helm until the refresh")
        end)
        KARTTEST.AdvanceTime(0.3)
        RaidSim.As(alric, function()
            local painted = alric.KART.LCPanel.CandidateRow(SINJA)
            T.eq(painted.cols.answer:GetText(), answerWord,
                "the selected drop shows the late answer")
            T.eq(painted.gearLinks and painted.gearLinks[1], ALT,
                "the selected drop shows the late gear")
            T.eq(painted.cols.tier:GetText(), "1/5", "the late tier piece is counted")
        end)

        local pops = #KARTTEST.popups
        RaidSim.As(merrit, function()
            merrit.KART.LC.State().test = true
            merrit.KART.LCPanel.Show()
            merrit.KART.LCPanel.EndButton():Click()
        end)
        T.eq(#KARTTEST.popups, pops + 1, "ending in test mode asks first")
        T.eq(KARTTEST.popups[#KARTTEST.popups].which, "KART_LC_END_CONFIRM",
            "the test-mode question is the end confirm")
        T.eq(merrit.KART.LC.State().closed, false, "the test-mode session stays open")

        local function barOf(client)
            local shown, height, badge, tip, header
            RaidSim.As(client, function()
                local window = client.KART.LCPanel.Window()
                local windows = client.KART.LCWindows
                shown = window:IsShown()
                height = window:GetHeight()
                header = windows.Metrics().headerH
                badge = window.progressBadge:IsShown()
                tip = window.closeBtn.tooltipText
            end)
            return shown, height, badge, tip, header
        end
        RaidSim.As(sinja, function()
            sinja.KART.LCPanel.Show()
            sinja.KART.LCPanel.CloseButton():Click()
        end)
        T.eq(sinja.KART.LCPanel.IsShown(), false,
            "a raider outside the council still closes the panel")
        RaidSim.As(alric, function()
            alric.env.KART_Settings.lcPanelMin = false
            alric.KART.LCWindows.SetMinimized(alric.KART.LCPanel.Window(), false)
            alric.KART.LCPanel.Show()
            alric.KART.LCPanel.CloseButton():Click()
        end)
        local shown, _, _, tip = barOf(alric)
        T.eq(shown, true, "a council member's close keeps the panel while a drop is open")
        T.eq(alric.KART.LCWindows.Minimized(alric.KART.LCPanel.Window()), true,
            "a council member's close leaves the bar")
        T.eq(tip, alric.KART.L.BTN_CLOSE, "the close button on the bar offers close")
        T.eq(alric.env.KART_Settings.lcPanelMin ~= true, true,
            "the close button does not save the panel minimize")
        RaidSim.As(alric, function()
            alric.KART.LCWindows.SetMinimized(alric.KART.LCPanel.Window(), false)
            alric.KART.LCPanel.Show()
            alric.KART.LCPanel.Window():Hide()
        end)
        shown = barOf(alric)
        T.eq(shown, false, "escape while drops are open hides the panel")
        T.eq(alric.KART.LCWindows.Minimized(alric.KART.LCPanel.Window()), false,
            "escape does not leave the bar")
        T.eq(alric.env.KART_Settings.lcPanelMin ~= true, true,
            "escape does not save the panel minimize")
        RaidSim.As(merrit, function()
            merrit.env.KART_Settings.lcPanelMin = false
            merrit.KART.LCWindows.SetMinimized(merrit.KART.LCPanel.Window(), false)
            merrit.KART.LCPanel.Show()
            merrit.KART.LCPanel.CloseButton():Click()
        end)
        shown = barOf(merrit)
        T.eq(shown, true, "the writer's close keeps the panel while a drop is open")
        T.eq(merrit.KART.LCWindows.Minimized(merrit.KART.LCPanel.Window()), true,
            "the writer's close leaves the bar")
        T.eq(merrit.env.KART_Settings.lcPanelMin ~= true, true,
            "the writer's close does not save the panel minimize")
        local st = merrit.KART.LC.State()
        local awarded = {}
        for dropKey in pairs(st.drops) do awarded[#awarded + 1] = dropKey end
        table.sort(awarded)
        RaidSim.As(merrit, function()
            for i = 1, #awarded do
                local live = merrit.KART.LC.State()
                T.eq(merrit.KART.LC.Broadcast({
                    kind = "CL_GIVEN",
                    logNo = live.logNo + 1,
                    generation = live.generation,
                    sessionId = live.sessionId,
                    dropKey = awarded[i],
                    winnerGUID = SINJA,
                    holderGUID = BRAMOR,
                }), true, "the writer awards drop " .. i)
            end
        end)
        KARTTEST.AdvanceTime(0.3)
        RaidSim.As(alric, function()
            alric.KART.LCPanel.Show()
            alric.KART.LCPanel.CloseButton():Click()
        end)
        T.eq(alric.KART.LCPanel.IsShown(), false,
            "the close hides the panel once every drop is awarded")
        T.eq(alric.KART.LCPanel.CloseButton().tooltipText, alric.KART.L.BTN_CLOSE,
            "the close button then offers close")
        RaidSim.As(merrit, function()
            local live = merrit.KART.LC.State()
            T.eq(merrit.KART.LC.Broadcast({
                kind = "CL_ENDED",
                logNo = live.logNo + 1,
                generation = live.generation,
                sessionId = live.sessionId,
            }), true, "the writer ends the awarded session")
        end)
        KARTTEST.AdvanceTime(0.3)
        RaidSim.As(merrit, function()
            merrit.env.KART_Settings.lcPanelMin = false
            merrit.KART.LCWindows.SetMinimized(merrit.KART.LCPanel.Window(), false)
            merrit.KART.LCPanel.Show()
            T.eq(merrit.KART.LCPanel.CloseButton().tooltipText, merrit.KART.L.BTN_CLOSE,
                "a finished session offers close")
            merrit.KART.LCPanel.CloseButton():Click()
        end)
        T.eq(merrit.KART.LCPanel.IsShown(), false, "the close hides the panel after the session ends")
        KARTTEST.inventory[1] = keptHelm
        KARTTEST.equipLocs[HEAD] = keptLoc
        KARTTEST.items[HEAD], KARTTEST.items[HEAD + 1] = nil, nil
        for _, client in ipairs(sim.clients) do
            client.env.KART_Settings.lcPanelMin = false
        end
    end

    do
        local function escapeListed(name)
            local list = _G.UISpecialFrames or {}
            for i = 1, #list do
                if list[i] == name then return true end
            end
            return false
        end
        local function shownSpecials()
            local list = _G.UISpecialFrames or {}
            local frames = {}
            for i = 1, #list do
                local special = _G[list[i]]
                if special and special.IsShown and special:IsShown() then
                    frames[#frames + 1] = special
                end
            end
            return frames
        end
        local function restoreSpecials(frames, skip)
            for i = 1, #frames do
                if frames[i] ~= skip and frames[i].Show then frames[i]:Show() end
            end
        end
        local function openEsc(id)
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
                    "session " .. id .. " publishes the council")
            end)
            local hash = merrit.KART.LC.SheetHash()
            RaidSim.As(merrit, function()
                T.eq(merrit.KART.LC.Broadcast({
                    kind = "CL_OPENED",
                    logNo = 1,
                    generation = 1,
                    sessionId = id,
                    encounter = 3212,
                    killedAt = 9600,
                    drops = { { itemID = 249310, copy = 1 } },
                    raid = { BRAMOR, MERRIT, ALRIC, SINJA },
                    writer = MERRIT,
                    sheetHash = hash,
                }), true, "session " .. id .. " opens")
            end)
            KARTTEST.AdvanceTime(0.3)
        end

        reset()
        refill()
        for _, client in ipairs(sim.clients) do
            client.env.KART_Settings.lcPanelMin = false
            client.env.KART_Settings.lcTradeMin = false
        end
        bramor.env.KART_Settings.rcCouncilMembers = "Alric"
        openEsc("ui-esc")

        RaidSim.As(alric, function()
            local window = alric.KART.LCPanel.Window()
            local windows = alric.KART.LCWindows
            T.eq(window:IsShown(), true, "an open session shows the panel")
            T.eq(windows.Minimized(window), false, "an open session shows the panel full")
            T.eq(window:GetHeight() > windows.Metrics().headerH, true,
                "the open panel is taller than the bar")
            T.eq(alric.env.KART_Settings.lcPanelMin, false, "the open panel is not a saved minimize")
            T.eq(escapeListed("KART_LCPanel"), true, "escape closes the open panel")
            T.eq(escapeListed("KART_LCVote"), false, "escape still leaves the vote window")

            local close = window.closeBtn
            local hooks = close:GetScriptHooks("OnEnter")
            T.eq(not hooks or #hooks == 0, true, "the close button does not hook its own tip")
            close:GetScript("OnEnter")(close)
            T.eq(GameTooltip:TipLines()[1].wrap, true, "the close tip wraps")
            T.eq(GameTooltip:TipLines()[1].text, close.tooltipText, "the close tip shows the button text")
            close:GetScript("OnLeave")(close)
            local minBtn = alric.KART.LCPanel.MinButton()
            minBtn:GetScript("OnEnter")(minBtn)
            T.eq(GameTooltip:TipLines()[1].wrap, true, "the minimize tip wraps")
            minBtn:GetScript("OnLeave")(minBtn)

            local parent = UIParent
            parent:Hide()
            window:Hide()
            local stayedHidden = not window:IsShown()
            local unsaved = alric.env.KART_Settings.lcPanelMin ~= true
            local notHeld = not windows.Minimized(window)
            local stillListed = escapeListed("KART_LCPanel")
            parent:Show()
            T.eq(stayedHidden, true, "a hide while UIParent is hidden stays hidden")
            T.eq(unsaved, true, "a hide while UIParent is hidden does not save")
            T.eq(notHeld, true, "a hide while UIParent is hidden does not minimize")
            T.eq(stillListed, true, "a hide while UIParent is hidden leaves escape armed")
            alric.KART.LCPanel.Show()

            minBtn:Click()
            T.eq(alric.env.KART_Settings.lcPanelMin, true, "the minimize button saves")
            KARTTEST.AdvanceTime(0)
            T.eq(escapeListed("KART_LCPanel"), false, "a saved minimize lets escape through")
            minBtn:Click()
            T.eq(alric.env.KART_Settings.lcPanelMin, false, "restoring clears the saved minimize")
            T.eq(windows.Minimized(window), false, "the minimize button opens the panel")
            T.eq(escapeListed("KART_LCPanel"), true, "an open panel takes escape again")

            _G.KART_LCPanel = window
            local openFrames = shownSpecials()
            local first = _G.CloseSpecialWindows()
            T.eq(first, true, "the first escape closes a window")
            T.eq(window:IsShown(), false, "the first escape hides the panel")
            T.eq(windows.Minimized(window), false, "the first escape does not leave the bar")
            T.eq(alric.env.KART_Settings.lcPanelMin, false, "the first escape does not save the minimize")
            KARTTEST.AdvanceTime(0)
            local second = _G.CloseSpecialWindows()
            T.eq(second, false, "the second escape reaches the game menu")
            T.eq(window:IsShown(), false, "the second escape leaves the panel hidden")
            restoreSpecials(openFrames, window)
            alric.KART.LH.Toggle()
            local hist = alric.KART.LH.historyWindow
            _G.KART_LootHistoryFrame = hist
            T.eq(hist and hist:IsShown(), true, "history is open for escape")
            local histEsc = _G.CloseSpecialWindows()
            T.eq(histEsc, true, "escape closes the history window")
            T.eq(hist:IsShown(), false, "escape hides history and leaves no bar")
            T.eq(alric.env.KART_Settings.lcHistoryMin ~= true, true,
                "escape does not save a history minimize")
            T.eq(_G.CloseSpecialWindows(), false,
                "the next escape reaches the game menu after history")

            -- The bar drops its name on the next frame. Escape still reaches
            -- it before that, and the saved minimize stays for the next open.
            alric.KART.LH.Toggle()
            hist.minBtn:Click()
            T.eq(alric.env.KART_Settings.lcHistoryMin, true, "the history minimize button saves")
            _G.KART_LootHistoryFrame = hist
            local barEsc = _G.CloseSpecialWindows()
            T.eq(barEsc, true, "escape hides the minimized history bar")
            T.eq(hist:IsShown(), false, "escape hides the history bar")
            T.eq(alric.env.KART_Settings.lcHistoryMin, true,
                "escape on the history bar keeps the saved minimize")
            KARTTEST.AdvanceTime(0)
            T.eq(_G.CloseSpecialWindows(), false,
                "the next escape reaches the game menu after the history bar")
            alric.KART.LH.Toggle()
            T.eq(alric.KART.LCWindows.Minimized(hist), true,
                "the next history open stays minimized")
            alric.KART.LCWindows.SetMinimized(hist, false)
            hist:Hide()
            T.eq(alric.env.KART_Settings.lcHistoryMin, false,
                "the history test leaves the window expanded")
        end)

        RaidSim.As(alric, function()
            local lcTrade = alric.KART.LCTrade
            lcTrade.Show()
            local frame = lcTrade.Frame()
            T.eq(escapeListed("KART_LCTrade"), true, "escape closes the open trade window")
            _G.KART_LCTrade = frame
            local openFrames = shownSpecials()
            local first = _G.CloseSpecialWindows()
            T.eq(first, true, "the first escape closes the trade window")
            T.eq(lcTrade.IsShown(), false, "escape closes the trade window instead of minimizing it")
            T.eq(alric.env.KART_Settings.lcTradeMin ~= true, true, "escape does not save the trade minimize")
            local second = _G.CloseSpecialWindows()
            T.eq(second, false, "the next escape reaches the game menu after trade")
            restoreSpecials(openFrames, frame)
            lcTrade.Show()
            lcTrade.ToggleMin()
            T.eq(lcTrade.Minimized(), true, "the trade button minimizes")
            KARTTEST.AdvanceTime(0)
            T.eq(escapeListed("KART_LCTrade"), false, "a minimized trade bar lets escape through")
            lcTrade.ToggleMin()
            T.eq(escapeListed("KART_LCTrade"), true, "an open trade window takes escape again")
            lcTrade.Hide()
        end)

        RaidSim.As(alric, function()
            local windows = alric.KART.LCWindows
            local panel = alric.KART.LCPanel.Window()
            windows.SetMinimized(panel, false)
            alric.KART.LCPanel.Show()
            local lcTrade = alric.KART.LCTrade
            lcTrade.Show()
            KARTTEST.AdvanceTime(0)
            -- CloseSpecialWindows walks with pairs. The panel drops its name
            -- from inside Hide, so it has to sit ahead of the trade window.
            -- That is the order that used to skip the trade window.
            local list = _G.UISpecialFrames
            local function pull(which)
                for i = #list, 1, -1 do
                    if list[i] == which then table.remove(list, i) end
                end
            end
            pull("KART_LCPanel")
            pull("KART_LCTrade")
            list[#list + 1] = "KART_LCPanel"
            list[#list + 1] = "KART_LCTrade"
            _G.KART_LCPanel = panel
            local tradeFrame = lcTrade.Frame()
            _G.KART_LCTrade = tradeFrame
            local openFrames = shownSpecials()
            local first = _G.CloseSpecialWindows()
            T.eq(first, true, "one escape handles both council windows")
            T.eq(panel:IsShown(), false, "one escape hides the panel")
            T.eq(windows.Minimized(panel), false, "one escape does not leave the panel bar")
            T.eq(lcTrade.IsShown(), false, "one escape closes the trade window")
            KARTTEST.AdvanceTime(0)
            local second = _G.CloseSpecialWindows()
            T.eq(second, false, "the next escape reaches the game menu")
            T.eq(panel:IsShown(), false, "the next escape leaves the panel hidden")
            restoreSpecials(openFrames, panel)
            lcTrade.Hide()
        end)

        reset()
        refill()
        openEsc("ui-esc-next")
        RaidSim.As(alric, function()
            local window = alric.KART.LCPanel.Window()
            T.eq(window:IsShown(), true, "the session after escape shows the panel")
            T.eq(alric.KART.LCWindows.Minimized(window), false, "the session after escape opens full")
            T.eq(alric.env.KART_Settings.lcPanelMin, false,
                "the session after escape is not saved minimized")
            T.eq(window:GetHeight() > alric.KART.LCWindows.Metrics().headerH, true,
                "the session after escape is taller than the bar")
        end)

        -- A saved bar stays saved. The close button and Escape hide it and
        -- leave lcPanelMin true, so the next session opens minimized.
        reset()
        refill()
        RaidSim.As(alric, function()
            alric.env.KART_Settings.lcPanelMin = true
            alric.KART.LCPanel.Show()
            local window = alric.KART.LCPanel.Window()
            local windows = alric.KART.LCWindows
            local barH = windows.Metrics().headerH
            T.eq(windows.Minimized(window), true, "a saved minimize opens the bar")
            T.eq(window:GetHeight() <= barH + 0.5, true, "the saved panel is the bar")
            window.closeBtn:Click()
            T.eq(window:IsShown(), false, "the bar close hides the panel")
            T.eq(alric.env.KART_Settings.lcPanelMin, true,
                "the bar close keeps the saved minimize")
        end)
        openEsc("ui-esc-bar")
        RaidSim.As(alric, function()
            local window = alric.KART.LCPanel.Window()
            local windows = alric.KART.LCWindows
            T.eq(windows.Minimized(window), true, "the next session opens the saved bar")
            T.eq(window:GetHeight() <= windows.Metrics().headerH + 0.5, true,
                "the next session stays the bar")
            T.eq(alric.env.KART_Settings.lcPanelMin, true,
                "the next session keeps the saved minimize")
        end)

        reset()
        refill()
        RaidSim.As(alric, function()
            -- Minimized in this very frame: the bar still has its name in the list.
            alric.env.KART_Settings.lcPanelMin = false
            alric.KART.LCPanel.Show()
            alric.env.KART_Settings.lcPanelMin = true
            alric.KART.LCPanel.Show()
            local window = alric.KART.LCPanel.Window()
            _G.KART_LCPanel = window
            local first = _G.CloseSpecialWindows()
            T.eq(first, true, "escape reaches the saved bar")
            T.eq(window:IsShown(), false, "escape hides the saved bar")
            T.eq(alric.env.KART_Settings.lcPanelMin, true,
                "escape on the bar keeps the saved minimize")
        end)
        openEsc("ui-esc-bar-esc")
        RaidSim.As(alric, function()
            local window = alric.KART.LCPanel.Window()
            T.eq(alric.KART.LCWindows.Minimized(window), true,
                "the session after escape on the bar opens minimized")
            T.eq(alric.env.KART_Settings.lcPanelMin, true,
                "the session after escape on the bar keeps the saved minimize")
        end)

        -- × on the vote window leaves the bar while an answer is missing. That is
        -- for this session; only the minimize button saves it.
        reset()
        refill()
        openEsc("ui-vote-x")
        RaidSim.As(alric, function()
            local vote = alric.KART.LCVote
            local window = vote.Window()
            local windows = alric.KART.LCWindows
            local saved = alric.env.KART_Settings
            local barH = windows.Metrics().headerH
            local function isBar() return window:GetHeight() <= barH + 0.5 end
            T.eq(vote.IsShown(), true, "the session shows the vote window")
            T.eq(isBar(), false, "the vote window opens full")
            window.close:Click()
            T.eq(vote.IsShown() and isBar(), true, "× leaves the bar while an answer is missing")
            T.eq(saved.lcVoteMin, false, "× does not save the minimize")
            window.minBtn:Click()
            T.eq(isBar(), false, "the plus opens the bar again")
            T.eq(saved.lcVoteMin, false, "opening the bar saves nothing new")
            window.close:Click()
            alric.env.SlashCmdList.KART("council resetpos")
            T.eq(isBar(), false, "resetpos opens the bar that × left")
            window.close:Click()
            T.eq(isBar(), true, "× leaves the bar again")
        end)
        reset()
        refill()
        openEsc("ui-vote-x-next")
        RaidSim.As(alric, function()
            local window = alric.KART.LCVote.Window()
            local barH = alric.KART.LCWindows.Metrics().headerH
            T.eq(window:GetHeight() > barH + 0.5, true, "the next session opens full after ×")
            -- A saved bar stays saved.
            window.minBtn:Click()
            T.eq(alric.env.KART_Settings.lcVoteMin, true, "the minimize button saves the bar")
            window.close:Click()
            T.eq(alric.env.KART_Settings.lcVoteMin, true, "× keeps the saved bar")
            window.minBtn:Click()
        end)

        -- × on the panel leaves the bar for the lead and the council while a drop
        -- is not awarded. A looker-on closes at once.
        local function panelOf(client) return client.KART.LCPanel.Window() end
        local function closePanel(client)
            RaidSim.As(client, function() panelOf(client).closeBtn:Click() end)
        end
        local function panelIs(client)
            local window = panelOf(client)
            if not window:IsShown() then return "closed" end
            local barH
            RaidSim.As(client, function() barH = client.KART.LCWindows.Metrics().headerH end)
            return window:GetHeight() <= barH + 0.5 and "bar" or "full"
        end
        local function writer(kind, dropKey)
            RaidSim.As(merrit, function()
                local live = merrit.KART.LC.State()
                T.eq(merrit.KART.LC.Broadcast({
                    kind = kind,
                    logNo = live.logNo + 1,
                    generation = live.generation,
                    sessionId = live.sessionId,
                    dropKey = dropKey,
                    winnerGUID = dropKey and SINJA,
                    holderGUID = dropKey and BRAMOR,
                }), true, kind .. " goes out")
            end)
            KARTTEST.AdvanceTime(0.3)
        end
        reset()
        refill()
        openEsc("ui-panel-x")
        RaidSim.As(sinja, function() sinja.KART.LCPanel.Show() end)
        T.eq(panelIs(merrit), "full", "the session opens the lead's panel full")
        T.eq(panelIs(alric), "full", "the session opens the council's panel full")
        T.eq(panelOf(alric).closeBtn.tooltipText, alric.KART.L.LC_TIP_MIN,
            "× says it minimizes while a drop is open")
        closePanel(merrit)
        closePanel(alric)
        closePanel(sinja)
        T.eq(panelIs(merrit), "bar", "× leaves the lead's bar while a drop is open")
        T.eq(panelIs(alric), "bar", "× leaves a council member's bar while a drop is open")
        T.eq(panelIs(sinja), "closed", "× closes a looker-on's panel at once")
        T.eq(alric.env.KART_Settings.lcPanelMin, false, "× does not save the panel minimize")
        T.eq(panelOf(alric).closeBtn.tooltipText, alric.KART.L.BTN_CLOSE, "× on the bar says close")
        closePanel(alric)
        T.eq(panelIs(alric), "closed", "× on the bar closes the panel")
        RaidSim.As(alric, function() alric.env.SlashCmdList.KART("council") end)
        T.eq(panelIs(alric), "full", "the slash opens the panel full after ×")
        closePanel(alric)
        RaidSim.As(alric, function() alric.env.SlashCmdList.KART("council") end)
        T.eq(panelIs(alric), "full", "the slash opens the bar that × left")
        closePanel(alric)
        RaidSim.As(merrit, function() panelOf(merrit).minBtn:Click() end)
        T.eq(panelIs(merrit), "full", "the plus opens the bar that × left")
        RaidSim.As(merrit, function() panelOf(merrit).minBtn:Click() end)
        T.eq(merrit.env.KART_Settings.lcPanelMin, true, "the lead minimizes by hand")
        writer("CL_GIVEN", next(merrit.KART.LC.State().drops))
        T.eq(panelIs(alric), "closed", "the last award takes the bar that × left away")
        T.eq(panelIs(merrit), "bar", "a bar minimized by hand stays after the last award")
        closePanel(merrit)
        T.eq(panelIs(merrit), "closed", "× closes a bar minimized by hand")
        RaidSim.As(merrit, function()
            merrit.KART.LCWindows.SetMinimized(panelOf(merrit), false)
        end)

        reset()
        refill()
        openEsc("ui-panel-x-end")
        closePanel(alric)
        RaidSim.As(alric, function() alric.KART.LCVote.Window().close:Click() end)
        T.eq(panelIs(alric), "bar", "× leaves the bar in the next session")
        T.eq(alric.KART.LCVote.IsShown(), true, "the vote bar stands beside it")
        writer("CL_ENDED")
        T.eq(panelIs(alric), "closed", "the end takes the bar that × left away")
        T.eq(alric.KART.LCVote.IsShown(), false, "the end takes the vote bar away")
        T.eq(panelIs(merrit), "full", "the end leaves an open panel alone")
        closePanel(merrit)
        T.eq(panelIs(merrit), "closed", "× closes the panel after the end, open drop or not")

        -- The lead still has to end the session, so the lead's bar stays until then.
        reset()
        refill()
        openEsc("ui-panel-x-lead")
        closePanel(merrit)
        writer("CL_GIVEN", next(merrit.KART.LC.State().drops))
        T.eq(panelIs(merrit), "bar", "the lead's bar stays after the last award")
        writer("CL_ENDED")
        T.eq(panelIs(merrit), "closed", "the end takes the lead's bar away")

        reset()
        refill()
        openEsc("ui-panel-x-over")
        closePanel(alric)
        T.eq(panelIs(alric), "bar", "× leaves the bar before the next session")
        reset()
        refill()
        openEsc("ui-panel-x-over2")
        T.eq(panelIs(alric), "full", "the next session opens the panel full")

        -- × on a vote bar minimized by hand changes nothing: it is no ×-bar.
        RaidSim.As(alric, function()
            local vote = alric.KART.LCVote
            local window = vote.Window()
            window.minBtn:Click()
            window.close:Click()
            T.eq(vote.IsShown(), true, "× keeps the vote bar while an answer is missing")
            window.minBtn:Click()
            window.close:Click()
            window.close:Click()
            T.eq(vote.IsShown(), true, "a second × keeps the vote bar too")
            local last = next(alric.KART.LC.State().drops)
            T.eq(alric.KART.LC.SendFree({
                kind = "CL_ANSWER", dropKey = last, index = 3, note = "", senderNo = 1,
            }), true, "the last answer goes out")
        end)
        KARTTEST.AdvanceTime(0.3)
        T.eq(alric.KART.LCVote.IsShown(), false, "the last answer takes the vote bar away")
        reset()
        refill()
        openEsc("ui-vote-x-hand")
        RaidSim.As(alric, function()
            local window = alric.KART.LCVote.Window()
            window.minBtn:Click()
            window.close:Click()
            alric.KART.LC.SendFree({
                kind = "CL_ANSWER", dropKey = next(alric.KART.LC.State().drops),
                index = 3, note = "", senderNo = 1,
            })
        end)
        KARTTEST.AdvanceTime(0.3)
        T.eq(alric.KART.LCVote.IsShown(), true, "a vote bar minimized by hand stays after the last answer")
        RaidSim.As(alric, function()
            local window = alric.KART.LCVote.Window()
            window.close:Click()
            T.eq(window:IsShown(), false, "× closes it then")
            alric.env.KART_Settings.lcVoteMin = false
        end)

        for _, client in ipairs(sim.clients) do
            client.env.KART_Settings.lcPanelMin = false
            client.env.KART_Settings.lcTradeMin = false
        end
    end

    flag(false)
    RaidSim.As(bramor, function()
        rows = bramor.KART.LH.VisibleRows()
        local reasons = bramor.KART.LH.GetUniqueReasons()
        local stored = false
        for i = 1, #reasons do
            if reasons[i] == "rc-only" then stored = true end
        end
        T.eq(stored, true, "the store shows its own reason")
    end)
    T.eq(seen(rows, "Bobby"), true, "the RC row returns when the council is off")
    RaidSim.As(sinja, function()
        T.eq(sinja.KART.LCTrade.IsShown(), false, "switching off closes the trade window")
        T.eq(sinja.KART.LCVote.IsShown(), false, "switching off closes the vote window")
        T.eq(sinja.KART.LCPanel.IsShown(), false, "switching off closes the panel")
        local printed = {}
        sinja.env.print = function(msg) printed[#printed + 1] = tostring(msg) end
        sinja.env.SlashCmdList.KART(" council ")
        T.eq(#printed, 1, "a switched-off council prints one line")
        T.eq(printed[1], sinja.KART.L.LC_COUNCIL_OFF, "the line says the council is off")
        T.eq(sinja.KART.LCVote.IsShown(), false, "the hint does not open the vote window")
        T.eq(sinja.KART.LCPanel.IsShown(), false, "the hint does not open the panel")
        T.eq(sinja.KART.LCTrade.IsShown(), false, "the hint does not open the trade window")
    end)

    -- A burst schedules one trailing refresh. Drain it here so a later file's
    -- clock does not run this session's windows.
    KARTTEST.AdvanceTime(0.3)

    if os.getenv("KART_LC_UI_TIME") then
        print(string.format("lc-ui %.4fs", os.clock() - started))
    end
end, debug.traceback)

restore()
if not ok then error(err, 0) end
