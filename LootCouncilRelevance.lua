local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCRelevance = KART.LCRelevance or {}
local Rel = KART.LCRelevance
local LC = KART.LC
local KAUtil = LibStub("KAUtil-1.0")

-- Three-valued council loot, and whether this character should pass it.
-- nil means the item cannot be read yet: no answer, and the caller does not roll.
-- false is a free pass answer. true stays open: the window may still pass, but
-- no automatic answer is written. This file never calls RollOnLoot.
-- A free answer is computed when the session opens, for that session's drops.

-- Which of the four armor types the class wears. A mismatch is a pass. The tooltip
-- cannot say this: it accepts leather for a plate wearer (measured, 12.1.7).
local WORN_ARMOR = {
    WARRIOR = "Plate", PALADIN = "Plate", DEATHKNIGHT = "Plate",
    HUNTER = "Mail", SHAMAN = "Mail", EVOKER = "Mail",
    ROGUE = "Leather", MONK = "Leather", DRUID = "Leather", DEMONHUNTER = "Leather",
    PRIEST = "Cloth", MAGE = "Cloth", WARLOCK = "Cloth",
}

local answerEpoch = 0
local waiting = {}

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

-- council: BoP or a recipe, and not a collectible.
-- out: known to be neither.
-- unread: the link or the item data is not loaded yet.
-- unbound: the item is loaded and its bind is not a number.
function Rel.RowFate(link)
    if KAUtil.IsSecret(link) or type(link) ~= "string" or link == "" then return "unread" end
    local itemID, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
    if type(classID) ~= "number" then return "unread" end
    if Rel.IsCollectible(itemID, classID, subclassID) then return "out" end
    local name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(link)
    if type(name) ~= "string" then return "unread" end
    if classID == Enum.ItemClass.Recipe then return "council" end
    if type(bindType) ~= "number" then return "unbound" end
    if bindType == Enum.ItemBind.OnAcquire then return "council" end
    return "out"
end

-- true: council. false: known to be outside. nil: not loaded, or bind unknown.
function Rel.CouncilLink(link)
    local fate = Rel.RowFate(link)
    if fate == "council" then return true end
    if fate == "out" then return false end
    return nil
end

-- The roll's link, or nil when it throws or is secret. nil leaves Blizzard's
-- roll frame alone. GetLootRollItemLink is Wiki.lua:5473.
function Rel.RollLink(rollID)
    local ok, link = pcall(GetLootRollItemLink, rollID)
    if not ok then return nil end
    return KAUtil.ReadableString(link)
end

function Rel.CouncilCouldTakeRoll(rollID)
    return Rel.CouncilLink(Rel.RollLink(rollID))
end

-- The documentation names the kinds of a requirement, but no field on the line, and a
-- missing level or profession is refused the same way. Only the text tells the class line.
local function IsClassLine(text)
    text = KAUtil.ReadableString(text)
    if not text or type(ITEM_CLASSES_ALLOWED) ~= "string" then return false end
    -- "Classes: %s", in some locales "%1$s".
    local head, tail = ITEM_CLASSES_ALLOWED:match("^(.-)%%[%d$]*s(.*)$")
    if not head or head .. tail == "" then return false end
    return text:find(head, 1, true) ~= nil and text:find(tail, 1, true) ~= nil
end

-- Does the tooltip refuse this item to the own character? Only a readable false counts.
-- typed: the item is a weapon or a shield. Anything else has no type to refuse, and a
-- recipe shows the slot line of the item it makes.
local function TooltipRefuses(itemID, typed)
    local info = C_TooltipInfo.GetItemByID(itemID)
    local kinds = Enum.TooltipDataLineType
    for _, line in ipairs(info and info.lines or {}) do
        local kind = not KAUtil.IsSecret(line.type) and line.type
        local accepts
        if typed and kind == kinds.EquipSlot then
            accepts = line.isValidItemType
        elseif kind == kinds.UsageRequirement and IsClassLine(line.leftText) then
            accepts = line.usable
        end
        if not KAUtil.IsSecret(accepts) and accepts == false then return true end
    end
    return false
end

