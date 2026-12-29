-- Stufe 3: the envelope roundtrip, one notice per bad proto, and the three retry delays.
-- Time moves only through KARTTEST.AdvanceTime. No frame.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"
local ENC = 2812
local KILL = 1700000000
local ITEM = 212394
local REASON = "bis"

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootHistoryRC.lua",
})

local KEY = bramor.KART.LCSession.DropKey(ITEM, 1, ENC, KILL)

local function flag(on)
    for _, client in ipairs(sim.clients) do
        client.env.KART_Settings.kartCouncilActive = on and true or false
        RaidSim.As(client, function()
            client.KART.LC.SyncBound()
        end)
    end
end

local function reset()
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
    end
end

local function sheet(distributor)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.SetSheet({ distributor = distributor })
    end
end

local function refill()
    for _, c in ipairs(sim.clients) do
        if c.CTL then c.CTL.avail = c.CTL.BURST end
    end
end

local function broadcast(client, ev)
    local ok, why
    refill()
    RaidSim.As(client, function()
        ok, why = client.KART.LC.Broadcast(ev)
    end)
    return ok, why
end

local function opened(sessionId)
    return {
        kind = "CL_OPENED",
        logNo = 1,
        generation = 1,
        sessionId = sessionId,
        encounter = ENC,
        killedAt = KILL,
        drops = { { itemID = ITEM, copy = 1 } },
        raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
        sheetHash = "sheet-a",
        writer = MERRIT,
    }
end

local function held(sessionId, logNo)
    return {
        kind = "CL_HELD",
        logNo = logNo,
        generation = 1,
        sessionId = sessionId,
        dropKey = KEY,
        playerGUID = BRAMOR,
    }
end

local function go(t0, mark)
    local wait = (t0 + mark) - KARTTEST.now
    if wait < 0 then wait = 0 end
    refill()
    KARTTEST.AdvanceTime(wait + 0.0001)
end

flag(true)
sheet(MERRIT)

-- ===== Roundtrip ----------------------------------------------------------------------

