local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCProbe = KART.LCProbe or {}
local Probe = KART.LCProbe

-- /kart probe. One reading of this client, written when the command runs.
-- Nothing here sends, rolls, or reads KART_Probe at load. A login snapshot
-- stays in this file until the command copies it. Schema 1 is replaced whole.
-- An unknown shape is not migrated.

local SCHEMA = 1
local loginSnap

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

local function Text(fn, ...)
    local ok, value = Call(fn, ...)
    if not ok or type(value) ~= "string" or value == "" then return nil end
    return value
end

-- UnitFullName is UnitDocumentation.lua:453. Same-realm omits the realm.
local function FullName()
    if type(UnitFullName) ~= "function" then return nil end
    local ok, name, realm = pcall(UnitFullName, "player")
    if not ok or type(name) ~= "string" or name == "" then return nil end
    if type(realm) == "string" and realm ~= "" then return name .. "-" .. realm end
    return name
end

-- GetBuildInfo is BuildDocumentation.lua:9.
local function Client()
    if type(GetBuildInfo) ~= "function" then return "unknown", nil end
    local ok, version, build = pcall(GetBuildInfo)
    if not ok or type(version) ~= "string" or version == "" then return "unknown", nil end
    if type(build) ~= "string" or build == "" then build = nil end
    return version, build
end

-- GetLocale is LocaleDocumentation.lua:18.
local function Locale()
    if type(GetLocale) ~= "function" then return nil end
    local ok, value = pcall(GetLocale)
    if not ok or type(value) ~= "string" or value == "" then return nil end
    return value
end

-- SerializeCBOR is EncodingUtilDocumentation.lua:53.
-- DeserializeCBOR is EncodingUtilDocumentation.lua:31.
local function CborOk()
    local enc = C_EncodingUtil
    if not enc or type(enc.SerializeCBOR) ~= "function" then return false end
    if type(enc.DeserializeCBOR) ~= "function" then return false end
    local ok, packed = pcall(enc.SerializeCBOR, { gear = { 1, 2, 3 }, tier = { 2 } })
    if not ok or type(packed) ~= "string" then return false end
    local backOk, back = pcall(enc.DeserializeCBOR, packed)
    if not backOk or type(back) ~= "table" then return false end
    local gear, tier = back.gear, back.tier
    if type(gear) ~= "table" or type(tier) ~= "table" then return false end
    return gear[1] == 1 and gear[2] == 2 and gear[3] == 3 and tier[1] == 2
end

-- Frame:CreateFontString is Frame.lua:59. SetText is FontString.lua:222.
-- GetStringHeight is FontString.lua:111. No template and no SetFont.
local function Fontless()
    local out = { setText = false }
    local parent = CreateFrame("Frame")
    local line = parent:CreateFontString(nil, "OVERLAY")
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
local function LinkWidth()
    local parent = CreateFrame("Frame")
    local line = parent:CreateFontString(nil, "OVERLAY")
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
local function CardWidth()
    local out = {}
    local parent = CreateFrame("Frame")
    local line = parent:CreateFontString(nil, "OVERLAY")
    if not line then return out end
    local setWidth = Method(line, "SetWidth")
    local setWrap = Method(line, "SetWordWrap")
    local setText = Method(line, "SetText")
    if setWidth then setWidth(line, 120) end
    if setWrap then setWrap(line, false) end
    if setText then pcall(setText, line, "KartRaider01 BIS note that is wider than the card") end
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

-- One lead byte per character. There is no utf8 library.
-- string.byte is Core/Lua/string.lua:26.
local function Chars(text)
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
local function Letters()
    local out = {}
    local box = CreateFrame("EditBox")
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
    if not ok or type(text) ~= "string" or text == "" then return out end
    out.inserted = Chars(text)
    out.bytes = #text
    return out
end

-- C_TooltipInfo.GetBagItem is TooltipInfoDocumentation.lua:51.
-- issecretvalue is FrameScriptDocumentation.lua:104.
-- BIND_TRADE_TIME_REMAINING is the trade line. A missing item stays absent.
local function TradeLine()
    local out = {}
    local pattern = BIND_TRADE_TIME_REMAINING
    if type(pattern) ~= "string" or not C_TooltipInfo or type(C_TooltipInfo.GetBagItem) ~= "function" then
        return out
    end
    local needle = pattern:match("^(.-)%%") or pattern
    for bag = 0, 4 do
        for slot = 1, 36 do
            local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
            local lines = ok and type(data) == "table" and data.lines
            if type(lines) == "table" then
                for i = 1, #lines do
                    local left = lines[i].leftText
                    if type(left) == "string" and left:find(needle, 1, true) then
                        out.line = left
                        if type(issecretvalue) == "function" then
                            local secretOk, secret = pcall(issecretvalue, left)
                            if secretOk then out.secret = secret and true or false end
                        end
                        return out
                    end
                end
            end
        end
    end
    return out
end

-- INT_SPELL_DURATION_HOURS, _MIN and _SEC are not in the annotation tree.
-- Unbelegt. The words are whatever this client has.
local function Durations()
    local function word(value)
        if type(value) ~= "string" or value == "" then return nil end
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

local function Store(row)
    if type(KART_Probe) == "table" and KART_Probe.schemaVersion ~= nil
        and KART_Probe.schemaVersion ~= SCHEMA then
        KART_Probe = nil
    end
    KART_Probe = row
end

function Probe.Run()
    local version, build = Client()
    local row = {
        schemaVersion = SCHEMA,
        at = GetServerTime(),
        locale = Locale(),
        client = version,
        build = build,
        login = loginSnap,
        cbor = { ok = CborOk() },
        realm = RealmNow(),
        font = Fontless(),
        linkWidth = LinkWidth(),
        trade = TradeLine(),
        durations = Durations(),
        card = CardWidth(),
        letters = Letters(),
        confirmLootRoll = "raid-only",
    }
    Store(row)
    return row
end

-- Event.lua:1124. The snapshot is not a SavedVariable write.
-- CreateFrame is Wiki.lua:3593. RegisterEvent is Frame.lua:353.
local entering = CreateFrame("Frame")
entering:SetScript("OnEvent", function(_, event)
    if event ~= "PLAYER_ENTERING_WORLD" then return end
    loginSnap = {
        at = GetServerTime(),
        realm = Text(GetRealmName),
        normalized = Text(GetNormalizedRealmName),
    }
end)
entering:RegisterEvent("PLAYER_ENTERING_WORLD")
