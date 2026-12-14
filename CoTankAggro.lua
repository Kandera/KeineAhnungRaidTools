local addonName, KART = ...
KART.CT = KART.CT or {}
local CT = KART.CT

-- "No Aggro" for the Co-Tank module. The text blinks on a child FontString.
-- The parent frame owns visibility, so the blink never fights Show or Hide.
-- During a raid fight the threat boolean is a secret value: issecretvalue
-- first, then any comparison. A secret goes only to SetAlphaFromBoolean
-- (tanking = hidden, not tanking = visible). issecretvalue is absent on Forever.

local AGGRO_DEFAULTS = {
    enabled = false,
    fontSize = 32,
    point = "CENTER", relativePoint = "CENTER", x = 0, y = 260,
}

local AGGRO_EVENTS = {
    "UNIT_THREAT_SITUATION_UPDATE",
    -- Threat on the current target can change without a target change.
    "UNIT_THREAT_LIST_UPDATE",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
}

local function AggroCfg()
    local s = KART_Settings
    local ct = s and s.ct
    local aggro = ct and ct.aggro
    if type(aggro) ~= "table" then return nil end
    return aggro
end

local function AggroOpt(key)
    local aggro = AggroCfg()
    if aggro and aggro[key] ~= nil then return aggro[key] end
    return AGGRO_DEFAULTS[key]
end

-- The module switch and this one. A missing flag means off.
local function AggroSwitchOn()
    local s = KART_Settings
    if not s or s.ctModuleEnabled ~= true then return false end
    return AggroOpt("enabled") == true
end

local function AggroFontSize()
    local size = tonumber(AggroOpt("fontSize")) or AGGRO_DEFAULTS.fontSize
    if size < 16 then size = 16 end
    if size > 64 then size = 64 end
    return math.floor(size)
end

local function AggroFontPath()
    if CT.ContentFontPath then return CT.ContentFontPath() end
    return "Fonts\\FRIZQT__.TTF"
end

local function AggroLabel()
    local L = KART.L
    local text = L and L.CT_AGGRO_TEXT
    if type(text) ~= "string" or text == "" then text = "NO AGGRO" end
    return (text:gsub("|", "||"))
end

local function UnregisterAggroEvents()
    local f = CT.aggroEvents
    if not f then return end
    for i = 1, #AGGRO_EVENTS do
        f:UnregisterEvent(AGGRO_EVENTS[i])
    end
end

-- Events stay registered while the switch is on, even when the hint is hidden
-- (a non-tank, or out of combat). The unit payload can itself be secret, so
-- the handler ignores it and refreshes.
local function SyncAggroEvents()
    if not AggroSwitchOn() then
        UnregisterAggroEvents()
        return
    end
    local f = CT.aggroEvents
    if not f then
        f = CreateFrame("Frame")
        f:SetScript("OnEvent", function()
            CT.RefreshAggro()
        end)
        CT.aggroEvents = f
    end
    for i = 1, #AGGRO_EVENTS do
        f:RegisterEvent(AGGRO_EVENTS[i])
    end
end

-- UnitDocumentation does not mark UnitAffectingCombat, UnitExists or
-- UnitCanAttack as secret. IsSecret still runs before `not` and `==`.
-- InCombatLockdown is only the fallback when UnitAffectingCombat is missing.
local function PlayerInCombat()
    if type(UnitAffectingCombat) ~= "function" then
        return InCombatLockdown()
    end
    local fighting = UnitAffectingCombat("player")
    if CT.IsSecret(fighting) then return true end
    return fighting == true or fighting == 1
end

-- No target, or a target the player cannot attack, hides the hint.
-- UnitCanAttack is not a secret API; IsSecret still precedes the comparison.
local function AggroTargetLive()
    local exists = UnitExists("target")
    if CT.IsSecret(exists) or not exists then return false end
    if type(UnitCanAttack) ~= "function" then return false end
    local can = UnitCanAttack("player", "target")
    if CT.IsSecret(can) then return true end
    return can == true
end

-- "edit" is the placement preview. It does not need a tank role or a target.
-- "live" may read threat. Anything else hides.
local function AggroMode()
    if KART.IsEditModeActive and KART.IsEditModeActive() then return "edit" end
    if not CT.IsTankUnit("player") then return "hide" end
    local _, instanceType = IsInInstance()
    if instanceType == "arena" or instanceType == "pvp" then return "hide" end
    if not PlayerInCombat() then return "hide" end
    if not AggroTargetLive() then return "hide" end
    return "live"
end

local function EnsureBlink(text)
    if text.kartBlink then return end
    if not text.CreateAnimationGroup then return end
    local group = text:CreateAnimationGroup()
    if not group or not group.CreateAnimation then return end
    local anim = group:CreateAnimation("Alpha")
    if not anim or not anim.SetFromAlpha then return end
    anim:SetFromAlpha(1)
    anim:SetToAlpha(0.25)
    anim:SetDuration(0.45)
    if group.SetLooping then group:SetLooping("REPEAT") end
    -- Stored before Play. The group lives on the text, never on the parent.
    text.kartBlink = group
    if group.Play then group:Play() end
end

-- Hide does not promise that a looping child animation is still running.
-- Every path that shows the parent restarts the group when it is idle.
local function ReplayBlink(frame)
    local text = frame.text
    local anim = text and text.kartBlink
    if not anim or not anim.IsPlaying then return end
    if not anim:IsPlaying() then anim:Play() end
