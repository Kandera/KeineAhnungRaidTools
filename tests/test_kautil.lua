local KAUtil = LibStub("KAUtil-1.0")

-- TrimString -------------------------------------------------------------------------
T.eq(KAUtil.TrimString("  hi  "), "hi", "TrimString strips both ends")
T.eq(KAUtil.TrimString("hi"), "hi", "TrimString leaves a clean string alone")
T.eq(KAUtil.TrimString("   "), "", "TrimString collapses whitespace-only to empty")

-- CaseFold ---------------------------------------------------------------------------
T.eq(KAUtil.CaseFold("ABC"), "abc", "CaseFold lowers ASCII")
T.eq(KAUtil.CaseFold("ÖLmann"), "ölmann", "CaseFold folds the German umlaut :lower() misses")
T.eq(KAUtil.CaseFold("Éclair"), "éclair", "CaseFold folds accented Latin-1 used by NSRT nicknames")
T.eq(KAUtil.CaseFold(42), 42, "CaseFold passes non-strings through unchanged")

-- SplitString ------------------------------------------------------------------------
T.deep_eq(KAUtil.SplitString("a;b;c", ";"), { "a", "b", "c" }, "SplitString splits on the separator")
T.deep_eq(KAUtil.SplitString("a b", nil), { "a", "b" }, "SplitString defaults to whitespace")
T.deep_eq(KAUtil.SplitString("a;;b", ";"), { "a", "b" }, "SplitString drops empty fields")

-- Item links -------------------------------------------------------------------------
local LINK = "|cffa335ee|Hitem:12345:7961::::::::80:::::|h[Test Blade]|h|r"
T.truthy(KAUtil.IsRealItemLink(LINK), "IsRealItemLink accepts a real link")
T.eq(KAUtil.IsRealItemLink("|cff00ff00Fake Item|r"), false, "IsRealItemLink rejects a coloured test string")
T.eq(KAUtil.IsRealItemLink(nil), false, "IsRealItemLink rejects nil")
T.eq(KAUtil.GetItemString(LINK), "item:12345:7961::::::::80:::::", "GetItemString keeps every bonus id")
T.is_nil(KAUtil.GetItemString("|cff00ff00Fake Item|r"), "GetItemString returns nil for a non-link")
-- A live Midnight bonus list is comma-separated, and the pattern this used to match had no comma in
-- it: it stopped there and returned one bonus id out of seven (B127).
local COMMA_BONUS = "|cffa335ee|Hitem:249326::::::::80:268::14:8:11946,10390,12043,10255,1540," ..
                    "10879,11996:::::|h[Gloombind]|h|r"
T.eq(KAUtil.GetItemString(COMMA_BONUS),
    "item:249326::::::::80:268::14:8:11946,10390,12043,10255,1540,10879,11996:::::",
    "GetItemString keeps a comma-separated bonus list whole")

-- SameItem: uniqueID, linkLevel and specializationID are left out of the compare, nothing else.
T.eq(KAUtil.SameItem(COMMA_BONUS, (COMMA_BONUS:gsub("::80:268:", ":7001:81:270:"))), true,
    "SameItem ignores uniqueID, level and specialization")
T.eq(KAUtil.SameItem(COMMA_BONUS, (COMMA_BONUS:gsub("11996", "11997"))), false, "SameItem keeps the bonus ids")
T.eq(KAUtil.SameItem(COMMA_BONUS, (COMMA_BONUS:gsub(":14:8:", ":15:8:"))), false, "SameItem keeps the context")
T.eq(KAUtil.SameItem(COMMA_BONUS, (COMMA_BONUS:gsub("249326", "249327"))), false, "SameItem keeps the item id")
local function itemLink(tail) return "|cffa335ee|Hitem:270168::::::::90:250::6:" .. tail .. "|h[Ring]|h|r" end
local MODS = itemLink("3:6652:13335:13848:2:28:7359:9:80:::::")
T.eq(KAUtil.SameItem(MODS, itemLink("3:13848:6652:13335:2:28:7359:9:80:::::")), true, "bonus ids in any order")
T.eq(KAUtil.SameItem(MODS, itemLink("3:6652:13335:13848:2:9:80:28:7359")), true,
    "modifiers in any order, without the empty end")
T.eq(KAUtil.SameItem(COMMA_BONUS, (COMMA_BONUS:gsub("11946,10390", "10390,11946"))), true,
    "a comma list in any order")
T.eq(KAUtil.SameItem(MODS, itemLink("3:6652:13335:13848:2:28:80:9:7359")), false, "a modifier keeps its value")
T.eq(KAUtil.SameItem(MODS, itemLink("3:6652:13335:28:2:13848:7359:9:80")), false,
    "a bonus id is not a modifier")
