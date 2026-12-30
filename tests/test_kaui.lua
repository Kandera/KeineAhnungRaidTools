-- Covers ONLY the store-binding contract of CreateSettingsCheckbox and CreateSettingsSlider:
-- opts.store may be a plain table or a zero-argument resolver function, and either form must
-- be resolved fresh at handler time (click/drag), never captured once at widget-creation time.
-- That is the exact bug fixed by ResolveStore in Libs/KAUI-1.0/KAUI-1.0.lua ("restoring late
-- binding of the settings store") -- every checkbox/slider in the real addon is built at file
-- scope, before KART_Settings exists, so an early-bound store was nil forever.
-- This file does NOT cover layout, appearance, or anything else about these widgets -- per the
-- Task 4 brief, the toolkit is frames all the way down and that is verified in-game.
--
-- Uses its own namespace ("KAUITest") rather than "KART": namespaces persist for the whole
-- process, and this file must not leave state behind for a test file that runs after it.
local KAUI = LibStub("KAUI-1.0")
local ns = KAUI:NewNamespace("KAUITest")

-- CreateSettingsCheckbox: late-bound resolver function ----------------------------------------
-- Reproduces the failure: build the widget while the resolver returns nil (file scope, before
-- ADDON_LOADED), then let the resolver start returning a real table (what Core.lua's
-- ADDON_LOADED handler does), and confirm a click still lands in the right place.
do
    local liveStore -- nil at build time, on purpose
    local cb = ns:CreateSettingsCheckbox(UIParent, {
        store = function() return liveStore end,
        key = "enabled",
        y = 0,
    })
    liveStore = { enabled = false }
    cb:SetChecked(true)

    local onClick = cb:GetScript("OnClick")
    T.truthy(onClick, "checkbox registers an OnClick handler")
    onClick(cb)
    T.eq(liveStore.enabled, true,
        "checkbox: store resolver is read at click time, not frozen at creation (late binding)")
end

-- CreateSettingsCheckbox: plain table store -----------------------------------------------------
do
    local store = { enabled = false }
    local cb = ns:CreateSettingsCheckbox(UIParent, {
        store = store,
        key = "enabled",
        y = 0,
    })
    cb:SetChecked(true)

    local onClick = cb:GetScript("OnClick")
    onClick(cb)
    T.eq(store.enabled, true, "checkbox: a plain table store still works")
end

-- CreateSettingsSlider: late-bound resolver function --------------------------------------------
do
    local liveStore -- nil at build time, on purpose
    local s = ns:CreateSettingsSlider(UIParent, {
        store = function() return liveStore end,
        key = "amount",
        min = 0, max = 100, y = 0,
    })
    liveStore = { amount = 0 }

    local onValueChanged = s:GetScript("OnValueChanged")
    T.truthy(onValueChanged, "slider registers an OnValueChanged handler")
    onValueChanged(s, 42)
    T.eq(liveStore.amount, 42,
        "slider: store resolver is read at drag time, not frozen at creation (late binding)")
end

-- CreateSettingsSlider: plain table store -----------------------------------------------------
do
    local store = { amount = 0 }
    local s = ns:CreateSettingsSlider(UIParent, {
        store = store,
        key = "amount",
        min = 0, max = 100, y = 0,
    })

    local onValueChanged = s:GetScript("OnValueChanged")
    onValueChanged(s, 42)
    T.eq(store.amount, 42, "slider: a plain table store still works")
end

-- The number sits in a boxed EditBox to the right of the track, not above it as a label.
do
    local s = ns:CreateSettingsSlider(UIParent, {
        store = { amount = 0 },
        key = "amount",
        min = 0, max = 100, y = 0,
    })
    local point, rel, relPoint = s.valueText:GetPoint(1)
    T.eq(point, "LEFT", "slider value box anchors from the left")
    T.eq(rel, s, "to the slider track")
    T.eq(relPoint, "RIGHT", "on the track's right edge")
    T.eq(s:GetWidth(), 140, "the track is the slider width, not the box")
    T.eq(s:GetHeight(), 4, "the track stays a thin line")
    T.eq(s.valueText:GetWidth(), 44, "the number box is a compact field")
    T.eq(s.valueText:GetHeight(), 20, "and tall enough to type into")
    local _, _, hitTop, hitBottom = s:GetHitRectInsets()
    T.eq(hitTop, -10, "hit area extends above the 4px track")
    T.eq(hitBottom, -10, "and below it, matching the glow")
end

-- A choice button: the caption names the current value, the menu marks it, a pick stores it.
do
    local picked, list = "b", { { value = "a", text = "Alpha" }, { value = "b", text = "Beta" } }
    ns.localeTable = { PICK = "Pick", TAB_ONE = "One", TAB_TWO = "Two", TINT = "Tint" }
    local btn = ns:CreateChoiceButton(UIParent, {
        labelKey = "PICK",
        items = function() return list end,
        get = function() return picked end,
        set = function(v) picked = v end,
        emptyText = function() return "none" end,
    })
    T.eq(btn.text:GetText(), "Pick: Beta", "the caption names the value in force")
    btn:GetScript("OnClick")(btn)
    T.eq(KARTTEST.MenuEntry("Beta").IsSelected(), true, "the menu marks the value in force")
    T.eq(KARTTEST.MenuEntry("Alpha").IsSelected(), false, "and only that one")
    KARTTEST.ClickMenu("Alpha")
    T.eq(picked, "a", "a pick is stored")
    T.eq(btn.text:GetText(), "Pick: Alpha", "and shown")
    picked = "gone"
    ns:RefreshChoices()
    T.eq(btn.text:GetText(), "Pick: gone", "a value that left the list still shows")
    T.eq(KARTTEST.lastMenu.scrollHeight, nil, "a short list does not scroll")
    for i = 1, 30 do list[i] = { value = i, text = "Entry " .. i } end
    btn:GetScript("OnClick")(btn)
    T.truthy(KARTTEST.lastMenu.scrollHeight, "a long list scrolls instead of leaving the screen")
    wipe(list)
    btn:GetScript("OnClick")(btn)
    T.eq(KARTTEST.ClickMenu("none"), false, "an empty list says so with a greyed line")
    picked = nil
    btn.RefreshChoice()
    T.eq(btn.text:GetText(), "Pick", "without settings only the name stands there")

    -- Tabs: one panel at a time, and a widget on a closed one opens it.
    local seen
    local tabs = ns:CreateTabs({ host = UIParent, labelKeys = { "TAB_ONE", "TAB_TWO" },
        onShow = function(i) seen = i end })
    tabs.Show(1)
    T.eq(tabs.panels[1]:IsShown(), true, "the first panel shows")
    T.eq(tabs.panels[2]:IsShown(), false, "the second does not")
    T.eq(tabs.buttons[1].chipOn, true, "the open tab is marked")
    local label = tabs.panels[2]:CreateFontString()
    T.eq(tabs.Reveal(label), true, "a widget on a closed tab is found")
    T.eq(seen, 2, "and its tab opens")
    T.eq(tabs.buttons[1].chipOn, false, "the closed tab loses its mark")
    T.eq(tabs.Reveal(UIParent), false, "a widget off the tabs opens nothing")

    -- Colour buttons follow their source.
    local color = { r = 0.1, g = 0.2, b = 0.3 }
    local tint = ns:CreateColorButton(UIParent, "TINT", nil, function() return color end)
    local painted
    function tint.swatch:SetColorTexture(r, g, b) painted = { r, g, b } end
    ns:RefreshSwatches()
    T.eq(table.concat(painted, ","), "0.1,0.2,0.3", "the swatch shows the colour")

    -- A heading moves what hangs on the top edge.
    local card = ns:CreateCard(UIParent)
    card:SetSize(100, 50)
    local inner = CreateFrame("Frame", nil, card)
    inner:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -10)
    ns:AddCardHeading(card, "PICK")
    T.eq(select(5, inner:GetPoint(1)), -34, "the control makes room for the heading")
    T.eq(card:GetHeight(), 74, "and the card grows by the same")
    T.eq(card.heading:GetText(), "Pick", "the heading is there")
