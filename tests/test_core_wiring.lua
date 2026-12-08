-- Core.lua's event and slash wiring, checked against the source.

--

-- The harness does not load Core.lua -- it needs the game to exist at all -- so raidsim calls the

-- handlers directly and every line of routing in that file is invisible to the suite.



local core = assert(io.open("Core.lua", "r")):read("*a")

local toc = assert(io.open("KeineAhnungRaidTools.toc", "r")):read("*a")



local codeLines = {}

for line in (core .. "\n"):gmatch("([^\n]*)\n") do

    local stripped = line:match("^%s*(.-)%s*$")

    if stripped ~= "" and stripped:sub(1, 2) ~= "--" then

        codeLines[#codeLines + 1] = stripped

    end

end

local code = table.concat(codeLines, "\n")



local function Wired(needle, label)

    T.truthy(code:find(needle, 1, true), label)

end



T.truthy(not toc:find("LootCouncil%.lua", 1, true), "toc does not list LootCouncil.lua")

T.truthy(not code:find("KART%.LC", 1, true), "Core.lua does not reference KART.LC")

T.truthy(not code:find("KART%.LH", 1, true), "Core.lua does not reference KART.LH")

T.truthy(not code:find('RegisterCapability("KART", "LC"', 1, true),

    "Core.lua does not register the LC comm capability")

T.truthy(not code:find('frame:RegisterEvent("START_LOOT_ROLL")', 1, true),

    "START_LOOT_ROLL is not registered")

T.truthy(not code:find('frame:RegisterEvent("TRADE_SHOW")', 1, true),

    "TRADE_SHOW is not registered")

local owedSrc = assert(io.open("RCOwed.lua", "r")):read("*a")
T.truthy(not owedSrc:find('RegisterEvent("TRADE_ACCEPT_UPDATE")', 1, true),
    "owed reminder does not register TRADE_ACCEPT_UPDATE (RC already does)")
T.truthy(not owedSrc:find("OnEvent_TRADE_ACCEPT_UPDATE", 1, true),
    "owed reminder does not hook RC TRADE_ACCEPT_UPDATE (GetTradeTargetItemLink during accept sticks the trade)")
T.truthy(not owedSrc:find('RegisterEvent("UI_INFO_MESSAGE")', 1, true),
    "owed reminder does not register UI_INFO_MESSAGE (RC already does)")
T.truthy(owedSrc:find('RegisterEvent("TRADE_TARGET_ITEM_CHANGED")', 1, true),
    "owed reminder snapshots incoming items when the lead puts them in trade")



Wired("KART.RefreshProfileButton()", "the profile button is relabelled when settings are applied")



Wired("KART.RequestMissingHellosThrottled()", "the missing handshakes are asked for again")



Wired("KART.RC.Enable()", "RC companion Enable is wired from Core.lua")

do
    local rcSrc = assert(io.open("RCCompanion.lua", "r")):read("*a")
    local ctSrc = assert(io.open("CoTankSettings.lua", "r")):read("*a")
    T.truthy(rcSrc:find("OnRosterUpdate = RC.OnRosterUpdate", 1, true),
        "RC registers OnRosterUpdate")
    T.truthy(rcSrc:find("RC.OnOwedOutOfCombat()", 1, true),
        "RC's regen hook calls OnOwedOutOfCombat")
    T.truthy(ctSrc:find("OnRosterUpdate = CT.Refresh", 1, true),
        "Co-Tank registers Refresh on roster change")
    T.truthy(ctSrc:find("KART.CtFlyout:SetScale", 1, true),
        "the Co-Tank style hook scales the flyout")
end
Wired("KART.RC.OpenOwedWindow()", "/kart owed opens the winner reminder")
Wired('cmd == "history"', "/kart history is a slash command")
Wired("KART.LH.Toggle", "/kart history opens the loot history")

T.truthy(toc:find("CoTank%.lua"), "toc lists CoTank.lua")
T.truthy(toc:find("CoTankSettings%.lua"), "toc lists CoTankSettings.lua")
T.truthy(toc:find("OptionalDeps:.*BigWigs", 1, false), "toc OptionalDeps lists BigWigs so it loads before KART")
T.truthy(toc:find("DBM%-Core"), "toc OptionalDeps lists DBM-Core")

Wired('frame:RegisterEvent("CHAT_MSG_OFFICER")', "CHAT_MSG_OFFICER is registered for invite keywords")
Wired("channels.OFFICER", "officer chat is gated by inviteChannels")



do

    local branch = code:match('elseif event == "GROUP_ROSTER_UPDATE" then\n(.-)\nelseif event ==')

    T.truthy(branch and branch:find('CallModuleHook("OnRosterUpdate")', 1, true),

        "the roster branch dispatches OnRosterUpdate")

end



do

    local branch = code:match('elseif event == "ADDON_LOADED" then\n(.-)\nelseif event ==')

    T.truthy(branch and branch:find('arg1 == "RCLootCouncil"', 1, true)

        and branch:find("KART.RC.Enable()", 1, true),

        "RCLootCouncil ADDON_LOADED re-enables the RC companion")

    T.truthy(branch and branch:find("KART.BT.HookBossMods", 1, true),

        "late-loaded BigWigs or DBM re-hooks the break timer")

    T.truthy(branch and branch:find("KART.RegisterNeighborAddons()", 1, true),

        "late-loaded neighbors re-register on the hello")

end



Wired('frame:RegisterEvent("PLAYER_CONTROL_LOST")', "PLAYER_CONTROL_LOST is registered")

Wired('elseif event == "PLAYER_CONTROL_LOST" then', "and routed in the event handler")

Wired("KART.OnControlLost()", "which is what re-opens what Blizzard closed")

Wired('frame:RegisterEvent("GUILD_ROSTER_UPDATE")', "GUILD_ROSTER_UPDATE is registered for guild-rank invite")
Wired('frame:RegisterEvent("PLAYER_GUILD_UPDATE")', "PLAYER_GUILD_UPDATE is registered for guild-rank invite")
Wired("KART.HandleGuildRosterUpdate()", "guild roster updates refresh rank chips and pending invites")

Wired("KART.MainFrame:SetScale", "window scale is applied to the main frame")
Wired('CallModuleHook("OnStyleUpdate")', "UpdateStyles asks modules to restyle")
do
    local scaleAt = code:find("KART.MainFrame:SetScale", 1, true)
    local applyAt = code:find("KART.UI:ApplyStyle", 1, true)
    local styleAt = code:find('CallModuleHook("OnStyleUpdate")', 1, true)
    local bordersAt = styleAt and code:find("KART.UI:RefreshPixelBorders()", styleAt, true)
    local syncAt = code:find('CallModuleHook("SyncWidgets")', 1, true)
    local stylesFn = code:find("KART.UpdateStyles()", 1, true)
    T.truthy(applyAt and scaleAt and applyAt < scaleAt,
        "ApplyStyle runs before the main window scale")
    T.truthy(scaleAt and styleAt and scaleAt < styleAt,
        "the main window scale is applied before module style hooks")
    T.truthy(bordersAt, "RefreshPixelBorders still runs after the style hooks")
    T.truthy(syncAt and stylesFn and syncAt < stylesFn,
        "SyncWidgets runs before UpdateStyles")
end

Wired('elseif event == "PLAYER_REGEN_DISABLED" then', "PLAYER_REGEN_DISABLED is routed")

Wired("KART.SetEditModeActive(false)", "combat leaves edit mode")
Wired("KART.RefreshEditModeChrome()", "regen restores edit-mode chrome")
do
    local branch = code:match('elseif event == "PLAYER_REGEN_ENABLED" then\n(.-)\nelseif event ==')
    T.truthy(branch and branch:find("KART.HandleAutoPromote()", 1, true),
        "regen retries auto-promote skipped during combat")
    T.truthy(branch and branch:find('CallModuleHook("OnRegenEnabled")', 1, true),
        "regen dispatches OnRegenEnabled")
end
do
    local roles = code:match('elseif event == "PLAYER_ROLES_ASSIGNED" then\n(.-)\nelseif event ==')
    T.truthy(roles and roles:find("KART.CT.Refresh", 1, true),
        "a role change still refreshes the co-tank row directly")
    T.truthy(not (roles and roles:find("OnRosterUpdate", 1, true)),
        "a role change does not run the roster hooks")
end
do
    local branch = code:match('elseif event == "PLAYER_ENTERING_WORLD" then\n(.-)\nelseif event ==')
    T.truthy(branch and branch:find('CallModuleHook("OnEnteringWorld")', 1, true),
        "entering the world dispatches OnEnteringWorld")
    T.truthy(branch and branch:find('KASC:AnnounceHello("GUILD")', 1, true),
        "the guild hello stays in Core")
end
do
    local branch = code:match('elseif event == "CHALLENGE_MODE_START" then\n(.-)\nelseif event ==')
    T.truthy(branch and branch:find("KART.AutoLog.Evaluate()", 1, true),
        "challenge mode still evaluates the combat log directly")
end



do

    local F2 = dofile("tests/raid_fixture.lua")

    local sim = F2.NewRaid()

    local lm = sim.byName.Bramor



    local lines = 0

    local realPrint = _G.print

    _G.print = function() lines = lines + 1 end

    local ok = F2.RaidSim.As(lm, function() return pcall(lm.KART.PrintClientProbe) end)

    _G.print = realPrint

    T.truthy(ok, "the probe runs on a client that answers everything")

    T.truthy(lines > 4, "and prints a line per question rather than one summary")



    local realLeader, realAura = _G.UnitIsGroupLeader, _G.C_UnitAuras.GetAuraDataByIndex

    local realWpn = _G.GetWeaponEnchantInfo

    _G.UnitIsGroupLeader = function() error("secret") end

    _G.C_UnitAuras.GetAuraDataByIndex = function() error("secret") end

    _G.GetWeaponEnchantInfo = nil

    realPrint = _G.print

    _G.print = function() end

    local ok2 = F2.RaidSim.As(lm, function() return pcall(lm.KART.PrintClientProbe) end)

    _G.print = realPrint

    _G.UnitIsGroupLeader, _G.C_UnitAuras.GetAuraDataByIndex = realLeader, realAura

    _G.GetWeaponEnchantInfo = realWpn



    T.truthy(ok2, "and survives a client that refuses every question it asks -- which is the point")

end



do

    local snippet = code:match("if KART%.pendingBulkRaidConvert.-\nend\n")

    T.truthy(snippet, "the roster-event conversion check was found in Core.lua")

    snippet = snippet or ""



    local chunk = assert(loadstring("local KART = ...\nreturn function() " .. snippet .. " end"))

    local KART = {}

    local check = chunk(KART)



    local prevInCombat, prevActive = KARTTEST.inCombat, KARTTEST.activeUnit

    local prevRoster = KARTTEST.SnapshotRoster()

    KARTTEST.inCombat = false

    KARTTEST.activeUnit = nil

    KARTTEST.SetParty({

        { name = "Bramor" }, { name = "Corvin" }, { name = "Merrit" }, { name = "Sinja" },

        { name = "Kandera", leader = true },

    })



    KARTTEST.ClearInvites()

    KART.pendingBulkRaidConvert = false

    check()

    T.truthy(not KARTTEST.convertedToRaid,

        "a full 5-man party does not convert itself -- only a 6th invite request does that now")



    KARTTEST.ClearInvites()

    KART.pendingBulkRaidConvert = true

    check()

    T.truthy(KARTTEST.convertedToRaid,

        "a bulk WoWUtils invite that just filled the party still converts (regression guard)")



    KARTTEST.inCombat, KARTTEST.activeUnit = prevInCombat, prevActive

    KARTTEST.RestoreRoster(prevRoster)

end

-- Blizzard owns the global SlashCmdList. Assigning the variable itself, even to its own value,
-- taints it, and every Blizzard slash command read through it is then blamed on KART: a /tm macro
-- raised ADDON_ACTION_FORBIDDEN for SetRaidTarget on WoW Forever. Fields may be written, the
-- variable never. Every Lua file the TOC loads is checked, gated or not.
do
    local offenders, scanned = {}, 0
    for tocLine in toc:gmatch("[^\r\n]+") do
        local path = tocLine:match("([%w_/\\%.%-]+%.lua)%s*$")
        if path and tocLine:sub(1, 1) ~= "#" then
            path = path:gsub("\\", "/")
            local f = io.open(path, "r")
            if f then
                scanned = scanned + 1
                local n = 0
                for line in (f:read("*a") .. "\n"):gmatch("([^\n]*)\n") do
                    n = n + 1
                    if line:match("^%s*SlashCmdList%s*=[^=]") or line:match("^%s*_G%.SlashCmdList%s*=[^=]") then
                        offenders[#offenders + 1] = path .. ":" .. n
                    end
                end
                f:close()
            end
        end
    end
    T.truthy(scanned > 10, "the SlashCmdList scan found the TOC's Lua files")
    T.eq(table.concat(offenders, ", "), "", "no addon file assigns the global SlashCmdList")
end
