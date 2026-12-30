-- Break timer: payload, copy, slash gate, contain-fit. Isolated load of BreakTimer.lua.
local env = setmetatable({}, { __index = _G })
env.KART_Settings = {}
env._brkHandlers = {}
env._brkSent = {}
local KART = {
    L = {
        BREAK_STATUS = "Breaktime %d min until %s",
        SET_BREAK_IMAGES = "Break window pictures",
        DESC_BREAK_IMAGES = "When you start a break, every KART client shows a random picture.",
        BREAK_WRONG_FORMAT = "Time must be 1 to 60 minutes. Example: /break 12",
        BREAK_ENCOUNTER = "Break timers cannot start during an encounter.",
    },
    UI = {
        RegisterStaticPopup = function() end,
        CreateCard = function() return { SetPoint = function() end, SetSize = function() end } end,
        CreateSettingsCheckbox = function() return { text = {} } end,
        RegisterLocaleRefresher = function() end,
        RegisterStrataFrame = function() end,
        SetPixelBackdrop = function() end,
        ApplyPopupArtwork = function() end,
        ApplyRoundedMask = function() end,
        CreateModernButton = function() return { SetPoint = function() end, SetSize = function() end, SetScript = function() end } end,
    },
    UnitLeads = function() return false end,
    UnitAssists = function() return false end,
    Defaults = { breakShowImages = false },
}
env.KART = KART
env.KART_Settings = { breakShowImages = false }
env.SlashCmdList = {}
do
    local realLibStub = LibStub
    local kascStub = {
        RegisterMessage = function(_, token, _, fn) env._brkHandlers[token] = fn end,
        Send = function(_, msg) env._brkSent[#env._brkSent + 1] = msg end,
        Identity = {},
    }
    env.LibStub = setmetatable({}, {
        __index = realLibStub,
        __call = function(_, name, silent)
            if name == "KASC-1.0" then return kascStub end
            return realLibStub(name, silent)
        end,
    })
end
do
    local chunk = assert(loadstring(assert(io.open("BreakTimer.lua", "r"):read("*a")), "@BreakTimer.lua"))
    setfenv(chunk, env)
    chunk("KeineAhnungRaidTools", KART)
end
local BT = KART.BT

do
    local s, img = BT.ParsePayload("720:1")
    T.eq(s, 720, "payload seconds")
    T.eq(img, 1, "payload pictures on")
    img = select(2, BT.ParsePayload("720:0"))
    T.eq(img, 0, "payload pictures off")
    s, img = BT.ParsePayload("720:yes")
    T.eq(s, 720, "junk flag still yields duration")
    T.eq(img, 0, "junk flag yields no pictures")
    s, img = BT.ParsePayload("720:2")
    T.eq(s, 720, "non-one flag still yields duration")
    T.eq(img, 0, "non-one flag means no pictures")
    s = BT.ParsePayload("0:0")
    T.eq(s, 0, "zero seconds is cancel")
    s, img = BT.ParsePayload("720")
    T.eq(s, 720, "missing flag is still a duration")
    T.eq(img, 0, "missing flag means no pictures")
end

do
    local now = 1785001000
    T.eq(BT.FormatStatus(720, now), "Breaktime 12 min until " .. date("%H:%M", now + 720),
        "status line is minutes plus local clock")
end

do
    local w, h = BT.ContainSize(1024, 1024, 400)
    T.eq(w, 400, "square larger than the cap scales to 400")
    T.eq(h, 400, "square height matches")
    w, h = BT.ContainSize(800, 1200, 400)
    T.eq(h, 400, "portrait longest side is the cap")
    T.eq(w, math.floor(800 * 400 / 1200 + 0.5), "portrait width keeps aspect")
    w, h = BT.ContainSize(200, 200, 400)
    T.eq(w, 200, "small images are not upscaled")
    T.eq(h, 200, "small height stays native")
end

do
    env.BigWigsLoader = {}
    env.DBM = nil
    T.eq(BT.ShouldRegisterSlash(), false, "BigWigs present: KART does not take /break")
    env.BigWigsLoader = nil
    env.DBM = {}
    T.eq(BT.ShouldRegisterSlash(), false, "DBM present: KART does not take /break")
    env.DBM = nil
    T.eq(BT.ShouldRegisterSlash(), true, "neither boss mod: KART owns /break")
end

do
    T.truthy(BT.OnStart, "OnStart exists")
    BT.OnStart(720, 0)
    local f = env.KART_BreakFrame or _G.KART_BreakFrame
    -- Isolated CreateFrame stores the name on env if the stub writes _G; also keep BT.frame.
    f = f or BT.frame
    T.truthy(f, "start creates the frame")
    T.eq(f:IsShown(), true, "start shows the frame")
    T.eq(BT.statusText:GetText(), BT.FormatStatus(720, time()), "status uses FormatStatus")
    local special = false
    for _, name in ipairs(UISpecialFrames) do
        if name == "KART_BreakFrame" then special = true end
    end
    T.eq(special, false, "break frame is not in UISpecialFrames")
    BT.OnCancel()
    T.eq(f:IsShown(), false, "cancel hides the frame")
end

do
    BT.OnStart(60, 0)
    BT.OnStart(120, 0)
    T.eq(BT.frame:IsShown(), true, "a second start still has one frame")
    T.eq(BT.statusText:GetText(), BT.FormatStatus(120, time()), "the later duration wins")
    BT.OnCancel()
end

do
    env._lead = false
    env._assist = false
    KART.UnitLeads = function() return env._lead end
    KART.UnitAssists = function() return env._assist end
    local ctx = { sender = "Pug-TarrenMill", shortName = "Pug" }
    T.eq(BT.SenderMayControl(ctx), false, "a raider cannot flip pictures")
    env._lead = true
    T.eq(BT.SenderMayControl(ctx), false, "local lead does not authorize a stranger's BRK")
    local savedUnitName = env.UnitName
    env.UnitName = function(unit)
        if unit == "player" then return "Ann", "TarrenMill" end
        return savedUnitName and savedUnitName(unit)
    end
    ctx = { sender = "Ann-OtherRealm", shortName = "Ann" }
    T.eq(BT.SenderMayControl(ctx), false, "realm mismatch rejects player fallback even when local lead")
    env.UnitName = savedUnitName
end

do
    local snap = KARTTEST.SnapshotRoster()
    KARTTEST.realm = "TarrenMill"
    KARTTEST.SetRaid({ { name = "Ann", leader = true } })
    local savedUnitName = env.UnitName
    env.UnitName = function(unit)
        if unit == "raid1" then return "Ann", nil end
        return savedUnitName and savedUnitName(unit)
    end
    KART.UnitLeads = function(unit) return unit == "raid1" end
    KART.UnitAssists = function() return false end
    local ctx = { sender = "Ann-TarrenMill", shortName = "Ann" }
    T.truthy(BT.SenderMayControl(ctx), "same-realm lead matches when UnitName omits realm")
    env.UnitName = savedUnitName
    KARTTEST.RestoreRoster(snap)
end

do
    local fn = env._brkHandlers.BRK
    T.truthy(fn, "BRK is registered")
    local savedUnitName = env.UnitName
    env.UnitName = function(unit)
        if unit == "player" then return "Ann", "TarrenMill" end
        return savedUnitName and savedUnitName(unit)
    end
    env._lead = true
    fn("0:0", { sender = "Ann-TarrenMill", shortName = "Ann" })
    T.eq(BT.frame:IsShown(), false, "BRK:0 closes")
    fn("180:1", { sender = "Ann-TarrenMill", shortName = "Ann" })
    T.eq(BT.frame:IsShown(), true, "authorized BRK opens")
    T.eq(BT.wantPictures, true, "flag 1 arms pictures")
    env._lead = false
    env._assist = false
    BT.OnCancel()
    fn("180:1", { sender = "Pug-TarrenMill", shortName = "Pug" })
    T.eq(BT.frame:IsShown(), false, "unauthorized BRK is ignored")
    env._lead = true
    fn("180:1", { sender = "Pug-TarrenMill", shortName = "Pug" })
    T.eq(BT.frame:IsShown(), false, "stranger BRK ignored even when local player is lead")
    env.UnitName = savedUnitName
end

do
    BT.OnCancel()
    env._brkSent = {}
    env.IsInGroup = function() return true end
    BT.SendBreak(180, 0)
    T.eq(#env._brkSent, 1, "SendBreak sends BRK in group")
    T.eq(env._brkSent[1], "BRK:180:0", "SendBreak payload")
    T.eq(BT.frame:IsShown(), true, "SendBreak opens the window locally")
    BT.OnCancel()
end

do
    T.truthy(BT.POOL and #BT.POOL >= 1, "the pool lists at least one file after media ships")
    local files = {}
    for _, entry in ipairs(BT.POOL) do files[entry.file] = true end
    T.truthy(files["8.png"], "pool includes 8.png")
    T.truthy(files["9.png"], "pool includes 9.png")
    local saved = BT.POOL
    BT.POOL = {}
    T.is_nil(BT.PickImage(), "empty pool picks nothing")
    BT.POOL = saved
end

do
    local saved = BT.POOL
    BT.POOL = {}
    BT.OnStart(720, 1)
    T.truthy(BT.image, "EnsureFrame creates the image texture")
    T.eq(BT.image:IsShown(), false, "empty pool does not show the image")
    T.eq(BT.image:GetTexture(), nil, "empty pool does not set a texture")
    T.eq(BT.frame:IsShown(), true, "text-only window still shows")
    BT.POOL = saved
    BT.OnCancel()
end

do
    for i, entry in ipairs(BT.POOL) do
        T.truthy(entry.file:find("%.png$"), "pool file " .. i .. " includes .png")
        T.truthy(entry.contentW > 0 and entry.contentH > 0, "pool " .. i .. " content size is non-zero")
        T.truthy(entry.texW > 0 and entry.texH > 0, "pool " .. i .. " texture size is non-zero")
    end
    BT.currentImage = { file = "stale.png", contentW = 1, contentH = 1, texW = 1, texH = 1 }
    BT.OnStart(720, 1)
    T.truthy(BT.currentImage and BT.currentImage.file ~= "stale.png", "new start picks a fresh image")
    T.eq(BT.image:IsShown(), true, "pictures on shows the image")
    local tex = BT.image:GetTexture()
    T.truthy(tex and tex:find("%.png"), "texture path includes .png")
    T.truthy(tex and tex:find("media\\break\\"), "texture is under media/break")
    local imgW, imgH = BT.ContainSize(BT.currentImage.contentW, BT.currentImage.contentH, 400)
    T.eq(BT.image:GetWidth(), imgW, "image width is contain-fit")
    T.eq(BT.image:GetHeight(), imgH, "image height is contain-fit")
    T.eq(BT.frame:GetWidth(), math.max(280, imgW + 16), "frame width wraps the image")
    T.eq(BT.frame:GetHeight(), 28 + imgH + 16, "frame height is bar plus image")
    BT.OnStart(720, 1)
    BT.minimized = true
    BT.ApplyLayout()
    T.eq(BT.image:IsShown(), false, "minimized hides the image")
    BT.OnCancel()
end

do
    BT.OnStart(720, 1)
    T.eq(BT.image:IsShown(), true, "pictures 1 shows the image")
    T.eq(BT.wantPictures, true, "pictures 1 arms wantPictures")
    local keptFile = BT.currentImage and BT.currentImage.file
    BT.OnStart(720, 0)
    T.eq(BT.wantPictures, true, "text-only restart does not downgrade pictures")
    T.eq(BT.image:IsShown(), true, "text-only restart leaves the image shown")
    T.eq(BT.currentImage and BT.currentImage.file, keptFile, "text-only restart does not re-roll the picture")
    BT.OnCancel()
    T.eq(BT.wantPictures, false, "cancel clears pictures")
    BT.OnStart(720, 0)
    T.eq(BT.wantPictures, false, "fresh start after cancel applies incoming 0")
    T.eq(BT.image:IsShown(), false, "fresh text-only start keeps pictures off")
    BT.OnCancel()
end

do
    BT.EnsureFrame()
    local origSetTexture = BT.image.SetTexture
    local origGetTexture = BT.image.GetTexture
    -- ketho: false. Live client may return nil and leave GetTexture unset.
    BT.image.SetTexture = function() return false end
    BT.image.GetTexture = function() return nil end
    BT.OnStart(720, 1)
    T.eq(BT.image:IsShown(), false, "failed SetTexture hides the image")
    T.eq(BT.frame:GetHeight(), 28, "failed SetTexture uses bar-only height")
    BT.OnCancel()
    -- Live client: nil return, GetTexture still empty, file is on its way.
    BT.image.SetTexture = function() return nil end
    BT.image.GetTexture = function() return nil end
    BT.OnStart(720, 1)
    T.eq(BT.image:IsShown(), true, "nil SetTexture still shows the picture")
    T.truthy(BT.frame:GetHeight() > 28, "nil SetTexture keeps the picture height")
    BT.image.SetTexture = origSetTexture
    BT.image.GetTexture = origGetTexture
    BT.OnCancel()
end

do
    env.BigWigsLoader = {}
    T.eq(BT.TryRegisterSlash(), false, "refuses /break while BigWigsLoader exists")
    env.BigWigsLoader = nil
    env.DBM = nil
    T.eq(BT.TryRegisterSlash(), true, "registers /break when no boss mod is loaded")
    T.eq(SLASH_KARTBREAK1 or rawget(env, "SLASH_KARTBREAK1"), "/break",
        "the slash string is /break")
end

do
    -- Starter path: nick is player
    env.UnitName = function(u) if u == "player" then return "Ann", "TarrenMill" end end
    env.KART_Settings.breakShowImages = true
    env.IsInGroup = function() return true end
    env._brkSent = {}
    BT.OnBossModStart(720, "Ann")
    T.eq(BT.frame:IsShown(), true, "boss-mod start opens the window")
    T.eq(env._brkSent[#env._brkSent], "BRK:720:1", "starter sends the picture flag and no file")
    T.truthy(BT.currentImage and BT.currentImage.file, "starter rolls its own picture")
    BT.OnCancel()
end

do
    env._bw = {}
    env.BigWigsLoader = {
        RegisterMessage = function(_, ev, fn) env._bw[ev] = fn end,
    }
    env.DBM = nil
    BT.HookBossMods()
    T.truthy(env._bw.BigWigs_StartBreak, "StartBreak hooked")
    T.truthy(env._bw.BigWigs_StopBreak, "StopBreak hooked")
    T.is_nil(env._dbm, "DBM is not hooked while BigWigsLoader exists")
end

do
    env.UnitName = function(u) if u == "player" then return "Ann", "TarrenMill" end end
    env.KART_Settings.breakShowImages = true
    env.IsInGroup = function() return true end
    env._brkSent = {}
    env._bw.BigWigs_StartBreak("BigWigs_StartBreak", {}, 720, "Ann")
    T.eq(BT.frame:IsShown(), true, "live BW callback opens the window")
    T.eq(env._brkSent[#env._brkSent], "BRK:720:1", "live BW starter sends the picture flag")
    BT.OnCancel()
    env._brkSent = {}
    env._bw.BigWigs_StartBreak({}, 300, "Ann")
    T.eq(env._brkSent[#env._brkSent], "BRK:300:1", "plugin,seconds,nick still parses")
    BT.OnCancel()
    env._brkSent = {}
    env._bw.BigWigs_StartBreak(180, "Ann")
    T.eq(env._brkSent[#env._brkSent], "BRK:180:1", "seconds,nick still parses")
    BT.OnCancel()
    env._brkSent = {}
    env._bw.BigWigs_StartBreak("BigWigs_StartBreak", {}, 170, "Ann", false, true)
    T.eq(BT.frame:IsShown(), true, "a break resumed after a reload opens for the starter")
    T.eq(#env._brkSent, 0, "and is not sent to the raid again")
    env._bw.BigWigs_StopBreak("BigWigs_StopBreak")
    T.eq(BT.frame:IsShown(), false, "StopBreak closes the window")
end

do
    env.UnitName = function(u) if u == "player" then return "Ann", "TarrenMill" end end
    env.KART_Settings.breakShowImages = true
    env.IsInGroup = function() return true end
    env._brkSent = {}
    local starts = 0
    local orig = BT.OnStart
    BT.OnStart = function(...)
        starts = starts + 1
        return orig(...)
    end
    BT.OnBossModStart(720, "Ann")
    BT.OnStart = orig
    T.eq(starts, 1, "starter SendBreak does not OnStart a second time")
    BT.OnCancel()
end

do
    env.UnitName = function(u) if u == "player" then return "Ann", "TarrenMill" end end
    env.KART_Settings.breakShowImages = true
    env.IsInGroup = function() return true end
    env._brkSent = {}
    BT.OnBossModStart(720, "Other")
    T.eq(BT.frame:IsShown(), true, "BW receiver opens the window")
    T.eq(#env._brkSent, 0, "BW receiver does not send BRK")
    T.eq(BT.wantPictures, false, "BW receiver starts without pictures")
    BT.OnCancel()
end

do
    env._dbm = {}
    env.BigWigsLoader = nil
    env.DBM = {
        RegisterCallback = function(_, ev, fn) env._dbm[ev] = fn end,
    }
    BT.HookBossMods()
    T.truthy(env._dbm.DBM_TimerBegin, "DBM_TimerBegin hooked")
    T.truthy(env._dbm.DBM_TimerStart, "DBM_TimerStart hooked")
    T.truthy(env._dbm.DBM_TimerStop, "DBM_TimerStop hooked")
end

do
    env.UnitName = function(u) if u == "player" then return "Ann", "TarrenMill" end end
    env.KART_Settings.breakShowImages = true
    env.IsInGroup = function() return true end
    KART.UnitLeads = function() return true end
    KART.UnitAssists = function() return false end
    env._brkSent = {}
    env._dbm.DBM_TimerBegin("DBM_TimerBegin", "break-1", "Break", 720, "icon", "break")
    T.eq(BT.frame:IsShown(), true, "DBM break begin opens the window")
    T.eq(env._brkSent[#env._brkSent], "BRK:720:1", "DBM lead starter sends the picture flag")
    env._dbm.DBM_TimerStop("DBM_TimerStop", "other-timer")
    T.eq(BT.frame:IsShown(), true, "unrelated TimerStop does not close the break")
    env._dbm.DBM_TimerStop("DBM_TimerStop", "break-1")
    T.eq(BT.frame:IsShown(), false, "break TimerStop closes the window")
end

do
    env.IsInGroup = function() return true end
    KART.UnitLeads = function() return false end
    KART.UnitAssists = function() return false end
    env.KART_Settings.breakShowImages = true
    env._brkSent = {}
    env._dbm.DBM_TimerBegin("DBM_TimerBegin", "break-2", "Break", 180, "icon", "break")
    T.eq(BT.frame:IsShown(), true, "DBM non-lead still opens the window")
    T.eq(#env._brkSent, 0, "DBM non-lead does not send BRK")
    T.eq(BT.wantPictures, false, "DBM non-lead starts without pictures")
    env._dbm.DBM_TimerBegin("DBM_TimerBegin", "break-3", "Break", 0, "icon", "break")
    T.eq(BT.frame:IsShown(), false, "DBM duration 0 cancels")
    BT.OnCancel()
end

do
    env.BigWigsLoader = nil
    env.DBM = nil
    env.IsInGroup = function() return true end
    env.C_InstanceEncounter = nil
    KART.UnitLeads = function() return true end
    KART.UnitAssists = function() return false end
    env.KART_Settings.breakShowImages = false
    T.eq(BT.TryRegisterSlash(), true, "slash registers with no boss mod")
    local cmd = env.SlashCmdList.KARTBREAK
    T.truthy(cmd, "slash handler is installed")
    env._brkSent = {}
    cmd("12")
    T.eq(env._brkSent[#env._brkSent], "BRK:720:0", "slash 12 sends minutes as seconds")
    T.eq(BT.frame:IsShown(), true, "slash 12 opens the window")
    env._brkSent = {}
    cmd("0")
    T.eq(env._brkSent[#env._brkSent], "BRK:0:0", "slash 0 sends cancel")
    T.eq(BT.frame:IsShown(), false, "slash 0 closes the window")
    env._brkSent = {}
    local printed = {}
    local origPrint = rawget(env, "print")
    env.print = function(msg) printed[#printed + 1] = tostring(msg) end
    cmd("0.5")
    T.eq(#env._brkSent, 0, "slash under one minute is rejected")
    cmd("61")
    T.eq(#env._brkSent, 0, "slash over 60 minutes is rejected")
    env.C_InstanceEncounter = { IsEncounterInProgress = function() return true end }
    cmd("12")
    T.eq(#env._brkSent, 0, "slash during an encounter is rejected")
    env.C_InstanceEncounter = nil
    T.eq(printed[1], KART.L.BREAK_WRONG_FORMAT, "0.5 prints wrong-format message")
    T.eq(printed[2], KART.L.BREAK_WRONG_FORMAT, "61 prints wrong-format message")
    T.eq(printed[3], KART.L.BREAK_ENCOUNTER, "encounter prints encounter message")
    if origPrint then env.print = origPrint else env.print = nil end
    KART.UnitLeads = function() return false end
    cmd("12")
    T.eq(#env._brkSent, 0, "non-lead slash does not send")
    local starts = 0
    local orig = BT.OnStart
    BT.OnStart = function(...)
        starts = starts + 1
        return orig(...)
    end
    KART.UnitLeads = function() return true end
    cmd("12")
    BT.OnStart = orig
    T.eq(starts, 1, "slash SendBreak does not OnStart a second time")
    BT.OnCancel()
    env._brkSent = {}
    cmd("12.9")
    T.eq(env._brkSent[#env._brkSent], "BRK:720:0", "slash 12.9 floors to 12 minutes")
    BT.OnCancel()
end

do
    BT.OnCancel()
    BT.OnStart(45, 0)
    T.eq(BT.frame:IsShown(), true, "remaining time under 60s still opens (BW reboot)")
    BT.OnCancel()
end

do
    env.IsInGroup = function() return true end
    KART.UnitLeads = function() return true end
    KART.UnitAssists = function() return false end
    env.KART_Settings.breakShowImages = true
    env._brkSent = {}
    env._dbm.DBM_TimerBegin("DBM_TimerBegin", "break-dup", "Break", 720, "icon", "break")
    T.eq(#env._brkSent, 1, "first DBM begin sends once")
    env._dbm.DBM_TimerStart("DBM_TimerStart", "break-dup", "Break", 720, "icon", "break")
    T.eq(#env._brkSent, 1, "DBM Start after Begin does not send a second BRK")
    BT.OnCancel()
end

do
    env.BigWigsLoader = nil
    env.DBM = nil
    T.eq(BT.TryRegisterSlash(), true, "slash owned before BW loads")
    env._bwLate = {}
    env.BigWigsLoader = {
        RegisterMessage = function(_, ev, fn) env._bwLate[ev] = fn end,
    }
    BT.HookBossMods()
    T.eq(rawget(env, "SLASH_KARTBREAK1"), nil, "drops /break when BW loads later")
    T.truthy(env._bwLate.BigWigs_StartBreak, "hooks BW that loaded after KART")
    env.BigWigsLoader = nil
end

do
    BT.OnCancel()
    env.IsInGroup = function() return true end
    env.KART_Settings.breakShowImages = true
    local n = 0
    env.math = setmetatable({
        random = function(a)
            if a == 1 then
                n = n + 1
                return n
            end
            return 0.1
        end,
    }, { __index = math })
    env._brkSent = {}
    BT.SendBreak(60, 1)
    local firstFile = BT.currentImage and BT.currentImage.file
    T.eq(env._brkSent[1], "BRK:60:1", "the break message names no file")
    BT.SendBreak(90, 1)
    local secondFile = BT.currentImage and BT.currentImage.file
    env.math = nil
    T.eq(env._brkSent[2], "BRK:90:1", "the next break message still names no file")
    T.eq(firstFile, "1.png", "this client rolls 1.png")
    T.eq(secondFile, "2.png", "the next start on this client rolls again")
    BT.OnCancel()
end

do
    BT.OnCancel()
    env.KART_Settings.breakShowImages = false
    local snap = KARTTEST.SnapshotRoster()
    KARTTEST.realm = "TarrenMill"
    KARTTEST.SetRaid({ { name = "Ann", leader = true }, { name = "Pug" } })
    local savedUnitName = env.UnitName
    env.UnitName = function(unit)
        if unit == "player" then return "Pug", "TarrenMill" end
        if unit == "raid1" then return "Ann", nil end
        if unit == "raid2" then return "Pug", nil end
        return savedUnitName and savedUnitName(unit)
    end
    KART.UnitLeads = function(unit) return unit == "raid1" end
    KART.UnitAssists = function() return false end
    BT.OnBossModStart(180, "Ann")
    T.eq(BT.wantPictures, false, "a raider's boss-mod event does not arm pictures")
    T.eq(BT.image:IsShown(), false, "a raider's boss-mod event shows no picture")
    local n = 0
    env.math = setmetatable({
        random = function(a)
            if a == 1 then
                n = n + 1
                return 3
            end
            return 0.1
        end,
    }, { __index = math })
    env._brkHandlers.BRK("180:1", { sender = "Ann-TarrenMill", shortName = "Ann" })
    env.math = nil
    T.eq(BT.wantPictures, true, "the lead's BRK arms pictures without the local checkbox")
    T.eq(BT.currentImage and BT.currentImage.file, "3.png", "this client rolls its own picture")
    T.eq(n >= 1, true, "the roll happens on this client")
    T.eq(BT.image:IsShown(), true, "the raid shows the picture")
    BT.OnCancel()
    env.UnitName = savedUnitName
    KARTTEST.RestoreRoster(snap)
end

-- WoW Forever ----------------------------------------------------------------------------------------
-- Forever has its own /kartbreak. No boss mod claims that name, so KART keeps it even when BigWigs or
-- DBM are loaded there.
do
    KART.IS_FOREVER = true
    KART.L.BREAK_WRONG_FORMAT_FOREVER = "Time must be 1 to 60 minutes. Example: /kartbreak 12"
    env.BigWigsLoader = {}
    env.DBM = {}
    T.eq(BT.ShouldRegisterSlash(), true, "on Forever KART owns its slash even with a boss mod loaded")
    T.eq(BT.TryRegisterSlash(), true, "on Forever the break slash registers next to a boss mod")
    T.eq(rawget(env, "SLASH_KARTBREAK1"), "/kartbreak", "on Forever the slash string is /kartbreak")
    env._bwLate = {}
    env.BigWigsLoader = { RegisterMessage = function(_, ev, fn) env._bwLate[ev] = fn end }
    BT.HookBossMods()
    T.eq(rawget(env, "SLASH_KARTBREAK1"), "/kartbreak", "on Forever a late boss mod does not take /kartbreak")

    local printed = {}
    local origPrint = rawget(env, "print")
    env.print = function(msg) printed[#printed + 1] = tostring(msg) end
    env.IsInGroup = function() return false end
    env._brkSent = {}
    env.SlashCmdList.KARTBREAK("61")
    T.eq(printed[1], KART.L.BREAK_WRONG_FORMAT_FOREVER, "on Forever the wrong-format hint names /kartbreak")
    if origPrint then env.print = origPrint else env.print = nil end

    env.BigWigsLoader = nil
    env.DBM = nil
    KART.IS_FOREVER = nil
end

-- A pull reaches every client. The break closes here, with no BRK, and the end of the
-- break is a sound plus a server-time stamp a reload can read back.
do
    local function PullWatch()
        local found
        for i = 1, #KARTTEST.eventFrames do
            local reg = KARTTEST.eventFrames[i]
            local frame = reg.frame
            if frame and frame._kartBreakPull and reg.event == "START_PLAYER_COUNTDOWN" then
                found = frame
            end
        end
        return found
    end

    local function Hear(event, ...)
        local watch = PullWatch()
        if not watch then return false end
        local handler = watch:GetScript("OnEvent")
        if handler then handler(watch, event, ...) end
        return true
    end

    env._sounds = {}
    env.PlaySound = function(id)
        env._sounds[#env._sounds + 1] = id
    end

    BT.OnCancel()
    env._brkSent = {}
    BT.OnStart(120, 0)
    T.truthy(PullWatch(), "the break window watches a pull countdown")
    local sent = #env._brkSent
    T.eq(Hear("START_PLAYER_COUNTDOWN", "guid", 8, 10, false, "Lead"), true,
        "the pull event has a handler")
    T.eq(BT.frame:IsShown(), false, "START_PLAYER_COUNTDOWN hides the break")
    T.eq(#env._brkSent, sent, "that close sends no BRK")
    T.eq(#env._sounds, 0, "a pull does not play the end sound")

    env.BigWigsLoader = {}
    BT.OnStart(60, 0)
    Hear("START_PLAYER_COUNTDOWN")
    T.eq(BT.frame:IsShown(), false, "a pull still closes the break while BigWigs owns /break")
    env.BigWigsLoader = nil

    BT.OnStart(4, 0)
    T.eq(type(env.KART_Settings.breakEndsAt), "number", "a break stores when it ends")
    T.eq(env.KART_Settings.breakEndsAt, GetServerTime() + 4,
        "the stored end is the server time plus the break")
    BT.OnCancel()
    T.is_nil(env.KART_Settings.breakEndsAt, "cancel clears the saved end")
    T.eq(#env._sounds, 0, "a manual close plays no end sound")

    BT.OnStart(3, 0)
    KARTTEST.AdvanceTime(3)
    T.eq(#env._sounds, 1, "the timer plays the break-over sound")
    T.eq(env._sounds[1], (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "the sound is the raid warning")
    T.eq(BT.frame:IsShown(), false, "the timer still closes the window")
    T.is_nil(env.KART_Settings.breakEndsAt, "the end clears the saved time")

    env.PlaySound = function() error("missing kit") end
    BT.OnStart(2, 0)
    KARTTEST.AdvanceTime(2)
    T.eq(BT.frame:IsShown(), false, "a missing sound still closes the break")
    env._sounds = {}
    env.PlaySound = function(id)
        env._sounds[#env._sounds + 1] = id
    end

    BT.OnCancel()
    local ends = GetServerTime() + 5
    env.KART_Settings.breakEndsAt = ends
    env._brkSent = {}
    T.eq(type(BT.Restore), "function", "a reload can restore the break")
    Hear("ADDON_LOADED", "KeineAhnungRaidTools")
    T.eq(BT.frame:IsShown(), true, "ADDON_LOADED reopens a break that still has time")
    T.eq(#env._brkSent, 0, "the reopen sends no BRK")
    T.eq(env.KART_Settings.breakEndsAt, ends, "the reopen keeps the original end")
    local starts = 0
    local orig = BT.OnStart
    BT.OnStart = function(...)
        starts = starts + 1
        return orig(...)
    end
    Hear("PLAYER_ENTERING_WORLD")
    BT.OnStart = orig
    T.eq(starts, 0, "a zone change does not start the same break again")
    KARTTEST.AdvanceTime(5)
    T.eq(#env._sounds, 1, "a restored break still plays when it ends")
    T.eq(BT.frame:IsShown(), false, "a restored break still closes")

    BT.OnCancel()
    env.KART_Settings.breakEndsAt = GetServerTime() - 1
    if type(BT.Restore) == "function" then
        BT.Restore()
        T.eq(BT.frame:IsShown(), false, "an expired stamp stays closed")
        T.is_nil(env.KART_Settings.breakEndsAt, "an expired stamp is cleared")
        env.KART_Settings.breakEndsAt = "soon"
        BT.Restore()
        T.is_nil(env.KART_Settings.breakEndsAt, "a non-number stamp is cleared")
        T.eq(BT.frame:IsShown(), false, "a non-number stamp does not open")
        env.KART_Settings.breakEndsAt = GetServerTime() + 3601
        BT.Restore()
        T.eq(BT.frame:IsShown(), false, "a stamp past an hour stays closed")
        T.is_nil(env.KART_Settings.breakEndsAt, "a stamp past an hour is cleared")
    end

    -- Only this addon's own ADDON_LOADED restores. A later addon's load does not reopen
    -- a break the stamp still names.
    BT.OnCancel()
    local later = GetServerTime() + 5
    env.KART_Settings.breakEndsAt = later
    Hear("ADDON_LOADED", "SomeOtherAddon")
    T.eq(BT.frame:IsShown(), false, "another addon's ADDON_LOADED does not restore the break")
    T.eq(env.KART_Settings.breakEndsAt, later, "and leaves the stamp for the own load")
    Hear("ADDON_LOADED", "KeineAhnungRaidTools")
    T.eq(BT.frame:IsShown(), true, "the own ADDON_LOADED restores it")

    env.PlaySound = nil
    env._sounds = nil
    BT.OnCancel()
end

-- Forever may not know the countdown event. RegisterEvent on an unknown name errors there,
-- and the file must still load and still restore a break.
do
    local unknown = { START_PLAYER_COUNTDOWN = true, CANCEL_PLAYER_COUNTDOWN = true }
    local made = {}
    local fenv = setmetatable({}, { __index = env })
    fenv.KART_Settings = { breakShowImages = false }
    fenv.SlashCmdList = {}
    fenv.CreateFrame = function(...)
        local f = CreateFrame(...)
        made[f] = true
        local register = f.RegisterEvent
        f.RegisterEvent = function(self, event)
            if unknown[event] then error("Attempt to register unknown event \"" .. event .. "\"") end
            return register(self, event)
        end
        return f
    end
    local fkart = setmetatable({ RegisterModule = false }, { __index = KART })
    fenv.KART = fkart
    local chunk = assert(loadstring(assert(io.open("BreakTimer.lua", "r"):read("*a")), "@BreakTimer.lua"))
    setfenv(chunk, fenv)
    local ok, err = pcall(chunk, "KeineAhnungRaidTools", fkart)
    T.eq(ok, true, "BreakTimer.lua loads where the countdown event is unknown: " .. tostring(err))
    local heard = {}
    for i = #KARTTEST.eventFrames, 1, -1 do
        local reg = KARTTEST.eventFrames[i]
        if made[reg.frame] then
            heard[reg.event] = true
            table.remove(KARTTEST.eventFrames, i)
        end
    end
    T.truthy(heard.ADDON_LOADED, "that load still listens for its own ADDON_LOADED")
    T.truthy(heard.PLAYER_ENTERING_WORLD, "and for the zone change")
    T.is_nil(heard.START_PLAYER_COUNTDOWN, "and skips the unknown countdown event")
    if ok and fkart.BT and fkart.BT.frame then fkart.BT.frame:Hide() end
end