end

-- RegisterStaticPopup: the popup outranks the windows while it is ours ------------------------
-- Blizzard's popup frames sit at a fixed DIALOG stratum, so a consumer whose windows are set to
-- DIALOG or above buried its own confirm dialog behind the window that raised it (B8). The
-- registration now lifts the popup on show and restores it on hide, because those frames are
-- shared with every other addon.
local function FakePopup()
    local p = { strata = "DIALOG" }
    function p:GetFrameStrata() return self.strata end
    function p:SetFrameStrata(s) self.strata = s end
    return p
end

do
    ns:RegisterStaticPopup("KAUITEST_PLAIN", { text = "x" })
    local def = StaticPopupDialogs["KAUITEST_PLAIN"]
    T.truthy(def, "RegisterStaticPopup stores the definition under its name")
    T.eq(def.timeout, 0, "the shared modal defaults are applied")
    T.truthy(def.whileDead, "and usable while dead")
end

-- The frame must be left alone. Blizzard's popup frames are a shared pool, and an insecure write to
-- one of them taints it for the session -- the next Blizzard dialog handed that pooled frame then
-- has its protected calls refused and blames us. This shipped once and stopped players upgrading
-- items (see the comment on RegisterStaticPopup). A consumer's own handlers must reach the frame
-- untouched, so if a hook is ever reintroduced here, these assertions are what should stop it.
do
    local shown, hidden = false, false
    ns:RegisterStaticPopup("KAUITEST_HOOKED", {
        text = "x",
        OnShow = function() shown = true end,
        OnHide = function() hidden = true end,
    })
    local def = StaticPopupDialogs["KAUITEST_HOOKED"]

    local popup = FakePopup()
    def.OnShow(popup)
    T.truthy(shown, "the consumer's own OnShow runs")
    T.eq(popup.strata, "DIALOG", "and the popup frame's stratum was NOT written to")

    def.OnHide(popup)
    T.truthy(hidden, "the consumer's own OnHide runs")
    T.eq(popup.strata, "DIALOG", "and the frame is still untouched on hide")
    T.is_nil(popup.kauiPrevStrata, "no bookkeeping field is left on a Blizzard frame")
end

-- SetPixelBackdrop: a border is a whole physical pixel, whatever the UI scale ------------------
-- Every backdrop in the addon asks for a 1-unit border. That is one physical pixel only while the
-- UI scale matches the resolution. On the client that reported B23 the interface is scaled for
-- 1440 lines but rendered on 1080, one unit is 0.75 pixels, and WoW draws such a border in
-- patches. edgeSize is now derived from the frame's effective scale instead of hardcoded.
local function ApproxEq(actual, expected, msg)
    T.truthy(math.abs(actual - expected) < 1e-9,
        msg .. " (expected " .. expected .. ", got " .. tostring(actual) .. ")")
end

