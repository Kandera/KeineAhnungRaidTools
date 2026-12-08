local addonName, KART = ...
if KART.IS_FOREVER then return end
KART.RC = KART.RC or {}
local RC = KART.RC
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")
local Identity = KASC.Identity

local mlMissingWarned = {}
local awardRegistered = false
local votingFrameHooked = false
local mlStatusHooked = false
local suppressAward = false
local originalAwardFn
local originalRightClickMenu
local originalMenuInitialize
local hookedVotingFrame
local hookedMenuFrame

-- True while the RC companion is the loot path. The KART council sets
-- kartCouncilActive before a distribution. Nothing sets it until that
-- switch exists, so the default is on. Off means every RC entry returns.
function RC.IsActive()
    return not (KART_Settings and KART_Settings.kartCouncilActive == true)
end

local function ShowNickNames()
    return KART_Settings and KART_Settings.rcShowNickNames ~= false
end

local function PlainUiText(s)
    if type(s) ~= "string" then return s end
    return (s:gsub("|", "||"))
end

function RC.DisplayName(unitOrName)
    if UnitExists(unitOrName) then
        if ShowNickNames() then
            local _, original = Identity.GetNickname(unitOrName)
            if original then return PlainUiText(original) end
        end
        return PlainUiText(Ambiguate(UnitName(unitOrName) or unitOrName, "short"))
    end
    if ShowNickNames() then
        local key = Identity.ResolvePlayer(unitOrName)
        local unit = Identity.FindUnitForKey(key)
        if unit then
            local _, original = Identity.GetNickname(unit)
            if original then return PlainUiText(original) end
        end
    end
    return PlainUiText(Ambiguate(unitOrName, "short"))
end

-- Award + RightClickMenu wraps exist only on council-not-ML. The lead is RC's ML;
-- a KART closure on that client's Award/menu taints TradeFrame: the session stays
-- open and the next InitiateTrade is "you are already trading" until reload.
local function WrappedAward(self, session, winnerName, response, ...)
    if not RC.IsActive() then
        if originalAwardFn then return originalAwardFn(self, session, winnerName, response, ...) end
        return
    end
    if suppressAward then return end
    local addon = RC.GetAddon()
    if addon and addon.isMasterLooter then
        return originalAwardFn(self, session, winnerName, response, ...)
    end
    RC.RequestAward(session, winnerName, response, ...)
end

local function WrappedRightClickMenu(self, ...)
    if not RC.IsActive() then
        if originalRightClickMenu then return originalRightClickMenu(self, ...) end
        return
    end
    local addon = RC.GetAddon()
    if not addon or not originalRightClickMenu then return end
    if not addon.isMasterLooter and not addon.isCouncil then
        return originalRightClickMenu(self, ...)
    end
    local wasML = addon.isMasterLooter
    if not wasML then addon.isMasterLooter = true end
    suppressAward = true
    local callOk, err = pcall(originalRightClickMenu, self, ...)
    suppressAward = false
    addon.isMasterLooter = wasML
    if not callOk then error(err) end
end

local function ShouldRelayAward(addon)
    return addon and addon.isCouncil and not addon.isMasterLooter
end

local function EnsureMLStatusHooks(addon)
    if mlStatusHooked or type(addon) ~= "table" then return end
    if type(addon.NewMLCheck) == "function" then
        hooksecurefunc(addon, "NewMLCheck", function()
            RC.SyncAwardWrap()
        end)
    end
    if type(addon.OnCouncilReceived) == "function" then
        hooksecurefunc(addon, "OnCouncilReceived", function()
            RC.SyncAwardWrap()
        end)
    end
    mlStatusHooked = true
end

function RC.SyncAwardWrap()
    local addon = RC.GetAddon()
    local ml = _G.RCLootCouncilML
    if not addon or not ml or type(ml.Award) ~= "function" then return false end
    if not originalAwardFn then
        originalAwardFn = ml.Award
    end
    EnsureMLStatusHooks(addon)
    if RC.IsActive() and ShouldRelayAward(addon) then
        ml.Award = WrappedAward
        if hookedVotingFrame and originalRightClickMenu then
            hookedVotingFrame.RightClickMenu = WrappedRightClickMenu
        end
        if hookedMenuFrame then
            hookedMenuFrame.initialize = WrappedRightClickMenu
        end
    else
        ml.Award = originalAwardFn
        if hookedVotingFrame and originalRightClickMenu then
            hookedVotingFrame.RightClickMenu = originalRightClickMenu
        end
        if hookedMenuFrame and originalMenuInitialize then
            hookedMenuFrame.initialize = originalMenuInitialize
        end
    end
    return true
