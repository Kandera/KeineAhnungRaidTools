-- KASC transport diagnostics (4.0: built-in LC /kart status removed).

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local OUTSIDER = "Nobody-Elsewhere"

do
    local sim, lm = F.NewRaid()
    local diag = lm.KASC:Diagnostics()

    local before = diag.sendRejected
    RaidSim.As(lm, function() lm.KASC:Send("LC_PROBE") end)
    T.eq(diag.sendRejected, before, "a send the client accepts is not counted as rejected")
    T.eq(diag.sendQueued, 0, "and not counted as queued either")

    sim.sendResult = 5
    RaidSim.As(lm, function() lm.KASC:Send("LC_PROBE") end)
    sim.sendResult = nil
    T.eq(diag.sendRejected, before + 1, "a refusal the transport cannot fix is counted")

    local heard = 0
    for _, c in ipairs(sim.clients) do
        RaidSim.As(c, function()
            c.KASC:RegisterMessage("LC_DIAGPROBE", {}, function() heard = heard + 1 end)
        end)
    end
    RaidSim.As(lm, function() lm.KASC:Send("LC_DIAGPROBE") end)
    local delivered = heard
    T.truthy(delivered > 0, "the probe reaches the raid when the client accepts it")

    sim.sendResult = 5
    RaidSim.As(lm, function() lm.KASC:Send("LC_DIAGPROBE") end)
    sim.sendResult = nil
    T.eq(heard, delivered, "and a refused message reaches nobody")

    sim.sendResult = 3
    RaidSim.As(lm, function() lm.KASC:Send("LC_PROBE") end)
    sim.sendResult = nil
    T.eq(diag.sendRejected, before + 2, "a throttle is not counted as a refusal")
    T.eq(diag.sendQueued, 1, "it is counted as a wait")
    KARTTEST.AdvanceTime(2)
end

do
    local sim, lm = F.NewRaid()
    local diag = lm.KASC:Diagnostics()

    local before = diag.sentByToken.LC_TOKENPROBE or 0
    RaidSim.As(lm, function() lm.KASC:Send("LC_TOKENPROBE:payload") end)
    RaidSim.As(lm, function() lm.KASC:Send("LC_TOKENPROBE:other") end)
    T.eq(diag.sentByToken.LC_TOKENPROBE, before + 2, "two sends under one token count twice")

    RaidSim.As(lm, function()
        lm.KASC:OnRestrictionChanged(1, 2)
        lm.KASC:Send("LC_TOKENPROBE:during")
        lm.KASC:OnRestrictionChanged(1, 0)
    end)
    T.eq(diag.sentByToken.LC_TOKENPROBE, before + 2,
        "a send the restriction gate dropped counts as no message on the wire")

    -- No restriction event. The live encounter and chat-lockdown calls are enough.
    local heldBefore = diag.sendHeldBack
    local droppedBefore = diag.sendDroppedRestricted
    local heard = 0
    for _, c in ipairs(sim.clients) do
        RaidSim.As(c, function()
            c.KASC:RegisterMessage("LC_LIVEHOLD", {}, function() heard = heard + 1 end)
            c.KASC:RegisterMessage("LC_LIVEDROP", {}, function() heard = heard + 1 end)
        end)
    end
    _G.C_InstanceEncounter = {
        IsEncounterInProgress = function() return true end,
    }
    RaidSim.As(lm, function()
        lm.KASC:Send("LC_LIVEHOLD", nil, nil, { guaranteed = true })
        lm.KASC:Send("LC_LIVEDROP")
    end)
    T.eq(heard, 0, "a live encounter without the restriction event sends nothing")
    T.eq(diag.sendHeldBack, heldBefore + 1, "a guaranteed send is held for the encounter")
    T.eq(diag.sendDroppedRestricted, droppedBefore + 1,
        "a send that is not guaranteed is dropped during the encounter")
    _G.C_InstanceEncounter.IsEncounterInProgress = function() return false end
    RaidSim.As(lm, function() lm.KASC:OnRestrictionChanged(1, 0) end)
    T.truthy(heard > 0, "the held send goes out once the encounter and the gate are clear")
    T.eq(diag.sentByToken.LC_LIVEDROP or 0, 0, "the dropped send is not delivered afterwards")
    _G.C_InstanceEncounter = nil

    local lockHeard = 0
    RaidSim.As(lm, function()
        lm.KASC:RegisterMessage("LC_LIVELOCK", {}, function() lockHeard = lockHeard + 1 end)
    end)
    local lockHeld = diag.sendHeldBack
    local lockDropped = diag.sendDroppedRestricted
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    RaidSim.As(lm, function()
        lm.KASC:Send("LC_LIVELOCK", nil, nil, { guaranteed = true })
        lm.KASC:Send("LC_LIVELOCKDROP")
    end)
    T.eq(lockHeard, 0, "chat lockdown without the restriction event sends nothing")
    T.eq(diag.sendHeldBack, lockHeld + 1, "a guaranteed send is held during chat lockdown")
    T.eq(diag.sendDroppedRestricted, lockDropped + 1,
        "a send that is not guaranteed is dropped during chat lockdown")
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    -- The hold is real until an open-gate event. Drop it here so the next case
    -- does not inherit LC_LIVELOCK.
    RaidSim.As(lm, function() lm.KASC:OnRestrictionChanged(1, 0) end)

    _G.C_InstanceEncounter = {
        IsEncounterInProgress = function() error("probe failed") end,
    }
    local thrownBefore = diag.sentByToken.LC_TOKENPROBE or 0
    RaidSim.As(lm, function() lm.KASC:Send("LC_TOKENPROBE:after-throw") end)
    T.eq(diag.sentByToken.LC_TOKENPROBE, thrownBefore + 1,
        "a throwing encounter probe does not close the gate")
    _G.C_InstanceEncounter = nil

    RaidSim.As(lm, function()
        lm.KASC.diag.sentByToken = nil
        lm.KASC:Send("LC_TOKENPROBE:after-upgrade")
    end)
    T.eq(lm.KASC:Diagnostics().sentByToken.LC_TOKENPROBE, 1,
        "a diag table inherited from an older minor grows the counter instead of erroring the send")
