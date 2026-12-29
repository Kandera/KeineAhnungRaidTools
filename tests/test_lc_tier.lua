-- Tier pieces, tokens and the set hint, on hand-built states with real item ids.
-- The set ids are made up: one per class and season is all that matters here.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local SET, OTHER_CLASS, OLD_SET = 2057, 2058, 1980
-- Season 2: token to piece pairs from a WowUtils sim. The curio fits every slot.
local CURIO, SHOULDER_TOKEN, HEAD_TOKEN = 270909, 270923, 270915
local HEAD, SHOULDER, CHEST, LEGS, HANDS = 271528, 271526, 271531, 271527, 271529
local WISHED_HEAD = 271438
-- Season 1 pieces, a plain helm, and three pieces the client does not know yet.
local OLD_TOKEN, OLD = 249347, { 249951, 249952, 249953 }
local PLAIN, LATE, LATE_TOO, LATE_WISH = 268229, 271600, 271602, 271601

local prevItems, prevPending = KARTTEST.items, KARTTEST.pendingItemLoads
KARTTEST.items, KARTTEST.pendingItemLoads = {}, {}

local function add(id, equipLoc, setID, cached)
    KARTTEST.AddItem({ id = id, name = "Item " .. id, classID = 4, subclassID = 2, equipLoc = equipLoc,
        bind = 1, quality = 4, ilvl = 300, setID = setID, cached = cached })
end
add(HEAD, "INVTYPE_HEAD", SET)
add(SHOULDER, "INVTYPE_SHOULDER", SET)
add(CHEST, "INVTYPE_ROBE", SET)
add(LEGS, "INVTYPE_LEGS", SET)
add(HANDS, "INVTYPE_HAND", SET)
add(WISHED_HEAD, "INVTYPE_HEAD", OTHER_CLASS)
add(OLD[1], "INVTYPE_SHOULDER", OLD_SET)
add(OLD[2], "INVTYPE_LEGS", OLD_SET)
add(OLD[3], "INVTYPE_HAND", OLD_SET)
add(PLAIN, "INVTYPE_HEAD", 0)
add(LATE, "INVTYPE_SHOULDER", SET, false)
add(LATE_TOO, "INVTYPE_HAND", SET, false)
add(LATE_WISH, "INVTYPE_HEAD", SET, false)

local sim = RaidSim.New({ { name = "Alric", rank = 2, class = "MAGE" } }, {
    "LootCouncilSession.lua", "LootCouncilComms.lua", "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua", "LootCouncilTrade.lua", "LootCouncilLoot.lua",
    "LootCouncilVote.lua", "LootCouncilTier.lua", "LootCouncilWishlist.lua",
})
local alric = sim.byName.Alric
local Tier = alric.KART.LCTier
local WHO = "Player-1-0A"
local refreshes = 0
local shown = true
alric.KART.LCPanel = { IsShown = function() return shown end, Refresh = function() refreshes = refreshes + 1 end }
-- RCLootCouncil's own table names the slot of a token.
alric.env.RCTokenTable = { [SHOULDER_TOKEN] = "ShoulderSlot", [HEAD_TOKEN] = "HeadSlot",
    [OLD_TOKEN] = "ChestSlot", [5] = "Trinket" }

local function link(id)
    return "|cnIQ4:|Hitem:" .. id .. "::::::::90:250::6:1:13335:::::|h[X]|h|r"
end

local function stateOf(drop, worn, index)
    local tier = {}
    for slot, id in pairs(worn or {}) do tier[slot] = link(id) end
    return {
        sessionId = "tier", raid = { [WHO] = true },
        drops = { d = { itemID = drop, link = link(drop) } },
        answers = { d = { [WHO] = { index = index or 2 } } },
        loadouts = { [WHO] = { tier = tier } },
    }
end

local function hint(...)
    local out
    local state = stateOf(...)
    RaidSim.As(alric, function() out = Tier.Completes(state, "d", WHO) end)
    return out
end

local function count(worn)
    local out
    RaidSim.As(alric, function() out = Tier.Pieces(stateOf(CURIO, worn), WHO) end)
    if not out then return nil end
    local n = 0
    for _ in pairs(out) do n = n + 1 end
    return n
end