do
    local bytes = string.char(255, 255, 255)
    T.eq(C_EncodingUtil.EncodeBase64(bytes, Enum.Base64Variant.Standard), "////",
        "standard Base64 keeps the standard alphabet")
    T.eq(C_EncodingUtil.EncodeBase64(bytes, Enum.Base64Variant.StandardUrlSafe), "____",
        "url-safe Base64 swaps the last two characters")
    T.eq(C_EncodingUtil.DecodeBase64("aGVsbG8=", Enum.Base64Variant.Standard), "hello",
        "standard Base64 decodes a known word")
    T.eq(C_EncodingUtil.EncodeBase64("hello", Enum.Base64Variant.StandardUrlSafe), "aGVsbG8=",
        "a word without the swapped characters stays padded")

    local link = "|cff0070dd|Hitem:212394" .. string.rep(":0", 140) .. "|h[Midnight]|h|r"
    T.truthy(#link > 255, "the midnight link is longer than one addon chunk")
    local envelope = {
        proto = 1,
        kind = "CL_HELD",
        dest = MERRIT,
        scope = "council",
        body = { item = link, ok = true, n = 1.5, list = { link, "x" } },
    }
    local packed = C_EncodingUtil.SerializeCBOR(envelope)
    local compressed = C_EncodingUtil.CompressString(
        packed, Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize)
    local encoded = C_EncodingUtil.EncodeBase64(compressed, Enum.Base64Variant.StandardUrlSafe)
    T.truthy(type(compressed) == "string" and compressed ~= packed, "the stand-in compression wraps the dump")
    local back = C_EncodingUtil.DeserializeCBOR(
        C_EncodingUtil.DecompressString(
            C_EncodingUtil.DecodeBase64(encoded, Enum.Base64Variant.StandardUrlSafe),
            Enum.CompressionMethod.Deflate))
    T.eq(back.proto, 1, "the pipeline keeps proto")
    T.eq(back.kind, "CL_HELD", "the pipeline keeps kind")
    T.eq(back.dest, MERRIT, "the pipeline keeps dest")
    T.eq(back.scope, "council", "the pipeline keeps scope")
    T.eq(back.body.item, link, "the pipeline keeps the long link")
    T.eq(back.body.ok, true, "the pipeline keeps a boolean")
    T.eq(back.body.n, 1.5, "the pipeline keeps a fraction")
    T.eq(back.body.list[1], link, "the pipeline keeps a nested link")
    T.eq(back.body.list[2], "x", "the pipeline keeps the second list entry")
    T.eq(#back.body.list, 2, "the pipeline keeps the list length")

    local text = merrit.KART.LC.Encode("CL_HELD", { logNo = 2, item = link, kind = "CL_HELD" }, MERRIT, nil)
    T.eq(KARTTEST.codecCall.method, Enum.CompressionMethod.Deflate, "encode asks for deflate")
    T.eq(KARTTEST.codecCall.level, Enum.CompressionLevel.OptimizeForSize, "encode asks for size")
    T.eq(KARTTEST.codecCall.variant, Enum.Base64Variant.StandardUrlSafe, "encode asks for url-safe base64")
    T.truthy(#text > 255, "the encoded long link does not fit in one chunk")
    local env = merrit.KART.LC.Decode(text)
    T.eq(env.proto, 1, "decode keeps proto")
    T.eq(env.kind, "CL_HELD", "decode keeps kind")
    T.eq(env.scope, "council", "decode keeps scope")
    T.eq(env.sender, MERRIT, "decode keeps the sender")
    T.is_nil(env.dest, "an ordered event has no dest")
    T.eq(env.body.item, link, "decode keeps the long link")

    reset()
    RaidSim.ClearLog(sim)
    T.eq(broadcast(merrit, opened("long")), true, "the long-link session opens")
    T.eq(broadcast(merrit, {
        kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "long",
        dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
        item = link, awardedBy = MERRIT, awardedAt = 1700001000,
    }), true, "the long award is sent")
    local split = false
    for _, entry in ipairs(sim.log) do
        if entry.prefix == "KARTCL" and type(entry.msg) == "string" and entry.msg:sub(1, 1) == "\001" then
            split = true
        end
    end
    T.eq(split, true, "acecomm splits the long award")
    T.eq(alric.KART.LC.State("long").log[2].item, link, "the peer reassembles the long link")
    T.eq(merrit.KART.LC.State("long").logNo, 2, "the writer stays on log number 2")
    T.eq(#RaidSim.Sent(sim, "CL_GIVEN"), 1, "sent matches the decoded kind, not the base64 text")
end

-- ===== Bad proto: one line per sender ------------------------------------------------

do
    local function badText(proto)
        local envelope = {
            proto = proto, kind = "CL_GIVEN", scope = "council", sender = "forged",
            body = { kind = "CL_GIVEN", logNo = 9, sessionId = "nope" },
        }
        return C_EncodingUtil.EncodeBase64(
            C_EncodingUtil.CompressString(
                C_EncodingUtil.SerializeCBOR(envelope),
                Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize),
            Enum.Base64Variant.StandardUrlSafe)
    end
    local lines = {}
    local oldPrint = print
    _G.print = function(...)
        lines[#lines + 1] = table.concat({ ... }, " ")
    end
    local function raw(client, text)
        refill()
        RaidSim.As(client, function()
            client.AceComm:SendCommMessage("KARTCL", text, "RAID", nil, "NORMAL", function() end)
        end)
    end
    reset()
    RaidSim.ClearLog(sim)
    local okRun, errRun = pcall(function()
        raw(merrit, badText(2))
        raw(merrit, badText(2))
        raw(alric, badText(3))
        raw(merrit, "!!!!")
    end)
    _G.print = oldPrint
    if not okRun then error(errRun, 0) end
    local function count(who)
        local n = 0
        for i = 1, #lines do
            if lines[i]:find(who, 1, true) then n = n + 1 end
        end
        return n
    end
    T.eq(count("Merrit-TarrenMill"), #sim.clients, "one proto notice per client for the first sender")
    T.eq(count("Alric-TarrenMill"), #sim.clients, "the other sender gets one notice")
    T.eq(#lines, #sim.clients * 2, "a repeat and a garbage payload add no notice")
    T.is_nil(alric.KART.LC.State("nope"), "a bad proto opens nothing")
    T.eq(pcall(merrit.KART.LC.Decode, "!!!!"), true, "garbage does not throw")
    T.is_nil(merrit.KART.LC.Decode("!!!!"), "garbage does not decode")
    local stringEnv = {
        proto = "1", kind = "CL_GIVEN", scope = "council",
        body = { kind = "CL_GIVEN", logNo = 1 },
    }
    local stringText = C_EncodingUtil.EncodeBase64(
        C_EncodingUtil.CompressString(
            C_EncodingUtil.SerializeCBOR(stringEnv),
            Enum.CompressionMethod.Deflate, Enum.CompressionLevel.OptimizeForSize),
        Enum.Base64Variant.StandardUrlSafe)
    T.is_nil(merrit.KART.LC.Decode(stringText), "a string proto is not a version")
end

-- ===== A true callback does not retry ------------------------------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    RaidSim.ClearLog(sim)
    T.eq(broadcast(merrit, opened("ok")), true, "the success session opens")
    local base = merrit.KART.LC.diag.sent
    local t0 = KARTTEST.now
    T.eq(broadcast(merrit, held("ok", 2)), true, "the success event is sent")
    T.eq(merrit.KART.LC.diag.sent, base + 1, "one logical send")
    T.eq(merrit.KART.LC.diag.retried, 0, "a true callback does not retry")
    go(t0, 6)
    T.eq(merrit.KART.LC.diag.sent, base + 1, "six seconds later there is still one send")
    T.eq(merrit.KART.LC.diag.retried, 0, "six seconds later there is still no retry")
    T.eq(merrit.KART.LC.diag.dropped, 0, "a success is not dropped")
    T.eq(alric.KART.LC.State("ok").logNo, 2, "the peer applied the one event")
end

-- ===== Three retries, then drop. A landed copy counts once. --------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    T.eq(broadcast(merrit, opened("try")), true, "the retry session opens")
    local ended = { kind = "CL_ENDED", logNo = 2, generation = 1, sessionId = "try" }
    local sample = merrit.KART.LC.Encode("CL_ENDED", ended, MERRIT, nil)
    T.truthy(#sample <= 255, "the failing payload is one chunk, so sent equals total")
    local base = merrit.KART.LC.diag.sent
    sim.failCallback = true
    local t0 = KARTTEST.now
    T.eq(broadcast(merrit, ended), true, "the failed event is applied locally")
    T.eq(merrit.KART.LC.diag.sent, base + 1, "the first attempt counts as sent")
    T.eq(merrit.KART.LC.diag.retried, 0, "the first attempt is not a retry")
    T.eq(alric.KART.LC.State("try").logNo, 2, "the first copy already landed")
    go(t0, 0.49)
    T.eq(merrit.KART.LC.diag.sent, base + 1, "nothing leaves before 0.5 seconds")
    go(t0, 0.5)
    T.eq(merrit.KART.LC.diag.sent, base + 2, "the first retry leaves at 0.5 seconds")
    T.eq(merrit.KART.LC.diag.retried, 1, "the first retry is counted")
    go(t0, 1.9)
    T.eq(merrit.KART.LC.diag.sent, base + 2, "nothing leaves between 0.5 and 2 seconds")
    go(t0, 2)
    T.eq(merrit.KART.LC.diag.sent, base + 3, "the second retry leaves at 2 seconds")
    T.eq(merrit.KART.LC.diag.retried, 2, "the second retry is counted")
    go(t0, 5.9)
    T.eq(merrit.KART.LC.diag.sent, base + 3, "nothing leaves between 2 and 6 seconds")
    go(t0, 6)
    T.eq(merrit.KART.LC.diag.sent, base + 4, "the third retry leaves at 6 seconds")
    T.eq(merrit.KART.LC.diag.retried, 3, "three retries are counted")
    T.eq(merrit.KART.LC.diag.dropped, 1, "the message is dropped after the budget")
    go(t0, 12)
    T.eq(merrit.KART.LC.diag.sent, base + 4, "nothing leaves after the drop")
    T.eq(merrit.KART.LC.diag.dropped, 1, "the drop is counted once")
    for _, client in ipairs(sim.clients) do
        T.eq(client.KART.LC.State("try").logNo, 2, client.name .. " counts the retry once")
        T.eq(client.KART.LC.State("try").closed, true, client.name .. " stays closed")
    end
    sim.failCallback = nil
end

-- ===== A retry during lockdown waits on the same list --------------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    T.eq(broadcast(merrit, opened("lock")), true, "the lockdown session opens")
    sim.failCallback = true
    T.eq(broadcast(merrit, {
        kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "lock",
        dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
        item = "item:212394", awardedBy = MERRIT,
    }), true, "the award is applied and the callback fails")
    local n = merrit.KART.LC.diag.sent
    local t0 = KARTTEST.now
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    go(t0, 0.5)
    T.eq(merrit.KART.LC.diag.sent, n, "a retry during lockdown does not send")
    T.eq(merrit.KART.LC.diag.retried, 0, "a waiting retry has not left yet")
    sim.failCallback = nil
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    RaidSim.ClearLog(sim)
    T.eq(broadcast(merrit, held("lock", 3)), true, "the next event flushes the waiting retry")
    local wire = {}
    for _, entry in ipairs(RaidSim.Messages(sim)) do
        if entry.channel ~= "WHISPER" and entry.prefix == "KARTCL" then
            local env = bramor.KART.LC.Decode(entry.msg)
            if env and type(env.body) == "table" then
                wire[#wire + 1] = env.kind .. ":" .. tostring(env.body.logNo)
            end
        end
    end
    T.eq(wire[1], "CL_GIVEN:2", "the waiting retry leaves before the new event")
    T.eq(wire[2], "CL_HELD:3", "the new event follows the retry")
    T.eq(alric.KART.LC.State("lock").logNo, 3, "the peer follows 2 then 3")
end

-- ===== After the pull, a failure does not wait for the next one ----------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    T.eq(broadcast(merrit, opened("pull")), true, "the pull session opens")
    _G.C_InstanceEncounter = { IsEncounterInProgress = function() return true end }
    local base = merrit.KART.LC.diag.sent
    T.eq(broadcast(merrit, held("pull", 2)), true, "the event waits out the pull")
    T.eq(merrit.KART.LC.diag.sent, base, "a pull sends nothing")
    T.eq(alric.KART.LC.State("pull").logNo, 1, "the peer waits")
    _G.C_InstanceEncounter.IsEncounterInProgress = function() return false end
    sim.failCallback = true
    local t0 = KARTTEST.now
    refill()
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("ENCOUNTER_END", ENC, "Boss", 16, 20, 1)
    end)
    T.eq(merrit.KART.LC.diag.sent, base + 1, "the flush sends once the pull is over")
    T.eq(merrit.KART.LC.diag.retried, 0, "the flush itself is not a retry")
    go(t0, 0.5)
    T.eq(merrit.KART.LC.diag.sent, base + 2, "the failure retries without another pull")
    T.eq(merrit.KART.LC.diag.retried, 1, "that retry is counted")
    T.eq(alric.KART.LC.State("pull").logNo, 2, "the peer has the one event")
    _G.C_InstanceEncounter = nil
    sim.failCallback = nil
    reset()
end

-- ===== A gap question is counted once -------------------------------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    RaidSim.ClearLog(sim)
    T.eq(broadcast(merrit, opened("gap")), true, "the gap session opens")
    RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:")
    broadcast(merrit, {
        kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "gap",
        dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
        item = "item:212394", awardedBy = MERRIT,
    })
    broadcast(merrit, held("gap", 3))
    T.eq(alric.KART.LC.diag.gapRequested, 1, "the client behind asks once")
    T.eq(merrit.KART.LC.diag.gapRequested, 0, "the writer does not ask")
    T.eq(#RaidSim.Sent(sim, "CL_GAP"), 1, "the gap question is one decoded kind")
    RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:", false)
end

-- ===== A retry waits in front of a later held event ----------------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    sim.sendResult = nil
    T.eq(broadcast(merrit, opened("order")), true, "the order session opens")
    sim.sendResult = 9
    local t0 = KARTTEST.now
    T.eq(broadcast(merrit, held("order", 2)), true, "log number 2 is refused")
    T.eq(alric.KART.LC.State("order").logNo, 1, "the refused event does not arrive")
    sim.sendResult = nil
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    T.eq(broadcast(merrit, held("order", 3)), true, "log number 3 waits behind the retry")
    go(t0, 0.5)
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    RaidSim.ClearLog(sim)
    refill()
    RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
    local wire = {}
    for _, entry in ipairs(RaidSim.Messages(sim)) do
        if entry.channel ~= "WHISPER" and entry.prefix == "KARTCL" then
            local env = bramor.KART.LC.Decode(entry.msg)
            if env and type(env.body) == "table" then
                wire[#wire + 1] = env.kind .. ":" .. tostring(env.body.logNo)
            end
        end
    end
    T.eq(wire[1], "CL_HELD:2", "the retry leaves before the later event")
    T.eq(wire[2], "CL_HELD:3", "the later event follows the retry")
    for _, client in ipairs(sim.clients) do
        T.eq(client.KART.LC.diag.gapRequested, 0, client.name .. " does not ask")
        T.eq(client.KART.LC.State("order").logNo, 3, client.name .. " follows 2 then 3")
    end
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    sim.sendResult = nil
end

-- ===== A failed gap question is not queued -------------------------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    sim.sendResult = nil
    T.eq(broadcast(merrit, opened("gapfail")), true, "the gap-fail session opens")
    RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:")
    sim.sendResult = function(msg)
        local note = KARTTEST.codecByText and KARTTEST.codecByText[msg]
        if type(note) == "table" and note.kind == "CL_GAP" then return 9 end
        return 0
    end
    broadcast(merrit, {
        kind = "CL_GIVEN", logNo = 2, generation = 1, sessionId = "gapfail",
        dropKey = KEY, winnerGUID = CORVIN, holderGUID = BRAMOR, reason = REASON,
        item = "item:212394", awardedBy = MERRIT,
    })
    T.eq(broadcast(merrit, held("gapfail", 3)), true, "the hole makes Alric ask")
    T.eq(alric.KART.LC.diag.gapRequested, 1, "the refused whisper still counts as an ask")
    T.eq(broadcast(merrit, held("gapfail", 4)), true, "the next hole asks again at once")
    T.eq(alric.KART.LC.diag.gapRequested, 2, "a false whisper clears the ask lock")
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    local t0 = KARTTEST.now
    go(t0, 6)
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    RaidSim.ClearLog(sim)
    refill()
    for _, client in ipairs(sim.clients) do
        RaidSim.As(client, function() client.KASC:OnRestrictionChanged(1, 0) end)
    end
    T.eq(#sim.log, 0, "a failed gap question is not waiting when the restriction ends")
    RaidSim.DeafTo(sim, "Alric", "CL_GIVEN:2:", false)
    sim.sendResult = nil
    _G.C_ChatInfo.InChatMessagingLockdown = nil
end

-- ===== One encode failure does not eat the rest of the list --------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    sim.sendResult = nil
    T.eq(broadcast(merrit, opened("encode")), true, "the encode session opens")
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    T.eq(broadcast(merrit, held("encode", 2)), true, "log number 2 waits")
    T.eq(broadcast(merrit, held("encode", 3)), true, "log number 3 waits behind it")
    local orig = C_EncodingUtil.SerializeCBOR
    local calls = 0
    rawset(C_EncodingUtil, "SerializeCBOR", function(value)
        calls = calls + 1
        if calls == 1 then error("encode failed") end
        return orig(value)
    end)
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    RaidSim.ClearLog(sim)
    refill()
    local ran, errRun = pcall(function()
        RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
    end)
    rawset(C_EncodingUtil, "SerializeCBOR", orig)
    if not ran then error(errRun, 0) end
    T.eq(merrit.KART.LC.diag.dropped, 1, "the failed encode is dropped")
    local saw = false
    for _, entry in ipairs(RaidSim.Messages(sim)) do
        local env = bramor.KART.LC.Decode(entry.msg)
        if env and type(env.body) == "table" and env.body.logNo == 3 then saw = true end
    end
    T.eq(saw, true, "the later held event still leaves")
    _G.C_ChatInfo.InChatMessagingLockdown = nil
end

-- ===== A reset inside the callback does not arm a retry ------------------------------

do
    reset()
    sheet(MERRIT)
    sim.sendResult = nil
    sim.failCallback = function()
        merrit.KART.LC.Reset()
    end
    local t0 = KARTTEST.now
    T.eq(broadcast(merrit, opened("ticket")), true, "the callback can reset during the send")
    sim.failCallback = nil
    T.eq(merrit.KART.LC.diag.sent, 0, "reset cleared the send counter")
    go(t0, 6)
    T.eq(merrit.KART.LC.diag.sent, 0, "a callback after reset does not retry")
    T.eq(merrit.KART.LC.diag.retried, 0, "a callback after reset counts no retry")
    sheet(MERRIT)
end

-- ===== A real miss converges. The ask count is only logged. --------------------------

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    sim.sendResult = nil
    T.eq(broadcast(merrit, opened("miss")), true, "the miss session opens")
    local refuse = true
    sim.sendResult = function()
        if refuse then return 9 end
        return 0
    end
    local t0 = KARTTEST.now
    T.eq(broadcast(merrit, held("miss", 2)), true, "the first event is refused")
    T.eq(alric.KART.LC.State("miss").logNo, 1, "the refused event is not delivered")
    refuse = false
    T.eq(broadcast(merrit, held("miss", 3)), true, "the following event does leave")
    go(t0, 2)
    local want = merrit.KART.LC.State("miss").logNo
    for _, client in ipairs(sim.clients) do
        T.eq(client.KART.LC.State("miss").logNo, want, client.name .. " ends on the writer's log number")
    end
    local asked = 0
    for _, client in ipairs(sim.clients) do
        asked = asked + client.KART.LC.diag.gapRequested
    end
    print("LC3 gapRequested sum " .. asked)
    sim.sendResult = nil
end

-- ===== A reload adopts the log and drops whatever was still held. --------------------

local function relax(client)
    if client.CTL then
        client.CTL.HardThrottlingBeginTime = -math.huge
        client.CTL.avail = client.CTL.BURST
    end
end

do
    reset()
    sheet(MERRIT)
    sim.failCallback = nil
    sim.sendResult = nil
    T.eq(broadcast(merrit, opened("zone")), true, "the zone session opens")
    T.eq(broadcast(merrit, held("zone", 2)), true, "log number 2 is in the log")
    local gapZone = merrit.KART.LC.diag.gapRequested
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    T.eq(broadcast(merrit, held("zone", 3)), true, "log number 3 waits")
    local sentZone = merrit.KART.LC.diag.sent
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", false, false)
    end)
    T.eq(merrit.KART.LC.State("zone").logNo, 3, "a zone change leaves the log number")
    T.eq(merrit.KART.LC.diag.sent, sentZone, "a zone change sends nothing")
    T.eq(merrit.KART.LC.diag.gapRequested, gapZone, "a zone change does not ask")
    relax(merrit)
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
    T.eq(merrit.KART.LC.diag.sent, sentZone + 1, "the held event is still waiting after a zone change")
end

do
    reset()
    sheet(MERRIT)
    RaidSim.ClearLog(sim)
    -- The fixture kill is older than four hours. Load keeps a session only
    -- while its stored server stamp is inside that window.
    local reloadOpen = opened("reload")
    reloadOpen.killedAt = GetServerTime()
    local reloadKey = merrit.KART.LCSession.DropKey(ITEM, 1, ENC, reloadOpen.killedAt)
    local function heldNow(logNo)
        local ev = held("reload", logNo)
        ev.dropKey = reloadKey
        return ev
    end
    T.eq(broadcast(merrit, reloadOpen), true, "the reload session opens")
    T.eq(broadcast(merrit, heldNow(2)), true, "log number 2 is saved")
    local gapReload = merrit.KART.LC.diag.gapRequested
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    T.eq(broadcast(merrit, heldNow(3)), true, "log number 3 is held")
    local sentReload = merrit.KART.LC.diag.sent
    local timersReload = #KARTTEST.timers
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    end)
    relax(merrit)
    T.eq(#KARTTEST.timers, timersReload + 1, "login arms only the timer that brings the windows back")
    T.eq(merrit.KART.LC.State().sessionId, "reload", "login adopts the saved session")
    T.eq(merrit.KART.LC.State().logNo, 3, "login adopts the saved log number")
    T.eq(merrit.KART.LC.diag.gapRequested, gapReload, "login does not ask")
    T.eq(merrit.KART.LC.diag.sent, sentReload, "login sends nothing")
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    RaidSim.ClearLog(sim)
    RaidSim.As(merrit, function() merrit.KASC:OnRestrictionChanged(1, 0) end)
    KARTTEST.AdvanceTime(6)
    T.eq(merrit.KART.LC.diag.sent, sentReload, "the held event does not leave after login")
    T.eq(#RaidSim.Sent(sim, "CL_GAP"), 0, "login sends no gap question")
    T.eq(#RaidSim.Sent(sim, "LC_ACTIVE"), 0, "login sends no LC_ACTIVE")
    RaidSim.ClearLog(sim)
    RaidSim.As(merrit, function()
        merrit.KASC:Send("KA_HELLO:KART=4.7.0", nil, nil, { prio = "BULK" })
    end)
    T.eq(#RaidSim.Sent(sim, "CL_GEAR"), 0, "HELLO gets no sheet")
    T.eq(#RaidSim.Sent(sim, "CL_GAP"), 0, "HELLO asks nothing")
    T.eq(#RaidSim.Sent(sim, "LC_ACTIVE"), 0, "HELLO sends no LC_ACTIVE")
    local dupOk, dupWhy = broadcast(merrit, heldNow(3))
    T.eq(dupOk, true, "the loaded log number is already in the log")
    T.eq(dupWhy, "dup", "a repeat of the loaded log is a duplicate")
    T.eq(merrit.KART.LC.diag.gapRequested, gapReload, "the duplicate does not ask")
    T.eq(merrit.KART.LC.State().logNo, 3, "the duplicate leaves the log number")
    T.eq(broadcast(merrit, held("reload", 4)), true, "the next log number applies")
    T.eq(merrit.KART.LC.State().logNo, 4, "the expectation was the loaded log number plus one")
    _G.C_ChatInfo.InChatMessagingLockdown = nil
end

do
    reset()
    sheet(MERRIT)
    merrit.env.KART_LCSession = nil
    local gapEmpty = merrit.KART.LC.diag.gapRequested
    local sentEmpty = merrit.KART.LC.diag.sent
    RaidSim.As(merrit, function()
        merrit.KART.LC.OnLogin()
    end)
    T.is_nil(merrit.KART.LC.State(), "a login without a table stays empty")
    T.eq(merrit.KART.LC.diag.gapRequested, gapEmpty, "an empty login does not ask")
    T.eq(merrit.KART.LC.diag.sent, sentEmpty, "an empty login sends nothing")
    T.is_nil(merrit.env.KART_LCSession, "an empty login creates no table")
end

do
    local row = {
        schemaVersion = 1,
        byGuid = {
            [MERRIT] = { session = { sessionId = "off" } },
            [BRAMOR] = { session = { sessionId = "kept" } },
        },
    }
    merrit.env.KART_Settings.kartCouncilActive = false
    merrit.env.KART_LCSession = row
    local timersOff = #KARTTEST.timers
    RaidSim.As(merrit, function()
        KARTTEST.FireEvent("PLAYER_LOGOUT")
        KARTTEST.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    end)
    relax(merrit)
    T.eq(row.byGuid[MERRIT].session.sessionId, "off", "switch off leaves this character on login")
    T.eq(row.byGuid[BRAMOR].session.sessionId, "kept", "switch off leaves another character")
    T.eq(#KARTTEST.timers, timersOff, "switch off on login arms no timer")
    merrit.env.KART_Settings.kartCouncilActive = true
end

sim.failCallback = nil
_G.C_InstanceEncounter = nil
_G.C_ChatInfo.InChatMessagingLockdown = nil
reset()
