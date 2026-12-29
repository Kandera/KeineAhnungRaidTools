dofile("tests/rc_stub.lua")

local savedKart = _G.KART
local savedSettings = _G.KART_Settings
local savedMenu = _G.RCLootCouncil_VotingFrame_RightclickMenu
local savedMsa = _G.MSA_DropDownMenu_Initialize
local savedCouncil = _G.RCLootCouncil
local savedMl = _G.RCLootCouncilML
_G.KART_Settings = {}

do
    local toc = assert(io.open("KeineAhnungRaidTools.toc", "r")):read("*a")
    T.truthy(not toc:find("LootCouncil%.lua", 1, true),
        "4.0 toc does not load built-in Loot Council files")
end

local env = setmetatable({}, { __index = _G })
local KART = {}
env.KART = KART
_G.KART = KART
do
    local chunk = assert(loadstring(assert(io.open("RCCompanion.lua", "r")):read("*a"), "@RCCompanion.lua"))
    setfenv(chunk, env)
    chunk("KeineAhnungRaidTools", KART)
end
local RC = KART.RC

T.is_nil(KART.LC, "RCCompanion.lua does not create the council namespace")

KARTTEST.RemoveRC()
T.eq(KART.RC.IsRCLoaded(), false, "no RC addon means the companion is inert")

KARTTEST.InstallRC()
T.eq(KART.RC.IsRCLoaded(), true, "RC double counts as loaded")

-- Nick list -> RC council GUIDs ---------------------------------------------------------
local prevActive = KARTTEST.activeUnit
KARTTEST.SetNSAPI(true)
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", nickname = "Lead", leader = true },
    { name = "Bob",  guid = "Player-1-BBBB", nickname = "Bobby" },
})
KARTTEST.activeUnit = "raid1"
_G.KART_Settings = _G.KART_Settings or {}
KART_Settings.rcCouncilMembers = "Bobby, Ghost"

RC.PushCouncilToRC()
T.deep_eq(RCLootCouncil.db.profile.council, { "Player-1-BBBB" },
    "only nicks whose current alt is in the raid are pushed")
T.eq(KARTTEST.rcCouncilSent, 1, "lead sends RC council after a push")

-- A leader who reloads in a raid binds at file load, before ADDON_LOADED creates
-- KART_Settings (BugSack 2026-12-14: RCCompanion ResolvedCouncilGUIDs indexed nil).
do
    local settings = _G.KART_Settings
    RCLootCouncil.db.profile.council = { "keep-me" }
    KARTTEST.rcCouncilSent = 0
    local wrap, wraps = RC.SyncAwardWrap, 0
    RC.SyncAwardWrap = function(...) wraps = wraps + 1 return wrap(...) end
    _G.KART_Settings = nil
    local ok, err = pcall(function()
        RC.PushCouncilToRC()
        RC.OnRosterUpdate()
    end)
    _G.KART_Settings = settings
    RC.SyncAwardWrap = wrap
    T.eq(wraps, 0, "a roster pass before ADDON_LOADED hooks nothing in RC")
    T.truthy(ok, "a leader's council push before ADDON_LOADED does not error: " .. tostring(err))
    T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" }, "and leaves RC's council alone")
    T.eq(KARTTEST.rcCouncilSent, 0, "and sends no council")
end

-- Names in the field but none in the group yet (the roster right after a reload).
-- RC keeps its council until a pass resolves someone. An empty field still clears it.
do
    local field = KART_Settings.rcCouncilMembers
    KART_Settings.rcCouncilMembers = "Bobby"
    KARTTEST.SetRaid({
        { name = "Lead", guid = "Player-1-AAAA", nickname = "Lead", leader = true },
    })
    KARTTEST.activeUnit = "raid1"
    RCLootCouncil.db.profile.council = { "keep-me" }
    KARTTEST.rcCouncilSent = 0
    RC.PushCouncilToRC()
    T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" },
        "a push that resolves none of the field's names leaves RC's council alone")
    T.eq(KARTTEST.rcCouncilSent, 0, "and sends no council")
    local printed = {}
    local realPrint = _G.print
    _G.print = function(msg) printed[#printed + 1] = msg end
    local forced = RC.ForcePushCouncil()
    _G.print = realPrint
    T.eq(forced, false, "the sync button reports that no name is in the group")
    T.truthy(printed[1] and printed[1]:find("No council name is in the group", 1, true),
        "and says so: " .. tostring(printed[1]))
    T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" }, "and leaves RC's council alone")
    T.eq(KARTTEST.rcCouncilSent, 0, "and sends no council")

    KARTTEST.SetRaid({
        { name = "Lead", guid = "Player-1-AAAA", nickname = "Lead", leader = true },
        { name = "Bob",  guid = "Player-1-BBBB", nickname = "Bobby" },
    })
    KARTTEST.activeUnit = "raid1"
    RC.PushCouncilToRC()
    T.deep_eq(RCLootCouncil.db.profile.council, { "Player-1-BBBB" },
        "the next pass that resolves a name writes RC's council")
    T.eq(KARTTEST.rcCouncilSent, 1, "and sends it")

    KART_Settings.rcCouncilMembers = ""
    RCLootCouncil.db.profile.council = { "keep-me" }
    KARTTEST.rcCouncilSent = 0
    RC.PushCouncilToRC()
    T.deep_eq(RCLootCouncil.db.profile.council, {}, "an empty field clears RC's council")
    T.eq(KARTTEST.rcCouncilSent, 1, "and sends the empty council")
    RCLootCouncil.db.profile.council = { "keep-me" }
    KARTTEST.rcCouncilSent = 0
    _G.print = function() end
    forced = RC.ForcePushCouncil()
    _G.print = realPrint
    T.eq(forced, true, "the sync button clears RC's council from an empty field")
    T.deep_eq(RCLootCouncil.db.profile.council, {}, "and RC's council is empty")
    T.eq(KARTTEST.rcCouncilSent, 1, "and it is sent")
    KART_Settings.rcCouncilMembers = field
end

-- Non-lead must not write.
RCLootCouncil.db.profile.council = { "keep-me" }
KARTTEST.rcCouncilSent = 0
KARTTEST.activeUnit = "raid2"
RC.PushCouncilToRC()
T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" }, "non-lead does not write RC council")
T.eq(KARTTEST.rcCouncilSent, 0, "non-lead does not SendCouncil")

KARTTEST.activeUnit = prevActive

-- Semicolon-separated council field (LC shape) ------------------------------------------
T.deep_eq(RC.SplitCouncilField("Bramor;Merrit;Corvin"),
    { "Bramor", "Merrit", "Corvin" }, "SplitCouncilField splits semicolon-separated names")
KARTTEST.SetNSAPI(false)
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Bramor", guid = "Player-1-BBBB" },
    { name = "Merrit", guid = "Player-1-CCCC" },
    { name = "Corvin", guid = "Player-1-DDDD" },
})
KARTTEST.activeUnit = "raid1"
KART_Settings.rcCouncilMembers = "Bramor;Merrit;Corvin"
RCLootCouncil.db.profile.council = {}
KARTTEST.rcCouncilSent = 0
RC.PushCouncilToRC()
T.deep_eq(RCLootCouncil.db.profile.council,
    { "Player-1-BBBB", "Player-1-CCCC", "Player-1-DDDD" },
    "semicolon council list resolves live raid names into GUIDs")
