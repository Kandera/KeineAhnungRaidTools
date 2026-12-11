local addonName, KART = ...
local KASC = LibStub("KASC-1.0")
local KAUtil = LibStub("KAUtil-1.0")

-- Neighbor versions, the update nag, and the retry for HELLOs that never arrived.
-- RaidSim loads this file because those clients never load Core.lua.

-- True only when semver `ver` is strictly OLDER than `current` -- so a peer on a NEWER build is not
-- mislabeled "outdated". Lenient about a missing part: a two-part "3.2" or a build suffix still
-- yields usable numbers instead of failing the match outright and collapsing every field to 0.
--
-- Shared rather than per-file: the council panel's outdated marker and the Loot Council's protocol
-- check must agree on what "older" means, and two copies of a comparison quietly drift.
function KART.IsOlderVersion(ver, current)
    local a1, a2, a3 = tostring(ver):match("(%d+)%.?(%d*)%.?(%d*)")
    local b1, b2, b3 = tostring(current):match("(%d+)%.?(%d*)%.?(%d*)")
    a1, a2, a3 = tonumber(a1) or 0, tonumber(a2) or 0, tonumber(a3) or 0
    b1, b2, b3 = tonumber(b1) or 0, tonumber(b2) or 0, tonumber(b3) or 0
    if a1 ~= b1 then return a1 < b1 end
    if a2 ~= b2 then return a2 < b2 end
    return a3 < b3
end

-- ==========================================================================
--  Neighbor-addon versions (RC / NSRT / wowutils)
-- ==========================================================================
-- Carried on KA_HELLO as extra name=version entries, but only for addons that are actually
-- loaded here. Absence on the wire is "not installed", not "outdated". Comparison is always
-- against OUR local versions — the same baseline the raid-lead nag broadcasts.
KART.NEIGHBOR_ADDONS = {
    { name = "RCLootCouncil",        folder = "RCLootCouncil" },
    { name = "NorthernSkyRaidTools", folder = "NorthernSkyRaidTools" },
    { name = "wowutils",             folder = "wowutils" },
}
-- Forever has no RCLootCouncil. Leaving it in the list makes the advanced
-- buff check and the version nag ask for an addon that client does not use.
if KART.IS_FOREVER then
    for i = #KART.NEIGHBOR_ADDONS, 1, -1 do
        local name = KART.NEIGHBOR_ADDONS[i].name
        if name == "RCLootCouncil" or name == "NorthernSkyRaidTools" then
            table.remove(KART.NEIGHBOR_ADDONS, i)
        end
    end
end

local ADDON_DISPLAY = {
    KART = "KART",
    RCLootCouncil = "RCLootCouncil",
    NorthernSkyRaidTools = "NSRT",
    wowutils = "WowUtils",
}

function KART.AddonDisplayName(name)
    return ADDON_DISPLAY[name] or name
end

-- HELLO versions may only be [%w%.%-_]. Take the legal prefix so a toc "1.0.6 (beta)" still
-- announces, and so NSRT's git-describe (already legal) is kept whole.
function KART.SanitizeWireVersion(ver)
    if type(ver) ~= "string" then return nil end
    local s = ver:match("^[%w%.%-_]+")
    if not s or s == "" then return nil end
    return s
end

function KART.NeighborVersion(folder)
    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(folder)) then return nil end
    local ver = C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(folder, "Version")
    return KART.SanitizeWireVersion(ver)
end

function KART.RegisterNeighborAddons()
    for _, addon in ipairs(KART.NEIGHBOR_ADDONS) do
        local ver = KART.NeighborVersion(addon.folder)
        if ver then KASC:RegisterAddon(addon.name, ver) end
    end
end

function KART.LocalAddonVersions()
    local t = { KART = KART.Version }
    for _, addon in ipairs(KART.NEIGHBOR_ADDONS) do
        local v = KART.NeighborVersion(addon.folder)
        if v then t[addon.name] = v end
    end
    return t
end

-- theirs: peer's version or nil. mine: our version or nil. hasHello: we have their KA_HELLO.
function KART.AddonCellStatus(theirs, mine, hasHello)
    if not hasHello then return "unknown" end
    if not theirs then return "missing" end
    if mine and KART.IsOlderVersion(theirs, mine) then return "old" end
    return "ok"
end