do
    KARTTEST.uiScale = 768 / 1080 -- what WoW picks itself: one unit is exactly one pixel
    local f = CreateFrame("Frame", nil, nil, "BackdropTemplate")
    ns:SetPixelBackdrop(f, { bgFile = "x", edgeFile = "y", edgeSize = 1 })
    ApproxEq(f:GetBackdrop().edgeSize, 1,
        "a scale matching the resolution leaves the border at exactly 1 unit -- nobody else changes")
end

do
    KARTTEST.uiScale = 768 / 1440 -- scaled for 1440p, rendered on 1080p: 0.75 pixels per unit
    local f = CreateFrame("Frame", nil, nil, "BackdropTemplate")
    ns:SetPixelBackdrop(f, { bgFile = "x", edgeFile = "y", edgeSize = 1 })
    ApproxEq(f:GetBackdrop().edgeSize, 4 / 3,
        "a 0.75-pixel unit widens the border to 4/3 units, which is one whole pixel (B23)")

    local thick = CreateFrame("Frame", nil, nil, "BackdropTemplate")
    ns:SetPixelBackdrop(thick, { bgFile = "x", edgeFile = "y", edgeSize = 2 })
    ApproxEq(thick:GetBackdrop().edgeSize, 8 / 3, "a 2-unit border scales the same way")
end

-- The frame's own scale counts too: the Loot Council windows carry one, set by their size slider.
do
    KARTTEST.uiScale = 768 / 1440
    local f = CreateFrame("Frame", nil, nil, "BackdropTemplate")
    f:SetScale(4 / 3) -- brings the effective scale back to pixel-perfect
    ns:SetPixelBackdrop(f, { bgFile = "x", edgeFile = "y", edgeSize = 1 })
    ApproxEq(f:GetBackdrop().edgeSize, 1,
        "a window whose own scale restores pixel-perfection needs no correction")
end

-- RefreshPixelBorders: recompute after a scale change, and keep the colors -----------------------
-- SetBackdrop drops the backdrop and border colors, so a refresh that only re-set the table would
-- leave every registered frame black. The scale slider calls this on every drag.
do
    KARTTEST.uiScale = 768 / 1080
    local f = CreateFrame("Frame", nil, nil, "BackdropTemplate")
    ns:SetPixelBackdrop(f, { bgFile = "x", edgeFile = "y", edgeSize = 1 })
    f:SetBackdropColor(0.1, 0.2, 0.3, 0.9)
    f:SetBackdropBorderColor(0.4, 0.5, 0.6, 1)

    f:SetScale(0.5)
    ns:RefreshPixelBorders()
    ApproxEq(f:GetBackdrop().edgeSize, 2, "a halved frame scale doubles the border in frame units")

    local r, g, b, a = f:GetBackdropColor()
    T.eq(r, 0.1, "refresh keeps the backdrop color")
    T.eq(a, 0.9, "refresh keeps the backdrop alpha")
    local er, eg, eb, ea = f:GetBackdropBorderColor()
    T.eq(er, 0.4, "refresh keeps the border color")
    T.eq(ea, 1, "refresh keeps the border alpha")
    T.truthy(g and b and eg and eb, "all four components survive the refresh")
end

-- A window rarely sits on whole pixels. A snapped 1px edge can round to nothing there, and one side
-- of the button has no border, so the border pieces do not snap.
do
    local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    f.RightEdge, f.TopLeftCorner = f:CreateTexture(), f:CreateTexture()
    f.Center = f:CreateTexture()
    ns:SetPixelBackdrop(f, { bgFile = "x", edgeFile = "y", edgeSize = 1 })
    for _, key in ipairs({ "RightEdge", "TopLeftCorner" }) do
        T.eq(f[key]:GetSnapToPixelGrid(), false, key .. " does not snap to the pixel grid")
        T.eq(f[key]:GetTexelSnappingBias(), 0, key .. " clears the texel bias")
    end
    T.is_nil(f.Center:GetSnapToPixelGrid(), "the fill keeps its default")
    f.RightEdge:SetSnapToPixelGrid(true)
    ns:RefreshPixelBorders()
    T.eq(f.RightEdge:GetSnapToPixelGrid(), false, "a refresh unsnaps the border again")
end

-- A 1px header line uses the same pixel size as a backdrop edge, and turns
-- texel snapping off. Refresh recomputes it, because PixelUtil runs once.
do
    local saved = KARTTEST.uiScale
    KARTTEST.uiScale = 768 / 1080
    local frame = CreateFrame("Frame", nil, UIParent)
    local line = ns:CreateHeaderLine(frame, -12)
    local r, g, b, a = line:GetColorTexture()
    local ar, ag, ab = ns:AccentColor()
    T.eq(table.concat({ r or -1, g or -1, b or -1, a or -1 }, " "), table.concat({ ar, ag, ab, 0.6 }, " "),
        "a window built later has its header line in the accent color at once")
    T.eq(line:GetSnapToPixelGrid(), false, "a header line does not snap to the pixel grid")
    T.eq(line:GetTexelSnappingBias(), 0, "a header line clears the texel bias")
    ApproxEq(line:GetHeight(), 1, "a matching scale keeps the header line at 1")
    KARTTEST.uiScale = 768 / 1440
    ns:RefreshPixelBorders()
    ApproxEq(line:GetHeight(), 4 / 3, "a 1440-on-1080 scale widens the header line to one pixel")
    KARTTEST.uiScale = saved
end