T.eq(KAUtil.SameItem(itemLink("5:6652:13335"), itemLink("5:13335:6652")), false,
    "too few bonus ids for the count are compared as they stand")
T.eq(KAUtil.SameItem(itemLink("5:6652:13335"), itemLink("5:6652:13335:::")), true, "and still match themselves")
T.eq(KAUtil.SameItem(itemLink("1:6652:2:28:7359:9"), itemLink("1:6652:2:9:7359:28")), false,
    "so are too few modifiers")
T.eq(KAUtil.SameItem(COMMA_BONUS, nil), false, "SameItem of nothing is false")
T.eq(KAUtil.SameItem(nil, nil), false, "SameItem of two missing links is false")
T.eq(KAUtil.SameItem("|cff00ff00A|r", "|cff00ff00B|r"), false, "SameItem of two non-links is false")

-- EachItemLink -------------------------------------------------------------------------
local function collectLinks(text)
    local out = {}
    for link in KAUtil.EachItemLink(text) do out[#out + 1] = link end
    return out
end

local MODERN_LINK = "|cnIQ4:|Hitem:19019::::::::80:::::|h[Thunderfury]|h|r"
local COMMA_LINK = "|cff0070dd|Hitem:19019:0:0:0:0:0:0:0:60:0:0:0|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
local SPELL = "|cff71d5ff|Hspell:12345|h[Fireball]|h|r"

T.deep_eq(collectLinks(MODERN_LINK), { MODERN_LINK },
    "EachItemLink accepts a modern named-colour-escape link")
T.deep_eq(collectLinks(LINK), { LINK }, "EachItemLink accepts a legacy hex-colour-escape link")
T.deep_eq(collectLinks(LINK .. " " .. MODERN_LINK), { LINK, MODERN_LINK },
    "EachItemLink yields several links pasted in one string")
T.deep_eq(collectLinks(COMMA_LINK), { COMMA_LINK },
    "EachItemLink keeps an item name containing a comma and spaces intact")
T.deep_eq(collectLinks("no item link here"), {}, "EachItemLink yields nothing for text with no link")
T.deep_eq(collectLinks(SPELL), {}, "EachItemLink ignores a spell link")
T.deep_eq(collectLinks(SPELL .. " " .. LINK), { LINK }, "EachItemLink does not swallow a preceding spell link")

-- EachGroupUnit ----------------------------------------------------------------------
KARTTEST.SetRaid({ { name = "Ann" }, { name = "Bob" }, { name = "Cid" } })
local units = {}
for unit in KAUtil.EachGroupUnit() do units[#units + 1] = unit end
T.deep_eq(units, { "raid1", "raid2", "raid3" }, "EachGroupUnit yields raid tokens in a raid")

KARTTEST.SetParty({ { name = "Ann" }, { name = "Bob" }, { name = "Me" } })
units = {}
for unit in KAUtil.EachGroupUnit() do units[#units + 1] = unit end
T.deep_eq(units, { "party1", "party2", "player" }, "EachGroupUnit yields player last in a party")

-- Solo. GetNumGroupMembers reports 0 here, which used to make the iterator yield nothing at all --
-- see B7: the player's own name and nickname then resolved through nothing, so a lootmaster who had
-- entered themselves stayed unresolvable and every loot-owner control stayed greyed out.
KARTTEST.SetParty({})
units = {}
for unit in KAUtil.EachGroupUnit() do units[#units + 1] = unit end
T.deep_eq(units, { "player" }, "EachGroupUnit yields the player alone when solo")

-- CanonRealm ---------------------------------------------------------------------------
-- Exported (not file-local) so other callers can reuse this exact realm-normalization (see
-- docs/BACKLOG.md B15) — IsFullNameInGroup below already exercises it indirectly, this covers the
-- primitive itself directly.
T.eq(KAUtil.CanonRealm("Tarren Mill"), KAUtil.CanonRealm("TarrenMill"),
    "CanonRealm folds the display spelling to the same value as the normalized one")
T.eq(KAUtil.CanonRealm(nil), "", "CanonRealm treats a nil realm as blank")
T.eq(KAUtil.CanonRealm("O'Realm"), "orealm", "CanonRealm strips apostrophes too, then case-folds")

-- IsFullNameInGroup ------------------------------------------------------------------
-- The security gate. Realm is compared canonically on both sides: the sender is always
-- realm-qualified with the normalized spelling, while UnitName returns nil for a same-realm
-- unit and the display spelling ("Tarren Mill") for a cross-realm one.
KARTTEST.realm = "TarrenMill"
KARTTEST.SetRaid({
    { name = "Ann" },                              -- same realm, UnitName realm is nil
    { name = "Bob", realm = "Tarren Mill" },       -- display spelling of our own realm
    { name = "Cid", realm = "Silvermoon" },        -- genuinely cross-realm
})
T.truthy(KAUtil.IsFullNameInGroup("Ann-TarrenMill"), "same-realm member matches despite a nil unit realm")
T.truthy(KAUtil.IsFullNameInGroup("Bob-TarrenMill"), "display realm spelling canonicalizes to the same realm")
T.truthy(KAUtil.IsFullNameInGroup("Cid-Silvermoon"), "cross-realm member matches on its own realm")
T.eq(KAUtil.IsFullNameInGroup("Cid-TarrenMill"), false, "same short name on the wrong realm is rejected")
T.eq(KAUtil.IsFullNameInGroup("Dan-TarrenMill"), false, "a non-member is rejected")
T.eq(KAUtil.IsFullNameInGroup(""), false, "empty input is rejected")
T.eq(KAUtil.IsFullNameInGroup(nil), false, "nil input is rejected")
T.truthy(KAUtil.IsFullNameInGroup("ANN-tarrenmill"), "matching is case-insensitive on both parts")

-- ReadableString ----------------------------------------------------------------------
T.eq(KAUtil.ReadableString("Vorasius"), "Vorasius", "ReadableString keeps a plain string")
T.eq(KAUtil.ReadableString(""), "", "ReadableString keeps an empty string")
T.is_nil(KAUtil.ReadableString(12), "ReadableString drops a number")
T.is_nil(KAUtil.ReadableString(nil), "ReadableString drops nil")
T.is_nil(KAUtil.ReadableString(true), "ReadableString drops a boolean")
do
    local secret = "HiddenBoss"
    KARTTEST.secretValues[secret] = true
    T.is_nil(KAUtil.ReadableString(secret), "ReadableString drops a secret string")
    T.eq(secret, "HiddenBoss", "ReadableString does not rewrite the value it was given")
    KARTTEST.secretValues[secret] = nil
    T.eq(KAUtil.ReadableString(secret), "HiddenBoss", "the same string is readable once it is not secret")
end

-- DeepCopy / MergeDefaults -----------------------------------------------------------
local src = { a = 1, nested = { b = 2 } }
local copy = KAUtil.DeepCopy(src)
copy.nested.b = 99
T.eq(src.nested.b, 2, "DeepCopy does not share nested tables with the source")

local dst = { keep = "mine", nested = { existing = 1 } }
KAUtil.MergeDefaults(dst, { keep = "default", added = "new", nested = { existing = 9, fresh = 3 } })
T.eq(dst.keep, "mine", "MergeDefaults never overwrites an existing value")
T.eq(dst.added, "new", "MergeDefaults fills a missing top-level key")
T.eq(dst.nested.existing, 1, "MergeDefaults never overwrites a nested existing value")
T.eq(dst.nested.fresh, 3, "MergeDefaults fills a missing key inside an existing nested table")

local defaults = { nested = { x = 1 } }
local fresh = {}
KAUtil.MergeDefaults(fresh, defaults)
fresh.nested.x = 42
T.eq(defaults.nested.x, 1, "MergeDefaults deep-copies table defaults instead of sharing them")

-- ClassColor -------------------------------------------------------------------------
-- C_ClassColor.GetClassColor is ClassColorDocumentation.lua:7 (MayReturnNothing).
-- GetClassColorObj is ColorUtil.lua.annotated.lua:75 and returns nil when the
-- class is unknown, unlike GetClassColor which falls back to white.
do
    local prevC = _G.C_ClassColor
    local prevObj = _G.GetClassColorObj
    _G.C_ClassColor = nil
    _G.GetClassColorObj = nil
    T.is_nil(KAUtil.ClassColor(nil), "ClassColor rejects nil")
    T.is_nil(KAUtil.ClassColor(""), "ClassColor rejects an empty token")
    T.is_nil(KAUtil.ClassColor("NOBODY"), "an unknown class stays nil")
    local r = KAUtil.ClassColor("WARRIOR")
    T.eq(r, _G.RAID_CLASS_COLORS.WARRIOR.r, "the class table is the last resort")
    _G.GetClassColorObj = function(token)
        if token == "MAGE" then return { r = 0.2, g = 0.4, b = 0.6 } end
    end
    local mr, mg, mb = KAUtil.ClassColor("MAGE")
    T.eq(mr, 0.2, "GetClassColorObj supplies the red")
    T.eq(mg, 0.4, "GetClassColorObj supplies the green")
    T.eq(mb, 0.6, "GetClassColorObj supplies the blue")
    _G.C_ClassColor = {
        GetClassColor = function() return { r = 0.9, g = 0.1, b = 0.1 } end,
    }
    T.eq(KAUtil.ClassColor("MAGE"), 0.9, "C_ClassColor wins over GetClassColorObj")
    _G.C_ClassColor = { GetClassColor = function() error("class color down") end }
    T.eq(KAUtil.ClassColor("MAGE"), 0.2, "a throwing C_ClassColor falls through")
    _G.C_ClassColor = { GetClassColor = function() end }
    T.is_nil(KAUtil.ClassColor("NOPE"), "MayReturnNothing stays nil")
    local prevSecret = _G.issecretvalue
    _G.issecretvalue = function(v) return v == "secret-class" end
    _G.C_ClassColor = { GetClassColor = function() return { r = 0.3, g = 0.3, b = 0.3 } end }
    T.eq(KAUtil.ClassColor("secret-class"), 0.3, "a secret class file still asks C_ClassColor")
    _G.C_ClassColor = { GetClassColor = function() end }
    T.is_nil(KAUtil.ClassColor("secret-class"), "a secret without a color does not read the table")
    -- A secret throws on == in the client. The harness string does not, so the
    -- stand-in is a secret whose compare would answer wrong: IsSecret has to run
    -- before any compare, or the empty-token check drops it.
    _G.issecretvalue = function(v) return v == "" end
    _G.C_ClassColor = { GetClassColor = function() return { r = 0.7, g = 0.7, b = 0.7 } end }
    T.eq(KAUtil.ClassColor(""), 0.7, "a secret is checked before any compare")
    -- A secret real token: C_ClassColor has nothing, and the table is not read.
    _G.issecretvalue = function(v) return v == "WARRIOR" end
    _G.C_ClassColor = { GetClassColor = function() end }
    T.is_nil(KAUtil.ClassColor("WARRIOR"), "a secret WARRIOR does not read RAID_CLASS_COLORS")
    _G.issecretvalue = prevSecret
    _G.C_ClassColor = prevC
    _G.GetClassColorObj = prevObj
end

-- CallReported ----------------------------------------------------------------------
do
    local ok, n = KAUtil.CallReported(function(x) return x + 1 end, 4)
    T.eq(ok, true, "CallReported returns success")
    T.eq(n, 5, "CallReported returns the call's result")
    T.eq(KAUtil.CallReported(nil), false, "CallReported refuses a non-function")

    local reported = {}
    local sawThrow = false
    local prevHandler = geterrorhandler
    geterrorhandler = function()
        return function(err)
            reported[#reported + 1] = err
            for level = 1, 16 do
                local info = debug.getinfo(level, "nS")
                if not info then break end
                if info.name == "error" and info.what == "C" then sawThrow = true end
            end
            error("kautil handler blew up")
        end
    end
    local function once() error("kautil-once-key") end
    local function other() error("kautil-other-key") end
    local failed = KAUtil.CallReported(once)
    T.eq(failed, false, "a reported fault returns false")
    T.eq(sawThrow, true, "the handler still sees the throwing frame")
    T.eq(#reported, 1, "CallReported hands the fault to the error handler")
    T.truthy(type(reported[1]) == "string" and reported[1]:find("kautil-once-key", 1, true),
        "the handler receives the fault text")
    KAUtil.CallReported(once)
    T.eq(#reported, 1, "the same fault is handed over once per session")
    KAUtil.CallReported(other)
    T.eq(#reported, 2, "a different fault is handed over too")
    geterrorhandler = prevHandler
end

do
    local whole, whole_cut = KAUtil.Utf8Prefix("äöü", 3)
    T.eq(whole, "äöü", "Utf8Prefix keeps a text that fits")
    T.eq(whole_cut, false, "a text that fits is not cut")
    local part, part_cut = KAUtil.Utf8Prefix("äöü", 2)
    T.eq(part, "äö", "Utf8Prefix counts letters, not bytes")
    T.eq(part_cut, true, "a shortened text says so")
    T.eq(KAUtil.ItemID("|cnIQ4:|Hitem:19019::::|h[Blade]|h|r"), 19019, "ItemID reads a link")
    T.eq(KAUtil.ItemID("item:19019"), 19019, "ItemID reads an item string")
    T.is_nil(KAUtil.ItemID("Blade"), "plain text has no item id")
    T.is_nil(KAUtil.ItemLevel(""), "no link has no item level")
end
