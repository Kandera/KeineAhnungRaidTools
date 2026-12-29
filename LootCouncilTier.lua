-- Which worn pieces are tier, which slots a tier token fills, and whether a drop
-- completes a candidate's 2-set or 4-set. In doubt there is no answer: a wrong
-- hint is worse than none. Read only, nothing is sent or saved.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCTier = KART.LCTier or {}
local Tier = KART.LCTier
local LCLoot = KART.LCLoot
local KAUtil = LibStub("KAUtil-1.0")

local ALL_SLOTS = { 1, 3, 5, 7, 10 }
local SLOT = { HeadSlot = 1, ShoulderSlot = 3, ChestSlot = 5, LegsSlot = 7, HandsSlot = 10 }
-- Slumbering Coil Curio (12.1) fits every slot. RCLootCouncil's table leaves it out.
local ANY_SLOT = { [270909] = true }

-- The pieces of a season get their item ids right after its tokens: 270909 to
-- 270929 are followed by 271438 and up. Older pieces lie below, later ones far above.
local SEASON_IDS = 5000

local asked, sets, painting = {}, {}, false

local function Repaint()
    painting = false
    local panel = KART.LCPanel
    if panel and panel.IsShown() then panel.Refresh() end
end

-- Asks the client for an item once. Items that arrive together repaint together.
local function Load(id)
    if asked[id] or not C_Item.DoesItemExistByID(id) then return end
    asked[id] = true
    Item:CreateFromItemID(id):ContinueOnItemLoad(function()
        if painting then return end
        painting = true
        C_Timer.After(0.3, Repaint)
    end)
end

-- The item's set, false without one, nil while the client does not know the item.
-- ItemDocumentation.lua:653. The sixteenth return is setID. It is kept: a sort by
-- tier asks for every piece of every candidate again and again.
local function SetOf(id)
    if type(id) ~= "number" then return nil end
    if sets[id] == nil then
        if not C_Item.GetItemInfo(id) then
            Load(id)
            return nil
        end
        local set = select(16, C_Item.GetItemInfo(id))
        sets[id] = type(set) == "number" and set > 0 and set
    end
    return sets[id]
end

local function SameSeason(token, piece)
    return piece > token and piece < token + SEASON_IDS
end

-- The slots a token can fill, nil when the item is no token we know. RCLootCouncil
-- keeps that table; the client has no call for it.
local function TokenSlots(itemID)
    if ANY_SLOT[itemID] then return ALL_SLOTS end
    local slot = type(RCTokenTable) == "table" and SLOT[RCTokenTable[itemID]]
    return slot and { slot } or nil
end

-- [slot] = { id, set, link } of the worn set pieces. nil while one is unknown.
local function Worn(state, guid)
    local load = state and state.loadouts and state.loadouts[guid]
    local tier = type(load) == "table" and load.tier
    if type(tier) ~= "table" then return nil end
    local worn, known = {}, true
    for slot, link in pairs(tier) do
        local id = KAUtil.ItemID(link)
        local set = SetOf(id)
        if set == nil then known = false end
        if set then worn[slot] = { id = id, set = set, link = link } end
    end
    return known and worn or nil
end

-- [slot] = link of the newest set a candidate wears, or nil while it is unknown.
function Tier.Pieces(state, guid)
    local worn = Worn(state, guid)
    if not worn then return nil end
    local newest = 0
    for _, piece in pairs(worn) do newest = math.max(newest, piece.set) end
    local links = {}
    for slot, piece in pairs(worn) do
        if piece.set == newest then links[slot] = piece.link end
    end
    return links
end

-- The set a token adds to: the one set of its season the candidate wears.
local function TokenSet(worn, token)
    local set
    for _, piece in pairs(worn) do
        if SameSeason(token, piece.id) then
            if set and set ~= piece.set then return nil end
            set = piece.set
        end
    end
    return set
end

-- A client passes by itself when its class cannot use the drop. So a real answer
-- is the sign that the class fits.
local function Wants(state, dropKey, guid)
    local row = state.answers and state.answers[dropKey] and state.answers[dropKey][guid]
    local index = type(row) == "table" and row.index
    return type(index) == "number" and index > 1
end

-- 2 or 4 when the drop completes that set for the candidate, else nil.
function Tier.Completes(state, dropKey, guid)
    local drop = state and state.drops and state.drops[dropKey]
    if not drop or not Wants(state, dropKey, guid) then return nil end
    local worn = Worn(state, guid)
    if not worn then return nil end
    local slots = TokenSlots(drop.itemID)
    local set
    if slots then
        set = TokenSet(worn, drop.itemID)
    else
        slots, set = LCLoot.EquipSlots(drop.itemID), SetOf(drop.itemID)
    end
    if not slots or not set then return nil end
    local n, free = 0, false
    for _, piece in pairs(worn) do
        if piece.set == set then n = n + 1 end
    end
    for _, slot in ipairs(slots) do
        if not worn[slot] or worn[slot].set ~= set then free = true end
    end
    return free and (n == 1 or n == 3) and n + 1 or nil
end

-- Whether a finished piece can come from this token. nil while it is unknown.
function Tier.FromToken(piece, token)
    local slots, own = TokenSlots(token), LCLoot.EquipSlots(piece)
    if not slots or not own or not SameSeason(token, piece) then return false end
    for _, slot in ipairs(slots) do
        if slot == own[1] then
            local set = SetOf(piece)
            return set and true or set
        end
    end
    return false
end
