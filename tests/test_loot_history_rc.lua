-- The RC path of the loot history from RC's award to every raider's store. The stand-in below
-- keeps its loot table the way RC's ml_core does, and only RC's own messages and calls reach KART.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim
local FILES = { "LootHistory.lua", "LootHistoryRC.lua" }

local savedCouncil, savedMl = _G.RCLootCouncil, _G.RCLootCouncilML

local HELM = "|cffa335ee|Hitem:19019::::::::80:::::::::|h[Helm]|h|r"
local BLADE = "|cffa335ee|Hitem:17182::::::::80:::::::::|h[Blade]|h|r"
local RING = "|cffa335ee|Hitem:18832::::::::80:::::::::|h[Ring]|h|r"

-- RC's master looter module: one entry per drop, kept after the session ends so a finished
-- session can still be awarded again, and gone after a reload.
local function InstallRC(client)
    local listeners, count = {}, 0
    local addon = { testMode = false }
    local ml = { lootTable = {}, oldLootTable = {}, running = false }
    -- The addon reads both through _G, which every simulated client shares. Only the lead uses them.
    _G.RCLootCouncil, _G.RCLootCouncilML = addon, ml

    function ml:TrackAndLogLoot(winner, link, responseID, boss, _, session)
        if addon.testMode then return nil end
        count = count + 1
        local history = { id = GetServerTime() .. "-" .. count, lootWon = link, boss = boss, response = "BIS",
            date = "2026/09/22" }
        listeners.RCMLLootHistorySend(nil, history, winner, responseID, boss, nil, session)
        return history
    end
    function ml:StartSession(items)
        for _, link in ipairs(items) do self.lootTable[#self.lootTable + 1] = { link = link } end
        self.running = true
    end
    function ml:EndSession()
        self.oldLootTable, self.lootTable, self.running = self.lootTable, {}, false
        addon.testMode = false
    end
    function ml:Award(session, winner)
        if #self.lootTable == 0 then
            if #self.oldLootTable == 0 then return false end
            self.lootTable = self.oldLootTable
        end
        local entry = self.lootTable[session]
        entry.awarded = winner
        listeners.RCMLAwardSuccess(nil, session, winner, addon.testMode and "test_mode" or "indirect",
            entry.link, "BIS")
        self:TrackAndLogLoot(winner, entry.link, 1, "Boss", nil, session)
        return true
    end

    RaidSim.As(client, function()
        client.KART.LH.RegisterRC({ RegisterMessage = function(_, name, fn) listeners[name] = fn end })
    end)
    return ml, addon
end

local function Raid()
    local sim, lead, other = F.NewRaid(FILES)
    for _, client in ipairs(sim.clients) do client.env.KART_Settings.kartCouncilActive = false end
    local ml, addon = InstallRC(lead)
    return sim, lead, other, ml, addon
end

local function Settle(sim)
    KARTTEST.AdvanceTime(1)
    for _ = 1, 4 do
        for _, c in ipairs(sim.clients) do c.CTL.avail = c.CTL.BURST end
        KARTTEST.AdvanceTime(0.1)
    end
end

local function Award(sim, lead, ml, session, winner)
    local ok
    RaidSim.As(lead, function() ok = ml:Award(session, winner) end)
    Settle(sim)
    return ok
end

local function Rows(client)
    local out = {}
    for _, row in ipairs(client.env.KART_LootHistory) do
        out[#out + 1] = row.winner .. " " .. (row.item:match("%[(.-)%]") or row.item)
    end
    table.sort(out)
    return table.concat(out, ", ")
end

local function BothHave(lead, other, want, label)
    T.eq(Rows(lead), want, label)
    T.eq(Rows(other), want, label .. ", also for a raider")
end

local sim, lead, other, ml = Raid()

-- Two bosses. Nothing looks at RC between them.
ml:StartSession({ HELM, HELM })
Award(sim, lead, ml, 1, "Ann")
Award(sim, lead, ml, 2, "Bob")
BothHave(lead, other, "Ann Helm, Bob Helm", "two copies in one session are two rows")
Award(sim, lead, ml, 2, "Cat")
BothHave(lead, other, "Ann Helm, Cat Helm", "a re-award replaces its own row only")
Award(sim, lead, ml, 2, "Dan")
BothHave(lead, other, "Ann Helm, Dan Helm", "a second re-award replaces it again")
ml:EndSession()
KARTTEST.AdvanceTime(300)
ml:StartSession({ BLADE, HELM })
Award(sim, lead, ml, 1, "Ann")
Award(sim, lead, ml, 2, "Cat")
BothHave(lead, other, "Ann Blade, Ann Helm, Cat Helm, Dan Helm",
    "the next boss deletes nothing, not even for the same item in the same place")
ml:EndSession()
Award(sim, lead, ml, 2, "Bob")
BothHave(lead, other, "Ann Blade, Ann Helm, Bob Helm, Dan Helm",
    "a re-award after the session has ended still replaces")
ml:EndSession()

-- The lead reloads. RC's loot tables are gone, the saved rows are not. Some of them were
-- written by 4.7.0, which stored a counter that started at 0 again on every login.
local saved, theirs = lead.env.KART_LootHistory, other.env.KART_LootHistory
for _, rows in ipairs({ saved, theirs }) do
    for _, row in ipairs(rows) do row.generation = 1 end
end
KARTTEST.AdvanceTime(300)
local addon
sim, lead, other, ml, addon = Raid()
lead.env.KART_LootHistory, other.env.KART_LootHistory = saved, theirs
T.eq(Award(sim, lead, ml, 1, "Dan"), false, "RC has nothing to re-award after a reload")
ml:StartSession({ RING, HELM })
Award(sim, lead, ml, 1, "Ann")
Award(sim, lead, ml, 2, "Bob")
BothHave(lead, other, "Ann Blade, Ann Helm, Ann Ring, Bob Helm, Bob Helm, Dan Helm",
    "awards after a reload delete no saved row")
Award(sim, lead, ml, 1, "Cat")
BothHave(lead, other, "Ann Blade, Ann Helm, Bob Helm, Bob Helm, Cat Ring, Dan Helm",
    "a re-award after the reload replaces its own row")
ml:EndSession()

-- Two council clicks can reach the lead in one frame, before the first award is written.
ml:StartSession({ BLADE, RING })
RaidSim.As(lead, function()
    ml:Award(1, "Eve")
    ml:Award(2, "Fay")
    ml:Award(2, "Gus")
end)
Settle(sim)
BothHave(lead, other, "Ann Blade, Ann Helm, Bob Helm, Bob Helm, Cat Ring, Dan Helm, Eve Blade, Gus Ring",
    "awards in one frame are all stored, and a re-award among them replaces")
for _, c in ipairs({ lead, other }) do
    local rows = c.env.KART_LootHistory
    for i = #rows, 1, -1 do
        if rows[i].winner == "Eve" or rows[i].winner == "Gus" then table.remove(rows, i) end
    end
end
ml:EndSession()
ml.oldLootTable = { { link = RING } }

-- A row deleted by hand is not there to replace.
local ring
for _, row in ipairs(lead.env.KART_LootHistory) do
    if row.item == RING then ring = row.id end
end
RaidSim.As(lead, function() lead.KART.LH.DeleteEntry(ring) end)
Settle(sim)
Award(sim, lead, ml, 1, "Dan")
BothHave(lead, other, "Ann Blade, Ann Helm, Bob Helm, Bob Helm, Dan Helm, Dan Ring",
    "a re-award after the row was deleted is a new row")
ml:EndSession()

-- /rc test runs the same award path. RC logs nothing there, and the test ends right after the award.
local before = Rows(lead)
addon.testMode = true
ml:StartSession({ BLADE })
RaidSim.As(lead, function()
    ml:Award(1, "Bob")
    ml:EndSession()
end)
Settle(sim)
BothHave(lead, other, before, "an award from RC's test mode is not stored")
ml:StartSession({ BLADE })
Award(sim, lead, ml, 1, "Bob")
T.truthy(Rows(lead):find("Bob Blade", 1, true), "the next real award is stored")

_G.RCLootCouncil, _G.RCLootCouncilML = savedCouncil, savedMl
