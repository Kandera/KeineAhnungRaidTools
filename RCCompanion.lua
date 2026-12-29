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
local sheetDraft = { path = false, mark = true }
-- The four council rules, in card order. Each one is a bit of the sheet's
-- rules number (LC.RulesNumber). Off is the council as it ran before them.
local RULE_ROWS = {
    { key = "announce", name = "KART_LCRuleAnnounce", label = "LC_SET_ANNOUNCE", tip = "LC_DESC_ANNOUNCE" },
    { key = "allView", name = "KART_LCRuleAllView", label = "LC_SET_ALLVIEW", tip = "LC_DESC_ALLVIEW" },
    { key = "allVote", name = "KART_LCRuleAllVote", label = "LC_SET_ALLVOTE", tip = "LC_DESC_ALLVOTE" },
    { key = "multiVote", name = "KART_LCRuleMultiVote", label = "LC_SET_MULTIVOTE", tip = "LC_DESC_MULTIVOTE" },
}
local SHEET_WIDTH = 460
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

local function ShownDefault(texts, markOn)
    local LC = KART.LC
    if not LC or not markOn or #texts ~= LC.DefaultButtonCount() then return false end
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

-- nil buttons means the built-in list. The fourth value names the fault:
-- "gap", "empty", or "char". false in the third means the boxes do not parse.
function RC.ReadButtonDraft()
    local boxes = RC.ButtonBoxes
    local LC = KART.LC
    if not boxes or not LC then return nil, nil, false end
    local texts = {}
    local gap = false
    for i = 1, #boxes do
        local text = KAUtil.TrimString(boxes[i]:GetText() or "")
        if text == "" then
            gap = true
        elseif gap then
            return nil, nil, false, "gap"
        elseif HasControl(text) then
            return nil, nil, false, "char"
        else
            texts[#texts + 1] = text
        end
    end
    if #texts < 1 then return nil, nil, false, "empty" end
    local markOn = RC.CbTransmog and RC.CbTransmog:GetChecked()
    if ShownDefault(texts, markOn) then return nil, nil, true end
    if ShownDefault(texts, true) then
        local copy = {}
        for i = 1, LC.DefaultButtonCount() do copy[i] = LC.DefaultButtonText(i) end
        return copy, nil, true
    end
    return texts, markOn and #texts or nil, true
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
    return LC.RulesNumber(set)
end

-- The card never names a distributor. Solo stores the draft and sends nothing.
-- IsInGroup is Wiki.lua:7267.
function RC.PublishSheetDraft(councilOn)
    local LC = KART.LC
    if not LC then return false, "right" end
    local buttons, transmog, ok, fault = RC.ReadButtonDraft()
    if not ok then return false, fault end
    local spec = {
        council = councilOn and true or false,
        distributor = nil,
        buttons = buttons,
        transmog = transmog,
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

local function PaintRuleLabels(L, paint)
    if RC.RuleBoxes then
        for i = 1, #RULE_ROWS do
            local row = RULE_ROWS[i]
            paint(RC.RuleBoxes[row.key], L[row.label], L[row.tip])
        end
    end
    if RC.RulesLabel then RC.RulesLabel:SetText(L.LC_SET_RULES or "") end
end

function RC.RefreshSheetLabels()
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
    paint(RC.CbTransmog, L.LC_SET_TRANSMOG, L.LC_DESC_TRANSMOG)
    PaintRuleLabels(L, paint)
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
    if RC.CouncilHint then RC.CouncilHint:SetText(L.LC_HINT_COUNCIL or "") end
    if RC.PathExplain then RC.PathExplain:SetText(L.LC_DESC_PATH or "") end
    if RC.ButtonLabel then RC.ButtonLabel:SetText(L.LC_SET_BUTTONS or "") end
    if RC.AutoPassLead then
        local leadNote = ""
        if UnitIsGroupLeader("player") then leadNote = L.LC_AUTOPASS_LEAD or "" end
        RC.AutoPassLead:SetText(leadNote)
    end
    paint(RC.BtnHistory, L.LC_BTN_LOOT_HISTORY, L.LC_DESC_HISTORY)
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
        if RC.CbTransmog then RC.CbTransmog:SetChecked(true) end
    else
        local list, mark = LC.SheetButtons()
        for i = 1, #RC.ButtonBoxes do
            RC.ButtonBoxes[i]:SetText((list and list[i]) or "")
        end
        if RC.CbTransmog then RC.CbTransmog:SetChecked(mark ~= nil) end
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

-- Solo, or the raid lead. Personal checkboxes stay on either way.
-- IsInGroup is Wiki.lua:7267.
function RC.RefreshSheetEnablement()
    if not RC.CbPath then return end
    local LC = KART.LC
    local may = not IsInGroup() or (LC and LC.MayEditSheet and LC.MayEditSheet()) or false
    -- A locked card shows the live path. A solo draft must not stay ticked.
    if not may then RC.CbPath:SetChecked(PathChecked()) end
    SetUsable(RC.CbPath, may)
    if RC.ButtonBoxes then
        for i = 1, #RC.ButtonBoxes do SetUsable(RC.ButtonBoxes[i], may) end
    end
    SetUsable(RC.CbTransmog, may)
    if RC.RuleBoxes then
        for i = 1, #RULE_ROWS do SetUsable(RC.RuleBoxes[RULE_ROWS[i].key], may) end
    end
    SetUsable(RC.BtnResend, may)
    SetUsable(RC.CouncilMembersEditBox, may)
    SetUsable(RC.CbAutoPass, true)
    SetUsable(RC.CbAutoSend, true)
    if RC.RefreshSheetReason then RC.RefreshSheetReason() end
end

function RC.RefreshSheetReason()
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
    if RC.LayoutSettingsCard then RC.LayoutSettingsCard() end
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
-- font, so the card measures again instead of keeping the build-time offsets.
function RC.LayoutSettingsCard()
    local card = RC.SettingsCard
    if not card then return end
    local y = 16
    local function textH(fs)
        local h = fs and fs.GetStringHeight and fs:GetStringHeight()
        if type(h) ~= "number" or h < 1 then h = 12 end
        return h
    end
    local function place(widget, h, x)
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", card, "TOPLEFT", x or 20, -y)
        y = y + h + 8
    end
    local function placeCheck(cb)
        if not cb then return end
        cb.text:SetWidth(SHEET_WIDTH - 42)
        cb.text:SetJustifyH("LEFT")
        -- The label is centered on the 16px pill, so a wrapped one also grows upward.
        local over = math.max(0, (textH(cb.text) - 16) / 2)
        y = y + over
        place(cb, 16 + over)
    end
    local function placeLabel(fs)
        if not fs then return end
        local text = fs.GetText and fs:GetText() or ""
        if text == "" then
            fs:Hide()
            return
        end
        fs:Show()
        fs:SetWidth(SHEET_WIDTH)
        place(fs, textH(fs))
    end
    placeLabel(RC.StatusLabel)
    if RC.BtnHistory then place(RC.BtnHistory, 28) end
    placeCheck(RC.CbShowNickNames)
    placeCheck(RC.CbShowOwedReminder)
    placeCheck(RC.CbPath)
    placeLabel(RC.PathReason)
    placeLabel(RC.PathExplain)
    placeCheck(RC.CbAutoPass)
    placeLabel(RC.AutoPassLead)
    placeCheck(RC.CbAutoSend)
    placeLabel(RC.CouncilLabel)
    if RC.CouncilMembersEditBox then
        place(RC.CouncilMembersEditBox, 28)
    end
    placeLabel(RC.CouncilHint)
    placeLabel(RC.ButtonLabel)
    if RC.ButtonBoxes then
        for i = 1, #RC.ButtonBoxes do place(RC.ButtonBoxes[i], 28) end
    end
    placeCheck(RC.CbTransmog)
    placeLabel(RC.RulesLabel)
    if RC.RuleBoxes then
        for i = 1, #RULE_ROWS do placeCheck(RC.RuleBoxes[RULE_ROWS[i].key]) end
    end
    if RC.BtnResend then place(RC.BtnResend, 28) end
    placeLabel(RC.SheetNotice)
    card:SetSize(500, y + 12)
    if KART.UpdateScrollRange then KART.UpdateScrollRange() end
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
    if RC.LayoutSettingsCard then RC.LayoutSettingsCard() end
end

function RC.ClearSheetNotice()
    local line = RC.SheetNotice
    if not line or line:GetText() == "" then return end
    line.noticeKey = nil
    line:SetText("")
    if RC.LayoutSettingsCard then RC.LayoutSettingsCard() end
end

-- print is Core/Lua/basic.lua:189.
function RC.NoteSheetDone()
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
    if type(sentence) == "string" then
        print("|cff00ff00KART:|r " .. sentence)
    end
    RC.NoteCouncilNames(true)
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

function RC.InstallSheetControls()
    local card = RC.SettingsCard
    if not card or not KART.LC or RC.CbPath then return end
    local L = KART.L or {}
    RC.CbPath = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_LCPath",
        label = L.LC_SET_PATH or "",
        tooltip = L.LC_DESC_PATH,
        store = sheetDraft, key = "path", y = 0,
        onChanged = function()
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
            local sent, reason = RC.PublishSheetDraft(RC.CbPath:GetChecked())
            if sent then RC.NoteSheetDone() else RC.NoteSheetRefused(reason) end
        end,
    })
    -- FontString:SetJustifyH is FontString.lua:182. SetWordWrap is FontString.lua:245.
    local function hintLine(key)
        local fs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(true) end
        fs:SetText(L[key] or "")
        KART.UI:RegisterLabel(fs)
        return fs
    end
    RC.PathReason = hintLine("LC_REASON_SEND")
    RC.PathExplain = hintLine("LC_DESC_PATH")
    RC.CbAutoPass = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_LCAutoPass",
        label = L.LC_SET_AUTOPASS or "",
        tooltip = L.LC_DESC_AUTOPASS,
        store = function() return KART_Settings end,
        key = "lcAutoPass", y = 0,
        onChanged = function()
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
        end,
    })
    RC.AutoPassLead = hintLine("LC_AUTOPASS_LEAD")
    RC.CbAutoSend = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_LCAutoSend",
        label = L.LC_SET_AUTOSEND or "",
        tooltip = L.LC_DESC_AUTOSEND,
        store = function() return KART_Settings end,
        key = "lcAutoSendSheet", y = 0,
        onChanged = function()
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
            if RC.RefreshSheetReason then RC.RefreshSheetReason() end
        end,
    })
    -- FontString:SetJustifyH is FontString.lua:182. SetWordWrap is FontString.lua:245.
    RC.CouncilHint = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    RC.CouncilHint:SetJustifyH("LEFT")
    if RC.CouncilHint.SetWordWrap then RC.CouncilHint:SetWordWrap(true) end
    KART.UI:RegisterLabel(RC.CouncilHint)
    RC.ButtonLabel = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    RC.ButtonLabel:SetJustifyH("LEFT")
    if RC.ButtonLabel.SetWordWrap then RC.ButtonLabel:SetWordWrap(true) end
    KART.UI:RegisterLabel(RC.ButtonLabel)
    RC.ButtonBoxes = {}
    for i = 1, 6 do
        local eb = KART.UI:CreateStyledEditBox(card, "KART_LCButton" .. i)
        eb:SetSize(SHEET_WIDTH, 28)
        -- EditBox:SetMaxLetters is EditBox.lua:297.
        eb:SetMaxLetters(24)
        -- OnTextChanged is ScriptType.lua:95. userInput is true only when the
        -- player typed. paintingBoxes covers the echo's SetText.
        eb:SetScript("OnTextChanged", function(_, userInput)
            if paintingBoxes or not userInput then return end
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
        end)
        RC.ButtonBoxes[i] = eb
    end
    RC.CbTransmog = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_LCTransmog",
        label = L.LC_SET_TRANSMOG or "",
        tooltip = L.LC_DESC_TRANSMOG,
        store = sheetDraft, key = "mark", y = 0,
        onChanged = function()
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
        end,
    })
    RC.RulesLabel = hintLine("LC_SET_RULES")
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
        sheetDraft[row.key] = false
        RC.RuleBoxes[row.key] = KART.UI:CreateSettingsCheckbox(card, {
            name = row.name,
            label = L[row.label] or "",
            tooltip = L[row.tip],
            store = sheetDraft, key = row.key, y = 0,
            onChanged = function()
                couple(row.key)
                if RC.ClearSheetNotice then RC.ClearSheetNotice() end
            end,
        })
    end
    RC.SheetNotice = hintLine("LC_SHEET_SENT")
    RC.SheetNotice:SetText("")
    RC.BtnResend = KART.UI:CreateModernButton(card,
        L.LC_BTN_RESEND or "", L.LC_DESC_RESEND)
    RC.BtnResend:SetSize(220, 28)
    RC.BtnResend:SetScript("OnClick", function()
        local sent, reason = RC.PublishSheetDraft(RC.CbPath:GetChecked())
        if sent then RC.NoteSheetDone() else RC.NoteSheetRefused(reason) end
    end)
    if KART.UI.RegisterLocaleRefresher then
        KART.UI:RegisterLocaleRefresher(function()
            if RC.RefreshSheetReason then RC.RefreshSheetReason() end
        end)
    end
    RC.RefreshSheetLabels()
    RC.RefreshSheetControls()
