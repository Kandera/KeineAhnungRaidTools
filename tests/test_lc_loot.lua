-- luacheck: globals print
-- Stufe 4: the drop list, the group roll, and one pass answer.
-- Time moves only through KARTTEST.AdvanceTime. No visible frame.
-- The switch ships off. That case is first: no roll, no council event, no timer.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"
local BENCH = "Player-1096-0BEEF001"
local TRANSMOG = 4

local ENC = 3172
local WIPE = 3173
local EMPTY = 3174
local NILENC = 3175
local WIN = 3176
local QA = 3177
local QB = 3178
local EA = 3179
local EB = 3180
local UNCLEAR = 3181
local ROW = 3182
local WINDOW = 3183
local OLD = 3184
local NEW = 3185
local RING = 3186

local PLATE = 248111
local RECIPE = 248222
local MOUNT = 248333
local BOE = 248444
local LATE = 248555
local OKAY = 248666
local TOKEN = 248777
local UNBOUND = 248888
local WEAPON = 248999
local CLOAK = 249000

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootHistoryRC.lua",
})

local realPrint = print
local notices = {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
    local text = table.concat(parts, "\t")
    if text:find("Der nächste Kill öffnet sich", 1, true) then return end
    if text:find("Leaving the roll up", 1, true)
        or text:find("Der Wurf bleibt liegen", 1, true)
        or text:find("Unclear drops were counted", 1, true)
        or text:find("Unklare Drops wurden", 1, true)
        or text:find("missing from the council", 1, true)
        or text:find("fehlen im Council", 1, true) then
        notices[#notices + 1] = text
        return
    end
    return realPrint(...)
end

local realBagTip = C_TooltipInfo and C_TooltipInfo.GetBagItem
local realItemTip = C_TooltipInfo and C_TooltipInfo.GetItemByID
local realToken = UnitTokenFromGUID
local realConnected = UnitIsConnected
local realPosition = UnitPosition
local prevClasses = ITEM_CLASSES_ALLOWED
local realSecret = _G.issecretvalue
local realLockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown

local function restore()
    print = realPrint
    _G.UnitTokenFromGUID = realToken
    _G.UnitIsConnected = realConnected
    _G.UnitPosition = realPosition
    if realItemTip then C_TooltipInfo.GetItemByID = realItemTip end
    _G.ITEM_CLASSES_ALLOWED = prevClasses
    if C_ChatInfo then C_ChatInfo.InChatMessagingLockdown = realLockdown end
    if sim then sim.failCallback = nil end
    if KARTTEST.instance then KARTTEST.instance.instanceType = "raid" end
    KARTTEST.inGuildGroup = nil
    KARTTEST.position = nil
    KARTTEST.containSpec = nil
    KARTTEST.encounterDrops = {}
    KARTTEST.rolls = {}
    KARTTEST.lootRolls = {}
    KARTTEST.popupHides = {}
    KARTTEST.secretValues = {}
    KARTTEST.inventory = {}
    KARTTEST.bags = {}
    KARTTEST.bagTradeTime = {}
    if C_TooltipInfo and realBagTip then C_TooltipInfo.GetBagItem = realBagTip end
    _G.issecretvalue = realSecret
    KARTTEST.restrictions = {}
    if bramor and bramor.member then bramor.member.offline = false end
    if sim then
        for _, client in ipairs(sim.clients) do
            if client.name == "Sinja" and client.member then client.member.guid = SINJA end
        end
    end
    local late = KARTTEST.items and KARTTEST.items[LATE]
    if late then late.cached = true end
    if sim then
        for _, client in ipairs(sim.clients) do
            if client.env.KART_Settings then
                client.env.KART_Settings.kartCouncilActive = false
                client.env.KART_Settings.lcAutoPass = nil
            end
            client.KART.LC.Reset()
            client.KART.LCLoot.Reset()
        end
    end
end

local function key(itemID, copy, enc, at)
    return "k" .. itemID .. "c" .. copy .. "e" .. enc .. "t" .. at
end

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
        end)
    end
end

local function sheet(distributor)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = distributor })
    end
end

local function refill()
    -- PLAYER_ENTERING_WORLD clamps ChatThrottleLib for five seconds. A burst
    -- that queues one message also keeps every later send queued until an
    -- OnUpdate sees an empty pipe. These cases are about the council row, and
    -- a booted client has already been sitting, with nothing left to send.
    for _, client in ipairs(sim.clients) do
        local ctl = client.CTL
        if ctl then
            ctl.HardThrottlingBeginTime = -math.huge
            ctl.avail = ctl.BURST
            ctl.bQueueing = false
            if ctl.Frame then ctl.Frame:Hide() end
            if ctl.Prio then
                for _, prio in pairs(ctl.Prio) do
                    prio.ByName = {}
                    prio.avail = 0
                    if prio.Ring then prio.Ring.pos = nil end
                    if prio.Blocked then prio.Blocked.pos = nil end
                end
            end
        end
    end
end

local function reset()
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
        client.KART.LCLoot.Reset()
    end
    RaidSim.ClearLog(sim)
end

-- The kill as it was numbered: still waiting, or already the open session.
local function queued(id)
    local rows = merrit.KART.LCLoot.Queue()
    for i = 1, #rows do
        if rows[i].encounterID == id then return rows[i] end
    end
    local state = merrit.KART.LC.State()
    if not state or state.closed or state.encounter ~= id then return nil end
    local keys = {}
    for i, drop in ipairs(state.log[1].drops) do
        keys[i] = "k" .. drop.itemID .. "c" .. drop.copy .. "e" .. id .. "t" .. state.killedAt
    end
    return { encounterID = id, killedAt = state.killedAt, drops = keys }
end

local function nkeys(t)
    local n = 0
    if type(t) == "table" then
        for _ in pairs(t) do n = n + 1 end
    end
    return n
end

local function countKind(state, kind)
    local n = 0
    local log = state and state.log or {}
    for i = 1, #log do
        if log[i].kind == kind and not log[i].skipped then n = n + 1 end
    end
    return n
end

local function answer(client, dropKey, guid)
    local state = client.KART.LC.State()
    local rows = state and state.answers and state.answers[dropKey]
    return rows and rows[guid] or nil
end

-- last is the last kill's session id. Fields, because the case function is at
-- its upvalue limit.
sim.prior = {}
local function encounter(client, id, success)
    local when
    refill()
    RaidSim.As(client, function()
        when = GetServerTime()
        KARTTEST.FireEvent("ENCOUNTER_END", id, "Boss", 16, 20, success)
    end)
    if success == 1 then sim.prior.last = "e" .. id .. "t" .. when end
    return when
end

-- The kill and the second read two seconds later. That one stages the kill when
-- the list did not change, and an unchanged list is what most cases have.
function sim.prior.kill(client, id, success)
    local when = encounter(client, id, success)
    KARTTEST.AdvanceTime(2)
    return when
end

local function roll(client, id)
    RaidSim.As(client, function()
        KARTTEST.FireEvent("START_LOOT_ROLL", id, 0, nil)
    end)
    KARTTEST.AdvanceTime(0.05)
end

local function arm(id, link, canNeed, canGreed)
    KARTTEST.rolls[id] = { link = link, canNeed = canNeed, canGreed = canGreed }
    return id
end

