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

local CLASS_ID = {
    WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5,
    DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8, WARLOCK = 9, MONK = 10,
    DRUID = 11, DEMONHUNTER = 12, EVOKER = 13,
}

-- Which of the four armor types the class wears. A mismatch is a pass.
-- Anything else, including a match, stays open: DoesItemContainSpec is not
-- asked, because its false on rings and weapons is unmeasured.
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

-- Drop |c........ and |r by walking the line. The result is plain text.
local function PlainLine(text)
    local parts = {}
    local i, n = 1, #text
    while i <= n do
        local ch = text:sub(i, i)
        if ch == "|" then
            local nxt = text:sub(i + 1, i + 1)
            if nxt == "r" then
                i = i + 2
            elseif nxt == "c" then
                i = i + 2
                local skip = 0
                while skip < 8 and i <= n do
                    i = i + 1
                    skip = skip + 1
                end
            else
                parts[#parts + 1] = ch
                i = i + 1
            end
        else
            parts[#parts + 1] = ch
            i = i + 1
        end
    end
    return table.concat(parts)
end

-- The one hole in ITEM_CLASSES_ALLOWED: "%s", or a positional "%1$s".
local function Hole(template)
    local i, n = 1, #template
    while i <= n do
        if template:sub(i, i) == "%" then
            if template:sub(i + 1, i + 1) == "s" then return i, i + 1 end
            local j = i + 1
            while j <= n and template:sub(j, j):match("%d") do j = j + 1 end
            if j > i + 1 and template:sub(j, j + 1) == "$s" then return i, j + 1 end
        end
        i = i + 1
    end
    return nil
end

-- The name list between the template's head and tail, or nil when this line
-- is not that template.
local function Between(line, template)
    if type(line) ~= "string" or type(template) ~= "string" then return nil end
    local plain = PlainLine(line)
    local from, to = Hole(template)
    if not from then return nil end
    local head = template:sub(1, from - 1)
    local tail = template:sub(to + 1)
    if #plain < #head + #tail then return nil end
    if head ~= "" and plain:sub(1, #head) ~= head then return nil end
    if tail ~= "" then
        if plain:sub(-#tail) ~= tail then return nil end
        return plain:sub(#head + 1, #plain - #tail)
    end
    return plain:sub(#head + 1)
end

-- Every piece of a literal delimiter, trimmed. The pieces are collected
-- first; mapping them onto classes is a second step.
local function Pieces(body, delimiter)
    local out = {}
    local dlen = #delimiter
    local startAt, i, n = 1, 1, #body
    while i <= n do
        if dlen > 0 and i + dlen - 1 <= n and body:sub(i, i + dlen - 1) == delimiter then
            out[#out + 1] = KAUtil.TrimString(body:sub(startAt, i - 1))
            i = i + dlen
            startAt = i
        else
            i = i + 1
        end
    end
    out[#out + 1] = KAUtil.TrimString(body:sub(startAt))
    return out
end

local function NameTokens(body, classByName, delimiter)
    if type(body) ~= "string" or body == "" then return nil end
    if type(classByName) ~= "table" then return nil end
    if type(delimiter) ~= "string" or delimiter == "" then return nil end
    local names = Pieces(body, delimiter)
    local set = {}
    for i = 1, #names do
        local token = classByName[names[i]]
        if not token then return nil end
        set[token] = true
    end
    if not next(set) then return nil end
    return set
end

-- Class tokens named on the tooltip, or nil when there is no such line or it
-- cannot be read. An unreadable line locks nobody out. Nothing is cached.
local function ClassRestriction(itemID)
    if not C_TooltipInfo or not C_TooltipInfo.GetHyperlink then return nil end
    local info = C_TooltipInfo.GetHyperlink("item:" .. itemID)
    if not info or type(info.lines) ~= "table" or #info.lines == 0 then return nil end
    local template = ITEM_CLASSES_ALLOWED
    if type(template) ~= "string" then return nil end
    local delimiter = LIST_DELIMITER
    if type(delimiter) ~= "string" or delimiter == "" then delimiter = ", " end
    local names = ClassNames()
    for i = 1, #info.lines do
        local text = info.lines[i].leftText
        if KAUtil.IsSecret(text) then return nil end
        if type(text) == "string" then
            local body = Between(text, template)
            if body then return NameTokens(body, names, delimiter) end
        end
    end
    return nil
end

-- false when cloth, leather, mail, or plate is not this class's armor.
-- nil for every other subclass, when the armor does fit, and for a cloak.
-- A cloak is cloth subclass and is worn by every class.
local function ArmorMismatch(token, itemClass, subclassID, equipLoc)
    if itemClass ~= Enum.ItemClass.Armor then return nil end
    if equipLoc == "INVTYPE_CLOAK" then return nil end
    local wornName = WORN_ARMOR[token]
    local worn = wornName and Enum.ItemArmorSubclass[wornName]
    if type(worn) ~= "number" or type(subclassID) ~= "number" then return nil end
    local cloth = Enum.ItemArmorSubclass.Cloth
    local leather = Enum.ItemArmorSubclass.Leather
    local mail = Enum.ItemArmorSubclass.Mail
    local plate = Enum.ItemArmorSubclass.Plate
    if subclassID ~= cloth and subclassID ~= leather and subclassID ~= mail and subclassID ~= plate then
        return nil
    end
    if subclassID ~= worn then return false end
    return nil
end

-- false: the class line excludes this class, or the armor type does not fit.
-- nil: the item is not loaded, or a value is secret. true: stay open.
function Rel.Usable(link)
    if type(link) ~= "string" or link == "" then return nil end
    local token = ClassToken()
    if not token or not CLASS_ID[token] then return nil end
    local itemID, _, _, equipLoc, _, itemClass, subclassID = C_Item.GetItemInfoInstant(link)
    if not itemID then return nil end
    if KAUtil.IsSecret(equipLoc) or KAUtil.IsSecret(itemClass) or KAUtil.IsSecret(subclassID) then
        return nil
    end
    local name = C_Item.GetItemInfo(link)
    if type(name) ~= "string" then return nil end
    local allowed = ClassRestriction(itemID)
    if allowed and not allowed[token] then return false end
    if ArmorMismatch(token, itemClass, subclassID, equipLoc) == false then return false end
    return true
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