end

local function HookSetCellName(vf)
    if type(vf.SetCellName) ~= "function" then return end
    local originalSetCellName = vf.SetCellName
    vf.SetCellName = function(rowFrame, frame, data, cols, row, realrow, column, fShow, table, ...)
        pcall(originalSetCellName, rowFrame, frame, data, cols, row, realrow, column, fShow, table, ...)
        if not RC.IsActive() then return end
        if frame and frame.text and data and data[realrow] and data[realrow].name then
            local display = RC.DisplayName(data[realrow].name)
            if type(frame.text.GetText) == "function" then
                local ok, prior = pcall(frame.text.GetText, frame.text)
                if ok and prior then
                    local prefix = prior:match("^(|T.-|t)")
                    if prefix then display = prefix .. display end
                end
            end
            pcall(frame.text.SetText, frame.text, display)
        end
    end
    if vf.scrollCols then
        for _, col in ipairs(vf.scrollCols) do
            if col.colName == "name" then
                col.DoCellUpdate = vf.SetCellName
            end
        end
    end
end

function RC.HookVotingFrame()
    if not RC.IsActive() then return end
    local addon = RC.GetAddon()
    if not addon then return end
    if not RC.SyncAwardWrap() then return end
    if votingFrameHooked then return end
    local ok, vf = pcall(function() return addon:GetActiveModule("votingframe") end)
    if not ok or not vf or type(vf.RightClickMenu) ~= "function" then return end
    local menuFrame = _G.RCLootCouncil_VotingFrame_RightclickMenu
    if not menuFrame then return end
    originalRightClickMenu = vf.RightClickMenu
    originalMenuInitialize = menuFrame.initialize
    hookedVotingFrame = vf
    hookedMenuFrame = menuFrame
    -- Do not MSA_DropDownMenu_Initialize here. That path SetAttribute("initmenu") on the
    -- secure delegate without a hardware click and, with no session, RightClickMenu indexes
    -- lootTable[session] as nil. The taint sits on the UI until reload — TradeFrame opens
    -- black and the loot session dies. RC initializes on the actual right-click.
    HookSetCellName(vf)
    RC.HookVotingHistory(vf)
    votingFrameHooked = true
    RC.SyncAwardWrap()
end

-- nil when RC does not expose the arrow flag. true/false is db.modules.RCVotingFrame.moreInfo,
-- the same switch the voting frame's arrow button writes.
local function VotingMoreInfoOpen(addon)
    if not (addon and addon.Getdb) then return nil end
    local ok, db = pcall(addon.Getdb, addon)
    if not ok or type(db) ~= "table" then return nil end
    local mod = db.modules and db.modules.RCVotingFrame
    if type(mod) ~= "table" or mod.moreInfo == nil then return nil end
    return mod.moreInfo and true or false
end

-- RC's voting tooltip reads RC's own history, which is the one with the gaps.
-- We do not edit RC. After its tooltip runs, if KART has rows we redraw that
-- same tooltip from KART. The arrow button collapses that tooltip; we follow it.
-- A failure here leaves RC's tooltip as it was.
local function AwardTipName(vf, row, data)
    local name
    if data and row and data[row] then name = data[row].name end
    if not name and vf.frame.st and vf.frame.st.GetSelection and vf.frame.st.GetRow then
        local sel = vf.frame.st:GetSelection()
        local srow = sel and vf.frame.st:GetRow(sel)
        name = srow and srow.name
    end
    return name
end

local function AwardTipSources(vf, name)
    local link = vf.frame.itemText and vf.frame.itemText.GetText and vf.frame.itemText:GetText()
    local recent = KART.LH.RecentFor and KART.LH.RecentFor(name, 5) or {}
    local winners = (link and KART.LH.WinnersOf and KART.LH.WinnersOf(link)) or {}
    return link, recent, winners
end

local function AwardTipHeader(name)
    local addon = RC.GetAddon()
    local header = name
    if addon and addon.GetClassIconAndColoredName then
        local coloredOk, colored = pcall(addon.GetClassIconAndColoredName, addon, name, 16)
        if coloredOk and type(colored) == "string" then header = colored end
    end
    return header
end