local function expect(id, kind, unit, label)
    local row = KARTTEST.lootRolls[#KARTTEST.lootRolls]
    T.eq(row and row.rollID, id, label .. " roll")
    T.eq(row and row.rollType, kind, label .. " type")
    T.eq(row and row.by, unit, label .. " unit")
end

local function quiet(before, label)
    T.eq(#KARTTEST.lootRolls, before, label)
end

local function usable(client, link)
    local result
    RaidSim.As(client, function()
        result = client.KART.LCRelevance.Usable(link)
    end)
    return result
end

-- The last kill opened its session by itself.
local function start()
    local state = merrit.KART.LC.State()
    return state ~= nil and not state.closed and state.sessionId == sim.prior.last
end

function sim.prior.finish()
    local ok
    refill()
    RaidSim.As(merrit, function()
        local cur = merrit.KART.LC.State()
        ok = merrit.KART.LC.Broadcast({
            kind = "CL_ENDED",
            logNo = (cur.logNo or 0) + 1,
            generation = cur.generation,
            sessionId = cur.sessionId,
        })
    end)
    return ok
end

-- An earlier kill's session is open, so the next kill waits until prior.finish.
function sim.prior.open()
    local BEFORE = 3399
    KARTTEST.encounterDrops[BEFORE] = {
        { lootListKey = 1, itemHyperlink = KARTTEST.items[PLATE].link },
    }
    sim.prior.kill(merrit, BEFORE, 1)
    T.eq(start(), true, "the earlier session is open")
end

-- What the tooltip says about this character.
function sim.prior.tooltip()
    local toolID = 249400
    local function gear(name, classID, subclassID, equipLoc, more)
        toolID = toolID + 1
        local def = {
            id = toolID, name = name, classID = classID, subclassID = subclassID,
            bind = 1, equipLoc = equipLoc, quality = 4, ilvl = 200,
        }
        for field, value in pairs(more) do def[field] = value end
        return KARTTEST.AddItem(def).link
    end
    local notMage, notKnight = { MAGE = true }, { DEATHKNIGHT = true }
    local bow = gear("Bow", 2, 2, "INVTYPE_RANGED", { cannotEquip = notKnight })
    T.eq(usable(bramor, bow), false, "a bow is not for the death knight")
    T.eq(usable(alric, bow), true, "the same bow stays open for a class whose tooltip accepts it")
    local shield = gear("Shield", 4, 6, "INVTYPE_SHIELD", { cannotEquip = notMage })
    T.eq(usable(alric, shield), false, "a shield is not for the mage")
    T.eq(usable(bramor, shield), true, "a shield the tooltip accepts stays open")
    T.eq(usable(bramor, gear("Vest", 4, 2, "INVTYPE_CHEST", { cannotEquip = {} })), false,
        "leather is a pass for plate although the tooltip accepts it")
    T.eq(usable(bramor, gear("Charm", 4, 0, "INVTYPE_TRINKET", { cannotEquip = notKnight })), true,
        "a trinket has no weapon or armor type to refuse")
    T.eq(usable(bramor, gear("Cape", 4, 1, "INVTYPE_CLOAK", { cannotEquip = notKnight })), true,
        "a cloak has no armor type to refuse")
    T.eq(usable(bramor, gear("Plans", 9, 4, "", { cannotEquip = notKnight })), true,
        "a recipe that shows the bow it makes stays open")
    T.eq(usable(alric, gear("Pattern", 9, 1, "", { requires = { ["Requires Tailoring (75)"] = false } })), true,
        "a missing profession is not a pass")
    T.eq(usable(alric, gear("Ring", 4, 0, "INVTYPE_FINGER", { requires = { ["Requires Level 90"] = false } })), true,
        "a missing level is not a pass")
    local bare = gear("Staff", 2, 10, "INVTYPE_2HWEAPON", { classesAllowed = { "Priest" } })
    T.eq(usable(alric, bare), false, "a staff for priests is not for the mage")
    _G.ITEM_CLASSES_ALLOWED = "%s"
    T.eq(usable(alric, bare), true, "a template without words names no class line")
    _G.ITEM_CLASSES_ALLOWED = prevClasses

    -- A value the client hides is not a verdict: a hidden false, line type, or class text.
    for _, case in ipairs({
        { bramor, bow, false }, { bramor, bow, Enum.TooltipDataLineType.EquipSlot },
        { alric, bare, false }, { alric, bare, "Classes: Priest" },
    }) do
        T.eq(usable(case[1], case[2]), false, "a readable tooltip passes " .. tostring(case[3]))
        KARTTEST.secretValues[case[3]] = true
        T.eq(usable(case[1], case[2]), true, "a hidden value stays open " .. tostring(case[3]))
        KARTTEST.secretValues[case[3]] = nil
    end
    local realTip = C_TooltipInfo.GetItemByID
    C_TooltipInfo.GetItemByID = function()
        return { lines = { { type = Enum.TooltipDataLineType.EquipSlot, leftText = "Ranged" } } }
    end
    T.eq(usable(bramor, bow), true, "a line without the field stays open")
    C_TooltipInfo.GetItemByID = function()
        return { lines = { { type = 0, leftText = "Classes: Priest", usable = false } } }
    end
    T.eq(usable(alric, bare), true, "only a requirement line can be the class line")
    C_TooltipInfo.GetItemByID = function() return nil end
    T.eq(usable(bramor, bow), true, "no tooltip stays open")
    C_TooltipInfo.GetItemByID = realTip
end

local nextRoll = 0
local function rollId()
    nextRoll = nextRoll + 1
    return nextRoll
end

local ok, err = xpcall(function()
    -- A reload fires PLAYER_ENTERING_WORLD, and that asks the live restriction
    -- state. A table left by an earlier file must not close this raid's gate.
    KARTTEST.restrictions = {}
    local plate = KARTTEST.AddItem({
        id = PLATE, name = "Plate", classID = 4, subclassID = 4,
        bind = 1, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })
    local recipe = KARTTEST.AddItem({
        id = RECIPE, name = "Recipe", classID = 9, subclassID = 0,
        bind = 2, quality = 3, ilvl = 1,
    })
    local mount = KARTTEST.AddItem({
        id = MOUNT, name = "Mount", classID = 15, subclassID = 5,
        bind = 1, quality = 4, ilvl = 1,
    })
    local boe = KARTTEST.AddItem({
        id = BOE, name = "BoE", classID = 4, subclassID = 4,
        bind = 2, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })
    KARTTEST.AddItem({
        id = LATE, name = "Late", classID = 4, subclassID = 4,
        bind = 1, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })
    local okayItem = KARTTEST.AddItem({
        id = OKAY, name = "Okay", classID = 4, subclassID = 0,
        bind = 1, equipLoc = "INVTYPE_FINGER", quality = 4, ilvl = 200,
    })
    local tokenItem = KARTTEST.AddItem({
        id = TOKEN, name = "Token", classID = 4, subclassID = 0,
        bind = 1, equipLoc = "INVTYPE_FINGER", quality = 4, ilvl = 200,
        classesAllowed = { "Mage" },
    })
    local weaponItem = KARTTEST.AddItem({
        id = WEAPON, name = "Axe", classID = 2, subclassID = 1,
        bind = 1, equipLoc = "INVTYPE_WEAPON", quality = 4, ilvl = 200,
    })
    local cloakItem = KARTTEST.AddItem({
        id = CLOAK, name = "Cloak", classID = 4, subclassID = 1,
        bind = 1, equipLoc = "INVTYPE_CLOAK", quality = 4, ilvl = 200,
    })
    KARTTEST.AddItem({
        id = UNBOUND, name = "Unbound", classID = 4, subclassID = 4,
        equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
    })

    -- ===== Switch off -----------------------------------------------------------------
    T.eq(bramor.env.KART_Settings.kartCouncilActive, false, "the council ships off")
    T.eq(bramor.KART.Defaults.lcAutoPass, true, "the personal pass ships on")
    T.eq(bramor.KART.Defaults.lcAutoSendSheet, true, "automatic send ships on")
    T.eq(bramor.env.KART_Settings.lcAutoPass, true, "a fresh character receives the personal pass")
    KARTTEST.encounterDrops[ENC] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local offRoll = rollId()
    arm(offRoll, plate.link, true, true)
    KARTTEST.lootRolls = {}
    RaidSim.ClearLog(sim)
    local timers = #KARTTEST.timers
    encounter(bramor, ENC, 1)
    roll(bramor, offRoll)
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", offRoll, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.lootRolls, 0, "the switch off does not roll")
    T.eq(#KARTTEST.confirmedRolls, 0, "the switch off does not confirm a roll")
    T.eq(#KARTTEST.timers, timers, "the switch off arms no timer")
    T.eq(#RaidSim.Sent(sim, "CL_"), 0, "the switch off sends no council event")
    T.eq(#bramor.KART.LCLoot.Queue(), 0, "the switch off queues nothing")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "the switch off leaves the distributor's queue empty")
    T.is_nil(bramor.KART.LC.State(), "the switch off opens no session")
    T.eq(#notices, 0, "the switch off prints no pass reason")

    -- ===== Opt in ---------------------------------------------------------------------
    flag(true)
    sheet(MERRIT)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.lcAutoPass = true
    end
    KARTTEST.inGuildGroup = true
    -- A false from DoesItemContainSpec must not become a pass. The armor rule
    -- is what decides plate, and a ring stays open.
    KARTTEST.containSpec = function() return false end

    -- ===== Numbering ------------------------------------------------------------------
    KARTTEST.encounterDrops[ENC] = {
        { lootListKey = 1, itemHyperlink = plate.link },
        { lootListKey = 2, itemHyperlink = mount.link },
        { lootListKey = 3, itemHyperlink = plate.link },
        { lootListKey = 4, itemHyperlink = recipe.link },
        { lootListKey = 5, itemHyperlink = boe.link },
    }
    local killedAt = sim.prior.kill(merrit, ENC, 1)
    local k1 = key(PLATE, 1, ENC, killedAt)
    local k2 = key(PLATE, 2, ENC, killedAt)
    local kr = key(RECIPE, 1, ENC, killedAt)
    local km = key(MOUNT, 1, ENC, killedAt)
    local kb = key(BOE, 1, ENC, killedAt)
    T.eq(merrit.KART.LCSession.DropKey(PLATE, 1, ENC, killedAt), k1,
        "DropKey is the plan's key")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "no kill is waiting")
    local q = { queued(ENC) }
    T.eq(q[1].encounterID, ENC, "the opened kill is this encounter")
    T.eq(q[1].killedAt, killedAt, "the opened kill uses the server clock")
    T.eq(#q[1].drops, 3, "two plates and the recipe are numbered")
    T.eq(q[1].drops[1], k1, "the first plate is copy 1")
    T.eq(q[1].drops[2], k2, "the second plate is copy 2")
    T.eq(q[1].drops[3], kr, "the recipe is a council drop")
    T.eq(start(), true, "the kill opens its session by itself")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), 1, "the kill sends one open")

    KARTTEST.encounterDrops[WIPE] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    sim.prior.kill(merrit, WIPE, 0)
    T.is_nil(queued(WIPE), "a wipe queues nothing")
    T.eq(merrit.KART.LC.State().encounter, ENC, "the kill is still the open encounter")

    -- ===== Rolls ----------------------------------------------------------------------
    local holderNeed = rollId()
    local holderGreed = rollId()
    local holderNeither = rollId()
    local holderRecipe = rollId()
    local holderMount = rollId()
    local holderBoe = rollId()
    local holderNil = rollId()
    local merritPlate = rollId()
    local alricPlate = rollId()
    local alricRecipe = rollId()
    local alricMount = rollId()
    local alricBoe = rollId()
    local alricNil = rollId()
    arm(holderNeed, plate.link, true, true)
    arm(holderGreed, plate.link, false, true)
    arm(holderNeither, plate.link, false, false)
    arm(holderRecipe, recipe.link, true, true)
    arm(holderMount, mount.link, true, true)
    arm(holderBoe, boe.link, true, true)
    arm(holderNil, nil, true, true)
    arm(merritPlate, plate.link, true, true)
    arm(alricPlate, plate.link, true, true)
    arm(alricRecipe, recipe.link, true, true)
    arm(alricMount, mount.link, true, true)
    arm(alricBoe, boe.link, true, true)
    arm(alricNil, nil, true, true)

    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderNeed), true, "a cached plate can be taken")
    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderRecipe), true, "a boss recipe can be taken")
    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderMount), false, "a mount is not council loot")
    T.eq(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderBoe), false, "a boe is not council loot")
    T.is_nil(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderNil), "a missing link is unknown")
    -- A council plate whose link the client keeps secret. Its own string, so
    -- only this link is marked. Read openly it would be taken.
    local secretLink = "|cffa335ee|Hitem:" .. PLATE .. "::::::::80:268::14:1:9999:::::|h[Plate]|h|r"
    KARTTEST.secretValues[secretLink] = true
    local holderSecret = arm(rollId(), secretLink, true, true)
    local holderThrows = arm(rollId(), plate.link, true, true)
    local holderConfirm = arm(rollId(), plate.link, true, true)
    local rollWatch = { ["@LootCouncilRelevance.lua"] = true, ["@LootCouncilLoot.lua"] = true }
    local secretOk, secretWhere = KARTTEST.NoBareSecretCompare(rollWatch, function()
        T.is_nil(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderSecret), "a secret link is unknown")
        T.eq(merrit.KART.LCRelevance.RowFate(secretLink), "unread", "a secret link is not read")
        T.is_nil(merrit.KART.LCRelevance.RollLink(holderSecret), "the roll link reads a secret as no link")
    end)
    T.eq(secretOk, true, "a secret roll link is never compared bare (" .. tostring(secretWhere) .. ")")
    local realLink = _G.GetLootRollItemLink
    local throwsFor = { [holderThrows] = true }
    _G.GetLootRollItemLink = function(id)
        if throwsFor[id] then error("roll link refused") end
        return realLink(id)
    end
    T.is_nil(merrit.KART.LCRelevance.CouncilCouldTakeRoll(holderThrows), "a link that throws is unknown")

    local savedClasses = ITEM_CLASSES_ALLOWED
    _G.ITEM_CLASSES_ALLOWED = "Classes: %1$s"
    T.eq(usable(alric, tokenItem.link), true, "a mage is named on the class line")
    T.eq(usable(merrit, tokenItem.link), false, "a druid is outside the class line")
    _G.ITEM_CLASSES_ALLOWED = savedClasses
    T.eq(usable(bramor, plate.link), true, "plate fits the death knight")
    T.eq(usable(alric, plate.link), false, "plate does not fit the mage")
    T.eq(usable(alric, okayItem.link), true, "a ring stays open when the spec check is false")
    T.eq(usable(alric, weaponItem.link), true, "a weapon stays open when the spec check is false")
    T.eq(usable(bramor, cloakItem.link), true, "a cloak stays open for plate")
    T.eq(usable(merrit, cloakItem.link), true, "a cloak stays open for leather")
    sim.prior.tooltip()

    KARTTEST.lootRolls = {}
    RaidSim.ClearLog(sim)
    roll(bramor, holderNeed)
    expect(holderNeed, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs")
    local confirms = #KARTTEST.confirmedRolls
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", holderNeed, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, confirms + 1, "the holder confirms the need")
    T.eq(KARTTEST.confirmedRolls[#KARTTEST.confirmedRolls].rollID, holderNeed, "the confirm is that roll")
    T.eq(KARTTEST.confirmedRolls[#KARTTEST.confirmedRolls].roll, LOOT_ROLL_TYPE_NEED, "the confirm repeats need")
    T.eq(KARTTEST.confirmedRolls[#KARTTEST.confirmedRolls].by, bramor.unit, "the holder confirms it")
    RaidSim.As(alric, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", holderNeed, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, confirms + 1, "another client does not confirm the holder's roll")
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", holderNeed, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, confirms + 1, "the same roll is confirmed once")
    roll(bramor, holderGreed)
    expect(holderGreed, LOOT_ROLL_TYPE_GREED, bramor.unit, "the holder greeds when need is refused")
    local held = #KARTTEST.lootRolls
    roll(bramor, holderNeither)
    quiet(held, "the holder does not pass when neither roll is offered")
    local holderTransmog = rollId()
    arm(holderTransmog, plate.link, false, false)
    KARTTEST.rolls[holderTransmog].canTransmog = true
    roll(bramor, holderTransmog)
    expect(holderTransmog, TRANSMOG, bramor.unit, "the holder takes transmog when need and greed are closed")
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", holderTransmog, TRANSMOG, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, confirms + 2, "the holder confirms transmog")
    T.eq(KARTTEST.confirmedRolls[#KARTTEST.confirmedRolls].roll, TRANSMOG,
        "the confirm repeats transmog")
    roll(bramor, holderRecipe)
    expect(holderRecipe, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs a recipe")
    held = #KARTTEST.lootRolls
    roll(bramor, holderMount)
    quiet(held, "the holder leaves a mount on the window")
    roll(bramor, holderBoe)
    quiet(held, "the holder leaves a boe on the window")
    roll(bramor, holderNil)
    quiet(held, "the holder does not roll an unknown item")
    local rolledOk, rolledWhere = KARTTEST.NoBareSecretCompare(rollWatch, function()
        roll(bramor, holderSecret)
    end)
    T.eq(rolledOk, true, "rolling a secret link compares nothing bare (" .. tostring(rolledWhere) .. ")")
    quiet(held, "the holder leaves a secret link on the window")
    roll(bramor, holderThrows)
    quiet(held, "the holder leaves a link that throws on the window")
    roll(bramor, holderConfirm)
    expect(holderConfirm, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs before the link turns unreadable")
    local confirmsBefore = #KARTTEST.confirmedRolls
    throwsFor[holderConfirm] = true
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", holderConfirm, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, confirmsBefore, "a confirm whose link throws is left to the player")
    _G.GetLootRollItemLink = realLink
    KARTTEST.secretValues[secretLink] = nil

    roll(merrit, merritPlate)
    expect(merritPlate, LOOT_ROLL_TYPE_PASS, merrit.unit, "the distributor passes")
    roll(alric, alricPlate)
    expect(alricPlate, LOOT_ROLL_TYPE_PASS, alric.unit, "another raider passes")
    local alricTransmog = rollId()
    arm(alricTransmog, plate.link, false, false)
    KARTTEST.rolls[alricTransmog].canTransmog = true
    roll(alric, alricTransmog)
    expect(alricTransmog, LOOT_ROLL_TYPE_PASS, alric.unit, "only the holder takes transmog")
    roll(alric, alricRecipe)
    expect(alricRecipe, LOOT_ROLL_TYPE_PASS, alric.unit, "a recipe follows the same pass rule")
    held = #KARTTEST.lootRolls
    roll(alric, alricMount)
    quiet(held, "a mount is not passed")
    roll(alric, alricBoe)
    quiet(held, "a boe is not passed")
    roll(alric, alricNil)
    quiet(held, "an unknown item is not passed")
    T.eq(#RaidSim.Sent(sim, "CL_"), 0, "a roll sends no council event")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), 0, "a roll does not open a session")
    T.eq(start(), true, "rolls leave the session open")

    -- ===== One reason line ------------------------------------------------------------
    alric.env.KART_Settings.lcAutoPass = false
    local said = #notices
    local quietRolls = #KARTTEST.lootRolls
    local skipA = rollId()
    local skipB = rollId()
    arm(skipA, plate.link, true, true)
    arm(skipB, plate.link, true, true)
    roll(alric, skipA)
    roll(alric, skipB)
    T.eq(#KARTTEST.lootRolls, quietRolls, "auto-pass off does not roll")
    T.eq(#notices, said + 1, "one reason line for the kill")
    T.eq(notices[#notices],
        "|cff00ff00KART:|r Leaving the roll up: the personal pass is switched off",
        "the line names the personal pass")
    KARTTEST.encounterDrops[WIPE + 50] = {
        { lootListKey = 1, itemHyperlink = mount.link },
    }
    sim.prior.kill(alric, WIPE + 50, 1)
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "a mount kill adds nothing behind the numbered one")
    T.eq(merrit.KART.LC.State().encounter, ENC, "the numbered kill is still the session")
    local skipC = rollId()
    arm(skipC, plate.link, true, true)
    roll(alric, skipC)
    T.eq(#notices, said + 2, "the next kill may say the reason once")
    T.eq(#KARTTEST.lootRolls, quietRolls, "the next kill still does not roll while auto-pass is off")
    alric.env.KART_Settings.lcAutoPass = true

    -- ===== Pass conditions ------------------------------------------------------------
    local function noRoll(label, fn)
        local before = #KARTTEST.lootRolls
        local id = rollId()
        arm(id, plate.link, true, true)
        fn()
        roll(alric, id)
        quiet(before, label)
    end
    KARTTEST.inGuildGroup = false
    noRoll("a group that is not a guild does not pass", function() end)
    local holderBefore = #KARTTEST.lootRolls
    local holderPug = rollId()
    arm(holderPug, plate.link, true, true)
    roll(bramor, holderPug)
    quiet(holderBefore, "the holder does not need outside a guild group")
    KARTTEST.inGuildGroup = true
    bramor.member.offline = true
    noRoll("an offline holder is not passed for", function() end)
    bramor.member.offline = false
    KARTTEST.position = { [BRAMOR] = 111 }
    noRoll("a different map is not passed for", function() end)
    KARTTEST.position = nil
    local secretHits = { connected = 0, position = 0 }
    _G.UnitTokenFromGUID = function(guid)
        if guid == BRAMOR then
            local secret = "holder-secret"
            KARTTEST.secretValues[secret] = true
            return secret
        end
        return realToken(guid)
    end
    _G.UnitIsConnected = function(unit)
        if KARTTEST.secretValues[unit] then secretHits.connected = secretHits.connected + 1 end
        return realConnected(unit)
    end
    _G.UnitPosition = function(unit)
        if KARTTEST.secretValues[unit] then secretHits.position = secretHits.position + 1 end
        return realPosition(unit)
    end
    -- The token is a plain stub string, so == nil cannot throw here. The line hook
    -- holds HolderToken to asking IsSecret before it compares.
    local compareOk, compareAt = KARTTEST.NoBareSecretCompare({ ["@LootCouncilLoot.lua"] = true },
        function() noRoll("a secret holder token is not passed for", function() end) end)
    T.truthy(compareOk, "HolderToken asks IsSecret before nil: " .. tostring(compareAt))
    T.eq(secretHits.connected, 0, "a secret token is not passed to UnitIsConnected")
    T.eq(secretHits.position, 0, "a secret token is not passed to UnitPosition")
    _G.UnitTokenFromGUID = realToken
    _G.UnitIsConnected = realConnected
    _G.UnitPosition = realPosition
    KARTTEST.secretValues = {}
    KARTTEST.instance.instanceType = "none"
    noRoll("a client outside an instance does not pass", function() end)
    holderBefore = #KARTTEST.lootRolls
    local holderOut = rollId()
    arm(holderOut, plate.link, true, true)
    roll(bramor, holderOut)
    quiet(holderBefore, "the holder does not need outside an instance")
    KARTTEST.instance.instanceType = "raid"

    -- ===== Open -----------------------------------------------------------------------
    local state = merrit.KART.LC.State()
    T.eq(state.sessionId, "e" .. ENC .. "t" .. killedAt, "the session id is the kill")
    T.eq(state.encounter, ENC, "the session names the encounter")
    T.eq(state.killedAt, killedAt, "the session names the kill clock")
    T.eq(state.writer, MERRIT, "the distributor writes")
    T.eq(nkeys(state.drops), 3, "the session has the three council drops")
    T.truthy(state.drops[k1], "copy 1 is in the session")
    T.truthy(state.drops[k2], "copy 2 is in the session")
    T.truthy(state.drops[kr], "the recipe is in the session")
    T.is_nil(state.drops[km], "a mount is not in the session")
    T.is_nil(state.drops[kb], "a boe is not in the session")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "the opened kill leaves the queue")
    T.eq(bramor.KART.LC.State().sessionId, state.sessionId, "the raid has the same session")
    T.eq(answer(alric, k1, ALRIC) and answer(alric, k1, ALRIC).index, 1,
        "the pass answer arrives in this session")
    T.eq(answer(alric, k2, ALRIC) and answer(alric, k2, ALRIC).index, 1,
        "the second copy is answered in this session")
    T.is_nil(answer(bramor, k1, BRAMOR), "the holder writes no automatic answer")
    T.is_nil(answer(alric, kr, ALRIC), "a recipe gets no automatic answer")

    local sessionId = state.sessionId
    local opens = #RaidSim.Sent(sim, "CL_OPENED")
    local gaps = 0
    for _, client in ipairs(sim.clients) do
        gaps = gaps + client.KART.LC.diag.gapRequested
    end
    local answersBefore = #RaidSim.Sent(sim, "CL_ANSWER")
    local after = rollId()
    arm(after, plate.link, true, true)
    roll(alric, after)
    expect(after, LOOT_ROLL_TYPE_PASS, alric.unit, "a roll during the session still passes")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), answersBefore, "a roll does not write the pass answer")
    T.eq(merrit.KART.LC.State().sessionId, sessionId, "a roll does not change the session")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), opens, "a roll does not open another session")
    local gapsAfter = 0
    for _, client in ipairs(sim.clients) do
        gapsAfter = gapsAfter + client.KART.LC.diag.gapRequested
    end
    T.eq(gapsAfter, gaps, "a roll does not ask for a gap")

    -- ===== Empty list, then the same kill clock ---------------------------------------
    RaidSim.ClearLog(sim)
    KARTTEST.encounterDrops[EMPTY] = {}
    local emptyAt = encounter(merrit, EMPTY, 1)
    T.is_nil(queued(EMPTY), "an empty list is not a kill yet")
    KARTTEST.encounterDrops[EMPTY] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    KARTTEST.AdvanceTime(1)
    T.is_nil(queued(EMPTY), "one second is before the first reread")
    KARTTEST.AdvanceTime(1)
    T.is_nil(queued(EMPTY), "one read of a new list is not enough")
    KARTTEST.AdvanceTime(3)
    local lateKill = queued(EMPTY)
    T.truthy(lateKill, "the next reread finds the same list")
    T.eq(lateKill.killedAt, emptyAt, "a late list keeps the kill clock")
    T.eq(GetServerTime() == emptyAt, false, "the reread is not a new kill clock")
    T.eq(merrit.KART.LC.State().encounter, ENC, "the late kill waits behind the open session")
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), 0, "the reread sends no open")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 0, "the reread sends no hold before its own start")

    -- ===== Unknown until the item loads ----------------------------------------------
    reset()
    local lateItem = KARTTEST.items[LATE]
    lateItem.cached = true
    okayItem.cached = true
    KARTTEST.encounterDrops[NILENC] = {
        { lootListKey = 1, itemHyperlink = lateItem.link },
        { lootListKey = 2, itemHyperlink = okayItem.link },
    }
    sim.prior.open()
    local nilAt = sim.prior.kill(merrit, NILENC, 1)
    lateItem.cached = false
    sim.prior.finish()
    T.eq(start(), true, "the unread session still opens")
    local lateKey = key(LATE, 1, NILENC, nilAt)
    local okayKey = key(OKAY, 1, NILENC, nilAt)
    local lateRoll = rollId()
    local holderLate = rollId()
    arm(lateRoll, lateItem.link, true, true)
    arm(holderLate, lateItem.link, true, true)
    T.is_nil(alric.KART.LCRelevance.CouncilCouldTakeRoll(lateRoll), "an uncached item is unknown")
    local marked = #KARTTEST.lootRolls
    RaidSim.ClearLog(sim)
    roll(alric, lateRoll)
    roll(bramor, holderLate)
    T.eq(#KARTTEST.lootRolls, marked, "an uncached item is not rolled")
    T.is_nil(answer(alric, lateKey, ALRIC), "an uncached item has no answer")
    T.is_nil(answer(merrit, lateKey, ALRIC), "the writer has no answer yet")
    T.eq(#RaidSim.Sent(sim, "CL_ANSWER"), 0, "an uncached item sends no answer")
    RaidSim.As(alric, function()
        KARTTEST.CacheItem(LATE)
    end)
    T.eq(#KARTTEST.lootRolls, marked + 2, "the load decides both waiting rolls")
    T.eq(KARTTEST.lootRolls[marked + 1].rollID, lateRoll, "the raider's roll is the one that waited")
    T.eq(KARTTEST.lootRolls[marked + 1].rollType, LOOT_ROLL_TYPE_PASS, "the raider passes once the item loads")
    T.eq(KARTTEST.lootRolls[marked + 1].by, alric.unit, "the pass is the raider's")
    T.eq(KARTTEST.lootRolls[marked + 2].rollID, holderLate, "the holder's roll is the one that waited")
    T.eq(KARTTEST.lootRolls[marked + 2].rollType, LOOT_ROLL_TYPE_NEED, "the holder needs once the item loads")
    T.eq(KARTTEST.lootRolls[marked + 2].by, bramor.unit, "the need is the holder's")
    local alricRow = answer(alric, lateKey, ALRIC)
    T.eq(alricRow and alricRow.index, 1, "the pass answer uses index 1")
    T.eq(alricRow and alricRow.senderNo, 1, "the pass answer is sender 1")
    local heard = answer(merrit, lateKey, ALRIC)
    T.eq(heard and heard.index, 1, "the writer stores the pass index")
    T.eq(heard and heard.senderNo, 1, "the writer stores the pass sender")
    T.is_nil(answer(bramor, lateKey, BRAMOR), "the holder writes no automatic answer")
    local merritLate = rollId()
    arm(merritLate, lateItem.link, true, true)
    roll(merrit, merritLate)
    expect(merritLate, LOOT_ROLL_TYPE_PASS, merrit.unit, "the distributor passes the loaded plate")
    local merritRow = answer(merrit, lateKey, MERRIT)
    T.eq(merritRow and merritRow.index, 1, "the distributor's pass answer uses index 1")
    T.eq(merritRow and merritRow.senderNo, 1, "the distributor's pass answer is sender 1")
    T.eq(answer(alric, lateKey, MERRIT) and answer(alric, lateKey, MERRIT).index, 1,
        "the raid stores the distributor's pass")
    local okayRoll = rollId()
    arm(okayRoll, okayItem.link, true, true)
    roll(alric, okayRoll)
    expect(okayRoll, LOOT_ROLL_TYPE_PASS, alric.unit, "a usable item is still passed on the window")
    T.is_nil(answer(alric, okayKey, ALRIC), "a usable item gets no automatic answer")
    T.is_nil(answer(merrit, okayKey, ALRIC), "the writer stores no answer for a usable item")

    -- ===== Winner at +3, +8, +20 ------------------------------------------------------
    reset()
    local winner = {}
    KARTTEST.encounterDrops[WIN] = {
        { lootListKey = 1, itemHyperlink = plate.link, winner = winner },
    }
    local winAt = sim.prior.kill(merrit, WIN, 1)
    local winKey = key(PLATE, 1, WIN, winAt)
    T.eq(start(), true, "the winner session starts with no holder yet")
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey),
        "no hold before the history names one")
    RaidSim.ClearLog(sim)
    winner.playerGUID = BRAMOR
    KARTTEST.AdvanceTime(3)
    local heldRow = merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey)
    T.truthy(heldRow, "three seconds later the winner is held")
    T.eq(heldRow.playerGUID, BRAMOR, "the hold is the history winner")
    T.is_nil(heldRow.deadline, "a missing trade line leaves the deadline empty")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "one hold is in the log")
    local holdEv
    local winState = merrit.KART.LC.State()
    for i = 1, #winState.log do
        if winState.log[i].kind == "CL_HELD" then holdEv = winState.log[i] end
    end
    T.eq(holdEv and holdEv.logNo, 3, "the hold is log 3")
    T.eq(holdEv and holdEv.generation, 1, "the hold stays on generation 1")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 1, "one hold is on the wire")
    T.eq(bramor.KART.LCSession.Held(bramor.KART.LC.State(), winKey).playerGUID, BRAMOR,
        "the holder client sees the same winner")
    winner.playerGUID = ALRIC
    KARTTEST.AdvanceTime(5)
    T.eq(merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey).playerGUID, BRAMOR,
        "the eight-second reread does not replace the winner")
    KARTTEST.AdvanceTime(12)
    T.eq(merrit.KART.LCSession.Held(merrit.KART.LC.State(), winKey).playerGUID, BRAMOR,
        "the twenty-second reread does not replace the winner")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "later rereads do not write another hold")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 1, "later rereads do not send another hold")

    -- ===== History events read now; the timers are only the net ----------------------
    -- LOOT_HISTORY_UPDATE_DROP / _ENCOUNTER. The 3/8/20 rescans and the two-second
    -- reread stay for a client that never hears those events. The cases above are that client.
    local function watchHistory()
        local realDrops = C_LootHistory.GetSortedDropsForEncounter
        local drops = 0
        C_LootHistory.GetSortedDropsForEncounter = function(id)
            drops = drops + 1
            return realDrops(id)
        end
        return {
            reset = function()
                drops = 0
            end,
            drops = function() return drops end,
            restore = function()
                C_LootHistory.GetSortedDropsForEncounter = realDrops
            end,
        }
    end

    local function fire(client, event, a, b)
        RaidSim.As(client, function()
            KARTTEST.FireEvent(event, a, b)
        end)
    end

    reset()
    local dropEnc = 3204
    KARTTEST.encounterDrops[dropEnc] = {
        { lootListKey = 7, itemHyperlink = plate.link },
    }
    local dropAt = sim.prior.kill(merrit, dropEnc, 1)
    local dropKey = key(PLATE, 1, dropEnc, dropAt)
    T.eq(start(), true, "the drop-event session starts with no holder yet")
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), dropKey),
        "no hold before the history drop event")
    KARTTEST.encounterDrops[dropEnc][1].winner = { playerGUID = BRAMOR }
    local watch = watchHistory()
    fire(alric, "LOOT_HISTORY_UPDATE_DROP", dropEnc, 7)
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), dropKey),
        "a client who is not the writer does not hold on the drop event")
    T.eq(watch.drops(), 0, "a client who is not the writer does not read the list")
    watch.reset()
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", dropEnc, 7)
    local dropHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), dropKey)
    T.truthy(dropHeld, "the drop event holds the winner without waiting")
    T.eq(dropHeld and dropHeld.playerGUID, BRAMOR, "the drop event holds the history winner")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "the drop event writes one hold")
    watch.reset()
    KARTTEST.AdvanceTime(20)
    T.eq(watch.drops(), 3, "the 3/8/20 rescans still run after the drop event")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "a later timer does not write another hold")
    watch.restore()

    reset()
    local histEnc = 3206
    KARTTEST.encounterDrops[histEnc] = {}
    local histAt = encounter(merrit, histEnc, 1)
    T.is_nil(queued(histEnc), "an empty list is not a kill yet")
    KARTTEST.encounterDrops[histEnc] = {
        { lootListKey = 3, itemHyperlink = plate.link },
    }
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", histEnc)
    T.is_nil(queued(histEnc), "the encounter event does not stage while the chain still reads")
    KARTTEST.AdvanceTime(5)
    local histKill = queued(histEnc)
    T.truthy(histKill, "the chain's reads queue the list")
    T.eq(histKill and histKill.killedAt, histAt, "the chain keeps the kill clock")
    T.eq(histKill ~= nil and start() == true, true, "the chain-read kill starts")
    local histKey = key(PLATE, 1, histEnc, histAt)
    KARTTEST.encounterDrops[histEnc][1].winner = { playerGUID = BRAMOR }
    local histWatch = watchHistory()
    KARTTEST.AdvanceTime(20)
    T.eq(histWatch.drops() > 0, true, "the rescan timers still run after the encounter event")
    local histHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), histKey)
    T.eq(histHeld and histHeld.playerGUID, BRAMOR,
        "a timer holds the winner when no drop event follows the encounter event")
    histWatch.restore()
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", histEnc, 3)
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "a later drop event writes no second hold")

    -- Two drops, only the first one's event comes again. The timer net still
    -- holds the second winner.
    reset()
    local twoEnc = 3213
    KARTTEST.encounterDrops[twoEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link },
        { lootListKey = 2, itemHyperlink = recipe.link },
    }
    local twoAt = sim.prior.kill(merrit, twoEnc, 1)
    T.eq(start(), true, "the two-drop event session starts")
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", twoEnc, 1)
    KARTTEST.encounterDrops[twoEnc][1].winner = { playerGUID = BRAMOR }
    KARTTEST.encounterDrops[twoEnc][2].winner = { playerGUID = BRAMOR }
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", twoEnc, 1)
    KARTTEST.AdvanceTime(20)
    local twoFirst = merrit.KART.LCSession.Held(merrit.KART.LC.State(), key(PLATE, 1, twoEnc, twoAt))
    local twoSecond = merrit.KART.LCSession.Held(merrit.KART.LC.State(), key(RECIPE, 1, twoEnc, twoAt))
    T.eq(twoFirst and twoFirst.playerGUID, BRAMOR, "the drop that fired again is held")
    T.eq(twoSecond and twoSecond.playerGUID, BRAMOR, "the silent drop is held by the timer net")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 2, "each drop is held once")

    -- A list that grows after an encounter event is staged whole. The event does
    -- not stage while the chain still reads, so the second drop is not left out.
    reset()
    local growEnc = 3215
    KARTTEST.encounterDrops[growEnc] = {}
    encounter(merrit, growEnc, 1)
    KARTTEST.encounterDrops[growEnc] = { { lootListKey = 1, itemHyperlink = plate.link } }
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", growEnc)
    KARTTEST.encounterDrops[growEnc][2] = { lootListKey = 2, itemHyperlink = recipe.link }
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", growEnc)
    KARTTEST.AdvanceTime(60)
    local growKill = queued(growEnc)
    T.eq(growKill and #growKill.drops, 2, "a list that grows after the event is staged with both drops")

    -- The 3-second rescan and two events on the same winner write one hold.
    reset()
    local tickEnc = 3216
    local tickWinner = {}
    KARTTEST.encounterDrops[tickEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link, winner = tickWinner },
    }
    sim.prior.kill(merrit, tickEnc, 1)
    T.eq(start(), true, "the tick session starts")
    tickWinner.playerGUID = BRAMOR
    KARTTEST.AdvanceTime(3)
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", tickEnc, 1)
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", tickEnc)
    KARTTEST.AdvanceTime(20)
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "a timer and two events write one hold")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 1, "a timer and two events send one hold")

    -- The ENCOUNTER_END chain read an empty list to its end. A later event starts
    -- a new chain, and that chain's last read stages the unknown bind.
    reset()
    local restEnc = 3214
    KARTTEST.encounterDrops[restEnc] = {}
    encounter(merrit, restEnc, 1)
    KARTTEST.AdvanceTime(60)
    T.is_nil(queued(restEnc), "an empty chain ends without a kill")
    KARTTEST.encounterDrops[restEnc] = {
        { lootListKey = 1, itemHyperlink = KARTTEST.items[UNBOUND].link },
    }
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", restEnc, 1)
    KARTTEST.AdvanceTime(60)
    T.truthy(queued(restEnc), "an event after the chain ended starts it again")

    reset()
    local stillEnc = 3207
    KARTTEST.encounterDrops[stillEnc] = {}
    local stillAt = encounter(merrit, stillEnc, 1)
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", stillEnc)
    T.is_nil(queued(stillEnc), "an encounter event with an empty list does not queue")
    KARTTEST.encounterDrops[stillEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    KARTTEST.AdvanceTime(1)
    T.is_nil(queued(stillEnc), "one second is still before the first reread")
    KARTTEST.AdvanceTime(4)
    local stillKill = queued(stillEnc)
    T.truthy(stillKill, "the timer net still reads when the event saw nothing")
    T.eq(stillKill and stillKill.killedAt, stillAt, "that reread keeps the kill clock")

    reset()
    local secretEnc = 3208
    KARTTEST.encounterDrops[secretEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local secretAt = sim.prior.kill(merrit, secretEnc, 1)
    local secretKey = key(PLATE, 1, secretEnc, secretAt)
    T.eq(start(), true, "the secret-id session starts")
    KARTTEST.encounterDrops[secretEnc][1].winner = { playerGUID = BRAMOR }
    local secretWatch = watchHistory()
    KARTTEST.secretValues[secretEnc] = true
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", secretEnc, 1)
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", secretEnc)
    T.eq(secretWatch.drops(), 0, "a secret encounter id is not read as a list")
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), secretKey),
        "a secret encounter id does not hold")
    KARTTEST.secretValues[secretEnc] = nil
    secretWatch.restore()

    -- An event before the kill is staged reads nothing while the ENCOUNTER_END chain
    -- runs. The chain stays the only reader, so its last read names the unclear drop once.
    reset()
    local chainEnc = 3209
    KARTTEST.encounterDrops[chainEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link },
        { lootListKey = 2, itemHyperlink = KARTTEST.items[UNBOUND].link },
    }
    local chainWatch = watchHistory()
    encounter(merrit, chainEnc, 1)
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", chainEnc, 1)
    fire(merrit, "LOOT_HISTORY_UPDATE_DROP", chainEnc, 2)
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", chainEnc)
    T.is_nil(queued(chainEnc), "an event on an unknown bind does not stage early")
    local chainSaid = #notices
    KARTTEST.AdvanceTime(60)
    T.truthy(queued(chainEnc), "the encounter chain still stages on its last read")
    T.eq(#notices, chainSaid + 1, "events before staging leave one unclear line")
    -- Eight chain reads, one by the open, and the 3/8/20 rescans. No event reads.
    T.eq(chainWatch.drops(), 8 + 1 + 3, "events add no read while the chain reads eight times")
    chainWatch.restore()

    -- An encounter event on a staged kill whose list reads empty does not switch the net off.
    reset()
    local emptyEnc = 3211
    KARTTEST.encounterDrops[emptyEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local emptyListAt = sim.prior.kill(merrit, emptyEnc, 1)
    local emptyKey = key(PLATE, 1, emptyEnc, emptyListAt)
    T.eq(start(), true, "the empty-list session starts")
    local keptList = KARTTEST.encounterDrops[emptyEnc]
    KARTTEST.encounterDrops[emptyEnc] = nil
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", emptyEnc)
    KARTTEST.encounterDrops[emptyEnc] = keptList
    keptList[1].winner = { playerGUID = BRAMOR }
    KARTTEST.AdvanceTime(20)
    local emptyHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), emptyKey)
    T.eq(emptyHeld and emptyHeld.playerGUID, BRAMOR, "an empty encounter read leaves the timer net on")

    -- An encounter event on a staged kill reads the list now and stops the net.
    reset()
    local nowEnc = 3212
    local nowWinner = {}
    KARTTEST.encounterDrops[nowEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link, winner = nowWinner },
    }
    local nowAt = sim.prior.kill(merrit, nowEnc, 1)
    local nowKey = key(PLATE, 1, nowEnc, nowAt)
    T.eq(start(), true, "the staged encounter-event session starts")
    nowWinner.playerGUID = BRAMOR
    fire(merrit, "LOOT_HISTORY_UPDATE_ENCOUNTER", nowEnc)
    local nowHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), nowKey)
    T.eq(nowHeld and nowHeld.playerGUID, BRAMOR, "the encounter event holds a staged winner now")
    local nowWatch = watchHistory()
    KARTTEST.AdvanceTime(20)
    T.eq(nowWatch.drops() > 0, true, "the rescan timers still run after a read encounter event")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "the rescans write no second hold")
    nowWatch.restore()

    -- ===== Queue until the session ends ----------------------------------------------
    reset()
    KARTTEST.encounterDrops[QA] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local qaAt = sim.prior.kill(merrit, QA, 1)
    T.eq(start(), true, "the first kill starts")
    local firstId = merrit.KART.LC.State().sessionId
    T.eq(firstId, "e" .. QA .. "t" .. qaAt, "the first session id is that kill")
    T.eq(merrit.KART.LC.State().killedAt, qaAt, "the first session keeps its clock")
    KARTTEST.encounterDrops[QB] = {
        { lootListKey = 1, itemHyperlink = recipe.link },
    }
    RaidSim.ClearLog(sim)
    local qbAt = sim.prior.kill(merrit, QB, 1)
    T.eq(#RaidSim.Sent(sim, "CL_OPENED"), 0, "the second kill does not open")
    T.eq(merrit.KART.LC.State().encounter, QA, "the open session stays the first kill")
    T.eq(merrit.KART.LC.State().sessionId, firstId, "the open session id stays")
    local waiting = merrit.KART.LCLoot.Queue()
    T.eq(#waiting, 1, "the second kill waits")
    T.eq(waiting[1].encounterID, QB, "the waiting kill is the second encounter")
    T.eq(waiting[1].killedAt, qbAt, "the waiting kill keeps its clock")
    T.eq(waiting[1].drops[1], key(RECIPE, 1, QB, qbAt), "the waiting kill keeps its drop")
    local sinja
    for _, client in ipairs(sim.clients) do
        if client.guid == SINJA then sinja = client end
    end
    sinja.member.guid = BENCH
    T.eq(sim.prior.finish(), true, "the distributor ends the session")
    T.eq(merrit.KART.LC.State(firstId).closed, true, "the first session is closed")
    T.eq(start(), true, "ending opens the next kill")
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "the next kill leaves the queue")
    local second = merrit.KART.LC.State()
    T.eq(second.sessionId, "e" .. QB .. "t" .. qbAt, "the next session id is the second kill")
    T.eq(second.sessionId == firstId, false, "the next session is not the first")
    T.eq(second.encounter, QB, "the next session is the second encounter")
    T.eq(second.killedAt, qbAt, "the next session keeps the second clock")
    T.truthy(second.drops[key(RECIPE, 1, QB, qbAt)], "the next session has the recipe")
    T.eq(second.raid[SINJA], true, "the waiting kill keeps the roster from the kill")
    T.is_nil(second.raid[BENCH], "the swapped bench slot is not the kill roster")
    sinja.member.guid = SINJA

    -- ===== Three hours ---------------------------------------------------------------
    reset()
    KARTTEST.encounterDrops[EA] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local eaAt = sim.prior.kill(merrit, EA, 1)
    T.eq(start(), true, "the expiry session starts")
    local expiryId = merrit.KART.LC.State().sessionId
    KARTTEST.encounterDrops[EB] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    sim.prior.kill(merrit, EB, 1)
    T.eq(#merrit.KART.LCLoot.Queue(), 1, "the second kill is waiting to expire")
    refill()
    KARTTEST.AdvanceTime(10801)
    T.eq(#merrit.KART.LCLoot.Queue(), 0, "three hours drops the waiting kill")
    local still = merrit.KART.LC.State()
    T.eq(still.sessionId, expiryId, "the open session is still the first kill")
    T.eq(still.encounter, EA, "the open encounter did not change")
    T.eq(still.killedAt, eaAt, "the open clock did not change")
    T.eq(still.closed, false, "the open session did not end itself")
    T.eq(countKind(still, "CL_OPENED"), 1, "the wait did not open the second kill")

    -- ===== Unknown bind on the last read ---------------------------------------------
    reset()
    local unbound = KARTTEST.items[UNBOUND]
    KARTTEST.encounterDrops[UNCLEAR] = {
        { lootListKey = 1, itemHyperlink = plate.link },
        { lootListKey = 2, itemHyperlink = unbound.link },
    }
    local unclearAt = encounter(merrit, UNCLEAR, 1)
    T.is_nil(queued(UNCLEAR), "an unknown bind waits on the early reads")
    KARTTEST.AdvanceTime(24)
    T.is_nil(queued(UNCLEAR), "the read before the last one still waits")
    local saidUnclear = #notices
    KARTTEST.AdvanceTime(1)
    local unclearKill = queued(UNCLEAR)
    T.truthy(unclearKill, "the last read keeps the kill")
    T.eq(#unclearKill.drops, 2, "the unknown bind is numbered with the plate")
    T.eq(#notices, saidUnclear + 1, "one line names the unclear drops")
    T.eq(notices[#notices], "|cff00ff00KART:|r " .. string.format(
        merrit.KART.L.LC_UNCLEAR_DROPS, UNBOUND),
        "the line names the unclear item")
    T.eq(unclearKill.killedAt, unclearAt, "the last read keeps the kill clock")

    -- ===== A secret history link is never read -----------------------------------------
    do
        reset()
        local SECRET_ENC = 3389
        local hiddenLink = "|cffa335ee|Hitem:" .. PLATE .. "::::::::80:268::14:1:8888:::::|h[Plate]|h|r"
        KARTTEST.secretValues[hiddenLink] = true
        KARTTEST.encounterDrops[SECRET_ENC] = {
            { lootListKey = 1, itemHyperlink = plate.link },
            { lootListKey = 2, itemHyperlink = hiddenLink },
        }
        local saidHidden = #notices
        local hiddenOk, hiddenWhere = KARTTEST.NoBareSecretCompare({ ["@LootCouncilLoot.lua"] = true,
            ["@LootCouncilRelevance.lua"] = true }, function()
            encounter(merrit, SECRET_ENC, 1)
            KARTTEST.AdvanceTime(25)
        end)
        T.eq(hiddenOk, true, "a secret history link is never compared bare (" .. tostring(hiddenWhere) .. ")")
        local hiddenKill = queued(SECRET_ENC)
        T.truthy(hiddenKill, "the last read keeps the kill with a secret row")
        T.eq(hiddenKill and #hiddenKill.drops, 1, "only the readable plate is numbered")
        T.eq(#notices, saidHidden + 1, "one line reports the unreadable drop")
        T.eq(notices[#notices], "|cff00ff00KART:|r " .. string.format(
            merrit.KART.L.LC_UNREAD_DROPS or "no locale line %d", 1),
            "the line says the unreadable drop is missing, not counted")

        -- Unknown bind and unreadable link in one kill: each gets its own line.
        reset()
        KARTTEST.encounterDrops[SECRET_ENC] = {
            { lootListKey = 1, itemHyperlink = unbound.link },
            { lootListKey = 2, itemHyperlink = hiddenLink },
        }
        local saidMixed = #notices
        encounter(merrit, SECRET_ENC, 1)
        KARTTEST.AdvanceTime(25)
        local mixedKill = queued(SECRET_ENC)
        T.eq(mixedKill and #mixedKill.drops, 1, "the unknown bind is numbered, the unreadable drop is not")
        T.eq(#notices, saidMixed + 2, "a mixed kill prints one line for each kind")
        T.eq(notices[saidMixed + 1], "|cff00ff00KART:|r " .. string.format(
            merrit.KART.L.LC_UNCLEAR_DROPS, UNBOUND), "the counted line names only the numbered item")
        T.eq(notices[saidMixed + 2], "|cff00ff00KART:|r " .. string.format(
            merrit.KART.L.LC_UNREAD_DROPS or "no locale line %d", 1), "the second line reports the unreadable drop")

        -- Nothing readable: no kill is queued, and the line still says so.
        reset()
        KARTTEST.encounterDrops[SECRET_ENC] = { { lootListKey = 1, itemHyperlink = hiddenLink } }
        local saidNone = #notices
        encounter(merrit, SECRET_ENC, 1)
        KARTTEST.AdvanceTime(25)
        T.is_nil(queued(SECRET_ENC), "a kill with no readable drop is not queued")
        T.eq(#notices, saidNone + 1, "a kill with no readable drop is still reported")
        -- A later history event reads the kill again. It does not repeat the line.
        for _ = 1, 2 do
            RaidSim.As(merrit, function() KARTTEST.FireEvent("LOOT_HISTORY_UPDATE_ENCOUNTER", SECRET_ENC) end)
            KARTTEST.AdvanceTime(26)
        end
        T.eq(#notices, saidNone + 1, "later history events do not repeat the line")
        KARTTEST.encounterDrops[SECRET_ENC] = { { lootListKey = 1, itemHyperlink = plate.link } }
        RaidSim.As(merrit, function() KARTTEST.FireEvent("LOOT_HISTORY_UPDATE_ENCOUNTER", SECRET_ENC) end)
        KARTTEST.AdvanceTime(1)
        T.truthy(queued(SECRET_ENC), "a drop that becomes readable still queues the kill")
        KARTTEST.secretValues[hiddenLink] = nil
    end

    -- ===== A nil row does not block another winner ------------------------------------
    reset()
    lateItem.cached = true
    local rowWinner = {}
    KARTTEST.encounterDrops[ROW] = {
        { lootListKey = 1, itemHyperlink = lateItem.link },
        { lootListKey = 2, itemHyperlink = plate.link, winner = rowWinner },
    }
    local rowAt = sim.prior.kill(merrit, ROW, 1)
    T.eq(start(), true, "the two-row session starts")
    local rowKey = key(PLATE, 1, ROW, rowAt)
    lateItem.cached = false
    rowWinner.playerGUID = BRAMOR
    RaidSim.ClearLog(sim)
    KARTTEST.AdvanceTime(3)
    local rowHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), rowKey)
    T.truthy(rowHeld, "the readable row is held while the other row is unread")
    T.eq(rowHeld.playerGUID, BRAMOR, "the held row is the plate's winner")

    -- ===== rollTime is milliseconds, one read for the whole kill ----------------------
    reset()
    local lateWinner = {}
    KARTTEST.encounterDrops[WINDOW] = {
        { lootListKey = 4, itemHyperlink = plate.link, winner = lateWinner },
    }
    local windowAt = sim.prior.kill(merrit, WINDOW, 1)
    local windowKey = key(PLATE, 1, WINDOW, windowAt)
    T.eq(start(), true, "the window session starts with no winner")
    local timersBefore = #KARTTEST.timers
    for _ = 1, 6 do
        local id = rollId()
        arm(id, plate.link, true, true)
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("START_LOOT_ROLL", id, 60000, nil)
        end)
    end
    KARTTEST.AdvanceTime(0.05)
    T.eq(#KARTTEST.timers, timersBefore + 1, "six drops arm one window read")
    local due = 0
    for i = 1, #KARTTEST.timers do
        local left = KARTTEST.timers[i].at - KARTTEST.now
        if left > 61.5 and left < 62.5 then due = due + 1 end
    end
    T.eq(due, 1, "sixty thousand milliseconds is a sixty-two second read")
    KARTTEST.AdvanceTime(61)
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), windowKey),
        "sixty-one seconds is before that read")
    lateWinner.playerGUID = BRAMOR
    KARTTEST.AdvanceTime(1)
    local windowHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), windowKey)
    T.truthy(windowHeld, "the sixty-two second read holds the history winner")
    T.eq(windowHeld.playerGUID, BRAMOR, "the window read holds the history winner")
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 1, "the window read writes one hold")

    -- ===== lootListKey, not a reshuffled copy number -----------------------------------
    reset()
    local listed = {}
    KARTTEST.encounterDrops[WINDOW + 1] = {
        { lootListKey = 1, itemHyperlink = plate.link },
        { lootListKey = 2, itemHyperlink = plate.link },
    }
    local listedAt = sim.prior.kill(merrit, WINDOW + 1, 1)
    T.eq(start(), true, "the two copies start")
    local copyTwo = key(PLATE, 2, WINDOW + 1, listedAt)
    KARTTEST.encounterDrops[WINDOW + 1] = {
        { lootListKey = 2, itemHyperlink = plate.link, winner = listed },
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    listed.playerGUID = ALRIC
    RaidSim.ClearLog(sim)
    KARTTEST.AdvanceTime(3)
    local listedHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), copyTwo)
    T.truthy(listedHeld, "lootListKey 2 is the second copy")
    T.eq(listedHeld.playerGUID, ALRIC, "the winner stays on the copy it was numbered from")
    T.is_nil(merrit.KART.LCSession.Held(merrit.KART.LC.State(), key(PLATE, 1, WINDOW + 1, listedAt)),
        "the first copy is not given the other row's winner")

    -- ===== A false answer is not retried and not held --------------------------------
    reset()
    KARTTEST.encounterDrops[OLD] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local oldAt = sim.prior.kill(merrit, OLD, 1)
    T.eq(start(), true, "the answer session opens")
    local oldKey = key(PLATE, 1, OLD, oldAt)
    T.eq(answer(alric, oldKey, ALRIC) and answer(alric, oldKey, ALRIC).index, 1,
        "the open writes the pass before any later roll")
    local sentBefore = alric.KART.LC.diag.sent
    local retriedBefore = alric.KART.LC.diag.retried
    local droppedBefore = alric.KART.LC.diag.dropped
    sim.failCallback = true
    RaidSim.As(alric, function()
        alric.KART.LC.SendFree({
            kind = "CL_ANSWER",
            dropKey = oldKey,
            playerGUID = ALRIC,
            senderGUID = ALRIC,
            senderNo = 2,
            index = 1,
        })
    end)
    sim.failCallback = nil
    T.eq(alric.KART.LC.diag.sent, sentBefore + 1, "the failed answer was handed off once")
    T.eq(alric.KART.LC.diag.retried, retriedBefore, "the failed answer is not a retry")
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    KARTTEST.AdvanceTime(0.5)
    T.eq(alric.KART.LC.diag.sent, sentBefore + 1, "half a second does not send the answer again")
    T.eq(alric.KART.LC.diag.retried, retriedBefore, "half a second does not count a retry")
    T.eq(alric.KART.LC.diag.dropped, droppedBefore, "the answer is not dropped")
    _G.C_ChatInfo.InChatMessagingLockdown = realLockdown
    RaidSim.As(alric, function()
        KARTTEST.SetRestriction(1, 0)
    end)
    T.eq(alric.KART.LC.diag.sent, sentBefore + 1, "opening the gate does not flush an answer")
    T.eq(alric.KART.LC.diag.retried, retriedBefore, "opening the gate does not retry an answer")

    -- ===== A load from the previous session does not answer the next one -------------
    local plateItem = KARTTEST.items[PLATE]
    plateItem.cached = true
    KARTTEST.encounterDrops[NEW] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    local newAt = sim.prior.kill(merrit, NEW, 1)
    T.truthy(queued(NEW), "the cached plate is queued")
    plateItem.cached = false
    sim.prior.finish()
    T.eq(start(), true, "the unread plate opens")
    local newKey = key(PLATE, 1, NEW, newAt)
    T.is_nil(answer(alric, newKey, ALRIC), "an unread plate has no pass yet")
    sim.prior.finish()
    KARTTEST.encounterDrops[RING] = {
        { lootListKey = 1, itemHyperlink = okayItem.link },
    }
    local ringAt = sim.prior.kill(merrit, RING, 1)
    T.eq(start(), true, "the ring session opens")
    local ringKey = key(OKAY, 1, RING, ringAt)
    T.is_nil(answer(alric, ringKey, ALRIC), "a ring stays unanswered")
    local staleSent = alric.KART.LC.diag.sent
    RaidSim.As(alric, function()
        KARTTEST.CacheItem(PLATE)
    end)
    T.eq(alric.KART.LC.diag.sent, staleSent, "a stale load does not send into the new session")
    T.is_nil(answer(alric, ringKey, ALRIC), "the ring stays unanswered after the old item loads")
    local closed = alric.KART.LC.State("e" .. NEW .. "t" .. newAt)
    local closedRow = closed and closed.answers and closed.answers[newKey]
    T.is_nil(closedRow and closedRow[ALRIC], "the closed plate session gets no pass from the late load")
    plateItem.cached = true

    -- ===== A reused roll id is not confirmed ------------------------------------------
    local reuse = rollId()
    arm(reuse, plate.link, true, true)
    roll(bramor, reuse)
    expect(reuse, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs the first use of the roll id")
    KARTTEST.rolls[reuse].link = weaponItem.link
    local reuseConfirms = #KARTTEST.confirmedRolls
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", reuse, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, reuseConfirms, "a reused roll id on another item is not confirmed")
    local cancelled = rollId()
    arm(cancelled, plate.link, true, true)
    roll(bramor, cancelled)
    expect(cancelled, LOOT_ROLL_TYPE_NEED, bramor.unit, "the holder needs the roll that gets cancelled")
    RaidSim.As(bramor, function()
        KARTTEST.FireEvent("CANCEL_LOOT_ROLL", cancelled)
        KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", cancelled, LOOT_ROLL_TYPE_NEED, "")
    end)
    T.eq(#KARTTEST.confirmedRolls, reuseConfirms, "a cancelled roll is not confirmed")

    -- ===== A reload keeps the queue, and the three hours still run from the kill. ----
    local function proveReload()
    reset()
    local reloadEnc = 3187
    KARTTEST.encounterDrops[reloadEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link },
    }
    sim.prior.open()
    local reloadAt = sim.prior.kill(merrit, reloadEnc, 1)
    local savedQueue = merrit.KART.LCLoot.Export()
    T.eq(#savedQueue, 1, "the kill is waiting before the reload")
    T.eq(savedQueue[1].killedAt, reloadAt, "the waiting kill keeps the kill clock")
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
    end)
    local stored = merrit.env.KART_LCSession.byGuid[MERRIT]
    T.truthy(stored and stored.queue, "the queue is stored under this character")
    T.is_nil(merrit.env.KART_LCSession.byGuid[BRAMOR], "another character is not this row")
    merrit.KART.LC.Reset()
    merrit.KART.LCLoot.Reset()
    T.eq(#merrit.KART.LCLoot.Export(), 0, "reset clears the queue in memory")
    RaidSim.ClearLog(sim)
    local timersReload = #KARTTEST.timers
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    end)
    refill()
    T.eq(#KARTTEST.timers, timersReload + 2, "load arms one read and one start")
    T.eq(#RaidSim.Sent(sim, "CL_GAP"), 0, "load sends no gap question")
    T.eq(#RaidSim.Sent(sim, "LC_ACTIVE"), 0, "load sends no LC_ACTIVE")
    local restored = merrit.KART.LCLoot.Export()
    T.deep_eq(restored, savedQueue, "load puts the same queue back")
    T.truthy(queued(reloadEnc), "the restored kill is still inside three hours")
    KARTTEST.AdvanceTime(10801)
    T.is_nil(queued(reloadEnc), "three hours from the kill still drops it")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 0, "the restored read sends no hold before a session")
    T.eq(#RaidSim.Sent(sim, "CL_GAP"), 0, "the restored read asks nothing")

    -- A winner filled in before logout is still held after the next start.
    reset()
    local scanEnc = 3189
    local scanWinner = {}
    KARTTEST.encounterDrops[scanEnc] = {
        { lootListKey = 1, itemHyperlink = plate.link, winner = scanWinner },
    }
    sim.prior.open()
    local scanAt = sim.prior.kill(merrit, scanEnc, 1)
    scanWinner.playerGUID = BRAMOR
    KARTTEST.AdvanceTime(3)
    local scanned = merrit.KART.LCLoot.Export()
    T.eq(scanned[1] and scanned[1].drops[1] and scanned[1].drops[1].playerGUID, BRAMOR,
        "the reread stores the winner on the waiting kill")
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
    end)
    merrit.KART.LC.Reset()
    merrit.KART.LCLoot.Reset()
    RaidSim.ClearLog(sim)
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    end)
    sim.prior.finish()
    T.eq(start(), true, "the reloaded kill opens")
    local scanKey = key(PLATE, 1, scanEnc, scanAt)
    local scanHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), scanKey)
    T.eq(scanHeld and scanHeld.playerGUID, BRAMOR, "the reloaded hold carries the winner")
    T.eq(#RaidSim.Sent(sim, "CL_HELD"), 1, "the reloaded start sends the hold")
    T.eq(#RaidSim.Sent(sim, "CL_GAP"), 0, "the reloaded start asks nothing")

    -- An open session from last week must not block the next kill.
    reset()
    local weekEnc = 3188
    local weekAt = GetServerTime()
    merrit.env.KART_LCSession.byGuid[MERRIT] = {
        session = {
            sessionId = "old-week",
            encounter = 3000,
            killedAt = weekAt - (7 * 24 * 3600),
            closed = false,
            logNo = 1,
            generation = 1,
            writer = MERRIT,
            drops = {},
            raid = {},
            log = {},
            answers = {},
            ballots = {},
            loadouts = {},
        },
        queue = {
            {
                encounterID = weekEnc,
                killedAt = weekAt,
                drops = {
                    { key = key(PLATE, 1, weekEnc, weekAt), itemID = PLATE, copy = 1 },
                },
                raid = { BRAMOR, MERRIT },
            },
        },
    }
    RaidSim.ClearLog(sim)
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    end)
    refill()
    T.is_nil(merrit.KART.LC.State(), "a week-old open session is not restored")
    sim.prior.last = "e" .. weekEnc .. "t" .. weekAt
    KARTTEST.AdvanceTime(3)
    T.eq(start(), true, "a fresh kill starts after the old session is gone")
    T.eq(merrit.KART.LC.State().sessionId, "e" .. weekEnc .. "t" .. weekAt,
        "the new session is the fresh kill")

    -- Two copies, history flipped after the reload. The list key keeps each winner.
    reset()
    local flipEnc = 3190
    local copyA = { lootListKey = 1, itemHyperlink = plate.link, winner = {} }
    local copyB = { lootListKey = 2, itemHyperlink = plate.link, winner = {} }
    KARTTEST.encounterDrops[flipEnc] = { copyA, copyB }
    local flipAt = sim.prior.kill(merrit, flipEnc, 1)
    T.eq(start(), true, "the two plate copies open")
    local flipOne = key(PLATE, 1, flipEnc, flipAt)
    local flipTwo = key(PLATE, 2, flipEnc, flipAt)
    T.eq(countKind(merrit.KART.LC.State(), "CL_HELD"), 0, "neither copy is held before the reload")
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
    end)
    merrit.KART.LC.Reset()
    merrit.KART.LCLoot.Reset()
    RaidSim.ClearLog(sim)
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
    end)
    refill()
    local flipped = merrit.KART.LC.State()
    local rowOne = flipped and flipped.drops and flipped.drops[flipOne]
    local rowTwo = flipped and flipped.drops and flipped.drops[flipTwo]
    T.eq(rowOne and rowOne.lootListID, 1, "reload keeps the first list key")
    T.eq(rowTwo and rowTwo.lootListID, 2, "reload keeps the second list key")
    copyA.winner.playerGUID = BRAMOR
    copyB.winner.playerGUID = ALRIC
    KARTTEST.encounterDrops[flipEnc] = { copyB, copyA }
    KARTTEST.AdvanceTime(3)
    local flipState = merrit.KART.LC.State()
    local heldOne = merrit.KART.LCSession.Held(flipState, flipOne)
    local heldTwo = merrit.KART.LCSession.Held(flipState, flipTwo)
    T.eq(heldOne and heldOne.playerGUID, BRAMOR, "the first copy keeps its own winner")
    T.eq(heldTwo and heldTwo.playerGUID, ALRIC, "the second copy keeps its own winner")
    T.eq(countKind(flipState, "CL_HELD"), 2, "each copy is held once")
    end
    proveReload()

    local function proveFix()
        local function oldLink(itemID)
            return "|cffa335ee|Hitem:" .. itemID .. "::::::::80:268::5:1:1:::::|h[Old]|h|r"
        end
        local function otherLink(itemID)
            return "|cffa335ee|Hitem:" .. itemID .. "::::::::80:268::9:1:2:::::|h[Other]|h|r"
        end
        local function inject(client, kind, body, author)
            local text = client.KART.LC.Encode(kind, body, author, nil)
            RaidSim.As(client, function()
                client.AceComm:SendCommMessage("KARTCL", text, "RAID", nil, "NORMAL", function() end)
            end)
        end

        KARTTEST.bags[0] = { plate.link }
        KARTTEST.bagTradeTime[plate.link] = 5400
        _G.issecretvalue = function() return true end
        local secretReading
        RaidSim.As(bramor, function()
            secretReading = bramor.KART.LCTrade.TradeReading(0, 1)
        end)
        _G.issecretvalue = realSecret
        T.is_nil(secretReading, "a secret trade line is not read")
        KARTTEST.bags = {}
        KARTTEST.bagTradeTime = {}

        local BOW = 249111
        local bow = KARTTEST.AddItem({
            id = BOW, name = "Bow", classID = 2, subclassID = 2,
            bind = 1, equipLoc = "INVTYPE_RANGED", quality = 4, ilvl = 200,
        })
        reset()
        sheet(MERRIT)
        KARTTEST.inventory = {}
        KARTTEST.inventory[16] = bow.link
        local rangedEnc = 3195
        KARTTEST.encounterDrops[rangedEnc] = {
            { lootListKey = 1, itemHyperlink = bow.link },
        }
        local sawPrefix, sawPrio
        local origSend = merrit.AceComm.SendCommMessage
        merrit.AceComm.SendCommMessage = function(self, prefix, text, channel, target, prio, cb)
            if prefix == "KARTCLB" then sawPrefix, sawPrio = prefix, prio end
            return origSend(self, prefix, text, channel, target, prio, cb)
        end
        sim.prior.kill(merrit, rangedEnc, 1)
        T.eq(start(), true, "a ranged drop opens")
        merrit.AceComm.SendCommMessage = origSend
        T.eq(sawPrefix, "KARTCLB", "gear leaves on the bulk prefix")
        T.eq(sawPrio, "BULK", "gear leaves at bulk priority")
        local rangedState = merrit.KART.LC.State()
        local rangedGear = rangedState and rangedState.loadouts and rangedState.loadouts[MERRIT]
            and rangedState.loadouts[MERRIT].gear
        T.eq(rangedGear and rangedGear[16], bow.link, "a ranged weapon is read from slot 16")
        T.is_nil(rangedGear and rangedGear[18], "slot 18 is not a ranged slot")
        KARTTEST.inventory = {}

        reset()
        local reportEnc = 3196
        KARTTEST.encounterDrops[reportEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
            { lootListKey = 2, itemHyperlink = okayItem.link },
            { lootListKey = 3, itemHyperlink = weaponItem.link },
            { lootListKey = 4, itemHyperlink = cloakItem.link },
        }
        local reportAt = sim.prior.kill(merrit, reportEnc, 1)
        T.eq(start(), true, "the report session opens")
        sheet(ALRIC)
        T.eq(merrit.KART.LC.Writer(), ALRIC, "the sheet now names someone else")
        T.eq(merrit.KART.LC.State().writer, MERRIT, "the open session keeps its writer")
        local plateKey = key(PLATE, 1, reportEnc, reportAt)
        local fallbackKey = key(OKAY, 1, reportEnc, reportAt)
        local axeKey = key(WEAPON, 1, reportEnc, reportAt)
        local cloakKey = key(CLOAK, 1, reportEnc, reportAt)
        KARTTEST.bags[0] = {
            oldLink(PLATE), plate.link, oldLink(OKAY), otherLink(OKAY), cloakItem.link,
        }
        KARTTEST.bagTradeTime[oldLink(PLATE)] = "bound"
        KARTTEST.bagTradeTime[plate.link] = 5400
        KARTTEST.bagTradeTime[oldLink(OKAY)] = "bound"
        KARTTEST.bagTradeTime[otherLink(OKAY)] = 1800
        C_TooltipInfo.GetBagItem = function(bag, slot)
            local link = (KARTTEST.bags[bag] or {})[slot]
            if link == cloakItem.link then
                local partial = (BIND_TRADE_TIME_REMAINING:gsub("%%%d+%$s", "%%s")):gsub("%%s", "1 hour 5")
                return { lines = { { leftText = partial } } }
            end
            return realBagTip(bag, slot)
        end
        local reportedAt = GetServerTime()
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LCLoot.ReportSelf(plateKey), true, "the holder reports the exact copy")
            T.eq(bramor.KART.LCLoot.ReportSelf(fallbackKey), true, "the holder reports the tradable copy")
            T.eq(bramor.KART.LCLoot.ReportSelf(axeKey), false, "a copy that cannot be traded is not reported")
            T.eq(bramor.KART.LC.SendReport({ dropKey = axeKey, playerGUID = BRAMOR }), true,
                "a report without a clock")
            T.eq(bramor.KART.LCLoot.ReportSelf(cloakKey), true, "the holder reports the partial clock")
        end)
        local reportState = merrit.KART.LC.State()
        local plateHeld = merrit.KART.LCSession.Held(reportState, plateKey)
        local ringHeld = merrit.KART.LCSession.Held(reportState, fallbackKey)
        local axeHeld = merrit.KART.LCSession.Held(reportState, axeKey)
        local cloakHeld = merrit.KART.LCSession.Held(reportState, cloakKey)
        T.eq(plateHeld and plateHeld.deadline, reportedAt + 5400,
            "the full link is read ahead of a bound older copy")
        T.eq(ringHeld and ringHeld.deadline, reportedAt + 1800,
            "without the full link, the copy with a trade line is read")
        T.eq(plateHeld and plateHeld.playerGUID, BRAMOR,
            "the session writer records the report after the sheet changed")
        T.is_nil(axeHeld and axeHeld.deadline, "the weapon has no deadline yet")
        T.eq(cloakHeld and cloakHeld.deadline, reportAt + 14400,
            "a partial clock is the kill plus four hours")
        local forged = {
            kind = "CL_REPORT", dropKey = axeKey, playerGUID = BRAMOR, reading = 100,
        }
        inject(alric, "CL_REPORT", forged, ALRIC)
        local afterForgery = merrit.KART.LCSession.Held(merrit.KART.LC.State(), axeKey)
        T.is_nil(afterForgery and afterForgery.deadline,
            "a report whose sender is not the named player is ignored")
        RaidSim.As(alric, function()
            T.eq(alric.KART.LC.SendReport({
                dropKey = axeKey, playerGUID = ALRIC, reading = 50,
            }), true, "another player may report himself")
        end)
        local afterOther = merrit.KART.LCSession.Held(merrit.KART.LC.State(), axeKey)
        T.eq(afterOther and afterOther.playerGUID, BRAMOR,
            "a report does not replace the player already held")
        T.is_nil(afterOther and afterOther.deadline, "that report does not fill the deadline either")
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.SendReport({
                dropKey = plateKey, playerGUID = BRAMOR, reading = 10,
            }), true, "the holder may report the same item again")
        end)
        local stillPlate = merrit.KART.LCSession.Held(merrit.KART.LC.State(), plateKey)
        T.eq(stillPlate and stillPlate.deadline, reportedAt + 5400,
            "a later report does not replace a deadline")
        sheet(MERRIT)
        C_TooltipInfo.GetBagItem = realBagTip
        KARTTEST.bags = {}
        KARTTEST.bagTradeTime = {}

        reset()
        sheet(BRAMOR)
        local echoEnc = 3197
        KARTTEST.encounterDrops[echoEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
        }
        local echoAt = sim.prior.kill(bramor, echoEnc, 1)
        KARTTEST.bags[0] = { plate.link }
        KARTTEST.bagTradeTime[plate.link] = 1200
        T.eq(bramor.KART.LC.State() and bramor.KART.LC.State().sessionId, sim.prior.last,
            "the leader opens when he is the distributor")
        local echoKey = key(PLATE, 1, echoEnc, echoAt)
        local echoAtServer = GetServerTime()
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LCLoot.ReportSelf(echoKey), true, "the leader reports his own hold")
        end)
        local echoHeld = bramor.KART.LCSession.Held(bramor.KART.LC.State(), echoKey)
        T.eq(echoHeld and echoHeld.playerGUID, BRAMOR, "the leader's own report is the hold")
        T.eq(echoHeld and echoHeld.deadline, echoAtServer + 1200,
            "the leader's own report carries the deadline")
        KARTTEST.bags = {}
        KARTTEST.bagTradeTime = {}
        sheet(MERRIT)

        local keptDist = bramor.env.KART_Settings.lcSheet
            and bramor.env.KART_Settings.lcSheet.distributor
        local sheetBefore = #RaidSim.Sent(sim, "KA_SHEET")
        local refusedSheet
        RaidSim.As(bramor, function()
            refusedSheet = bramor.KART.LC.PublishSheet({ council = true, distributor = "Bramor" })
        end)
        T.eq(refusedSheet, false, "a distributor that is not a player guid is refused")
        T.eq(bramor.env.KART_Settings.lcSheet and bramor.env.KART_Settings.lcSheet.distributor,
            keptDist, "a refused sheet is not stored")
        T.eq(#RaidSim.Sent(sim, "KA_SHEET"), sheetBefore, "a refused sheet is not sent")
        RaidSim.As(bramor, function()
            bramor.KASC:Send("KA_SHEET:1:Bramor:1", bramor.KASC:DefaultChannel(), nil,
                { prio = "NORMAL", guaranteed = true })
        end)
        T.eq(merrit.env.KART_Settings.lcSheet and merrit.env.KART_Settings.lcSheet.distributor,
            MERRIT, "a parsed distributor that is not a player guid is not stored")
        local strangerBefore = alric.env.KART_Settings.lcSheet
            and alric.env.KART_Settings.lcSheet.distributor
        RaidSim.As(alric, function()
            alric.KASC:Send("KA_SHEET:1:" .. ALRIC .. ":1", alric.KASC:DefaultChannel(), nil,
                { prio = "NORMAL", guaranteed = true })
        end)
        T.eq(bramor.env.KART_Settings.lcSheet.distributor, MERRIT,
            "a sheet from someone other than the leader or the saved distributor is ignored")
        T.eq(strangerBefore, MERRIT, "the sender of that sheet was not the saved distributor")
        local heldBefore = bramor.KASC.diag.sendHeldBack
        local peerBefore = alric.env.KART_Settings.lcSheet.distributor
        _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = ALRIC }), true,
                "the leader can publish during lockdown")
        end)
        T.eq(bramor.env.KART_Settings.lcSheet.distributor, ALRIC,
            "the sender stores the sheet during lockdown")
        T.eq(alric.env.KART_Settings.lcSheet.distributor, peerBefore,
            "the raid does not hear the sheet during lockdown")
        T.eq(bramor.KASC.diag.sendHeldBack, heldBefore + 1, "the sheet waits until comms return")
        _G.C_ChatInfo.InChatMessagingLockdown = realLockdown
        refill()
        RaidSim.As(bramor, function() bramor.KASC:OnRestrictionChanged(1, 0) end)
        T.eq(alric.env.KART_Settings.lcSheet.distributor, ALRIC,
            "the held sheet arrives when comms return")
        RaidSim.As(bramor, function()
            bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT })
        end)

        reset()
        local inlineEnc = 3198
        KARTTEST.encounterDrops[inlineEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
        }
        local realEncode = merrit.KART.LC.Encode
        merrit.KART.LC.Encode = function() return "x" end
        sim.prior.kill(merrit, inlineEnc, 1)
        local inlineOk = start()
        merrit.KART.LC.Encode = realEncode
        T.eq(inlineOk, true, "a forced short encode still opens")
        local inlineState = merrit.KART.LC.State()
        T.truthy(inlineState and inlineState.log[1] and inlineState.log[1].lots,
            "a short encode keeps the lots on the open")
        T.eq(countKind(inlineState, "CL_LOTS"), 0, "a short encode sends no following lots")

        reset()
        local liveEnc = 3199
        KARTTEST.encounterDrops[liveEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
        }
        local liveAt = sim.prior.kill(merrit, liveEnc, 1)
        T.eq(start(), true, "the drop-live session opens")
        local liveState = merrit.KART.LC.State()
        local liveId = liveState.sessionId
        local liveKey = key(PLATE, 1, liveEnc, liveAt)
        local gapsBefore = #RaidSim.Sent(sim, "CL_GAP")
        inject(alric, "CL_HELD", {
            kind = "CL_HELD", logNo = 50, generation = liveState.generation,
            sessionId = liveId, dropKey = liveKey, playerGUID = BRAMOR,
        }, MERRIT)
        local gapsMid = #RaidSim.Sent(sim, "CL_GAP")
        T.truthy(gapsMid > gapsBefore, "a hole asks the writer")
        inject(alric, "CL_HELD", {
            kind = "CL_HELD", logNo = 51, generation = liveState.generation,
            sessionId = liveId, dropKey = liveKey, playerGUID = BRAMOR,
        }, MERRIT)
        T.eq(#RaidSim.Sent(sim, "CL_GAP"), gapsMid, "a second hole inside the pause does not ask again")
        _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
        local givenBefore = #RaidSim.Sent(sim, "CL_GIVEN")
        RaidSim.As(merrit, function()
            merrit.KART.LC.Broadcast({
                kind = "CL_GIVEN",
                logNo = (merrit.KART.LC.State().logNo or 0) + 1,
                generation = liveState.generation,
                sessionId = liveId,
                dropKey = liveKey,
                winnerGUID = BRAMOR,
                holderGUID = BRAMOR,
            })
        end)
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), givenBefore, "the award waits out the lockdown")
        flag(false)
        T.is_nil(merrit.KART.LC.State(), "off drops the live log")
        flag(true)
        _G.C_ChatInfo.InChatMessagingLockdown = realLockdown
        RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
        T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), givenBefore, "off drops the waiting sends")
        local gearMid = #RaidSim.Sent(sim, "CL_GEAR")
        RaidSim.As(merrit, function()
            merrit.KART.LC.Broadcast({
                kind = "CL_OPENED",
                logNo = 1,
                generation = 1,
                sessionId = liveId,
                encounter = liveEnc,
                killedAt = liveAt,
                drops = { { itemID = PLATE, copy = 1 } },
                raid = { BRAMOR, MERRIT },
                writer = MERRIT,
                sheetHash = merrit.KART.LC.SheetHash(),
            })
        end)
        T.truthy(#RaidSim.Sent(sim, "CL_GEAR") > gearMid, "off clears the gear latch")
        inject(alric, "CL_HELD", {
            kind = "CL_HELD", logNo = 50, generation = 1,
            sessionId = liveId, dropKey = liveKey, playerGUID = BRAMOR,
        }, MERRIT)
        T.truthy(#RaidSim.Sent(sim, "CL_GAP") > gapsMid, "off clears a pending gap question")
        sheet(MERRIT)

        local function proveRound()
            local savedAlric = alric.env.KART_Settings.lcSheet
            alric.env.KART_Settings.lcSheet = nil
            local sendsBefore = #RaidSim.Sent(sim, "KA_SHEET")
            local refusedRights
            RaidSim.As(alric, function()
                refusedRights = alric.KART.LC.PublishSheet({ council = true, distributor = ALRIC })
            end)
            T.eq(refusedRights, false, "a non-leader with no saved distributor cannot publish")
            T.is_nil(alric.env.KART_Settings.lcSheet, "that refusal stores nothing")
            T.eq(#RaidSim.Sent(sim, "KA_SHEET"), sendsBefore, "that refusal sends nothing")
            T.eq(bramor.env.KART_Settings.lcSheet.distributor, MERRIT,
                "that refusal leaves the raid's sheet")
            alric.env.KART_Settings.lcSheet = savedAlric

            -- Memory names the leader. The saved row still names Merrit, who is not the leader.
            sheet(BRAMOR)
            refill()
            RaidSim.As(merrit, function()
                T.eq(merrit.KART.LC.PublishSheet({ council = true, distributor = BRAMOR }), true,
                    "the saved distributor can publish without being the leader")
            end)
            T.eq(bramor.env.KART_Settings.lcSheet.distributor, BRAMOR,
                "a peer stores the saved distributor's sheet")
            T.eq(alric.env.KART_Settings.lcSheet.distributor, BRAMOR,
                "the raid stores the saved distributor's sheet")
            refill()
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
                    "the leader publishes the distributor back")
            end)
            sheet(MERRIT)

            refill()
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LC.PublishSheet({ council = false, distributor = MERRIT }), true,
                    "the leader turns the sheet off before the lockdown")
            end)
            T.eq(alric.env.KART_Settings.lcSheet.council, false, "the raid hears the sheet go off")
            local queuedBefore = bramor.KASC.diag.sendHeldBack
            _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
                    "on is queued during lockdown")
                T.eq(bramor.KART.LC.PublishSheet({ council = false, distributor = MERRIT }), true,
                    "off is queued during lockdown")
                T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
                    "on again is queued during lockdown")
            end)
            T.eq(alric.env.KART_Settings.lcSheet.council, false,
                "the raid does not hear the three sheets during lockdown")
            T.eq(bramor.env.KART_Settings.lcSheet.council, true,
                "the sender keeps the last of the three")
            T.eq(bramor.KASC.diag.sendHeldBack, queuedBefore + 3,
                "three different sheets wait")
            _G.C_ChatInfo.InChatMessagingLockdown = realLockdown
            refill()
            RaidSim.As(bramor, function() bramor.KASC:OnRestrictionChanged(1, 0) end)
            T.eq(alric.env.KART_Settings.lcSheet.council, true,
                "the last queued sheet is on")
            T.eq(alric.env.KART_Settings.lcSheet.distributor, MERRIT,
                "the last queued sheet keeps the distributor")

            reset()
            local TWIN = 249222
            KARTTEST.AddItem({
                id = TWIN, name = "Twin", classID = 4, subclassID = 4,
                bind = 1, equipLoc = "INVTYPE_HEAD", quality = 4, ilvl = 200,
            })
            local linkA = oldLink(TWIN)
            local linkB = otherLink(TWIN)
            local bonusEnc = 3200
            KARTTEST.encounterDrops[bonusEnc] = {
                { lootListKey = 1, itemHyperlink = linkB },
            }
            local bonusAt = sim.prior.kill(merrit, bonusEnc, 1)
            T.eq(start(), true, "a bonus-id drop opens")
            local bonusKey = key(TWIN, 1, bonusEnc, bonusAt)
            local bonusDrop = merrit.KART.LC.State().drops[bonusKey]
            T.eq(bonusDrop and bonusDrop.link, linkB, "the session keeps the drop's full link")
            KARTTEST.bags[0] = { linkB, linkB }
            KARTTEST.bagTradeTime[linkB] = 5400
            RaidSim.As(bramor, function()
                local used = {}
                local _, slotOne = bramor.KART.LCLoot.FindBag(TWIN, linkB, used)
                local _, slotTwo = bramor.KART.LCLoot.FindBag(TWIN, linkB, used)
                T.eq(slotOne, 1, "the first identical copy is slot 1")
                T.eq(slotTwo, 2, "the second identical copy skips the used slot")
                T.eq(used[1], true, "slot 1 is marked used")
                T.eq(used[2], true, "slot 2 is marked used")
            end)
            KARTTEST.bags[0] = { linkA, linkB }
            KARTTEST.bagTradeTime[linkA] = 1000
            KARTTEST.bagTradeTime[linkB] = 5400
            local bonusReported = GetServerTime()
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LCLoot.ReportSelf(bonusKey), true,
                    "the holder reports the bonus copy")
            end)
            local bonusHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), bonusKey)
            T.eq(bonusHeld and bonusHeld.deadline, bonusReported + 5400,
                "the drop's link picks that copy's trade time")
            KARTTEST.bags = {}
            KARTTEST.bagTradeTime = {}

            -- Same item string, different colour and name. A raw link compare misses it.
            reset()
            local payload = "item:" .. TWIN .. "::::::::80:268::11:1:1:::::"
            local dropLink = "|cffa335ee|H" .. payload .. "|h[Twin]|h|r"
            local bagLink = "|cff0070dd|H" .. payload .. "|h[Renamed]|h|r"
            local dyeEnc = 3202
            KARTTEST.encounterDrops[dyeEnc] = {
                { lootListKey = 1, itemHyperlink = dropLink },
            }
            local dyeAt = sim.prior.kill(merrit, dyeEnc, 1)
            T.eq(start(), true, "a recoloured drop opens")
            local dyeKey = key(TWIN, 1, dyeEnc, dyeAt)
            local decoy = oldLink(TWIN)
            KARTTEST.bags[0] = { decoy, bagLink }
            KARTTEST.bagTradeTime[decoy] = 1000
            KARTTEST.bagTradeTime[bagLink] = 5400
            local dyeReported = GetServerTime()
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LCLoot.ReportSelf(dyeKey), true,
                    "the holder reports the recoloured copy")
            end)
            local dyeHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), dyeKey)
            T.eq(dyeHeld and dyeHeld.deadline, dyeReported + 5400,
                "the same item string matches across colour and name")
            KARTTEST.bags = {}
            KARTTEST.bagTradeTime = {}

            reset()
            local fortEnc = 3201
            KARTTEST.encounterDrops[fortEnc] = {
                { lootListKey = 1, itemHyperlink = plate.link },
            }
            local fortAt = sim.prior.kill(merrit, fortEnc, 1)
            T.eq(start(), true, "the unknown-unit session opens")
            local fortKey = key(PLATE, 1, fortEnc, fortAt)
            KARTTEST.bags[0] = { plate.link }
            C_TooltipInfo.GetBagItem = function(bag, slot)
                local link = (KARTTEST.bags[bag] or {})[slot]
                if link == plate.link then
                    local line = (BIND_TRADE_TIME_REMAINING:gsub("%%%d+%$s", "%%s"))
                        :gsub("%%s", "1 fortnight")
                    return { lines = { { leftText = line } } }
                end
                return realBagTip(bag, slot)
            end
            RaidSim.As(bramor, function()
                T.eq(bramor.KART.LCLoot.ReportSelf(fortKey), true,
                    "the holder reports an unknown unit")
            end)
            local fortHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), fortKey)
            T.eq(fortHeld and fortHeld.deadline, fortAt + 14400,
                "an unknown unit is the kill plus four hours")
            C_TooltipInfo.GetBagItem = realBagTip
            KARTTEST.bags = {}
            KARTTEST.bagTradeTime = {}

            -- The waiting kill, not the open session. CopyDrops is what survives logout.
            reset()
            local keepEnc = 3203
            KARTTEST.encounterDrops[keepEnc] = {
                { lootListKey = 1, itemHyperlink = plate.link },
            }
            sim.prior.open()
            local keepAt = sim.prior.kill(merrit, keepEnc, 1)
            local keepKey = key(PLATE, 1, keepEnc, keepAt)
            RaidSim.As(merrit, function()
                KARTTEST.FireEvent("PLAYER_LOGOUT")
            end)
            merrit.KART.LC.Reset()
            merrit.KART.LCLoot.Reset()
            RaidSim.ClearLog(sim)
            RaidSim.As(merrit, function()
                KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
            end)
            refill()
            -- Load drops a saved distributor. This kill is about the queue,
            -- so the writer that was live goes back without a new publish.
            merrit.KART.LC.SetSheet({ distributor = MERRIT })
            merrit.env.KART_Settings.lcSheet.distributor = MERRIT
            sim.prior.finish()
            T.eq(start(), true, "the reloaded kill opens")
            local kept = merrit.KART.LC.State()
            local keptDrop = kept and kept.drops and kept.drops[keepKey]
            T.eq(keptDrop and keptDrop.link, plate.link,
                "reload keeps the drop link on the open")
        end
        proveRound()
    end

    local function proveSheet()
        local started = os.clock()
        local bystander = sim.byName.Sinja
        local shoulder = "item:shoulder:0"

        local function handlers(client, prefix)
            local events = client.AceComm.callbacks and client.AceComm.callbacks.events
            local bucket = events and events[prefix]
            local n = 0
            if type(bucket) == "table" then
                for _ in pairs(bucket) do n = n + 1 end
            end
            return n
        end

        local function eventRows(owner, event)
            local n = 0
            for i = 1, #KARTTEST.eventFrames do
                local reg = KARTTEST.eventFrames[i]
                if reg.owner == owner and reg.event == event then n = n + 1 end
            end
            return n
        end

        local function sentBy(name)
            local n = 0
            for _, entry in ipairs(sim.log) do
                if entry.from == name then n = n + 1 end
            end
            return n
        end

        flag(false)
        local encounterOff = eventRows("Merrit", "ENCOUNTER_END")
        T.eq(bramor.KART.RC.IsActive(), true, "off leaves the companion active")
        T.eq(handlers(merrit, "KARTCL"), 0, "off registers no session prefix")
        T.eq(eventRows("Merrit", "START_LOOT_ROLL"), 0, "off registers no roll handler")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_DROP"), 0, "off registers no history drop")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_ENCOUNTER"), 0,
            "off registers no history encounter")
        flag(true)
        T.eq(eventRows("Merrit", "ENCOUNTER_END"), encounterOff + 1, "on adds one encounter handler")
        T.eq(eventRows("Merrit", "START_LOOT_ROLL"), 1, "on registers one roll handler")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_DROP"), 1, "on registers the history drop")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_ENCOUNTER"), 1,
            "on registers the history encounter")
        flag(false)
        T.eq(eventRows("Merrit", "ENCOUNTER_END"), encounterOff, "off removes the encounter handler")
        T.eq(eventRows("Merrit", "START_LOOT_ROLL"), 0, "off removes the roll handler")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_DROP"), 0, "off removes the history drop")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_ENCOUNTER"), 0,
            "off removes the history encounter")
        T.eq(handlers(merrit, "KARTCL"), 0, "off removes the session prefix")
        T.eq(handlers(merrit, "KARTCLB"), 0, "off removes the bulk prefix")
        flag(true)
        T.eq(handlers(merrit, "KARTCL"), 1, "on off on keeps one session prefix")
        T.eq(handlers(merrit, "KARTCLB"), 1, "on off on keeps one bulk prefix")
        T.eq(eventRows("Merrit", "ENCOUNTER_END"), encounterOff + 1, "on off on adds one encounter handler")
        T.eq(eventRows("Merrit", "START_LOOT_ROLL"), 1, "on off on keeps one roll handler")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_DROP"), 1, "on off on keeps the history drop")
        T.eq(eventRows("Merrit", "LOOT_HISTORY_UPDATE_ENCOUNTER"), 1,
            "on off on keeps the history encounter")
        T.eq(handlers(bramor, "KARTCL"), 1, "the leader keeps one session prefix")

        RaidSim.As(bystander, function()
            bystander.env.KART_Settings.kartCouncilActive = false
            bystander.KART.LC.SyncBound()
        end)
        T.eq(handlers(bystander, "KARTCL"), 0, "a client left off has no session prefix")
        T.eq(eventRows("Sinja", "START_LOOT_ROLL"), 0, "a client left off has no roll handler")
        T.eq(eventRows("Sinja", "LOOT_HISTORY_UPDATE_DROP"), 0, "a client left off has no history drop")

        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
                "the leader publishes the sheet")
        end)
        T.eq(bramor.env.KART_Settings.kartCouncilActive, true, "the sender takes the sheet flag")
        T.eq(bramor.env.KART_Settings.lcSheet.council, true, "the sender stores the switch")
        T.eq(bramor.env.KART_Settings.lcSheet.distributor, MERRIT, "the sender stores the distributor")
        T.eq(merrit.env.KART_Settings.lcSheet.distributor, MERRIT, "a peer stores the distributor")
        T.eq(bystander.env.KART_Settings.lcSheet.council, true, "a client who was off stores the switch")
        T.eq(bystander.env.KART_Settings.lcSheet.distributor, MERRIT, "a client who was off stores the distributor")
        T.eq(bystander.env.KART_Settings.kartCouncilActive, true, "hearing the sheet turns that client on")
        T.eq(handlers(bystander, "KARTCL"), 1, "hearing the sheet registers the session prefix")
        RaidSim.As(bystander, function()
            bystander.env.KART_Settings.kartCouncilActive = false
            bystander.KART.LC.SyncBound()
        end)
        T.eq(handlers(bystander, "KARTCL"), 0, "a client set back off has no session prefix")

        -- nil deletes the key, and the client env then reads _G. A non-table
        -- is the value StoreSheet refuses without replacing it.
        local keptSettings = alric.env.KART_Settings
        alric.env.KART_Settings = false
        local refused
        RaidSim.As(alric, function()
            refused = alric.KART.LC.PublishSheet({ council = true, distributor = ALRIC })
        end)
        T.eq(refused, false, "a non-table settings value is not replaced")
        T.eq(alric.env.KART_Settings, false, "publish leaves a non-table settings value unchanged")
        alric.env.KART_Settings = keptSettings

        reset()
        local deafEnc = 3192
        KARTTEST.encounterDrops[deafEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
        }
        sim.prior.kill(merrit, deafEnc, 1)
        T.eq(start(), true, "the registered clients still open")
        T.is_nil(bystander.KART.LC.State(), "a client who never registered applies no open")
        T.eq(sentBy("Sinja"), 0, "that client sends no council traffic")

        flag(true)
        reset()
        local namedEnc = 3191
        KARTTEST.encounterDrops[namedEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
        }
        sim.prior.open()
        local namedAt = sim.prior.kill(merrit, namedEnc, 1)
        KARTTEST.inventory[1] = plate.link
        KARTTEST.inventory[3] = shoulder
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PLAYER_LOGOUT")
        end)
        merrit.KART.LC.SetSheet(nil)
        reset()
        T.eq(merrit.KART.LC.Writer(), BRAMOR, "a wiped sheet falls back to the leader")
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, true)
        end)
        refill()
        T.eq(merrit.KART.LC.Writer(), BRAMOR, "load drops a saved distributor")
        T.is_nil(merrit.env.KART_Settings.lcSheet.distributor,
            "the saved name is discarded on load")
        -- The session still opens under the name that was live. SetSheet does
        -- not snapshot the council, so the open hash stays "1:" .. MERRIT.
        merrit.KART.LC.SetSheet({ distributor = MERRIT })
        merrit.env.KART_Settings.lcSheet.distributor = MERRIT
        RaidSim.ClearLog(sim)
        sim.prior.finish()
        T.eq(start(), true, "the restored writer can start")
        local namedKey = key(PLATE, 1, namedEnc, namedAt)
        local namedState = merrit.KART.LC.State()
        T.eq(namedState and namedState.sheetHash, "1:" .. MERRIT, "the open stores the sheet hash")
        T.eq(namedState and namedState.writer, MERRIT, "the open writer is the named distributor")
        local lots = namedState and merrit.KART.LCSession.Lots(namedState)
        local lotRow = lots and lots[namedKey]
        local leaderLot = lotRow and lotRow[BRAMOR]
        T.eq(type(leaderLot), "number", "the leader has a lot")
        T.eq(leaderLot ~= nil and leaderLot >= 1 and leaderLot <= 100, true, "a lot is from 1 to 100")
        T.eq(type(lotRow and lotRow[MERRIT]), "number", "the distributor has a lot")
        T.is_nil(lotRow and lotRow[BENCH], "a player outside the kill has no lot")
        local peerState = bramor.KART.LC.State()
        T.deep_eq(peerState and bramor.KART.LCSession.Lots(peerState), lots, "peers share the lots")
        local openedEv = namedState and namedState.log and namedState.log[1]
        if openedEv and openedEv.lots then
            T.eq(countKind(namedState, "CL_LOTS"), 0, "a short open carries the lots")
        else
            T.eq(namedState and namedState.log and namedState.log[2] and namedState.log[2].kind,
                "CL_LOTS", "a long open is followed by lots")
        end
        local gearMsgs = RaidSim.Sent(sim, "CL_GEAR")
        T.eq(#gearMsgs, 5, "every client sends one gear snapshot")
        T.eq(gearMsgs[1] and gearMsgs[1].prefix, "KARTCLB", "gear uses the bulk prefix")
        local outfit = namedState and namedState.loadouts and namedState.loadouts[MERRIT]
        T.eq(type(outfit and outfit.spec), "number", "the snapshot names a spec")
        T.is_nil(outfit and outfit.sim, "the snapshot has no sim number")
        T.eq(outfit and outfit.gear and outfit.gear[1], plate.link, "head is in the snapshot")
        T.eq(outfit and outfit.gear and outfit.gear[3], shoulder, "the shoulder tier slot is in the snapshot")
        T.is_nil(outfit and outfit.gear and outfit.gear[5], "an empty chest slot is left out")
        T.eq(outfit and outfit.tier and outfit.tier[1], plate.link, "head is stored with the tier slots")
        local peerOutfit = peerState and peerState.loadouts and peerState.loadouts[BRAMOR]
        T.deep_eq(namedState and namedState.loadouts and namedState.loadouts[BRAMOR]
            and namedState.loadouts[BRAMOR].gear,
            peerOutfit and peerOutfit.gear, "the raid stores the same gear")
        RaidSim.As(merrit, function()
            KARTTEST.FireEvent("PLAYER_LOGOUT")
        end)
        local saved = merrit.env.KART_LCSession.byGuid[MERRIT]
        local savedGear = saved and saved.session and saved.session.loadouts
            and saved.session.loadouts[MERRIT] and saved.session.loadouts[MERRIT].gear
        T.deep_eq(savedGear, outfit and outfit.gear, "the saved gear matches the snapshot")
        T.eq(merrit.KART.LCSession.diag.abandoned, 0, "the snapshot does not abandon the save")
        local hashBefore = namedState and namedState.sheetHash
        local writerBefore = namedState and namedState.writer
        RaidSim.As(merrit, function()
            T.eq(merrit.KART.LC.PublishSheet({
                council = true, distributor = MERRIT, buttons = { "Later" },
            }), true, "the distributor republishes while the session is open")
        end)
        local laterState = merrit.KART.LC.State()
        T.eq(laterState and laterState.writer, writerBefore, "a later sheet does not retake the open session")
        T.eq(laterState and laterState.sheetHash, hashBefore, "a later sheet does not rewrite the stored hash")
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LC.PublishSheet({ council = false, distributor = MERRIT }), true,
                "the leader publishes the path off")
        end)
        T.is_nil(merrit.KART.LC.State(), "turning the sheet off drops the open session")
        RaidSim.As(bramor, function()
            bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT })
        end)

        reset()
        local splitEnc = 3193
        KARTTEST.encounterDrops[splitEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
        }
        local realEncode = merrit.KART.LC.Encode
        local encodes = 0
        merrit.KART.LC.Encode = function(...)
            encodes = encodes + 1
            if encodes == 1 then return string.rep("x", 256) end
            return realEncode(...)
        end
        RaidSim.ClearLog(sim)
        sim.prior.kill(merrit, splitEnc, 1)
        local splitOk = start()
        merrit.KART.LC.Encode = realEncode
        T.eq(splitOk, true, "an open that does not fit in one chunk still starts")
        local splitState = merrit.KART.LC.State()
        T.is_nil(splitState and splitState.log[1] and splitState.log[1].lots, "the long open leaves the lots out")
        T.eq(splitState and splitState.log[2] and splitState.log[2].kind, "CL_LOTS", "lots are the next event")
        T.truthy(splitState and merrit.KART.LCSession.Lots(splitState), "the following event still supplies the lots")

        reset()
        KARTTEST.inventory = {}
        local tradeEnc = 3194
        KARTTEST.encounterDrops[tradeEnc] = {
            { lootListKey = 1, itemHyperlink = plate.link },
            { lootListKey = 2, itemHyperlink = okayItem.link },
            { lootListKey = 3, itemHyperlink = weaponItem.link },
        }
        local tradeAt = sim.prior.kill(merrit, tradeEnc, 1)
        T.eq(start(), true, "the trade session opens")
        local plateKey = key(PLATE, 1, tradeEnc, tradeAt)
        local fingerKey = key(OKAY, 1, tradeEnc, tradeAt)
        local axeKey = key(WEAPON, 1, tradeEnc, tradeAt)
        KARTTEST.bags[0] = { plate.link, okayItem.link, weaponItem.link }
        KARTTEST.bagTradeTime[plate.link] = 5400
        local soon = (BIND_TRADE_TIME_REMAINING:gsub("%%%d+%$s", "%%s")):gsub("%%s", "soon")
        C_TooltipInfo.GetBagItem = function(bag, slot)
            local link = (KARTTEST.bags[bag] or {})[slot]
            if link == okayItem.link then
                return { lines = { { leftText = soon } } }
            end
            return realBagTip(bag, slot)
        end
        local reportedAt = GetServerTime()
        RaidSim.As(bramor, function()
            T.eq(bramor.KART.LCLoot.ReportSelf(plateKey), true, "the holder reports the plate")
            T.eq(bramor.KART.LCLoot.ReportSelf(fingerKey), true, "the holder reports the ring")
            T.eq(bramor.KART.LCLoot.ReportSelf(axeKey), false, "a copy that cannot be traded is not reported")
            T.eq(bramor.KART.LC.SendReport({ dropKey = axeKey, playerGUID = BRAMOR }), true,
                "a report without a clock")
        end)
        local tradeState = merrit.KART.LC.State()
        local plateHeld = merrit.KART.LCSession.Held(tradeState, plateKey)
        local ringHeld = merrit.KART.LCSession.Held(tradeState, fingerKey)
        local axeHeld = merrit.KART.LCSession.Held(tradeState, axeKey)
        T.eq(plateHeld and plateHeld.playerGUID, BRAMOR, "the plate hold is the reporter")
        T.eq(plateHeld and plateHeld.deadline, reportedAt + 5400, "a parsed line is server time plus the seconds")
        T.eq(ringHeld and ringHeld.playerGUID, BRAMOR, "the ring hold is the reporter")
        T.eq(ringHeld and ringHeld.deadline, tradeAt + 14400, "an unparsed line is the kill plus four hours")
        T.eq(axeHeld and axeHeld.playerGUID, BRAMOR, "the weapon hold is the reporter")
        T.is_nil(axeHeld and axeHeld.deadline, "a missing trade line leaves the deadline empty")
        RaidSim.As(alric, function()
            T.eq(alric.KART.LC.SendReport({ dropKey = plateKey, playerGUID = BRAMOR }), false,
                "a report cannot name another character")
            T.eq(alric.KART.LC.SendReport({
                dropKey = plateKey, playerGUID = ALRIC, reading = 10,
            }), true, "a later report may still name its own sender")
        end)
        local stillHeld = merrit.KART.LCSession.Held(merrit.KART.LC.State(), plateKey)
        T.eq(stillHeld and stillHeld.playerGUID, BRAMOR, "a later report does not replace the holder")

        KARTTEST.inventory = {}
        KARTTEST.bags = {}
        KARTTEST.bagTradeTime = {}
        C_TooltipInfo.GetBagItem = realBagTip
        proveFix()
        local elapsed = os.clock() - started
        print(string.format("lc-sheet %.4fs", elapsed))
        T.eq(elapsed < 0.30, true, "the sheet cases stay under 0.30 s (target 0.10 s)")
    end
    proveSheet()

    local function proveRoll()
        local started = os.clock()
        local withNeed = rollId()
        arm(withNeed, plate.link, true, true)
        KARTTEST.rolls[withNeed].canTransmog = true
        roll(bramor, withNeed)
        expect(withNeed, LOOT_ROLL_TYPE_NEED, bramor.unit, "need wins when transmog is also offered")

        local both = rollId()
        arm(both, plate.link, false, true)
        KARTTEST.rolls[both].canTransmog = true
        roll(bramor, both)
        expect(both, TRANSMOG, bramor.unit, "transmog replaces greed when both are offered")
        local confirmed = #KARTTEST.confirmedRolls
        local hidden = #(KARTTEST.popupHides or {})
        local confirmTimers = #KARTTEST.timers
        RaidSim.As(bramor, function()
            KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", both, TRANSMOG, "")
        end)
        T.eq(#KARTTEST.confirmedRolls, confirmed + 1, "the holder confirms the transmog roll")
        T.eq(KARTTEST.confirmedRolls[#KARTTEST.confirmedRolls].roll, TRANSMOG,
            "the transmog confirm repeats button 4")
        T.eq(#(KARTTEST.popupHides or {}), hidden, "the confirm does not hide the popup")
        T.eq(#KARTTEST.timers, confirmTimers, "the confirm arms no timer")

        local foreign = rollId()
        arm(foreign, plate.link, false, false)
        KARTTEST.rolls[foreign].canTransmog = true
        roll(bramor, foreign)
        local foreignConfirms = #KARTTEST.confirmedRolls
        local foreignHides = #KARTTEST.popupHides
        RaidSim.As(alric, function()
            KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", foreign, TRANSMOG, "")
        end)
        T.eq(#KARTTEST.confirmedRolls, foreignConfirms, "another client does not confirm transmog")
        T.eq(#KARTTEST.popupHides, foreignHides, "another client does not hide the popup")

        local swapped = rollId()
        arm(swapped, plate.link, false, true)
        KARTTEST.rolls[swapped].canTransmog = true
        roll(bramor, swapped)
        KARTTEST.rolls[swapped].link = weaponItem.link
        local swappedConfirms = #KARTTEST.confirmedRolls
        local swappedHides = #KARTTEST.popupHides
        RaidSim.As(bramor, function()
            KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", swapped, TRANSMOG, "")
        end)
        T.eq(#KARTTEST.confirmedRolls, swappedConfirms, "another link is not confirmed")
        T.eq(#KARTTEST.popupHides, swappedHides, "another link does not hide a popup")

        local dropped = rollId()
        arm(dropped, plate.link, false, false)
        KARTTEST.rolls[dropped].canTransmog = true
        roll(bramor, dropped)
        local droppedConfirms = #KARTTEST.confirmedRolls
        local droppedHides = #KARTTEST.popupHides
        RaidSim.As(bramor, function()
            KARTTEST.FireEvent("CANCEL_LOOT_ROLL", dropped)
            KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", dropped, TRANSMOG, "")
        end)
        T.eq(#KARTTEST.confirmedRolls, droppedConfirms, "a cancelled transmog roll is not confirmed")
        T.eq(#KARTTEST.popupHides, droppedHides, "a cancelled transmog roll hides nothing")

        local thrown = rollId()
        arm(thrown, plate.link, true, true)
        roll(bramor, thrown)
        local thrownBefore = #KARTTEST.confirmedRolls
        local realConfirm = _G.ConfirmLootRoll
        _G.ConfirmLootRoll = function() error("confirm refused") end
        local escaped = not pcall(function()
            RaidSim.As(bramor, function()
                KARTTEST.FireEvent("CONFIRM_LOOT_ROLL", thrown, LOOT_ROLL_TYPE_NEED, "")
            end)
        end)
        _G.ConfirmLootRoll = realConfirm
        T.eq(escaped, false, "a confirm that throws does not escape")
        T.eq(#KARTTEST.confirmedRolls, thrownBefore, "a confirm that throws records nothing")
        T.eq(#(KARTTEST.popupHides or {}), 0, "no confirm hides a popup")

        local elapsed = os.clock() - started
        print(string.format("lc-roll %.4fs", elapsed))
        T.eq(elapsed < 0.06, true, "the roll cases stay under 0.06 s (target 0.02 s)")
    end
    proveRoll()

    for i = 1, #KARTTEST.lootRolls do
        local row = KARTTEST.lootRolls[i]
        if row.by == bramor.unit then
            local kept = row.rollType == LOOT_ROLL_TYPE_NEED or row.rollType == LOOT_ROLL_TYPE_GREED
                or row.rollType == TRANSMOG
            T.eq(kept, true, "the holder never passes")
        else
            T.eq(row.rollType, LOOT_ROLL_TYPE_PASS, "only the holder needs, greeds, or takes transmog")
        end
    end
end, debug.traceback)

restore()
if not ok then error(err, 0) end
