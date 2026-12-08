local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")

-- Group invites: the shared name list, guild-rank invite, and the per-boss
-- invite and remove. The paste parser stays in Invite.lua, which loads first.
local WU = KART.WU

-- =====================================================================
--  Actions
-- =====================================================================

-- Names currently in the group, keyed both as Name and Name-Realm, CaseFolded. Shared by invite
-- skip-logic and the tonight strip's 12/20 count so those two cannot disagree about who is here.
local function GroupNameSet()
    local alreadyIn = {}
    do
        -- Seed with ourselves unconditionally: EachGroupUnit yields nothing while solo, so a bulk
        -- invite started alone would otherwise try to invite the player themselves.
        local myName, myRealm = UnitName("player")
        if myName then
            alreadyIn[KAUtil.CaseFold(myName)] = true
            if myRealm and myRealm ~= "" then alreadyIn[KAUtil.CaseFold(myName.."-"..myRealm)] = true end
            local normalized = GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName()
            if normalized and normalized ~= "" then
                alreadyIn[KAUtil.CaseFold(myName.."-"..normalized)] = true
            end
        end
    end
    for unit in KAUtil.EachGroupUnit() do
        local name, realm = UnitName(unit)
        if name then
            local full = (realm and realm ~= "") and (name.."-"..realm) or name
            alreadyIn[KAUtil.CaseFold(full)] = true
            alreadyIn[KAUtil.CaseFold(name)] = true
        end
    end
    return alreadyIn
end

local function NameAlreadyIn(alreadyIn, player)
    local short = player:match("([^%-]+)") or player
    return alreadyIn[KAUtil.CaseFold(player)] or alreadyIn[KAUtil.CaseFold(short)]
end

-- Shared bulk-invite pipeline: skip people already in the group, convert a party that would
-- overflow 5, print invited/skipped. WU.InviteBoss and the guild-rank invite both go through here
-- so those two cannot disagree about combat, lead, or the solo self-seed.
--
-- "Not in a group at all" is not a lack of permission: HasGroupPermissions is false while
-- ungrouped, and gating on it alone refused bulk invite at its main use. Solo or party leader
-- may convert; an explicit bulk invite always intends a raid, so this ignores autoConvertToRaid.
function KART.InviteNameList(names, label)
    if type(names) ~= "table" then return end
    if IsInGroup() and not KAUtil.HasGroupPermissions() then
        print("|cff00ff00KART:|r " .. KART.L.WU_MSG_NOT_LEADER)
        return
    end
    if InCombatLockdown() then
        print("|cff00ff00KART:|r " .. KART.L.WU_MSG_COMBAT)
        return
    end

    local alreadyIn = GroupNameSet()
    local toInvite = 0
    for _, player in ipairs(names) do
        if not NameAlreadyIn(alreadyIn, player) then toInvite = toInvite + 1 end
    end
    if (not IsInGroup() or UnitIsGroupLeader("player")) and not IsInRaid() and (GetNumGroupMembers() + toInvite) > 5 then
        if IsInGroup() then
            C_PartyInfo.ConvertToRaid()
        else
            KART.pendingBulkRaidConvert = true
            C_Timer.After(120, function() KART.pendingBulkRaidConvert = false end)
        end
    end

    local invited, skipped = 0, 0
    for _, player in ipairs(names) do
        if NameAlreadyIn(alreadyIn, player) then
            skipped = skipped + 1
        else
            C_PartyInfo.InviteUnit(player)
            invited = invited + 1
        end
    end

    local msg = string.format("|cff00ff00KART:|r " .. KART.L.WU_MSG_INVITED, invited, label or "")
    if skipped > 0 then
        msg = msg .. string.format(" " .. KART.L.WU_MSG_ALREADY_IN, skipped)
    end
    print(msg)
end

