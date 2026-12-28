local addonName, KART = ...
local KASC = LibStub("KASC-1.0")
local KAUtil = LibStub("KAUtil-1.0")
local KAUI = LibStub("KAUI-1.0")
KART.BT = KART.BT or {}
local BT = KART.BT

local MAX_IMAGE_SIDE = 400

function BT.ParsePayload(payload)
    if type(payload) ~= "string" then return nil, 0 end
    local secStr, imgStr = payload:match("^(%d+):(.+)$")
    if secStr then
        local seconds = tonumber(secStr)
        local img = (imgStr == "1") and 1 or 0
        return seconds, img
    end
    secStr = payload:match("^(%d+)$")
    if not secStr then return nil, 0 end
    return tonumber(secStr), 0
end

function BT.FormatStatus(seconds, now)
    seconds = tonumber(seconds) or 0
    now = now or time()
    local minutes = math.floor(seconds / 60)
    return string.format(KART.L.BREAK_STATUS, minutes, date("%H:%M", now + seconds))
end

function BT.ContainSize(contentW, contentH, maxSide)
    maxSide = maxSide or MAX_IMAGE_SIDE
    contentW = tonumber(contentW) or 0
    contentH = tonumber(contentH) or 0
    if contentW <= 0 or contentH <= 0 then return maxSide, maxSide end
    local scale = maxSide / math.max(contentW, contentH)
    if scale > 1 then scale = 1 end
    return math.floor(contentW * scale + 0.5), math.floor(contentH * scale + 0.5)
end

function BT.ShouldRegisterSlash()
    -- WoW Forever has its own command, /kartbreak, which no boss mod claims, so KART keeps it
    -- even if BigWigs or DBM show up there later. Retail shares /break with them and steps aside.
    if KART.IS_FOREVER then return true end
    return BigWigsLoader == nil and DBM == nil
end

-- contentW/H are the unpadded pixels; texW/H are the PNG size (power of two).
BT.POOL = {
    { file = "1.png", contentW = 776, contentH = 960, texW = 1024, texH = 1024 },
    { file = "2.png", contentW = 1024, contentH = 1024, texW = 1024, texH = 1024 },
    { file = "3.png", contentW = 1024, contentH = 1024, texW = 1024, texH = 1024 },
    { file = "4.png", contentW = 825, contentH = 1024, texW = 1024, texH = 1024 },
    { file = "5.png", contentW = 1024, contentH = 1024, texW = 1024, texH = 1024 },
    { file = "6.png", contentW = 1024, contentH = 1024, texW = 1024, texH = 1024 },
    { file = "7.png", contentW = 1024, contentH = 576, texW = 1024, texH = 1024 },
    { file = "8.png", contentW = 1024, contentH = 1024, texW = 1024, texH = 1024 },
    { file = "9.png", contentW = 1024, contentH = 1024, texW = 1024, texH = 1024 },
}

local function MediaBreak(file)
    return "Interface\\AddOns\\" .. addonName .. "\\media\\break\\" .. file
end

function BT.PickImage()
    local n = BT.POOL and #BT.POOL or 0
    if n == 0 then return nil end
    -- WoW does not provide math.randomseed; calling it errors the break start.
    -- The client seeds math.random itself, and each start draws again.
    return BT.POOL[math.random(1, n)]
end

local BAR_HEIGHT = 28
local FRAME_WIDTH = 280

local function clearCloseTimer()
    local t = BT.closeAt
    if not t then return end
    if t.Cancel then t:Cancel() end
    t.fn = function() end
    BT.closeAt = nil
end

-- RAID_WARNING is the kit the swap line already uses. The countdown-finished kit is not
-- in this client's stub and may be missing on Forever, so the break does not depend on it.
local function PlayBreakEnd()
    local kit = SOUNDKIT
    local id = (kit and kit.RAID_WARNING) or 8959
    if type(PlaySound) ~= "function" then return end
    pcall(PlaySound, id)
end

-- ended is true only for the timer. Cancel, a pull, BRK:0, and a boss-mod stop stay silent.
local function finishBreak(ended)
    clearCloseTimer()
    if KART_Settings then KART_Settings.breakEndsAt = nil end
    BT.endsAt = nil
    BT.wantPictures = false
    if ended then PlayBreakEnd() end
    if BT.frame then BT.frame:Hide() end
end

