local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")

KART.WU = KART.WU or {}
local WU = KART.WU

WU.bosses = {}  -- { encounterID, difficulty, name, players[] }

-- =====================================================================
--  Parser
-- =====================================================================

-- invitelist: is comma- or semicolon-separated (positional, empty slots dropped), as
-- NSRT reads it, or whitespace-separated. A trailing ";" is already gone.
local function splitPlayers(playerStr)
    local players = {}
    if playerStr:find("[,;]") then
        for p in playerStr:gmatch("[^,;]+") do
            p = KAUtil.TrimString(p)
            if p ~= "" then players[#players + 1] = p end
        end
    else
        for p in playerStr:gmatch("%S+") do players[#players + 1] = p end
    end
    return players
end

-- One entry per EncounterID: block, in paste order. raw is the block text, so a
-- merge can keep the blocks of bosses the new paste does not mention.
function WU.SplitBlocks(rawText)
    local out = {}
    if type(rawText) ~= "string" then return out end
    local starts = {}
    local pos = 1
    while true do
        local s = rawText:find("EncounterID:", pos, true)
        if not s then break end
        starts[#starts + 1] = s
        pos = s + 12
    end
    for i = 1, #starts do
        local s = starts[i]
        local e = starts[i + 1] and (starts[i + 1] - 1) or #rawText
        local block = rawText:sub(s, e)
        local firstLine = block:match("^[^\n\r]+") or block
        local diff = firstLine:match("Difficulty:([^;\n]+)")
        local name = firstLine:match("Name:([^;\n]+)")
        -- To the end of the line: NSRT appends note lines after the invitelist.
        local playerStr = block:match("invitelist:([^\r\n]*)")
        if playerStr then
            playerStr = playerStr:gsub(";%s*$", "")
            if playerStr:match("^%s*$") then playerStr = nil end
        end
        out[#out + 1] = {
            encounterID = tonumber(firstLine:match("EncounterID:(%d+)")),
            difficulty  = diff and KAUtil.TrimString(diff) or nil,
            name        = name and KAUtil.TrimString(name) or nil,
            playerStr   = playerStr and KAUtil.TrimString(playerStr) or nil,
            raw         = block,
        }
    end
    return out
end

-- Parses a notes / WoWUtils paste into WU.bosses. Each EncounterID: block is
-- one boss; invitelist: may sit after timer lines. Header fields are matched
-- by name (EncounterID / Difficulty / Name), not by order. Blocks with no
-- invitelist are skipped (notes-only). Callers that need a fresh library wipe
-- WU.bosses first (ReplaceImportedText, SyncBossesToSavedText).
function WU.ParseImport(rawText)
    if not rawText or KAUtil.TrimString(rawText) == "" then return 0 end

    local parsedCount = 0

    local function addBoss(encounterID, difficulty, bossName, playerStr)
        local players = splitPlayers(playerStr)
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

    for _, b in ipairs(WU.SplitBlocks(rawText)) do
        if b.encounterID and b.difficulty and b.name and b.playerStr then
            addBoss(b.encounterID, b.difficulty, b.name, b.playerStr)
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
    if KART_Settings then KART_Settings.wuImportText = text end
    if WU.RefreshBossList then WU.RefreshBossList() end
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
    if trimmed == "" then return 0, "empty" end
    return count, "ok"
end

-- Notes paste: NSRT adds the pasted notes and keeps the rest. Do the same here. A boss
-- in the paste replaces that boss (encounter + difficulty, all its groups); every other
-- saved block stays. A one-boss paste used to wipe the whole library, and the other
-- bosses' Invite and Remove went dead while their NSRT notes were still there.
function WU.MergeImportedText(text)
    text = text or ""
    if KAUtil.TrimString(text) == "" then return WU.ReplaceImportedText(text) end
    local incoming = {}
    for _, b in ipairs(WU.SplitBlocks(text)) do
        if b.encounterID and b.difficulty then
            incoming[b.encounterID .. ":" .. b.difficulty] = true
        end
    end
    local parts = {}
    local saved = (KART_Settings and KART_Settings.wuImportText) or ""
    for _, b in ipairs(WU.SplitBlocks(saved)) do
        local key = (b.encounterID and b.difficulty) and (b.encounterID .. ":" .. b.difficulty)
        if not (key and incoming[key]) then
            local raw = b.raw
            if raw:sub(-1) ~= "\n" then raw = raw .. "\n" end
            parts[#parts + 1] = raw
        end
    end
    parts[#parts + 1] = text
    return WU.ReplaceImportedText(table.concat(parts))
end

-- One NSRT note body as a roster: { encounterID, difficulty, name, players }.
-- nil when the note has no invitelist for that boss.
function WU.RosterFromText(body, encID, difficulty)
    for _, b in ipairs(WU.SplitBlocks(body)) do
        if b.encounterID == encID and b.difficulty == difficulty and b.playerStr then
            local players = splitPlayers(b.playerStr)
            if #players > 0 then
                local name = b.name or tostring(encID)
                return { encounterID = encID, difficulty = difficulty, name = name,
                         baseName = name, players = players }
            end
        end
    end
    return nil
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
-- list on disable and never rebuild it on re-enable — the list would only come back on the
-- next paste or reload.
function WU.SyncBossesToSavedText()
    local text = (KART_Settings and KART_Settings.wuImportText) or ""
    if text == WU.lastImportedText then return end

    WU.bosses = {}
    WU.lastImportedText = nil
    if text ~= "" then WU.ParseImport(text) end
    if WU.RefreshBossList then WU.RefreshBossList() end
end

function WU.ResetBosses()
    WU.bosses = {}
    WU.lastImportedText = nil -- cleared list: allow re-importing the same text again
    -- Also drop the saved import text, otherwise the login/profile-switch auto-parse in
    -- KART.SyncSettingsToUI re-creates the whole list from it and the reset silently undoes itself
    -- on the next /reload (lastImportedText is a runtime field and never survives a session).
    KART_Settings.wuImportText = ""
    WU.activeBossIdx = nil
    if WU.ImportEditBox then WU.ImportEditBox:SetText("") end
    if WU.RefreshBossList then WU.RefreshBossList() end
    if KART.RefreshStatusStrip then KART.RefreshStatusStrip() end
end
