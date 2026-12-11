local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCProbe = KART.LCProbe or {}
local Probe = KART.LCProbe

-- /kart probe. One reading of this client, written when the command runs.
-- Nothing here sends, rolls, or reads KART_Probe at load. A login snapshot
-- stays in this file until the command copies it. Schema 1 is replaced whole.
-- An unknown shape is not migrated. IsInRaid at ADDON_LOADED is the same
-- kind of snapshot: recorded early, copied when the command runs.

local SCHEMA = 1
local loginSnap
local loadSnap
local rosterSnap

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    return pcall(fn, ...)
end

-- The harness answers an unknown method with the frame. A live client has no
-- such method, so both answers are "not a measurement".
local function Method(widget, name)
    if type(widget) ~= "table" then return nil end
    local fn = widget[name]
    if type(fn) ~= "function" then return nil end
    local missing = widget.KartProbeMissing
    if type(missing) == "function" and fn == missing then return nil end
    return fn
end

-- issecretvalue is FrameScriptDocumentation.lua:104. Absent means not secret.
-- pcall is Core/Lua/basic.lua:179. A secret throws on compare, length, and find.
local function Secret(value)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, value)
    return ok and secret == true
end

local function Text(fn, ...)
    local ok, value = Call(fn, ...)
    if not ok or Secret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

-- UnitFullName is UnitDocumentation.lua:453. Same-realm omits the realm.
local function FullName()
    if type(UnitFullName) ~= "function" then return nil end
    local ok, name, realm = pcall(UnitFullName, "player")
    if not ok or Secret(name) or type(name) ~= "string" or name == "" then return nil end
    if not Secret(realm) and type(realm) == "string" and realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

-- GetBuildInfo is BuildDocumentation.lua:9.
local function Client()
    if type(GetBuildInfo) ~= "function" then return "unknown", nil end
    local ok, version, build = pcall(GetBuildInfo)
    if not ok or Secret(version) or type(version) ~= "string" or version == "" then
        return "unknown", nil
    end
    if Secret(build) or type(build) ~= "string" or build == "" then build = nil end
    return version, build
end

-- GetLocale is LocaleDocumentation.lua:18.
local function Locale()
    if type(GetLocale) ~= "function" then return nil end
    local ok, value = pcall(GetLocale)
    if not ok or Secret(value) or type(value) ~= "string" or value == "" then return nil end
    return value
end

-- SerializeCBOR is EncodingUtilDocumentation.lua:53.
-- DeserializeCBOR is EncodingUtilDocumentation.lua:31.
-- CL_GEAR sends sparse slot tables: strings under slot numbers, tier as a table.
local function CborOk()
    local enc = C_EncodingUtil
    if not enc or type(enc.SerializeCBOR) ~= "function" then return false end
    if type(enc.DeserializeCBOR) ~= "function" then return false end
    local payload = { gear = { [1] = "a", [16] = "b" }, tier = { [5] = "c" } }
    local ok, packed = pcall(enc.SerializeCBOR, payload)
    if not ok or Secret(packed) or type(packed) ~= "string" then return false end
    local backOk, back = pcall(enc.DeserializeCBOR, packed)
    if not backOk or type(back) ~= "table" then return false end
    local gear, tier = back.gear, back.tier
    if type(gear) ~= "table" or type(tier) ~= "table" then return false end
    return gear[1] == "a" and gear[16] == "b" and gear[2] == nil and tier[5] == "c"
end

-- One parent, two measured lines, one fontless line, one edit box. Created on
-- the first reading and reused. CreateFrame is Wiki.lua:3593.
-- The parent sits on UIParent. An unanchored line with no parent does not
-- limit GetStringWidth, which is what an older reading recorded.
local gauge
local function Gauge()
    if gauge then return gauge end
    local parent = CreateFrame("Frame", nil, UIParent)
    if not parent then return nil end
    if parent.SetSize then parent:SetSize(420, 40) end
    if parent.SetPoint then parent:SetPoint("CENTER", UIParent, "CENTER", 0, 0) end
    if parent.Show then parent:Show() end
    gauge = {
        parent = parent,
        link = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"),
        card = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"),
        bare = parent:CreateFontString(nil, "OVERLAY"),
        box = CreateFrame("EditBox"),
    }
    return gauge