-- While one of our popups is up, OUR windows step below Blizzard's DIALOG stratum --------------
-- B8's original symptom: a consumer whose windows sit at or above DIALOG buries its own confirm
-- dialog behind the window that raised it, and the button looks like it did nothing. B8's fix
-- raised the popup and tainted a shared Blizzard frame (see above), so the movement now happens on
-- our side. What is assertable offline is exactly that: whether the frames we own actually move and
-- actually come back. Whether the result then RENDERS on top needs a client.
local popNS = KAUI:NewNamespace("KAUIPopupTest")

local function Windows(strataIndex)
    popNS.strata = strataIndex -- the field ApplyStyle sets from the consumer's saved setting
    local window, dialog = CreateFrame("Frame"), CreateFrame("Frame")
    popNS:RegisterStrataFrame(window)
    popNS:RegisterStrataFrame(dialog, true)
    return window, dialog
end

do
    local window, dialog = Windows(5) -- DIALOG: the setting that produces the burial
    T.eq(window:GetFrameStrata(), "DIALOG", "a window follows the configured stratum")
    T.eq(dialog:GetFrameStrata(), "FULLSCREEN", "and its dialogs sit one above it")

    popNS:RegisterStaticPopup("KAUIPOPUP_A", { text = "x" })
    local a = StaticPopupDialogs["KAUIPOPUP_A"]
    local frameA = FakePopup()

    a.OnShow(frameA)
    T.eq(window:GetFrameStrata(), "HIGH", "the window drops below DIALOG while a popup is up")
    T.eq(dialog:GetFrameStrata(), "HIGH", "and so does a window registered as a dialog")
    T.eq(frameA.strata, "DIALOG", "the popup frame itself is still never written to")

    -- A settings change while the popup is up must not undo the clamp: the strata slider and every
    -- profile switch call ApplyFrameStrata, and it would otherwise raise the windows back over the
    -- dialog the player is currently looking at.
    popNS:ApplyFrameStrata()
    T.eq(window:GetFrameStrata(), "HIGH", "re-applying the styles while a popup is up keeps the clamp")

    -- ...nor may a window built while the popup is up come back in front of it.
    local late = CreateFrame("Frame")
    popNS:RegisterStrataFrame(late)
    T.eq(late:GetFrameStrata(), "HIGH", "a window created while a popup is up is clamped too")

    a.OnHide(frameA)
    T.eq(window:GetFrameStrata(), "DIALOG", "the configured stratum is restored on hide")
    T.eq(dialog:GetFrameStrata(), "FULLSCREEN", "for dialogs as well")
    T.eq(late:GetFrameStrata(), "DIALOG", "including the one built while the popup was up")
end

-- Windows maxed out: GetDialogStrata answers TOOLTIP, which is not in the ordered list at all -----
do
    local window, dialog = Windows(7) -- FULLSCREEN_DIALOG
    T.eq(dialog:GetFrameStrata(), "TOOLTIP", "a maxed-out window's dialogs land on TOOLTIP")

    local a = StaticPopupDialogs["KAUIPOPUP_A"]
    local frameA = FakePopup()
    a.OnShow(frameA)
    T.eq(window:GetFrameStrata(), "HIGH", "FULLSCREEN_DIALOG comes down")
    T.eq(dialog:GetFrameStrata(), "HIGH", "and so does TOOLTIP, which the list does not contain")
    a.OnHide(frameA)
    T.eq(dialog:GetFrameStrata(), "TOOLTIP", "and goes back up afterwards")
end

-- Two popups at once, and the same popup shown twice --------------------------------------------
do
    local window = Windows(5)
    popNS:RegisterStaticPopup("KAUIPOPUP_B", { text = "x" })
    local a, b = StaticPopupDialogs["KAUIPOPUP_A"], StaticPopupDialogs["KAUIPOPUP_B"]
    local frameA, frameB = FakePopup(), FakePopup()

    a.OnShow(frameA)
    b.OnShow(frameB)
    b.OnHide(frameB)
    T.eq(window:GetFrameStrata(), "HIGH", "closing one popup while another is up keeps the windows down")
    a.OnHide(frameA)
    T.eq(window:GetFrameStrata(), "DIALOG", "and the last one closing puts them back")

    -- StaticPopup_Show on a dialog that is already up reuses the same frame and fires OnShow again
    -- with no OnHide in between. A counted implementation would be left one too high here and the
    -- windows would stay lowered for the rest of the session.
    a.OnShow(frameA)
    a.OnShow(frameA)
    a.OnHide(frameA)
    T.eq(window:GetFrameStrata(), "DIALOG",
        "showing the same popup twice still releases on a single hide")
end