local function AddRecentAwardLines(tip, recent, L)
    tip:AddLine(L and L.LH_VOTE_LATEST or "Latest items won")
    for _, e in ipairs(recent) do
        local c = e.color or {}
        tip:AddDoubleLine(e.item or "", (e.dateStr or "") .. "  " .. (e.reason or ""),
            1, 1, 1, c[1] or c.r or 1, c[2] or c.g or 1, c[3] or c.b or 1)
    end
end

local function AddWinnerAwardLines(tip, winners, link, L)
    tip:AddLine(" ")
    tip:AddLine((L and L.LH_VOTE_WINNERS or "Already awarded") .. "  " .. (link or ""))
    for wname, entries in pairs(winners) do
        for _, entry in ipairs(entries) do
            local c = entry.color or {}
            tip:AddDoubleLine(wname, entry.response or "", 1, 1, 1, c[1] or 1, c[2] or 1, c[3] or 1)
        end
    end
end

function RC.ShowKartAwards(vf, row, data)
    if not RC.IsActive() then return end
    if not (KART.LH and vf and vf.frame and vf.frame.moreInfo) then return end
    local tip = vf.frame.moreInfo
    if VotingMoreInfoOpen(RC.GetAddon()) == false then
        if tip.Hide then tip:Hide() end
        return
    end
    local name = AwardTipName(vf, row, data)
    if not name then return end
    local link, recent, winners = AwardTipSources(vf, name)
    if #recent == 0 and not next(winners) then return end
    if tip.ClearLines then tip:ClearLines() end
    if tip.SetOwner and vf.frame.content then tip:SetOwner(vf.frame.content, "ANCHOR_RIGHT") end
    tip:AddLine(AwardTipHeader(name))
    local L = KART.L
    if #recent > 0 then AddRecentAwardLines(tip, recent, L) end
    if next(winners) then AddWinnerAwardLines(tip, winners, link, L) end
    if tip.Show then tip:Show() end
end

function RC.HookVotingHistory(vf)
    if not vf or vf._kartHistoryHooked then return end
    if type(vf.GetItemAwardHistory) == "function" then
        local original = vf.GetItemAwardHistory
        vf.GetItemAwardHistory = function(self, item)
            if not RC.IsActive() then return original(self, item) end
            local ok, kart = pcall(function()
                return KART.LH and KART.LH.WinnersOf and KART.LH.WinnersOf(item)
            end)
            if ok and type(kart) == "table" and next(kart) then return kart end
            return original(self, item)
        end
    end
    if type(vf.UpdateMoreInfo) == "function" then
        local original = vf.UpdateMoreInfo
        vf.UpdateMoreInfo = function(self, row, data)
            pcall(original, self, row, data)
            if not RC.IsActive() then return end
            pcall(RC.ShowKartAwards, self, row, data)
        end
    end
    vf._kartHistoryHooked = true
end

function RC.GetAddon()
    return _G.RCLootCouncil
end

function RC.IsRCLoaded()
    local loaded = _G.C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("RCLootCouncil")
    return not not (loaded and RC.GetAddon())
end

