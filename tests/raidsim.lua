-- A simulated raid: several real KART clients in one Lua process, exchanging real addon messages.
--
-- Everything else in tests/ checks one function at a time, usually by lifting it out of the source.
-- That has caught real bugs, but it cannot catch the ones that actually cost raid nights, because
-- those live BETWEEN clients: a session flag that is true on nineteen machines and false on the
-- twentieth, a config nobody broadcast, a vote that arrives before the roll it belongs to. Those
-- only appear when more than one client exists.
--
-- So this loads the addon files the way WoW does -- as chunks called with (addonName, KART) -- once
-- per simulated client, each in its own environment, and routes C_ChatInfo.SendAddonMessage between
-- them -- including back to the sender, exactly as the game does it (see the wire below). What the
-- tests then assert is the thing the maintainer actually cares about: an item drops, EVERY client
-- can see it and vote, and the council sees those votes.
--
-- Deliberately not simulated: rendering, taint, and Blizzard's own loot roll. Those need a client.
-- Every raid-night failure so far has been state and messages, which is what this covers.

local RaidSim = {}

-- Files each client loads, in .toc order. Settings and the main window are left out: they build the
-- options UI and pull in MainFrame, and nothing in the loot flow needs them.
local CLIENT_FILES = {
    "Locales/enUS.lua",
    "Locales/deDE.lua",
    "Utils.lua",
    -- Split out of Utils.lua. RaidSim never loads Core.lua, which only calls into these.
    "Chrome.lua",
    "Diagnostics.lua",
    "PeerVersions.lua",
    "GroupLogic.lua",
    "BuffChecker.lua",
    -- Receivers register at file load. The window only paints.
    "BuffCheckerComms.lua",
    "BuffCheckerWindow.lua",
    "Invite.lua",
    "InviteActions.lua",
    "Notes.lua",
    -- Sync and events register at file load. The panel only paints.
    "NotesSync.lua",
    "NotesUI.lua",
    "AutoLog.lua",
    "RCCompanion.lua",
    "RCOwed.lua",
    "TradeProbe.lua",
}

local LIB_FILES = {
    "Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
    "Libs/AceComm-3.0/ChatThrottleLib.lua",
    "Libs/AceComm-3.0/AceComm-3.0.lua",
    "Libs/KAUtil-1.0/KAUtil-1.0.lua",
    "Libs/KAGS-1.0/KAGS-1.0.lua",
    "Libs/KASC-1.0/KASC-1.0.lua",
    "Libs/KAUI-1.0/KAUI-1.0.lua",
}

local function slurp(path)
    local f = assert(io.open(path, "r"), "raidsim: cannot open " .. path)
    local text = f:read("*a")
    f:close()
    return text
end

-- Compiled once per path, then re-run for every client that boots.
--
-- Reading and re-parsing the same ~800 KB of source on every one of the suite's ~3400 boots was
-- three quarters of its wall clock -- 30 s of 41 s, measured -- and it bought nothing a client can
-- observe. A Lua chunk keeps no state between calls: its locals are fresh each time, and every
-- closure it creates takes the environment in force at the moment of creation, which is the setfenv
-- in loadInto below and therefore still per client. The "@path" chunk name is baked in at compile
-- time, so line numbers, error messages and luacov's per-source counts are exactly as before.
--
-- Safe to hand the same chunk out repeatedly because loading is strictly sequential: loadInto is
-- called only from Boot's two loops, and no addon file boots another client while it is executing.
local compiled = {}
local function chunkFor(path)
    local chunk = compiled[path]
    if not chunk then
        chunk = assert(loadstring(slurp(path), "@" .. path))
        compiled[path] = chunk
    end
    return chunk
end

-- Loads one file as WoW would: a chunk called with the addon name and the addon's shared table,
-- running in this client's environment so its globals (KART_Settings and friends) stay its own.
local function loadInto(client, path)
    local chunk = chunkFor(path)
    setfenv(chunk, client.env)
    local ok, err = pcall(chunk, "KeineAhnungRaidTools", client.KART)
    if not ok then
        error("raidsim: " .. client.name .. " failed loading " .. path .. ": " .. tostring(err), 0)
    end
