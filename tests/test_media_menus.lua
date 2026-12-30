-- The font and texture menus with LibSharedMedia: the value in use is marked, also at the defaults,
-- which the library lists under other names.
local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim
local me = F.NewRaid().byName.Bramor
local KART, env = me.KART, me.env
local SMOOTH = "Interface\\TargetingFrame\\UI-StatusBar"
local MEDIA = {
    font = { ["Friz Quadrata TT"] = "Fonts\\FRIZQT__.TTF", Skurri = "Fonts\\skurri.ttf" },
    statusbar = { Blizzard = SMOOTH, Solid = "Interface\\Buttons\\WHITE8X8" },
}
local LSM = {}
function LSM:HashTable(kind) return MEDIA[kind] end
function LSM:IsValid(kind, key) return MEDIA[kind][key] ~= nil end
function LSM:GetDefault(kind) return kind == "font" and "Friz Quadrata TT" or nil end
function LSM:Fetch(kind, key) return MEDIA[kind][key] or MEDIA[kind][self:GetDefault(kind)] end
function LSM:List(kind)
    local names = {}
    for name in pairs(MEDIA[kind]) do names[#names + 1] = name end
    table.sort(names)
    return names
end
local onRegistered
function LSM.RegisterCallback(_, event, handler)
    if event == "LibSharedMedia_Registered" then onRegistered = handler end
end
local real = env.LibStub
env.LibStub = setmetatable({}, { __index = real, __call = function(_, name, silent)
    if name == "LibSharedMedia-3.0" then return LSM end
    return real(name, silent)
end })

RaidSim.As(me, function()
    KART.CreateTabTitle = KART.CreateTabTitle or function() end
    for _, path in ipairs({ "MainFrame.lua", "SettingsUI.lua", "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua",
        "CoTankSettings.lua" }) do
        local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
        setfenv(chunk, env)
        chunk("KeineAhnungRaidTools", KART)
    end
    KART.UI:ApplyLocaleRefreshers()

    local function Marked(btn)
        btn.RefreshChoice()
        btn:GetScript("OnClick")(btn)
        local marked = {}
        for _, entry in ipairs(KARTTEST.lastMenu.entries) do
            if entry.IsSelected and entry.IsSelected() then marked[#marked + 1] = entry.text end
        end
        T.eq(#marked, 1, "one entry is marked: " .. btn.text:GetText())
        T.truthy(marked[1] and btn.text:GetText():find(": " .. marked[1], 1, true),
            "the button names the marked entry: " .. btn.text:GetText())
        return marked[1]
    end
    env.KART_Settings.fontName = "Friz Quadrata"
    T.eq(Marked(KART.BtnFont), "Friz Quadrata TT", "the default font is marked")
    T.eq(Marked(KART.BtnCtSwapFont), "Friz Quadrata TT", "the swap line follows the main font")
    env.KART_Settings.fontName = "Skurri"
    T.eq(Marked(KART.BtnFont), "Skurri", "a chosen font is marked")
    T.eq(env.KART_Settings.fontName, "Skurri", "looking changes nothing")
    -- A font pack that loads after KART: unknown at the first refresh, right once the page opens.
    env.KART_Settings.fontName = "Late"
    KART.BtnFont.RefreshChoice()
    MEDIA.font.Late = "Fonts\\late.ttf"
    KART.MainFrame:Show()
    KART.ShowTab(1)
    KART.ShowTab(4)
    T.truthy(KART.BtnFont.text:GetText():find(": Late", 1, true), "the button names a font that came late")
    local styled, updateStyles = 0, KART.UpdateStyles
    KART.UpdateStyles = function() styled = styled + 1 end
    KART.WatchFonts()
    onRegistered("LibSharedMedia_Registered", "font", "Another")
    onRegistered("LibSharedMedia_Registered", "statusbar", "Late")
    KARTTEST.AdvanceTime(0.1)
    T.eq(styled, 0, "a font nobody chose changes nothing")
    onRegistered("LibSharedMedia_Registered", "font", "Late")
    KARTTEST.AdvanceTime(0.1)
    T.eq(styled, 1, "the chosen font is applied when its pack loads")
    KART.UpdateStyles = updateStyles
    -- Texts outside the shared registries follow the font through their module's style hook.
    KART.UI:ApplyStyle({ font = "Fonts\\late.ttf", menuSize = 11, contentSize = 20 })
    KART.UpdateStyles = KART.UpdateStyles or function() end
    -- KAUI was loaded without the library, so it answers from the same table here.
    function KART.UI:GetFontPath(name) return LSM:Fetch("font", name) end
    KART.CreateBuffCheckFrame()
    KART.UpdateBuffCheck()
    env.KART_Settings.contentFontSize = 20
    for _, module in ipairs(KART._modules) do
        if (module.name == "mainframe" or module.name == "buffcheck") then module.hooks.OnStyleUpdate() end
    end
    KART.UI.GetFontPath = nil
    T.eq(KART.FooterLinks[1].text:GetFont(), "Fonts\\late.ttf", "the footer links")
    T.eq(KART.BuffCheckFrame.hCons:GetFont(), "Fonts\\late.ttf", "the potion column's title")
    local font, size = KART.BuffCheckFrame.rows[1].consText:GetFont()
    T.eq(font, "Fonts\\late.ttf", "the potion column")
    T.eq(size, 14, "which stops at 14, or it would run into the next column")
    T.eq(Marked(KART.BtnCtHealthTexture), KART.L.CT_TEXTURE_SMOOTH, "the default texture is marked")
    env.KART_Settings.ct.healthTexture = "Blizzard"
    T.eq(Marked(KART.BtnCtHealthTexture), KART.L.CT_TEXTURE_SMOOTH, "also when it was picked by name")
    env.KART_Settings.ct.healthTexture = "Solid"
    T.eq(Marked(KART.BtnCtHealthTexture), "Solid", "another texture is marked by its name")
end)
