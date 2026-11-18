-- WoW Forever raid-check data. Retail BuffData stays; BuffChecker calls
-- ApplyForeverChecks only when ClientGate set IS_FOREVER.
--
-- Sources, both read off addons that ship a Forever build (2026-11-18):
--   EllesmereUI_BuffPresets.lua FOREVER_BUFF_FAMILIES — every rank and the
--   NPC/item casts of the same buff.
--   NaowhForever AuraBuffs Data/BuffReminders.lua — what a Forever ready
--   check actually watches: intellect, fortitude, mark, one paladin blessing
--   (might, wisdom, kings or light), flasks, elixirs, Well Fed.
-- Dropped by maintainer decision (2026-11-18): Battle Shout (party only, two
-- minutes, melee only, so most of a raid reads missing before the pull) and
-- Soulstone (not a per-player duty on Forever). Neither RCLootCouncil nor
-- Northern Sky exists there, so their addon columns go too; WowUtils stays.
-- Not tracked, on purpose: Divine Spirit (a talent; a raid with no spirit
-- priest would show everyone missing), Thorns (tank only), Salvation (a
-- choice, and tanks must not have it), Skyfury and Blessing of the Bronze
-- (no such spells), Vantus and augment runes (no such items).
local _, KART = ...

local function ids(...)
    return { ... }
end

KART.FOREVER_BUFF_IDS = {
    int = ids(1459, 1460, 1461, 10156, 10157, 13326, 16876, 364161, 23028),
    sta = ids(1243, 1244, 1245, 2791, 10937, 10938, 10939, 10940, 13864, 23947, 23948,
        21562, 21564, 450086),
    motw = ids(1126, 5232, 5234, 5286, 5287, 6756, 8907, 8908, 9884, 9885, 16878, 24752,
        364163, 1291335, 1310503, 21849, 21850),
    -- One column: any of these is a blessing. Salvation is not in the list.
    bless = ids(19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916,
        19742, 19850, 19852, 19853, 19854, 25290, 25894, 25918,
        20217, 1213408, 25898,
        19977, 19978, 19979, 25890),
    food = ids(1248406, 1248420, 1248421, 1248422, 1248688, 1249519, 1249520, 1249521,
        1249523, 1249907, 1249926, 1249927, 1225778, 1225779, 1225780, 1294007, 1319310,
        19705, 19706, 19708, 19709, 19710, 19711, 24799, 24870, 25694, 25941, 25661, 18125),
    flask = ids(17626, 17627, 17628, 17629, 1293740, 1293741, 1293742, 1293743,
        17538, 11334, 11328, 3160, 2374,
        1250986, 1250984, 17537, 11405, 3164, 2367,
        1250985, 1250918, 17038, 1245249,
        17539, 11390, 439959, 1250971, 1245244,
        11474, 1310077, 7844, 21920, 1250972,
        1250926, 1250925, 1250924, 1250922,
        1250940, 1250989, 17535, 11396, 1250988, 3166,
        1250981, 1250941, 1250979, 1250978, 1250976, 1250974,
        11348, 11349, 3220, 673,
        1250931, 1250928, 3593, 2378,
        1250920, 11371,
        1250948, 24363, 1250944, 1250942,
        1250932, 24361, 3223, 3222, 3219),
    hs = ids(9421, 19012, 19013, 5510, 19010, 19011, 5509, 19008, 19009, 5511, 19006, 19007,
        5512, 19004, 19005),
}

-- Any temporary weapon enchant counts: stone, oil, poison or imbue. Forever
-- has no Midnight oil tier, and a shaman imbue occupies the same slot.
function KART.ForeverWeaponRank(enchantID)
    if enchantID and enchantID > 0 then return 3 end
    return 1
end

local DROP = { sky = true, vantus = true, rune = true, gems = true,
    shout = true, ss = true, addonRC = true, addonNSRT = true }

function KART.ApplyForeverChecks(buffData)
    local idsBy = KART.FOREVER_BUFF_IDS
    for i = #buffData, 1, -1 do
        local row = buffData[i]
        if DROP[row.id] then
            table.remove(buffData, i)
        elseif row.id == "int" then
            row.spells = idsBy.int
            row.skip = { WARRIOR = true, ROGUE = true }
        elseif row.id == "sta" then
            row.spells = idsBy.sta
        elseif row.id == "motw" then
            row.spells = idsBy.motw
        elseif row.id == "bronze" then
            row.id = "bless"
            row.labelKey = "BC_LABEL_BLESS"
            row.reportLabelKey = "BC_REPORT_BLESS"
            row.class = "PALADIN"
            row.icon = 135995
            row.spells = idsBy.bless
            row.nameMatch = nil
        elseif row.id == "food" then
            row.spells = idsBy.food
        elseif row.id == "flask" then
            row.spells = idsBy.flask
            row.reportLabelKey = "BC_REPORT_FLASK_OR_ELIXIR"
            row.alsoElixir = true
        elseif row.id == "hs" then
            row.items = idsBy.hs
            row.icon = "Interface\\Icons\\INV_Stone_04"
        elseif row.id == "oil" then
            row.presenceOnly = true
            row.bestSpells = nil
            row.offRankSpells = nil
            row.neutralSpells = nil
        end
    end
    -- Both pages close ranks over the dropped columns. Column 2 is the first buff on the
    -- basic page; on the advanced page it is item level, so those start at 3.
    local col, advCol = 2, 3
    for _, row in ipairs(buffData) do
        if row.page == "advanced" then
            row.col = advCol
            advCol = advCol + 1
        else
            row.col = col
            col = col + 1
        end
    end
end