local ok, err = xpcall(function()
    -- ===== The number in the column =======
    T.eq(count({}), 0, "nothing worn is zero pieces")
    T.eq(count({ [1] = PLAIN, [3] = SHOULDER, [7] = LEGS }), 2, "only set pieces count")
    T.eq(count({ [3] = OLD[1], [7] = OLD[2] }), 2, "last season's set counts while nothing newer is worn")
    T.eq(count({ [1] = HEAD, [3] = OLD[1], [7] = OLD[2] }), 1, "the newest set counts, two sets do not add up")
    RaidSim.As(alric, function()
        T.is_nil(Tier.Pieces({ loadouts = {} }, WHO), "no loadout is no number")
        T.is_nil(Tier.Pieces({ loadouts = { [WHO] = { tier = 2 } } }, WHO), "neither is a broken one")
    end)

    -- ===== A finished piece =======
    local one, three = { [3] = SHOULDER }, { [3] = SHOULDER, [7] = LEGS, [10] = HANDS }
    local two = { [3] = SHOULDER, [7] = LEGS }
    local four = { [1] = HEAD, [3] = SHOULDER, [7] = LEGS, [10] = HANDS }
    T.eq(hint(HEAD, one), 2, "a piece brings one to two")
    T.eq(hint(HEAD, three), 4, "a piece brings three to four")
    T.eq(hint(CHEST, three), 4, "a robe is a chest")
    T.is_nil(hint(HEAD, {}), "from none to one completes nothing")
    T.is_nil(hint(HEAD, two), "from two to three neither")
    T.is_nil(hint(CHEST, four), "nor from four to five")
    T.is_nil(hint(SHOULDER, three), "a slot with a piece of the set gains nothing")
    T.eq(hint(HEAD, { [1] = PLAIN, [3] = SHOULDER }), 2, "a plain helm leaves the slot free")
    T.is_nil(hint(WISHED_HEAD, three), "the piece of another class completes nothing")
    T.is_nil(hint(HEAD, { [3] = OLD[1], [7] = OLD[2], [10] = OLD[3] }), "old pieces are another set")
    T.is_nil(hint(PLAIN, one), "a drop without a set has no hint")

    -- ===== A token =======
    T.eq(hint(SHOULDER_TOKEN, { [1] = HEAD }), 2, "a token brings one to two")
    T.eq(hint(HEAD_TOKEN, three), 4, "a token brings three to four")
    T.is_nil(hint(SHOULDER_TOKEN, three), "its slot is taken")
    T.eq(hint(SHOULDER_TOKEN, { [1] = HEAD, [3] = OLD[1] }), 2, "an old piece leaves its slot free")
    T.eq(hint(CURIO, three), 4, "a token for every slot needs one free slot")
    T.eq(hint(CURIO, one), 2, "also for the second piece")
    T.is_nil(hint(CURIO, two), "but not for the third")
    T.is_nil(hint(CURIO, { [3] = OLD[1], [7] = OLD[2], [10] = OLD[3] }), "old pieces do not count for a new token")
    T.eq(hint(CURIO, { [1] = HEAD, [3] = OLD[1], [7] = OLD[2] }), 2, "one new piece beside old ones is the first")
    T.is_nil(hint(CURIO, { [1] = WISHED_HEAD, [3] = SHOULDER, [7] = LEGS, [10] = HANDS }),
        "two sets of one season are unclear")
    T.is_nil(hint(OLD_TOKEN, one), "a token of last season does not count this season's pieces")
    T.is_nil(hint(HEAD_TOKEN, three, 1), "who passed, by hand or by class, needs no hint")
    T.is_nil(hint(5, three), "a trinket token is no tier token")
    alric.env.RCTokenTable = false
    T.is_nil(hint(HEAD_TOKEN, three), "without RCLootCouncil the slot of a token is unknown")
    T.eq(hint(CURIO, three), 4, "the curio is still known")
    alric.env.RCTokenTable = { [HEAD_TOKEN] = "HeadSlot" }
    local waiting = stateOf(HEAD_TOKEN, three)
    waiting.answers = {}
    RaidSim.As(alric, function()
        T.is_nil(Tier.Completes(waiting, "d", WHO), "nobody knows yet whether a waiting raider can use it")
        T.is_nil(Tier.Completes(stateOf(HEAD, three), "gone", WHO), "an unknown drop has no hint")
    end)

    -- ===== Not loaded yet =======
    local late = { [3] = LATE, [7] = LEGS, [10] = LATE_TOO }
    T.is_nil(count(late), "an unknown piece leaves the number open")
    T.is_nil(hint(HEAD, late), "and gives no hint")
    T.eq(#(KARTTEST.pendingItemLoads[LATE] or {}), 1, "the client is asked for it once")
    for _, id in ipairs({ LATE, LATE_TOO }) do
        KARTTEST.items[id].cached = true
        for _, row in ipairs(KARTTEST.pendingItemLoads[id]) do RaidSim.As(alric, row.fn) end
        KARTTEST.AdvanceTime(0.1)
    end
    KARTTEST.AdvanceTime(0.3)
    T.eq(refreshes, 1, "two pieces that arrive shortly after another repaint the panel once")
    T.eq(count(late), 3, "then the piece counts")
    T.eq(hint(HEAD, late), 4, "and so does the hint")
    T.is_nil(count({ [3] = 999999 }), "an id that is no item stays open")
    T.is_nil(KARTTEST.pendingItemLoads[999999], "and is not asked for")

    -- ===== A wish for a finished piece on a token =======
    local wishes, sims = {}, nil
    alric.env.WowUtilsAPI = { GetWishlist = function() return wishes end,
        GetDroptimizers = function() return sims end }
    local seq = 0
    local function wished(drop, ...)
        seq, wishes = seq + 1, {}
        for i, id in ipairs({ ... }) do
            wishes[i] = { itemId = id, difficultyId = 16, priority = "P" .. i, priorityId = i }
        end
        local state = stateOf(drop)
        state.sessionId = "wish" .. seq
        local function ask()
            local hit
            RaidSim.As(alric, function() hit = alric.KART.LCWishlist.Find(state, "d", WHO) end)
            return hit and hit.label
        end
        return ask(), ask, state.answers.d[WHO]
    end
    T.eq(wished(CURIO, WISHED_HEAD), "P1", "a wish for the head counts for the curio")
    T.eq(wished(HEAD_TOKEN, SHOULDER, WISHED_HEAD), "P2", "a token takes the wish for its own slot")
    T.eq(wished(CURIO, WISHED_HEAD, CURIO), "P2", "a wish for the token itself goes first")
    local before, repeated, answer = wished(HEAD_TOKEN, WISHED_HEAD)
    answer.index = 1
    T.eq(before, "P1", "a token of another class group is known by the pass")
    T.is_nil(repeated(), "so the wish goes away with it")
    before, repeated, answer = wished(HEAD_TOKEN, HEAD_TOKEN)
    answer.index = 1
    T.eq(repeated(), before, "a wish for the drop itself stays after a pass")
    sims = { specs = { { { items = { [WISHED_HEAD] = {
        { difficultyId = 16, sourceItem = { itemId = HEAD_TOKEN } },
    } } } } } }
    before, repeated, answer = wished(HEAD_TOKEN, WISHED_HEAD)
    answer.index = 1
    T.eq(repeated(), before, "so does one whose sim names this token")
    sims = nil
    T.is_nil(wished(CURIO, OLD[1]), "last season's piece does not come from this token")
    T.is_nil(wished(CURIO, PLAIN), "nor does a plain helm")
    T.is_nil(wished(PLAIN, WISHED_HEAD), "a plain drop is no token")

    local label, again = wished(CURIO, LATE_WISH)
    T.is_nil(label, "a wished piece the client does not know yet shows nothing")
    T.eq(#(KARTTEST.pendingItemLoads[LATE_WISH] or {}), 1, "and is asked for")
    KARTTEST.items[LATE_WISH].cached = true
    shown = false
    for _, row in ipairs(KARTTEST.pendingItemLoads[LATE_WISH]) do RaidSim.As(alric, row.fn) end
    KARTTEST.AdvanceTime(0.4)
    T.eq(refreshes, 1, "a closed panel is not painted")
    T.eq(again(), "P1", "once it is there the wish shows, the miss was not kept")
end, debug.traceback)

KARTTEST.items, KARTTEST.pendingItemLoads = prevItems, prevPending
if not ok then error(err, 0) end
