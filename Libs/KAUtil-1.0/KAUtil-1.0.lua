-- KAUtil-1.0: string, group, item-link and table helpers shared by every KA addon and by the
-- other KA libraries. No dependencies, no user-visible strings. The only state is the
-- set of fault texts CallReported has already handed to the error handler, the chat
-- gate bound at load, the chat lines SendChat is holding until that gate opens, and
-- the report click token BeginHeldReport last issued for each channel.
local MAJOR, MINOR = "KAUtil-1.0", 12
local KAUtil = LibStub:NewLibrary(MAJOR, MINOR)
if not KAUtil then return end

-- Is this value one the client refuses to let an addon read?
--
-- Blizzard hands some data to addons as a "secret value" — chat text written by players you have no
-- relationship with is the case that reaches us. It looks like an ordinary string from the outside:
-- `type()` answers "string", and every string operation on it throws
--
--     attempt to index local 's' (a secret string value, while execution tainted by '<addon>')
--
-- so a `type(s) ~= "string"` guard does not keep one out. Reported from a live client doing world
-- content, 54 errors in one session, one per incoming whisper (GitHub #17).
--
-- issecretvalue is absent on older clients and in the offline harness, where nothing is secret and
-- answering false is right.
function KAUtil.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- A string an addon may read. A secret still answers type() "string" and throws
-- on every string use, so IsSecret runs first. A non-string is nil. An empty
-- string is kept. This does not write the caller's table.
function KAUtil.ReadableString(value)
    if KAUtil.IsSecret(value) or type(value) ~= "string" then return nil end
    return value
end

-- The first `cap` letters, and whether something was cut. There is no utf8 library.
function KAUtil.Utf8Prefix(text, cap)
    local n, i, last = 0, 1, 0
    while i <= #text and n < cap do
        local b = text:byte(i)
        local w = 1
        if b >= 240 then w = 4
        elseif b >= 224 then w = 3
        elseif b >= 192 then w = 2
        end
        if i + w - 1 > #text then break end
        last = i + w - 1
        i = last + 1
        n = n + 1
    end
    return text:sub(1, last), i <= #text
end

function KAUtil.TrimString(s)
    return s:match("^%s*(.-)%s*$")
end

-- Case-fold for comparison/search. Lua 5.1's string.lower is ASCII-only, so German umlauts (common
-- on DE realms) don't fold — "Ö" stays "Ö" and never matches "ö". Folds the umlauts too. Not a full
-- Unicode fold, just the letters WoW's German client uses. Fold BOTH sides of any comparison so the
-- result is self-consistent regardless of how the other side cased its input.
-- Uppercase to lowercase for the whole Latin-1 Supplement block. :lower() is ASCII-only in WoW's
-- Lua, so every one of these has to be folded by hand or a config entry typed in the "wrong" case
-- never matches what the client returns. This used to cover Ä/Ö/Ü alone, which is enough for German
-- character and realm names but not for NSRT nicknames — those are free text, so a nickname like
-- "Éclair" entered as "éclair" in the council or promote list silently failed to match.
local CASEFOLD_LATIN1 = {
    ["À"]="à", ["Á"]="á", ["Â"]="â", ["Ã"]="ã", ["Ä"]="ä", ["Å"]="å", ["Æ"]="æ", ["Ç"]="ç",
    ["È"]="è", ["É"]="é", ["Ê"]="ê", ["Ë"]="ë", ["Ì"]="ì", ["Í"]="í", ["Î"]="î", ["Ï"]="ï",
    ["Ð"]="ð", ["Ñ"]="ñ", ["Ò"]="ò", ["Ó"]="ó", ["Ô"]="ô", ["Õ"]="õ", ["Ö"]="ö",
    ["Ø"]="ø", ["Ù"]="ù", ["Ú"]="ú", ["Û"]="û", ["Ü"]="ü", ["Ý"]="ý", ["Þ"]="þ",
}

function KAUtil.CaseFold(s)
    if type(s) ~= "string" then return s end
    -- "\195[\128-\191]" is exactly the two-byte UTF-8 range C3 80..C3 BF, i.e. all of Latin-1
    -- Supplement and nothing else — the multiplication/division signs and the already-lowercase
    -- half simply aren't in the table and pass through. Everything outside that range (ASCII,
    -- Cyrillic, ...) is left to :lower(), which is what the previous gsub chain did too.
    return (s:gsub("\195[\128-\191]", function(c) return CASEFOLD_LATIN1[c] or c end):lower())
