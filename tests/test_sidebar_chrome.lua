-- Sidebar chrome: Edit Mode, link copy, and the changelog live in Chrome.lua.
-- Strata labels and KART.UI stay in Utils.lua, which Chrome loads after.
local env = setmetatable({}, { __index = _G })
local KART = { L = { LINK_COPY_TITLE = "Copy this link (Ctrl+C)", BTN_CLOSE = "Close" } }
env.KART = KART

local function load(path)
    local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
    setfenv(chunk, env)
    chunk("KeineAhnungRaidTools", KART)
end
load("Utils.lua")
load("Chrome.lua")

do
    T.truthy(not KART.IsEditModeActive(), "edit mode starts off each session")
    KART.SetEditModeActive(true)
    T.truthy(KART.IsEditModeActive(), "edit mode can be turned on")
    T.truthy(KART.EditModeDim and KART.EditModeDim:IsShown(), "turning on shows the dim overlay")
    T.truthy(KART.EditModeBanner and KART.EditModeBanner:IsShown(), "and the done banner")
    T.truthy(KART.BtnEditModeDone, "the banner has a Done button")
    KART.SetEditModeActive(true)
    T.truthy(KART.IsEditModeActive(), "turning on twice is a no-op")
    KART.BtnEditModeDone:GetScript("OnClick")(KART.BtnEditModeDone)
    T.truthy(not KART.IsEditModeActive(), "Done leaves edit mode")
    T.truthy(not KART.EditModeDim:IsShown(), "and hides the overlay")
end

do
    KARTTEST.inCombat = true
    KART.SetEditModeActive(true)
    T.truthy(not KART.IsEditModeActive(), "combat refuses to enter edit mode")
    KARTTEST.inCombat = false
    KART.SetEditModeActive(true)
    KARTTEST.inCombat = true
    KART.SetEditModeActive(false)
    T.truthy(not KART.IsEditModeActive(), "combat still allows leaving")
    KARTTEST.inCombat = false
end

do
    local f = CreateFrame("Frame")
    f:Show()
    local strataCalls = 0
    local origSet = f.SetFrameStrata
    function f:SetFrameStrata(value)
        strataCalls = strataCalls + 1
        return origSet(self, value)
    end
    KART.RegisterEditModeFrame(f, "TEST")
    KART.SetEditModeActive(true)
    T.eq(f:GetFrameStrata(), "FULLSCREEN", "edit mode raises registered frames")
    local nAtRaise = strataCalls
    KARTTEST.inCombat = true
    KART.SetEditModeActive(false)
    T.eq(strataCalls, nAtRaise, "leaving in combat does not SetFrameStrata")
    T.eq(f:GetFrameStrata(), "FULLSCREEN", "raised strata stays until regen")
    T.truthy(f.kartEditStrata, "saved strata is kept for regen")
    KARTTEST.inCombat = false
    KART.RefreshEditModeChrome()
    T.eq(f:GetFrameStrata(), "MEDIUM", "regen restores the saved strata")
    T.eq(f.kartEditStrata, nil, "and clears the pending restore")
end

do
    local savedCopy = _G.CopyToClipboard
    KARTTEST.clipboard = nil
    _G.CopyToClipboard = function(text) KARTTEST.clipboard = text end
    KART.L.LINK_COPY_TITLE = "Copy this link (Ctrl+C)"
    KART.L.BTN_CLOSE = "Close"
    KART.CopyLink("https://example.test/kart")
    T.eq(KARTTEST.clipboard, nil, "CopyLink does not call protected CopyToClipboard")
    T.truthy(KART.UI.inputDialog and KART.UI.inputDialog:IsShown(),
        "CopyLink opens a dialog with the URL")
    T.eq(KART.UI.inputDialog.editBox:GetText(), "https://example.test/kart",
        "and the box holds the link")
    KART.UI.inputDialog:Hide()
    _G.CopyToClipboard = savedCopy
end

do
    T.truthy(type(KART.InGameChangelog) == "table", "in-game changelog table exists")
    local releaseAt = KART.InGameChangelog[1].version == "Unreleased" and 2 or 1
    T.truthy(#KART.InGameChangelog >= releaseAt + 1, "changelog covers the current release and a prior version")
    T.eq(KART.InGameChangelog[releaseAt].version, "5.0.0", "current release block is 5.0.0")
    T.truthy(KART.InGameChangelog[releaseAt].entries[1]:find("/kart council test", 1, true),
        "in-game 5.0.0 list starts with the solo test commands")
    local releaseBlob = table.concat(KART.InGameChangelog[releaseAt].entries, "\n")
    T.truthy(releaseBlob:find("Title size", 1, true),
        "the title-size line stays in the 5.0.0 list")
    T.eq(KART.InGameChangelog[releaseAt + 1].version, "4.7.0", "prior release block is 4.7.0")
    T.truthy(KART.InGameChangelog[releaseAt + 1].entries[1]:find("WoW Forever", 1, true),
        "in-game 4.7.0 list starts with KART Forever")
    T.eq(KART.ActiveChangelog(), KART.InGameChangelog, "retail shows the retail changelog")
    KART.IS_FOREVER = true
    T.eq(KART.ActiveChangelog(), KART.InGameChangelogForever, "Forever shows its own changelog")
    KART.IS_FOREVER = nil
    local foreverText = {}
    for _, block in ipairs(KART.InGameChangelogForever) do
        for _, line in ipairs(block.entries) do foreverText[#foreverText + 1] = line end
    end
    foreverText = table.concat(foreverText, "\n")
    T.truthy(foreverText:find("/kartbreak", 1, true), "the Forever changelog names its break command")
    T.truthy(foreverText:find("taunt alert can play a sound", 1, true), "Forever keeps the taunt sound")
    T.eq(foreverText:find("plays it too", 1, true), nil,
        "Forever does not claim the player's own taunt plays the sound")
    T.truthy(not foreverText:find("12.1", 1, true) and not foreverText:find("RCLootCouncil", 1, true),
        "and carries no retail release notes")
    local lead, rest = KART.ParseChangelogLine("**Lead** rest of the line")
    T.eq(lead, "Lead", "changelog lead is the starred span")
    T.eq(rest, "rest of the line", "and the note is everything after it")
    local plain, empty = KART.ParseChangelogLine("plain")
    T.eq(plain, "plain", "a line without stars is all lead")
    T.eq(empty, "", "with no note")
    local _, punct = KART.ParseChangelogLine("**Lead**, and more")
    T.eq(punct, ", and more", "a comma after the stars stays on the note")
    T.eq(KART.StrataSliderLabel(4), "HIGH", "strata slider shows HIGH for index 4")
    T.eq(KART.StrataSliderLabel(7), "FS+D", "and a short label for FULLSCREEN_DIALOG")
end
