-- The raid lead's loot-path switch, the sheet controls, and the personal pass.
-- No countdown, no probe, and no recorder. The card never names a distributor.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local MERRIT = "Player-1096-0A1B2C3E"
local ALRIC = "Player-1096-0A1B2C40"
local ROLL = 88001
local KEYS = {
    "LC_BTN_BIS", "LC_BTN_UPGRADE", "LC_BTN_OFFSPEC", "LC_BTN_OTHER", "LC_BTN_TRANSMOG",
}
local GERMAN = { "BIS", "Aufwertung", "Offspec", "Sonstiges", "Transmog" }
local ENGLISH = { "BIS", "Upgrade", "Offspec", "Other", "Transmog" }

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootCouncilComms.lua",
    "LootCouncilLoot.lua",
})
local savedKeys

local function prefixes(client, name)
    local events = client.AceComm.callbacks and client.AceComm.callbacks.events
    local bucket = events and events[name]
    local n = 0
    if type(bucket) == "table" then
        for _ in pairs(bucket) do n = n + 1 end
    end
    return n
end

local function rollRows(owner)
    local n = 0
    for i = 1, #KARTTEST.eventFrames do
        local reg = KARTTEST.eventFrames[i]
        if reg.owner == owner and reg.event == "START_LOOT_ROLL" then n = n + 1 end
    end
    return n
end

local function sheets()
    return #RaidSim.Sent(sim, "KA_SHEET")
end

local function click(client, widget)
    RaidSim.As(client, function()
        widget:GetScript("OnClick")(widget)
    end)
end

local function build(client)
    RaidSim.As(client, function()
        client.KART.LootPanel = CreateFrame("Frame", nil, UIParent)
        client.KART.RC.BuildSettingsCard()
    end)
end

local function everyFlag(on, msg)
    for _, client in ipairs(sim.clients) do
        T.eq(client.env.KART_Settings.kartCouncilActive == true, on, msg .. " " .. client.name)
        T.eq(client.KART.RC.IsActive(), not on, msg .. " companion " .. client.name)
        T.eq(prefixes(client, "KARTCL"), on and 1 or 0, msg .. " prefix " .. client.name)
        T.eq(prefixes(client, "KARTCLB"), on and 1 or 0, msg .. " bulk " .. client.name)
    end
end

local function heard(field)
    local saved = sim.byName.Sinja.env.KART_Settings.lcSheet
    return saved and saved[field]
end

-- A missing sheet fails here, as an assertion, instead of a nil index below.
local function mustSheet(client, what)
    local saved = client.env.KART_Settings.lcSheet
    assert(saved, what)
    return saved
end

