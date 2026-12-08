local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")

KART.WU = KART.WU or {}
local WU = KART.WU

WU.bosses = {}  -- { encounterID, difficulty, name, players[] }

-- =====================================================================
--  Parser
-- =====================================================================

-- Parses a notes / WoWUtils paste into WU.bosses. Each EncounterID: block is
-- one boss; invitelist: may sit after timer lines. Header fields are matched
-- by name (EncounterID / Difficulty / Name), not by order. Blocks with no
-- invitelist are skipped (notes-only). Callers that need a fresh library wipe
-- WU.bosses first (ReplaceImportedText, SyncBossesToSavedText).
function WU.ParseImport(rawText)
    if not rawText or KAUtil.TrimString(rawText) == "" then return 0 end

    local parsedCount = 0
    local starts = {}
    local pos = 1
    while true do
        local s = rawText:find("EncounterID:", pos, true)
        if not s then break end
        starts[#starts + 1] = s
        pos = s + 12
    end

    local function addBoss(encounterID, difficulty, bossName, playerStr)
        local players = {}
        if playerStr:find(",", 1, true) then
            for p in playerStr:gmatch("[^,]+") do
                p = KAUtil.TrimString(p)
                if p ~= "" then table.insert(players, p) end
            end
        else
            for p in playerStr:gmatch("%S+") do
                table.insert(players, p)
            end
        end
        if #players == 0 then return end

        parsedCount = parsedCount + 1
        local groupCount = 0
        for _, boss in ipairs(WU.bosses) do
            if boss.encounterID == encounterID and boss.difficulty == difficulty then
                groupCount = groupCount + 1
            end
        end
        if groupCount == 1 then
            for _, boss in ipairs(WU.bosses) do
                if boss.encounterID == encounterID and boss.difficulty == difficulty then
                    boss.name = boss.baseName .. " A"
                    break
                end
            end
        end
        local name = bossName
        if groupCount > 0 then
            name = bossName .. " " .. string.char(65 + groupCount)
        end
        table.insert(WU.bosses, {
            encounterID = encounterID,
            difficulty  = difficulty,
            name        = name,
            baseName    = bossName,
            players     = players,
        })
    end

    for i = 1, #starts do
        local s = starts[i]
        local e = starts[i + 1] and (starts[i + 1] - 1) or #rawText
        local block = rawText:sub(s, e)
        local firstLine = block:match("^[^\n\r]+") or block
        local enc = tonumber(firstLine:match("EncounterID:(%d+)"))
        local diff = firstLine:match("Difficulty:([^;\n]+)")
        local name = firstLine:match("Name:([^;\n]+)")
        if diff then diff = KAUtil.TrimString(diff) end
        if name then name = KAUtil.TrimString(name) end
        local playerStr = block:match("invitelist:([^;]+)")
        if enc and diff and name and playerStr then
            addBoss(enc, diff, name, KAUtil.TrimString(playerStr))
        end
    end

    if parsedCount > 0 then WU.lastImportedText = rawText end
    return parsedCount
end

-- Notes paste: the blob is the whole evening. Wipe the previous invite library.
function WU.ReplaceImportedText(text)
    text = text or ""
    WU.bosses = {}
    WU.lastImportedText = nil
    WU.activeBossIdx = nil
    local trimmed = KAUtil.TrimString(text)
    local count = 0
    if trimmed ~= "" then
        count = WU.ParseImport(text)
    end
    WU.committedImportText = text
    if KART_Settings then KART_Settings.wuImportText = text end
    if WU.RefreshBossList then WU.RefreshBossList() end
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
    if trimmed == "" then return 0, "empty" end
    return count, "ok"
end

-- Commits a successful paste into KART_Settings.wuImportText. The edit box is a staging
-- area and must not overwrite this on every keystroke: a second paste would otherwise
-- erase the first export from SavedVariables, and a /reload would rebuild only the last
-- one. Sequential imports (Normal then Heroic, or a split roster) append here so login
-- and profile switch can reconstruct the stacked list.
local function CommitImportedText(text)
    local prev = WU.committedImportText
    if not prev or prev == "" then
        WU.committedImportText = text
    elseif prev ~= text then
        WU.committedImportText = prev .. "\n" .. text
    end
    if KART_Settings then KART_Settings.wuImportText = WU.committedImportText end
end

-- Import-button body, without the panel. ParseImport is additive; this function must not
-- wipe WU.bosses. Returns count, status where status is "ok", "same", "empty", or "error".
function WU.ImportPastedText(text)
    if not text or KAUtil.TrimString(text) == "" then return 0, "empty" end
    if text == WU.lastImportedText then
        return #WU.bosses, "same"
    end
    local count = WU.ParseImport(text)
    if count > 0 then
        CommitImportedText(text)
        if WU.RefreshBossList then WU.RefreshBossList() end
        if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
        return count, "ok"
    end
    return 0, "error"
end

-- Makes the in-memory boss list match KART_Settings.wuImportText exactly. Called from
-- KART.SyncSettingsToUI, which runs both at login and on every profile switch — so it must REPLACE
-- the list, not extend it: WU.ParseImport is deliberately additive (several exports can be stacked
-- by hand), which would otherwise leave the previous profile's bosses in place and relabel the
-- collisions "Boss A"/"Boss B". A profile whose import text is empty correctly ends up with no
-- bosses instead of inheriting the previous profile's.
--
-- Deliberately NOT gated on wuModuleEnabled: the module toggle disables the invite/remove ACTIONS
-- (each of those checks it directly) and has no callback of its own, so gating here would empty the
-- list on disable and never rebuild it on re-enable — the list would only come back via a manual
-- Import or a reload.
function WU.SyncBossesToSavedText()
    local text = (KART_Settings and KART_Settings.wuImportText) or ""
    WU.committedImportText = text
    if text == WU.lastImportedText then return end

    WU.bosses = {}
    WU.lastImportedText = nil
    local count = text ~= "" and WU.ParseImport(text) or 0
    if WU.RefreshBossList then WU.RefreshBossList() end
    if WU.statusLabel then
        if count > 0 then
            WU.statusLabel:SetText(string.format(KART.L.WU_STATUS_LOADED, count))
            WU.statusLabel:SetTextColor(0.2, 0.8, 0.2)
        else
            WU.statusLabel:SetText(KART.L.WU_STATUS_EMPTY)
            WU.statusLabel:SetTextColor(0.5, 0.5, 0.5)
        end
    end
end

function WU.ResetBosses()
    WU.bosses = {}
    WU.lastImportedText = nil -- cleared list: allow re-importing the same text again
    WU.committedImportText = nil
    -- Also drop the saved import text, otherwise the login/profile-switch auto-parse in
    -- KART.SyncSettingsToUI re-creates the whole list from it and the reset silently undoes itself
    -- on the next /reload (lastImportedText is a runtime field and never survives a session).
    KART_Settings.wuImportText = ""
    WU.activeBossIdx = nil
    if WU.ImportEditBox then WU.ImportEditBox:SetText("") end
    if WU.RefreshBossList then WU.RefreshBossList() end
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
end