end

-- The whole roster, shared by every client, plus which client is currently executing. The WoW stubs
-- resolve "player" through this, so UnitName("player") answers differently depending on whose code
-- is running -- which is the entire point.
RaidSim.active = nil

-- The member table is copied, not referenced: it is what the roster stubs answer from, so a test
-- that promotes someone to raid leader would otherwise be editing the shared fixture and every later
-- test would inherit it.
local function NewClient(sim, def)
    local m = {}
    for k, v in pairs(def) do m[k] = v end
    return { name = m.name, realm = m.realm, guid = m.guid, sim = sim, member = m }
end

-- Rebuilds the roster the stubs answer from, in sim.clients order: raid1..raidN, matching
-- KAUtil.EachGroupUnit's scheme. Unit tokens are positional in WoW too, so someone leaving really
-- does renumber everyone behind them.
local function Reindex(sim)
    local members = {}
    for i, c in ipairs(sim.clients) do
        c.unit = "raid" .. i
        members[i] = c.member
    end
    KARTTEST.SetRaid(members)
end

-- Brings one client up from nothing: its own environment, its own library instances, the addon
-- files, and the defaults Core.lua would have applied.
local function Boot(client)
    local m = client.member

    -- Own environment: reads fall through to the shared stubs, writes stay here. That is what
    -- keeps KART_Settings, and every SavedVariable, per client.
    client.env = setmetatable({}, { __index = _G })
    -- Every SavedVariable the loaded files touch, per client. Core.lua creates these on
    -- ADDON_LOADED in the game; the harness does not load Core.lua, so they are created here.
    client.env.KART_Settings       = {}
    client.env.KART_Profiles       = {}
    -- History is a SavedVariable. Without a per-client table the lookup falls
    -- through to _G, and a raid client would read whatever the last test left.
    client.env.KART_LootHistory = {}
    client.env.KART_LootHistoryEpoch = 1
    client.env.KART_LootHistoryDeleted = {}
    client.env.KART_LCCandidates = {}
    -- Account session, per client. A nil here would fall through to _G.
    client.env.KART_LCSession = { schemaVersion = 1, byGuid = {} }
    -- Blizzard's dialog registry is a global table, and every client registers its own handlers
    -- into it under the same names. Shared, the last client to load would own every confirm
    -- dialog in the raid -- accepting a reassign would run somebody else's assignment.
    client.env.StaticPopupDialogs  = {}
    client.env.SlashCmdList        = {}
    -- Nickname support is per client, not per raid. `nsrt = false` on a member models the real
    -- and common case of one person missing Northern Sky, or having its global nickname sharing
    -- switched off: a false here shadows the shared NSAPI through this client's environment, so
    -- only they go blind. That asymmetry is the whole point -- it is what silently cost a raid
    -- its rolls before 3.1.0.
    if m.nsrt == false then client.env.NSAPI = false end

    client.KART = {}
    client.env.KART = client.KART

    -- Everything this client is about to create belongs to it, LIBRARIES INCLUDED, so
    -- KARTTEST.FireEvent can reach one client's handlers and nobody else's -- and, just as
    -- important, so the next boot under this name can drop them again. A reload creates a whole new
    -- set; leaving the old ones registered would have a reloaded client hear every event twice.
    --
    -- Set before the libraries, not after: KASC registers a CHAT_MSG_ADDON frame of its own, and
    -- with the owner still nil at that point nothing could ever match it for removal. Every boot
    -- then left one behind, and each of those pins the whole client environment -- ten loaded addon
    -- chunks and every table in them -- so a long soak grew by about 3 MB per raid and ran the
    -- process out of memory around seed 8000. Measured, not guessed: the START_LOOT_ROLL
    -- registrations stayed correctly at five while the CHAT_MSG_ADDON ones climbed one per boot.
    KARTTEST.frameOwner = client.name
    for i = #KARTTEST.eventFrames, 1, -1 do
        if KARTTEST.eventFrames[i].owner == client.name then table.remove(KARTTEST.eventFrames, i) end
    end

    -- Fresh library instances per client. LibStub hands out singletons, so without clearing its
    -- registry every client would share one KASC -- one handler table, one identity cache, and
    -- no way to tell two clients apart.
    wipe(LibStub.libs)
    wipe(LibStub.minors)

    -- ChatThrottleLib is NOT a LibStub library: it lives in _G behind a version guard, so loading
    -- the file a second time is a no-op. Left alone, all twenty clients would share one queue --
    -- and a message despooled later would be attributed to whoever happens to be executing at that
    -- moment, not to whoever sent it.
    --
    -- Pre-seeded rather than merely cleared, for two reasons: the guard compares `version` against a
    -- number, so it has to BE a number; and the securelyHooked flags stop CTL from hooking
    -- C_ChatInfo.SendAddonMessage once per client. Those hooks exist only to measure traffic that
    -- bypasses the library, twenty of them would nest, and each one would report its bypass against
    -- whichever instance loaded last -- so one client's ordinary sends would starve another's queue.
    _G.ChatThrottleLib = { version = 0, securelyHooked = true,
                           securelyHookedLogged = true, securelyHookedBNGameData = true }

    for _, path in ipairs(LIB_FILES) do loadInto(client, path) end

    client.CTL     = client.env.ChatThrottleLib
    client.AceComm = client.env.LibStub("AceComm-3.0")

    -- CTL clamps its own output to 10% for the first five seconds after loading -- a real thing a
    -- freshly logged-in client does, and a thing no test here is about: it would mean five seconds
    -- of clock before the first message moves, and spinning the clock that far fires heartbeats,
    -- vote windows and trade timeouts along with it. A booted test client is treated as one that has
    -- been sitting quietly instead. Everything else about the throttle -- bandwidth, queue, blocked
    -- ring, despooling -- stays exactly as it is in the game.
    client.CTL.HardThrottlingBeginTime = -math.huge
    client.CTL.avail = client.CTL.BURST

    client.KASC  = client.env.LibStub("KASC-1.0")
    client.KAUtil = client.env.LibStub("KAUtil-1.0")
    client.KART.UI = client.env.LibStub("KAUI-1.0")

    -- The two things Core.lua does to KASC on ADDON_LOADED, and both matter.
    --
    -- Init sets the message prefix; without it every KASC:Send goes out with a nil prefix, which in
    -- the game means nothing is received at all.
    --
    -- AttachCache is the one that quietly changed what the tests could see: with no cache attached,
    -- KASC.Identity's persistent-name lookup is a no-op, so the branch that resolves somebody who is
    -- NOT currently in the roster never ran -- and neither did the hazard it carries, a stale cache
    -- entry resolving a departed player's name onto their old GUID. A whole raid's worth of identity
    -- behaviour was being tested in a world where the cache did not exist.
    client.KASC:Init("KART")
    client.env.KART_PlayerCache = {}
    client.env.KART_RCOwed = {}
    client.KASC:AttachCache(client.env.KART_PlayerCache)

    RaidSim.active = client
    for _, path in ipairs(CLIENT_FILES) do loadInto(client, path) end
    -- Loaded in this boot, while LibStub still points at this client. A file loaded after
    -- every client has booted would register on the last client's libraries.
    local extra = client.sim and client.sim.extraFiles
    if extra then
        for _, path in ipairs(extra) do loadInto(client, path) end
    end

    -- KART.L is assembled by Core.lua, which the harness does not load: English first, then the
    -- German file laid over it, exactly as Core does. A client's language is part of its
    -- identity here because it changes what its DEFAULT vote buttons are called -- "Other"
    -- against "Sonstiges" -- so two clients that never received a raid config disagree about
    -- what the same vote index means. Mixed languages are normal in this guild.
    client.locale = m.locale or "enUS"
    client.KART.L = {}
    for k, v in pairs(client.KART.L_enUS) do client.KART.L[k] = v end
    if client.locale == "deDE" then
        for k, v in pairs(client.KART.L_deDE or {}) do client.KART.L[k] = v end
    end

    -- Defaults, the way Core.lua's ADDON_LOADED applies them -- including localising the vote
    -- buttons BEFORE the merge, which is what makes a German and an English client start from
    -- different words when no raid config has reached them.
    client.KAUtil.MergeDefaults(client.env.KART_Settings, client.KART.Defaults)

    RaidSim.active = nil
    KARTTEST.frameOwner = nil
    return client