-- True when cloth, leather, mail, or plate is not this class's armor. A cloak is
-- cloth subclass and is worn by every class.
local function WrongArmor(token, subclassID, equipLoc)
    if equipLoc == "INVTYPE_CLOAK" then return false end
    local kinds = Enum.ItemArmorSubclass
    return subclassID ~= kinds[WORN_ARMOR[token]] and (subclassID == kinds.Cloth
        or subclassID == kinds.Leather or subclassID == kinds.Mail or subclassID == kinds.Plate)
end

-- false: the tooltip refuses the item, or the armor type does not fit.
-- nil: the item is not loaded, or a value is secret. true: stay open.
function Rel.Usable(link)
    if type(link) ~= "string" or link == "" then return nil end
    local _, token = UnitClass("player")
    if not WORN_ARMOR[token] then return nil end
    local itemID, _, _, equipLoc, _, itemClass, subclassID = C_Item.GetItemInfoInstant(link)
    if not itemID then return nil end
    if KAUtil.IsSecret(equipLoc) or KAUtil.IsSecret(itemClass) or KAUtil.IsSecret(subclassID) then
        return nil
    end
    local name = C_Item.GetItemInfo(link)
    if type(name) ~= "string" then return nil end
    local armor = itemClass == Enum.ItemClass.Armor
    if armor and WrongArmor(token, subclassID, equipLoc) then return false end
    local typed = itemClass == Enum.ItemClass.Weapon
        or armor and subclassID == Enum.ItemArmorSubclass.Shield
    return not TooltipRefuses(itemID, typed)
end

local function Answered(state, dropKey, me)
    local rows = state.answers and state.answers[dropKey]
    return (rows and rows[me]) and true or false
end

local function SendPass(sessionId, dropKey)
    local state = LC.State()
    if not state or state.closed or state.sessionId ~= sessionId then return end
    local me = UnitGUID("player")
    if not me or not state.raid or not state.raid[me] then return end
    if not state.drops or not state.drops[dropKey] then return end
    if Answered(state, dropKey, me) then return end
    LC.SendFree({
        kind = "CL_ANSWER",
        dropKey = dropKey,
        playerGUID = me,
        senderGUID = me,
        senderNo = 1,
        index = KART.LCVote.PassIndex(),
    })
end

local function WaitKey(sessionId, dropKey)
    return sessionId .. "\0" .. dropKey
end

-- One load callback for this session and drop. A later session does not
-- receive it, and a second load does not arm it again.
local function ArmAnswer(sessionId, dropKey, itemID)
    local token = WaitKey(sessionId, dropKey)
    if waiting[token] then return end
    waiting[token] = true
    local stamp = answerEpoch
    Item:CreateFromItemLink("item:" .. itemID):ContinueOnItemLoad(function()
        if stamp ~= answerEpoch then
            waiting[token] = nil
            return
        end
        local state = LC.State()
        if not state or state.closed or state.sessionId ~= sessionId
            or not state.drops or not state.drops[dropKey] then
            waiting[token] = nil
            return
        end
        local usable = Rel.Usable("item:" .. itemID)
        if usable == false then SendPass(sessionId, dropKey) end
        waiting[token] = nil
    end)
end

-- Each drop of this session. nil waits once for the item. false writes one
-- pass on this sessionId and dropKey. true writes nothing.
function Rel.Consider(state)
    if not state or state.closed or type(state.sessionId) ~= "string" then return end
    if not LC or not LC.SendFree or type(state.drops) ~= "table" then return end
    local me = UnitGUID("player")
    if not me or not state.raid or not state.raid[me] then return end
    for dropKey, drop in pairs(state.drops) do
        if type(dropKey) == "string" and type(drop) == "table" and type(drop.itemID) == "number"
            and not Answered(state, dropKey, me) then
            local usable = Rel.Usable("item:" .. drop.itemID)
            if usable == nil then
                ArmAnswer(state.sessionId, dropKey, drop.itemID)
            elseif usable == false then
                SendPass(state.sessionId, dropKey)
            end
        end
    end
end

function Rel.Reset()
    answerEpoch = answerEpoch + 1
    waiting = {}
end