local function restore()
    if savedKeys and merrit and merrit.KART and merrit.KART.L then
        for i = 1, #KEYS do merrit.KART.L[KEYS[i]] = savedKeys[i] end
    end
    KARTTEST.rolls[ROLL] = nil
    KARTTEST.solo = {}
    KARTTEST.inCombat = false
    KARTTEST.SetGroupIsRaid(true)
    if not sim then return end
    for _, client in ipairs(sim.clients) do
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
    build(bramor)
    build(merrit)

    local leader = bramor.KART.RC
    local editor = merrit.KART.RC
    T.eq(leader.CbPath.text:GetText(), bramor.KART.L.LC_SET_PATH,
        "the path control uses the locale")
    T.eq(leader.ButtonLabel:GetText(), bramor.KART.L.LC_SET_BUTTONS,
        "the button label says pass stays first")
    T.is_nil(leader.DistributorBox, "the card has no distributor box")
    T.is_nil(leader.DistributorLabel, "the card has no distributor label")
    T.eq(leader.BtnResend.text:GetText(), bramor.KART.L.LC_BTN_RESEND,
        "the send button uses the locale")
    T.eq(leader.BtnHistory.text:GetText(), bramor.KART.L.LC_BTN_LOOT_HISTORY,
        "the history button uses the locale")
    T.eq(editor.BtnHistory.text:GetText(), merrit.KART.L.LC_BTN_LOOT_HISTORY,
        "a raider's history button uses the locale")
    T.eq(leader.BtnHistory:IsEnabled(), true, "the history button stays available")
    T.eq(editor.BtnHistory:IsEnabled(), true, "a locked card still opens history")
    T.eq(leader.BtnHistory:IsShown(), true, "the history button stays shown")
    T.eq(leader.BtnHistory:GetParent(), leader.StatusLabel:GetParent(),
        "the history button sits beside the status line")
    local prevLoaded = KARTTEST.rcLoaded
    local prevAddon = _G.RCLootCouncil
    KARTTEST.rcLoaded = nil
    _G.RCLootCouncil = nil
    RaidSim.As(bramor, function()
        leader.UpdateStatusLabel()
        leader.RefreshSheetEnablement()
    end)
    T.eq(leader.StatusLabel:GetText(), bramor.KART.L.RC_STATUS_MISSING,
        "without RC the status line says to install it")
    T.eq(leader.BtnHistory:IsEnabled(), true, "without RC the history button stays on")
    T.eq(leader.BtnHistory:IsShown(), true, "without RC the history button stays shown")
    local opened = 0
    local prevLH = bramor.KART.LH
    bramor.KART.LH = { Toggle = function() opened = opened + 1 end }
    click(bramor, leader.BtnHistory)
    bramor.KART.LH = prevLH
    T.eq(opened, 1, "the history button toggles loot history")
    KARTTEST.rcLoaded = prevLoaded
    _G.RCLootCouncil = prevAddon
    RaidSim.As(bramor, function() leader.UpdateStatusLabel() end)
    T.eq(leader.PathReason:GetText(), bramor.KART.L.LC_REASON_SEND,
        "the raid lead sees the send line")
    T.eq(leader.CbAutoPass.tooltipText, bramor.KART.L.LC_DESC_AUTOPASS .. " " .. bramor.KART.L.LC_AUTOPASS_LEAD,
        "the raid lead's tooltip names the pass exception")
    T.eq(editor.CbAutoPass.tooltipText, merrit.KART.L.LC_DESC_AUTOPASS,
        "a raider's tooltip leaves it out")
    T.eq(leader.CbPath.tooltipText, bramor.KART.L.LC_DESC_PATH,
        "the tooltip explains that council members award from the panel")
    -- The lead starts on the council tab, a raider on the personal one.
    T.eq(leader.lootTab, 2, "the raid lead's page opens on council and rules")
    T.eq(editor.lootTab, 1, "a raider's page opens on the personal tab")
    T.eq(leader.LootTabs[2].lock:IsShown(), false, "the lead's tabs show no lock")
    T.eq(editor.LootTabs[2].lock:IsShown(), true, "a raider's council tab is marked as locked")
    T.eq(editor.LootTabs[3].lock:IsShown(), true, "and so is the answers tab")
    T.is_nil(editor.LootTabs[1].lock:IsShown() or nil, "the personal tab never is")
    T.eq(editor.ActiveLine:GetText(), string.format(merrit.KART.L.LC_ACTIVE_PATH, merrit.KART.L.LC_CHIP_OFF)
        .. " " .. string.format(merrit.KART.L.LC_ACTIVE_LEAD, "Bramor"),
        "the personal tab names the active path and who sets the rest")
    T.eq(editor.SendCard:IsShown(), false, "the personal tab has no send button")
    click(merrit, editor.LootTabs[3])
    T.eq(editor.lootTab, 3, "a raider can look at the answers")
    T.eq(editor.SendCard:IsShown() and editor.ReasonBar:IsShown(), true, "with the reason they are locked")
    T.eq(editor.LootTabPanels[1]:IsShown(), false, "one tab shows at a time")
    RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
    T.eq(editor.lootTab, 3, "a roster update leaves the open tab")
    RaidSim.As(merrit, editor.OpenLootPage)
    T.eq(editor.lootTab, 3, "opening again comes back to it")
    T.eq(editor.PathReason:GetText(), string.format(merrit.KART.L.LC_REASON_LEAD, "Bramor"),
        "a raider is told the raid lead's name")
    T.eq(leader.CbAutoSend:GetChecked(), true, "automatic send starts on")
    T.eq(leader.CbAutoSend:IsEnabled(), true, "automatic send stays available")
    T.eq(editor.CbAutoSend:IsEnabled(), true, "a raider can still set automatic send")
    T.eq(#leader.ButtonBoxes, 6, "six answer boxes sit under pass")
    T.eq(leader.ButtonBoxes[1]:GetText(), "BIS", "an empty sheet shows the default first button")
    T.eq(leader.ButtonBoxes[6]:GetText(), "", "the sixth box starts empty")
    T.eq(leader.NoteBoxes[1]:GetChecked(), false, "no answer asks for a note at first")
    local tipLine
    bramor.env.GameTooltip = setmetatable({ AddLine = function(_, text) tipLine = text end },
        { __index = function() return function() end end })
    RaidSim.As(bramor, function()
        local hooks = leader.CouncilMembersEditBox:GetScriptHooks("OnEnter")
        hooks[#hooks](leader.CouncilMembersEditBox)
    end)
    bramor.env.GameTooltip = nil
    T.eq(tipLine, bramor.KART.L.LC_HINT_COUNCIL,
        "the council box says members must be in the group")
    T.eq(leader.CbPath:IsEnabled(), true, "an empty lootmaster field enables the leader")
    T.eq(editor.CbPath:IsEnabled(), false, "a raider cannot switch an empty field")
    T.eq(editor.CbPath:GetChecked(), false, "the heard path starts off")
    T.eq(editor.CbAutoPass:IsEnabled(), true, "personal pass stays available off the path")
    T.eq(editor.CbAutoPass:GetChecked(), true, "personal pass starts on")
    local _, syncRel = leader.BtnSyncCouncil:GetPoint()
    T.eq(syncRel, leader.CouncilMembersEditBox, "the sync button stays on the council box")

    local blocked = sheets()
    editor.CbPath:SetChecked(true)
    editor.CbPath:Click()
    T.eq(sheets(), blocked, "a disabled path control does not publish")
    T.eq(merrit.env.KART_Settings.kartCouncilActive == true, false,
        "a disabled click does not set the raid path")
    RaidSim.As(merrit, function() editor.RefreshSheetControls() end)
    T.eq(editor.CbPath:GetChecked(), false, "refresh paints the heard path")

    editor.CbAutoPass:SetChecked(false)
    click(merrit, editor.CbAutoPass)
    T.eq(merrit.env.KART_Settings.lcAutoPass, false, "the checkbox writes the personal pass")
    T.eq(merrit.env.KART_Settings.kartCouncilActive == true, false,
        "the personal pass does not set the raid path")
    T.eq(sheets(), blocked, "the personal pass does not publish")
    editor.CbAutoPass:SetChecked(true)
    click(merrit, editor.CbAutoPass)
    T.eq(merrit.env.KART_Settings.lcAutoPass, true, "the personal pass can be turned back on")

    everyFlag(false, "off starts")
    T.eq(rollRows("Merrit"), 0, "off registers no roll handler")
    T.eq(rollRows("Bramor"), 0, "the leader registers no roll handler while off")

    -- This session has not seen the raid yet. A roster update outside it
    -- keeps the sheet. Seeing the raid, then leaving, drops it and the path.
    alric.env.KART_Settings.lcSheet = {
        council = true, own = false, receivedAt = time(), councilList = { MERRIT },
    }
    alric.env.KART_Settings.kartCouncilActive = true
    -- Stands in for GroupLootHistoryFrame, which opens on this one event.
    local popup = { on = true, other = true }
    local AUTO_OPEN = "LOOT_HISTORY_GO_TO_ENCOUNTER"
    local function field(event) return event == AUTO_OPEN and "on" or "other" end
    alric.env.GroupLootHistoryFrame = {
        IsEventRegistered = function(_, event) return popup[field(event)] end,
        RegisterEvent = function(_, event) popup[field(event)] = true end,
        UnregisterEvent = function(_, event) popup[field(event)] = false end,
    }
    RaidSim.As(alric, function() alric.KART.LC.SyncBound() end)
    T.eq(prefixes(alric, "KARTCL"), 1, "a saved path on binds the council prefix")
    T.eq(popup.on, false, "Blizzard's loot window stops opening by itself")
    T.eq(popup.other, true, "its other events stay")
    KARTTEST.solo[alric.unit] = true
    RaidSim.As(alric, function() alric.KART.RC.OnRosterUpdate() end)
    local early = mustSheet(alric, "a roster update before the first raid keeps the sheet")
    T.eq(early.own, false, "a roster update before the first raid keeps the sheet")
    T.eq(alric.env.KART_Settings.kartCouncilActive, true,
        "that update leaves the path on")
    KARTTEST.solo[alric.unit] = nil
    RaidSim.As(alric, function() alric.KART.RC.OnRosterUpdate() end)
    local joined = mustSheet(alric, "the first roster update inside the raid keeps the sheet")
    T.eq(joined.own, false, "the first roster update inside the raid keeps the sheet")
    KARTTEST.solo[alric.unit] = true
    local leaveSend = sheets()
    RaidSim.As(alric, function() alric.KART.RC.OnRosterUpdate() end)
    T.is_nil(alric.env.KART_Settings.lcSheet, "leaving the raid drops the received sheet")
    T.eq(alric.env.KART_Settings.kartCouncilActive, false, "leaving the raid turns the path off")
    T.eq(alric.KART.RC.IsActive(), true, "leaving the raid turns the RC companion on")
    T.eq(prefixes(alric, "KARTCL"), 0, "leaving the raid unbinds the council prefix")
    T.eq(rollRows("Alric"), 0, "leaving the raid unbinds the loot roll")
    T.eq(sheets(), leaveSend, "leaving the raid sends nothing")
    T.eq(popup.on, true, "leaving the raid gives Blizzard's loot window back")
    -- Another addon already took the event: KART must not hand it back.
    popup.on = false
    for _, on in ipairs({ true, false }) do
        alric.env.KART_Settings.kartCouncilActive = on
        RaidSim.As(alric, function() alric.KART.LC.SyncBound() end)
        T.eq(popup.on, false, "an event another addon took stays taken")
    end
    alric.env.GroupLootHistoryFrame = nil
    KARTTEST.solo[alric.unit] = nil

    leader.CbPath:SetChecked(true)
    click(bramor, leader.CbPath)
    everyFlag(true, "the leader's switch")
    T.is_nil(heard("distributor"), "the card does not stamp a distributor")
    T.is_nil(heard("buttons"), "the default list stays off the wire")
    T.eq(leader.CbPath:IsEnabled(), true, "the raid lead still edits")

    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the wire still accepts a named distributor")
    end)
    T.eq(heard("distributor"), MERRIT, "a direct publish stores the named distributor")
    T.eq(leader.CbPath:IsEnabled(), true, "the raid lead still edits after that name")
    T.eq(editor.CbPath:IsEnabled(), false, "a named distributor does not unlock the card")
    T.eq(leader.CbAutoPass:IsEnabled(), true, "personal pass stays available to the leader")
    T.eq(leader.ButtonBoxes[1]:IsEnabled(), true, "the raid lead's button boxes stay live")
    T.eq(editor.ButtonBoxes[1]:IsEnabled(), false, "a raider's button boxes stay locked")
    everyFlag(true, "naming the distributor keeps the path")

    -- RC's ML module is still off (it enables itself later, and never in LFG).
    -- SendCouncil must not run, and the sheet still goes out with both flags off.
    -- The same call with the module up reports a throw and still publishes.
    do
        if not KARTTEST.InstallRC then dofile("tests/rc_stub.lua") end
        local function flags()
            local on = {}
            for _, client in ipairs(sim.clients) do
                on[client.name] = client.env.KART_Settings.kartCouncilActive == true
            end
            return on
        end
        local function publishOff()
            local ok, err
            RaidSim.As(bramor, function()
                ok, err = pcall(bramor.KART.LC.PublishSheet, { council = false, distributor = MERRIT })
            end)
            return ok, err, sheets(), flags()
        end
        local function restoreOn()
            RaidSim.As(bramor, function()
                bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT })
            end)
            KARTTEST.RemoveRC()
        end

        local reported = {}
        local prevHandler = geterrorhandler
        geterrorhandler = function()
            return function(err) reported[#reported + 1] = err end
        end
        KARTTEST.InstallRC()
        local skipped = 0
        RCLootCouncilML.IsEnabled = function() return false end
        RCLootCouncilML.SendCouncil = function(self)
            skipped = skipped + 1
            return self.timers.council_cooldown
        end
        local bound
        local prevTrade = bramor.KART.LCTrade
        bramor.KART.LCTrade = { OnBound = function(on) bound = on end }
        local beforeQuiet = sheets()
        local quietOk, quietErr, quietSheets, quietFlags = publishOff()
        local quietBound = bound
        bramor.KART.LCTrade = prevTrade
        local quietReports = #reported
        restoreOn()

        KARTTEST.InstallRC()
        local called = 0
        RCLootCouncilML.SendCouncil = function(self)
            called = called + 1
            return self.timers.council_cooldown
        end
        local beforeLive = sheets()
        local liveOk, liveErr, liveSheets, liveFlags = publishOff()
        local liveReports = #reported
        restoreOn()
        geterrorhandler = prevHandler

        T.eq(quietOk, true, quietErr or "a disabled ML module does not fail the sheet")
        T.eq(skipped, 0, "a disabled ML module does not call SendCouncil")
        T.eq(quietReports, 0, "a disabled ML module reports no error")
        T.eq(quietSheets, beforeQuiet + 1, "a disabled ML module still sends KA_SHEET")
        T.eq(quietBound, false, "a disabled ML module still runs the trade bind")
        for name, on in pairs(quietFlags) do
            T.eq(on, false, "a disabled ML module turns the path off for " .. name)
        end
        T.eq(liveOk, true, liveErr or "SendCouncil throwing does not fail the sheet")
        T.eq(called, 1, "an enabled ML module still calls SendCouncil")
        T.eq(liveReports, 1, "SendCouncil's error is reported once")
        T.eq(liveSheets, beforeLive + 1, "SendCouncil throwing still sends KA_SHEET")
        for name, on in pairs(liveFlags) do
            T.eq(on, false, "SendCouncil throwing still turns the path off for " .. name)
        end
        everyFlag(true, "the ML module cases leave the path on")
    end

    local whileOn = sheets()
    local refusedOn
    RaidSim.As(alric, function()
        refusedOn = alric.KART.LC.PublishSheet({ council = false, distributor = ALRIC })
    end)
    T.eq(refusedOn, false, "a stranger cannot turn the path off")
    T.eq(sheets(), whileOn, "that refusal sends nothing")
    T.eq(bramor.env.KART_Settings.lcSheet.distributor, MERRIT, "that refusal stores nothing over the sheet")
    everyFlag(true, "a stranger leaves the path on")

    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.PublishSheet({ council = false, distributor = MERRIT }), true,
            "the saved distributor can still publish on the wire")
    end)
    everyFlag(false, "the saved distributor switches off")
    T.eq(heard("distributor"), MERRIT, "switching off on the wire keeps the distributor")
    T.eq(leader.CbPath:GetChecked(), false, "the leader sees the path go off")
    T.eq(leader.CbPath:IsEnabled(), true, "the raid lead can still edit")
    local rolled = #KARTTEST.lootRolls
    KARTTEST.rolls[ROLL] = { link = "item:249310", canNeed = true }
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", ROLL, 60000)
    end)
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", ROLL, 60000)
    end)
    KARTTEST.AdvanceTime(0.05)
    T.eq(#KARTTEST.lootRolls, rolled, "off does not roll on START_LOOT_ROLL")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "off adds no loot queue row")
    T.eq(rollRows("Merrit"), 0, "off removes the roll handler")

    local whileOff = sheets()
    local refusedOff
    RaidSim.As(alric, function()
        refusedOff = alric.KART.LC.PublishSheet({ council = true, distributor = ALRIC })
    end)
    T.eq(refusedOff, false, "a stranger cannot turn the path on")
    T.eq(sheets(), whileOff, "that refusal sends nothing either")
    everyFlag(false, "a stranger leaves the path off")

    RaidSim.As(bramor, function()
        local eb = leader.CouncilMembersEditBox
        eb:SetText("Alric")
        eb:GetScript("OnTextChanged")(eb)
    end)
    T.eq(bramor.env.KART_Settings.rcCouncilMembers, "Alric", "the council box writes the shared field")

    savedKeys = {}
    for i = 1, #KEYS do savedKeys[i] = merrit.KART.L[KEYS[i]] end
    for i = 1, #KEYS do merrit.KART.L[KEYS[i]] = GERMAN[i] end
    RaidSim.As(merrit, function() editor.RefreshSheetControls() end)
    T.eq(editor.ButtonBoxes[2]:GetText(), "Aufwertung", "the boxes show the locale default")
    RaidSim.As(bramor, function() leader.ClearSheetNotice() end)
    local sentChat = {}
    bramor.env.print = function(msg) sentChat[#sentChat + 1] = tostring(msg) end
    click(bramor, leader.BtnResend)
    bramor.env.print = nil
    T.eq(leader.BtnResend.text:GetText(), bramor.KART.L.LC_BTN_RESEND,
        "in the raid the button says send")
    T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_SENT,
        "a sent sheet says so under the button")
    T.eq(sentChat[1], "|cff00ff00KART:|r " .. bramor.KART.L.LC_SHEET_SENT,
        "a sent sheet is also one chat line")
    local sentR, sentG, sentB = leader.SheetNotice:GetTextColor()
    T.eq(sentR == 0 and sentG == 1 and sentB == 0, true, "the sent line is green")
    RaidSim.As(bramor, function()
        local box = leader.ButtonBoxes[1]
        box:GetScript("OnTextChanged")(box, true)
    end)
    T.eq(leader.SheetNotice:GetText(), "", "editing an answer clears the status line")
    T.is_nil(heard("buttons"), "a locale default is not stored")
    T.eq(heard("councilList") and heard("councilList")[1], ALRIC,
        "resend stores the council that is in the group")
    everyFlag(false, "resending the same path does not flip it")

    for i = 1, #ENGLISH do leader.ButtonBoxes[i]:SetText(ENGLISH[i]) end
    click(bramor, leader.BtnResend)
    T.is_nil(heard("buttons"), "the English default words are the built-in list too")

    leader.ButtonBoxes[1]:SetText("Later")
    for i = 2, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
    click(bramor, leader.BtnResend)
    T.deep_eq(heard("buttons"), { "Later" }, "a custom button lands on the sheet")
    T.eq(alric.env.KART_Settings.lcSheet.buttons[1], "Later", "a peer stores the custom button")

    local beforeGap = sheets()
    leader.ButtonBoxes[3]:SetText("After")
    local gapOk
    RaidSim.As(bramor, function()
        gapOk = leader.PublishSheetDraft(false)
    end)
    T.eq(gapOk, false, "a gap in the buttons is refused")
    T.eq(sheets(), beforeGap, "a refused draft sends nothing")
    T.deep_eq(heard("buttons"), { "Later" }, "a refused draft leaves the stored buttons")

    local function resendY()
        local _, _, _, _, y = editor.SendCard:GetPoint()
        return y
    end
    local function restyle(size)
        merrit.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = size,
        })
        local list = merrit.KART._modules or {}
        for i = 1, #list do
            local row = list[i]
            if row.name == "rc" and row.hooks and row.hooks.OnStyleUpdate then
                row.hooks.OnStyleUpdate()
            end
        end
    end
    restyle(13)
    local before = resendY()
    restyle(20)
    local grown = resendY()
    T.eq(type(grown) == "number" and type(before) == "number" and grown < before, true,
        "a larger font moves the resend button down")
    restyle(13)
    T.eq(resendY(), before, "restoring the font puts the resend button back")

    local function savedAndRoster()
        local corvin = sim.byName.Corvin
        local sinja = sim.byName.Sinja
        local saved = {
            council = false,
            distributor = MERRIT,
            buttons = { "Need", "Greed" },
            own = true,
        }
        corvin.env.KART_Settings.kartCouncilActive = false
        corvin.env.KART_Settings.lcSheet = saved
        RaidSim.As(corvin, function() corvin.KART.LC.Load() end)
        T.eq(prefixes(corvin, "KARTCL"), 0, "an off load registers no council prefix")
        build(corvin)
        local painted = corvin.KART.RC
        T.eq(painted.ButtonBoxes[1]:GetText(), "Need", "the card paints the saved buttons")
        T.eq(painted.ButtonBoxes[2]:GetText(), "Greed", "the second saved button is painted")
        T.eq(painted.ButtonBoxes[3]:GetText(), "", "the saved list stops after the filled boxes")
        T.is_nil(painted.DistributorBox, "a loaded card still has no distributor box")
        T.is_nil(corvin.env.KART_Settings.lcSheet.distributor, "load drops a saved distributor")
        T.is_nil(corvin.KART.LC.SheetDistributor(), "the loaded sheet has no distributor")
        T.eq(corvin.KART.LC.Writer(), bramor.guid, "the raid lead is the writer after load")
        T.eq(painted.CbPath:GetChecked(), false, "the saved path is off")

        merrit.env.KART_Settings.kartCouncilActive = false
        merrit.env.KART_Settings.lcSheet = {
            council = false, distributor = MERRIT, buttons = { "Need", "Greed" },
            own = true,
        }
        RaidSim.As(merrit, function() merrit.KART.LC.Load() end)
        T.eq(editor.ButtonBoxes[1]:GetText(), "Need", "Load repaints a card that is already open")
        T.is_nil(merrit.env.KART_Settings.lcSheet.distributor, "load drops the open card's distributor")

        sinja.env.KART_Settings.kartCouncilActive = true
        sinja.env.KART_Settings.lcSheet = {
            council = true, distributor = MERRIT, buttons = { "Need", "Greed" },
            own = true,
        }
        RaidSim.As(sinja, function()
            sinja.KART.LC.SyncBound()
            sinja.KART.LC.Load()
        end)
        build(sinja)
        T.eq(sinja.KART.RC.ButtonBoxes[1]:GetText(), "Need",
            "Load while the path is on paints the saved buttons")
        T.is_nil(sinja.env.KART_Settings.lcSheet.distributor,
            "Load while the path is on drops the distributor")

        T.eq(leader.BtnResend:IsEnabled(), true, "the raid lead's resend stays available")
        T.eq(editor.BtnResend:IsEnabled(), false, "a raider's resend stays locked")
        T.eq(editor.BtnResend:GetAlpha(), 0.45, "a locked resend is dimmed")
        T.eq(leader.CbPath:GetAlpha(), 1, "the raid lead's path control stays solid")
        local beforeRight = sheets()
        local rightLine = {}
        merrit.env.print = function(msg) rightLine[#rightLine + 1] = tostring(msg) end
        click(merrit, editor.BtnResend)
        T.eq(sheets(), beforeRight, "a locked resend sends nothing")
        T.eq(#rightLine, 0, "a locked resend does not print")
        T.eq(editor.SheetNotice:GetText(), merrit.KART.L.LC_SHEET_NORIGHT,
            "a locked resend names the missing right")
        local redR, redG, redB = editor.SheetNotice:GetTextColor()
        T.eq(redR == 1 and redG == 0 and redB == 0, true, "a refusal is red")
        merrit.env.print = nil

        for i = 1, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
        local beforeEmpty = sheets()
        local emptyLine = {}
        bramor.env.print = function(msg) emptyLine[#emptyLine + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(sheets(), beforeEmpty, "an empty list sends nothing")
        T.eq(#emptyLine, 0, "an empty list does not print")
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_EMPTY,
            "an empty list names that reason")
        T.eq(leader.ButtonBoxes[1]:GetText(), "", "an empty list leaves the draft")
        bramor.env.print = nil

        leader.ButtonBoxes[1]:SetText("Need" .. string.char(1))
        local beforeChar = sheets()
        local charLine = {}
        bramor.env.print = function(msg) charLine[#charLine + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(sheets(), beforeChar, "a control character sends nothing")
        T.eq(#charLine, 0, "a control character does not print")
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_BADCHAR,
            "a control character names that reason")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Need" .. string.char(1),
            "a control character leaves the draft")
        bramor.env.print = nil

        leader.ButtonBoxes[1]:SetText("Need")
        leader.ButtonBoxes[2]:SetText("")
        leader.ButtonBoxes[3]:SetText("Greed")
        local printed = {}
        bramor.env.print = function(msg) printed[#printed + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(#printed, 0, "a refused resend does not print")
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_GAP, "the line names the gap")
        T.eq(leader.ButtonBoxes[3]:GetText(), "Greed", "the resend leaves the draft")
        T.eq(bramor.env.KART_Settings.kartCouncilActive == true, false,
            "U6 a refused resend does not write the flag")
        printed = {}
        leader.CbPath:SetChecked(true)
        click(bramor, leader.CbPath)
        T.eq(leader.CbPath:GetChecked(), false, "a refused path click snaps back")
        T.eq(leader.ButtonBoxes[3]:GetText(), "Greed", "the path click leaves the draft")
        T.eq(bramor.env.KART_Settings.kartCouncilActive == true, false,
            "U6 the path checkbox does not write the flag")
        T.eq(#printed, 0, "a refused path click does not print")
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_GAP, "the path click names the gap")
        bramor.env.print = nil

        leader.ButtonBoxes[2]:SetText("Greed")
        for i = 3, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
        leader.CbPath:SetChecked(true)
        click(bramor, leader.CbPath)
        everyFlag(true, "U10 the path turns on")
        T.deep_eq(heard("buttons"), { "Need", "Greed" }, "U4 the custom list is stored")
        click(bramor, leader.BtnResend)
        everyFlag(true, "U10 a resend while the path is on leaves everyone on")

        leader.ButtonBoxes[1]:SetText("Draft")
        local beforeSolo = sheets()
        local flagBefore = bramor.env.KART_Settings.kartCouncilActive
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(leader.CbPath:IsEnabled(), true, "solo leaves the sheet editable")
        T.eq(leader.ButtonBoxes[1]:IsEnabled(), true, "solo leaves the answer boxes editable")
        T.eq(leader.CouncilMembersEditBox:IsEnabled(), true, "solo leaves the council list editable")
        T.eq(leader.BtnResend:IsEnabled(), true, "solo leaves save available")
        T.eq(leader.BtnResend.text:GetText(), bramor.KART.L.LC_BTN_SAVE,
            "solo names the button save")
        T.eq(leader.CbPath.text:GetText(), bramor.KART.L.LC_SET_PATH_NEXT,
            "solo names the switch for the next raid")
        T.eq(leader.NoteBoxes[1]:IsEnabled(), true, "solo leaves the note switches editable")
        T.eq(leader.CbAutoPass:IsEnabled(), true, "personal pass stays available while solo")
        T.eq(leader.CbAutoSend:IsEnabled(), true, "automatic send stays available while solo")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Draft", "a roster update keeps the unsent draft")
        T.eq(leader.PathReason:GetText(), bramor.KART.L.LC_REASON_SOLO_AUTO,
            "solo with automatic send names that preparation")
        T.eq(sheets(), beforeSolo, "going solo sends nothing")
        T.eq(bramor.env.KART_Settings.kartCouncilActive, flagBefore, "going solo leaves the flag")

        leader.ButtonBoxes[1]:SetText("Town")
        leader.ButtonBoxes[2]:SetText("Gear")
        for i = 3, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
        leader.CbPath:SetChecked(true)
        local savedChat = {}
        bramor.env.print = function(msg) savedChat[#savedChat + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        bramor.env.print = nil
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_SAVED_AUTO,
            "solo with automatic send confirms under the button")
        T.eq(savedChat[1], "|cff00ff00KART:|r " .. bramor.KART.L.LC_SHEET_SAVED_AUTO,
            "solo with automatic send confirms in chat")
        T.eq(sheets(), beforeSolo, "solo stores the sheet and does not publish")
        T.eq(bramor.env.KART_Settings.kartCouncilActive, flagBefore, "solo does not change the flag")
        T.eq(bramor.env.KART_Settings.lcSheet.council, true, "solo stores the path draft")
        T.deep_eq(bramor.env.KART_Settings.lcSheet.buttons, { "Town", "Gear" },
            "solo stores the buttons")
        T.is_nil(bramor.env.KART_Settings.lcSheet.distributor, "solo stores no distributor")

        -- The reported case: the tick, no button, and a reload paints the page again.
        leader.CbPath:SetChecked(false)
        leader.NoteBoxes[2]:SetChecked(true)
        click(bramor, leader.NoteBoxes[2])
        RaidSim.As(bramor, function() bramor.KART.LC.AdoptSaved() end)
        T.eq(leader.NoteBoxes[2]:GetChecked(), true, "solo keeps a note tick without the button")
        T.eq(bramor.env.KART_Settings.lcSheet.rules, 32, "solo stores the note tick at once")
        T.eq(bramor.env.KART_Settings.lcSheet.council, true, "and leaves the prepared council on")
        T.eq(sheets(), beforeSolo, "and sends nothing")
        leader.NoteBoxes[2]:SetChecked(false)
        click(bramor, leader.NoteBoxes[2])

        local pathChat = {}
        bramor.env.print = function(msg) pathChat[#pathChat + 1] = tostring(msg) end
        leader.CbPath:SetChecked(false)
        click(bramor, leader.CbPath)
        bramor.env.print = nil
        T.eq(bramor.env.KART_Settings.lcSheet.council, false,
            "the switch stores the off draft")
        T.eq(bramor.env.KART_Settings.kartCouncilActive, flagBefore,
            "the switch leaves the live path")
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_SAVED_AUTO,
            "the switch uses the same green line")
        T.eq(pathChat[1], "|cff00ff00KART:|r " .. bramor.KART.L.LC_SHEET_SAVED_AUTO,
            "the switch confirms in chat")
        T.eq(sheets(), beforeSolo, "the switch does not publish")
        T.eq(leader.PathReason:GetText(), string.format(bramor.KART.L.LC_REASON_SOLO_PLAN,
            bramor.KART.L.LC_CHIP_KART, bramor.KART.L.LC_CHIP_RC),
            "solo names KART now and RC prepared")

        local keptLoaded = KARTTEST.rcLoaded
        local keptAddon = _G.RCLootCouncil
        KARTTEST.rcLoaded = nil
        _G.RCLootCouncil = nil
        bramor.env.KART_Settings.kartCouncilActive = false
        pathChat = {}
        bramor.env.print = function(msg) pathChat[#pathChat + 1] = tostring(msg) end
        leader.CbPath:SetChecked(true)
        click(bramor, leader.CbPath)
        bramor.env.print = nil
        T.eq(bramor.env.KART_Settings.lcSheet.council, true,
            "the switch stores the on draft")
        T.eq(bramor.env.KART_Settings.kartCouncilActive == true, false,
            "the on draft stays off the live path")
        T.eq(leader.PathReason:GetText(), string.format(bramor.KART.L.LC_REASON_SOLO_PLAN,
            bramor.KART.L.LC_CHIP_OFF, bramor.KART.L.LC_CHIP_KART),
            "solo names OFF now and KART prepared")
        T.eq(pathChat[1], "|cff00ff00KART:|r " .. bramor.KART.L.LC_SHEET_SAVED_AUTO,
            "turning the switch back on confirms in chat")

        _G.RCLootCouncil = {}
        KARTTEST.rcLoaded = true
        RaidSim.As(bramor, function() leader.RefreshSheetReason() end)
        T.eq(leader.PathReason:GetText(), string.format(bramor.KART.L.LC_REASON_SOLO_PLAN,
            bramor.KART.L.LC_CHIP_RC, bramor.KART.L.LC_CHIP_KART),
            "solo names RC now when RC is loaded")
        KARTTEST.rcLoaded = nil
        _G.RCLootCouncil = nil

        bramor.env.KART_Settings.lcAutoSendSheet = false
        RaidSim.As(bramor, function() leader.RefreshSheetReason() end)
        T.eq(leader.PathReason:GetText(), string.format(bramor.KART.L.LC_REASON_SOLO_PLAN,
            bramor.KART.L.LC_CHIP_OFF, bramor.KART.L.LC_CHIP_KART),
            "a differing draft keeps the plan line when automatic send is off")
        KARTTEST.rcLoaded = keptLoaded
        _G.RCLootCouncil = keptAddon
        bramor.env.KART_Settings.lcAutoSendSheet = true
        bramor.env.KART_Settings.kartCouncilActive = flagBefore
        RaidSim.As(bramor, function() leader.RefreshSheetReason() end)
        T.eq(leader.PathReason:GetText(), bramor.KART.L.LC_REASON_SOLO_AUTO,
            "a matching draft keeps the preparation line")

        bramor.env.KART_Settings.lcAutoSendSheet = false
        local manualChat = {}
        bramor.env.print = function(msg) manualChat[#manualChat + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        bramor.env.print = nil
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_SAVED_MANUAL,
            "solo with automatic send off names the button")
        T.eq(manualChat[1], "|cff00ff00KART:|r " .. bramor.KART.L.LC_SHEET_SAVED_MANUAL,
            "that save is also one chat line")
        bramor.env.KART_Settings.lcAutoSendSheet = true
        for i = 1, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
        local refused = {}
        bramor.env.print = function(msg) refused[#refused + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(#refused, 0, "solo refusal does not print")
        T.eq(leader.SheetNotice:GetText(), bramor.KART.L.LC_SHEET_EMPTY,
            "solo refusal uses the empty line")
        T.deep_eq(bramor.env.KART_Settings.lcSheet.buttons, { "Town", "Gear" },
            "solo refusal does not store")
        T.eq(leader.CbPath:GetChecked(), true, "solo refusal snaps back to the draft")
        T.eq(sheets(), beforeSolo, "solo refusal sends nothing")
        bramor.env.print = nil

        KARTTEST.solo[bramor.unit] = nil
        local beforeReturn = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(leader.BtnResend.text:GetText(), bramor.KART.L.LC_BTN_RESEND,
            "a formed raid names the button send")
        T.eq(leader.CbPath.text:GetText(), bramor.KART.L.LC_SET_PATH,
            "a formed raid names the switch for this raid")
        T.eq(sheets(), beforeReturn + 1, "forming the raid sends the saved sheet once")
        T.deep_eq(heard("buttons"), { "Town", "Gear" }, "peers receive the saved buttons")
        T.eq(heard("council"), true, "peers receive the saved path")
        T.is_nil(heard("distributor"), "the automatic send stores no distributor")
        everyFlag(true, "automatic send applies the sheet path")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Town",
            "the automatic send refills the boxes from the saved sheet")
        local again = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), again, "the same roster does not send again")

        RaidSim.Promote(sim, "Merrit")
        RaidSim.As(bramor, function() leader.RefreshSheetEnablement() end)
        T.eq(leader.CbPath:IsEnabled(), false, "losing the lead locks the sheet")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Town", "a lead change does not refill the draft")
        RaidSim.As(merrit, function() editor.RefreshSheetEnablement() end)
        T.eq(editor.CbPath:IsEnabled(), true, "the new leader can edit")
        RaidSim.Promote(sim, "Bramor")
        KARTTEST.solo = {}
    end
    savedAndRoster()

    local function regen()
        local list = bramor.KART._modules or {}
        for i = 1, #list do
            local row = list[i]
            if row.name == "rc" and row.hooks and row.hooks.OnRegenEnabled then
                row.hooks.OnRegenEnabled()
            end
        end
    end
    local function autoSend()
        local quiet = sheets()
        RaidSim.Promote(sim, "Merrit")
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), quiet, "a raider sends nothing")
        RaidSim.Promote(sim, "Bramor")

        KARTTEST.SetGroupIsRaid(false)
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        KARTTEST.solo[bramor.unit] = nil
        local partyBefore = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), partyBefore, "a party sends nothing")
        KARTTEST.SetGroupIsRaid(true)

        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        KARTTEST.solo[bramor.unit] = nil
        KARTTEST.inCombat = true
        local combatBefore = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), combatBefore, "combat holds the send")
        KARTTEST.inCombat = false
        T.eq(sheets(), combatBefore, "clearing the flag without the event does not send")
        RaidSim.As(bramor, regen)
        T.eq(sheets(), combatBefore + 1, "the send leaves after combat")

        local sinja = RaidSim.Leave(sim, "Sinja")
        sinja.env.KART_Settings.lcSheet = nil
        sinja.env.KART_Settings.kartCouncilActive = false
        local leftBefore = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), leftBefore, "someone leaving does not send")
        local joinBefore = sheets()
        RaidSim.Join(sim, sinja)
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), joinBefore, "a join does not send before the quiet period")
        leader.ButtonBoxes[1]:SetText("Not sent")
        leader.RuleBoxes.announce:SetChecked(true)
        KARTTEST.AdvanceTime(4.9)
        T.eq(sheets(), joinBefore, "4.9 seconds is still quiet")
        KARTTEST.AdvanceTime(0.2)
        T.eq(sheets(), joinBefore + 1, "one send after 5 seconds")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Not sent", "a join keeps an answer the lead is typing")
        T.eq(leader.RuleBoxes.announce:GetChecked(), true, "and a rule not sent yet")
        RaidSim.As(bramor, function() leader.RefreshSheetControls() end)
        T.eq(sinja.env.KART_Settings.lcSheet and sinja.env.KART_Settings.lcSheet.council, true,
            "the late joiner receives the sheet")
        T.eq(sinja.env.KART_Settings.kartCouncilActive, true, "the late joiner receives the flag")

        local corvin = RaidSim.Leave(sim, "Corvin")
        local alricLeft = RaidSim.Leave(sim, "Alric")
        corvin.env.KART_Settings.lcSheet = nil
        alricLeft.env.KART_Settings.lcSheet = nil
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        local burst = sheets()
        RaidSim.Join(sim, corvin)
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        RaidSim.Join(sim, alricLeft)
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), burst, "a burst of joins waits")
        KARTTEST.AdvanceTime(5)
        T.eq(sheets(), burst + 1, "a burst of joins sends once")
        T.eq(corvin.env.KART_Settings.lcSheet ~= nil, true, "the first joiner receives it")
        T.eq(alricLeft.env.KART_Settings.lcSheet ~= nil, true, "the second joiner receives it")

        bramor.env.KART_Settings.lcAutoSendSheet = false
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(leader.PathReason:GetText(), bramor.KART.L.LC_REASON_SOLO_MANUAL,
            "solo with automatic send off names the button")
        KARTTEST.solo[bramor.unit] = nil
        local offBefore = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), offBefore, "automatic send off sends nothing")
        bramor.env.KART_Settings.lcAutoSendSheet = true
        KARTTEST.solo = {}
        KARTTEST.inCombat = false
        KARTTEST.SetGroupIsRaid(true)

        local SINJA = sinja.guid
        local function forgetRoster()
            KARTTEST.solo[bramor.unit] = true
            RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
            KARTTEST.solo[bramor.unit] = nil
        end

        -- A locked card shows the live path. An editable card keeps its tick.
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.SaveLocalSheet({ council = true }), true,
                "solo stores an on draft")
        end)
        T.eq(bramor.env.KART_Settings.lcSheet.own, true, "a solo draft is his own sheet")
        bramor.env.KART_Settings.kartCouncilActive = false
        RaidSim.As(bramor, function() leader.RefreshSheetEnablement() end)
        local activeWord = bramor.KART.L.LC_CHIP_OFF
        if bramor.KART.RC.IsRCLoaded() then activeWord = bramor.KART.L.LC_CHIP_RC end
        T.eq(leader.PathReason:GetText(), string.format(bramor.KART.L.LC_REASON_SOLO_PLAN,
            activeWord, bramor.KART.L.LC_CHIP_KART),
            "solo names the prepared path when the draft differs")
        T.eq(leader.CbPath:GetChecked(), true, "an editable card keeps the draft tick while solo")
        KARTTEST.solo[bramor.unit] = nil
        leader.CbPath:SetChecked(true)
        RaidSim.As(bramor, function() leader.RefreshSheetEnablement() end)
        T.eq(leader.CbPath:GetChecked(), true, "an editable card keeps the draft tick")
        T.eq(bramor.env.KART_Settings.lcSheet.council, true, "the draft keeps the path")
        RaidSim.Promote(sim, "Merrit")
        RaidSim.As(bramor, function() leader.RefreshSheetEnablement() end)
        T.eq(leader.CbPath:GetChecked(), false, "a locked card shows the live path")
        T.eq(bramor.env.KART_Settings.lcSheet.council, true,
            "locking the card keeps the saved draft")
        T.eq(bramor.env.KART_Settings.kartCouncilActive == true, false,
            "the live path stays off")
        RaidSim.Promote(sim, "Bramor")

        -- Combat catch-up must not send once the group is a party.
        KARTTEST.SetGroupIsRaid(true)
        forgetRoster()
        KARTTEST.inCombat = true
        local held = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), held, "combat holds a fresh roster")
        KARTTEST.SetGroupIsRaid(false)
        KARTTEST.inCombat = false
        RaidSim.As(bramor, regen)
        T.eq(sheets(), held, "leaving combat in a party sends nothing")
        KARTTEST.SetGroupIsRaid(true)

        bramor.env.KART_Settings.lcSheet = nil
        bramor.env.KART_Settings.rcCouncilMembers = ""
        sinja.env.KART_Settings.kartCouncilActive = true
        forgetRoster()
        local bare = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), bare + 1, "a lead with no saved sheet sends council off")
        T.eq(sinja.env.KART_Settings.kartCouncilActive, false,
            "that sheet turns a raider off")
        T.eq(sinja.env.KART_Settings.lcSheet.council, false,
            "the raider stores council off")
        T.is_nil(sinja.env.KART_Settings.lcSheet.buttons,
            "default buttons stay off the wire")

        bramor.env.KART_Settings.lcSheet = { council = false, own = true }
        sinja.env.KART_Settings.kartCouncilActive = true
        forgetRoster()
        local storedOff = sheets()
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(sheets(), storedOff + 1, "council off with the default buttons is sent")
        T.eq(sinja.env.KART_Settings.kartCouncilActive, false,
            "a raider left on turns off")
        T.eq(sinja.env.KART_Settings.lcSheet.council, false,
            "the stored off sheet is what the raider keeps")
        T.is_nil(sinja.env.KART_Settings.lcSheet.buttons,
            "the stored off sheet keeps the default buttons off the wire")

        -- A received sheet must not be published again by the lead who accepted it.
        -- The raid already stores this distributor, the path is on, and the lead's
        -- roster is empty, so an echo would be a second sheet.
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, own = true,
            }), true, "the lead names the distributor on the wire")
        end)
        forgetRoster()
        local echoBefore = sheets()
        RaidSim.As(merrit, function()
            T.eq(merrit.KART.LC.PublishSheet({ council = false, distributor = MERRIT }), true,
                "the saved distributor still publishes")
        end)
        T.eq(sheets(), echoBefore + 1, "a received off sheet is not echoed")
        T.eq(heard("distributor"), MERRIT, "the echo does not replace the distributor")

        bramor.env.KART_Settings.rcCouncilMembers = "Merrit;Sinja"
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, own = true }), true,
                "the lead sends the council he named")
        end)
        T.deep_eq(heard("councilList"), { MERRIT, SINJA }, "peers store both council names")
        T.eq(merrit.env.KART_Settings.lcSheet.own, false, "a received sheet is not his")
        merrit.env.KART_Settings.rcCouncilMembers = ""
        T.eq(#(merrit.env.KART_Settings.lcSheet.councilList or {}), 2,
            "Merrit kept the received council")
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        RaidSim.Promote(sim, "Merrit")
        local forwardBefore = sheets()
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), forwardBefore + 1, "a lead change sends without a roster event")
        T.deep_eq(heard("councilList"), { MERRIT, SINJA },
            "the new lead forwards the received council")
        RaidSim.Promote(sim, "Bramor")

        -- The same raid keeps a received sheet across a reload. Leaving drops it.
        RaidSim.As(merrit, function() merrit.KART.LC.Load() end)
        local reloaded = mustSheet(merrit, "a reload in the raid keeps the received sheet")
        T.eq(reloaded.own, false, "a reload in the raid keeps the received sheet")
        assert(reloaded.councilList, "a reload in the raid keeps the council")
        T.eq(#reloaded.councilList, 2, "a reload in the raid keeps the council")
        local ownPath = bramor.env.KART_Settings.kartCouncilActive
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.SaveLocalSheet({ council = true }), true,
                "an own sheet can be saved outside the raid")
            leader.OnRosterUpdate()
        end)
        T.eq(bramor.env.KART_Settings.lcSheet.own, true,
            "leaving the raid keeps his own sheet")
        T.eq(bramor.env.KART_Settings.lcSheet.council, true,
            "leaving the raid keeps his own path")
        T.eq(bramor.env.KART_Settings.kartCouncilActive, ownPath,
            "an own sheet outside the raid leaves the path")
        KARTTEST.solo[bramor.unit] = nil
        local dropBefore = sheets()
        KARTTEST.solo[merrit.unit] = true
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        T.is_nil(merrit.env.KART_Settings.lcSheet,
            "leaving the raid drops a received sheet")
        T.eq(merrit.env.KART_Settings.kartCouncilActive, false,
            "leaving the raid turns his path off")
        T.eq(merrit.KART.RC.IsActive(), true, "leaving the raid turns the RC companion on")
        T.eq(sheets(), dropBefore, "leaving the raid sends nothing")
        RaidSim.Promote(sim, "Merrit")
        KARTTEST.solo[merrit.unit] = nil
        local fresh = sheets()
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        T.eq(sheets(), fresh + 1, "leading a new raid sends council off once")
        everyFlag(false, "a new raid turns council off")
        T.eq(heard("council"), false, "the new raid sends council off")
        T.is_nil(heard("councilList"), "the old council list is not sent")
        RaidSim.As(sinja, function() sinja.KART.LC.Load() end)
        local inside = mustSheet(sinja, "a reload in the raid keeps the off sheet she received")
        T.eq(inside.own, false, "a reload in the raid keeps the off sheet she received")
        KARTTEST.solo[sinja.unit] = true
        RaidSim.As(sinja, function() sinja.KART.LC.Load() end)
        local outside = mustSheet(sinja, "a reload outside the raid keeps a young received sheet")
        T.eq(outside.own, false, "a reload outside the raid keeps a young received sheet")
        KARTTEST.solo[sinja.unit] = nil
        RaidSim.Promote(sim, "Bramor")

        -- An empty received list must not be filled from the new lead's names.
        bramor.env.KART_Settings.rcCouncilMembers = ""
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, own = true }), true,
                "the lead sends a sheet with no council list")
        end)
        T.is_nil(heard("councilList"), "peers store no council list")
        T.eq(merrit.env.KART_Settings.lcSheet.own, false, "that sheet is not Merrit's")
        merrit.env.KART_Settings.rcCouncilMembers = "Alric"
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        RaidSim.Promote(sim, "Merrit")
        local emptyBefore = sheets()
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), emptyBefore + 1, "a lead change forwards the empty council once")
        T.is_nil(heard("councilList"),
            "the new lead does not fill the council from his own names")
        T.eq(merrit.env.KART_Settings.rcCouncilMembers, "Alric",
            "his own council names stay on the card")

        local covered = sheets()
        T.eq(merrit.KART.LC.CoveredRosterCount() > 0, true,
            "the lead has covered this raid")
        RaidSim.Promote(sim, "Bramor")
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), covered, "the old lead sends nothing when the lead changes")
        T.eq(merrit.KART.LC.CoveredRosterCount(), 0,
            "the old lead forgets the covered roster")

        bramor.env.KART_Settings.lcSheet = { council = false, own = true }
        forgetRoster()
        local twice = sheets()
        RaidSim.As(bramor, function()
            bramor.KART.LC.ConsiderAutoSend()
            bramor.KART.LC.ConsiderAutoSend()
        end)
        T.eq(sheets(), twice + 1, "two passes in a row send once")

        -- ADDON_LOADED while the roster is not in yet. A young received sheet
        -- stays, and a later lead change forwards it.
        bramor.env.KART_Settings.rcCouncilMembers = "Merrit;Sinja"
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, own = true }), true,
                "the lead sends a sheet the reload will keep")
        end)
        local received = mustSheet(merrit, "Merrit received that sheet")
        T.eq(received.own, false, "Merrit received that sheet")
        T.eq(type(received.receivedAt), "number", "a received sheet records the time")
        T.is_nil(bramor.env.KART_Settings.lcSheet.receivedAt, "an own sheet records no time")
        KARTTEST.solo[merrit.unit] = true
        RaidSim.As(merrit, function() merrit.KART.LC.AdoptSaved() end)
        local keptLoad = mustSheet(merrit, "ADDON_LOADED outside the raid keeps a young received sheet")
        T.eq(keptLoad.own, false, "ADDON_LOADED outside the raid keeps a young received sheet")
        assert(keptLoad.councilList, "that load keeps the council")
        T.eq(#keptLoad.councilList, 2, "that load keeps the council")
        KARTTEST.solo[merrit.unit] = nil
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        RaidSim.Promote(sim, "Merrit")
        local keptBefore = sheets()
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), keptBefore + 1, "a later lead change forwards the sheet kept at load")
        T.deep_eq(heard("councilList"), { MERRIT, SINJA },
            "the sheet kept at load is the one he forwards")

        -- Thirteen hours is past the limit. Eleven is not. No stamp is expired.
        RaidSim.Promote(sim, "Bramor")
        local aged = mustSheet(merrit, "a 13 hour sheet stays while he is still in the raid")
        aged.receivedAt = time() - 13 * 60 * 60
        merrit.env.KART_Settings.rcCouncilMembers = ""
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        T.eq(#(merrit.env.KART_Settings.lcSheet.councilList or {}), 2,
            "a 13 hour sheet stays while he is still in the raid")
        RaidSim.Promote(sim, "Merrit")
        local oldBefore = sheets()
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), oldBefore + 1, "a 13 hour sheet sends council off")
        T.eq(heard("council"), false, "the 13 hour sheet is not forwarded")
        T.is_nil(heard("councilList"), "the old council is not sent")

        RaidSim.Promote(sim, "Bramor")
        bramor.env.KART_Settings.rcCouncilMembers = "Merrit;Sinja"
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, own = true }), true,
                "the lead sends a sheet that is eleven hours old")
        end)
        local eleven = mustSheet(merrit, "an 11 hour sheet is forwarded")
        eleven.receivedAt = time() - 11 * 60 * 60
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        RaidSim.Promote(sim, "Merrit")
        local youngBefore = sheets()
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), youngBefore + 1, "an 11 hour sheet is forwarded")
        T.deep_eq(heard("councilList"), { MERRIT, SINJA },
            "an 11 hour sheet keeps the council")

        RaidSim.Promote(sim, "Bramor")
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, own = true }), true,
                "the lead sends a sheet with no recorded time")
        end)
        local unstamped = mustSheet(merrit, "a sheet with no received time sends council off")
        unstamped.receivedAt = nil
        merrit.env.KART_Settings.rcCouncilMembers = ""
        RaidSim.As(merrit, function() editor.OnRosterUpdate() end)
        RaidSim.Promote(sim, "Merrit")
        local bareBefore = sheets()
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PARTY_LEADER_CHANGED")
        end)
        T.eq(sheets(), bareBefore + 1, "a sheet with no received time sends council off")
        T.eq(heard("council"), false, "a sheet with no received time is not forwarded")

        sinja.env.KART_Settings.lcSheet = {
            council = true, own = false, councilList = { MERRIT },
        }
        RaidSim.As(sinja, function() sinja.KART.LC.AdoptSaved() end)
        T.is_nil(sinja.env.KART_Settings.lcSheet,
            "a received sheet with no time is dropped on load")
        sinja.env.KART_Settings.lcSheet = {
            council = true, own = false, councilList = { MERRIT },
        }
        KARTTEST.solo[sinja.unit] = true
        RaidSim.As(sinja, function() sinja.KART.RC.OnRosterUpdate() end)
        T.is_nil(sinja.env.KART_Settings.lcSheet,
            "a received sheet with no time is dropped outside the raid")
        KARTTEST.solo[sinja.unit] = nil

        sinja.env.KART_Settings.kartCouncilActive = true
        sinja.env.KART_Settings.lcSheet = {
            council = true, own = false, receivedAt = time() - 13 * 60 * 60,
            councilList = { MERRIT },
        }
        RaidSim.As(sinja, function()
            sinja.KART.LC.AdoptSaved()
            sinja.KART.LC.SyncBound()
            KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", true, false)
        end)
        T.is_nil(sinja.env.KART_Settings.lcSheet, "a 13 hour sheet is dropped on load")
        T.eq(sinja.env.KART_Settings.kartCouncilActive, false,
            "dropping it on load turns the path off")
        T.eq(sinja.KART.RC.IsActive(), true, "the RC companion is on after that load")
        T.eq(prefixes(sinja, "KARTCL"), 0, "an expired load binds no council prefix")
        T.eq(rollRows("Sinja"), 0, "an expired load binds no loot roll")

        bramor.env.KART_Settings.lcSheet = { council = true, own = true }
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function() bramor.KART.LC.AdoptSaved() end)
        T.eq(bramor.env.KART_Settings.lcSheet.own, true,
            "an own sheet with no received time stays on load")
        KARTTEST.solo[bramor.unit] = nil

        KARTTEST.solo = {}
        KARTTEST.inCombat = false
        KARTTEST.SetGroupIsRaid(true)
    end
    autoSend()

    local elapsed = os.clock() - started
    print(string.format("lc-switch %.4fs", elapsed))
    T.eq(elapsed < 0.25, true, "the switch cases stay under 0.25 s")
end, debug.traceback)

restore()
if not ok then error(err, 0) end