end

function RaidSim.New(members, extraFiles)
    local sim = { clients = {}, byName = {}, log = {}, extraFiles = extraFiles }
    for i, m in ipairs(members) do
        sim.clients[i] = NewClient(sim, m)
        sim.byName[m.name] = sim.clients[i]
    end
    Reindex(sim)
    for _, client in ipairs(sim.clients) do Boot(client) end
    return sim
end

-- Someone ports out to the other raid. They stop receiving the group's messages immediately, which
-- is what removing them from sim.clients does. The returned client is kept only so a test can read
-- the state they left with -- their unit token is gone, so their own code must not be driven again.
function RaidSim.Leave(sim, name)
    local client = sim.byName[name]
    for i, c in ipairs(sim.clients) do
        if c == client then table.remove(sim.clients, i) break end
    end
    sim.byName[name] = nil

    -- A raid is never left without a leader. When the leader drops out the server hands the role to
    -- somebody else immediately, and there is no moment in the game where a group has nobody in
    -- charge -- so the harness must not produce one either.
    --
    -- It used to, and it cost real time: with no lootmaster configured the raid leader stands in
    -- (see LC.IsLootOwner), so a leaderless raid has no loot owner at all, nobody broadcasts
    -- LC_START, and every client sits there with an item Blizzard rolled and no vote window. That
    -- looked exactly like a protocol bug and was written up as one -- it was this line missing.
    -- Ten of the thirteen breaks in a 3000-run soak were this.
    if client and client.member and client.member.leader and sim.clients[1] then
        RaidSim.Promote(sim, sim.clients[1].name)
    end

    Reindex(sim)
    return client