T.deep_eq(KARTTEST.rcCouncilSentList,
    { "Player-1-BBBB", "Player-1-CCCC", "Player-1-DDDD" },
    "SendCouncil broadcasts council filled by UpdateGroupCouncil")

-- lcCouncilMembers -> rcCouncilMembers one-shot migration --------------------------------
local KAUtil = LibStub("KAUtil-1.0")
KARTTEST.RemoveRC()
_G.KART_Settings = { lcCouncilMembers = "Bramor;Merrit;Corvin" }
KAUtil.MergeDefaults(KART_Settings, { rcCouncilMembers = "", rcCouncilMigrated = false })
RC.Enable()
T.eq(KART_Settings.rcCouncilMembers, "Bramor;Merrit;Corvin",
    "MergeDefaults empty rc is backfilled from lc once")
T.eq(KART_Settings.rcCouncilMigrated, true, "migration sets rcCouncilMigrated")
KART_Settings.rcCouncilMembers = ""
RC.Enable()
T.eq(KART_Settings.rcCouncilMembers, "", "second Enable does not restore lc into cleared rc")
KARTTEST.InstallRC()

-- Council award relay -------------------------------------------------------------------
RCLootCouncil.isMasterLooter = true
RCLootCouncil.db.profile.council = { "Player-1-BBBB" }
local awardSnap = KARTTEST.SnapshotRoster()
local awardPrevActive = KARTTEST.activeUnit
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", leader = true },
    { name = "Bob",  guid = "Player-1-BBBB", realm = "TarrenMill" },
})