end

-- Frame:CreateFontString is Frame.lua:59. SetText is FontString.lua:222.
-- GetStringHeight is FontString.lua:111. No template and no SetFont.
local function Fontless()
    local out = { setText = false }
    local lines = Gauge()
    local line = lines and lines.bare
    if not line then return out end
    local setText = Method(line, "SetText")
    if setText then
        local ok = pcall(setText, line, "KART")
        out.setText = ok and true or false
    end
    local height = Method(line, "GetStringHeight")
    if height then
        local ok, value = pcall(height, line)
        if ok and type(value) == "number" then out.height = value end
    end
    return out
end

-- GetStringWidth is FontString.lua:115. SetWidth is ScriptRegionResizing.lua:77.
-- The template is GameFontHighlightSmall, the third argument of CreateFontString.
local function LinkWidth()
    local lines = Gauge()
    local line = lines and lines.link
    if not line then return nil end
    local setText = Method(line, "SetText")
    local width = Method(line, "GetStringWidth")
    local setWidth = Method(line, "SetWidth")
    if not setText or not width then return nil end
    if setWidth then setWidth(line, 80) end
    local ok = pcall(setText, line, "|cnIQ4:|Hitem:268208::::::::90:250::6:3:6652:13335:12849::::::|h[Cleaver]|h|r")
    if not ok then return nil end
    local measuredOk, value = pcall(width, line)
    if not measuredOk or type(value) ~= "number" then return nil end
    return value
end

-- GetUnboundedStringWidth is FontString.lua:134. SetWordWrap is FontString.lua:245.
-- SetPoint is ScriptRegionResizing.lua:63.
-- Max, 2026-12-10, client-shots/2026-12-10-lc6e-ratchet-probe.png: the column
-- head "Date" after the font slider moved read GetWidth 24, GetStringWidth 24,
-- GetUnboundedStringWidth 27. GetStringWidth stops at the box on an anchored
-- shown line with wrapping off. The older card reading (width 281.6 equal to
-- unbounded) was an unanchored line with no parent, so the limit did not apply.
-- The read waits one frame, which is when that layout is in place.
local function ReadCard(line)
    local out = {}
    local width = Method(line, "GetStringWidth")
    if width then
        local ok, value = pcall(width, line)
        if ok and type(value) == "number" then out.width = value end
    end
    local unbounded = Method(line, "GetUnboundedStringWidth")
    if unbounded then
        local ok, value = pcall(unbounded, line)
        if ok and type(value) == "number" then out.unbounded = value end
    end
    return out
end

local function ArmCard()
    local lines = Gauge()
    local line = lines and lines.card
    local parent = lines and lines.parent
    if not line or not parent then return end
    local setPoint = Method(line, "SetPoint")
    local setWidth = Method(line, "SetWidth")
    local setWrap = Method(line, "SetWordWrap")
    local setText = Method(line, "SetText")
    local show = Method(line, "Show")
    local showParent = Method(parent, "Show")
    if showParent then showParent(parent) end
    if setPoint then setPoint(line, "LEFT", parent, "LEFT", 4, 0) end
    if setWidth then setWidth(line, 120) end
    if setWrap then setWrap(line, false) end
    if setText then pcall(setText, line, "KartRaider01 BIS note that is wider than the card") end
    if show then show(line) end
    local function publish()
        local row = KART_Probe
        if type(row) ~= "table" then return end
        row.card = ReadCard(line)
        -- The parent sits in the middle of UIParent. Left shown, the card
        -- line stays until reload. Hide is ScriptRegion.lua:111. SetAlpha(0)
        -- would leave both shown.
        local hideLine = Method(line, "Hide")
        local hideParent = Method(parent, "Hide")
        if hideLine then hideLine(line) end
        if hideParent then hideParent(parent) end
    end
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(0, publish)
        return
    end
    publish()
end

-- One lead byte per character. There is no utf8 library.
-- string.byte is Core/Lua/string.lua:26.
local function Chars(text)
    if Secret(text) or type(text) ~= "string" then return nil end
    local n, i = 0, 1
    while i <= #text do
        local b = text:byte(i)
        local w = 1
        if b >= 240 then w = 4
        elseif b >= 224 then w = 3
        elseif b >= 192 then w = 2
        end
        i = i + w
        n = n + 1
    end
    return n