end

-- The opposite of Leave. The client is one Leave already returned: its addon state is still there,
-- and it starts receiving the group's messages again on the next send.
function RaidSim.Join(sim, client)
    sim.clients[#sim.clients + 1] = client
    sim.byName[client.name] = client
    Reindex(sim)
    return client
end

-- Raid lead passes to someone else -- which is what happens the moment the leader ports out to the
-- other split raid, and the moment ownership has to fall back to somebody.
function RaidSim.Promote(sim, name)
    for _, c in ipairs(sim.clients) do c.member.leader = (c.name == name) end
    Reindex(sim)
    return sim.byName[name]
end

-- The stubs reach back through this for anything that lives in a client's own environment rather
-- than in the shared globals -- currently the dialog registry.
function KARTTEST.PopupRegistry()
    return RaidSim.active and RaidSim.active.env.StaticPopupDialogs or _G.StaticPopupDialogs
end

-- Delayed work runs as whoever scheduled it (see the C_Timer stub). Without this a raid-exit
-- confirmation, three seconds after the client that started it stopped executing, re-read the group
-- as nobody in particular -- and cancelled itself every time.
function KARTTEST.CaptureContext()
    return { client = RaidSim.active, unit = KARTTEST.activeUnit }
end

function KARTTEST.RestoreContext(ctx)
    local prev = { client = RaidSim.active, unit = KARTTEST.activeUnit }
    RaidSim.active     = ctx and ctx.client or nil
    -- The client's unit token as it is NOW, not the one it carried when this was captured. Raid
    -- units are positional ("raid3", see Reindex), so one person leaving re-numbers
    -- everybody below them -- and delayed work scheduled before that then ran as whoever INHERITED
    -- the token: the stubs resolved "player" to a different raider than the one whose timer it was,
    -- so that client's own vote heartbeat serialized its neighbour's key and the raid ended up
    -- holding a vote nobody cast. In the game a client's own "player" is its own whatever the
    -- roster does, and that is what this restores.
    KARTTEST.activeUnit = (ctx and ctx.client and ctx.client.unit) or (ctx and ctx.unit) or nil
    return prev
end

-- Runs fn with `client` as the executing client, so the stubs resolve "player" to them.
--
-- Depth is tracked because the echo (see the wire below) must land AFTER the sending client has
-- finished what it was doing, never in the middle of it -- so the queue is drained only when
-- control comes back out to the test.
local asDepth = 0
function RaidSim.As(client, fn, ...)
    local prevClient, prevUnit = RaidSim.active, KARTTEST.activeUnit
    local prevOwner = KARTTEST.frameOwner
    RaidSim.active, KARTTEST.activeUnit = client, client and client.unit or nil
    -- So KARTTEST.FireEvent reaches THIS client's frames. Same reason activeUnit exists: an
    -- event is delivered to one client's handlers, not to the whole raid's at once.
    KARTTEST.frameOwner = client and client.name or nil
    asDepth = asDepth + 1
    local results = { pcall(fn, ...) }
    asDepth = asDepth - 1
    RaidSim.active, KARTTEST.activeUnit = prevClient, prevUnit
    KARTTEST.frameOwner = prevOwner
    if asDepth == 0 and KARTTEST.FlushEcho then KARTTEST.FlushEcho() end
    if not results[1] then error(results[2], 0) end
    return unpack(results, 2)
end

-- The wire.
--
-- It used to encode the opposite of the truth: "a sender never receives its own addon message".
-- Measured in a live client on 2026-07-30, on GUILD and on PARTY, the sender DOES receive it --
-- CHAT_MSG_ADDON fires on the sender too, with their own realm-qualified name as the sender, and
-- KASC's dispatcher has no self-filter, so the message runs through the sender's own handler like
-- anybody else's. Every "the sender must also do this itself" compensation in the addon therefore
-- runs a second time on the echo, and whatever is not repeatable breaks there.
--
-- The echo is queued rather than delivered inline: a real one comes back over the server, so it
-- can never land in the middle of the sending function. Delivering it inline would let a handler
-- observe its own sender's half-finished state, which is a failure mode the game cannot produce.
-- The message text a chunk should be MATCHED against, for DeafTo.
--
-- Not the raw bytes, and that is the whole point. Anything over 255 bytes leaves as SEVERAL chunks,
-- each carrying AceComm's own control byte in front of the payload, and only the first of them
-- contains the token at all -- so a bare prefix match on the raw chunk misses a split message
-- entirely. A prefix match that misses a split message is the worst thing this primitive can do:
-- the test still passes, and it passes for a reason that has nothing to do with what it claims.
--
-- The continuation chunks carry no token of their own, so they are matched by REMEMBERING what their
-- message's first chunk was. Keyed by sender + prefix + channel, which is the key AceComm's own
-- reassembler spools on: what it cannot tell apart, this must not pretend to either. Dropping only
-- the first chunk of a message would be worse than dropping none -- the receiver would spool
-- continuations onto nothing.
local MULTI_FIRST, MULTI_NEXT, MULTI_LAST = "\001", "\002", "\003"
local function chunkText(sim, from, prefix, channel, msg)
    local key = from.name .. "\031" .. tostring(prefix) .. "\031" .. tostring(channel)
    sim.chunkHead = sim.chunkHead or {}
    local lead = msg:sub(1, 1)
    if lead == MULTI_NEXT or lead == MULTI_LAST then
        local head = sim.chunkHead[key]
        if lead == MULTI_LAST then sim.chunkHead[key] = nil end
        -- No first chunk on record means this harness never saw one -- a continuation matches nothing
        -- rather than everything.
        return head or msg
    end
    local text = (lead == MULTI_FIRST) and msg:sub(2) or msg
    if lead == MULTI_FIRST then sim.chunkHead[key] = text end
    return text
end

function RaidSim.Install(sim)
    sim.echoQueue = {}

    -- Through AceComm's own event handler rather than straight into KASC.Dispatch: multipart
    -- messages are reassembled there, and a harness that skipped it would never see a payload longer
    -- than 255 bytes arrive in one piece.
    local function DeliverTo(to, prefix, msg, channel, sender)
        RaidSim.As(to, function()
            local frame = to.AceComm and to.AceComm.frame
            local handler = frame and frame:GetScript("OnEvent")
            if handler then handler(frame, "CHAT_MSG_ADDON", prefix, msg, channel, sender) end
        end)
    end

    -- Drains the echo queue. Delivering an echo can send more messages, which queue more echoes,
    -- so this loops -- with a cap, because a handler that answers its own echo would otherwise
    -- spin here forever, and that is a bug worth failing loudly on rather than hanging on.
    local flushing = false
    function KARTTEST.FlushEcho()
        if flushing then return end
        flushing = true
        local rounds = 0
        while #sim.echoQueue > 0 do
            rounds = rounds + 1
            if rounds > 200 then
                flushing = false
                error("raidsim: echo storm -- a handler keeps answering its own message", 0)
            end
            local pending = sim.echoQueue
            sim.echoQueue = {}
            for _, e in ipairs(pending) do
                DeliverTo(e.to, e.prefix, e.msg, e.channel, e.sender)
            end
        end
        flushing = false
    end

    _G.C_ChatInfo.SendAddonMessage = function(prefix, msg, channel, target)
        local from = RaidSim.active
        if not from then error("raidsim: a message was sent with no active client", 0) end
        sim.log[#sim.log + 1] = { from = from.name, msg = msg, channel = channel, target = target, prefix = prefix }
        -- The transport caps a payload at 255 bytes and drops anything longer without telling the
        -- sender. The addon carries three separate guards against that cap; none of them was
        -- reachable from a harness that delivered a message of any length.
        if #msg > 255 then
            sim.oversized = sim.oversized or {}
            sim.oversized[#sim.oversized + 1] = { from = from.name, bytes = #msg, msg = msg }
            return
        end
        -- The client REFUSING to send, which is a different failure from every one below: the message
        -- never leaves at all, and the live API says so in its return value
        -- (Enum.SendAddonMessageResult; 0 success, 3 AddonMessageThrottle, 8 ChannelThrottle). That
        -- return value is the one thing a sender can actually observe about the rate limiter, and
        -- KASC reads it now (B120) -- so the harness has to be able to answer with it.
        --
        -- Set sim.sendResult to a number, or to a function taking the message. Refused messages are
        -- still logged above: the attempt happened, and a test asserting "this was refused" needs to
        -- see it.
        local refusal = sim.sendResult
        if type(refusal) == "function" then refusal = refusal(msg) end
        if refusal and refusal ~= 0 then return refusal end

        -- Matched against the message this chunk BELONGS to, not against its raw bytes -- see
        -- chunkText. Resolved once, because it advances the multipart bookkeeping. DeafTo matches
        -- this text for as long as the flag stays, so the token has to name that one message.
        local text = chunkText(sim, from, prefix, channel, msg)
        local sender = from.name .. "-" .. from.realm
        -- The sender's own copy. A whisper only comes back when it was addressed to the sender
        -- themselves; anything sent to the group always does.
        if channel ~= "WHISPER" or target == from.name
                                or target == from.name .. "-" .. from.realm then
            sim.echoQueue[#sim.echoQueue + 1] =
                { to = from, prefix = prefix, msg = msg, channel = channel, sender = sender }
        end
        for _, to in ipairs(sim.clients) do
            -- A whisper reaches its target and nobody else. `target == sender` used to be accepted
            -- here as well, which delivered a whisper addressed to the SENDER'S OWN name to every
            -- peer -- so a reply sent to the wrong target still reached the right one, and a bug
            -- where nobody in the game receives the answer looked like a pass.
            if to ~= from and (channel ~= "WHISPER" or target == to.name
                               or target == to.name .. "-" .. to.realm) then
                -- ONE client not receiving. B118: "four raiders pressed a button and their votes never
                -- arrived", "one raider never learned an item existed", "End Round did not end it for
                -- one council member" -- every one of those is an asymmetry, and asymmetry is what
                -- makes a divergence invisible: the other twenty-four clients agree with each other,
                -- so nothing on any screen looks wrong.
                --
                -- A raid-wide drop would leave every client in the same state, which the addon's
                -- repairs are much better at noticing -- a whole raid missing an award asks for it;
                -- one client missing one does not know it is alone. The flag stays until that one
                -- table entry is cleared, and the match is a prefix for as long as it stays.
                local deaf = sim.deaf and sim.deaf[to.name]
                local heard = true
                if deaf then
                    for token in pairs(deaf) do
                        if RaidSim.Hears(text, token) == false then heard = false break end
                    end
                end
                if heard then DeliverTo(to, prefix, msg, channel, sender) end
            end
        end
        -- The council failure is the fourth AceComm callback argument, not this return.
        -- Returning false after the message has already been delivered makes ChatThrottleLib
        -- report didSend false while sent == total. sim.sendResult stays the refusal enum
        -- and is a different failure: the message never leaves.
        -- A function runs after delivery and before the false return, so a test
        -- can reset between the send and the AceComm callback.
        if sim.failCallback then
            if type(sim.failCallback) == "function" then sim.failCallback() end
            return false
        end
        return 0 -- Enum.SendAddonMessageResult.Success, the same answer the live client gives
    end

    -- What an OnUpdate frame does in the game. Runs each client's despool AS that client, because a
    -- queued message is sent by whoever queued it -- not by whoever the clock happened to stop on.
    -- Returns true when every client's despool frame is hidden -- i.e. nobody has anything queued
    -- and no further slice of this same span could do anything at all. See PumpTo in wow_stubs.lua,
    -- which stops slicing on that answer.
    KARTTEST.PumpComms = function(delta)
        local idle = true
        for _, c in ipairs(sim.clients) do
            -- CTL drives its despool from a frame's OnUpdate, and it SHOWS that frame when it
            -- queues (Enqueue) and HIDES it again the moment both rings run dry (OnUpdate). So a
            -- hidden frame is the library's own statement that it has nothing to do -- and in the
            -- game a hidden frame gets no OnUpdate at all. Pumping one anyway is what this harness
            -- used to do, and it is both slower and less faithful than the client it stands in for:
            -- the only things such a call touches are UpdateAvail (time-based, and an idle client
            -- sits pinned at BURST either way) and the two delay accumulators, which the next real
            -- update recomputes from GetTime regardless.
            if c.CTL and c.CTL.Frame and c.CTL.Frame:IsShown() then
                idle = false
                -- Handed to As as function-plus-arguments rather than wrapped in a closure: As
                -- pcalls it either way, so this is the same call under the same active client, minus
                -- one closure allocated per client per 0.1 s slice. The suite pumps ~660k slices, so
                -- the wrapper was millions of short-lived closures for nothing.
                RaidSim.As(c, c.CTL.OnUpdate, c.CTL.Frame, delta)
            end
        end
        KARTTEST.FlushEcho()
        return idle
    end
end

-- One logical addon message. AceComm's continuation chunks are folded back onto the
-- first so a decoded council envelope is the whole payload, not one piece of Base64.
function RaidSim.Messages(sim)
    local out = {}
    local log = sim.log
    local i = 1
    while i <= #log do
        local e = log[i]
        local lead = type(e.msg) == "string" and e.msg:sub(1, 1) or ""
        if lead == "\001" then
            local parts = { e.msg:sub(2) }
            local j = i + 1
            while j <= #log do
                local n = log[j]
                if n.from ~= e.from or n.prefix ~= e.prefix or n.channel ~= e.channel
                    or n.target ~= e.target then
                    break
                end
                local nextLead = type(n.msg) == "string" and n.msg:sub(1, 1) or ""
                if nextLead ~= "\002" and nextLead ~= "\003" then break end
                parts[#parts + 1] = n.msg:sub(2)
                j = j + 1
                if nextLead == "\003" then break end
            end
            out[#out + 1] = {
                from = e.from, channel = e.channel, target = e.target, prefix = e.prefix,
                msg = table.concat(parts),
            }
            i = j
        elseif lead == "\002" or lead == "\003" then
            i = i + 1
        else
            out[#out + 1] = e
            i = i + 1
        end
    end
    return out
end

-- The council kind lives in the decoded envelope. A split message is not readable from
-- its first chunk, so the encoder's note covers that chunk. Anything else stays a raw prefix.
local function councilKind(text)
    if type(text) ~= "string" or text == "" then return nil end
    if C_EncodingUtil and Enum and Enum.Base64Variant and Enum.CompressionMethod then
        local ok, kind, logNo = pcall(function()
            local raw = C_EncodingUtil.DecodeBase64(text, Enum.Base64Variant.StandardUrlSafe)
            if type(raw) ~= "string" then return nil end
            local plain = C_EncodingUtil.DecompressString(raw, Enum.CompressionMethod.Deflate)
            if type(plain) ~= "string" then return nil end
            local value = C_EncodingUtil.DeserializeCBOR(plain)
            if type(value) ~= "table" or type(value.kind) ~= "string" then return nil end
            local n = type(value.body) == "table" and value.body.logNo or nil
            return value.kind, n
        end)
        if ok and type(kind) == "string" then return kind, logNo end
    end
    local notes = KARTTEST.codecByText
    local note = notes and notes[text]
    if type(note) == "table" and type(note.kind) == "string" then
        return note.kind, note.logNo
    end
    return nil
end

function RaidSim.Hears(text, token)
    local kind, logNo = councilKind(text)
    if kind then
        if kind == token then return false end
        local label = kind .. ":" .. tostring(logNo) .. ":"
        if label:sub(1, #token) == token then return false end
        return true
    end
    if type(text) == "string" and text:sub(1, #token) == token then return false end
    return true
end

-- Messages whose decoded council kind is `token`, or whose raw text starts with it
-- when the text is not a council envelope. A kind inside Base64 is not a match.
function RaidSim.Sent(sim, token)
    local out = {}
    for _, e in ipairs(RaidSim.Messages(sim)) do
        local kind, logNo = councilKind(e.msg)
        if kind then
            local label = kind .. ":" .. tostring(logNo) .. ":"
            if kind == token or label:sub(1, #token) == token then
                out[#out + 1] = e
            end
        elseif type(e.msg) == "string" and e.msg:sub(1, #token) == token then
            out[#out + 1] = e
        end
    end
    return out
end

function RaidSim.ClearLog(sim) sim.log = {} end

-- ONE client stops receiving `token`, while the rest of the raid goes on getting it. The asymmetric
-- half of message loss. B118: the raider's own screen said "Voted", because the vote left -- a deaf
-- client still sends normally.
--
-- The flag does not clear itself. Pass hear == false to nil that one token. A later test may write
-- the same table entry; there is no second method for it. A council envelope matches the decoded
-- kind, not the Base64 text. Anything else matches a raw prefix. The token has to identify that
-- one message, and the match stays in force for as long as the flag stays.
function RaidSim.DeafTo(sim, name, token, hear)
    sim.deaf = sim.deaf or {}
    sim.deaf[name] = sim.deaf[name] or {}
    if hear == false then
        sim.deaf[name][token] = nil
        return
    end
    sim.deaf[name][token] = true
end

return RaidSim