-- A consumer that keeps strata frames outside this namespace subscribes instead -------------------
-- KART's Loot Council windows are exactly that: their own list, their own stratum setting, so they
-- stay separable. Without the callback they would be the ONLY windows left covering the dialog.
do
    Windows(5)
    local seen = {}
    popNS:RegisterPopupYielder(function(yielding) seen[#seen + 1] = yielding end)

    local a = StaticPopupDialogs["KAUIPOPUP_A"]
    local frameA = FakePopup()
    a.OnShow(frameA)
    a.OnHide(frameA)
    T.eq(#seen, 2, "the yielder is told on the way in and on the way out")
    T.eq(seen[1], true, "step aside")
    T.eq(seen[2], false, "and come back")
end

KARTTEST.uiScale = 768 / 1080 -- leave the scale as found, for whatever file runs next

-- CreateTabButton: optional module ON/OFF chip on the right ------------------------------------
do
    local b = ns:CreateTabButton(UIParent, "Raidlead", { moduleChip = true })
    T.truthy(b.chip, "module tab gets a chip")
    T.eq(b.chip:GetText(), "OFF", "chip starts off")
    b:SetModuleChipOn(true)
    T.eq(b.chip:GetText(), "ON", "chip shows on")
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", accent = { 1, 0.2, 0.2 } })
    local cr, cg, cb = b.chip:GetTextColor()
    T.eq(cr, 1, "an ON chip follows a new accent red")
    T.eq(cg, 0.2, "green channel matches the accent")
    T.eq(cb, 0.2, "blue channel matches the accent")
    b:SetModuleChipOn(false)
    T.eq(b.chip:GetText(), "OFF", "chip shows off again")
    b:SetChipText("KART", true)
    T.eq(b.chip:GetText(), "KART", "a chip can show a word")
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", accent = { 0.2, 0.8, 0.3 } })
    T.eq(b.chip:GetText(), "KART", "a restyle keeps the word")
    local wr, wg, wb = b.chip:GetTextColor()
    T.eq(wr, 0.2, "an accent word follows the new red")
    T.eq(wg, 0.8, "an accent word follows the new green")
    T.eq(wb, 0.3, "an accent word follows the new blue")
    b:SetChipText("OFF", false)
    T.eq(b.chip:GetText(), "OFF", "a chip can show off without the ON word")
    local gr = b.chip:GetTextColor()
    T.eq(gr, 0.45, "an off word stays gray")
    b:SetModuleChipOn(true)
    T.eq(b.chip:GetText(), "ON", "the module setter still writes ON")
end

do
    local plain = ns:CreateTabButton(UIParent, "Settings")
    T.is_nil(plain.chip, "non-module tabs have no chip")
end

do
    local b = ns:CreateTabButton(UIParent, "Automation", { icon = "Interface\\Buttons\\WHITE8X8" })
    T.truthy(b.icon, "a tab can carry a glyph")
end

-- Unnamed ScrollFrame: GetName() is nil. The helper must not concatenate that (changelog popup).
do
    local sf = CreateFrame("ScrollFrame", nil, UIParent)
    sf.ScrollBar = CreateFrame("Slider", "KAUITestUnnamedScrollBar", sf)
    local ok, err = pcall(function() ns:StripScrollbarTextures(sf) end)
    T.truthy(ok, "StripScrollbarTextures survives an unnamed scroll frame: " .. tostring(err))
end

-- Late-created thumbs (changelog popup) must pick up the current accent, not stay white.
do
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", accent = { 0.2, 0.6, 1.0 } })
    local tex = UIParent:CreateTexture()
    ns:RegisterAccentTexture(tex, 0.6)
    local r, g, b, a = tex:GetColorTexture()
    T.eq(r, 0.2, "RegisterAccentTexture paints the current accent immediately")
    T.eq(g, 0.6, "green channel matches")
    T.eq(b, 1.0, "blue channel matches")
    T.eq(a, 0.6, "and keeps the requested alpha")
end

-- A widget registered after ApplyStyle takes that size at once. The council
-- windows are built on first open, which is after the startup style pass.
do
    ns:ApplyStyle({
        font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
        accent = { 0.2, 0.6, 1.0 },
    })
    local label = UIParent:CreateFontString(nil, nil, "GameFontHighlight")
    label:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
    ns:RegisterButtonText(label)
    T.eq(label:GetStringHeight(), 22, "a button label takes the menu size when it registers")
    local eb = CreateFrame("EditBox", nil, UIParent)
    eb:SetFont("Fonts\\FRIZQT__.TTF", 11, "")
    ns:RegisterEditBox(eb)
    local _, editSize = eb:GetFont()
    T.eq(editSize, 20, "an edit box takes the content size when it registers")
    local r, g, b = eb:GetTextColor()
    T.eq(r, 1, "a registered edit box is white")
    T.eq(g, 1, "a registered edit box stays white")
    T.eq(b, 1, "a registered edit box stays white")
    ns:ApplyStyle({
        font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 12,
        accent = { 0.2, 0.6, 1.0 },
    })
end

do
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", accent = { 0.2, 0.6, 1.0 } })
    local btn = ns:CreateHeaderIconButton(UIParent, "–", function() end)
    btn.tooltipText = "Restore"
    btn:GetScript("OnEnter")(btn)
    local owner = GameTooltip:GetOwner()
    T.eq(owner, btn, "a header icon shows its tooltip")
    T.eq(GameTooltip:GetText(), "Restore", "the tooltip is the button's text")
    T.eq(GameTooltip:IsShown(), true, "the tooltip is shown")
    local tr, tg, tb = btn.text:GetTextColor()
    T.eq(tr, 0.2, "the glyph still takes the accent on enter")
    T.eq(tg, 0.6, "the glyph green follows the accent")
    T.eq(tb, 1.0, "the glyph blue follows the accent")
    btn:GetScript("OnLeave")(btn)
    T.eq(GameTooltip:IsShown(), false, "leaving the header icon hides the tooltip")
end

-- EditBox backdrops clip their bottom edge; the factory keeps the border on a sibling chrome frame.
do
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = 12, contentSize = 11, accent = { 0.2, 0.6, 1 } })
    local eb = ns:CreateStyledEditBox(UIParent, "KAUITestStyledEB")
    T.truthy(eb.kartChrome, "styled edit box paints its border on a chrome frame")
    eb:SetSize(100, 28)
    T.eq(eb:GetWidth(), 100, "SetSize still sizes the edit box itself")
    eb:GetScript("OnEditFocusGained")(eb)
    local r, g, b = eb.kartChrome:GetBackdropBorderColor()
    T.eq(r, 0.2, "focus colors the chrome, not a clipped EditBox backdrop")
    T.eq(g, 0.6, "green channel matches")
    T.eq(b, 1, "blue channel matches")
    eb:GetScript("OnEditFocusLost")(eb)
    local r2 = select(1, eb.kartChrome:GetBackdropBorderColor())
    T.eq(r2, 0.15, "lost focus restores the resting border")
end

-- ON/OFF pill contrast: the track uses full accent when checked, a visible gray when not.
do
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = 12, contentSize = 11, accent = { 0.1, 0.5, 0.9 } })
    local cb = ns:CreateSettingsCheckbox(UIParent, {
        store = { on = false },
        key = "on",
        y = 0,
        label = "On",
    })
    cb:SetChecked(false)
    local r, _, _, a = cb:GetBackdropColor()
    T.eq(r, 0.22, "off track is a visible gray, not black")
    T.eq(a, 0.95, "off track is nearly opaque")
    cb:SetChecked(true)
    local g, b
    r, g, b, a = cb:GetBackdropColor()
    T.eq(r, 0.1, "on track uses the accent red")
    T.eq(g, 0.5, "on track uses the accent green")
    T.eq(b, 0.9, "on track uses the accent blue")
    T.eq(a, 0.95, "on track is nearly opaque")
