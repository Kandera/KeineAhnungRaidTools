-- Stufe 6c: the distributor's loot-path switch, the sheet controls, and the personal pass.
-- No countdown, no probe, and no recorder.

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
        client.KART.SettingsPanel = CreateFrame("Frame", nil, UIParent)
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

local function restore()
    if savedKeys and merrit and merrit.KART and merrit.KART.L then
        for i = 1, #KEYS do merrit.KART.L[KEYS[i]] = savedKeys[i] end
    end
    KARTTEST.rolls[ROLL] = nil
    KARTTEST.solo = {}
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
    T.eq(leader.DistributorLabel:GetText(), bramor.KART.L.LC_SET_DISTRIBUTOR,
        "the distributor field names the lootmaster")
    T.eq(leader.DistributorBox:GetText(), "", "an empty sheet leaves the distributor box empty")
    T.eq(#leader.ButtonBoxes, 6, "six answer boxes sit under pass")
    T.eq(leader.ButtonBoxes[1]:GetText(), "BIS", "an empty sheet shows the default first button")
    T.eq(leader.ButtonBoxes[6]:GetText(), "", "the sixth box starts empty")
    T.eq(leader.CbTransmog:GetChecked(), true, "the default list marks transmog")
    T.eq(leader.CouncilHint:GetText(), bramor.KART.L.LC_HINT_COUNCIL,
        "the council hint says members must be in the group")
    T.eq(leader.CbPath:IsEnabled(), true, "an empty lootmaster field enables the leader")
    T.eq(editor.CbPath:IsEnabled(), false, "a raider cannot switch an empty field")
    T.eq(editor.CbPath:GetChecked(), false, "the heard path starts off")
    T.eq(editor.CbAutoPass:IsEnabled(), true, "personal pass stays available off the path")
    T.eq(editor.CbAutoPass:GetChecked(), true, "personal pass starts on")
    local _, syncRel = leader.BtnSyncCouncil:GetPoint()
    T.eq(syncRel, leader.CouncilMembersEditBox, "the sync button stays on the council box")
    T.eq(leader.SettingsCard:GetHeight() > 210, true, "the sheet controls grow the card")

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

    leader.CbPath:SetChecked(true)
    click(bramor, leader.CbPath)
    everyFlag(true, "the leader's switch")
    T.is_nil(heard("distributor"), "an empty field is not stamped with the leader")
    T.is_nil(heard("buttons"), "the default list stays off the wire")
    T.eq(leader.CbPath:IsEnabled(), true, "the leader still holds an empty field")

    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            "the leader names the distributor")
    end)
    T.eq(heard("distributor"), MERRIT, "the raid stores the named distributor")
    T.eq(leader.CbPath:IsEnabled(), false, "the leader's control follows the named distributor")
    T.eq(editor.CbPath:IsEnabled(), true, "the named distributor can switch")
    T.eq(leader.CbAutoPass:IsEnabled(), true, "personal pass stays available to the leader")
    T.eq(leader.ButtonBoxes[1]:IsEnabled(), false, "the leader's button boxes follow the distributor")
    T.eq(editor.ButtonBoxes[1]:IsEnabled(), true, "the distributor's button boxes are live")
    everyFlag(true, "naming the distributor keeps the path")

    local whileOn = sheets()
    local refusedOn
    RaidSim.As(alric, function()
        refusedOn = alric.KART.LC.PublishSheet({ council = false, distributor = ALRIC })
    end)
    T.eq(refusedOn, false, "a stranger cannot turn the path off")
    T.eq(sheets(), whileOn, "that refusal sends nothing")
    T.eq(bramor.env.KART_Settings.lcSheet.distributor, MERRIT, "that refusal stores nothing over the sheet")
    everyFlag(true, "a stranger leaves the path on")

    editor.CbPath:SetChecked(false)
    click(merrit, editor.CbPath)
    everyFlag(false, "the distributor switches off")
    T.eq(heard("distributor"), MERRIT, "switching off keeps the distributor")
    T.eq(leader.CbPath:GetChecked(), false, "the leader sees the path go off")
    T.eq(leader.CbPath:IsEnabled(), false, "the leader still cannot switch")
    local rolled = #KARTTEST.lootRolls
    KARTTEST.rolls[ROLL] = { link = "item:249310", canNeed = true }
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", ROLL, 60000)
    end)
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", ROLL, 60000)
    end)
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

    RaidSim.As(merrit, function()
        local eb = editor.CouncilMembersEditBox
        eb:SetText("Alric")
        eb:GetScript("OnTextChanged")(eb)
    end)
    T.eq(merrit.env.KART_Settings.rcCouncilMembers, "Alric", "the council box writes the shared field")

    savedKeys = {}
    for i = 1, #KEYS do savedKeys[i] = merrit.KART.L[KEYS[i]] end
    for i = 1, #KEYS do merrit.KART.L[KEYS[i]] = GERMAN[i] end
    RaidSim.As(merrit, function() editor.RefreshSheetControls() end)
    T.eq(editor.ButtonBoxes[2]:GetText(), "Aufwertung", "the boxes show the locale default")
    click(merrit, editor.BtnResend)
    T.is_nil(heard("buttons"), "a locale default is not stored")
    T.is_nil(heard("transmog"), "the built-in mark is not stored")
    T.eq(heard("councilList") and heard("councilList")[1], ALRIC,
        "resend stores the council that is in the group")
    everyFlag(false, "resending the same path does not flip it")

    editor.CbTransmog:SetChecked(false)
    click(merrit, editor.BtnResend)
    T.deep_eq(heard("buttons"), ENGLISH, "turning the mark off sends the English words")
    T.is_nil(heard("transmog"), "mark off stores no transmog index")
    T.eq(heard("councilList") and heard("councilList")[1], ALRIC,
        "that resend keeps the council")

    editor.ButtonBoxes[1]:SetText("Later")
    for i = 2, #editor.ButtonBoxes do editor.ButtonBoxes[i]:SetText("") end
    editor.CbTransmog:SetChecked(false)
    click(merrit, editor.BtnResend)
    T.deep_eq(heard("buttons"), { "Later" }, "a custom button lands on the sheet")
    T.is_nil(heard("transmog"), "a custom list with the mark off stores no index")
    T.eq(alric.env.KART_Settings.lcSheet.buttons[1], "Later", "a peer stores the custom button")

    local beforeGap = sheets()
    editor.ButtonBoxes[3]:SetText("After")
    local gapOk
    RaidSim.As(merrit, function()
        gapOk = editor.PublishSheetDraft(false)
    end)
    T.eq(gapOk, false, "a gap in the buttons is refused")
    T.eq(sheets(), beforeGap, "a refused draft sends nothing")
    T.deep_eq(heard("buttons"), { "Later" }, "a refused draft leaves the stored buttons")

    local function resendY()
        local _, _, _, _, y = editor.BtnResend:GetPoint()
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
            transmog = 2,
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
        T.eq(painted.CbTransmog:GetChecked(), true, "the saved mark is painted")
        T.eq(painted.DistributorBox:GetText(), "Merrit", "the saved distributor is painted")
        T.eq(painted.CbPath:GetChecked(), false, "the saved path is off")

        merrit.env.KART_Settings.kartCouncilActive = false
        merrit.env.KART_Settings.lcSheet = {
            council = false, distributor = MERRIT, buttons = { "Need", "Greed" }, transmog = 2,
        }
        RaidSim.As(merrit, function() merrit.KART.LC.Load() end)
        T.eq(editor.ButtonBoxes[1]:GetText(), "Need", "Load repaints a card that is already open")
        editor.CbPath:SetChecked(true)
        click(merrit, editor.CbPath)
        T.deep_eq(alric.env.KART_Settings.lcSheet.buttons, { "Need", "Greed" },
            "the peer receives the saved buttons")
        T.eq(alric.env.KART_Settings.lcSheet.distributor, MERRIT,
            "the named distributor survives the send")
        T.eq(alric.env.KART_Settings.lcSheet.transmog, 2, "the saved mark survives the send")
        everyFlag(true, "the saved sheet turns the path on")

        sinja.env.KART_Settings.kartCouncilActive = true
        sinja.env.KART_Settings.lcSheet = {
            council = true, distributor = MERRIT, buttons = { "Need", "Greed" }, transmog = 2,
        }
        RaidSim.As(sinja, function()
            sinja.KART.LC.SyncBound()
            sinja.KART.LC.Load()
        end)
        build(sinja)
        T.eq(sinja.KART.RC.ButtonBoxes[1]:GetText(), "Need",
            "Load while the path is on paints the saved buttons")
        T.eq(sinja.KART.RC.DistributorBox:GetText(), "Merrit",
            "Load while the path is on paints the distributor")

        T.eq(leader.BtnResend:IsEnabled(), false,
            "U9 the leader's resend locks while the distributor is in the raid")
        T.eq(leader.DistributorBox:IsEnabled(), false,
            "the leader cannot rename a distributor who is in the raid")
        T.eq(editor.BtnResend:IsEnabled(), true, "the distributor's resend stays available")
        T.eq(leader.BtnResend:GetAlpha(), 0.45, "a locked resend is dimmed")
        T.eq(editor.CbPath:GetAlpha(), 1, "the distributor's path control stays solid")
        local beforeRight = sheets()
        local rightLine = {}
        bramor.env.print = function(msg) rightLine[#rightLine + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(sheets(), beforeRight, "a locked resend sends nothing")
        T.eq(rightLine[1], bramor.KART.L.LC_SHEET_NORIGHT, "a locked resend names the missing right")
        T.eq(leader.DistributorBox:GetText(), "Merrit", "a locked resend leaves the name")
        bramor.env.print = nil

        editor.DistributorBox:SetText("Alric")
        click(merrit, editor.BtnResend)
        T.eq(heard("distributor"), ALRIC, "the name box publishes the typed character")

        local GHOST = "Player-1096-0A1B2C99"
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({
                council = false, distributor = GHOST,
            }), true, "the leader can still publish when the named distributor is wrong")
        end)
        T.eq(leader.CbPath:IsEnabled(), true,
            "a named distributor who is not in the raid lets the leader edit")
        T.eq(editor.CbPath:IsEnabled(), false, "a raider cannot edit that rescue")
        T.eq(leader.DistributorBox:GetAlpha(), 1, "the leader's field is solid")

        RaidSim.As(bramor, function()
            bramor.KART.LC.PublishSheet({ council = false })
        end)
        T.eq(heard("distributor"), nil, "clearing the box publishes an empty field")

        leader.DistributorBox:SetText("")
        click(bramor, leader.BtnResend)
        T.is_nil(heard("distributor"), "D1 an empty field stores no distributor")

        local stranger = "Player-1096-0F00D00D"
        leader.DistributorBox:SetText(stranger)
        click(bramor, leader.BtnResend)
        T.eq(heard("distributor"), stranger, "D2 a raw guid with no cache is stored")

        local beforeTypo = sheets()
        leader.DistributorBox:SetText("Merritt")
        leader.CbPath:SetChecked(true)
        local namedLine = {}
        bramor.env.print = function(msg) namedLine[#namedLine + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(sheets(), beforeTypo, "a typo sends nothing")
        T.eq(namedLine[1], string.format(bramor.KART.L.LC_DIST_UNKNOWN, "Merritt"),
            "the line names the unknown distributor")
        T.eq(heard("distributor"), stranger, "a typo leaves the saved distributor")
        T.eq(leader.DistributorBox:GetText(), "Merritt", "a typo leaves the draft")
        T.eq(leader.CbPath:GetChecked(), false, "a typo snaps the path checkbox back")
        namedLine = {}
        local beforeClick = sheets()
        leader.CbPath:SetChecked(true)
        click(bramor, leader.CbPath)
        T.eq(sheets(), beforeClick, "a typo on the path control sends nothing")
        T.eq(leader.CbPath:GetChecked(), false, "the path control snaps back after a typo")
        T.eq(leader.DistributorBox:GetText(), "Merritt", "the path control leaves the typed name")
        T.eq(namedLine[1], string.format(bramor.KART.L.LC_DIST_UNKNOWN, "Merritt"),
            "the path control names the unknown distributor")
        bramor.env.print = nil
        leader.DistributorBox:SetText("")
        click(bramor, leader.BtnResend)
        T.is_nil(heard("distributor"), "D1 clearing the field stores no distributor")

        for i = 1, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
        local beforeEmpty = sheets()
        local emptyLine = {}
        bramor.env.print = function(msg) emptyLine[#emptyLine + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(sheets(), beforeEmpty, "an empty list sends nothing")
        T.eq(emptyLine[1], bramor.KART.L.LC_SHEET_EMPTY, "an empty list names that reason")
        T.eq(leader.ButtonBoxes[1]:GetText(), "", "an empty list leaves the draft")
        bramor.env.print = nil

        leader.ButtonBoxes[1]:SetText("Need" .. string.char(1))
        local beforeChar = sheets()
        local charLine = {}
        bramor.env.print = function(msg) charLine[#charLine + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(sheets(), beforeChar, "a control character sends nothing")
        T.eq(charLine[1], bramor.KART.L.LC_SHEET_BADCHAR, "a control character names that reason")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Need" .. string.char(1),
            "a control character leaves the draft")
        bramor.env.print = nil

        leader.ButtonBoxes[1]:SetText("Need")
        leader.ButtonBoxes[2]:SetText("")
        leader.ButtonBoxes[3]:SetText("Greed")
        local printed = {}
        bramor.env.print = function(msg) printed[#printed + 1] = tostring(msg) end
        click(bramor, leader.BtnResend)
        T.eq(#printed, 1, "a refused resend prints one line")
        T.eq(printed[1], bramor.KART.L.LC_SHEET_GAP, "the line names the gap")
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
        T.eq(#printed, 1, "a refused path click prints one line")
        T.eq(printed[1], bramor.KART.L.LC_SHEET_GAP, "the path click names the gap")
        bramor.env.print = nil

        leader.ButtonBoxes[2]:SetText("Greed")
        for i = 3, #leader.ButtonBoxes do leader.ButtonBoxes[i]:SetText("") end
        leader.CbTransmog:SetChecked(true)
        leader.CbPath:SetChecked(true)
        click(bramor, leader.CbPath)
        everyFlag(true, "U10 the path turns on")
        T.eq(heard("transmog"), 2, "U4 the mark is the last filled button")
        T.deep_eq(heard("buttons"), { "Need", "Greed" }, "U4 the custom list is stored")
        click(bramor, leader.BtnResend)
        everyFlag(true, "U10 a resend while the path is on leaves everyone on")

        leader.ButtonBoxes[1]:SetText("Draft")
        leader.DistributorBox:SetText("Keepme")
        KARTTEST.solo[bramor.unit] = true
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(leader.CbPath:IsEnabled(), false, "solo locks the sheet while the council is on")
        T.eq(leader.ButtonBoxes[1]:IsEnabled(), false, "solo locks the answer boxes")
        T.eq(leader.DistributorBox:IsEnabled(), false, "solo locks the distributor field")
        T.eq(leader.BtnResend:IsEnabled(), false, "solo locks resend")
        T.eq(leader.CbTransmog:IsEnabled(), false, "solo locks the mark")
        T.eq(leader.CbAutoPass:IsEnabled(), true, "personal pass stays available while solo")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Draft", "a roster update keeps the unsent draft")
        T.eq(leader.DistributorBox:GetText(), "Keepme", "a roster update keeps the unsent name")
        T.eq(leader.CbPath:GetAlpha(), 0.45, "a locked control is dimmed")
        KARTTEST.solo[bramor.unit] = nil
        RaidSim.As(bramor, function() leader.OnRosterUpdate() end)
        T.eq(leader.CbPath:IsEnabled(), true, "a group leader can edit an empty field")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Draft", "joining does not refill the draft")
        T.eq(leader.CbPath:GetAlpha(), 1, "an enabled control is solid")
        RaidSim.Promote(sim, "Merrit")
        RaidSim.As(bramor, function() leader.RefreshSheetEnablement() end)
        T.eq(leader.CbPath:IsEnabled(), false, "losing the lead locks the sheet")
        T.eq(leader.ButtonBoxes[1]:GetText(), "Draft", "a lead change does not refill the draft")
        RaidSim.As(merrit, function() editor.RefreshSheetEnablement() end)
        T.eq(editor.CbPath:IsEnabled(), true, "the new leader can edit an empty field")
        RaidSim.Promote(sim, "Bramor")
        KARTTEST.solo = {}
    end
    savedAndRoster()

    local elapsed = os.clock() - started
    print(string.format("lc-switch %.4fs", elapsed))
    T.eq(elapsed < 0.25, true, "the switch cases stay under 0.25 s")
end, debug.traceback)

restore()
if not ok then error(err, 0) end