end

function KAUtil.HasGroupPermissions()
    return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
end

-- Iterates every current raid/party unit token, including the player. Returns (unit, index) so
-- callers that pool rows by position keep their index. Solo counts as a group of one.
--
-- GetNumGroupMembers reports 0 while solo rather than 1, so this used to yield nothing at all and
-- "player" was never visited. Everything built on it then failed in ways that looked unrelated:
-- Identity could not resolve the player's own name or nickname, so a lootmaster who had entered
-- themselves stayed unresolvable and every loot-owner control was greyed out (B7); the council panel
-- rendered no rows at all in solo test mode. InviteActions.lua still seeds the player before the
-- loop, so the normalized realm is recorded, which this iterator does not write. Solo is a group
-- of one -- WoW's 0 is the anomaly, not the caller's expectation.
function KAUtil.EachGroupUnit()
    local isRaid = IsInRaid()
    local numMem = GetNumGroupMembers()
    local solo = numMem == 0
    local i = 0
    return function()
        i = i + 1
        if solo then
            if i > 1 then return nil end
            return "player", 1
        end
        if i > numMem then return nil end
        return (isRaid and ("raid" .. i) or (i == numMem and "player" or "party" .. i)), i
    end
end

-- Whether fullName (a realm-qualified "Name-Realm", as CHAT_MSG_ADDON delivers its sender) is a
-- member of our current group. Used to authorize addon messages that make us answer with our own
-- data, write into a shared cache, or act on someone else's authority — CHAT_MSG_ADDON also carries
-- WHISPER and GUILD, and the "KART" prefix is public, so an unauthorized sender is entirely possible.
--
-- Compares name AND realm separately, never the raw concatenation, because the two sides spell the
-- realm differently:
--   * CHAT_MSG_ADDON's sender is ALWAYS realm-qualified, with the realm in normalized form
--     ("Bob-TarrenMill") — including for a sender on our own realm.
--   * UnitName(unit)'s realm return is nil for a same-realm unit, and for a cross-realm one it may
--     carry the display spelling ("Tarren Mill").
-- So the realm is canonicalized on both sides (separators stripped, case-folded, same treatment
-- Droptimizer applies for the same reason) and a missing realm on either side means "our realm".
-- A raw "name-realm" string compare would reject EVERY same-realm member, silently disabling every
-- handler gated on this.
--
-- Deliberately not routed through Identity.ResolvePlayer: that falls back to a short-name cache
-- lookup for anyone not currently in the group, which would map an outsider onto a same-short-named
-- group member and wrongly authorize them. That is exactly what this function exists to prevent.
--
-- Exported (not file-local) so other callers needing this exact realm-normalization can reuse it
-- instead of reimplementing it — see docs/BACKLOG.md B15 (Auto-Promote's realm-qualified match),
-- which needs precisely this canonicalization and previously couldn't reach it.
function KAUtil.CanonRealm(realm)
    return KAUtil.CaseFold(((realm or ""):gsub("[%s%-']", "")))
end

-- Whether fullName (same shape as above) is US. Same name/realm canonicalization as
-- IsFullNameInGroup, for the same reason: the sender side is always realm-qualified and normalized,
-- our own side is not.
function KAUtil.IsSelfFullName(fullName)
    if type(fullName) ~= "string" or fullName == "" then return false end
    local wantName, wantRealm = fullName:match("^([^%-]+)%-?(.*)$")
    if not wantName then return false end
    if KAUtil.CaseFold(wantName) ~= KAUtil.CaseFold(UnitName("player") or "") then return false end
    wantRealm = KAUtil.CanonRealm(wantRealm)
    local ownRealm = KAUtil.CanonRealm(GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName())
    return wantRealm == "" or wantRealm == ownRealm
end

function KAUtil.IsFullNameInGroup(fullName)
    if type(fullName) ~= "string" or fullName == "" then return false end
    local wantName, wantRealm = fullName:match("^([^%-]+)%-?(.*)$")
    if not wantName then return false end
    local ownRealm = KAUtil.CanonRealm(GetNormalizedRealmName and GetNormalizedRealmName() or GetRealmName())
    wantName  = KAUtil.CaseFold(wantName)
    wantRealm = KAUtil.CanonRealm(wantRealm)
    if wantRealm == "" then wantRealm = ownRealm end

    for unit in KAUtil.EachGroupUnit() do
        local name, realm = UnitName(unit)
        if name then
            local unitRealm = KAUtil.CanonRealm(realm)
            if unitRealm == "" then unitRealm = ownRealm end
            if KAUtil.CaseFold(name) == wantName and unitRealm == wantRealm then return true end
        end
    end
    return false
end

function KAUtil.SplitString(inputstr, sep)
    if sep == nil then sep = "%s" end
    local t = {}
    for str in string.gmatch(inputstr, "([^"..sep.."]+)") do
        table.insert(t, str)
    end
    return t
end

-- Test mode uses plain coloured strings as fake items; guard against SetHyperlink on non-links.
function KAUtil.IsRealItemLink(link)
    return type(link) == "string" and link:find("|Hitem:") ~= nil
end

-- The item id in a link or an "item:" string. A secret link reads as no item.
function KAUtil.ItemID(link)
    link = KAUtil.ReadableString(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
end

-- The level of this variant. GetItemInfo's 4th return is only the base level.
-- C_Item.GetDetailedItemLevelInfo is ItemDocumentation.lua:126.
function KAUtil.ItemLevel(link)
    if type(link) ~= "string" or link == "" then return nil end
    local level = C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
    if type(level) ~= "number" then level = select(4, C_Item.GetItemInfo(link)) end
    return type(level) == "number" and level or nil
end

-- The item string EXACTLY as the client wrote it, from "item:" to the closing "|h" — every bonus id,
-- every modifier, whatever separators the client used. Two drops can share an itemID while being
-- different variants, so every caller here either compares two drops for sameness or has to rebuild
-- the same item elsewhere, and both jobs need the whole string.
--
-- Matched by delimiter rather than by character class on purpose: no assumption about which
-- separators a client build uses inside the string, only that a link ends its payload at "|h". The
-- character class this used to match, [-0-9:], has no comma in it, and a live Midnight link carries
-- commas inside its bonus list — so it stopped at the first comma and returned a PREFIX carrying one
-- bonus id out of seven, while claiming in its own comment to return all of them (B127). Two variants
-- agreeing on their first bonus id compared EQUAL, which is the wrong trade obligation ticked off.
--
-- One function, not two: B119 added a second, delimiter-matched GetFullItemString beside the
-- truncating one rather than widening it, and the two names only ever documented a bug. The
-- rebuild-it-elsewhere callers and the compare-two-drops callers want the same answer — an item that
-- travels as an itemID alone comes back as the BASE version of itself, item level, stats and all,
-- which is what a whole raid read off their vote windows on 2026-08-03 (B119), and a comparison that
-- drops the bonus list cannot tell that base version from the drop either.
function KAUtil.GetItemString(link)
    return KAUtil.IsRealItemLink(link) and link:match("|H(item:[^|]+)|h") or nil
end

-- uniqueID, linkLevel and specializationID change between the link of the loot list and the link
-- of the same item in the bags or in the trade window. Bonus ids (difficulty, variant) stay.
local NEUTRALIZE = "^item:(%d*):(%d*):(%d*):(%d*):(%d*):(%d*):(%d*):%d*:%d*:%d*:"
local NEUTRALIZE_TO = "item:%1:%2:%3:%4:%5:%6:%7::::"

-- The fields of a counted list, sorted: `count` entries of `width` fields from `at` on. nil when
-- the string is too short for its count.
local function SortedList(fields, at, count, width)
    local list = {}
    for i = 1, count do
        local first = at + (i - 1) * width
        if not fields[first + width - 1] then return nil end
        list[i] = table.concat(fields, ":", first, first + width - 1)
    end
    table.sort(list)
    return table.concat(list, ":"), at + count * width
end

-- Bonus ids and modifiers have no order that means anything, so two links of one item may list
-- them differently. The bonus list is a field per id (raid log, 12.1.7) or one field with commas (B127).
local BONUS_COUNT = 14
local function Ordered(s)
    local fields = {}
    for field in (s .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = field end
    local at = BONUS_COUNT + 1
    local bonus, modifiers
    if (fields[at] or ""):find(",", 1, true) then
        local ids = {}
        for id in fields[at]:gmatch("[^,]+") do ids[#ids + 1] = id end
        table.sort(ids)
        bonus, at = table.concat(ids, ","), at + 1
    else
        bonus, at = SortedList(fields, at, tonumber(fields[BONUS_COUNT]) or 0, 1)
    end
    if not bonus then return s end
    modifiers, at = SortedList(fields, at + 1, tonumber(fields[at]) or 0, 2)
    if not modifiers then return s end
    return table.concat({ table.concat(fields, ":", 1, math.min(BONUS_COUNT, #fields)), bonus, modifiers,
        table.concat(fields, ":", at) }, "|")
end

local function Neutralized(link)
    local s = KAUtil.GetItemString(link)
    if not s then return nil end
    return Ordered((s:gsub(NEUTRALIZE, NEUTRALIZE_TO):gsub(":+$", "")))
end

-- Whether two links are the same drop in the same variant, whatever the order of the lists.
-- Comparing the full string never matches a loot link with its bag copy. Comparing the itemID
-- alone takes the wrong variant.
function KAUtil.SameItem(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if a == b then return true end
    local sa, sb = Neutralized(a), Neutralized(b)
    return sa ~= nil and sa == sb
end

-- Iterates every complete item hyperlink found in text, in the order they appear. Matches
-- |c...|Hitem:...|h[Name]|h|r — a leading colour escape IS required (a real item link always
-- carries one; GetLootRollItemLink never returns a bare |Hitem:...|h...|h|r), but its contents are
-- deliberately not constrained beyond "no |", only that a |Hitem:...|h...|h|r bracket follows it —
-- different client versions shift-click different forms, e.g. hex "|cffa335ee" vs. named "|cnIQ4:".
-- "[^|]*" (not ".-") stops the escape at the first "|" so a coloured NON-item token earlier in the
-- string (a spell/quest link, or plain coloured chat text) can never be swallowed into the escape
-- and treated as part of this match — each match's own "|c" must be the one immediately in front
-- of its own "|Hitem:". This also naturally handles several links pasted in one string and item
-- names that contain commas or spaces, since matching stops only at the closing "|h|r" rather than
-- at any separator character. The colour escape is kept in the captured string: callers store/
-- send/tooltip the same shape GetLootRollItemLink returns, which always includes it.
function KAUtil.EachItemLink(text)
    return (text or ""):gmatch("|c[^|]*|Hitem:.-|h|r")
end

-- Plain recursive table copy — a settings blob like this only ever holds strings, numbers,
-- booleans, and nested plain tables (e.g. keybinds/minimap-style sub-tables), so no metatable/
-- function handling is needed here.
function KAUtil.DeepCopy(t)
    local copy = {}
    for k, v in pairs(t) do
        if type(v) == "table" then
            copy[k] = KAUtil.DeepCopy(v)
        else
            copy[k] = v
        end
    end
    return copy
end

-- Recursively fills missing default keys into dst, at every level. Unlike a shallow merge, a nested
-- default table that already exists in dst gets its missing sub-keys added instead of being skipped
-- whole — so a settings/profile blob saved before a nested default gained a field still picks that
-- field up on load. Only fills gaps; never overwrites a value dst already holds.
function KAUtil.MergeDefaults(dst, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = KAUtil.DeepCopy(v)
            else
                KAUtil.MergeDefaults(dst[k], v)
            end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- xpcall is Core/Lua/basic.lua:350. The handler is the second argument, and
-- the call's own arguments follow it. geterrorhandler is Core/Data/Wiki.lua:9078.
-- The report runs inside that handler, while the throwing frame is still on
-- the stack, so the error window can read it. The same text is handed over
-- once per addon session, so one bad row does not fill the error window. The
-- key is the text Lua hands us, including the call site. The handler itself
-- must not throw: a broken error window must not stop the loot path. unpack
-- stops at the first nil (Lua 5.1). A caller that needs the result treats a
-- missing one as failure.
local reportedFaults = {}

local function ReportOnce(err)
    local key = tostring(err)
    if reportedFaults[key] then return end
    reportedFaults[key] = true
    local getter = geterrorhandler
    if type(getter) ~= "function" then return end
    local got, report = pcall(getter)
    if not got or type(report) ~= "function" then return end
    pcall(report, err)
end

function KAUtil.CallReported(fn, ...)
    if type(fn) ~= "function" then return false end
    local packed = { xpcall(fn, ReportOnce, ...) }
    if packed[1] then return unpack(packed) end
    return false
end

-- SendChatMessage is ChatInfoDocumentation.lua.annotated.lua:555 and HasRestrictions.
-- The global is the shim in live Blizzard_DeprecatedChatInfo/Deprecated_ChatInfo.lua:8,
-- loaded only while loadDeprecationFallbacks is set. The lock itself is not read here.
-- KASC owns that read (Enum.ChatMessagingLockdownReason, ketho Core/Data/Enum.lua:1504:
-- ActiveEncounter, ActiveMythicKeystoneOrChallengeMode, ActivePvPMatch). Trash combat
-- is not a lock. This library asks the instance BindChatGate stored, and it registers
-- no events of its own. A missing gate is an older or partial load: chat stays open.
-- A throw or a secret answer from the gate is held. What a locked send actually does
-- in the client is not in the annotation.
--
-- hold true keeps one generic line per channel, target and text (kind "hold"), at most ten.
-- A report click calls BeginHeldReport first. That drops the held report lines of that
-- channel only and returns a token. Each line of the click is kind "report" and carries
-- the token; a stale token is ignored, so an older click does not send or announce.
-- Report lines have their own cap of ten. A whisper is kind "whisper": the same target
-- and the same text are one line, at most forty, and a whisper never drops a report.
-- KASC wakes one attempt when its gate opens. PLAYER_REGEN_ENABLED only wakes that
-- attempt. It is not a lock end by itself. A line that is locked again at the attempt
-- is dropped.
local heldChat
local chatGate
local chatWatching
local reportEpoch = {}
local HELD_MAX, REPORT_MAX, WHISPER_MAX = 10, 10, 40

local function ChatHeld()
    if type(chatGate) ~= "table" or type(chatGate.IsChatHeld) ~= "function" then
        return false
    end
    local ok, held = pcall(chatGate.IsChatHeld, chatGate)
    if not ok or KAUtil.IsSecret(held) then return true end
    return held == true
end

local function DispatchChat(message, chatType, languageID, target)
    local send = C_ChatInfo and C_ChatInfo.SendChatMessage
    if type(send) ~= "function" then send = SendChatMessage end
    if type(send) ~= "function" then return false end
    send(message, chatType, languageID, target)
    return true
end

local function FlushHeldChat()
    if not heldChat or #heldChat == 0 then return end
    if ChatHeld() then return end
    local lines = heldChat
    heldChat = nil
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * 0.5, function()
            if not ChatHeld() then
                DispatchChat(line[1], line[2], line[3], line[4])
            end
        end)
    end
end

local function CountKind(kind)
    local n = 0
    for i = 1, #heldChat do
        if heldChat[i][5] == kind then n = n + 1 end
    end
    return n
end

local function DropOldestKind(kind)
    for i = 1, #heldChat do
        if heldChat[i][5] == kind then
            table.remove(heldChat, i)
            return
        end
    end
end

local function RememberLine(message, chatType, languageID, target, kind, same, max)
    heldChat = heldChat or {}
    for i = #heldChat, 1, -1 do
        if same(heldChat[i]) then table.remove(heldChat, i) end
    end
    heldChat[#heldChat + 1] = { message, chatType, languageID, target, kind }
    while CountKind(kind) > max do DropOldestKind(kind) end
end

-- Drops the held report lines of this channel and returns the token the new click
-- must pass. Another channel's report lines stay. A timer that still holds the
-- previous token does not queue.
function KAUtil.BeginHeldReport(chatType)
    local epoch = (reportEpoch[chatType] or 0) + 1
    reportEpoch[chatType] = epoch
    if heldChat then
        for i = #heldChat, 1, -1 do
            local line = heldChat[i]
            if line[5] == "report" and line[2] == chatType then
                table.remove(heldChat, i)
            end
        end
    end
    return epoch
end

-- Called once from the KASC that loaded beside this copy. A second call must not
-- register the flush again, or one open gate would send the queue twice.
function KAUtil.BindChatGate(gate)
    if type(gate) ~= "table" or type(gate.WhenChatOpens) ~= "function" then return end
    chatGate = gate
    if chatWatching then return end
    chatWatching = true
    gate:WhenChatOpens(FlushHeldChat)
end

function KAUtil.SendChat(message, chatType, languageID, target, hold, reportToken)
    if type(message) ~= "string" or message == "" then return nil end
    -- A report line from an older click is neither sent nor queued. nil matches nil,
    -- so a report that never called BeginHeldReport still queues.
    if hold == "report" and reportToken ~= reportEpoch[chatType] then return nil end
    if not ChatHeld() then
        return DispatchChat(message, chatType, languageID, target)
    end
    if hold == "report" then
        RememberLine(message, chatType, languageID, target, "report", function(line)
            return line[5] == "report" and line[1] == message
                and line[2] == chatType and line[4] == target
        end, REPORT_MAX)
    elseif hold == "whisper" then
        RememberLine(message, chatType, languageID, target, "whisper", function(line)
            return line[5] == "whisper" and line[1] == message and line[4] == target
        end, WHISPER_MAX)
    elseif hold then
        RememberLine(message, chatType, languageID, target, "hold", function(line)
            return line[5] == "hold" and line[1] == message
                and line[2] == chatType and line[4] == target
        end, HELD_MAX)
    end
    return false
end

-- Temporary weapon enchants. Live Shared/Deprecated_12_1_0.lua:44 maps the old
-- global onto C_PaperDollInfo.GetTemporaryEnchantmentInfo, one hand at a time.
-- ketho 0.22.3 does not list that C_ function. The return shape callers already
-- unpack is four values per hand: present, milliseconds left, charges, enchant
-- id, main then off then ranged. Slot numbers are INVSLOT_* (Constants.lua.annotated.lua:168).
-- Without the C_ function, or without the slot numbers, the global is the Forever path.
function KAUtil.WeaponEnchantInfo()
    local ask = C_PaperDollInfo and C_PaperDollInfo.GetTemporaryEnchantmentInfo
    local main, off, ranged = INVSLOT_MAINHAND, INVSLOT_OFFHAND, INVSLOT_RANGED
    if type(ask) == "function" and main and off and ranged then
        local values, offset = {}, 1
        for _, slot in ipairs({ main, off, ranged }) do
            local ok, info = pcall(ask, slot)
            if ok and type(info) == "table" then
                values[offset] = true
                values[offset + 1] = info.remainingTimeMs
                values[offset + 2] = info.chargesRemaining
                values[offset + 3] = info.enchantID
            else
                values[offset] = false
            end
            offset = offset + 4
        end
        return unpack(values, 1, offset - 1)
    end
    if type(GetWeaponEnchantInfo) == "function" then
        return GetWeaponEnchantInfo()
    end
end

-- One class color for every name and bar. C_ClassColor.GetClassColor is
-- ClassColorDocumentation.lua:7 and may return nothing. GetClassColorObj is
-- ColorUtil.lua.annotated.lua:75 and is nil for an unknown class. GetClassColor
-- is not used: its miss is white, and each caller keeps its own fallback.
-- A secret token still goes to C_ClassColor (SecretArguments AllowedWhenTainted).
-- It does not index RAID_CLASS_COLORS. A throw falls through, so a client
-- without the C_ call keeps the older tables. Forever loads this file.
-- IsSecret runs before any compare, as in ReadableString.
function KAUtil.ClassColor(classFile)
    local secret = KAUtil.IsSecret(classFile)
    if not secret and (type(classFile) ~= "string" or classFile == "") then return nil end
    local api = C_ClassColor
    if type(api) == "table" and type(api.GetClassColor) == "function" then
        local ok, color = pcall(api.GetClassColor, classFile)
        if ok and type(color) == "table" then
            local r, g, b = color.r, color.g, color.b
            if type(r) == "number" or KAUtil.IsSecret(r) then
                return r, g, b
            end
        end
    end
    if secret then return nil end
    if type(GetClassColorObj) == "function" then
        local obj = GetClassColorObj(classFile)
        if type(obj) == "table" and type(obj.r) == "number" then
            return obj.r, obj.g, obj.b
        end
    end
    local row = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if type(row) == "table" and type(row.r) == "number" then
        return row.r, row.g, row.b
    end
    return nil
end