function RC.SplitCouncilField(text)
    local out = {}
    for token in string.gmatch(text or "", "[^;,%s]+") do
        out[#out + 1] = KAUtil.TrimString(token)
    end
    return out
end

function RC.ResolvedCouncilGUIDs()
    local guids, seen = {}, {}
    for _, token in ipairs(RC.SplitCouncilField(KART_Settings.rcCouncilMembers or "")) do
        local key = (Identity.ResolvePlayer(token))
        if Identity.IsResolvedKey(key) and Identity.FindUnitForKey(key) and not seen[key] then
            seen[key] = true
            guids[#guids + 1] = key
        end
    end
    return guids
end

local function CallMLMethod(ml, name)
    local fn = ml[name]
    if type(fn) ~= "function" then
        if not mlMissingWarned[name] then
            mlMissingWarned[name] = true
            print("|cffff0000KART:|r RCLootCouncilML." .. name .. " is missing")
        end
        return
    end
    pcall(fn, ml)
end

-- RC's masterLooter is a Player table (name/guid/class), not a string. AceComm
-- WHISPER requires a character name.
local function WhisperName(ml)
    if type(ml) == "string" and ml ~= "" then return ml end
    if type(ml) == "table" then
        if type(ml.name) == "string" and ml.name ~= "" then return ml.name end
        if type(ml.GetName) == "function" then
            local ok, name = pcall(ml.GetName, ml)
            if ok and type(name) == "string" and name ~= "" then return name end
        end
    end
    return nil
end

local function GetMLName()
    local addon = RC.GetAddon()
    if not addon then return nil end
    local fromField = WhisperName(addon.masterLooter)
    if fromField then return fromField end
    if type(addon.GetML) == "function" then
        local ok, ml = pcall(addon.GetML, addon)
        if ok then
            local fromGet = WhisperName(ml)
            if fromGet then return fromGet end
        end
    end
    if addon.isMasterLooter then
        return WhisperName(UnitName("player")) or UnitName("player")
    end
    return nil
end

local function IsCouncilGUID(guid)
    if not Identity.IsResolvedKey(guid) then return false end
    local addon = RC.GetAddon()
    local council = addon and addon.db and addon.db.profile and addon.db.profile.council
    if council then
        for _, g in ipairs(council) do
            if g == guid then return true end
        end
    end
    for _, g in ipairs(RC.ResolvedCouncilGUIDs()) do
        if g == guid then return true end
    end
    return false
end

function RC.RequestAward(session, winnerName, response, ...)
    if not RC.IsActive() or not RC.IsRCLoaded() then return end
    local addon = RC.GetAddon()
    if addon.isMasterLooter then
        local ml = _G.RCLootCouncilML
        if not ml then return end
        if type(ml.Award) ~= "function" then
            if not mlMissingWarned.Award then
                mlMissingWarned.Award = true
                print("|cffff0000KART:|r RCLootCouncilML Award is missing")
            end
            return
        end
        pcall(ml.Award, ml, session, winnerName, response, ...)
        return
    end
    if KASC.CommsRestricted() then
        print((KART.L and KART.L.RC_AWARD_RESTRICTED)
            or "Award relay blocked while addon comms are restricted.")
        return
    end
    local mlName = GetMLName()
    if not mlName then return end
    KASC:Send("RC_AWARD:" .. session .. ":" .. winnerName .. ":" .. tostring(response),
        "WHISPER", mlName, { prio = "ALERT" })
end

local function CandidateField(addon, session, winner, field)
    if not addon or type(addon.GetActiveModule) ~= "function" then return nil end
    local ok, vf = pcall(addon.GetActiveModule, addon, "votingframe")
    if not ok or type(vf) ~= "table" or type(vf.GetCandidateData) ~= "function" then return nil end
    local got, value = pcall(vf.GetCandidateData, vf, session, winner, field)
    if got then return value end
end

-- RC logs history only inside AwardPopupOnClickYesCallback. Award() itself opens
-- the trade and returns. A relay that calls Award(session, winner, response) with
-- no callback hands the item out and leaves RC's history empty.
local function HistoryDataForRelay(addon, ml, session, winner)
    local loot = ml.lootTable and ml.lootTable[session]
    if type(loot) ~= "table" or not loot.link then return nil end
    return {
        session = session,
        winner = winner,
        responseID = CandidateField(addon, session, winner, "real_response")
            or CandidateField(addon, session, winner, "response"),
        votes = CandidateField(addon, session, winner, "votes"),
        gear1 = CandidateField(addon, session, winner, "gear1"),
        gear2 = CandidateField(addon, session, winner, "gear2"),
        note = CandidateField(addon, session, winner, "note"),
        link = loot.link,
        equipLoc = loot.equipLoc,
        typeCode = loot.typeCode,
        boss = loot.boss,
    }
end

function RC.HandleAwardRequest(payload, ctx)
    if not RC.IsActive() then return end
    if ctx.channel ~= "WHISPER" then return end
    local addon = RC.GetAddon()
    if not addon or not addon.isMasterLooter then return end
    local session, winner, response = payload:match("^(%d+):(.*):(.+)$")
    if not session then return end
    session = tonumber(session)
    local guid = Identity.ResolvePlayer(ctx.sender)
    if not IsCouncilGUID(guid) then return end
    local ml = _G.RCLootCouncilML
    if not ml then return end
    if type(ml.Award) ~= "function" then
        if not mlMissingWarned.Award then
            mlMissingWarned.Award = true
            print("|cffff0000KART:|r RCLootCouncilML Award is missing")
        end
        return
    end
    local data = HistoryDataForRelay(addon, ml, session, winner)
    local log = ml.AwardPopupOnClickYesCallback
    if data and type(log) == "function" then
        -- reason stays nil so Award uses the candidate response, same as RC's Yes button.
        pcall(ml.Award, ml, session, winner, response, nil, log, data)
    else
        pcall(ml.Award, ml, session, winner, response)
    end
end

function RC.PushCouncilToRC()
    if not RC.IsActive() then return end
    if not UnitIsGroupLeader("player") or not RC.IsRCLoaded() then return end
    local addon = RC.GetAddon()
    addon.db.profile.council = RC.ResolvedCouncilGUIDs()
    local ml = _G.RCLootCouncilML
    if not ml then return end
    CallMLMethod(ml, "UpdateGroupCouncil")
    CallMLMethod(ml, "SendCouncil")
end

function RC.ForcePushCouncil()
    local L = KART.L or {}
    if not RC.IsActive() then return false end
    if not RC.IsRCLoaded() then
        print(L.RC_SYNC_NOT_LOADED
            or "|cffff0000KART:|r RCLootCouncil is not loaded — cannot sync the council.")
        return false
    end
    if not UnitIsGroupLeader("player") then
        print(L.RC_SYNC_NOT_LEAD
            or "|cffff0000KART:|r Only the raid leader can sync the council to RCLootCouncil.")
        return false
    end
    local tokens = RC.SplitCouncilField(KART_Settings.rcCouncilMembers or "")
    local guids = RC.ResolvedCouncilGUIDs()
    RC.PushCouncilToRC()
    print(string.format(L.RC_SYNC_COUNCIL_DONE or "|cff00ff00KART:|r Council synced: %d of %d names.",
        #guids, #tokens))
    return true
end

function RC.OnRosterUpdate()
    if not RC.IsActive() then return end
    RC.PushCouncilToRC()
    if RC.IsRCLoaded() then
        RC.SyncAwardWrap()
        if not votingFrameHooked then
            RC.HookVotingFrame()
        end
        RC.RedirectRcHistory()
    end
end

function RC.UpdateStatusLabel()
    local lbl = RC.StatusLabel
    if not lbl then return end
    local L = KART.L or {}
    if RC.IsRCLoaded() then
        lbl:SetText(L.RC_STATUS_DETECTED or "RCLootCouncil detected")
        lbl:SetTextColor(0.2, 0.8, 0.2)
    else
        lbl:SetText(L.RC_STATUS_MISSING or "Install RCLootCouncil.")
        lbl:SetTextColor(0.8, 0.5, 0.2)
    end
end

function RC.BuildSettingsCard()
    if RC.settingsBuilt or not KART.SettingsPanel or not KART.UI then return end
    RC.settingsBuilt = true
    local L = KART.L or {}
    local CONTENT_WIDTH = 460

    local card = KART.UI:CreateCard(KART.SettingsPanel)
    local above = KART.AddonVersionCard
    if not above and KART.BtnProfile then
        above = KART.BtnProfile:GetParent()
    end
    if above then
        card:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -20)
    else
        card:SetPoint("TOPLEFT", KART.SettingsPanel, "TOPLEFT", 20, -400)
    end
    card:SetSize(500, 210)
    RC.SettingsCard = card

    RC.StatusLabel = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    RC.StatusLabel:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -20)
    RC.StatusLabel:SetWidth(CONTENT_WIDTH)
    RC.StatusLabel:SetJustifyH("LEFT")
    KART.UI:RegisterLabel(RC.StatusLabel)

    RC.CbShowNickNames = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_RCShowNickNames", label = L.RC_SET_SHOW_NICKNAMES or "Show NSRT nicknames in RC voting frame",
        store = KART.SettingsStore, key = "rcShowNickNames", y = -45,
        tooltip = L.RC_DESC_SHOW_NICKNAMES,
    })

    RC.CbShowOwedReminder = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_RCShowOwedReminder",
        label = L.RC_SET_OWED_REMINDER or "Show a trade reminder when I win an item",
        store = KART.SettingsStore, key = "rcShowOwedReminder", y = -70,
        tooltip = L.RC_DESC_OWED_REMINDER,
        onChanged = function()
            if RC.RefreshOwedDisplay then RC.RefreshOwedDisplay() end
        end,
    })

    local lblCouncil = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lblCouncil:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -110)
    lblCouncil:SetWidth(CONTENT_WIDTH)
    lblCouncil:SetJustifyH("LEFT")
    lblCouncil:SetText(L.RC_SET_COUNCIL or "Council members (semicolon-separated):")
    KART.UI:RegisterLabel(lblCouncil)

    RC.CouncilMembersEditBox = KART.UI:CreateStyledEditBox(card, "KART_RCCouncilMembers")
    local eb = RC.CouncilMembersEditBox
    eb:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -130)
    eb:SetSize(CONTENT_WIDTH - 150, 28)
    eb:SetMaxLetters(255)
    eb:SetScript("OnTextChanged", function(self)
        KART_Settings.rcCouncilMembers = self:GetText()
        RC.PushCouncilToRC()
    end)

    RC.BtnSyncCouncil = KART.UI:CreateModernButton(card,
        L.RC_BTN_SYNC_COUNCIL or "Sync to RC", L.RC_DESC_SYNC_COUNCIL)
    RC.BtnSyncCouncil:SetPoint("LEFT", eb, "RIGHT", 8, 0)
    RC.BtnSyncCouncil:SetSize(142, 28)
    RC.BtnSyncCouncil:SetScript("OnClick", function()
        RC.ForcePushCouncil()
    end)

    RC.UpdateStatusLabel()
    if KART.BT and KART.BT.PlaceSettingsCard then
        KART.BT.PlaceSettingsCard()
    end