local ctx = { sender = "Bob-TarrenMill", channel = "WHISPER" }
RC.HandleAwardRequest("1:Ann-TarrenMill:0:1", ctx)
T.eq(#KARTTEST.rcAwards, 1, "ML client calls RC Award once")
T.eq(KARTTEST.rcAwards[1].session, 1, "session is forwarded")
T.eq(KARTTEST.rcAwards[1].winner, "Ann-TarrenMill", "winner name is forwarded")

KARTTEST.rcAwards = {}
RC.HandleAwardRequest("1:Ann-TarrenMill:0:Mainspec", ctx)
T.eq(#KARTTEST.rcAwards, 1, "ML client accepts response text")
T.eq(KARTTEST.rcAwards[1].response, "Mainspec", "response text is forwarded not tonumber")
T.eq(#KARTTEST.rcAwards[1].extra, 0, "without a session item the relay does not invent a history callback")

KARTTEST.rcAwards = {}
RCLootCouncilML.lootTable = {
    [1] = { link = "item:9", boss = "Sentinels", equipLoc = "INVTYPE_HEAD", typeCode = "default" },
}
RCLootCouncilML.AwardPopupOnClickYesCallback = function() end
local prevModule = RCLootCouncil.GetActiveModule
RCLootCouncil.GetActiveModule = function(_, name)
    if name ~= "votingframe" then return nil end
    return {
        GetCandidateData = function(_, _, _, field)
            local cand = { response = 2, real_response = 2, votes = 3, gear1 = "old", note = "bis" }
            return cand[field]
        end,
    }
end
RC.HandleAwardRequest("1:Ann-TarrenMill:0:Upgrade", ctx)
T.eq(#KARTTEST.rcAwards, 1, "a session award is still one Award call")
T.eq(KARTTEST.rcAwards[1].response, "Upgrade", "the announced response stays the relay text")
T.eq(KARTTEST.rcAwards[1].extra[1], nil, "relay does not pass an award reason")
T.eq(KARTTEST.rcAwards[1].extra[2], RCLootCouncilML.AwardPopupOnClickYesCallback,
    "relay uses RC's history callback")
T.eq(KARTTEST.rcAwards[1].extra[3].responseID, 2, "history keeps the candidate response id")
T.eq(KARTTEST.rcAwards[1].extra[3].link, "item:9", "history keeps the session item")
T.eq(KARTTEST.rcAwards[1].extra[3].votes, 3, "history keeps the vote count")
T.eq(KARTTEST.rcAwards[1].extra[3].note, "bis", "history keeps the council note")
T.eq(KARTTEST.rcAwards[1].extra[3].boss, "Sentinels", "history keeps a plain boss name")

local secretBoss = "HiddenBoss"
KARTTEST.secretValues[secretBoss] = true
RCLootCouncilML.lootTable[1].boss = secretBoss
KARTTEST.rcAwards = {}
RC.HandleAwardRequest("1:Ann-TarrenMill:0:Upgrade", ctx)
T.eq(#KARTTEST.rcAwards, 1, "a secret boss still relays the award")
T.is_nil(KARTTEST.rcAwards[1].extra[3].boss, "a secret boss is left out of the history callback")
T.eq(RCLootCouncilML.lootTable[1].boss, secretBoss, "the relay does not rewrite RC's loot table")
KARTTEST.secretValues[secretBoss] = nil

RCLootCouncilML.lootTable[1].boss = 7
KARTTEST.rcAwards = {}
RC.HandleAwardRequest("1:Ann-TarrenMill:0:Upgrade", ctx)
T.is_nil(KARTTEST.rcAwards[1].extra[3].boss, "a non-string boss is left out of the history callback")
T.eq(RCLootCouncilML.lootTable[1].boss, 7, "a number boss stays on RC's loot table")

-- "Award for ..." of a council member. The lead's own entry is used, not the sender's.
do
    local own = { { text = "Disenchant", log = true, sort = 401 }, { text = "Bank", log = true, sort = 402 } }
    RCLootCouncil.db.profile.awardReasons = own
    local function relayed(payload)
        KARTTEST.rcAwards = {}
        RC.HandleAwardRequest(payload, ctx)
        return KARTTEST.rcAwards[1]
    end
    local got = relayed("1:Ann-TarrenMill:1:Disenchant")
    T.eq(got.extra[1], own[1], "the award carries the lead's reason")
    T.eq(got.extra[3].reason, own[1], "and so does the history")
    T.eq(relayed("1:Ann-TarrenMill:1:Bank").extra[1], own[2], "the text decides before the place")
    T.eq(relayed("1:Ann-TarrenMill:2:Banking").extra[1], own[2], "a text the lead does not have falls back to the place")
    T.is_nil(relayed("1:Ann-TarrenMill:9:Unknown"), "a reason nobody knows awards nothing")
    T.is_nil(relayed("1:Ann-TarrenMill:0:Upgrade").extra[1], "a normal award has no reason")

    -- RC ends its session a second after the last award and keeps the list as the old one.
    RCLootCouncilML.oldLootTable, RCLootCouncilML.lootTable = RCLootCouncilML.lootTable, {}
    local late = relayed("1:Ann-TarrenMill:0:Upgrade")
    T.eq(late.extra[3] and late.extra[3].link, "item:9", "a correction after RC's session end reaches the history")
    T.eq(#RCLootCouncilML.lootTable, 0, "KART leaves RC's list alone")
    RCLootCouncilML.lootTable, RCLootCouncilML.oldLootTable = RCLootCouncilML.oldLootTable, nil

    local sent
    local realSend = LibStub("KASC-1.0").Send
    LibStub("KASC-1.0").Send = function(_, msg) sent = msg end
    RCLootCouncil.isMasterLooter = false
    RC.RequestAward(1, "Ann-TarrenMill", "Pass", own[2], function() end, {})
    LibStub("KASC-1.0").Send = realSend
    RCLootCouncil.isMasterLooter = true
    T.eq(sent, "RC_AWARD:1:Ann-TarrenMill:2:Bank", "a council member sends the reason, not the raider's answer")
    RCLootCouncil.db.profile.awardReasons = nil
end

RCLootCouncil.GetActiveModule = prevModule
RCLootCouncilML.lootTable = nil
RCLootCouncilML.AwardPopupOnClickYesCallback = nil

KARTTEST.rcAwards = {}
ctx.sender = "Eve-TarrenMill"
RC.HandleAwardRequest("1:Ann-TarrenMill:0:1", ctx)
T.eq(#KARTTEST.rcAwards, 0, "non-council whisper is ignored")

RCLootCouncil.isMasterLooter = false
RCLootCouncil.masterLooter = "Lead-TarrenMill"
KARTTEST.activeUnit = "raid2"
local KASC = LibStub("KASC-1.0")
local beforeAward = KASC.diag.sentByToken.RC_AWARD or 0
RC.RequestAward(1, "Ann-TarrenMill", 1)
T.eq((KASC.diag.sentByToken.RC_AWARD or 0) - beforeAward, 1,
    "council non-ML sends RC_AWARD whisper to the master looter")

RCLootCouncil.masterLooter = {
    name = "Lead-TarrenMill",
    guid = "Player-1-AAAA",
    class = "WARRIOR",
}
local origSend = KASC.Send
local seenTarget
function KASC:Send(msg, channel, target, opts)
    seenTarget = target
    return origSend(self, msg, channel, target, opts)
end
RC.RequestAward(1, "Ann-TarrenMill", "Offspec")
KASC.Send = origSend
T.eq(type(seenTarget), "string",
    "whisper target is a name string, not RC's Player table")
T.eq(seenTarget, "Lead-TarrenMill", "Player.name is the whisper target")

-- Council names its RC answers freely. What the council client sends is what the lead reads.
do
    local sentAward
    function KASC:Send(msg) sentAward = msg end
    RC.RequestAward(3, "Ann-TarrenMill", "BiS: 2pc: tank")
    KASC.Send = origSend
    KARTTEST.activeUnit = "raid1"
    RCLootCouncil.isMasterLooter = true
    KARTTEST.rcAwards = {}
    RC.HandleAwardRequest(sentAward:match("^RC_AWARD:(.*)$"), { sender = "Bob-TarrenMill", channel = "WHISPER" })
    T.eq(#KARTTEST.rcAwards, 1, "an answer with a colon is still awarded")
    T.eq(KARTTEST.rcAwards[1].session, 3, "at its session")
    T.eq(KARTTEST.rcAwards[1].winner, "Ann-TarrenMill", "to the player who was clicked")
    T.eq(KARTTEST.rcAwards[1].response, "BiS: 2pc: tank", "with the whole answer")
end

-- RC's "Award later" calls Award with the session alone: the master looter keeps the item for now.
do
    local prevPrint, printed = print, {}
    print = function(text) printed[#printed + 1] = text end
    local prevL = KART.L
    KART.L = nil
    KARTTEST.activeUnit = "raid2"
    RCLootCouncil.isMasterLooter, RCLootCouncil.isCouncil = false, true
    RC.SyncAwardWrap()
    KARTTEST.rcAwards = {}
    local sentBefore = KASC.diag.sentByToken.RC_AWARD or 0
    local laterOk = pcall(function() RCLootCouncilML:Award(1) end)
    local lines = #printed
    KARTTEST.activeUnit = "raid1"
    RCLootCouncil.isMasterLooter, RCLootCouncil.isCouncil = true, false
    RC.SyncAwardWrap()
    RCLootCouncilML:Award(1)
    print, KART.L = prevPrint, prevL
    T.eq(laterOk, true, "Award later on a council client raises no error")
    T.eq((KASC.diag.sentByToken.RC_AWARD or 0) - sentBefore, 0, "it sends the lead nothing")
    T.eq(lines, 1, "it says so in one line")
    T.eq(#KARTTEST.rcAwards, 1, "Award later on the master looter goes to RC")
    T.is_nil(KARTTEST.rcAwards[1].winner, "and stays without a winner")
    RCLootCouncil.isMasterLooter = false
end

KARTTEST.activeUnit = awardPrevActive
KARTTEST.RestoreRoster(awardSnap)

-- DisplayName and voting-frame hook -----------------------------------------------------
local nickSnap = KARTTEST.SnapshotRoster()
KARTTEST.SetNSAPI(true)
KARTTEST.SetRaid({ { name = "Bob", guid = "Player-1-BBBB", nickname = "Bobby" } })
local _, original = KASC.Identity.GetNickname("raid1")
T.eq(RC.DisplayName("raid1"), original or "Bob", "display prefers the NSRT nick")
T.eq(RC.DisplayName("Bob-TarrenMill"), "Bobby",
    "display resolves a raid name to the NSRT nick")
KARTTEST.SetRaid({ { name = "Eve", guid = "Player-1-EEEE", nickname = "|cff00ff00Evil|r" } })
T.eq(RC.DisplayName("raid1"), "||cff00ff00Evil||r",
    "display escapes UI pipes in an NSRT nick")
KARTTEST.SetRaid({ { name = "Bob", guid = "Player-1-BBBB", nickname = "Bobby" } })

local originalMenu = function()
    if KARTTEST.rcMenuBoom then error("rc menu plain") end
    if not RCLootCouncil.isMasterLooter then return end
    KARTTEST.rcMenuOpened = true
end
local vf = {
    RightClickMenu = originalMenu,
    SetCellName = function(rowFrame, frame, data, cols, row, realrow)
        if frame and frame.text and data[realrow] then
            frame.text:SetText("|T123:0|t" .. data[realrow].name)
        end
    end,
    scrollCols = {},
}
vf.scrollCols[1] = { colName = "name", DoCellUpdate = vf.SetCellName }
local menuFrame = { initialize = vf.RightClickMenu }
_G.RCLootCouncil_VotingFrame_RightclickMenu = menuFrame
local prevGetActiveModule = RCLootCouncil.GetActiveModule
RCLootCouncil.GetActiveModule = function() return nil end
RC.HookVotingFrame()
RCLootCouncil.GetActiveModule = function(_, name)
    if name == "votingframe" then return vf end
end
RCLootCouncil.isMasterLooter = false
RCLootCouncil.isCouncil = true
KARTTEST.rcMenuOpened = nil
local msaCalls = 0
_G.MSA_DropDownMenu_Initialize = function()
    msaCalls = msaCalls + 1
end
RC.HookVotingFrame()
T.eq(msaCalls, 0,
    "HookVotingFrame does not Initialize the MSA menu (that SetAttribute taints TradeFrame)")
menuFrame.initialize(vf)
T.eq(KARTTEST.rcMenuOpened, true,
    "HookVotingFrame succeeds on a later call and opens the RC right-click menu for council")

local cellText = {}
local frame = {
    text = {
        _text = "",
        SetText = function(self, t) self._text = t; cellText[1] = t end,
        GetText = function(self) return self._text end,
    },
}
local data = { [1] = { name = "Wrong" }, [2] = { name = "Bob-TarrenMill" } }
vf.scrollCols[1].DoCellUpdate(nil, frame, data, vf.scrollCols, 1, 2)
T.eq(cellText[1], "|T123:0|tBobby",
    "name cell uses realrow and keeps the owner-loot toast prefix")

RCLootCouncil.isMasterLooter = false
RCLootCouncil.masterLooter = "Lead-TarrenMill"
KARTTEST.activeUnit = "raid1"
local beforeRelay = KASC.diag.sentByToken.RC_AWARD or 0
local relayPayload
origSend = KASC.Send
KASC.Send = function(self, msg, ...)
    if type(msg) == "string" and msg:sub(1, 9) == "RC_AWARD:" then
        relayPayload = msg
    end
    return origSend(self, msg, ...)
end
RCLootCouncilML.Award(RCLootCouncilML, 2, "Bob-TarrenMill", "Mainspec", "reason", function() end, "extra")
KASC.Send = origSend
T.eq((KASC.diag.sentByToken.RC_AWARD or 0) - beforeRelay, 1,
    "council non-ML Award wrap relays via RequestAward")
T.eq(relayPayload, "RC_AWARD:2:Bob-TarrenMill:0:Mainspec",
    "council relay whisper carries response text")

KARTTEST.rcAwards = {}
RCLootCouncil.isMasterLooter = true
local beforeML = KASC.diag.sentByToken.RC_AWARD or 0
local mlReason = { tier = 1 }
local mlCallback = function() end
RCLootCouncilML.Award(RCLootCouncilML, 3, "Ann-TarrenMill", "Mainspec", mlReason, mlCallback, "extra")
T.eq(#KARTTEST.rcAwards, 1, "ML Award uses originalAward")
T.eq(KARTTEST.rcAwards[1].response, "Mainspec", "ML Award keeps response text")
T.eq(KARTTEST.rcAwards[1].extra[1], mlReason, "ML Award forwards reason")
T.eq(KARTTEST.rcAwards[1].extra[2], mlCallback, "ML Award forwards callback")
T.eq(KARTTEST.rcAwards[1].extra[3], "extra", "ML Award forwards varargs")
T.eq((KASC.diag.sentByToken.RC_AWARD or 0) - beforeML, 0,
    "ML Award does not send RC_AWARD")

RCLootCouncil.isMasterLooter = true
RC.SyncAwardWrap()
local mlAward = RCLootCouncilML.Award
RCLootCouncil.isMasterLooter = false
RCLootCouncil.isCouncil = true
RC.SyncAwardWrap()
T.truthy(RCLootCouncilML.Award ~= mlAward, "non-ML Award is the relay wrap")
T.truthy(vf.RightClickMenu ~= originalMenu, "council-not-ML keeps the menu wrap")
RCLootCouncil.isMasterLooter = true
RC.SyncAwardWrap()
T.eq(RCLootCouncilML.Award, mlAward, "ML Award is restored so KART is not on the trade stack")

RCLootCouncil.isMasterLooter = false
RCLootCouncil.isCouncil = true
RC.SyncAwardWrap()
KARTTEST.rcMenuBoom = true
local menuOk, menuErr = pcall(vf.RightClickMenu, vf)
KARTTEST.rcMenuBoom = nil
T.eq(menuOk, false, "RC's menu error still leaves the call")
T.truthy(type(menuErr) == "string" and not menuErr:find("RCCompanion.lua", 1, true),
    "RC's menu error is not attributed to KART")
T.eq(RCLootCouncil.isMasterLooter, false, "the menu wrap restores the ML flag")
RCLootCouncil.isMasterLooter = true
RCLootCouncil:NewMLCheck()
T.eq(RCLootCouncilML.Award, mlAward,
    "NewMLCheck unwraps Award so the lead's trade stack is RC's")
T.eq(vf.RightClickMenu, originalMenu,
    "NewMLCheck restores RC's RightClickMenu on the ML client")
T.eq(menuFrame.initialize, originalMenu,
    "NewMLCheck restores MSA initialize on the ML client")

RCLootCouncil.GetActiveModule = prevGetActiveModule
_G.RCLootCouncil_VotingFrame_RightclickMenu = nil
KARTTEST.RestoreRoster(nickSnap)

-- Force-push: the hatch when roster/edit did not land a council on RC ----------------------
KARTTEST.SetNSAPI(true)
KARTTEST.SetRaid({
    { name = "Lead", guid = "Player-1-AAAA", nickname = "Lead", leader = true },
    { name = "Bob",  guid = "Player-1-BBBB", nickname = "Bobby" },
})
KARTTEST.activeUnit = "raid1"
KART_Settings.rcCouncilMembers = "Bobby; Ghost"
RCLootCouncil.db.profile.council = {}
KARTTEST.rcCouncilSent = 0
T.eq(RC.ForcePushCouncil(), true, "lead force-push reports success")
T.deep_eq(RCLootCouncil.db.profile.council, { "Player-1-BBBB" },
    "force-push writes live-alt GUIDs into RC")
T.eq(KARTTEST.rcCouncilSent, 1, "and SendCouncil runs")

KARTTEST.rcCouncilSent = 0
RCLootCouncil.db.profile.council = { "keep-me" }
KARTTEST.activeUnit = "raid2"
T.eq(RC.ForcePushCouncil(), false, "non-lead force-push refuses")
do
    local realPrint, said = _G.print, nil
    KART_Settings.kartCouncilActive = true
    _G.print = function(msg) said = msg end
    T.eq(RC.ForcePushCouncil(), false, "with KART's council on there is nothing to sync")
    _G.print = realPrint
    KART_Settings.kartCouncilActive = false
    T.truthy(said and said:find("Send the sheet", 1, true), "and KART names the button that sends the names")
end
T.deep_eq(RCLootCouncil.db.profile.council, { "keep-me" }, "non-lead force-push does not write RC")
T.eq(KARTTEST.rcCouncilSent, 0, "non-lead force-push does not SendCouncil")

KARTTEST.activeUnit = "raid1"
KARTTEST.RemoveRC()
T.eq(RC.ForcePushCouncil(), false, "force-push without RC refuses")
KARTTEST.InstallRC()

-- Voting tooltip reads KART, without editing RC ---------------------------------------
KART.LH = {
    RecentFor = function()
        return { { item = "|Hitem:9|h[Blade]|h", reason = "Offspec", dateStr = "2026/09/01", color = { 0, 1, 0 } } }
    end,
    WinnersOf = function()
        return { Ann = { { lootWon = "|Hitem:9|h[Blade]|h", response = "Offspec", color = { 0, 1, 0 } } } }
    end,
}
local lines = {}
local tip = {
    ClearLines = function() lines = {} end,
    AddLine = function(_, text) lines[#lines + 1] = text end,
    AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. "|" .. right end,
    SetOwner = function() end,
    Show = function(self) self.shown = true end,
}
local calls = 0
local fake = {
    frame = {
        moreInfo = tip,
        content = {},
        itemText = { GetText = function() return "|Hitem:9|h[Blade]|h" end },
    },
    UpdateMoreInfo = function()
        calls = calls + 1
        if KARTTEST.moreInfoBoom then error("rc more info") end
    end,
    GetItemAwardHistory = function() return { from = "rc" } end,
}
RC.HookVotingHistory(fake)
local history = fake:GetItemAwardHistory("|Hitem:9|h[Blade]|h")
T.eq(history.Ann[1].response, "Offspec", "voting history prefers KART when KART has the item")
fake:UpdateMoreInfo(1, { { name = "Ann" } })
T.eq(calls, 1, "RC's own more-info still runs")
T.eq(tip.shown, true, "KART redraws the voting tooltip")
T.eq(lines[2], "Latest items won", "the tooltip lists latest items from KART")

-- A fault in KART's own hook is reported once and the hook returns.
-- RC's Award is not wrapped: its error has to leave the call.
local reported = {}
local prevHandler = geterrorhandler
geterrorhandler = function()
    return function(err) reported[#reported + 1] = err end
end
local savedShow = RC.ShowKartAwards
RC.ShowKartAwards = function() error("kart tip failed once") end
local continued = pcall(function() fake:UpdateMoreInfo(1, { { name = "Ann" } }) end)
T.eq(continued, true, "a KART tooltip error leaves RC's more-info running")
T.eq(#reported, 1, "a KART tooltip error reaches the error handler")
T.truthy(type(reported[1]) == "string" and reported[1]:find("kart tip failed once", 1, true),
    "the handler receives the KART error")
fake:UpdateMoreInfo(1, { { name = "Ann" } })
T.eq(#reported, 1, "the same KART tooltip error is reported once per session")
RC.ShowKartAwards = savedShow

local paint = frame.text.SetText
local paints = 0
frame.text.SetText = function(self, text)
    paints = paints + 1
    if paints % 2 == 0 then error("kart cell text once") end
    self._text = text
end
local cellOk = pcall(vf.scrollCols[1].DoCellUpdate, nil, frame, data, vf.scrollCols, 1, 2)
T.eq(cellOk, true, "a KART cell text error leaves RC's paint running")
T.eq(#reported, 2, "a KART cell text error reaches the error handler")
pcall(vf.scrollCols[1].DoCellUpdate, nil, frame, data, vf.scrollCols, 1, 2)
T.eq(#reported, 2, "the same cell text error is reported once per session")
frame.text.SetText = function() error("rc cell paint") end
local paintOk, paintErr = pcall(vf.scrollCols[1].DoCellUpdate, nil, frame, data, vf.scrollCols, 1, 2)
frame.text.SetText = paint
T.eq(paintOk, false, "RC's own cell paint stays unwrapped")
T.truthy(type(paintErr) == "string" and paintErr:find("rc cell paint", 1, true),
    "RC's cell paint error is the one that leaves")
T.eq(#reported, 2, "RC's cell paint is not reported as a KART fault")

local savedWinners = KART.LH.WinnersOf
KART.LH.WinnersOf = function() error("kart winners once") end
local winners = fake:GetItemAwardHistory("|Hitem:9|h[Blade]|h")
T.eq(winners.from, "rc", "a KART winner error falls back to RC's history")
T.eq(#reported, 3, "a KART winner error reaches the error handler")
fake:GetItemAwardHistory("|Hitem:9|h[Blade]|h")
T.eq(#reported, 3, "the same winner error is reported once per session")
KART.LH.WinnersOf = savedWinners

local beforeMore = #reported
KARTTEST.moreInfoBoom = true
local moreOk = pcall(function() fake:UpdateMoreInfo(1, { { name = "Ann" } }) end)
KARTTEST.moreInfoBoom = nil
T.eq(moreOk, false, "RC's own more-info stays unwrapped")
T.eq(#reported, beforeMore, "RC's more-info error is not reported as a KART fault")

local savedAward = RCLootCouncilML.Award
RCLootCouncil.isMasterLooter = true
RCLootCouncil.db.profile.council = { "Player-1-BBBB" }
RCLootCouncilML.Award = function() error("rc award failed") end
local requestOk = pcall(RC.RequestAward, 1, "Ann-TarrenMill", 1)
T.eq(requestOk, false, "RequestAward leaves RC's Award unwrapped")
RCLootCouncilML.lootTable = { [1] = { link = "item:1" } }
RCLootCouncilML.AwardPopupOnClickYesCallback = function() end
local loggedOk = pcall(RC.HandleAwardRequest, "1:Ann-TarrenMill:0:1",
    { sender = "Bob-TarrenMill", channel = "WHISPER" })
T.eq(loggedOk, false, "the logged Award stays unwrapped")
RCLootCouncilML.AwardPopupOnClickYesCallback = nil
RCLootCouncilML.lootTable = nil
local awardOk = pcall(RC.HandleAwardRequest, "1:Ann-TarrenMill:0:1",
    { sender = "Bob-TarrenMill", channel = "WHISPER" })
T.eq(awardOk, false, "RC's own Award error is not wrapped")
RCLootCouncilML.Award = savedAward
geterrorhandler = prevHandler

local rcCalls = {}
local previousRc = SlashCmdList and SlashCmdList.ACECONSOLE_RC
SlashCmdList = SlashCmdList or {}
SlashCmdList.ACECONSOLE_RC = function(input) rcCalls[#rcCalls + 1] = input end
local rclcCalls = {}
SlashCmdList.ACECONSOLE_RCLC = function(input) rclcCalls[#rclcCalls + 1] = input end
local toggles = 0
KART.LH = KART.LH or {}
KART.LH.Toggle = function() toggles = toggles + 1 end
RC.RedirectRcHistory()
SlashCmdList.ACECONSOLE_RC("history")
T.eq(toggles, 1, "/rc history opens the KART history")
T.eq(#rcCalls, 0, "/rc history does not open RC's history")
SlashCmdList.ACECONSOLE_RC("version")
T.eq(rcCalls[1], "version", "/rc version still reaches RC")
KART_Settings.kartCouncilActive = true
local rcCallsBefore = #rcCalls
SlashCmdList.ACECONSOLE_RC("history")
T.eq(toggles, 1, "an inactive companion does not open KART history")
T.eq(#rcCalls, rcCallsBefore + 1, "an inactive companion lets /rc history through to RC")
KART_Settings.kartCouncilActive = nil
SlashCmdList.ACECONSOLE_RCLC("history")
T.eq(rclcCalls[1], "history", "/rclc history still opens RC's history")
SlashCmdList.ACECONSOLE_RC = previousRc
tip.Hide = function(self) self.shown = false end
RCLootCouncil.Getdb = function()
    return { modules = { RCVotingFrame = { moreInfo = false } } }
end
fake:UpdateMoreInfo(1, { { name = "Ann" } })
T.eq(tip.shown, false, "the voting arrow hides KART's tooltip with RC's")
RCLootCouncil.Getdb = function()
    return { modules = { RCVotingFrame = { moreInfo = true } } }
end
fake:UpdateMoreInfo(1, { { name = "Ann" } })
T.eq(tip.shown, true, "the voting arrow shows KART's tooltip with RC's")

-- RC.ShowKartAwards, characterized before the named-step split.
local doubles = {}
tip.ClearLines = function() lines = {} end
tip.AddLine = function(_, text) lines[#lines + 1] = text end
tip.AddDoubleLine = function(_, left, right, _, _, _, rr, rg, rb)
    doubles[#doubles + 1] = { left = left, right = right, rr = rr, rg = rg, rb = rb }
end
KART.LH.RecentFor = function() return {} end
KART.LH.WinnersOf = function() return {} end
tip.shown = false
local cleared = false
local prevClear = tip.ClearLines
tip.ClearLines = function() cleared = true; lines = {} end
RC.ShowKartAwards(fake, 1, { { name = "Ann" } })
T.eq(cleared, false, "no KART rows leaves the tooltip untouched")
T.eq(tip.shown, false, "no KART rows does not show the tooltip")
tip.ClearLines = prevClear

local hid = false
tip.Hide = function(self) hid = true; self.shown = false end
RCLootCouncil.Getdb = function()
    return { modules = { RCVotingFrame = { moreInfo = false } } }
end
tip.shown = true
RC.ShowKartAwards(fake, 1, { { name = "Ann" } })
T.eq(hid, true, "a closed voting arrow hides the tooltip and returns")
RCLootCouncil.Getdb = function()
    return { modules = { RCVotingFrame = { moreInfo = true } } }
end

lines, doubles = {}, {}
tip.shown = false
KART.LH.RecentFor = function(name)
    T.eq(name, "Ann", "the data row names the recent lookup")
    return { { item = "Blade", reason = "MS", dateStr = "09/01", color = { r = 0.25 } } }
end
KART.LH.WinnersOf = function(link)
    T.eq(link, "|Hitem:9|h[Blade]|h", "winners are looked up by the voting item text")
    return { Bob = { { response = "OS", color = { 0.1, 0.2, 0.3 } } } }
end
RC.ShowKartAwards(fake, 1, { { name = "Ann" } })
T.eq(tip.shown, true, "rows show the tooltip")
T.eq(lines[1], "Ann", "the header is the plain name when RC has no class coloring")
T.eq(lines[2], "Latest items won", "the recent section uses the fallback title")
T.eq(doubles[1].left, "Blade", "the recent line's left side is the item")
T.eq(doubles[1].right, "09/01  MS", "the recent line joins date and reason")
T.eq(doubles[1].rr, 0.25, "a recent color table uses .r when [1] is absent")
T.eq(doubles[1].rg, 1, "a missing green channel falls back to 1")
T.eq(lines[3], " ", "the winners section starts with a blank line")
T.eq(lines[4], "Already awarded  |Hitem:9|h[Blade]|h", "the winners title keeps the item text")
T.eq(doubles[2].left, "Bob", "a winner line names that winner")
T.eq(doubles[2].right, "OS", "a winner line shows the response")
T.eq(doubles[2].rr, 0.1, "a winner color array uses the first channel, not .r")
T.eq(doubles[2].rg, 0.2, "a winner color array uses the second channel")
T.eq(doubles[2].rb, 0.3, "a winner color array uses the third channel")

-- AwardTipHeader. The plain name above is the miss. These two are the pcall's both sides.
RCLootCouncil.GetClassIconAndColoredName = function(_, name, size)
    T.eq(name, "Ann", "class coloring receives the row name")
    T.eq(size, 16, "class coloring asks for a 16px icon")
    return "|cffff0000Ann|r"
end
lines, doubles = {}, {}
RC.ShowKartAwards(fake, 1, { { name = "Ann" } })
T.eq(lines[1], "|cffff0000Ann|r", "a returned colored name becomes the tooltip header")

RCLootCouncil.GetClassIconAndColoredName = function() error("rc coloring failed") end
lines, doubles = {}, {}
local colorOk = pcall(RC.ShowKartAwards, fake, 1, { { name = "Ann" } })
T.eq(colorOk, true, "a throwing class-color call stays inside AwardTipHeader's pcall")
T.eq(lines[1], "Ann", "a thrown coloring falls back to the plain name")
RCLootCouncil.GetClassIconAndColoredName = nil

local asked
KART.LH.RecentFor = function(name)
    asked = name
    return { { item = "x" } }
end
KART.LH.WinnersOf = function() error("winners are not looked up without an item text") end
local selFrame = {
    frame = {
        moreInfo = tip,
        content = {},
        itemText = { GetText = function() return nil end },
        st = {
            GetSelection = function() return 4 end,
            GetRow = function() return { name = "Cara" } end,
        },
    },
}
lines, doubles = {}, {}
RC.ShowKartAwards(selFrame, nil, nil)
T.eq(asked, "Cara", "the selection row names the tooltip when data has no name")
T.eq(doubles[1].right, "  ", "a recent row without date or reason still joins the two blanks")

-- Off means off. The switch is set before a distribution, so there is no open-session case.
T.eq(RC.IsActive(), true, "the RC companion stays on until the council switch is on")
KART_Settings.kartCouncilActive = true
T.eq(RC.IsActive(), false, "kartCouncilActive turns the RC companion off")
KARTTEST.rcAwards = {}
RC.HandleAwardRequest("1:Ann-TarrenMill:0:1", { sender = "Bob-TarrenMill", channel = "WHISPER" })
T.eq(#KARTTEST.rcAwards, 0, "an inactive companion does not call RC Award")
local awardBefore = KASC.diag.sentByToken.RC_AWARD or 0
RC.RequestAward(1, "Ann-TarrenMill", 1)
T.eq((KASC.diag.sentByToken.RC_AWARD or 0) - awardBefore, 0,
    "an inactive companion does not send RC_AWARD")
KARTTEST.rcCouncilSent = 0
RC.PushCouncilToRC()
T.eq(KARTTEST.rcCouncilSent, 0, "an inactive companion does not push the council")
T.eq(RC.ForcePushCouncil(), false, "an inactive companion does not sync the council")
KARTTEST.rcMenuOpened = nil
RCLootCouncil.isMasterLooter = false
RCLootCouncil.isCouncil = true
menuFrame.initialize(vf)
T.eq(KARTTEST.rcMenuOpened, nil, "an inactive companion does not spoof the council menu")
local linesBefore = #lines
fake:UpdateMoreInfo(1, { { name = "Ann" } })
T.eq(#lines, linesBefore, "an inactive companion does not redraw the voting tooltip")
KART_Settings.kartCouncilActive = nil
T.eq(RC.IsActive(), true, "clearing the switch turns the RC companion back on")

-- Enable while the council is on returns before the voting-frame hook.
-- The off sheet kicks OnRosterUpdate once, which is what installs it.
do
    local hookCalls = 0
    local orig = RC.HookVotingFrame
    RC.HookVotingFrame = function(...)
        hookCalls = hookCalls + 1
        return orig(...)
    end
    KART_Settings.kartCouncilActive = true
    RC.Enable()
    T.eq(hookCalls, 0, "Enable while the council is on does not hook the voting frame")
    KART_Settings.kartCouncilActive = false
    hookCalls = 0
    RC.OnRosterUpdate()
    T.eq(hookCalls >= 1, true, "OnRosterUpdate hooks the voting frame once the companion is on")
    local comms = assert(io.open("LootCouncilComms.lua", "r")):read("*a")
    T.truthy(comms:find("rc.OnRosterUpdate()", 1, true),
        "turning the sheet off kicks the companion without a roster event")
    KART_Settings.kartCouncilActive = nil
    RC.HookVotingFrame = orig
end

_G.MSA_DropDownMenu_Initialize = savedMsa
_G.RCLootCouncil_VotingFrame_RightclickMenu = savedMenu
_G.KART_Settings = savedSettings
_G.KART = savedKart
_G.RCLootCouncil = savedCouncil
_G.RCLootCouncilML = savedMl

