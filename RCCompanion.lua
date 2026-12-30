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
    -- Level 0 keeps RC's own location. Level 1 would prefix this file.
    if not callOk then error(err, 0) end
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
        -- RC paints the cell. Its error is not ours to catch.
        originalSetCellName(rowFrame, frame, data, cols, row, realrow, column, fShow, table, ...)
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
            KAUtil.CallReported(frame.text.SetText, frame.text, display)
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
            local ok, kart = KAUtil.CallReported(function()
                return KART.LH and KART.LH.WinnersOf and KART.LH.WinnersOf(item)
            end)
            if ok and type(kart) == "table" and next(kart) then return kart end
            return original(self, item)
        end
    end
    if type(vf.UpdateMoreInfo) == "function" then
        local original = vf.UpdateMoreInfo
        vf.UpdateMoreInfo = function(self, row, data)
            -- RC draws its own lines first. Only the KART tip is reported.
            original(self, row, data)
            if not RC.IsActive() then return end
            KAUtil.CallReported(RC.ShowKartAwards, self, row, data)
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

-- The second value is the names nobody in the group answers to, as typed.
function RC.ResolvedCouncilGUIDs()
    local guids, seen, missing = {}, {}, {}
    for _, token in ipairs(RC.SplitCouncilField(KART_Settings.rcCouncilMembers or "")) do
        local key = (Identity.ResolvePlayer(token))
        if not (Identity.IsResolvedKey(key) and Identity.FindUnitForKey(key)) then
            missing[#missing + 1] = token
        elseif not seen[key] then
            seen[key] = true
            guids[#guids + 1] = key
        end
    end
    return guids, missing
end

-- The KART path's answer to "did my council names work". A send by hand always says it. The
-- automatic send says it when the answer changed, or a forming raid would repeat it per joiner.
local lastCouncilNote
function RC.NoteCouncilNames(always)
    -- A party gets no automatic sheet, and a forming raid starts as one.
    if not IsInRaid() then
        lastCouncilNote = nil
        return
    end
    local saved = KART_Settings and KART_Settings.lcSheet
    if type(saved) ~= "table" or saved.own ~= true or saved.council ~= true then return end
    local L = KART.L or {}
    local guids, missing = RC.ResolvedCouncilGUIDs()
    local total = #guids + #missing
    if total == 0 or not L.LC_COUNCIL_FOUND or not L.LC_COUNCIL_MISSING then return end
    local note = string.format(L.LC_COUNCIL_FOUND, #guids, total)
    if #missing > 0 then
        note = string.format(L.LC_COUNCIL_MISSING, #guids, total, PlainUiText(table.concat(missing, ", ")))
    end
    if note == lastCouncilNote and not always then return end
    lastCouncilNote = note
    print("|cff00ff00KART:|r " .. note)
end

-- RC enables the ML module two seconds after the roster update, and never in
-- LFG (rclc core.lua:1669, core.lua:1989). SendCouncil reads self.timers, which
-- exists only after OnEnable (ml_core.lua:72, ml_core.lua:237). Until then the
-- call is skipped; the next roster or sync run tries again. A missing
-- IsEnabled is a test double that is already past enable.
local function MLEnabled(ml)
    if type(ml) ~= "table" then return false end
    local ask = ml.IsEnabled
    if type(ask) ~= "function" then return true end
    local ok, on = pcall(ask, ml)
    return ok and on == true
end

local function CallMLMethod(ml, name)
    if not MLEnabled(ml) then return end
    local fn = ml[name]
    if type(fn) ~= "function" then
        if not mlMissingWarned[name] then
            mlMissingWarned[name] = true
            print("|cffff0000KART:|r RCLootCouncilML." .. name .. " is missing")
        end
        return
    end
    -- KART started this call. An RC error is reported and the roster pass goes on.
    KAUtil.CallReported(fn, ml)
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

-- reason is RC's entry for "Award for ..." (Disenchant, Banking), nil for a normal award.
function RC.RequestAward(session, winnerName, response, reason, ...)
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
        -- RC reports its own Award errors. Do not wrap this call.
        ml.Award(ml, session, winnerName, response, reason, ...)
        return
    end
    -- RC's "Award later" names no winner: the master looter stores the item and awards it another
    -- time. That is their bag, so a council click does not decide it.
    if not winnerName then
        print((KART.L and KART.L.RC_AWARD_LATER_ML)
            or "Only the master looter can use Award later.")
        return
    end
    if KASC.CommsRestricted() then
        print((KART.L and KART.L.RC_AWARD_RESTRICTED)
            or "Award relay blocked while addon comms are restricted.")
        return
    end
    local mlName = GetMLName()
    if not mlName then return end
    local text, index = response, 0
    if type(reason) == "table" then
        text = reason.text
        for i, entry in ipairs(addon.db.profile.awardReasons or {}) do
            if entry == reason then index = i end
        end
    end
    KASC:Send("RC_AWARD:" .. session .. ":" .. winnerName .. ":" .. index .. ":" .. tostring(text),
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
local function HistoryDataForRelay(addon, ml, session, winner, reason)
    -- RC empties the list a second after the last award. Award() then takes the old one back.
    local list = ml.lootTable
    if not list or #list == 0 then list = ml.oldLootTable end
    local loot = list and list[session]
    if type(loot) ~= "table" or not loot.link then return nil end
    return {
        session = session,
        winner = winner,
        reason = reason,
        responseID = CandidateField(addon, session, winner, "real_response")
            or CandidateField(addon, session, winner, "response"),
        votes = CandidateField(addon, session, winner, "votes"),
        gear1 = CandidateField(addon, session, winner, "gear1"),
        gear2 = CandidateField(addon, session, winner, "gear2"),
        note = CandidateField(addon, session, winner, "note"),
        link = loot.link,
        equipLoc = loot.equipLoc,
        typeCode = loot.typeCode,
        boss = KAUtil.ReadableString(loot.boss),
    }
end

-- The master looter's own entry: the same text, or the same place when the text differs.
local function AwardReason(addon, index, text)
    if index == 0 then return nil end
    local reasons = addon.db.profile.awardReasons or {}
    for _, entry in ipairs(reasons) do
        if entry.text == text then return entry end
    end
    return reasons[index]
end

function RC.HandleAwardRequest(payload, ctx)
    if not RC.IsActive() then return end
    if ctx.channel ~= "WHISPER" then return end
    local addon = RC.GetAddon()
    if not addon or not addon.isMasterLooter then return end
    -- The answer text can hold a colon, a player name cannot.
    local session, winner, index, response = payload:match("^(%d+):([^:]+):(%d+):(.+)$")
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
    index = tonumber(index)
    local reason = AwardReason(addon, index, response)
    -- An unknown reason must not turn into a normal win.
    if index > 0 and not reason then return end
    local data = HistoryDataForRelay(addon, ml, session, winner, reason)
    local log = ml.AwardPopupOnClickYesCallback
    if data and type(log) == "function" then
        -- RC reports its own Award errors. Do not wrap this call.
        ml.Award(ml, session, winner, response, reason, log, data)
    else
        ml.Award(ml, session, winner, response, reason)
    end
end

function RC.PushCouncilToRC()
    -- LootCouncilLoot.lua binds at file load, before ADDON_LOADED creates KART_Settings.
    -- A leader who reloads in a raid reaches here then, and ResolvedCouncilGUIDs would
    -- index the missing settings and error. Wait for the pass after the settings load.
    if not KART_Settings then return end
    if not RC.IsActive() then return end
    if not UnitIsGroupLeader("player") or not RC.IsRCLoaded() then return end
    local guids = RC.ResolvedCouncilGUIDs()
    -- Names in the field, none of them in the group yet: the roster right after a
    -- reload, or a name still being typed. RC keeps its council and the next roster
    -- pass writes. An empty field still clears it.
    if #guids == 0 and #RC.SplitCouncilField(KART_Settings.rcCouncilMembers or "") > 0 then
        return
    end
    local addon = RC.GetAddon()
    addon.db.profile.council = guids
    local ml = _G.RCLootCouncilML
    if not ml then return end
    CallMLMethod(ml, "UpdateGroupCouncil")
    CallMLMethod(ml, "SendCouncil")
end

-- A nickname arrived. RC hears about it only when it changes the council.
function RC.PushCouncilIfChanged()
    if not KART_Settings or not RC.IsActive() then return end
    if not UnitIsGroupLeader("player") or not RC.IsRCLoaded() then return end
    local addon = RC.GetAddon()
    local held = addon.db and addon.db.profile and addon.db.profile.council
    local guids = RC.ResolvedCouncilGUIDs()
    local same = type(held) == "table" and #held == #guids
    for i = 1, same and #guids or 0 do
        if held[i] ~= guids[i] then same = false end
    end
    if not same then RC.PushCouncilToRC() end
end

function RC.ForcePushCouncil()
    local L = KART.L or {}
    if not RC.IsActive() then
        print(L.RC_SYNC_KART_ON
            or "|cffff0000KART:|r KART's loot council is on. The names go out with \"Send the sheet\".")
        return false
    end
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
    if #guids == 0 and #tokens > 0 then
        print(L.RC_SYNC_NONE_IN_GROUP
            or "|cffff0000KART:|r No council name is in the group. RC's council stays as it was.")
        return false
    end
    RC.PushCouncilToRC()
    print(string.format(L.RC_SYNC_COUNCIL_DONE or "|cff00ff00KART:|r Council synced: %d of %d names.",
        #guids, #tokens))
    return true
end

function RC.OnRosterUpdate()
    -- Before ADDON_LOADED (the council bind at file load) there are no settings.
    -- IsActive would read that as "RC path on" and push and hook too early.
    -- The pass this skips comes back from LC.SyncBound at ADDON_LOADED, which runs
    -- its off branch a second time only because FlagOn is nil, not false, until
    -- the settings exist. tests/test_nilload.lua pins that push.
    if not KART_Settings then return end
    -- The sheet send runs before enablement, so a raid that just formed
    -- refills the card from the saved sheet.
    if KART.LC and KART.LC.ConsiderAutoSend then KART.LC.ConsiderAutoSend() end
    if RC.RefreshSheetEnablement then RC.RefreshSheetEnablement() end
    if not RC.IsActive() then return end
    RC.PushCouncilToRC()
    if RC.IsRCLoaded() then
        RC.SyncAwardWrap()
        RC.HookVotingFrame()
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

-- The path checkbox must not write kartCouncilActive. The helper stores the
-- click on this table; PublishAsDistributor is the setter.
local sheetDraft = { path = false }
-- The four council rules, in card order. Each one is a bit of the sheet's
-- rules number (LC.RulesNumber). Off is the council as it ran before them.
local RULE_ROWS = {
    { key = "announce", name = "KART_LCRuleAnnounce", label = "LC_SET_ANNOUNCE", tip = "LC_DESC_ANNOUNCE" },
    { key = "allView", name = "KART_LCRuleAllView", label = "LC_SET_ALLVIEW", tip = "LC_DESC_ALLVIEW" },
    { key = "allVote", name = "KART_LCRuleAllVote", label = "LC_SET_ALLVOTE", tip = "LC_DESC_ALLVOTE" },
    { key = "multiVote", name = "KART_LCRuleMultiVote", label = "LC_SET_MULTIVOTE", tip = "LC_DESC_MULTIVOTE" },
}
-- Personal, council and rules, answers.
local TAB_KEYS = { "LC_TAB_PERSONAL", "LC_TAB_COUNCIL", "LC_TAB_ANSWERS" }
local TAB_PERSONAL, TAB_COUNCIL = 1, 2
local lootTabs -- KART.UI:CreateTabs, once the page is built
local MAX_ANSWERS = 6
local CARD_WIDTH = 500
local SHEET_WIDTH = 460
local CARD_GAP = 8
-- SetText fires OnTextChanged. The sheet echo repaints the boxes after a
-- save, and that repaint is not a change the player made.
local paintingBoxes = false

-- Button:Enable is Button.lua:53 and Button:Disable is Button.lua:50.
-- EditBox:Enable is EditBox.lua:49 and EditBox:Disable is EditBox.lua:46.
-- Frame:SetAlpha is Frame.lua:386. Enable and Disable block the click.
-- The pill stays at full strength without the alpha.
local function SetUsable(widget, on)
    if not widget then return end
    if on then widget:Enable() else widget:Disable() end
    if widget.SetAlpha then widget:SetAlpha(on and 1 or 0.45) end
end

local function ShownDefault(texts)
    local LC = KART.LC
    if not LC or #texts ~= LC.DefaultButtonCount() then return false end
    local L = KART.L or {}
    for i = 1, #texts do
        local english = LC.DefaultButtonText(i)
        local key = LC.DefaultButtonKey(i)
        local localized = key and L[key]
        if texts[i] ~= english and texts[i] ~= localized then return false end
    end
    return true
end

-- string.byte is Core/Lua/string.lua:26. A byte under 32 cannot travel on the
-- sheet. CleanButtons refuses the same range.
local function HasControl(text)
    for i = 1, #text do
        if text:byte(i) < 32 then return true end
    end
    return false
end

-- nil buttons means the built-in list. The third value names the fault:
-- "gap", "empty", or "char". false in the second means the boxes do not parse.
function RC.ReadButtonDraft()
    local boxes = RC.ButtonBoxes
    local LC = KART.LC
    if not boxes or not LC then return nil, false end
    local texts = {}
    local gap = false
    for i = 1, #boxes do
        local text = KAUtil.TrimString(boxes[i]:GetText() or "")
        if text == "" then
            gap = true
        elseif gap then
            return nil, false, "gap"
        elseif HasControl(text) then
            return nil, false, "char"
        else
            texts[#texts + 1] = text
        end
    end
    if #texts < 1 then return nil, false, "empty" end
    if ShownDefault(texts) then return nil, true end
    return texts, true
end

-- The ticked boxes, not sheetDraft: a repaint sets the boxes without a click.
function RC.ReadRulesDraft()
    local LC = KART.LC
    local boxes = RC.RuleBoxes
    if not LC or not LC.RulesNumber or not boxes then return nil end
    local set = {}
    for i = 1, #RULE_ROWS do
        local key = RULE_ROWS[i].key
        set[key] = boxes[key] and boxes[key]:GetChecked() and true or false
    end
    -- A switch beside an empty box has no answer to ask a note for.
    for i = 1, MAX_ANSWERS do
        local filled = KAUtil.TrimString(RC.ButtonBoxes[i]:GetText() or "") ~= ""
        set["note" .. i] = filled and RC.NoteBoxes[i]:GetChecked() and true or false
    end
    return LC.RulesNumber(set)
end

-- The card never names a distributor. Solo stores the draft and sends nothing.
-- IsInGroup is Wiki.lua:7267.
function RC.PublishSheetDraft(councilOn)
    local LC = KART.LC
    if not LC then return false, "right" end
    local buttons, ok, fault = RC.ReadButtonDraft()
    if not ok then return false, fault end
    local spec = {
        council = councilOn and true or false,
        distributor = nil,
        buttons = buttons,
        rules = RC.ReadRulesDraft(),
        own = true,
    }
    if not IsInGroup() then
        if LC.SaveLocalSheet and LC.SaveLocalSheet(spec) then return true end
        return false, "right"
    end
    if not LC.MayEditSheet or not LC.MayEditSheet() or not LC.PublishAsDistributor then
        return false, "right"
    end
    if not LC.PublishAsDistributor(spec) then return false, "right" end
    return true
end

local function FitSheetButton(btn)
    if KART.UI and KART.UI.FitButtonToLabel and btn then
        KART.UI:FitButtonToLabel(btn)
    end
end

local function PaintTabLabels(L, paint)
    for i = 1, #RULE_ROWS do
        local row = RULE_ROWS[i]
        paint(RC.RuleBoxes[row.key], L[row.label], L[row.tip])
    end
    for i = 1, MAX_ANSWERS do paint(RC.NoteBoxes[i], L.LC_SET_NOTE, L.LC_DESC_NOTE) end
    RC.RulesLabel:SetText(L.LC_SET_RULES or "")
    RC.NoteLabel:SetText(L.LC_SET_NOTE or "")
    RC.ButtonLabel:SetText(L.LC_SET_BUTTONS or "")
    RC.PersonalLabel:SetText(L.LC_SET_PERSONAL or "")
end

function RC.RefreshSheetLabels()
    if not RC.CbPath then return end
    local L = KART.L or {}
    local function paint(widget, text, tip)
        if not widget then return end
        if widget.text then widget.text:SetText(text or "") end
        if tip then widget.tooltipText = tip end
    end
    local pathLabel = L.LC_SET_PATH
    -- IsInGroup is Wiki.lua:7267. Alone the switch names the next raid.
    if not IsInGroup() then pathLabel = L.LC_SET_PATH_NEXT or pathLabel end
    paint(RC.CbPath, pathLabel, L.LC_DESC_PATH)
    local passTip = L.LC_DESC_AUTOPASS
    -- UnitIsGroupLeader is UnitDocumentation.lua:714.
    if UnitIsGroupLeader("player") and type(L.LC_AUTOPASS_LEAD) == "string" then
        passTip = (passTip or "") .. " " .. L.LC_AUTOPASS_LEAD
    end
    paint(RC.CbAutoPass, L.LC_SET_AUTOPASS, passTip)
    paint(RC.CbAutoSend, L.LC_SET_AUTOSEND, L.LC_DESC_AUTOSEND)
    PaintTabLabels(L, paint)
    local sendLabel, sendTip = L.LC_BTN_RESEND, L.LC_DESC_RESEND
    -- IsInGroup is Wiki.lua:7267. Alone the button stores. In a group it sends.
    if not IsInGroup() then
        sendLabel = L.LC_BTN_SAVE or sendLabel
        sendTip = L.LC_DESC_SAVE or sendTip
    end
    paint(RC.BtnResend, sendLabel, sendTip)
    if RC.SheetNotice and RC.SheetNotice.noticeKey then
        local text = L[RC.SheetNotice.noticeKey]
        if type(text) == "string" then RC.SheetNotice:SetText(text) end
    end
    paint(RC.BtnHistory, L.LC_BTN_LOOT_HISTORY, L.LC_DESC_HISTORY)
    paint(RC.CbShowNickNames, L.RC_SET_SHOW_NICKNAMES, L.RC_DESC_SHOW_NICKNAMES)
    paint(RC.CbShowOwedReminder, L.RC_SET_OWED_REMINDER, L.RC_DESC_OWED_REMINDER)
    paint(RC.BtnSyncCouncil, L.RC_BTN_SYNC_COUNCIL, L.RC_DESC_SYNC_COUNCIL)
    RC.CouncilLabel:SetText(L.RC_SET_COUNCIL or "")
    FitSheetButton(RC.BtnResend)
    FitSheetButton(RC.BtnHistory)
end

function RC.FillButtonBoxes()
    local LC = KART.LC
    if not LC or not RC.ButtonBoxes then return end
    local L = KART.L or {}
    paintingBoxes = true
    if LC.UsingDefaultButtons() then
        for i = 1, LC.DefaultButtonCount() do
            local key = LC.DefaultButtonKey(i)
            RC.ButtonBoxes[i]:SetText((key and L[key]) or LC.DefaultButtonText(i) or "")
        end
        for i = LC.DefaultButtonCount() + 1, #RC.ButtonBoxes do
            RC.ButtonBoxes[i]:SetText("")
        end
    else
        local list = LC.SheetButtons()
        for i = 1, #RC.ButtonBoxes do
            RC.ButtonBoxes[i]:SetText((list and list[i]) or "")
        end
    end
    paintingBoxes = false
end

-- A missing sheet counts as off. Solo compares that draft with the live flag.
local function SavedCouncil()
    local saved = KART_Settings and KART_Settings.lcSheet
    return type(saved) == "table" and saved.council == true
end

local function LiveCouncil()
    return KART_Settings and KART_Settings.kartCouncilActive == true
end

local function ActivePathWord(L)
    if LiveCouncil() then return L.LC_CHIP_KART or "KART" end
    if RC.IsRCLoaded and RC.IsRCLoaded() then return L.LC_CHIP_RC or "RC" end
    return L.LC_CHIP_OFF or "OFF"
end

-- The prepared word is the draft. Off means RC, which is the other path.
local function PreparedPathWord(L)
    if SavedCouncil() then return L.LC_CHIP_KART or "KART" end
    return L.LC_CHIP_RC or "RC"
end

-- The loot chip keeps the live word. The tip names a saved draft that differs,
-- and only while this character is not in a group.
function RC.PreparedChipTip()
    if IsInGroup() then return nil end
    if SavedCouncil() == LiveCouncil() then return nil end
    local L = KART.L or {}
    local pattern = L.LC_CHIP_PREPARED
    if type(pattern) ~= "string" then return nil end
    return string.format(pattern, PreparedPathWord(L))
end

local function PathChecked()
    if not IsInGroup() then return SavedCouncil() end
    return LiveCouncil()
end

-- Solo, or the raid lead. IsInGroup is Wiki.lua:7267.
local function MayEditCard()
    local LC = KART.LC
    return not IsInGroup() or (LC and LC.MayEditSheet and LC.MayEditSheet()) or false
end

-- Personal checkboxes stay on either way.
function RC.RefreshSheetEnablement()
    if not RC.CbPath then return end
    local may = MayEditCard()
    -- A locked card shows the live path. A solo draft must not stay ticked.
    if not may then RC.CbPath:SetChecked(PathChecked()) end
    SetUsable(RC.CbPath, may)
    for i = 1, MAX_ANSWERS do
        SetUsable(RC.ButtonBoxes[i], may)
        SetUsable(RC.NoteBoxes[i], may)
    end
    for i = 1, #RULE_ROWS do SetUsable(RC.RuleBoxes[RULE_ROWS[i].key], may) end
    for i = TAB_COUNCIL, #TAB_KEYS do RC.LootTabs[i].lock:SetShown(not may) end
    SetUsable(RC.BtnResend, may)
    SetUsable(RC.CouncilMembersEditBox, may)
    SetUsable(RC.CbAutoPass, true)
    SetUsable(RC.CbAutoSend, true)
    if RC.RefreshSheetReason then RC.RefreshSheetReason() end
end

-- Under the personal switches: the path this client runs, and who sets the rest.
local function PaintActiveLine()
    local L = KART.L or {}
    local text = string.format(L.LC_ACTIVE_PATH or "%s", ActivePathWord(L))
    if not MayEditCard() then
        local LC = KART.LC
        local name = LC and LC.LeaderName and LC.LeaderName() or ""
        text = text .. " " .. string.format(L.LC_ACTIVE_LEAD or "%s", name)
    end
    RC.ActiveLine:SetText(text)
end

function RC.RefreshSheetReason()
    if RC.ActiveLine then PaintActiveLine() end
    local line = RC.PathReason
    if line then
        local L = KART.L or {}
        local text
        if not IsInGroup() then
            local pattern = L.LC_REASON_SOLO_PLAN
            if SavedCouncil() ~= LiveCouncil() and type(pattern) == "string" then
                text = string.format(pattern, ActivePathWord(L), PreparedPathWord(L))
            elseif KART_Settings and KART_Settings.lcAutoSendSheet == false then
                text = L.LC_REASON_SOLO_MANUAL
            else
                text = L.LC_REASON_SOLO_AUTO
            end
        else
            local LC = KART.LC
            if LC and LC.MayEditSheet and LC.MayEditSheet() then
                text = L.LC_REASON_SEND
            else
                local pattern = L.LC_REASON_LEAD
                local name = LC and LC.LeaderName and LC.LeaderName() or ""
                text = type(pattern) == "string" and string.format(pattern, name) or ""
            end
        end
        line:SetText(text or "")
    end
    if RC.RefreshSheetLabels then RC.RefreshSheetLabels() end
    RC.LayoutLootPage()
    if KART.RefreshLootChip then KART.RefreshLootChip() end
end

-- The stored sheet's rules. A locked card shows the raid's; the lead's own
-- card starts from what was last saved or sent.
function RC.FillRuleBoxes()
    local LC = KART.LC
    if not LC or not LC.SheetRules or not RC.RuleBoxes then return end
    local set = LC.SheetRules()
    for i = 1, #RULE_ROWS do
        local key = RULE_ROWS[i].key
        local on = set[key] == true
        sheetDraft[key] = on
        RC.RuleBoxes[key]:SetChecked(on)
    end
    for i = 1, MAX_ANSWERS do
        local on = set["note" .. i] == true
        sheetDraft["note" .. i] = on
        RC.NoteBoxes[i]:SetChecked(on)
    end
end

function RC.RefreshSheetControls()
    if not RC.CbPath then return end
    RC.CbPath:SetChecked(PathChecked())
    RC.RefreshSheetEnablement()
    RC.FillButtonBoxes()
    RC.FillRuleBoxes()
    if RC.CbAutoPass and KART_Settings then
        RC.CbAutoPass:SetChecked(KART_Settings.lcAutoPass ~= false)
    end
    if RC.CbAutoSend and KART_Settings then
        RC.CbAutoSend:SetChecked(KART_Settings.lcAutoSendSheet ~= false)
    end
end

-- FontString:GetStringHeight is FontString.lua:111. A style pass changes the
-- font, so the page measures again instead of keeping the build-time offsets.
local function TextHeight(fs)
    local h = fs:GetStringHeight()
    if type(h) ~= "number" or h < 1 then return 12 end
    return h
end

-- A running offset inside one card. The placers move it on.
local function StartCard(card)
    return { card = card, y = 10 }
end

local function PlaceAt(at, widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", at.card, "TOPLEFT", x, -y)
end

local function PlaceLabel(at, fs)
    fs:SetWidth(SHEET_WIDTH)
    PlaceAt(at, fs, 20, at.y)
    at.y = at.y + TextHeight(fs) + 8
end

local function PlaceCheck(at, cb)
    cb.text:SetWidth(SHEET_WIDTH - 42)
    -- The label is centered on the 16px pill, so a wrapped one also grows upward.
    local over = math.max(0, (TextHeight(cb.text) - 16) / 2)
    PlaceAt(at, cb, 20, at.y + over)
    at.y = at.y + 16 + 2 * over + 8
end

-- Closes the card and puts it on its panel. Returns the offset under it.
local function EndCard(at, y)
    at.card:SetSize(CARD_WIDTH, at.y + 4)
    at.card:ClearAllPoints()
    at.card:SetPoint("TOPLEFT", at.card:GetParent(), "TOPLEFT", 20, -y)
    return y + at.y + 4 + CARD_GAP
end

-- A button on one side, a text that may wrap on the other. The taller one sets the height.
local function LayoutPair(card, btn, fs, btnSide, y)
    local textWidth = SHEET_WIDTH - btn:GetWidth() - 12
    fs:SetWidth(textWidth)
    local h = math.max(btn:GetHeight(), fs:GetText() ~= "" and TextHeight(fs) or 0)
    local at = { card = card, y = h + 12 }
    local textX = btnSide == "LEFT" and 20 + SHEET_WIDTH - textWidth or 20
    local btnX = btnSide == "LEFT" and 20 or 20 + SHEET_WIDTH - btn:GetWidth()
    PlaceAt(at, fs, textX, 8 + (h - TextHeight(fs)) / 2)
    PlaceAt(at, btn, btnX, 8 + (h - btn:GetHeight()) / 2)
    return EndCard(at, y)
end

local function LayoutPersonal(y)
    local at = StartCard(RC.PersonalCard)
    PlaceLabel(at, RC.PersonalLabel)
    PlaceCheck(at, RC.CbAutoPass)
    PlaceCheck(at, RC.CbShowOwedReminder)
    PlaceCheck(at, RC.CbShowNickNames)
    PlaceLabel(at, RC.ActiveLine)
    return EndCard(at, y)
end

-- Why this can be sent, or who can change it. Amber while the page is locked.
local function LayoutReason(y)
    local bar, line = RC.ReasonBar, RC.PathReason
    local r, g, b = KART.UI:AccentColor()
    if not MayEditCard() then r, g, b = unpack(KART.WARNING) end
    bar.fill:SetColorTexture(r, g, b, 0.12)
    bar.edge:SetColorTexture(r, g, b, 1)
    line:SetWidth(CARD_WIDTH - 24)
    local h = TextHeight(line) + 8
    bar:SetSize(CARD_WIDTH, h)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", KART.LootPanel, "TOPLEFT", 20, -y)
    return y + h + CARD_GAP
end

local function LayoutCouncil(y)
    local at = StartCard(RC.CouncilCard)
    PlaceCheck(at, RC.CbPath)
    PlaceCheck(at, RC.CbAutoSend)
    PlaceLabel(at, RC.CouncilLabel)
    PlaceAt(at, RC.CouncilMembersEditBox, 20, at.y - 2)
    at.y = at.y + 26 + 6
    y = EndCard(at, y)
    at = StartCard(RC.RulesCard)
    PlaceLabel(at, RC.RulesLabel)
    for i = 1, #RULE_ROWS do PlaceCheck(at, RC.RuleBoxes[RULE_ROWS[i].key]) end
    return EndCard(at, y)
end

-- Number, text box, switch. The switch stands in the middle of its column.
local NOTE_COLUMN = 104
local function LayoutAnswers(y)
    local at = StartCard(RC.AnswersCard)
    local left = SHEET_WIDTH - NOTE_COLUMN - 12
    RC.ButtonLabel:SetWidth(left)
    RC.NoteLabel:SetWidth(NOTE_COLUMN)
    PlaceAt(at, RC.ButtonLabel, 20, at.y)
    PlaceAt(at, RC.NoteLabel, 20 + left + 12, at.y)
    at.y = at.y + math.max(TextHeight(RC.ButtonLabel), TextHeight(RC.NoteLabel)) + 8
    for i = 1, MAX_ANSWERS do
        local number, box, note = RC.AnswerNumbers[i], RC.ButtonBoxes[i], RC.NoteBoxes[i]
        PlaceAt(at, number, 20, at.y + (26 - TextHeight(number)) / 2)
        PlaceAt(at, box, 42, at.y)
        box:SetSize(left - 22, 26)
        PlaceAt(at, note, 20 + left + 12 + (NOTE_COLUMN - 34) / 2, at.y + 5)
        at.y = at.y + 26 + 6
    end
    return EndCard(at, y)
end

-- Only the open tab is laid out: a hidden text may answer an old height.
function RC.LayoutLootPage()
    if not RC.CbPath then return end
    local tab = RC.lootTab
    local y = LayoutPair(RC.HeadCard, RC.BtnHistory, RC.StatusLabel, "RIGHT", 12)
    lootTabs.PlaceAt(y)
    y = y + 26 + CARD_GAP
    if tab == TAB_PERSONAL then
        y = LayoutPersonal(y)
    else
        y = LayoutReason(y)
        y = tab == TAB_COUNCIL and LayoutCouncil(y) or LayoutAnswers(y)
        y = LayoutPair(RC.SendCard, RC.BtnResend, RC.SheetNotice, "LEFT", y)
    end
    RC.lootPageHeight = y
    if KART.UpdateScrollRange then KART.UpdateScrollRange() end
end

local function ShowTabCards(tab)
    RC.lootTab = tab
    RC.ReasonBar:SetShown(tab ~= TAB_PERSONAL)
    RC.SendCard:SetShown(tab ~= TAB_PERSONAL)
    -- The shadow follows the card's OnHide, which a card hidden under a closed page never gets.
    RC.SendCard.shadow:SetShown(tab ~= TAB_PERSONAL)
    RC.LayoutLootPage()
end

function RC.ShowLootTab(tab) lootTabs.Show(tab) end

-- The lead, and anyone alone, starts on the council tab, a raider on the
-- personal one. After that the page opens where it was left, until the right
-- to edit changes. An open page never switches by itself.
function RC.OpenLootPage()
    local may = MayEditCard()
    local tab = RC.lootTab
    if not tab or RC.lootTabFor ~= may then tab = may and TAB_COUNCIL or TAB_PERSONAL end
    RC.lootTabFor = may
    RC.ShowLootTab(tab)
end

-- The settings search jumps to a label that may stand on a closed tab.
function RC.RevealOnLootPage(widget)
    if not lootTabs or lootTabs.Reveal(widget) then return end
    local frame = widget
    while frame do
        if (frame == RC.SendCard or frame == RC.ReasonBar) and RC.lootTab == TAB_PERSONAL then
            return RC.ShowLootTab(TAB_COUNCIL)
        end
        frame = frame:GetParent()
    end
end

-- FontString:SetTextColor is FontString.lua:229. Green matches the chat
-- prefix |cff00ff00. A refusal stays on the card and does not print.
local function ShowSheetNotice(key, r, g, b)
    local line = RC.SheetNotice
    if not line then return end
    local L = KART.L or {}
    local text = L[key]
    if type(text) ~= "string" then text = "" end
    line.noticeKey = key
    line:SetText(text)
    if line.SetTextColor then line:SetTextColor(r, g, b) end
    RC.LayoutLootPage()
end

function RC.ClearSheetNotice()
    local line = RC.SheetNotice
    if not line or line:GetText() == "" then return end
    line.noticeKey = nil
    line:SetText("")
    RC.LayoutLootPage()
end

-- print is Core/Lua/basic.lua:189.
-- quiet: a tick is confirmed on the page only, not in chat as well.
function RC.NoteSheetDone(quiet)
    local key = "LC_SHEET_SENT"
    if not IsInGroup() then
        if KART_Settings and KART_Settings.lcAutoSendSheet == false then
            key = "LC_SHEET_SAVED_MANUAL"
        else
            key = "LC_SHEET_SAVED_AUTO"
        end
    end
    ShowSheetNotice(key, 0, 1, 0)
    local sentence = (KART.L or {})[key]
    if not quiet and type(sentence) == "string" then
        print("|cff00ff00KART:|r " .. sentence)
    end
    if not quiet then RC.NoteCouncilNames(true) end
    -- The save already happened. The reason line and the chip tip follow it.
    if RC.RefreshSheetReason then RC.RefreshSheetReason() end
end

-- Each reason has its own line. Solo snaps back to the unsent draft.
-- In a group the checkbox snaps back to the raid-wide flag.
function RC.NoteSheetRefused(reason)
    local key = "LC_SHEET_REFUSED"
    if reason == "empty" then
        key = "LC_SHEET_EMPTY"
    elseif reason == "char" then
        key = "LC_SHEET_BADCHAR"
    elseif reason == "right" then
        key = "LC_SHEET_NORIGHT"
    elseif reason == "gap" then
        key = "LC_SHEET_GAP"
    end
    ShowSheetNotice(key, 1, 0, 0)
    if not RC.CbPath then return end
    RC.CbPath:SetChecked(PathChecked())
end

local function ClearNotice()
    if RC.ClearSheetNotice then RC.ClearSheetNotice() end
end

-- FontString:SetJustifyH is FontString.lua:182. SetWordWrap is FontString.lua:245.
local function PageLabel(parent, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(true)
    KART.UI:RegisterLabel(fs)
    return fs
end

-- RefreshSheetLabels writes the texts. The store is this client's settings or the draft.
local function PageCheck(parent, name, key, store, onChanged)
    local cb = KART.UI:CreateSettingsCheckbox(parent, {
        name = name, store = store, key = key, y = 0, onChanged = onChanged or ClearNotice,
    })
    cb.text:SetJustifyH("LEFT")
    return cb
end

-- An edit box has no label of its own, so the tooltip borrows the one above it.
local function BoxTooltip(box, titleKey, textKey)
    box:HookScript("OnEnter", function(self)
        local L = KART.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L[titleKey] or "", 1, 1, 1)
        GameTooltip:AddLine(L[textKey] or "", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    box:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function SendSheet()
    local sent, reason = RC.PublishSheetDraft(RC.CbPath:GetChecked())
    if sent then RC.NoteSheetDone() else RC.NoteSheetRefused(reason) end
end

-- A rule or note tick counts at once. Left for the button, it stood there
-- without effect and was gone after a reload. The path is the stored one, not
-- the box: a tick must not switch off a prepared council.
local function SendTick()
    local path = LiveCouncil()
    if type(KART_Settings.lcSheet) == "table" then path = SavedCouncil() end
    local sent, reason = RC.PublishSheetDraft(path)
    if sent then RC.NoteSheetDone(true) else RC.NoteSheetRefused(reason) end
end

local function BuildTabs(host)
    lootTabs = KART.UI:CreateTabs({ host = host, x = 20, labelKeys = TAB_KEYS, onShow = ShowTabCards })
    RC.LootTabs, RC.LootTabPanels = lootTabs.buttons, lootTabs.panels
    for _, btn in ipairs(RC.LootTabs) do
        btn.lock = btn:CreateTexture(nil, "OVERLAY")
        btn.lock:SetTexture("Interface\\COMMON\\Indicator-Yellow")
        btn.lock:SetSize(14, 14)
        btn.lock:SetPoint("LEFT", btn, "LEFT", 6, 0)
        btn.lock:Hide()
    end
end

local function BuildHead(host)
    local L = KART.L or {}
    RC.HeadCard = KART.UI:CreateCard(host)
    RC.StatusLabel = PageLabel(RC.HeadCard)
    -- The click opens history on every path. It is not a sheet control, so a
    -- locked page leaves it on.
    RC.BtnHistory = KART.UI:CreateModernButton(RC.HeadCard,
        L.LC_BTN_LOOT_HISTORY or "", L.LC_DESC_HISTORY)
    RC.BtnHistory:SetSize(150, 26)
    RC.BtnHistory:SetScript("OnClick", function()
        if KART.LH and KART.LH.Toggle then KART.LH.Toggle() end
    end)
end

local function BuildPersonal(panel)
    local card = KART.UI:CreateCard(panel)
    RC.PersonalCard = card
    RC.PersonalLabel = PageLabel(card)
    RC.CbAutoPass = PageCheck(card, "KART_LCAutoPass", "lcAutoPass", KART.SettingsStore)
    RC.CbShowOwedReminder = PageCheck(card, "KART_RCShowOwedReminder", "rcShowOwedReminder",
        KART.SettingsStore, function()
            ClearNotice()
            if RC.RefreshOwedDisplay then RC.RefreshOwedDisplay() end
        end)
    RC.CbShowNickNames = PageCheck(card, "KART_RCShowNickNames", "rcShowNickNames", KART.SettingsStore)
    RC.ActiveLine = PageLabel(card)
    RC.ActiveLine:SetTextColor(0.65, 0.68, 0.72)
end

local function BuildCouncil(panel)
    local L = KART.L or {}
    local card = KART.UI:CreateCard(panel)
    RC.CouncilCard = card
    RC.CbPath = PageCheck(card, "KART_LCPath", "path", sheetDraft, function()
        ClearNotice()
        SendSheet()
    end)
    RC.CbAutoSend = PageCheck(card, "KART_LCAutoSend", "lcAutoSendSheet", KART.SettingsStore, function()
        ClearNotice()
        RC.RefreshSheetReason()
    end)
    RC.CouncilLabel = PageLabel(card)
    RC.CouncilMembersEditBox = KART.UI:CreateStyledEditBox(card, "KART_RCCouncilMembers")
    local eb = RC.CouncilMembersEditBox
    eb:SetSize(SHEET_WIDTH - 150, 26)
    eb:SetMaxLetters(255)
    -- OnTextChanged is ScriptType.lua:95. userInput is true only when the
    -- player typed. SetText passes false and leaves the status line up.
    eb:SetScript("OnTextChanged", function(self, userInput)
        KART_Settings.rcCouncilMembers = self:GetText()
        RC.PushCouncilToRC()
        if userInput then ClearNotice() end
    end)
    BoxTooltip(eb, "RC_SET_COUNCIL", "LC_HINT_COUNCIL")
    RC.BtnSyncCouncil = KART.UI:CreateModernButton(card,
        L.RC_BTN_SYNC_COUNCIL or "Sync to RC", L.RC_DESC_SYNC_COUNCIL)
    RC.BtnSyncCouncil:SetPoint("LEFT", eb, "RIGHT", 8, 0)
    RC.BtnSyncCouncil:SetSize(142, 26)
    RC.BtnSyncCouncil:SetScript("OnClick", function() RC.ForcePushCouncil() end)
end

local function BuildRules(panel)
    local card = KART.UI:CreateCard(panel)
    RC.RulesCard = card
    RC.RulesLabel = PageLabel(card)
    RC.RuleBoxes = {}
    -- Voting for all needs the window for all: ticking the vote ticks the
    -- window, and clearing the window clears the vote.
    local function couple(key)
        local boxes = RC.RuleBoxes
        if key == "allVote" and boxes.allVote:GetChecked() and not boxes.allView:GetChecked() then
            boxes.allView:SetChecked(true)
            sheetDraft.allView = true
        elseif key == "allView" and not boxes.allView:GetChecked() and boxes.allVote:GetChecked() then
            boxes.allVote:SetChecked(false)
            sheetDraft.allVote = false
        end
    end
    for i = 1, #RULE_ROWS do
        local row = RULE_ROWS[i]
        RC.RuleBoxes[row.key] = PageCheck(card, row.name, row.key, sheetDraft, function()
            couple(row.key)
            SendTick()
        end)
    end
end

local function BuildAnswers(panel)
    local card = KART.UI:CreateCard(panel)
    RC.AnswersCard = card
    RC.ButtonLabel = PageLabel(card)
    RC.NoteLabel = PageLabel(card, "CENTER")
    RC.AnswerNumbers, RC.ButtonBoxes, RC.NoteBoxes = {}, {}, {}
    for i = 1, MAX_ANSWERS do
        local number = PageLabel(card)
        number:SetText(i .. ".")
        RC.AnswerNumbers[i] = number
        local eb = KART.UI:CreateStyledEditBox(card, "KART_LCButton" .. i)
        -- EditBox:SetMaxLetters is EditBox.lua:297.
        eb:SetMaxLetters(24)
        -- paintingBoxes covers the echo's SetText.
        eb:SetScript("OnTextChanged", function(_, userInput)
            if not paintingBoxes and userInput then ClearNotice() end
        end)
        BoxTooltip(eb, "LC_SET_BUTTONS", "LC_DESC_BUTTONS")
        RC.ButtonBoxes[i] = eb
        -- The column heading names the switch. Its own text only feeds the tooltip.
        RC.NoteBoxes[i] = PageCheck(card, "KART_LCNote" .. i, "note" .. i, sheetDraft, SendTick)
        RC.NoteBoxes[i].text:Hide()
    end
end

-- One reason line and one send button for both sheet tabs: a send always takes the whole sheet.
local function BuildSheetFrame(host)
    local L = KART.L or {}
    local bar = CreateFrame("Frame", nil, host)
    bar.fill = bar:CreateTexture(nil, "BACKGROUND")
    bar.fill:SetAllPoints()
    bar.edge = bar:CreateTexture(nil, "ARTWORK")
    bar.edge:SetPoint("TOPLEFT")
    bar.edge:SetPoint("BOTTOMLEFT")
    bar.edge:SetWidth(3)
    RC.ReasonBar = bar
    RC.PathReason = PageLabel(bar)
    RC.PathReason:SetPoint("LEFT", bar, "LEFT", 12, 0)
    RC.SendCard = KART.UI:CreateCard(host)
    RC.SheetNotice = PageLabel(RC.SendCard)
    RC.SheetNotice:SetText("")
    RC.BtnResend = KART.UI:CreateModernButton(RC.SendCard, L.LC_BTN_RESEND or "", L.LC_DESC_RESEND)
    RC.BtnResend:SetSize(160, 28)
    RC.BtnResend:SetScript("OnClick", SendSheet)
end

function RC.BuildSettingsCard()
    local host = KART.LootPanel
    if RC.settingsBuilt or not host or not KART.UI or not KART.LC then return end
    RC.settingsBuilt = true
    BuildHead(host)
    BuildTabs(host)
    BuildSheetFrame(host)
    BuildPersonal(RC.LootTabPanels[TAB_PERSONAL])
    BuildCouncil(RC.LootTabPanels[TAB_COUNCIL])
    BuildRules(RC.LootTabPanels[TAB_COUNCIL])
    BuildAnswers(RC.LootTabPanels[#TAB_KEYS])
    if KART.UI.RegisterLocaleRefresher then
        KART.UI:RegisterLocaleRefresher(function() RC.RefreshSheetReason() end)
    end
    RC.UpdateStatusLabel()
    RC.OpenLootPage()
    RC.RefreshSheetControls()
    host:HookScript("OnShow", RC.OpenLootPage)
end

function RC.SyncWidgets()
    local settingsMap = {}
    if RC.CouncilMembersEditBox then settingsMap[RC.CouncilMembersEditBox] = "rcCouncilMembers" end
    if RC.CbShowNickNames then settingsMap[RC.CbShowNickNames] = "rcShowNickNames" end
    if RC.CbShowOwedReminder then settingsMap[RC.CbShowOwedReminder] = "rcShowOwedReminder" end
    if RC.CbAutoPass then settingsMap[RC.CbAutoPass] = "lcAutoPass" end
    if RC.CbAutoSend then settingsMap[RC.CbAutoSend] = "lcAutoSendSheet" end
    KART.ApplySettingsMap(settingsMap)
    if RC.RefreshSheetControls then RC.RefreshSheetControls() end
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
    if KART.RefreshLootChip then KART.RefreshLootChip() end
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
            if KART.LC and KART.LC.FlushAutoSend then KART.LC.FlushAutoSend() end
        end,
        OnStyleUpdate = function()
            RC.LayoutLootPage()
        end,
    })
end