end

function RC.SyncWidgets()
    local settingsMap = {}
    if RC.CouncilMembersEditBox then settingsMap[RC.CouncilMembersEditBox] = "rcCouncilMembers" end
    if RC.CbShowNickNames then settingsMap[RC.CbShowNickNames] = "rcShowNickNames" end
    if RC.CbShowOwedReminder then settingsMap[RC.CbShowOwedReminder] = "rcShowOwedReminder" end
    KART.ApplySettingsMap(settingsMap)
end

function RC.Enable()
    if not KART_Settings.rcCouncilMigrated then
        local rc = KART_Settings.rcCouncilMembers
        local lc = KART_Settings.lcCouncilMembers
        if (rc == nil or rc == "") and type(lc) == "string" and lc ~= "" then
            KART_Settings.rcCouncilMembers = lc
        end
        KART_Settings.rcCouncilMigrated = true
    end
    KART_Settings.rcCouncilMembers = KART_Settings.rcCouncilMembers or ""
    if not awardRegistered then
        awardRegistered = true
        KASC:RegisterMessage("RC_AWARD", { payload = true, group = true, enabled = function()
            return RC.IsRCLoaded() and RC.IsActive()
        end },
            function(payload, ctx)
                RC.HandleAwardRequest(payload, ctx)
            end)
    end
    RC.BuildSettingsCard()
    RC.UpdateStatusLabel()
    if type(RC.EnableOwed) == "function" then RC.EnableOwed() end
    -- The slash wrapper checks IsActive itself. Install it even when the
    -- council path is already on, so a later switch back to RC does not
    -- depend on a second install (rcHistoryRedirected stays set).
    RC.RedirectRcHistory()
    if not RC.IsActive() then return end
    if not RC.IsRCLoaded() then
        if not RC.warnedMissing then
            RC.warnedMissing = true
            print((KART.L and KART.L.RC_NEED_ADDON)
                or "|cffff0000KART:|r RCLootCouncil is not loaded — install it to use the RC companion.")
        end
        return
    end
    RC.HookVotingFrame()
