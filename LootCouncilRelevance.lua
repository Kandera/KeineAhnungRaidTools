local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCRelevance = KART.LCRelevance or {}
local Rel = KART.LCRelevance
local LC = KART.LC
local LCSession = KART.LCSession
local KAUtil = LibStub("KAUtil-1.0")

-- Three-valued council loot, and whether this character can use it.
-- nil stays open: no council answer, and the caller does not roll.
-- A free CL_ANSWER is written only once the item is loaded and the class
-- cannot use it. Transmog waits for the button list. This file never calls
-- RollOnLoot.

local CLASS_ID = {
    WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5,
    DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8, WARLOCK = 9, MONK = 10,
    DRUID = 11, DEMONHUNTER = 12, EVOKER = 13,
}

local function ItemID(link)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match("item:(%d+)"))
end

-- Journals first. A token is Miscellaneous subclass 0 and stays in. An
-- unresolved subclass is not treated as a collectible. Housing has no journal.
function Rel.IsCollectible(itemID, classID, subclassID)
    if itemID then
        if C_ToyBox and C_ToyBox.GetToyInfo and C_ToyBox.GetToyInfo(itemID) then return true end
        if C_MountJournal and C_MountJournal.GetMountFromItem and C_MountJournal.GetMountFromItem(itemID) then
            return true
        end
        if C_PetJournal and C_PetJournal.GetPetInfoByItemID and C_PetJournal.GetPetInfoByItemID(itemID) then
            return true
        end
    end
    if classID == Enum.ItemClass.Housing then return true end
    if classID == Enum.ItemClass.Miscellaneous and type(subclassID) == "number" and subclassID ~= 0 then
        return true
    end
    return false
end

-- true: BoP or a recipe, and not a collectible. false: known to be neither.
-- nil: the link or the bind is not loaded yet. A collectible is false before
-- the cache check, so an uncached mount does not stay open.
function Rel.CouncilLink(link)
    if type(link) ~= "string" or link == "" then return nil end
    local itemID, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
    if type(classID) ~= "number" then return nil end
    if Rel.IsCollectible(itemID, classID, subclassID) then return false end
    local name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(link)
    if type(name) ~= "string" then return nil end
    if classID == Enum.ItemClass.Recipe then return true end
    if type(bindType) ~= "number" then return nil end
    if bindType == Enum.ItemBind.OnAcquire then return true end
    return false
end

function Rel.CouncilCouldTakeRoll(rollID)
    return Rel.CouncilLink(GetLootRollItemLink(rollID))
end

local function ClassToken()
    local _, token = UnitClass("player")
    if type(token) ~= "string" then return nil end
    return token
end

local function AbsorbNames(map, names)
    if type(names) ~= "table" then return end
    for token, name in pairs(names) do
        if type(name) == "string" and type(token) == "string" then map[name] = token end
    end
end

local function ClassNames()
    local map = {}
    AbsorbNames(map, LOCALIZED_CLASS_NAMES_MALE)
    AbsorbNames(map, LOCALIZED_CLASS_NAMES_FEMALE)
    return map
end

-- The list half of ITEM_CLASSES_ALLOWED, or nil when this is not that line.
local function MatchClassLine(text, template)
    if type(text) ~= "string" or type(template) ~= "string" then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local escaped = template:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    local pattern = "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
    return text:match(pattern)
end

local function ParseClassList(text, classByName, delimiter)
    if type(text) ~= "string" or text == "" or type(delimiter) ~= "string" or delimiter == "" then
        return nil
    end
    local set = {}
    local first = 1
    repeat
        local last = text:find(delimiter, first, true)
        local name = last and text:sub(first, last - 1) or text:sub(first)
        name = name:match("^%s*(.-)%s*$")
        local token = name and classByName[name]
        if not token then return nil end
        set[token] = true
        if not last then return set end
        first = last + #delimiter
    until first > #text
    return nil
end