end

-- SetMaxLetters is EditBox.lua:297. GetMaxLetters is EditBox.lua:110.
-- Insert is EditBox.lua:181. GetText is EditBox.lua:142.
-- SetText is EditBox.lua:347. SetAutoFocus is EditBox.lua:236.
-- SetFontObject is EditBox.lua:266. Hide is Frame.lua:252.
-- ClearFocus is EditBox.lua:37. The box is reused, so it starts empty.
local function PrepareBox(box)
    local setText = Method(box, "SetText")
    if setText then pcall(setText, box, "") end
    local auto = Method(box, "SetAutoFocus")
    if auto then pcall(auto, box, false) end
    local font = Method(box, "SetFontObject")
    if font then pcall(font, box, "GameFontHighlight") end
    local hide = Method(box, "Hide")
    if hide then pcall(hide, box) end
    local clear = Method(box, "ClearFocus")
    if clear then pcall(clear, box) end
end

local function Letters()
    local out = {}
    local lines = Gauge()
    local box = lines and lines.box
    if not box then return out end
    PrepareBox(box)
    local setMax = Method(box, "SetMaxLetters")
    local getMax = Method(box, "GetMaxLetters")
    if setMax and getMax then
        setMax(box, 120)
        local ok, value = pcall(getMax, box)
        if ok and type(value) == "number" then out.max = value end
    end
    local insert = Method(box, "Insert")
    local getText = Method(box, "GetText")
    if not insert or not getText then return out end
    local mark = "ü"
    for _ = 1, 120 do
        local ok = pcall(insert, box, mark)
        if not ok then return out end
    end
    local ok, text = pcall(getText, box)
    if not ok or Secret(text) or type(text) ~= "string" or text == "" then return out end
    out.inserted = Chars(text)
    out.bytes = #text
    return out
end

-- string.match is string.lua:136. A secret pattern is not a needle.
local function Needle(pattern)
    if Secret(pattern) or type(pattern) ~= "string" then return nil end
    local ok, head = pcall(string.match, pattern, "^(.-)%%")
    if ok and type(head) == "string" and head ~= "" then return head end
    return pattern
end

-- string.find is string.lua:58. The plain find stays inside pcall.
local function Found(left, needle)
    if Secret(left) or type(left) ~= "string" or type(needle) ~= "string" then return false end
    local ok, at = pcall(string.find, left, needle, 1, true)
    return ok and at ~= nil
end

-- A secret line is counted and the scan continues. string.find is string.lua:58.
-- It runs only inside pcall, and only to learn whether this secret line is the
-- trade line. A throw means the search itself failed, so the line stays a count.
local function NoteLine(out, left, needle, needleSecret)
    if Secret(left) then
        out.secrets = out.secrets + 1
        if needleSecret or out.line ~= nil then return end
        local ok, at = pcall(string.find, left, needle, 1, true)
        if ok and at ~= nil then out.secret = true end
        return
    end
    if needleSecret or out.line ~= nil then return end
    if Found(left, needle) then
        out.line = left
        out.secret = false
    end
end

local function ScanBag(out, needle)
    out.secrets = 0
    local needleSecret = Secret(needle) or type(needle) ~= "string"
    if needleSecret then out.secret = true end
    for bag = 0, 4 do
        for slot = 1, 36 do
            local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
            local lines = ok and type(data) == "table" and data.lines
            if type(lines) == "table" then
                for i = 1, #lines do
                    NoteLine(out, lines[i].leftText, needle, needleSecret)
                end
            end
        end
    end
    return out.line ~= nil
end

-- C_TooltipInfo.GetBagItem is TooltipInfoDocumentation.lua:51.
-- BIND_TRADE_TIME_REMAINING is the trade line. A missing item stays absent.
local function TradeLine()
    local out = {}
    if Secret(BIND_TRADE_TIME_REMAINING) then
        out.secret = true
        out.secrets = 0
        return out
    end
    local needle = Needle(BIND_TRADE_TIME_REMAINING)
    if not needle or not C_TooltipInfo or type(C_TooltipInfo.GetBagItem) ~= "function" then
        return out
    end
    ScanBag(out, needle)
    return out