end

-- /rc history opens KART. /rclc history stays on RC's own handler (ACECONSOLE_RCLC).
local rcHistoryRedirected = false

local function IsRcHistoryCommand(input)
    local cmd = ((input or ""):match("^%s*(%S*)") or ""):lower()
    if cmd == "history" or cmd == "h" or cmd == "his" or cmd == "hist" then return true end
    local localized = _G.HISTORY
    return type(localized) == "string" and cmd == localized:lower()
end

function RC.RedirectRcHistory()
    if rcHistoryRedirected then return end
    local handler = SlashCmdList and SlashCmdList.ACECONSOLE_RC
    if type(handler) ~= "function" then return end
    SlashCmdList.ACECONSOLE_RC = function(input, editBox)
        if RC.IsActive() and IsRcHistoryCommand(input) and KART.LH and KART.LH.Toggle then
            KART.LH.Toggle()
            return
        end
        return handler(input, editBox)
    end
    rcHistoryRedirected = true
end

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
-- RCOwed.lua loads after this file and only on retail, so the owed reminder is looked up
-- when the hook runs.
if KART.RegisterModule then
    KART.RegisterModule("rc", {
        SyncWidgets = RC.SyncWidgets,
        OnRosterUpdate = RC.OnRosterUpdate,
        OnEnteringWorld = RC.HookVotingFrame,
        OnRegenEnabled = function()
            if RC.OnOwedOutOfCombat then RC.OnOwedOutOfCombat() end
        end,
    })
end