-- rankSet is 0-based rankIndex -> true, the same index GetGuildRosterInfo returns (0 = guild master).
-- GuildControlGetRankName is 1-based; callers that need a name use index + 1.
function KART.CollectOnlineGuildNamesByRanks(rankSet)
    if not IsInGuild() then return {} end
    if type(rankSet) ~= "table" then return {} end
    local out = {}
    local n = GetNumGuildMembers() or 0
    for i = 1, n do
        local name, _, rankIndex, _, _, _, _, _, isOnline = GetGuildRosterInfo(i)
        if name and name ~= "" and isOnline and rankSet[rankIndex] then
            out[#out + 1] = name
        end
    end
    return out
end

function KART.SelectedGuildRankLabel(rankSet)
    rankSet = rankSet or (KART_Settings and KART_Settings.inviteGuildRanks) or {}
    local parts = {}
    local n = GuildControlGetNumRanks and GuildControlGetNumRanks() or 0
    for i = 1, n do
        if rankSet[i - 1] then
            local name = GuildControlGetRankName(i)
            if type(name) == "string" and name ~= "" then
                parts[#parts + 1] = name:gsub("|", "||")
            end
        end
    end
    return table.concat(parts, ", ")
end

local function PendingGuildInviteNames(rankSet)
    local collected = KART.CollectOnlineGuildNamesByRanks(rankSet)
    local alreadyIn = GroupNameSet()
    local pending = {}
    for _, name in ipairs(collected) do
        if not NameAlreadyIn(alreadyIn, name) then
            pending[#pending + 1] = name
        end
    end
    return pending
end

KART.guildRosterRequestedAt = 0

function KART.RequestGuildRoster()
    if not IsInGuild() then return end
    if not (C_GuildInfo and C_GuildInfo.GuildRoster) then return end
    local now = GetTime()
    if (now - (KART.guildRosterRequestedAt or 0)) < 10 then return end
    KART.guildRosterRequestedAt = now
    C_GuildInfo.GuildRoster()
end

function KART.HandleGuildRosterUpdate()
    if KART.RefreshGuildRankChips then KART.RefreshGuildRankChips() end
    if KART.pendingGuildRankInvite then
        KART.InviteGuildRanks()
    end
end

function KART.InviteGuildRanks()
    if KART_Settings.autoModuleEnabled == false then
        print("|cff00ff00KART:|r " .. KART.L.AUTO_MODULE_DISABLED_MSG)
        return
    end
    if not IsInGuild() then
        print("|cff00ff00KART:|r " .. KART.L.GI_MSG_NOT_GUILD)
        return
    end
    if IsInGroup() and not KAUtil.HasGroupPermissions() then
        print("|cff00ff00KART:|r " .. KART.L.WU_MSG_NOT_LEADER)
        return
    end
    if InCombatLockdown() then
        print("|cff00ff00KART:|r " .. KART.L.WU_MSG_COMBAT)
        return
    end

    local n = GetNumGuildMembers() or 0
    if n == 0 then
        if KART.pendingGuildRankInvite then
            KART.pendingGuildRankInvite = false
            print("|cff00ff00KART:|r " .. KART.L.GI_MSG_NONE)
            return
        end
        KART.pendingGuildRankInvite = true
        KART.RequestGuildRoster()
        return
    end
    KART.pendingGuildRankInvite = false

    local rankSet = (KART_Settings and KART_Settings.inviteGuildRanks) or {}
    local pending = PendingGuildInviteNames(rankSet)
    if #pending == 0 then
        print("|cff00ff00KART:|r " .. KART.L.GI_MSG_NONE)
        return
    end

    local rankLabel = KART.SelectedGuildRankLabel(rankSet)
    local dlg = StaticPopupDialogs["KART_GI_CONFIRM"]
    dlg.text = KART.L.GI_CONFIRM_TEXT
    dlg.button1, dlg.button2 = KART.L.BTN_ACCEPT, KART.L.BTN_CANCEL
    StaticPopup_Show("KART_GI_CONFIRM", #pending, rankLabel, { names = pending, label = rankLabel })
end

KART.UI:RegisterStaticPopup("KART_GI_CONFIRM", {
    text = "Invite %d online guild members (%s)?",
    button1 = ACCEPT,
    button2 = CANCEL,
    OnAccept = function(_, data)
        if not (data and data.names) then return end
        if IsInGroup() and not KAUtil.HasGroupPermissions() then
            print("|cff00ff00KART:|r " .. KART.L.WU_MSG_NOT_LEADER)
            return
        end
        if InCombatLockdown() then
            print("|cff00ff00KART:|r " .. KART.L.WU_MSG_COMBAT)
            return
        end
        KART.InviteNameList(data.names, data.label)
    end,
})

function WU.IndexForEncounter(encID, difficulty)
    encID = tonumber(encID)
    if not encID or type(difficulty) ~= "string" or difficulty == "" then return nil end
    for i, boss in ipairs(WU.bosses) do
        if boss.encounterID == encID and boss.difficulty == difficulty then
            return i
        end
    end
    return nil
end

function WU.ActiveBossIndex()
    local NT = KART.NT
    if NT and KART_Settings then
        local cursor = tonumber(KART_Settings.ntCursor) or 0
        if cursor ~= 0 and NT.RaidMapDiff and NT.DIFFICULTY_NAMES then
            local _, diff = NT.RaidMapDiff()
            local diffName = NT.DIFFICULTY_NAMES[diff]
            local idx = diffName and WU.IndexForEncounter(cursor, diffName)
            if idx then return idx end
        end
    end
    if WU.activeBossIdx and WU.bosses[WU.activeBossIdx] then return WU.activeBossIdx end
    if WU.bosses[1] then return 1 end
    return nil
end

-- How many of this boss's pasted names are already in the group. Denominator is the list
-- length, not GetNumGroupMembers: extras in the raid who are not on the list do not inflate 12/20.
function WU.GroupPresenceForBoss(idx)
    local boss = WU.bosses[idx]
    if not boss then return 0, 0 end
    local alreadyIn = GroupNameSet()
    local present = 0
    for _, player in ipairs(boss.players) do
        local short = player:match("([^%-]+)") or player
        if alreadyIn[KAUtil.CaseFold(player)] or alreadyIn[KAUtil.CaseFold(short)] then
            present = present + 1
        end
    end
    return present, #boss.players
end

function WU.InviteBoss(idx)
    if KART_Settings.wuModuleEnabled == false then
        print("|cff00ff00KART:|r " .. KART.L.WU_MODULE_DISABLED_MSG)
        return
    end
    local boss = WU.bosses[idx]
    if not boss then return end
    WU.activeBossIdx = idx
    KART.InviteNameList(boss.players, boss.name)
end

-- Who WU.RemoveForBoss would uninvite, as full "Name-Realm" strings. Split out from the removing
-- itself so the confirmation below can say how many people it is about to throw out before it does.
--
-- Never ourselves. EachGroupUnit yields raid1..raidN in a raid and never the literal "player" token,
-- so a plain unit ~= "player" guard would fail to exclude your own raid slot — UnitIsUnit matches the
-- player under whatever token currently represents them, so a roster that does not list you cannot
-- get you kicked from your own raid.
local function PlanRemoval(boss)
    local keepSet = {}
    for _, p in ipairs(boss.players) do
        -- CaseFold (not :lower()) so umlaut names fold consistently with the roster check below.
        keepSet[KAUtil.CaseFold(p)] = true
        local short = p:match("([^%-]+)")
        if short then keepSet[KAUtil.CaseFold(short)] = true end
    end

    local out = {}
    for unit in KAUtil.EachGroupUnit() do
        if not UnitIsUnit(unit, "player") then
            local name, realm = UnitName(unit)
            if name then
                local full = (realm and realm ~= "") and (name.."-"..realm) or name
                if not keepSet[KAUtil.CaseFold(full)] and not keepSet[KAUtil.CaseFold(name)] then
                    -- The specific character (full Name-Realm) — the realm-free short name is
                    -- ambiguous when a same-named cross-realm twin is in the group.
                    out[#out + 1] = full
                end
            end
        end
    end
    return out
end

-- Removes current group members who are NOT in the boss's player list.
--
-- Asks first (B96). This is the most destructive thing the addon can do: it throws real people out
-- of the raid, they have to be re-invited and accept again, and there is no undo — while the button
-- is seventy pixels wide and sits directly beside "Invite". Resetting the boss LIST already asked,
-- and says "this cannot be undone"; removing people asked nothing at all.
--
-- The count is in the question, because "remove everyone not on this roster" reads very differently
-- when the answer is two people and when it is eighteen.
function WU.RemoveForBoss(idx)
    if KART_Settings.wuModuleEnabled == false then
        print("|cff00ff00KART:|r " .. KART.L.WU_MODULE_DISABLED_MSG)
        return
    end
    local boss = WU.bosses[idx]
    if not boss then return end
    -- Leader OR assistant may uninvite in-game, so gate the same way WU.InviteBoss does rather than
    -- being stricter (leader-only) for no reason.
    if not KAUtil.HasGroupPermissions() then
        print("|cff00ff00KART:|r " .. KART.L.WU_MSG_NOT_LEADER)
        return
    end
    if InCombatLockdown() then
        print("|cff00ff00KART:|r " .. KART.L.WU_MSG_COMBAT)
        return
    end

    local targets = PlanRemoval(boss)
    -- Nobody to remove: say so and ask nothing. A confirmation for a no-op is worse than none at
    -- all — it trains people to click straight through the one that matters.
    if #targets == 0 then
        print(string.format("|cff00ff00KART:|r " .. KART.L.WU_MSG_REMOVED, 0, boss.name))
        return
    end

    local dlg = StaticPopupDialogs["KART_WU_REMOVE_CONFIRM"]
    -- The template, not a pre-formatted string: the count rides in as a show argument below, which is
    -- how KART_WU_RESET_CONFIRM and KART_LC_REASSIGN_CONFIRM both do it. Formatting here AND passing
    -- the argument worked only because the finished text no longer contained a placeholder for it to
    -- land in -- a second one added to the locale string later would have found a filled-in text and
    -- an argument list that no longer matched it.
    dlg.text = KART.L.WU_REMOVE_CONFIRM_TEXT
    dlg.button1, dlg.button2 = KART.L.BTN_ACCEPT, KART.L.BTN_CANCEL
    -- The targets are resolved NOW and carried into the dialog, not re-derived on accept: the roster
    -- can change while the question sits on screen, and what the player agreed to is the number they
    -- were shown.
    StaticPopup_Show("KART_WU_REMOVE_CONFIRM", #targets, nil, { targets = targets, name = boss.name })
end

KART.UI:RegisterStaticPopup("KART_WU_REMOVE_CONFIRM", {
    text = "Remove %d players from the raid?", -- overwritten with KART.L.WU_REMOVE_CONFIRM_TEXT before every StaticPopup_Show
    button1 = ACCEPT,
    button2 = CANCEL,
    OnAccept = function(_, data)
        if not (data and data.targets) then return end
        -- Both gates again, HERE (B108). WU.RemoveForBoss checks them when the question is asked, and
        -- what a confirmation is for is time to think -- during which the raid does not stand still.
        -- Losing lead mid-question is ordinary (a handover, a disconnect moving it), and the pull can
        -- land while the dialog is up.
        --
        -- The two fail differently, and the combat one is the reason this is a fix and not a tidy-up:
        -- UninviteUnit is NOT combat-protected, so the removals would genuinely go through mid-pull,
        -- which is exactly what the gate above exists to stop. Without lead the game refuses them
        -- instead -- the right outcome, but the count below is of attempts, not of successes, so it
        -- reported "2 players removed" to somebody who removed nobody.
        if not KAUtil.HasGroupPermissions() then
            print("|cff00ff00KART:|r " .. KART.L.WU_MSG_NOT_LEADER)
            return
        end
        if InCombatLockdown() then
            print("|cff00ff00KART:|r " .. KART.L.WU_MSG_COMBAT)
            return
        end
        local removed = 0
        for _, full in ipairs(data.targets) do
            UninviteUnit(full)
            removed = removed + 1
        end
        print(string.format("|cff00ff00KART:|r " .. KART.L.WU_MSG_REMOVED, removed, data.name))
    end,
})

KART.UI:RegisterStaticPopup("KART_WU_RESET_CONFIRM", {
    text = "Really reset the boss list?", -- overwritten with KART.L.WU_RESET_CONFIRM_TEXT before every StaticPopup_Show call below
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        WU.ResetBosses()
        if WU.statusLabel then
            WU.statusLabel:SetText(KART.L.WU_STATUS_EMPTY)
            WU.statusLabel:SetTextColor(0.5, 0.5, 0.5)
        end
    end,
})

-- Notes owns the boss-list chrome (count, Invite, Remove). Invite and remove
-- stay here so the tonight strip and bulk invite keep one owner. The parser
-- is Invite.lua.
function WU.RefreshBossList()
    if KART.NT and type(KART.NT.RefreshBossList) == "function" then
        KART.NT.RefreshBossList()
    end
end

function WU.SyncWidgets()
    local settingsMap = {}
    if KART.CbWuModule then settingsMap[KART.CbWuModule] = "wuModuleEnabled" end
    KART.ApplySettingsMap(settingsMap)
end

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
-- SyncBossesToSavedText stays a direct call from Core, after UpdateStyles.
if KART.RegisterModule then
    KART.RegisterModule("wowutils", {
        SyncWidgets = WU.SyncWidgets,
    })
end