-- The class tokens on the tooltip line, or nil when there is no line or it
-- cannot be read. An unreadable line locks nobody out.
local function AllowedClasses(itemID)
    if not C_TooltipInfo or not C_TooltipInfo.GetHyperlink then return nil end
    local info = C_TooltipInfo.GetHyperlink("item:" .. itemID)
    if not info or type(info.lines) ~= "table" or #info.lines == 0 then return nil end
    local template = ITEM_CLASSES_ALLOWED
    local delimiter = LIST_DELIMITER
    if type(delimiter) ~= "string" or delimiter == "" then delimiter = ", " end
    for i = 1, #info.lines do
        local text = info.lines[i].leftText
        if KAUtil.IsSecret(text) then return nil end
        if type(text) == "string" then
            local list = MatchClassLine(text, template)
            if list then return ParseClassList(list, ClassNames(), delimiter) end
        end
    end
    return nil
end

local function LineOnly(allowed, token)
    if allowed and not allowed[token] then return false end
    if allowed then return true end
    return nil
end

-- true, false, or nil when the item or the class line is not readable.
-- Armor and weapons ask DoesItemContainSpec with spec 0. Tokens, cosmetic
-- armor, and anything without an equip slot follow only the class line.
function Rel.Usable(link)
    if type(link) ~= "string" or link == "" then return nil end
    local token = ClassToken()
    local classID = token and CLASS_ID[token]
    if not classID then return nil end
    local itemID, _, _, equipLoc, _, itemClass, subclassID = C_Item.GetItemInfoInstant(link)
    if not itemID then return nil end
    if KAUtil.IsSecret(equipLoc) or KAUtil.IsSecret(itemClass) or KAUtil.IsSecret(subclassID) then
        return nil
    end
    local name = C_Item.GetItemInfo(link)
    if type(name) ~= "string" then return nil end
    local allowed = AllowedClasses(itemID)
    if allowed and not allowed[token] then return false end
    local armor = Enum.ItemClass.Armor
    local weapon = Enum.ItemClass.Weapon
    if not equipLoc or equipLoc == ""
        or (itemClass ~= armor and itemClass ~= weapon)
        or (itemClass == armor and subclassID == Enum.ItemArmorSubclass.Cosmetic) then
        return LineOnly(allowed, token)
    end
    local result = C_Item.DoesItemContainSpec(link, classID, 0)
    if KAUtil.IsSecret(result) or type(result) ~= "boolean" then return nil end
    return result
end

local function Opened(state)
    local log = state.log or {}
    for i = 1, #log do
        local ev = log[i]
        if ev.kind == "CL_OPENED" and not ev.skipped and type(ev.drops) == "table" then
            return ev
        end
    end
    return nil
end

-- The first drop of this item the player has not answered, in open order.
local function Unanswered(state, itemID, me)
    local ev = Opened(state)
    if not ev then return nil end
    for i = 1, #ev.drops do
        local drop = ev.drops[i]
        if type(drop) == "table" and drop.itemID == itemID then
            local key = LCSession.DropKey(drop.itemID, drop.copy, ev.encounter, ev.killedAt)
            local rows = key and state.answers[key]
            if key and state.drops[key] and not (rows and rows[me]) then return key end
        end
    end
    return nil
end

-- One pass answer when this character cannot use a loaded council item.
-- No session, or a usable or still unreadable item: the line stays empty.
function Rel.MaybeAnswer(link)
    if Rel.Usable(link) ~= false then return end
    local itemID = ItemID(link)
    if not itemID or not LC or not LC.SendFree or not LC.State then return end
    local state = LC.State()
    if not state or not state.sessionId or state.closed then return end
    local me = UnitGUID("player")
    if not me or not state.raid or not state.raid[me] then return end
    local key = Unanswered(state, itemID, me)
    if not key then return end
    LC.SendFree({
        kind = "CL_ANSWER",
        dropKey = key,
        playerGUID = me,
        senderGUID = me,
        senderNo = 1,
        index = 1,
    })
end
