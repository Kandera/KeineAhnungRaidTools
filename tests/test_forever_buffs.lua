-- Forever ready-check data: vanilla raid buffs, flask or elixir, and enchant
-- presence rather than a Midnight enchant-id list.

local function loadChunk(path)
    local f = assert(io.open(path, "r"))
    local src = f:read("*a")
    f:close()
    return assert(loadstring(src, "@" .. path))
end

local kart = {}
loadChunk("ForeverBuffs.lua")("KeineAhnungRaidTools", kart)

T.eq(kart.ForeverWeaponRank(0), 1, "an empty weapon slot is missing")
T.eq(kart.ForeverWeaponRank(nil), 1, "no enchant id is missing")
T.eq(kart.ForeverWeaponRank(25123), 3, "any temporary enchant counts, whatever it is")

local function has(list, id)
    for _, v in ipairs(list) do if v == id then return true end end
    return false
end

local rows = {
    { id = "int", spells = { 1459, 264760 }, class = "MAGE" },
    { id = "sta", spells = { 21562 } },
    { id = "motw", spells = { 1126, 384461 } },
    { id = "shout", spells = { 6673 } },
    { id = "bronze", labelKey = "BC_LABEL_BRONZE", class = "EVOKER", spells = { 364343 }, nameMatch = "Bronze" },
    { id = "sky", spells = { 462854 } },
    { id = "food", spells = { 1232585 }, isFood = true },
    { id = "flask", spells = { 1235111 }, isFlask = true, reportLabelKey = "BC_REPORT_FLASK" },
    { id = "vantus", spells = { 1277389 } },
    { id = "rune", spells = { 453112 } },
    { id = "hs", items = { 5512, 224464 } },
    { id = "oil", isOil = true, bestSpells = { 8052 }, page = "advanced" },
    { id = "gems", isGearCheck = "gems", page = "advanced" },
}
kart.ApplyForeverChecks(rows)

local function row(id)
    for _, r in ipairs(rows) do if r.id == id then return r end end
end

T.eq(row("sky"), nil, "Skyfury is not a Forever buff")
T.eq(row("vantus"), nil, "Vantus runes do not exist on Forever")
T.eq(row("rune"), nil, "augment runes do not exist on Forever")
T.eq(row("gems"), nil, "vanilla gear has no sockets to check")
T.eq(row("bronze"), nil, "the evoker column is replaced")

local bless = row("bless")
T.truthy(bless, "a paladin blessing column replaces Blessing of the Bronze")
T.eq(bless.class, "PALADIN", "the blessing column is the paladin's")
T.truthy(has(bless.spells, 20217), "Blessing of Kings counts")
T.truthy(has(bless.spells, 25895) == false, "Salvation is not treated as the blessing")

local int = row("int")
T.truthy(has(int.spells, 23028), "Arcane Brilliance counts as intellect")
T.truthy(has(int.spells, 264760) == false, "the retail intellect id is dropped")
T.eq(int.skip.WARRIOR, true, "a warrior is not missing Arcane Intellect")
T.eq(int.skip.ROGUE, true, "a rogue is not missing Arcane Intellect")

T.truthy(has(row("sta").spells, 1243), "Fortitude rank 1 counts, not only the prayer")
T.truthy(has(row("motw").spells, 21849), "Gift of the Wild counts as Mark")
T.truthy(has(row("shout").spells, 25289), "the top Battle Shout rank counts")
T.truthy(has(row("food").spells, 19705), "a classic Well Fed aura counts as food")
T.truthy(has(row("flask").spells, 17626), "Flask of the Titans counts")
T.truthy(has(row("flask").spells, 17538), "an elixir counts on the flask column")
T.eq(row("flask").alsoElixir, true, "a localized elixir name also matches")
T.truthy(has(row("hs").items, 5510), "lesser healthstone ranks count")
T.truthy(has(row("hs").items, 224464) == false, "the retail demonic healthstone is not a Forever stone")
T.eq(row("oil").presenceOnly, true, "weapon oil is presence, not a Midnight tier")
T.eq(row("oil").bestSpells, nil, "no oil id list is consulted")

-- Enchant slots. The retail list stays; the Forever flag switches the scan.
local KAGS = LibStub("KAGS-1.0")
KARTTEST.inventory = {
    [1]  = "item:100:42:",          -- head, some enchant: presence is enough
    [9]  = "item:101:0:",           -- wrist, empty
    [11] = "item:102:0:",           -- ring, not enchantable on Forever
    [17] = "item:103:0:",           -- shield, enchantable on Forever
    [18] = "item:104:0:",           -- bow, scope slot
}
KARTTEST.equipLocs = {
    ["item:103:0:"] = "INVTYPE_SHIELD",
    ["item:104:0:"] = "INVTYPE_RANGED",
}
KARTTEST.tooltipLines = {}
KART_CLIENT_FOREVER = true
local missing = KAGS.CountMissingGear()
KART_CLIENT_FOREVER = nil
T.eq(missing, "9,17,18", "Forever reports an empty wrist, shield and bow, not a ring, and not a wrong head enchant")
KARTTEST.inventory = {}
KARTTEST.equipLocs = {}