end

-- GetNumPoints is the anchor count. GetNumPointsSet is the same count under
-- the name the harness grew first. The last anchor is the one a drag just
-- wrote, because SetPoint appends.
local function LastAnchorIndex(frame)
    local n = 0
    if frame.GetNumPointsSet then
        n = frame:GetNumPointsSet() or 0
    end
    if n < 1 and frame.GetNumPoints then
        n = frame:GetNumPoints() or 0
    end
    if n < 1 then n = 1 end
    return n
end

function CT.EnsureAggroFrame()
    local frame = CT.aggroFrame
    if frame and frame.GetWidth then return frame end
    frame = CreateFrame("Frame", "KART_NoAggroHint", UIParent)
    frame:SetSize(160, 44)
    if frame.SetFrameStrata then frame:SetFrameStrata("HIGH") end
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
    local text = frame:CreateFontString(nil, "OVERLAY")
    text:SetPoint("CENTER")
    if text.SetJustifyH then text:SetJustifyH("CENTER") end
    frame.text = text
    EnsureBlink(text)
    -- A FontString has no pixels of its own. Without a region, clicks fall
    -- through to the Edit Mode dim.
    local hit = frame:CreateTexture(nil, "BACKGROUND")
    hit:SetAllPoints(frame)
    if hit.SetColorTexture then hit:SetColorTexture(0, 0, 0, 0.01) end
    frame.hit = hit
    frame:SetScript("OnDragStart", function(self)
        local edit = KART.IsEditModeActive and KART.IsEditModeActive()
        if edit and not InCombatLockdown() then
            self:StartMoving()
            if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
        end
    end)
    frame:SetScript("OnDragStop", function(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        self:StopMovingOrSizing()
        local point, _, relativePoint, xOfs, yOfs = self:GetPoint(LastAnchorIndex(self))
        if not point then return end
        local s = KART_Settings
        if not s then return end
        s.ct = s.ct or {}
        if type(s.ct.aggro) ~= "table" then s.ct.aggro = {} end
        s.ct.aggro.point = point
        s.ct.aggro.relativePoint = relativePoint
        s.ct.aggro.x = xOfs
        s.ct.aggro.y = yOfs
    end)
    frame:Hide()
    CT.aggroFrame = frame
    if KART.RegisterEditModeFrame then
        KART.RegisterEditModeFrame(frame, "EDIT_MODE_LABEL_AGGRO")
    end
    return frame
end

local function StyleAggroHint(frame)
    local text = frame.text
    local size = AggroFontSize()
    if text.SetFont then text:SetFont(AggroFontPath(), size, "OUTLINE") end
    text:SetText(AggroLabel())
    if text.SetTextColor then text:SetTextColor(1, 0.25, 0.2) end
    local width = size * 8
    if text.GetStringWidth then
        width = math.max(size * 4, (text:GetStringWidth() or 0) + 16)
    end
    frame:SetSize(width, size + 12)
    frame:ClearAllPoints()
    frame:SetPoint(
        AggroOpt("point") or "CENTER",
        UIParent,
        AggroOpt("relativePoint") or "CENTER",
        AggroOpt("x") or 0,
        AggroOpt("y") or 0
    )
    local edit = KART.IsEditModeActive and KART.IsEditModeActive()
    frame:EnableMouse(edit and true or false)
    if frame.hit then
        if edit then frame.hit:Show() else frame.hit:Hide() end
    end
    EnsureBlink(text)
end

-- The parameter is how the secret is named. The call site passes the API
-- return straight through, so no executed line assigns it. A secret returns
-- before SetShown. SetAlphaFromBoolean runs before Show, so a tanking secret
-- does not flash on at full alpha.
local function ApplyAggroTanking(frame, isTanking)
    if CT.IsSecret(isTanking) then
        frame:SetAlphaFromBoolean(isTanking, 0, 1)
        frame:Show()
        ReplayBlink(frame)
        return
    end
    -- Hide before restoring alpha. The secret path may have left the frame
    -- shown at alpha 0, and raising alpha first would flash the text.
    frame:SetShown(isTanking == false)
    frame:SetAlpha(1)
    if frame:IsShown() then ReplayBlink(frame) end
end

local function TouchEditChrome()
    if KART.IsEditModeActive and KART.IsEditModeActive() and KART.RefreshEditModeChrome then
        KART.RefreshEditModeChrome()
    end
end

function CT.RefreshAggro()
    SyncAggroEvents()
    if not AggroSwitchOn() then
        if CT.aggroFrame then
            CT.aggroFrame:Hide()
            CT.aggroFrame:SetAlpha(1)
        end
        TouchEditChrome()
        return
    end
    local frame = CT.EnsureAggroFrame()
    StyleAggroHint(frame)
    local mode = AggroMode()
    if mode == "edit" then
        frame:SetAlpha(1)
        frame:Show()
        ReplayBlink(frame)
    elseif mode == "live" then
        if type(UnitDetailedThreatSituation) ~= "function" then
            frame:SetShown(false)
            frame:SetAlpha(1)
        else
            ApplyAggroTanking(frame, UnitDetailedThreatSituation("player", "target"))
        end
    else
        frame:Hide()
        frame:SetAlpha(1)
    end
    TouchEditChrome()
end