end

-- INT_SPELL_DURATION_HOURS, _MIN and _SEC are not in the annotation tree.
-- Unbelegt. The words are whatever this client has.
local function Durations()
    local function word(value)
        if Secret(value) or type(value) ~= "string" or value == "" then return nil end
        return value
    end
    return {
        hours = word(INT_SPELL_DURATION_HOURS),
        min = word(INT_SPELL_DURATION_MIN),
        sec = word(INT_SPELL_DURATION_SEC),
    }
end

-- GetRealmName is ConnectionDocumentation.lua:31.
-- GetNormalizedRealmName is PlayerScriptDocumentation.lua:242.
-- The annotation does not list which characters the normalized name drops.
local function RealmNow()
    return {
        name = Text(GetRealmName),
        normalized = Text(GetNormalizedRealmName),
        full = FullName(),
    }
end

-- A tooltip reading is not the trade ring. The ring is a list. /kart probe
-- replaces the row and puts that list back, so a later reading does not
-- drop the trades that were saved.
local function RingOf(store)
    if type(store) ~= "table" then return nil end
    local trade = store.trade
    if type(trade) ~= "table" then return nil end
    if trade.secret ~= nil or trade.line ~= nil or trade.secrets ~= nil then return nil end
    return trade
end

local function Store(row)
    local ring = RingOf(KART_Probe)
    local off = type(KART_Probe) == "table" and KART_Probe.tradeOff == true
    KART_Probe = row
    if ring then KART_Probe.trade = ring end
    if off then KART_Probe.tradeOff = true end
end

local function Measure(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end

-- IsInRaid is Wiki.lua:7280. False is a reading. A missing function is false.
local function InRaidNow()
    local ok, value = Call(IsInRaid)
    if ok and value == true then return true end
    return false
end

function Probe.Run()
    local version, build
    local clientOk, a, b = pcall(Client)
    if clientOk then version, build = a, b end
    local row = {
        schemaVersion = SCHEMA,
        at = Measure(GetServerTime),
        locale = Measure(Locale),
        client = version,
        build = build,
        login = loginSnap,
        cbor = { ok = Measure(CborOk) == true },
        realm = Measure(RealmNow),
        font = Measure(Fontless),
        linkWidth = Measure(LinkWidth),
        durations = Measure(Durations),
        letters = Measure(Letters),
        tradeLine = Measure(TradeLine),
        confirmLootRoll = "raid-only",
        -- False is a reading. Absent means that moment has not happened.
        inRaidAtLoad = loadSnap and loadSnap.inRaid,
        inRaidAtEnter = loginSnap and loginSnap.inRaid,
        inRaidAtRoster = rosterSnap and rosterSnap.inRaid,
    }
    Store(row)
    -- The card width is the next frame. An immediate read is the unanchored
    -- case the client did not limit.
    ArmCard()
    -- print is Core/Lua/basic.lua:189.
    if type(KART.L.PROBE_SAVED) == "string" then print(KART.L.PROBE_SAVED) end
    return row
end

-- IsInRaid is Wiki.lua:7280. Called from ADDON_LOADED, before the roster exists.
function Probe.NoteAddonLoaded()
    loadSnap = { inRaid = InRaidNow() }
end

-- Event.lua:1124. The snapshot is not a SavedVariable write.
-- CreateFrame is Wiki.lua:3593. RegisterEvent is Frame.lua:353.
local entering = CreateFrame("Frame")
entering:SetScript("OnEvent", function(_, event)
    -- The first roster update only. A later one does not overwrite it.
    if event == "GROUP_ROSTER_UPDATE" then
        if rosterSnap then return end
        rosterSnap = { inRaid = InRaidNow() }
        return
    end
    if event ~= "PLAYER_ENTERING_WORLD" then return end
    loginSnap = {
        at = GetServerTime(),
        realm = Text(GetRealmName),
        normalized = Text(GetNormalizedRealmName),
        inRaid = InRaidNow(),
    }
end)
entering:RegisterEvent("PLAYER_ENTERING_WORLD")
entering:RegisterEvent("GROUP_ROSTER_UPDATE")