end

function RC.BuildSettingsCard()
    local host = KART.LootPanel
    if RC.settingsBuilt or not host or not KART.UI then return end
    RC.settingsBuilt = true
    local L = KART.L or {}
    local CONTENT_WIDTH = 460

    local card = KART.UI:CreateCard(host)
    card:SetPoint("TOPLEFT", host, "TOPLEFT", 20, -12)
    card:SetSize(500, 210)
    RC.SettingsCard = card

    RC.StatusLabel = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    RC.StatusLabel:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -20)
    RC.StatusLabel:SetWidth(CONTENT_WIDTH)
    RC.StatusLabel:SetJustifyH("LEFT")
    KART.UI:RegisterLabel(RC.StatusLabel)

    -- CreateModernButton is the settings button. The click opens history on
    -- every path. It is not a sheet control, so a locked card leaves it on.
    RC.BtnHistory = KART.UI:CreateModernButton(card,
        L.LC_BTN_LOOT_HISTORY or "", L.LC_DESC_HISTORY)
    RC.BtnHistory:SetSize(220, 28)
    RC.BtnHistory:SetScript("OnClick", function()
        if KART.LH and KART.LH.Toggle then KART.LH.Toggle() end
    end)

    RC.CbShowNickNames = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_RCShowNickNames", label = L.RC_SET_SHOW_NICKNAMES or "Show NSRT nicknames in RC voting frame",
        store = KART.SettingsStore, key = "rcShowNickNames", y = -45,
        tooltip = L.RC_DESC_SHOW_NICKNAMES,
        onChanged = function()
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
        end,
    })

    RC.CbShowOwedReminder = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_RCShowOwedReminder",
        label = L.RC_SET_OWED_REMINDER or "Show a trade reminder when I win an item",
        store = KART.SettingsStore, key = "rcShowOwedReminder", y = -70,
        tooltip = L.RC_DESC_OWED_REMINDER,
        onChanged = function()
            if RC.ClearSheetNotice then RC.ClearSheetNotice() end
            if RC.RefreshOwedDisplay then RC.RefreshOwedDisplay() end
        end,
    })

    local lblCouncil = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lblCouncil:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -110)
    lblCouncil:SetWidth(CONTENT_WIDTH)
    lblCouncil:SetJustifyH("LEFT")
    lblCouncil:SetText(L.RC_SET_COUNCIL or "Council members (semicolon-separated):")
    KART.UI:RegisterLabel(lblCouncil)
    RC.CouncilLabel = lblCouncil

    RC.CouncilMembersEditBox = KART.UI:CreateStyledEditBox(card, "KART_RCCouncilMembers")
    local eb = RC.CouncilMembersEditBox
    eb:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -130)
    eb:SetSize(CONTENT_WIDTH - 150, 28)
    eb:SetMaxLetters(255)
    -- OnTextChanged is ScriptType.lua:95. userInput is true only when the
    -- player typed. SetText passes false and leaves the status line up.
    eb:SetScript("OnTextChanged", function(self, userInput)
        KART_Settings.rcCouncilMembers = self:GetText()
        RC.PushCouncilToRC()
        if userInput and RC.ClearSheetNotice then RC.ClearSheetNotice() end
    end)

    RC.BtnSyncCouncil = KART.UI:CreateModernButton(card,
        L.RC_BTN_SYNC_COUNCIL or "Sync to RC", L.RC_DESC_SYNC_COUNCIL)
    RC.BtnSyncCouncil:SetPoint("LEFT", eb, "RIGHT", 8, 0)
    RC.BtnSyncCouncil:SetSize(142, 28)
    RC.BtnSyncCouncil:SetScript("OnClick", function()
        RC.ForcePushCouncil()
    end)

    RC.InstallSheetControls()
    RC.UpdateStatusLabel()
    RC.LayoutSettingsCard()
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
            if RC.LayoutSettingsCard then RC.LayoutSettingsCard() end
        end,
    })
end