-- breakEndsAt is server time, next to breakWindowPos. A reload reads it back.
-- A picture choice is not stored. The restored window comes back as text.
local function rememberEnd(seconds)
    local endsAt
    if type(GetServerTime) == "function" then
        local now = GetServerTime()
        if type(now) == "number" then endsAt = now + seconds end
    end
    BT.endsAt = endsAt
    if KART_Settings then KART_Settings.breakEndsAt = endsAt end
end

local function restorePosition(f)
    f:ClearAllPoints()
    local pos = KART_Settings and KART_Settings.breakWindowPos
    if pos and KAUI.IsSavedPosOnScreen(pos.x, pos.y) then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        f:SetPoint("CENTER")
    end
end

local function savePosition(f)
    if not KART_Settings then return end
    local x, y = f:GetLeft(), f:GetTop()
    if type(x) ~= "number" or type(y) ~= "number" then return end
    KART_Settings.breakWindowPos = { x = x, y = y }
end

local function applyMinimize()
    if BT.image then
        if BT.minimized then BT.image:Hide() else BT.image:Show() end
    end
    if BT.imageHolder then
        if BT.minimized then BT.imageHolder:Hide() else BT.imageHolder:Show() end
    end
    BT.ApplyLayout()
end

function BT.ApplyLayout()
    local f = BT.frame
    if not f then return end
    local barH = BAR_HEIGHT
    local pad = 8
    local imgW, imgH = 0, 0
    if BT.wantPictures and not BT.minimized then
        local pool = BT.POOL or {}
        local n = #pool
        if n > 0 and BT.image then
            local entry = BT.currentImage or BT.PickImage()
            local failed = {}
            local loadedEntry = nil
            local tryEntry = entry
            local attempts = 0
            while tryEntry and attempts < n do
                attempts = attempts + 1
                failed[tryEntry.file] = true
                local tex = BT.image:SetTexture(MediaBreak(tryEntry.file))
                -- false is the missing-file answer. nil with GetTexture still
                -- empty is a live client that has not bound the file yet;
                -- requiring GetTexture hid the picture on every client that
                -- had not already shown that file.
                if tex ~= false then
                    loadedEntry = tryEntry
                    break
                end
                tryEntry = nil
                for i = 1, n do
                    local candidate = pool[i]
                    if candidate and not failed[candidate.file] then
                        tryEntry = candidate
                        break
                    end
                end
            end
            if loadedEntry then
                BT.currentImage = loadedEntry
                imgW, imgH = BT.ContainSize(loadedEntry.contentW, loadedEntry.contentH, MAX_IMAGE_SIDE)
                BT.image:ClearAllPoints()
                BT.image:SetPoint("TOP", f, "TOP", 0, -(barH + pad))
                BT.image:SetSize(imgW, imgH)
                local u = loadedEntry.contentW / loadedEntry.texW
                local v = loadedEntry.contentH / loadedEntry.texH
                BT.image:SetTexCoord(0, u, 0, v)
                BT.image:Show()
            else
                BT.currentImage = nil
                imgW, imgH = 0, 0
                BT.image:SetTexture(nil)
                BT.image:Hide()
            end
        elseif BT.image then
            BT.image:SetTexture(nil)
            BT.image:Hide()
        end
    elseif BT.image then
        BT.image:Hide()
    end
    local width = math.max(FRAME_WIDTH, imgW + pad * 2)
    local height = barH + (imgH > 0 and (imgH + pad * 2) or 0)
    f:SetSize(width, height)
end