end

-- ApplyPopupChrome: one title / accent line / close for every popup ---------------------------
-- Changelog, the owed reminder, the Co-Tank flyout and the buff checker each built these
-- three pieces by hand, at different offsets. The factory owns the offsets; callers pass a
-- title and an optional onClose.
do
    local ok = pcall(function() ns:ApplyPopupChrome(CreateFrame("Frame", nil, UIParent), {}) end)
    T.eq(ok, false, "ApplyPopupChrome refuses a missing title")
end

do
    local f = CreateFrame("Frame", nil, UIParent)
    ns:ApplyPopupChrome(f, { title = "Changelog" })
    T.eq(f.title:GetText(), "Changelog", "chrome writes the title")
    local p, _, _, x, y = f.title:GetPoint(1)
    T.eq(p, "TOPLEFT", "title sits top-left, not mixed per window")
    T.eq(x, 16, "title x is the shared chrome constant")
    T.eq(y, -12, "title y is the shared chrome constant")
    T.truthy(f.headerLine, "chrome draws the accent line")
    T.truthy(f.closeBtn, "chrome adds a close button")
    local cp, _, _, cx, cy = f.closeBtn:GetPoint(1)
    T.eq(cp, "TOPRIGHT", "close sits top-right")
    T.eq(cx, -8, "close x is the shared chrome constant")
    T.eq(cy, -8, "close y is the shared chrome constant")
end

do
    local f = CreateFrame("Frame", nil, UIParent)
    ns:ApplyPopupChrome(f, { title = "A" })
    local title, line, close = f.title, f.headerLine, f.closeBtn
    ns:ApplyPopupChrome(f, { title = "B" })
    T.eq(f.title, title, "a second call reuses the title")
    T.eq(f.headerLine, line, "and the line")
    T.eq(f.closeBtn, close, "and the close button")
    T.eq(f.title:GetText(), "B", "and updates the title text")
end

-- CreateScrollArea: accent thumb inside the track, hidden once the content fits.
do
    ns:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", accent = { 0.2, 0.5, 0.9 } })
    local scroll, child, thumb = ns:CreateScrollArea(UIParent, nil, { alpha = 0.6 })
    scroll:SetSize(200, 100)
    scroll:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    local r, g, b, a = thumb:GetColorTexture()
    T.eq(r, 0.2, "the scroll thumb takes the accent red")
    T.eq(g, 0.5, "the scroll thumb takes the accent green")
    T.eq(b, 0.9, "the scroll thumb takes the accent blue")
    T.eq(a, 0.6, "the scroll thumb keeps the given alpha")
    scroll:UpdateScrollVisibility(80)
    T.eq(scroll.track:IsShown(), false, "a short list hides the track")
    T.eq(child:GetHeight(), 80, "the child follows the content height")
    scroll:UpdateScrollVisibility(240)
    T.eq(scroll.track:IsShown(), true, "a tall list shows the track")
    T.eq(child:GetHeight(), 240, "the child grows with the content")
    T.eq(child:GetWidth(), 200, "the child follows the scroll width")
    T.eq(thumb:GetLeft() >= scroll:GetLeft() - 0.5, true, "the thumb stays inside the scroll")
    T.eq(thumb:GetRight() <= scroll:GetRight() + 0.5, true, "the thumb stays inside the scroll")
    T.eq(thumb:GetTop() <= scroll:GetTop() + 0.5, true, "the thumb stays below the scroll top")
    T.eq(thumb:GetBottom() >= scroll:GetBottom() - 0.5, true, "the thumb stays above the scroll bottom")
    local wheel = scroll:GetScript("OnMouseWheel")
    T.eq(type(wheel), "function", "the scroll area listens for the wheel")
    wheel(scroll, -1)
    T.eq(scroll:GetVerticalScroll(), 36, "wheel down moves the list by one step")
    local _, _, _, _, thumbY = thumb:GetPoint(1)
    T.eq(type(thumbY) == "number" and thumbY < -4, true, "the thumb follows the scroll")
    T.eq(thumb:GetBottom() >= scroll:GetBottom() - 0.5, true, "a moved thumb stays inside the scroll")
    wheel(scroll, 1)
    T.eq(scroll:GetVerticalScroll(), 0, "wheel up stops at the top")
    function scroll:GetVerticalScrollRange() return 0 end
    wheel(scroll, -1)
    T.eq(scroll:GetVerticalScroll(), 36, "a stale scroll range does not pin the wheel")