end

do
    -- Restriction can clear while the encounter API still says the pull is on.
    -- The held send has to wait for ENCOUNTER_END, not for the next restriction event.
    local sim, lm = F.NewRaid()
    local heard = 0
    for _, c in ipairs(sim.clients) do
        RaidSim.As(c, function()
            c.KASC:RegisterMessage("LC_ENCOUNTEREND", {}, function() heard = heard + 1 end)
        end)
    end
    _G.C_InstanceEncounter = {
        IsEncounterInProgress = function() return true end,
    }
    RaidSim.As(lm, function()
        lm.KASC:OnRestrictionChanged(1, 2)
        lm.KASC:Send("LC_ENCOUNTEREND", nil, nil, { guaranteed = true })
        lm.KASC:OnRestrictionChanged(1, 0)
    end)
    T.eq(heard, 0, "a restriction clear during the encounter does not flush the held send")
    _G.C_InstanceEncounter.IsEncounterInProgress = function() return false end
    RaidSim.As(lm, function()
        KARTTEST.FireEvent("ENCOUNTER_END", 3470, "Boss", 16, 20, 1)
    end)
    T.truthy(heard > 0, "ENCOUNTER_END flushes the held send once the encounter is over")
    _G.C_InstanceEncounter = nil
end

do
    local _, lm = F.NewRaid()
    local diag = lm.KASC:Diagnostics()
    local realSend = _G.C_ChatInfo.SendAddonMessage
    _G.C_ChatInfo.SendAddonMessage = function() end
    RaidSim.As(lm, function() lm.KASC:Send("LC_PROBE") end)
    _G.C_ChatInfo.SendAddonMessage = realSend
    T.eq(diag.sendRejected, 0, "a client that returns nothing is not treated as a refusal")
end

do
    local _, lm = F.NewRaid()
    local diag = lm.KASC:Diagnostics()

    RaidSim.As(lm, function() lm.KASC.Dispatch("LC_NO_SUCH_TOKEN:1", "RAID", OUTSIDER) end)
    T.eq(diag.dropUnknownToken, 1, "a token this client has no handler for is counted, not just dropped")

    RaidSim.As(lm, function()
        lm.KASC:RegisterMessage("DIAG_GROUPPROBE", { payload = true, group = true }, function() end)
        lm.KASC.Dispatch("DIAG_GROUPPROBE:1", "WHISPER", OUTSIDER)
    end)
    T.eq(diag.dropNotInGroup, 1, "and so is a group-scoped message from somebody outside the group")
    T.eq(diag.dropUnknownToken, 1, "each drop counts once, against its own reason")
end