function BT.EnsureFrame()
    if BT.frame then return BT.frame end
    local f = CreateFrame("Frame", "KART_BreakFrame", UIParent, "BackdropTemplate")
    BT.frame = f
    if KART.UI and KART.UI.RegisterStrataFrame then
        KART.UI:RegisterStrataFrame(f, true)
    else
        f:SetFrameStrata("DIALOG")
    end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetClampedToScreen(true)
    f:SetToplevel(true)
    if KART.UI and KART.UI.SetPixelBackdrop then
        KART.UI:SetPixelBackdrop(f, {
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        f:SetBackdropColor(0.06, 0.07, 0.08, 0.96)
        f:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
        if KART.UI.ApplyPopupArtwork then
            KART.UI:ApplyPopupArtwork(f)
        end
    else
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        f:SetBackdropColor(0.06, 0.07, 0.08, 0.96)
        f:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    end

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(BAR_HEIGHT)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    local function onDragStart(self)
        f:StartMoving()
        if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self, nil, f) end
    end
    local function onDragStop(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        f:StopMovingOrSizing()
        savePosition(f)
    end
    f:SetScript("OnDragStart", onDragStart)
    f:SetScript("OnDragStop", onDragStop)
    bar:SetScript("OnDragStart", onDragStart)
    bar:SetScript("OnDragStop", onDragStop)

    local closeBtn = CreateFrame("Button", nil, bar)
    closeBtn:SetSize(20, 20)
    closeBtn:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    local closeText = closeBtn:CreateFontString(nil, "OVERLAY")
    closeText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    closeText:SetPoint("CENTER")
    closeText:SetText("×")
    closeBtn:SetScript("OnClick", function() BT.OnCancel() end)

    local minBtn = CreateFrame("Button", nil, bar)
    minBtn:SetSize(20, 20)
    minBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    local minText = minBtn:CreateFontString(nil, "OVERLAY")
    minText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    minText:SetPoint("CENTER")
    minText:SetText("_")
    minBtn:SetScript("OnClick", function()
        BT.minimized = not BT.minimized
        applyMinimize()
    end)

    BT.statusText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    BT.statusText:SetPoint("LEFT", bar, "LEFT", 8, 0)
    BT.statusText:SetPoint("RIGHT", minBtn, "LEFT", -6, 0)
    BT.statusText:SetJustifyH("LEFT")

    BT.image = f:CreateTexture(nil, "ARTWORK")
    BT.image:Hide()

    BT.imageHolder = CreateFrame("Frame", nil, f)
    BT.imageHolder:SetPoint("TOPLEFT", bar, "BOTTOMLEFT")
    BT.imageHolder:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT")
    BT.imageHolder:SetHeight(0)

    BT.ApplyLayout()
    f:Hide()
    return f
end

function BT.OnStart(seconds, showImages)
    seconds = tonumber(seconds)
    if not seconds or seconds < 0 then return end
    if seconds == 0 then return BT.OnCancel() end
    if seconds > 3600 then return end
    BT.EnsureFrame()
    -- A later text-only start must not hide a picture already shown from BRK:1.
    -- A picture start drops the old file so this client rolls again. The message
    -- carries only the flag; every client draws its own file from the pool.
    local incomingPictures = showImages == true or showImages == 1
    if incomingPictures then
        BT.wantPictures = true
        BT.currentImage = nil
    elseif not (BT.frame:IsShown() and BT.wantPictures) then
        BT.wantPictures = false
        BT.currentImage = nil
    end
    BT.minimized = false
    applyMinimize()
    BT.ApplyLayout()
    restorePosition(BT.frame)
    BT.statusText:SetText(BT.FormatStatus(seconds, time()))
    BT.frame:Show()
    clearCloseTimer()
    rememberEnd(seconds)
    BT.closeAt = C_Timer.NewTimer(seconds, function() finishBreak(true) end)
end

function BT.OnCancel()
    finishBreak(false)
end

function BT.Restore()
    local settings = KART_Settings
    local ends = settings and settings.breakEndsAt
    if type(ends) ~= "number" then
        if settings then settings.breakEndsAt = nil end
        return
    end
    local now = (type(GetServerTime) == "function" and GetServerTime()) or 0
    if type(now) ~= "number" then return end
    local left = ends - now
    if left <= 0 or left > 3600 then
        settings.breakEndsAt = nil
        return
    end
    -- Same end already on screen: do not roll a new picture or restart the clock.
    if BT.frame and BT.frame:IsShown() and BT.endsAt == ends then return end
    -- OnStart stores now + left, which is the same end. Both copies come from that one call.
    BT.OnStart(left, BT.wantPictures)
end

function BT.SendBreak(seconds, showImages)
    local flag = (showImages == true or showImages == 1) and 1 or 0
    if IsInGroup() then
        KASC:Send("BRK:" .. tostring(seconds) .. ":" .. tostring(flag), nil, nil, { prio = "ALERT", guaranteed = true })
    end
    BT.OnStart(seconds, flag)
end

function BT.SenderMayControl(ctx)
    if not ctx or not ctx.sender then return false end
    if not KAUtil or not KAUtil.IsFullNameInGroup then return false end

    local function unitMayControl(unit)
        return KART.UnitLeads(unit) or KART.UnitAssists(unit)
    end

    if not KAUtil.IsFullNameInGroup(ctx.sender) then
        if not KAUtil.IsSelfFullName or not KAUtil.IsSelfFullName(ctx.sender) then
            return false
        end
        return unitMayControl("player")
    end

    local senderShort = ctx.shortName or ctx.sender:match("^([^%-]+)")
    if not senderShort then return false end

    local senderRealmRaw = ctx.sender:match("-(.+)$")
    local ownRealm = KAUtil.CanonRealm(GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName())
    local wantSenderRealm = KAUtil.CanonRealm(senderRealmRaw)
    if wantSenderRealm == "" then wantSenderRealm = ownRealm end

    for unit in KAUtil.EachGroupUnit() do
        local name, realm = UnitName(unit)
        if name and KAUtil.CaseFold(name) == KAUtil.CaseFold(senderShort) then
            local unitRealm = KAUtil.CanonRealm(realm)
            if unitRealm == "" then unitRealm = ownRealm end
            if not senderRealmRaw or senderRealmRaw == "" or unitRealm == wantSenderRealm then
                return unitMayControl(unit)
            end
        end
    end
    return false
end

KASC:RegisterMessage("BRK", { payload = true, group = true }, function(payload, ctx)
    if not BT.SenderMayControl(ctx) then return end
    local seconds, img = BT.ParsePayload(payload)
    if seconds == nil then return end
    if seconds == 0 then BT.OnCancel() return end
    BT.OnStart(seconds, img)
end)

-- Break pictures stay on Settings, under the addon-version card. The loot
-- card lives on the Loot tab and is not this card's anchor.
function BT.PlaceSettingsCard()
    local card = BT.SettingsCard
    if not card then return end
    card:ClearAllPoints()
    local above = KART.AddonVersionCard
    if above then
        card:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -20)
    elseif KART.SettingsPanel then
        card:SetPoint("TOPLEFT", KART.SettingsPanel, "TOPLEFT", 20, -12)
    end
end

if KART.SettingsPanel and KART.UI and KART.UI.CreateCard then
    local card = KART.UI:CreateCard(KART.SettingsPanel)
    BT.SettingsCard = card
    card:SetSize(500, 72)
    BT.PlaceSettingsCard()
    KART.CbBreakShowImages = KART.UI:CreateSettingsCheckbox(card, {
        name = "KART_BreakShowImages",
        labelKey = "SET_BREAK_IMAGES",
        store = KART.SettingsStore,
        key = "breakShowImages",
        y = -20,
        tooltipKey = "DESC_BREAK_IMAGES",
    })
    KART.CbBreakShowImages.text:SetWidth(430)
    KART.CbBreakShowImages.text:SetJustifyH("LEFT")
    KART.UI:FlowCard(card)
end

function BT.SyncWidgets()
    local settingsMap = {}
    if KART.CbBreakShowImages then settingsMap[KART.CbBreakShowImages] = "breakShowImages" end
    KART.ApplySettingsMap(settingsMap)
end

-- Live BigWigsLoader.SendMessage prepends the event name, so varargs are
-- (event, plugin, seconds, nick). Older or test callers may omit the event
-- or the plugin; the first number is always seconds, and nick follows it.
local function parseStartBreakArgs(...)
    local n = select("#", ...)
    for i = 1, n do
        local v = select(i, ...)
        if type(v) == "number" then
            local nick = select(i + 1, ...)
            if type(nick) ~= "string" then nick = nil end
            return v, nick
        end
    end
end

function BT.OnBossModStart(seconds, nick)
    seconds = tonumber(seconds)
    if not seconds then return end
    local starter
    if type(nick) == "string" then
        local me = UnitName("player")
        starter = nick == me or (UnitIsUnit and UnitIsUnit(nick, "player"))
    else
        -- DBM has no nick: only lead, assist, or solo may send BRK.
        starter = (not IsInGroup()) or KART.UnitLeads("player") or KART.UnitAssists("player")
    end
    local show = starter and KART_Settings and KART_Settings.breakShowImages
    if starter then
        -- SendBreak already OnStarts (and OnStart(0) cancels).
        BT.SendBreak(seconds, show)
        return
    end
    BT.OnStart(seconds, 0)
end

function BT.HookBossMods()
    if not BT.ShouldRegisterSlash() then
        SLASH_KARTBREAK1 = nil
        if SlashCmdList then SlashCmdList.KARTBREAK = nil end
    end
    if BigWigsLoader and BigWigsLoader.RegisterMessage then
        BigWigsLoader.RegisterMessage(BT, "BigWigs_StartBreak", function(...)
            local seconds, nick = parseStartBreakArgs(...)
            BT.OnBossModStart(seconds, nick)
        end)
        BigWigsLoader.RegisterMessage(BT, "BigWigs_StopBreak", function()
            BT.OnCancel()
        end)
        return
    end
    if DBM and DBM.RegisterCallback then
        if BT.hookedDBM then return end
        local breakTimerIds = {}
        local function onBegin(...)
            local a1, a2, a3, a4, a5, a6 = ...
            local timerId, duration, timerType
            if a1 == "DBM_TimerBegin" or a1 == "DBM_TimerStart" then
                timerId, duration, timerType = a2, a4, a6
            else
                timerId, duration, timerType = a1, a3, a5
            end
            if timerType ~= "break" then return end
            duration = tonumber(duration)
            if not duration then return end
            if duration == 0 then
                if timerId then breakTimerIds[timerId] = nil end
                BT.OnBossModStart(0, nil)
                return
            end
            if timerId and breakTimerIds[timerId] then return end
            if timerId then breakTimerIds[timerId] = true end
            BT.OnBossModStart(duration, nil)
        end
        DBM:RegisterCallback("DBM_TimerBegin", onBegin)
        DBM:RegisterCallback("DBM_TimerStart", onBegin)
        DBM:RegisterCallback("DBM_TimerStop", function(event, timerId)
            if event ~= "DBM_TimerStop" then timerId = event end
            if timerId and breakTimerIds[timerId] then
                breakTimerIds[timerId] = nil
                BT.OnCancel()
            end
        end)
        BT.hookedDBM = true
    end
end

function BT.TryRegisterSlash()
    if not BT.ShouldRegisterSlash() then return false end
    SLASH_KARTBREAK1 = KART.IS_FOREVER and "/kartbreak" or "/break"
    -- Never assign the global SlashCmdList itself, not even to its own value: that taints the
    -- variable, and every Blizzard slash command read through it afterwards (/tm from a macro)
    -- is blamed on KART as ADDON_ACTION_FORBIDDEN. Writing a field into it is fine.
    SlashCmdList.KARTBREAK = function(input)
        local inEncounter = C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress
        if inEncounter and inEncounter() then
            print(KART.L.BREAK_ENCOUNTER)
            return
        end
        if IsInGroup() and not (KART.UnitLeads("player") or KART.UnitAssists("player")) then
            return
        end
        local minutes = tonumber(input)
        if not minutes or minutes < 0 or minutes > 60 or (minutes > 0 and minutes < 1) then
            print(KART.IS_FOREVER and KART.L.BREAK_WRONG_FORMAT_FOREVER or KART.L.BREAK_WRONG_FORMAT)
            return
        end
        minutes = math.floor(minutes)
        local seconds = minutes * 60
        local show = KART_Settings and KART_Settings.breakShowImages
        BT.SendBreak(seconds, show)
    end
    return true
end

BT.HookBossMods()
BT.TryRegisterSlash()

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
-- HookBossMods stays a direct call from the late ADDON_LOADED branch, and the call above.
if KART.RegisterModule then
    KART.RegisterModule("breaktimer", {
        SyncWidgets = BT.SyncWidgets,
    })
end

-- The pull event reaches the whole group. Close here. Do not send BRK.
-- Forever may not know the name. RegisterEvent on an unknown name errors, same as
-- Core.lua for CHALLENGE_MODE_START. ADDON_LOADED and PLAYER_ENTERING_WORLD are old.
local pullWatch = CreateFrame("Frame")
pullWatch._kartBreakPull = true
pullWatch:SetScript("OnEvent", function(_, event, name)
    if event == "START_PLAYER_COUNTDOWN" then
        BT.OnCancel()
    elseif event == "ADDON_LOADED" then
        if name == addonName then BT.Restore() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        BT.Restore()
    end
end)
pcall(pullWatch.RegisterEvent, pullWatch, "START_PLAYER_COUNTDOWN")
pullWatch:RegisterEvent("ADDON_LOADED")
pullWatch:RegisterEvent("PLAYER_ENTERING_WORLD")