end

-- Dragging the thumb moves the scroll by the same fraction of the range.
do
    local scroll, _, thumb = ns:CreateScrollArea(UIParent, nil)
    scroll:SetSize(200, 100)
    scroll:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    scroll:UpdateScrollVisibility(240)
    local grip = scroll.thumbGrip
    T.eq(type(grip), "table", "the thumb has a drag grip")
    T.eq(thumb:GetLeft() ~= nil, true, "the thumb is on screen")
    local scale = scroll:GetEffectiveScale()
    local top = thumb:GetTop()
    KARTTEST.cursorX = (thumb:GetLeft() or 0) * scale
    KARTTEST.cursorY = top * scale
    grip:GetScript("OnMouseDown")(grip)
    grip:GetScript("OnDragStart")(grip)
    local drawn = thumb:GetHeight()
    local travel = (scroll:GetHeight() - 8) - drawn
    local dest = top - travel / 2
    KARTTEST.cursorY = dest * scale
    grip:GetScript("OnUpdate")(grip)
    local range = 140
    T.eq(math.abs(scroll:GetVerticalScroll() - range / 2) < 1, true,
        "dragging the thumb halfway scrolls halfway")
    dest = top - travel
    KARTTEST.cursorY = dest * scale
    grip:GetScript("OnUpdate")(grip)
    T.eq(math.abs(scroll:GetVerticalScroll() - range) < 1, true,
        "dragging the thumb to the end scrolls to the end")
    grip:GetScript("OnDragStop")(grip)
    T.eq(grip:GetScript("OnUpdate"), nil, "the drag releases the thumb")
end

-- A click in the middle of the thumb must not jump the list when the
-- pointer has not moved. grab is the offset from that click to the top.
do
    local scroll, _, thumb = ns:CreateScrollArea(UIParent, nil)
    scroll:SetSize(200, 100)
    scroll:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    scroll:UpdateScrollVisibility(240)
    scroll:SetVerticalScroll(70)
    scroll:UpdateScrollVisibility(240)
    local grip = scroll.thumbGrip
    local before = scroll:GetVerticalScroll()
    local scale = scroll:GetEffectiveScale()
    local mid = thumb:GetTop() - (thumb:GetHeight() / 2)
    KARTTEST.cursorX = (thumb:GetLeft() or 0) * scale
    KARTTEST.cursorY = mid * scale
    grip:GetScript("OnMouseDown")(grip)
    grip:GetScript("OnDragStart")(grip)
    grip:GetScript("OnUpdate")(grip)
    T.eq(math.abs(scroll:GetVerticalScroll() - before) < 1, true,
        "a still thumb keeps the scroll")
    grip:GetScript("OnDragStop")(grip)
end

-- Hiding the window mid-drag has to drop OnUpdate. Showing it again and
-- moving the cursor must not keep scrolling.
do
    local host = CreateFrame("Frame", nil, UIParent)
    host:SetSize(220, 140)
    host:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    local scroll, _, thumb = ns:CreateScrollArea(host, nil)
    scroll:SetSize(200, 100)
    scroll:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
    scroll:UpdateScrollVisibility(240)
    local grip = scroll.thumbGrip
    local scale = scroll:GetEffectiveScale()
    local top = thumb:GetTop()
    KARTTEST.cursorX = (thumb:GetLeft() or 0) * scale
    KARTTEST.cursorY = top * scale
    grip:GetScript("OnMouseDown")(grip)
    grip:GetScript("OnDragStart")(grip)
    local before = scroll:GetVerticalScroll()
    host:Hide()
    host:Show()
    KARTTEST.cursorY = (top - 80) * scale
    local still = grip:GetScript("OnUpdate")
    if still then still(grip) end
    T.eq(grip:GetScript("OnUpdate"), nil, "hiding the window releases the thumb")
    T.eq(math.abs(scroll:GetVerticalScroll() - before) < 1, true,
        "showing the window does not keep scrolling")
end

-- A thumb drag whose OnDragStop never arrives ends when the left button is up.
do
    local scroll = ns:CreateScrollArea(UIParent, nil)
    scroll:SetSize(200, 100)
    scroll:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    scroll:UpdateScrollVisibility(240)
    local grip = scroll.thumbGrip
    local scale = scroll:GetEffectiveScale()
    local top = grip:GetTop() or 0
    KARTTEST.cursorX = (grip:GetLeft() or 0) * scale
    KARTTEST.cursorY = top * scale
    grip:GetScript("OnMouseDown")(grip)
    grip:GetScript("OnDragStart")(grip)
    local prev = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function(button) return button ~= "LeftButton" end
    local tick = grip:GetScript("OnUpdate")
    T.eq(type(tick), "function", "the thumb drag has an update")
    if tick then tick(grip) end
    T.eq(grip:GetScript("OnUpdate"), nil, "a released button ends the thumb drag")
    _G.IsMouseButtonDown = prev
end

