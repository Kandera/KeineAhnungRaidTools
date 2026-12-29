-- What WowUtils knows about a candidate and a drop: the wish and the best sim
-- gain. Read only, nothing is sent or saved. A missing, changed or broken
-- WowUtils means there is nothing to show, never an error.
local addonName, KART = ...
if KART.IS_FOREVER then return end

KART.LCWishlist = KART.LCWishlist or {}
local Wishlist = KART.LCWishlist
local Tier = KART.LCTier
local KAUtil = LibStub("KAUtil-1.0")

-- Enum.ItemCreationContext (Enum.lua:5175) to the raid's DifficultyID. The
-- context is the twelfth number of the link, before the bonus count.
local DIFFICULTY = { [3] = 14, [4] = 17, [5] = 15, [6] = 16 }
local CONTEXT = "item:" .. ("[^:]*:"):rep(11) .. "(%d+)"

-- One session at a time. Each candidate is asked for once, also when WowUtils
-- has nothing: every getter returns a deep copy.
local session, people, found

local function Tab(value)
    return type(value) == "table" and value or {}
end

local function Ask(getter, guid)
    -- pcall also takes a getter that is missing.
    local ok, data = pcall(Tab(WowUtilsAPI)[getter], guid)
    return ok and data or nil
end

-- GetDroptimizers is specs[specId][simId].
local function SimList(data)
    local list = {}
    for _, bySim in pairs(Tab(Tab(data).specs)) do
        for _, sim in pairs(Tab(bySim)) do
            if type(sim) == "table" and type(sim.items) == "table" then list[#list + 1] = sim end
        end
    end
    return list
end

local function Candidate(guid)
    if not people[guid] then
        local test = KART.LCTest and KART.LCTest.Wishes(guid)
        people[guid] = {
            wishes = Tab(test and test.wishlist or Ask("GetWishlist", guid)),
            sims = SimList(test and test.droptimizers or Ask("GetDroptimizers", guid)),
        }
    end
    return people[guid]
end

-- QE Live sends a percentage. Raidbots sends the gain and the baseline.
local function Percent(sim, entry)
    if type(entry.gainPercent) == "number" then return entry.gainPercent end
    if type(entry.gain) ~= "number" or type(sim.baseline) ~= "number" or sim.baseline <= 0 then return nil end
    return entry.gain / sim.baseline * 100
end

-- The highest wish for one of these items at this difficulty.
local function BestWish(wishes, ids, difficulty)
    local best, bestRank
    for _, wish in pairs(wishes) do
        if type(wish) == "table" and wish.difficultyId == difficulty and ids[wish.itemId]
            and KAUtil.ReadableString(wish.priority) then
            local rank = type(wish.priorityId) == "number" and wish.priorityId or 90
            if not best or rank < bestRank then best, bestRank = wish, rank end
        end
    end
    return best, bestRank
end

local function Read(candidate, itemID, difficulty)
    local hit, pieces = {}, {}
    for _, sim in ipairs(candidate.sims) do
        for id, entries in pairs(sim.items) do
            for _, entry in pairs(Tab(entries)) do
                -- A tier token has no sim of its own. Its pieces name it.
                local source = Tab(Tab(entry).sourceItem)
                local fromToken = source.itemId == itemID and not source.catalyst
                if fromToken then pieces[id] = true end
                if (fromToken or id == itemID) and Tab(entry).difficultyId == difficulty then
                    local gain = Percent(sim, entry)
                    if gain and (not hit.gain or gain > hit.gain) then
                        hit.gain, hit.simmedAt = gain, sim.simmedAt
                    end
                end
            end
        end
    end
    -- So does the season's tier set, without a sim. A piece the client does not
    -- know yet leaves the result open.
    local open = false
    for _, wish in pairs(candidate.wishes) do
        local id = Tab(wish).itemId
        local fromToken = Tier.FromToken(id, itemID)
        if fromToken and not pieces[id] then pieces[id] = "slot" end
        if fromToken == nil then open = true end
    end
    local wish, rank = BestWish(candidate.wishes, { [itemID] = true }, difficulty)
    if not wish then
        wish, rank = BestWish(candidate.wishes, pieces, difficulty)
        hit.bySlot = wish and pieces[wish.itemId] == "slot"
    end
    if wish then
        hit.label, hit.rank, hit.note = wish.priority, rank, KAUtil.ReadableString(wish.note)
    end
    return (hit.label or hit.gain) and hit or false, open
end

local function Enter(state)
    if type(state) ~= "table" or type(state.sessionId) ~= "string" then return false end
    if session ~= state.sessionId then
        session, people, found = state.sessionId, {}, {}
    end
    return true
end

-- Whether WowUtils holds anything for a candidate of this session.
function Wishlist.Any(state)
    if not Enter(state) then return false end
    for guid in pairs(Tab(state.raid)) do
        if not KAUtil.IsSecret(guid) then
            local candidate = Candidate(guid)
            if next(candidate.wishes) or candidate.sims[1] then return true end
        end
    end
    return false
end

-- The cell: the label, or the sim gain of a candidate who only has sims.
function Wishlist.Short(wish)
    return wish.label and (wish.label:gsub("|", "||")) or string.format("%+.1f%%", wish.gain)
end

-- Sims sort behind every wish, the best gain first, and before no data at 100.
function Wishlist.SortRank(wish)
    return wish.rank or 99 - math.max(-0.9, math.min(wish.gain / 100, 5))
end

-- { label, rank, note, gain, simmedAt } at the drop's own difficulty, or nil.
function Wishlist.Find(state, dropKey, guid)
    if KAUtil.IsSecret(guid) or not guid or not Enter(state) then return nil end
    local drop = Tab(Tab(state.drops)[dropKey])
    local link = KAUtil.ReadableString(drop.link)
    local difficulty = link and DIFFICULTY[tonumber(link:match(CONTEXT))]
    if not difficulty or type(drop.itemID) ~= "number" then return nil end
    found[dropKey] = found[dropKey] or {}
    local hit = found[dropKey][guid]
    if hit == nil then
        local open
        hit, open = Read(Candidate(guid), drop.itemID, difficulty)
        if not open then found[dropKey][guid] = hit end
    end
    -- A token serves only some classes, and the others pass by themselves. Their
    -- wish for that slot is not for this token.
    local answer = Tab(Tab(Tab(state.answers)[dropKey])[guid])
    if hit and hit.bySlot and answer.index == 1 then return nil end
    return hit or nil
end