function KART.OutdatedAgainst(localVers, leadVers)
    if type(localVers) ~= "table" or type(leadVers) ~= "table" then return {} end
    local function leadVer(name)
        local e = leadVers[name]
        if type(e) == "table" then return e.version end
        if type(e) == "string" then return e end
    end
    local out = {}
    local function maybe(name)
        local mine, theirs = localVers[name], leadVer(name)
        if mine and theirs and KART.IsOlderVersion(mine, theirs) then
            out[#out + 1] = { name = name, have = mine, latest = theirs }
        end
    end
    maybe("KART")
    for _, addon in ipairs(KART.NEIGHBOR_ADDONS) do maybe(addon.name) end
    return out
end

KART.Version = KART.Version or (C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(addonName, "Version")) or "0.0.0"
KASC:RegisterAddon("KART", KART.Version)
KART.RegisterNeighborAddons()

-- Peer version bookkeeping used to live in Core.lua. It lives here so a RaidSim client — which
-- never loads Core — still records neighbor versions from HELLO and still warns once.
--
-- Guarded: RaidSim loads this file into every client env, which still sees the leftover KASC
-- from the last client, and RegisterMessage refuses a second handler for the same token.
local function RegisterAddonVersionHandlers()
    if KASC._kartAddonVersionHandlers then return end
    KASC._kartAddonVersionHandlers = true
KASC:OnPeer(function(shortName, _, peers, solicited) -- luacheck: ignore 561
    if type(peers) ~= "table" or not shortName then return end
    local kart = peers.KART
    if kart then
        KART.PlayerVersions = KART.PlayerVersions or {}
        KART.PlayerVersions[shortName] = kart.version

        if not KART.UpdateWarned and kart.version ~= KART.Version then
            -- Lenient parse: a 2-part version ("2.9") or a trailing build suffix still yields
            -- usable numbers instead of failing the match outright and collapsing to 0.0.0.
            local nMaj, nMin, nPat = kart.version:match("(%d+)%.?(%d*)%.?(%d*)")
            local oMaj, oMin, oPat = tostring(KART.Version or ""):match("(%d+)%.?(%d*)%.?(%d*)")
            nMaj, nMin, nPat = tonumber(nMaj) or 0, tonumber(nMin) or 0, tonumber(nPat) or 0
            oMaj, oMin, oPat = tonumber(oMaj) or 0, tonumber(oMin) or 0, tonumber(oPat) or 0
            -- Sanity clamp before trusting the number: no handler authenticates a sender, so
            -- anyone can claim a huge version, and UpdateWarned latches after the first print --
            -- one bogus claim would suppress the real warning for the whole session. A genuine
            -- release never jumps more than a major ahead.
            local plausible = nMaj <= oMaj + 1
            if plausible and (nMaj > oMaj
                or (nMaj == oMaj and nMin > oMin)
                or (nMaj == oMaj and nMin == oMin and nPat > oPat)) then
                KART.UpdateWarned = true
                print(string.format(KART.L.UPDATE_AVAILABLE, kart.version, KART.Version))
            end
        end
    end

    KART.PlayerAddonVersions = KART.PlayerAddonVersions or {}
    local bag = {}
    if kart then bag.KART = kart.version end
    for _, addon in ipairs(KART.NEIGHBOR_ADDONS) do
        local p = peers[addon.name]
        if p and p.version then bag[addon.name] = p.version end
    end
    if kart or next(bag) then KART.PlayerAddonVersions[shortName] = bag end

    -- Neighbors are not spoof-clamped: NSRT's major is the game version and jumps 11 → 12 for real.
    KART.UpdateWarnedAddons = KART.UpdateWarnedAddons or {}
    for _, addon in ipairs(KART.NEIGHBOR_ADDONS) do
        local p = peers[addon.name]
        local mine = KART.NeighborVersion(addon.folder)
        if mine and p and p.version and not KART.UpdateWarnedAddons[addon.name]
            and KART.IsOlderVersion(mine, p.version) then
            KART.UpdateWarnedAddons[addon.name] = true
            print(string.format(KART.L.UPDATE_AVAILABLE_ADDON, KART.AddonDisplayName(addon.name), p.version, mine))
        end
    end

    if KART.VersionCheckActive and solicited and kart then
        print(string.format(KART.L.VERSION_CHECK_RES, shortName, kart.version))
    end

    if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() and KART.UpdateBuffCheckThrottled then
        KART.UpdateBuffCheckThrottled()
    end
end)
end
RegisterAddonVersionHandlers()

function KART.SenderIsGroupLeader(ctx)
    if not (ctx and ctx.shortName) then return false end
    for unit in KAUtil.EachGroupUnit() do
        local name = UnitName(unit)
        local short = name and name:match("([^%-]+)")
        if short == ctx.shortName then return KART.UnitLeads(unit) end
    end
    return false
end

function KART.ShowAddonUpdatePopup(entries)
    if not entries or #entries == 0 then return end
    local L = KART.L
    local title = (L and L.ADDON_UPDATE_TITLE) or "Update addons"
    local f = KART.addonUpdatePopup
    if not f then
        f = CreateFrame("Frame", "KART_AddonUpdatePopup", UIParent, "BackdropTemplate")
        f:SetSize(360, 140)
        f:SetPoint("CENTER")
        KART.UI:RegisterStrataFrame(f, true)
        KART.UI:ApplyPopupArtwork(f)
        KART.UI:ApplyPopupChrome(f, { title = title })
        KART.UI:AddShowFade(f)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetClampedToScreen(true)
        f:SetScript("OnDragStart", function(self)
            self:StartMoving()
            if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
        end)
        f:SetScript("OnDragStop", function(self)
            if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
            self:StopMovingOrSizing()
        end)
        KART.RegisterEscapeFrame(f)
        f.lines = {}
        KART.addonUpdatePopup = f
    else
        f.title:SetText(title)
    end
    local y = -48
    for i, e in ipairs(entries) do
        local fs = f.lines[i]
        if not fs then
            fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            f.lines[i] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", 20, y)
        fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, y)
        fs:SetJustifyH("LEFT")
        fs:SetText(string.format(KART.L.ADDON_UPDATE_LINE, KART.AddonDisplayName(e.name)))
        fs:Show()
        y = y - 22
    end
    for i = #entries + 1, #f.lines do f.lines[i]:Hide() end
    f:SetHeight(math.max(120, 80 + #entries * 22))
    f:Show()
end

function KART.BroadcastAddonNag()
    local L = KART.L
    if not IsInGroup() then
        print((L and L.ADDON_NAG_NOT_GROUP) or "KART: You must be in a group to send the addon update reminder.")
        return
    end
    if not KART.UnitLeads("player") then
        print((L and L.ADDON_NAG_NOT_LEAD) or "KART: Only the raid leader can send the addon update reminder.")
        return
    end
    KART.RegisterNeighborAddons()
    KASC:Send("ADDON_NAG:" .. KASC.SerializeHello(), nil, nil, { prio = "BULK" })
end

if not KASC._kartAddonNag then
    KASC._kartAddonNag = true
    KASC:RegisterMessage("ADDON_NAG", { payload = true, group = true }, function(payload, ctx)
        if not KART.SenderIsGroupLeader(ctx) then return end
        local outdated = KART.OutdatedAgainst(KART.LocalAddonVersions(), KASC.ParseHello(payload))
        if #outdated > 0 then KART.ShowAddonUpdatePopup(outdated) end
    end)
end

-- ==========================================================================
--  B120: asking again for the handshakes that never arrived
-- ==========================================================================
--
-- KART asks the raid to introduce itself exactly once, when the group channel changes (Core.lua's
-- roster handler) -- which is during raid formation, the single noisiest minute of the evening. Every
-- client is doing the same thing, every answer goes out in the same instant, and whatever Blizzard's
-- rate limiter drops is gone for good: nothing asks again. The result is a council panel that marks
-- half the raid as not running KART while they plainly are, all evening, until somebody types
-- /kart v by hand -- which is exactly what happened on 2026-08-03 and exactly what cleared it.
--
-- So ask again, but only about the people we are actually missing, and only ever about them: once the
-- table is complete this costs nothing at all, which is what makes it safe to hang on an event that
-- fires all evening.
local HELLO_WHISPER_MAX = 5

-- Deliberately two shapes, because the two situations are not the same one:
--   * a whole raid unknown -- formation, or our own reload -- is one broadcast. Whispering 24 people
--     individually there would be the very burst this is trying to survive.
--   * a handful unknown -- the ordinary mid-evening loss -- is a whisper each. Nobody else is asked
--     to answer, and no other client has to hear about it.
function KART.RequestMissingHellos()
    if not IsInGroup() then return end
    local missing = {}
    for unit in KAUtil.EachGroupUnit() do
        -- Never ourselves: we do not process our own broadcast, so PlayerVersions has no entry for us
        -- by design and asking would produce one request per roster change, forever.
        if not UnitIsUnit(unit, "player") then
            local name, realm = UnitName(unit)
            local short = name and name:match("([^%-]+)")
            if short and not (KART.PlayerVersions and KART.PlayerVersions[short]) then
                missing[#missing + 1] = (realm and realm ~= "") and (name .. "-" .. realm) or name
            end
        end
    end
    if #missing == 0 then return end
    if #missing > HELLO_WHISPER_MAX then
        KASC:RequestHello()
        return
    end
    for _, full in ipairs(missing) do KASC:RequestHello("WHISPER", full) end
end

-- GROUP_ROSTER_UPDATE fires in bursts while a raid fills up, and the answer cannot change between two
-- firings in the same second. Same leading-edge throttle as KART.HandleAutoPromoteThrottled, with a
-- window long enough that a raid forming asks once rather than once per arrival.
local missingHellosThrottled = false
function KART.RequestMissingHellosThrottled()
    if missingHellosThrottled then return end
    missingHellosThrottled = true
    C_Timer.After(15, function()
        missingHellosThrottled = false
        KART.RequestMissingHellos()
    end)
end