-- The same brake on a window: OnUpdate runs OnDragStop once the button is up.
do
    local frame = CreateFrame("Frame", nil, UIParent)
    local stops = 0
    frame:SetScript("OnDragStop", function() stops = stops + 1 end)
    local prev = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return true end
    ns:WatchDrag(frame)
    local tick = frame:GetScript("OnUpdate")
    T.eq(type(tick), "function", "a watched drag has an update")
    if tick then tick(frame) end
    T.eq(stops, 0, "a held button keeps the drag")
    _G.IsMouseButtonDown = function() return false end
    tick = frame:GetScript("OnUpdate")
    if tick then tick(frame) end
    T.eq(stops, 1, "a released button runs OnDragStop")
    T.eq(frame:GetScript("OnUpdate"), nil, "the watch ends with the drag")
    _G.IsMouseButtonDown = prev
end

-- The drag's own OnUpdate runs under the watch and ends with it.
do
    local frame = CreateFrame("Frame", nil, UIParent)
    local painted, lastElapsed = 0, nil
    frame:SetScript("OnUpdate", function(_, elapsed)
        painted = painted + 1
        lastElapsed = elapsed
    end)
    local prev = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return true end
    ns:WatchDrag(frame)
    frame:GetScript("OnUpdate")(frame, 0.25)
    T.eq(painted, 1, "the drag's own update still runs under the watch")
    T.eq(lastElapsed, 0.25, "the drag's own update gets the elapsed time")
    ns:EndDragWatch(frame)
    T.eq(frame:GetScript("OnUpdate"), nil, "the drag's own update ends with the watch")
    _G.IsMouseButtonDown = prev
end

-- A hide mid-drag ends the watch without a stop. The next show runs none.
do
    local frame = CreateFrame("Frame", nil, UIParent)
    local stops = 0
    frame:SetScript("OnDragStop", function() stops = stops + 1 end)
    local prev = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return true end
    ns:WatchDrag(frame)
    frame:Hide()
    _G.IsMouseButtonDown = function() return false end
    frame:Show()
    local tick = frame:GetScript("OnUpdate")
    if tick then tick(frame, 0) end
    T.eq(tick, nil, "a hide ends the drag watch")
    T.eq(stops, 0, "a hide runs no stop, now or after the show")
    _G.IsMouseButtonDown = prev
end

-- A hide mid-drag stops the move, on the mover when a handle is watched. A
-- hide with no drag stops nothing.
do
    local prev = _G.IsMouseButtonDown
    _G.IsMouseButtonDown = function() return true end
    local frame = CreateFrame("Frame", nil, UIParent)
    local halts = 0
    frame.StopMovingOrSizing = function() halts = halts + 1 end
    ns:WatchDrag(frame)
    frame:Hide()
    T.eq(halts, 1, "a hide mid-drag stops the move")
    frame:Show()
    frame:Hide()
    T.eq(halts, 1, "a hide with no drag stops nothing")
    local window = CreateFrame("Frame", nil, UIParent)
    local handle = CreateFrame("Frame", nil, window)
    local windowHalts, handleHalts = 0, 0
    window.StopMovingOrSizing = function() windowHalts = windowHalts + 1 end
    handle.StopMovingOrSizing = function() handleHalts = handleHalts + 1 end
    ns:WatchDrag(handle, nil, window)
    window:Hide()
    T.eq(windowHalts, 1, "a hide stops the window a handle moves")
    T.eq(handleHalts, 0, "a hide does not stop the handle itself")
    _G.IsMouseButtonDown = prev
end

-- Parent hide/show reaches shown children and leaves their shown flag alone.
-- A hidden child, and a child whose parent is already hidden, stay quiet.
do
    local host = CreateFrame("Frame", nil, UIParent)
    local child = CreateFrame("Frame", nil, host)
    local quiet = CreateFrame("Frame", nil, host)
    quiet:Hide()
    local hides, shows, quietHides, quietShows = 0, 0, 0, 0
    child:SetScript("OnHide", function() hides = hides + 1 end)
    child:SetScript("OnShow", function() shows = shows + 1 end)
    quiet:SetScript("OnHide", function() quietHides = quietHides + 1 end)
    quiet:SetScript("OnShow", function() quietShows = quietShows + 1 end)
    host:Hide()
    T.eq(hides, 1, "hiding a parent tells a shown child")
    T.eq(child:IsShown(), true, "a parent hide leaves the child shown")
    T.eq(quietHides, 0, "a parent hide skips a child that is already hidden")
    local late = CreateFrame("Frame", nil, host)
    local lateHides, lateShows = 0, 0
    late:SetScript("OnHide", function() lateHides = lateHides + 1 end)
    late:SetScript("OnShow", function() lateShows = lateShows + 1 end)
    late:Hide()
    T.eq(lateHides, 0, "hiding a child of a hidden parent does not run OnHide")
    late:Show()
    T.eq(lateShows, 0, "showing a child of a hidden parent waits for the parent")
    host:Show()
    T.eq(shows, 1, "showing a parent tells a shown child")
    T.eq(lateShows, 1, "showing a parent tells a child that was shown while hidden")
    T.eq(quietShows, 0, "showing a parent skips a hidden child")
    T.eq(child:IsShown(), true, "the child stays shown after the parent returns")
end

do
    local f = CreateFrame("Frame", nil, UIParent)
    f:Show()
    ns:ApplyPopupChrome(f, { title = "X" })
    f.closeBtn:GetScript("OnClick")(f.closeBtn)
    T.eq(f:IsShown(), false, "close hides the frame when onClose is omitted")
end

do
    local closed = false
    local f = CreateFrame("Frame", nil, UIParent)
    ns:ApplyPopupChrome(f, { title = "X", onClose = function() closed = true end })
    f.closeBtn:GetScript("OnClick")(f.closeBtn)
    T.eq(closed, true, "close runs the caller-supplied onClose")
end
