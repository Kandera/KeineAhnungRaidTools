-- KAUI-1.0: the shared widget toolkit. The only one of the KA libraries with per-consumer
-- state -- the widget registries that ApplyStyle walks. That state is held per namespace, so
-- two addons sharing this library each restyle only their own widgets and each fire only
-- their own locale refreshers.
local MAJOR, MINOR = "KAUI-1.0", 21
local KAUI = LibStub:NewLibrary(MAJOR, MINOR)
if not KAUI then return end

local LSM = LibStub("LibSharedMedia-3.0", true)
local KAUtil = LibStub("KAUtil-1.0")

KAUI.namespaces = KAUI.namespaces or {}

-- Persisted on the library table (like KAUI.namespaces) rather than as a plain file-local: an
-- existing namespace's metatable keeps pointing at this same table across a library upgrade, so
-- a v2 method added here reaches namespaces created back under v1. A fresh file-local would
-- leave any already-created namespace permanently stuck on the method set frozen at its own
-- creation, since setmetatable captured that local's identity at NewNamespace time, not "whatever
-- nsProto currently means."
KAUI.nsProto = KAUI.nsProto or {}
local nsProto = KAUI.nsProto
local nsMeta = { __index = nsProto }

-- Every registry is an array, never a hash: BuildSearchIndex walks the labels in insertion
-- order and that order decides how search results are sorted.
local REGISTRIES = {
    "labels", "editBoxes", "buttonTexts", "closeButtonTexts",
    "sliderThumbs", "checkVisuals", "accentLines", "accentTextures",
    "tabButtons", "toggleCheckboxes", "localeRefreshers", "localeBindings",
    "strataFrames", "strataDialogFrames", "pixelBackdrops", "pixelLines", "popupYielders",
}

function KAUI:NewNamespace(name)
    assert(type(name) == "string" and name ~= "", "KAUI: namespace name must be a non-empty string")
    if self.namespaces[name] then return self.namespaces[name] end
    local ns = setmetatable({ name = name, accent = { 1, 1, 1 }, background = { 0.1, 0.1, 0.1 } }, nsMeta)
    for _, key in ipairs(REGISTRIES) do ns[key] = {} end
    self.namespaces[name] = ns
    return ns
end

-- Every registration method has the same shape: append and return the item so a call site can
-- wrap a creation expression. Accent textures are the one exception (they carry an alpha) and
-- get their own function below.
local function appender(registry)
    return function(ns, item)
        if not item then return item end
        ns[registry][#ns[registry] + 1] = item
        return item
    end
end

-- Labels are the one registry whose members are routinely created after the consumer's last
-- ApplyStyle -- pooled table rows, lazily built panels -- and those kept Blizzard's default font
-- indefinitely, because registration alone only makes a widget eligible for the NEXT restyle
-- (B2: the loot-history rows never followed the font setting at all). Registering now also styles,
-- when a style has been applied at all; before the first ApplyStyle there is nothing to apply and
-- the normal pass covers them.
local registerLabel = appender("labels")
function nsProto:RegisterLabel(fs, labelKey)
    registerLabel(self, fs)
    if fs and self.lastFont then fs:SetFont(self.lastFont, self.lastContentSize, "") end
    if labelKey then self:BindLocale(fs, labelKey) end
    return fs
end
-- Same contract as RegisterLabel: a button or an edit box created after the
-- first ApplyStyle (the council windows open later) takes the current size
-- immediately. Button labels follow menuSize. Edit boxes follow contentSize.
local registerEditBox = appender("editBoxes")
function nsProto:RegisterEditBox(eb)
    registerEditBox(self, eb)
    if eb and self.lastFont then
        eb:SetFont(self.lastFont, self.lastContentSize or 12, "")
        if eb.SetTextColor then eb:SetTextColor(1, 1, 1) end
    end
    return eb
end

local registerButtonText = appender("buttonTexts")
function nsProto:RegisterButtonText(fs)
    registerButtonText(self, fs)
    if fs and self.lastFont then
        fs:SetFont(self.lastFont, self.lastMenuSize or 11, "")
    end
    return fs
end
nsProto.RegisterCloseButtonText = appender("closeButtonTexts")
nsProto.RegisterSliderThumb     = appender("sliderThumbs")
nsProto.RegisterCheckVisual     = appender("checkVisuals")
-- Same contract as RegisterLabel: a window built later has its line at once.
local registerAccentLine = appender("accentLines")
function nsProto:RegisterAccentLine(line)
    registerAccentLine(self, line)
    local r, g, b = self:AccentColor()
    line:SetColorTexture(r, g, b, 0.6)
end
nsProto.RegisterTabButton       = appender("tabButtons")
nsProto.RegisterToggleCheckbox  = appender("toggleCheckboxes")

-- Section titles that must stay larger than content labels. RegisterLabel would shrink them to
-- contentSize on every ApplyStyle; headings follow menuSize plus a fixed step instead.
local HEADING_EXTRA = 8
function nsProto:RegisterHeading(fs, labelKey)
    if not fs then return fs end
    self.headings = self.headings or {}
    self.headings[#self.headings + 1] = fs
    if self.lastFont then
        fs:SetFont(self.lastFont, (self.lastMenuSize or 11) + HEADING_EXTRA, "")
        if fs.SetTextColor then fs:SetTextColor(1, 1, 1) end
    end
    if labelKey then self:BindLocale(fs, labelKey) end
    return fs
end

-- Accent textures carry their own alpha, so they are stored as { texture, alpha } pairs.
-- Replaces five hand-written lines in the consumer's UpdateStyles, one per scroll thumb, each
-- of which had to be remembered when a new scrollbar was added.
function nsProto:RegisterAccentTexture(tex, alpha)
    if not tex then return tex end
    alpha = alpha or 0.6
    self.accentTextures[#self.accentTextures + 1] = { tex, alpha }
    -- Same "style on register" contract as RegisterLabel: a popup built after the first
    -- ApplyStyle (changelog, lazily created windows) would otherwise keep a white WHITE8X8
    -- thumb until the next settings restyle.
    local r, g, b = self:AccentColor()
    tex:SetColorTexture(r, g, b, alpha)
    return tex
end

function nsProto:GetLabels() return self.labels end

function nsProto:RegisterLocaleRefresher(fn)
    self.localeRefreshers[#self.localeRefreshers + 1] = fn
end

-- localeTable is the consumer's string table, or a function that returns it. The table itself
-- stays one object, but a function still reads the current one when a test replaces it.
function nsProto:LocaleString(key)
    local t = self.localeTable
    if type(t) == "function" then t = t() end
    if not t or not key then return nil end
    return t[key]
end

-- Remember a widget whose caption is a locale key. ApplyLocaleRefreshers paints these before the
-- hand-written refreshers, so a composed label (menu value, font name, forever branch) can
-- overwrite the static text in the same pass.
-- A slider's caption is widget.title. A button or checkbox uses widget.text. A bare font string
-- has SetText and neither of those.
function nsProto:BindLocale(widget, labelKey, tooltipKey)
    if not widget then return widget end
    if labelKey then widget.labelKey = labelKey end
    if tooltipKey then widget.tooltipKey = tooltipKey end
    self.localeBindings = self.localeBindings or {}
    self.localeBindings[#self.localeBindings + 1] = widget
    self:ApplyLocaleBinding(widget)
    return widget
end

function nsProto:ApplyLocaleBinding(widget)
    if not widget then return end
    local text = widget.labelKey and self:LocaleString(widget.labelKey)
    if text then
        if widget.title and widget.title.SetText and not widget.text then
            widget.title:SetText(text)
        elseif widget.text and widget.text.SetText then
            widget.text:SetText(text)
        elseif widget.SetText then
            widget:SetText(text)
        end
    end
    if widget.tooltipKey then
        widget.tooltipText = self:LocaleString(widget.tooltipKey)
    end
end

function nsProto:ApplyLocaleRefreshers()
    local bound = self.localeBindings
    if bound then
        for i = 1, #bound do
            self:ApplyLocaleBinding(bound[i])
        end
    end
    for _, fn in ipairs(self.localeRefreshers) do fn() end
    self:RefreshChoices()
end

function nsProto:LocaleButton(parent, labelKey, tooltipKey)
    local b = self:CreateModernButton(parent, self:LocaleString(labelKey) or "", tooltipKey and self:LocaleString(tooltipKey))
    return self:BindLocale(b, labelKey, tooltipKey)
end

-- Ordered list of WoW frame strata a registered window may sit on. All of a consumer's main
-- windows share one configurable stratum (an index into this list, supplied to ApplyStyle's
-- `strata` field) so users can decide whether other UI may cover the addon or not. Transient
-- popups (confirm dialogs etc.) always sit one stratum above the windows so they can't get
-- buried under them.
-- Kept in sync by hand with an identical copy of this list a consumer's own Utils.lua keeps,
-- which drives that consumer's settings slider (range + index-to-name display) since this list
-- is intentionally not exported. If the two ever diverge, the slider names one stratum while
-- this applies another for the same saved index -- check the consumer's copy before changing
-- this list.
local STRATA_ORDER = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG" }
-- HIGH; used before the consumer's first ApplyStyle call has set self.strata. Mirrors
-- Defaults.frameStrata = 4 in this addon's own Utils.lua -- the same "check the consumer's copy
-- before changing this" caveat as STRATA_ORDER above applies here too.
local DEFAULT_STRATA_INDEX = 4

-- Blizzard's StaticPopup frames sit at DIALOG and may not be moved off it -- moving one taints it
-- for the session and breaks unrelated Blizzard dialogs, which is the whole story of B8/B55 (see
-- RegisterStaticPopup). So a consumer whose windows are configured at DIALOG or above buries its own
-- confirm dialog behind the window that raised it, and the button looks like it did nothing.
--
-- The frames that CAN be moved are ours. While one of our popups is up, every frame whose stratum
-- this namespace owns is clamped to the stratum directly below DIALOG, and put back afterwards.
-- Nothing of Blizzard's is touched, so nothing is tainted.
local POPUP_CEILING = "HIGH"

local STRATA_RANK = {}
for i, name in ipairs(STRATA_ORDER) do STRATA_RANK[name] = i end

-- A stratum that is not in the list at all counts as above the ceiling: GetDialogStrata answers
-- "TOOLTIP" once the windows are maxed out, and TOOLTIP is exactly the case that has to come down.
local function AtMost(strata, ceiling)
    local rank = STRATA_RANK[strata]
    if not rank or rank > STRATA_RANK[ceiling] then return ceiling end
    return strata
end

local function StrataIndex(self)
    local idx = self.strata
    if type(idx) ~= "number" or idx < 1 or idx > #STRATA_ORDER then idx = DEFAULT_STRATA_INDEX end
    return idx
end

function nsProto:GetWindowStrata()
    return STRATA_ORDER[StrataIndex(self)]
end

function nsProto:GetDialogStrata()
    local idx = StrataIndex(self)
    -- TOOLTIP is deliberately not offered for windows, but serves as the "one above" stratum
    -- when the windows themselves are maxed out at FULLSCREEN_DIALOG.
    return STRATA_ORDER[idx + 1] or "TOOLTIP"
end

-- Registers a top-level frame for the shared strata setting and applies the current value.
-- Called once per frame at creation time; ApplyFrameStrata() re-applies on change.
function nsProto:RegisterStrataFrame(frame, isDialog)
    -- Raise on click, like every movable window in the game. Without it a frame keeps whatever
    -- level it was created at for the whole session, so where two of these overlap, the one in
    -- front is decided by creation order and clicking the other does nothing at all -- there was no
    -- way to bring it forward (GitHub issue #4, B24). SetToplevel does exactly this and nothing
    -- else; it acts within the frame's own stratum, so it cannot lift a window over a dialog.
    if frame.SetToplevel then frame:SetToplevel(true) end
    if isDialog then
        self.strataDialogFrames[#self.strataDialogFrames + 1] = frame
    else
        self.strataFrames[#self.strataFrames + 1] = frame
    end
    frame:SetFrameStrata(self:CurrentStrata(isDialog))
end

-- The stratum a frame of this kind belongs on RIGHT NOW: the configured one, or the clamped one
-- while a popup is up. Every path that sets a stratum goes through here, so a window built while a
-- confirm dialog is open does not appear in front of it.
function nsProto:CurrentStrata(isDialog)
    local strata = isDialog and self:GetDialogStrata() or self:GetWindowStrata()
    if self:IsPopupYielding() then return AtMost(strata, POPUP_CEILING) end
    return strata
end

function nsProto:ApplyFrameStrata()
    local windowStrata, dialogStrata = self:CurrentStrata(false), self:CurrentStrata(true)
    for _, f in ipairs(self.strataFrames) do f:SetFrameStrata(windowStrata) end
    for _, f in ipairs(self.strataDialogFrames) do f:SetFrameStrata(dialogStrata) end
end

function nsProto:IsPopupYielding()
    return self.popupsUp ~= nil and next(self.popupsUp) ~= nil
end

-- A consumer that keeps strata frames of its own outside this namespace's registries registers a
-- callback here and gets told when to step aside. KART's Loot Council windows are exactly that
-- case: they carry their own list and their own stratum setting so the module stays separable.
function nsProto:RegisterPopupYielder(fn)
    self.popupYielders[#self.popupYielders + 1] = fn
end

-- Keyed by the popup frame rather than counted. StaticPopup_Show on a dialog that is already up
-- reuses the same frame and fires OnShow again with no OnHide in between, which would leave a
-- counter one too high forever -- the windows would stay lowered for the rest of the session.
function nsProto:SetPopupUp(key, up)
    key = key or "anonymous"
    up = up or nil
    self.popupsUp = self.popupsUp or {}
    if self.popupsUp[key] == up then return end
    self.popupsUp[key] = up
    self:ApplyFrameStrata()
    local yielding = self:IsPopupYielding()
    for _, fn in ipairs(self.popupYielders) do fn(yielding) end
end

-- SetBackdrop with the border width snapped to whole physical pixels.
--
-- `edgeSize` is in the frame's own units, and a unit is only a whole pixel while the UI scale
-- matches the resolution. Where it does not -- an interface scaled for 1440 lines rendered on
-- 1080, which is what a UI pack carried onto a smaller screen produces -- one unit is 0.75 pixels
-- and WoW draws a 1-unit border in patches: present along part of an edge, missing along the rest
-- (GitHub issue #5, B23). PixelUtil converts the requested width to the nearest whole pixel and
-- back, so the border comes out solid at any scale.
--
-- On a client whose scale does match, GetNearestPixelSize(1, scale, 1) returns exactly 1 and the
-- frame renders identically to a hardcoded edgeSize -- a no-op for everyone whose borders were
-- already clean.
--
-- The width alone is not enough. A window rarely sits on whole pixels, and a snapped edge can round
-- to no pixel there: the button loses one side. The names are Blizzard_SharedXML/Backdrop.lua:147.
local BORDER_PIECES = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge",
}

local function UnsnapRegion(region)
    if region.SetSnapToPixelGrid then region:SetSnapToPixelGrid(false) end
    if region.SetTexelSnappingBias then region:SetTexelSnappingBias(0) end
end

local function UnsnapBorder(frame)
    for i = 1, #BORDER_PIECES do
        local piece = frame[BORDER_PIECES[i]]
        if type(piece) == "table" then UnsnapRegion(piece) end
    end
end

local function ApplyPixelBackdrop(frame, backdrop)
    local edgeSize = backdrop.edgeSize
    if edgeSize and PixelUtil then
        local scale = frame:GetEffectiveScale()
        if scale and scale > 0 then
            -- Copied rather than mutated: the caller's table keeps the requested width, so a later
            -- refresh derives from that instead of from the last corrected value.
            local applied = {}
            for k, v in pairs(backdrop) do applied[k] = v end
            applied.edgeSize = PixelUtil.GetNearestPixelSize(edgeSize, scale, 1)
            frame:SetBackdrop(applied)
            UnsnapBorder(frame)
            return
        end
    end
    frame:SetBackdrop(backdrop)
    UnsnapBorder(frame)
end

function nsProto:SetPixelBackdrop(frame, backdrop)
    self.pixelBackdrops[#self.pixelBackdrops + 1] = { frame = frame, backdrop = backdrop }
    ApplyPixelBackdrop(frame, backdrop)
end

-- PixelUtil.SetHeight is PixelUtil.lua.annotated.lua:42. minPixels 1 keeps a
-- hairline at least one physical pixel. SetSnapToPixelGrid and
-- SetTexelSnappingBias are TextureBase.lua:151 and :171. Both stay off so the
-- line is drawn on every side when one UI unit is not one pixel. PixelUtil
-- reads the scale once, so RefreshPixelBorders runs this again.
local function ApplyPixelLine(line)
    if not line or not line.SetHeight then return end
    if PixelUtil and PixelUtil.SetHeight then
        PixelUtil.SetHeight(line, 1, 1)
    else
        line:SetHeight(1)
    end
end

-- Re-derives every registered border. Call after anything that changes a frame's effective scale:
-- the window size sliders, and WoW's own UI_SCALE_CHANGED/DISPLAY_SIZE_CHANGED.
function nsProto:RefreshPixelBorders()
    for _, entry in ipairs(self.pixelBackdrops) do
        local frame = entry.frame
        -- SetBackdrop resets both colors to white, so they have to be carried across it. Read back
        -- off the frame rather than stored at registration time, which would undo every later
        -- SetBackdropColor call -- the hover and focus states change these constantly.
        local r, g, b, a = frame:GetBackdropColor()
        local er, eg, eb, ea = frame:GetBackdropBorderColor()
        ApplyPixelBackdrop(frame, entry.backdrop)
        if r then frame:SetBackdropColor(r, g, b, a) end
        if er then frame:SetBackdropBorderColor(er, eg, eb, ea) end
    end
    local lines = self.pixelLines
    if not lines then return end
    for i = 1, #lines do
        ApplyPixelLine(lines[i])
    end
end

function nsProto:PinPixelLine(line)
    if not line then return nil end
    UnsnapRegion(line)
    if not line._kartPixelLine then
        line._kartPixelLine = true
        self.pixelLines = self.pixelLines or {}
        self.pixelLines[#self.pixelLines + 1] = line
    end
    ApplyPixelLine(line)
    return line
end

-- Returns true if a saved window position (a TOPLEFT offset relative to UIParent's BOTTOMLEFT --
-- the anchor every popup restores with) still lands the window on screen. A position saved at a
-- larger resolution or UI scale can otherwise restore a window fully off-screen where it can't be
-- grabbed; callers keep their default anchor when this returns false.
-- The margins are deliberately loose and symmetric: the point is to catch a window stranded
-- entirely off screen (saved at a bigger resolution or UI scale), NOT to enforce that it sits
-- fully inside the viewport. These frames are freely movable and unclamped, and parking one
-- slightly past an edge is normal. Rejecting those would silently reset the user's window
-- position on the next login.
local POS_ON_SCREEN_MARGIN = 60 -- how much of the window must remain reachable, in pixels
function KAUI.IsSavedPosOnScreen(x, y)
    if type(x) ~= "number" or type(y) ~= "number" then return false end
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local m = POS_ON_SCREEN_MARGIN
    return x <= sw - m and x >= -(sw - m) and y >= m and y <= sh + m
end

function nsProto:GetFontPath(name)
    if LSM then
        return LSM:Fetch("font", name)
    end
    return "Fonts\\FRIZQT__.TTF"
end

-- Lightens/darkens an RGB triple by `amount` (0-1), clamped to [0,1]. Used to derive hover/
-- pressed/disabled states from a consumer's chosen accent or background color instead of hard-
-- coding separate state colors that would drift out of sync with a custom accent.
function KAUI.Lighten(r, g, b, amount)
    return math.min(r + amount, 1), math.min(g + amount, 1), math.min(b + amount, 1)
end

function KAUI.Darken(r, g, b, amount)
    return math.max(r - amount, 0), math.max(g - amount, 0), math.max(b - amount, 0)
end

-- Returns the accent color last passed to ApplyStyle, as a 0-1 RGB triple.
function nsProto:AccentColor()
    return unpack(self.accent)
end

-- Base color for alternating row stripes: the configured window background lightened a touch.
-- Reads self.background (set by ApplyStyle's `background` field), not any consumer-specific
-- global -- two namespaces with different saved background colors get different stripe colors.
function nsProto:GetRowStripeColor()
    return KAUI.Lighten(self.background[1], self.background[2], self.background[3], 0.06)
end

-- Shared setup for the popup windows' artwork background (1024x768; opaque art box 1002x746,
-- transparent drop-shadow margin L12/R10/T12/B10). The path itself is per-namespace state
-- (self.popupArtworkPath), set by the consumer next to its KAUI:NewNamespace call -- this
-- library ships no addon's folder name, so a second addon sharing it supplies its own art or
-- none at all. A namespace that never set one gets no texture: the frame is left with no `bg`
-- field, which the popup renders as a plain (unthemed) window rather than throwing, and every
-- existing reader of `.bg` (e.g. Core.lua's alpha refresh) already guards for it being absent.
-- The frame is the art area; the texture extends past the frame edges by the margin ratios so
-- the baked shadow stays visible, and the offsets re-scale whenever the frame's size changes
-- (several of these windows resize dynamically). Sublevel -8 keeps the ground under every other
-- BACKGROUND texture the window draws (row stripes, item borders).
function nsProto:ApplyPopupArtwork(frame)
    if not self.popupArtworkPath then return nil end
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetTexture(self.popupArtworkPath)
    local function updateInsets()
        local w, h = frame:GetWidth(), frame:GetHeight()
        bg:ClearAllPoints()
        bg:SetPoint("TOPLEFT", frame, "TOPLEFT", -w * 12 / 1002, h * 12 / 746)
        bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", w * 10 / 1002, -h * 10 / 746)
    end
    updateInsets()
    frame:HookScript("OnSizeChanged", updateInsets)
    frame.bg = bg
    return bg
end

-- Accent-colored 1px header line, the code-drawn counterpart of the main window's baked
-- divider (popup windows resize, so it can't live in their artwork). Color applied by
-- ApplyStyle via the namespace's accent-line registry.
function nsProto:CreateHeaderLine(frame, y)
    local line = frame:CreateTexture(nil, "ARTWORK")
    self:PinPixelLine(line)
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, y)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, y)
    self:RegisterAccentLine(line)
    frame.headerLine = line
    return line
end

-- Single source for the header icon button's glyph size, read by both the factory below (initial
-- font) and ApplyStyle (restyle font) so the two can't drift apart -- that drift is exactly what
-- made this glyph small on every button before B5: the factory set one size and ApplyStyle
-- silently re-fonted every button back to its own hardcoded copy on the next restyle.
local CLOSE_BUTTON_GLYPH_SIZE = 18

-- "×"/"-"/"+" header buttons used by every popup window. The glyph FontString registers with
-- this namespace so ApplyStyle keeps its font in sync with the chosen font.
function nsProto:CreateHeaderIconButton(parent, glyph, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(26, 26)
    btn.text = btn:CreateFontString(nil, "OVERLAY")
    btn.text:SetFont("Fonts\\FRIZQT__.TTF", CLOSE_BUTTON_GLYPH_SIZE, "OUTLINE")
    btn.text:SetPoint("CENTER", 0, 1)
    btn.text:SetText(glyph or "×")
    self:RegisterCloseButtonText(btn.text)
    -- GameTooltip:SetOwner is GameTooltip.lua:171. SetText is GameTooltip.lua:190.
    -- The sixth argument wraps. A one-word header tip still draws as one line.
    btn:SetScript("OnEnter", function(s)
        s.text:SetTextColor(self:AccentColor())
        if not s.tooltipText or not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        if GameTooltip.SetText then GameTooltip:SetText(s.tooltipText, 1, 1, 1, nil, true) end
        if GameTooltip.Show then GameTooltip:Show() end
    end)
    btn:SetScript("OnLeave", function(s)
        s.text:SetTextColor(1, 1, 1)
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

-- Shared popup chrome: title, accent header line, close. Changelog, the owed reminder,
-- the Co-Tank flyout and the buff checker used to place these at four different offsets.
-- Callers pass the title and an optional onClose; the offsets live here. A second call on
-- the same frame reuses the widgets and updates the title (and onClose, if given).
local CHROME_TITLE_X, CHROME_TITLE_Y = 16, -12
local CHROME_LINE_Y = -30
local CHROME_CLOSE_X, CHROME_CLOSE_Y = -8, -8

function nsProto:ApplyPopupChrome(frame, opts)
    assert(frame, "ApplyPopupChrome: frame required")
    opts = opts or {}
    local title = opts.title
    assert(type(title) == "string" and title ~= "", "ApplyPopupChrome: title required")

    if not frame.title then
        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.title:SetPoint("TOPLEFT", CHROME_TITLE_X, CHROME_TITLE_Y)
        self:RegisterLabel(frame.title)
    end
    frame.title:SetText(title)

    if not frame.headerLine then
        self:CreateHeaderLine(frame, CHROME_LINE_Y)
    end

    if not frame.closeBtn then
        local onClose = opts.onClose or function() frame:Hide() end
        frame.closeBtn = self:CreateHeaderIconButton(frame, "×", onClose)
        frame.closeBtn:SetPoint("TOPRIGHT", CHROME_CLOSE_X, CHROME_CLOSE_Y)
    elseif opts.onClose then
        frame.closeBtn:SetScript("OnClick", opts.onClose)
    end
    return frame
end

-- Small-radius default for ApplyRoundedMask below, and the size floor under which rounding is
-- skipped entirely. CORNER_RADIUS_MIN_SIZE is used only inside ApplyRoundedMask and stays a
-- private library local. CORNER_RADIUS_SM and CORNER_RADIUS_LG are exported (KAUI.CORNER_RADIUS_*)
-- instead: both are also the exact radii a handful of the addon's own (non-widget-factory) call
-- sites want when they call ApplyRoundedMask explicitly, so one definition of each here -- read
-- by both the relevant factory below and those external call sites -- replaces what would
-- otherwise be two copies of the same number drifting apart.
local CORNER_RADIUS_MIN_SIZE = 16 -- elements smaller than this (either dimension) stay unrounded
KAUI.CORNER_RADIUS_SM = 3 -- buttons, checkboxes, slider thumb
KAUI.CORNER_RADIUS_LG = 6 -- panels, cards, main window

-- Spell/item icon BLPs bake a 64x64 border. Action bars crop it; without the crop a
-- 20px icon looks thick-edged and softer than the default UI.
KAUI.SPELL_ICON_INSET = 0.08
function KAUI.CropSpellIcon(tex)
    if not tex or not tex.SetTexCoord then return end
    local i = KAUI.SPELL_ICON_INSET
    tex:SetTexCoord(i, 1 - i, i, 1 - i)
end

-- Applies rounded-corner masks to a BackdropTemplate frame's backdrop artwork (and its gradient
-- overlay, if any -- see CreateGradientOverlay below). Uses four quarter-circle masks (one per
-- corner) instead of one full-region circle mask, producing proper rounded rectangles. Wrapped
-- in pcall: SetMask behavior varies across client versions, and a failure here must never break
-- the frame's layout or visibility, only skip the rounding.
function nsProto:ApplyRoundedMask(frame, radius)
    if not frame then return end
    local w, h = frame:GetWidth(), frame:GetHeight()
    if w < CORNER_RADIUS_MIN_SIZE or h < CORNER_RADIUS_MIN_SIZE then
        return -- too small to round without looking broken
    end
    radius = radius or KAUI.CORNER_RADIUS_SM

    -- One quarter-circle mask per corner, sized radius x radius and anchored to that corner, so
    -- only the corners get cropped — pixels outside all four mask footprints (the flat edges and
    -- interior) are untouched, since a region's masks only affect the pixels they geometrically
    -- cover. Texture coordinates select one quadrant of the shared circle mask texture per corner.
    local CORNERS = {
        { point = "TOPLEFT",     coords = {0, 0.5, 0, 0.5} },
        { point = "TOPRIGHT",    coords = {0.5, 1, 0, 0.5} },
        { point = "BOTTOMLEFT",  coords = {0, 0.5, 0.5, 1} },
        { point = "BOTTOMRIGHT", coords = {0.5, 1, 0.5, 1} },
    }

    local function maskRegion(region)
        if not region then return end
        -- Reuse the mask textures we already created for this region. WoW can't destroy mask
        -- textures, so removing and recreating them on every call (e.g. every OnSizeChanged) would
        -- orphan the old ones for the whole session — instead create the set once, then only
        -- reposition/resize on later calls.
        local existing = region.kartRoundedMasks
        if existing and #existing == #CORNERS then
            for i, corner in ipairs(CORNERS) do
                local m = existing[i]
                m:SetSize(radius, radius)
                m:ClearAllPoints()
                m:SetPoint(corner.point, region, corner.point)
            end
            return
        end

        local applied = {}
        local ok = pcall(function()
            for _, corner in ipairs(CORNERS) do
                local m = frame:CreateMaskTexture(nil, "OVERLAY")
                m:SetTexture("Interface\\Masks\\CircleMaskScalable", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                m:SetTexCoord(unpack(corner.coords))
                m:SetSize(radius, radius)
                m:SetPoint(corner.point, region, corner.point)
                region:AddMaskTexture(m)
                table.insert(applied, m)
            end
        end)
        if ok then
            region.kartRoundedMasks = applied
        else
            -- Partial failure: remove whatever masks this call did manage to add, so the frame
            -- ends up fully unrounded rather than half-rounded.
            for _, m in ipairs(applied) do
                region:RemoveMaskTexture(m)
            end
        end
    end

    if frame.backdropTexture then maskRegion(frame.backdropTexture) end
    -- BackdropTemplate doesn't expose its background texture by name; fall back to scanning
    -- regions for the backdrop's own artwork layer.
    for i = 1, frame:GetNumRegions() do
        local region = select(i, frame:GetRegions())
        if region and region:IsObjectType("Texture") and region:GetDrawLayer() == "BACKGROUND" then
            maskRegion(region)
        end
    end
    if frame.gradientBg then maskRegion(frame.gradientBg) end
end

-- UI Factory: Modern Button
-- Defined dot-style with an explicit `ns` receiver (not `nsProto:`/`self`) because the button's
-- own OnEnter/OnLeave callbacks below are conventionally named `self` for the button itself;
-- a consumer's normal colon call syntax (ns:CreateModernButton(...)) works identically either way.
function nsProto.CreateModernButton(ns, parent, text, tooltipText)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(130, 25)
    ns:SetPixelBackdrop(b, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    b:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
    b:SetBackdropBorderColor(0, 0, 0, 1)
    ns:ApplyRoundedMask(b, KAUI.CORNER_RADIUS_SM)

    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(text)
    ns:RegisterButtonText(b.text)

    -- Hover/leave color is derived from the consumer's chosen accent color (set via ApplyStyle)
    -- via KAUI.Darken instead of a hard-coded gray, so a custom accent color is respected in
    -- the hover state too.
    local function hoverColor()
        local r, g, bl = ns:AccentColor()
        return KAUI.Darken(r, g, bl, 0.55) -- darkened accent, not full brightness, so text stays readable
    end

    -- Tooltip strings live on the button (not in this closure) so locale refreshers can
    -- update them after the saved language is applied; the headline is the button's current
    -- label so dynamic buttons (font/language pickers) always show their live text.
    b.tooltipText = tooltipText
    b:SetScript("OnEnter", function(self)
        local r, g, bl = hoverColor()
        self:SetBackdropColor(r, g, bl, 1)
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.text:GetText() or "", 1, 1, 1)
            GameTooltip:AddLine(self.tooltipText, nil, nil, nil, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetBackdropColor(0.1, 0.1, 0.1, 0.9)
        GameTooltip:Hide()
    end)
    -- The backdrop does not grey itself out, so a disabled button looked live (Notes
    -- Invite/Remove). Grey the label. A toggle chip repaints its own on/off colour.
    b:HookScript("OnDisable", function(self)
        self.text:SetTextColor(0.4, 0.4, 0.4)
    end)
    b:HookScript("OnEnable", function(self)
        if self.PaintChip and self.chipOn ~= nil then
            self:PaintChip(self.chipOn)
        else
            self.text:SetTextColor(1, 1, 1)
        end
    end)
    return b
end

-- Toggle chip. The caller owns the click and reports on/off through PaintChip.
-- CreateModernButton's OnLeave paints resting gray, which would make an ON chip look off
-- the moment the mouse leaves, so enter and leave are replaced here.
function nsProto.CreateToggleChip(ns, parent, text)
    local btn = ns:CreateModernButton(parent, text or "")
    function btn:PaintChip(on)
        self.chipOn = on and true or false
        local r, g, b = ns:AccentColor()
        if self.chipOn then
            self:SetBackdropColor(r, g, b, 0.55)
            self:SetBackdropBorderColor(r, g, b, 1)
            self.text:SetTextColor(1, 1, 1)
        else
            self:SetBackdropColor(0.08, 0.08, 0.08, 0.9)
            self:SetBackdropBorderColor(0.22, 0.22, 0.22, 1)
            self.text:SetTextColor(0.55, 0.55, 0.55)
        end
    end
    btn:SetScript("OnEnter", function(self)
        local r, g, b = ns:AccentColor()
        if self.chipOn then
            local lr, lg, lb = KAUI.Lighten(r, g, b, 0.12)
            self:SetBackdropColor(lr, lg, lb, 0.75)
        else
            self:SetBackdropColor(0.18, 0.18, 0.18, 1)
        end
        if self.tooltipText then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.text:GetText() or "", 1, 1, 1)
            GameTooltip:AddLine(self.tooltipText, nil, nil, nil, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if self.Refresh then self:Refresh() end
    end)
    return btn
end

-- Grow a modern button so its label is not clipped by the rounded mask.
function nsProto:FitButtonToLabel(btn, pad)
    local text = btn and btn.text
    if not text then return end
    -- GetUnboundedStringWidth is FontString.lua:134. GetStringWidth
    -- (FontString.lua:115) stops at the current box, so a font change
    -- would leave the button at the old width.
    local measured
    if text.GetUnboundedStringWidth then measured = text:GetUnboundedStringWidth() end
    if type(measured) ~= "number" then
        measured = text.GetStringWidth and text:GetStringWidth() or 0
    end
    pad = pad or 24
    local extra = btn.swatch and 20 or 0
    local need = (measured or 0) + pad + extra
    local w, h = btn:GetSize()
    if need > (w or 0) then
        btn:SetSize(need, h)
    end
    if btn.text.SetWordWrap then btn.text:SetWordWrap(false) end
end

-- A 12px chip on the left of a colour button so the picked colour is visible without opening the picker.
function nsProto:AttachColorSwatch(btn)
    if not btn then return end
    if btn.swatch then return btn.swatch end
    local swatch = btn:CreateTexture(nil, "OVERLAY")
    swatch:SetSize(12, 12)
    swatch:SetPoint("LEFT", 6, 0)
    if swatch.SetColorTexture then swatch:SetColorTexture(1, 1, 1, 1) end
    btn.swatch = swatch
    self:KeepTextFit(btn, 24, 6, "LEFT")
    return swatch
end

function nsProto:PaintColorSwatch(btn, color)
    if not btn or not btn.swatch or not color then return end
    local r, g, b = color.r or 1, color.g or 1, color.b or 1
    if btn.swatch.SetColorTexture then btn.swatch:SetColorTexture(r, g, b, 1) end
end

-- A colour button with its swatch. getColor returns the { r, g, b } now in force, or nil while the
-- settings are not loaded. ApplyStyle paints the swatches; call RefreshSwatches after a change.
function nsProto:CreateColorButton(parent, labelKey, tooltipKey, getColor)
    local btn = self:LocaleButton(parent, labelKey, tooltipKey)
    self:AttachColorSwatch(btn)
    btn.getColor = getColor
    self.colorButtons = self.colorButtons or {}
    self.colorButtons[#self.colorButtons + 1] = btn
    return btn
end

function nsProto:RefreshSwatches()
    for _, btn in ipairs(self.colorButtons or {}) do self:PaintColorSwatch(btn, btn.getColor()) end
end

-- Registers a StaticPopup with this namespace's shared modal defaults (no timeout, usable while
-- dead, closable with Escape, drawn above the default UI). Pass only the dialog-specific fields
-- -- these four would otherwise be copy-pasted identically across every popup a consumer defines.
function nsProto:RegisterStaticPopup(name, def)
    def.timeout        = 0
    def.whileDead      = true
    def.hideOnEscape   = true
    def.preferredIndex = 3

    -- DO NOT TOUCH THE POPUP FRAME FROM HERE. Not its stratum, not its level, not its parent.
    --
    -- An earlier version raised the frame to TOOLTIP in OnShow and restored it in OnHide, so a
    -- consumer's confirm dialog would not be buried behind the window that raised it (B8). It works,
    -- and it breaks the game. Blizzard's popup frames are a shared pool -- StaticPopup1, 2, 3 -- and
    -- an insecure SetFrameStrata on one of them taints that frame for the rest of the session. The
    -- taint outlives our dialog: the next Blizzard dialog handed the same pooled frame runs its
    -- OnAccept tainted, and any protected call inside it is refused. Reported from a live raid as
    --
    --     ADDON_ACTION_FORBIDDEN ... tried to call the protected function 'UpgradeItem()'
    --     Blizzard_ItemUpgradeUI ... OnConfirm -> StaticPopup_OnClick
    --
    -- with our addon blamed for a dialog it never registered. A player could not upgrade items at
    -- all until they reloaded. Whatever a buried confirm dialog costs, it is less than that.
    --
    -- What replaced it is the same outcome from the other direction: while this popup is up, OUR
    -- windows step below DIALOG (see CurrentStrata) and come back when it closes. Only frames this
    -- namespace or a registered yielder created are ever written to. Blizzard's are not.
    --
    -- The consumer's own handlers still run, and still receive the frame untouched.
    local ns = self
    local onShow, onHide = def.OnShow, def.OnHide
    def.OnShow = function(popup, data)
        ns:SetPopupUp(popup, true)
        if onShow then onShow(popup, data) end
    end
    -- The yield is released AFTER the consumer's OnHide, so a handler that opens another window
    -- from here builds it at the lowered stratum and is raised with everything else a moment later.
    def.OnHide = function(popup, data)
        if onHide then onHide(popup, data) end
        ns:SetPopupUp(popup, false)
    end

    StaticPopupDialogs[name] = def ---@diagnostic disable-line: undefined-global
end

-- UI Factory: Sidebar tab button, flat style for the PNG-artwork sidebar.
-- Transparent at rest so the baked artwork shows through; subtle white tint
-- on hover; active tab gets a translucent accent fill, a left accent bar and
-- full-white text. Standalone (not built on CreateModernButton) because that
-- factory's opaque backdrop and border would cover the artwork.
-- Defined dot-style with an explicit `ns` receiver for the same reason as CreateModernButton
-- above: several closures below are conventionally named `self` for the button/frame itself.
function nsProto.CreateTabButton(ns, parent, text, opts)
    opts = opts or {}
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(176, 28)
    b:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground" })
    b:SetBackdropColor(0, 0, 0, 0)

    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if opts.icon then
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(14, 14)
        b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
        b.icon:SetTexture(opts.icon)
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    else
        b.text:SetPoint("LEFT", b, "LEFT", 10, 0)
    end
    b.text:SetText(text)
    ns:RegisterButtonText(b.text)

    if opts.moduleChip then
        b.chip = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.chip:SetPoint("RIGHT", b, "RIGHT", -8, 0)
        -- `on` is stored apart from the text. A restyle must not turn "KART" into "OFF".
        function b:SetChipText(label, on)
            self.chipOn = on and true or false
            self.chip:SetText(label or "")
            if self.chipOn then
                local r, g, bl = ns:AccentColor()
                self.chip:SetTextColor(r, g, bl)
            else
                self.chip:SetTextColor(0.45, 0.45, 0.45)
            end
        end
        function b:SetModuleChipOn(on)
            self:SetChipText(on and "ON" or "OFF", on)
        end
        function b:RefreshModuleChipColor()
            self:SetChipText(self.chip:GetText(), self.chipOn)
        end
        b:SetModuleChipOn(false)
    end

    local accentBar = b:CreateTexture(nil, "OVERLAY")
    accentBar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    accentBar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    accentBar:SetWidth(3)
    accentBar:Hide()
    ns:RegisterSliderThumb(accentBar) -- reuse the accent-coloring loop in ApplyStyle

    local isActive = false

    -- Translucent so the artwork stays visible beneath the active fill.
    local function activeColor()
        local r, g, bl = ns:AccentColor()
        local dr, dg, db = KAUI.Darken(r, g, bl, 0.45)
        return dr, dg, db, 0.35
    end

    local function paintLabel(r, g, bl)
        b.text:SetTextColor(r, g, bl)
        if b.icon and b.icon.SetVertexColor then b.icon:SetVertexColor(r, g, bl) end
    end

    local function restingColor(self)
        if isActive then
            self:SetBackdropColor(activeColor())
        else
            self:SetBackdropColor(0, 0, 0, 0)
        end
        local c = isActive and 1 or 0.75
        paintLabel(c, c, c)
    end

    b:SetScript("OnEnter", function(self)
        if not isActive then self:SetBackdropColor(1, 1, 1, 0.06) end
        paintLabel(1, 1, 1)
    end)
    b:SetScript("OnLeave", function(self)
        restingColor(self)
    end)

    function b:SetActive(active)
        isActive = active
        accentBar:SetShown(active)
        restingColor(b)
    end

    -- Re-applies the current active/inactive color using the latest accent
    -- color; called from ApplyStyle when the accent changes.
    function b:RefreshActiveColor()
        if not b:IsMouseOver() then
            restingColor(b)
        end
    end

    ns:RegisterTabButton(b)
    b:SetActive(false)
    return b
end

-- Strips Blizzard's default scrollbar/button textures from a scroll frame, so it can be skinned
-- (or left invisible) instead -- shared by every scrollbar in the addon instead of duplicating
-- this per call site.
-- UIPanelScrollFrameTemplate names the bar `$parentScrollBar`. An unnamed ScrollFrame makes
-- GetName() nil; concatenating that errors. Midnight also exposes the bar as parentKey ScrollBar.
-- Parent keys are used only when they are actually frames: the test harness answers unknown
-- Uppercase keys with a function stub, which is not a widget.
local function WidgetChild(owner, parentKey, globalSuffix)
    local child = owner[parentKey]
    local t = type(child)
    if t == "table" or t == "userdata" then return child end
    local n = owner.GetName and owner:GetName()
    return n and _G[n .. globalSuffix] or nil
end

function nsProto:StripScrollbarTextures(scrollFrame)
    local sb = WidgetChild(scrollFrame, "ScrollBar", "ScrollBar")
    if not sb then return nil end
    local up = WidgetChild(sb, "ScrollUpButton", "ScrollUpButton")
    local down = WidgetChild(sb, "ScrollDownButton", "ScrollDownButton")
    for _, btn in ipairs({up, down}) do
        if btn then
            btn:Hide() btn:SetSize(1, 1)
            for i = 1, btn:GetNumRegions() do
                local region = select(i, btn:GetRegions())
                if region and region:IsObjectType("Texture") then region:SetTexture(nil) end
            end
        end
    end
    for i = 1, sb:GetNumRegions() do
        local region = select(i, sb:GetRegions())
        if region and region:IsObjectType("Texture") then region:SetTexture(nil) end
    end
    if sb.SetBackdropColor then sb:SetBackdropColor(0, 0, 0, 0) end
    if sb.SetBackdropBorderColor then sb:SetBackdropBorderColor(0, 0, 0, 0) end
    -- 12.x scrollbars keep the track on Background / Track / NineSlice. Those keys are
    -- frames in the client and functions in the harness catch-all — only Hide a real frame.
    for _, key in ipairs({ "Background", "Track", "NineSlice" }) do
        local layer = sb[key]
        local lt = type(layer)
        if (lt == "table" or lt == "userdata") and layer.Hide then layer:Hide() end
    end
    local thumb = sb:GetThumbTexture()
    if thumb then thumb:SetTexture("Interface\\Buttons\\WHITE8X8") end
    return thumb
end

-- IsMouseButtonDown is InputDocumentation.lua:66. A missing function counts as
-- still held, so a client without it keeps the old OnDragStop path. Forever
-- loads this file; the call itself is old.
function nsProto:DragButtonHeld(button)
    if type(IsMouseButtonDown) ~= "function" then return true end
    return IsMouseButtonDown(button or "LeftButton") and true or false
end

-- While OnUpdate is the watch, a button that came up without OnDragStop runs
-- that stop once. EndDragWatch clears the watch so a real OnDragStop does not
-- run twice. An OnUpdate the drag set before the watch (the notes rows paint
-- the drop row) runs under it and ends with it. A hide ends the watch without
-- a stop, like the scroll grip, so a later show does not run a stale one. It
-- does stop the move (Frame:StopMovingOrSizing, Frame.lua:544), so the frame
-- does not follow the cursor after the show. The position is not saved.
-- mover is the frame that called StartMoving when the watched frame is a
-- handle; it defaults to the watched frame.
function nsProto:EndDragWatch(frame)
    if not frame or not frame._kartDragWatch then return end
    frame._kartDragWatch = nil
    frame._kartDragPrev = nil
    frame._kartDragMover = nil
    if frame.SetScript then frame:SetScript("OnUpdate", nil) end
end

function nsProto:WatchDrag(frame, button, mover)
    if not frame or not frame.SetScript or not frame.GetScript then return end
    if not frame._kartDragHooked and frame.HookScript then
        frame._kartDragHooked = true
        local ui = self
        frame:HookScript("OnDragStop", function(selfFrame)
            ui:EndDragWatch(selfFrame)
        end)
        frame:HookScript("OnHide", function(selfFrame)
            if not selfFrame._kartDragWatch then return end
            local moving = selfFrame._kartDragMover or selfFrame
            ui:EndDragWatch(selfFrame)
            if moving.StopMovingOrSizing then moving:StopMovingOrSizing() end
        end)
    end
    if not frame._kartDragWatch then
        frame._kartDragPrev = frame:GetScript("OnUpdate")
    end
    frame._kartDragWatch = true
    frame._kartDragMover = mover
    local ui = self
    frame:SetScript("OnUpdate", function(selfFrame, elapsed)
        if not ui:DragButtonHeld(button) then
            ui:EndDragWatch(selfFrame)
            local stop = selfFrame.GetScript and selfFrame:GetScript("OnDragStop")
            if stop then stop(selfFrame) end
            return
        end
        local prev = selfFrame._kartDragPrev
        if prev then prev(selfFrame, elapsed) end
    end)
end

-- Scroll frame whose thumb stays in the parent's right-hand track and takes the accent color.
-- The council windows each had their own copy of this setup. Leaving out the track inset and
-- RegisterAccentTexture is what left a white scrollbar floating outside the frame in the client.
-- opts = { trackWidth = 14, thumbWidth = 6, thumbHeight = 28, alpha = 0.6 }
-- Returns scrollFrame, scrollChild, thumb. scrollFrame:UpdateScrollVisibility(contentHeight)
-- hides the track once the content fits.
function nsProto:CreateScrollArea(parent, name, opts)
    opts = opts or {}
    local trackW = opts.trackWidth or 14
    local thumbW = opts.thumbWidth or 6
    local thumbH = opts.thumbHeight or 28
    local alpha = opts.alpha or 0.6
    local scroll = CreateFrame("ScrollFrame", name, parent)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    local track = CreateFrame("Frame", nil, scroll)
    track:SetWidth(trackW)
    track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, 0)
    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(thumbW, thumbH)
    -- ScriptRegionResizing:SetPoint is ScriptRegionResizing.lua:63.
    thumb:SetPoint("TOP", track, "TOP", 0, -4)
    thumb._lcKind = "thumb"
    if thumb.SetColorTexture then thumb:SetColorTexture(1, 1, 1, alpha) end
    self:RegisterAccentTexture(thumb, alpha)
    -- A texture cannot take a drag. The grip is the hit target and follows the thumb.
    local grip = CreateFrame("Button", nil, track)
    grip:SetSize(thumbW, thumbH)
    grip:SetPoint("TOP", track, "TOP", 0, -4)
    grip:EnableMouse(true)
    if grip.RegisterForDrag then grip:RegisterForDrag("LeftButton") end
    -- Same kind as the texture, so the council walker keeps the grip with the thumb.
    grip._lcKind = "thumb"
    grip:Hide()
    scroll.child = child
    scroll.track = track
    scroll.thumb = thumb
    scroll.thumbGrip = grip
    -- GetVerticalScroll is ScrollFrame.lua:46. SetVerticalScroll is ScrollFrame.lua:62.
    -- The range is the content height minus the view. GetVerticalScrollRange
    -- stays stale until the next frame after SetHeight, so it is not read here.
    local function RangeOf(scrollFrame)
        local h = child.GetHeight and child:GetHeight() or 0
        if type(h) ~= "number" or h < 0 then h = 0 end
        local view = scrollFrame.GetHeight and scrollFrame:GetHeight() or 0
        if type(view) ~= "number" or view < 0 then view = 0 end
        local range = h - view
        if range < 0 then range = 0 end
        return range
    end
    local function ClampScroll(scrollFrame)
        local range = RangeOf(scrollFrame)
        local cur = scrollFrame.GetVerticalScroll and scrollFrame:GetVerticalScroll() or 0
        if type(cur) ~= "number" or cur < 0 then cur = 0 end
        if cur > range then cur = range end
        if scrollFrame.SetVerticalScroll then scrollFrame:SetVerticalScroll(cur) end
        return cur, range
    end
    local function PlaceThumb(scrollFrame, cur, range)
        local view = scrollFrame:GetHeight() or 0
        local room = view - 8
        if room < 8 then room = 8 end
        local drawn = thumbH
        if drawn > room then drawn = room end
        thumb:SetHeight(drawn)
        local travel = room - drawn
        if travel < 0 then travel = 0 end
        local y = -4
        if range > 0 and travel > 0 then y = -4 - (cur / range) * travel end
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, y)
        grip:SetHeight(drawn)
        grip:ClearAllPoints()
        grip:SetPoint("TOP", track, "TOP", 0, y)
    end
    local grab = 0
    local function CursorY()
        if type(GetCursorPosition) ~= "function" then return nil end
        local _, cy = GetCursorPosition()
        if type(cy) ~= "number" then return nil end
        local scale = track.GetEffectiveScale and track:GetEffectiveScale() or 1
        if type(scale) ~= "number" or scale <= 0 then scale = 1 end
        return cy / scale
    end
    local function ReleaseDrag()
        grip:SetScript("OnUpdate", nil)
    end
    -- Thumb top follows the pointer. Fraction of the travel is the scroll fraction.
    local function ApplyCursor()
        if scroll.IsVisible and not scroll:IsVisible() then
            ReleaseDrag()
            return
        end
        local range = RangeOf(scroll)
        local top = track.GetTop and track:GetTop()
        if type(top) ~= "number" or range <= 0 then return end
        local cursor = CursorY()
        if type(cursor) ~= "number" then return end
        local drawn = thumb.GetHeight and thumb:GetHeight() or thumbH
        local view = scroll.GetHeight and scroll:GetHeight() or 0
        local room = view - 8
        if room < 8 then room = 8 end
        if drawn > room then drawn = room end
        local travel = room - drawn
        if travel < 1 then return end
        local thumbTop = cursor + grab
        local frac = ((top - 4) - thumbTop) / travel
        if frac < 0 then frac = 0 end
        if frac > 1 then frac = 1 end
        if scroll.SetVerticalScroll then scroll:SetVerticalScroll(frac * range) end
        scroll:UpdateScrollVisibility(child:GetHeight())
    end
    grip:SetScript("OnMouseDown", function()
        local cursor = CursorY()
        local thumbTop = thumb.GetTop and thumb:GetTop()
        if type(cursor) == "number" and type(thumbTop) == "number" then
            grab = thumbTop - cursor
        else
            grab = 0
        end
    end)
    grip:SetScript("OnDragStart", function(gripBtn)
        gripBtn:SetScript("OnUpdate", function()
            -- OnDragStop is the normal end. This is the brake when it never arrives.
            if not self:DragButtonHeld("LeftButton") then
                local stop = gripBtn:GetScript("OnDragStop")
                if stop then stop(gripBtn) end
                return
            end
            ApplyCursor()
        end)
    end)
    grip:SetScript("OnDragStop", function(gripBtn)
        ReleaseDrag()
        ApplyCursor()
    end)
    -- A parent hide runs OnHide on shown children (UIHANDLER OnHide). The grip
    -- hears the window close, so the ancestors do not each need a hook.
    grip:HookScript("OnHide", ReleaseDrag)
    function scroll.UpdateScrollVisibility(scrollFrame, contentHeight)
        local h = tonumber(contentHeight) or 0
        child:SetHeight(math.max(h, 1))
        local viewW = scrollFrame.GetWidth and scrollFrame:GetWidth() or 0
        if type(viewW) == "number" and viewW > 1 then child:SetWidth(viewW) end
        local cur, range = ClampScroll(scrollFrame)
        local view = scrollFrame:GetHeight() or 0
        local show = h > view + 0.5 and view > 1
        track:SetShown(show)
        thumb:SetShown(show)
        grip:SetShown(show)
        if not show then return end
        PlaceThumb(scrollFrame, cur, range)
    end
    -- ScriptRegion:EnableMouseWheel is ScriptRegion.lua:42.
    -- OnMouseWheel is a frame script (ScriptType.lua:28).
    if scroll.EnableMouseWheel then scroll:EnableMouseWheel(true) end
    scroll:SetScript("OnMouseWheel", function(scrollFrame, delta)
        local step = tonumber(delta) or 0
        local range = RangeOf(scrollFrame)
        local cur = scrollFrame.GetVerticalScroll and scrollFrame:GetVerticalScroll() or 0
        if type(cur) ~= "number" then cur = 0 end
        local nextPos = cur - step * 36
        if nextPos < 0 then nextPos = 0 end
        if nextPos > range then nextPos = range end
        if scrollFrame.SetVerticalScroll then scrollFrame:SetVerticalScroll(nextPos) end
        scrollFrame:UpdateScrollVisibility(child:GetHeight())
    end)
    track:Hide()
    return scroll, child, thumb
end

-- Adds a short fade-in on every OnShow, so a window appearing feels less abrupt than an instant
-- pop-in. HookScript rather than replacing OnShow so it never interferes with a frame's own show
-- logic, and works no matter which of the frame's (possibly many) callers triggers the Show().
function nsProto:AddShowFade(frame, duration)
    local ag = frame:CreateAnimationGroup()
    local alpha = ag:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetDuration(duration or 0.15)
    alpha:SetSmoothing("OUT")

    -- The target alpha is the frame's OWN resting alpha, sampled fresh on every show, not a
    -- hard-coded 1: a window's opacity is often itself a user setting the consumer applies
    -- elsewhere (e.g. a SetAlpha call in its own UpdateStyles), so fading to full would flash
    -- the window opaque and then snap it back down.
    --
    -- restingAlpha is only held for the duration of one run and cleared when it finishes. Keeping it
    -- across runs would mean re-applying a value the opacity slider has since changed, silently
    -- reverting the user's setting the next time the window is opened.
    local restingAlpha
    ag:SetScript("OnFinished", function()
        if restingAlpha then frame:SetAlpha(restingAlpha) end
        restingAlpha = nil
    end)
    frame:HookScript("OnShow", function()
        ag:Stop() -- Stop() fires OnStop, not OnFinished, so the restore below is still needed
        if restingAlpha then frame:SetAlpha(restingAlpha) end -- undo a run cut short mid-fade
        restingAlpha = frame:GetAlpha()
        alpha:SetToAlpha(restingAlpha)
        ag:Play()
    end)
end

-- Adds a subtle vertical gradient overlay on top of a frame's flat backdrop fill, so panels read
-- as less flat without abandoning the existing color-picker-driven backdrop system: the backdrop
-- itself stays the color/alpha source of truth (and remains a safe solid-color fallback everywhere
-- else), this only layers a soft brightness falloff on top of whatever color that resolves to.
-- Sits one sublevel above the backdrop's own BACKGROUND fill so it never covers the BORDER-layer
-- edge texture. Returns the texture so the caller can update its color via SetGradientOverlayColor
-- whenever the consumer recomputes the frame's backdrop color (e.g. from its own UpdateStyles).
function nsProto:CreateGradientOverlay(frame)
    local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    tex:SetPoint("TOPLEFT", 1, -1)
    tex:SetPoint("BOTTOMRIGHT", -1, 1)
    return tex
end

-- SetGradient's exact signature has changed across WoW API versions, and this can't be tested
-- outside a live client — pcall so a mismatch just skips the visual flourish instead of breaking
-- the rest of the consumer's own style-refresh pass (fonts, colors, etc.) for every other frame
-- in the same call.
function nsProto:SetGradientOverlayColor(tex, r, g, b, alpha)
    if not tex then return end
    local top    = CreateColor(math.min(r + 0.06, 1), math.min(g + 0.06, 1), math.min(b + 0.06, 1), alpha)
    local bottom = CreateColor(math.max(r - 0.06, 0), math.max(g - 0.06, 0), math.max(b - 0.06, 0), alpha)
    pcall(tex.SetGradient, tex, "VERTICAL", top, bottom)
end

-- UI Factory: Card panel — a rounded, slightly recessed container used to visually group related
-- settings instead of leaving controls floating directly on the tab background. Draws a second,
-- 2px-larger, darker backdrop behind the card as a cheap "shadow" (WoW has no real blur/drop-
-- shadow primitive), then the card's own backdrop on top.
function nsProto:CreateCard(parent, title)
    local shadow = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    shadow:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    shadow:SetBackdropColor(0, 0, 0, 0.35)

    local card = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    card.shadow = shadow
    -- Anchor the shadow 2px outside the card's edges, one-way (shadow follows card, never the
    -- reverse). WoW resolves SetPoint anchors live against the target frame's current position/
    -- size, so this single pair of calls keeps the shadow tracking the card through every future
    -- SetSize/SetPoint the caller makes on `card` — no OnSizeChanged plumbing needed for
    -- positioning, and no risk of card and shadow ending up anchored to each other (which WoW
    -- rejects as a dependency loop). `card` itself is intentionally left unanchored/unsized here:
    -- per this function's contract, the caller sizes and positions the returned frame.
    shadow:SetPoint("TOPLEFT", card, "TOPLEFT", -2, 2)
    shadow:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 2, -2)

    self:SetPixelBackdrop(card, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    card:SetBackdropColor(0.08, 0.08, 0.08, 0.9)
    card:SetBackdropBorderColor(0, 0, 0, 1)

    -- `card` has no size yet at this point (the caller sizes it after CreateCard returns), so
    -- calling ApplyRoundedMask here immediately would hit its min-size guard and silently no-op,
    -- leaving the card permanently square. Re-apply on every OnSizeChanged instead --
    -- ApplyRoundedMask is documented as idempotent for exactly this reuse pattern -- so the mask
    -- is (re)established once the caller gives the card real dimensions, and stays correct if
    -- it's resized again later. Shadow's size is derived from card's via the anchors above, so
    -- its own OnSizeChanged fires in lockstep; re-mask it alongside card here rather than adding
    -- a second identical hook on shadow.
    card:HookScript("OnSizeChanged", function()
        self:ApplyRoundedMask(card, KAUI.CORNER_RADIUS_LG)
        self:ApplyRoundedMask(shadow, KAUI.CORNER_RADIUS_LG)
    end)

    -- shadow is a sibling of card (not its child, so it stays visually behind card without
    -- needing an explicit frame level), so it doesn't automatically follow card's Show/Hide.
    -- Keep it in sync explicitly so callers that hide the card don't leave a detached shadow
    -- floating on screen.
    card:HookScript("OnShow", function() shadow:Show() end)
    card:HookScript("OnHide", function() shadow:Hide() end)

    if title then
        card.titleText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        card.titleText:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
        card.titleText:SetText(title)
        self:RegisterLabel(card.titleText)
    end

    return card
end

-- Settings cards place their controls at fixed offsets made for the default text size. A flowed
-- card keeps those offsets at that size and moves rows down when larger text needs the room.
-- Opt-in per card: the council windows use the same slider and lay it out themselves.
local FLOW_BASE_SIZE = 12   -- up to this content size the built offsets are used as they are
local FLOW_GAP, FLOW_TOP, FLOW_BOTTOM = 4, 6, 12
local FLOW_RIGHT_COLUMN = 200 -- a control at or past this x sits in the right column
local SLIDER_TITLE_LIFT, SLIDER_BOX_HEIGHT = 4, 20
local SLIDER_ROOM = 230       -- a title in a two-column card ends before the right column

-- opts.chains  = { [widget] = { gap, widget, gap, widget, ... } } for what hangs below a widget
-- opts.rows    = { [widget] = y } when a control belongs to the row of a neighbour
-- opts.after   = function(card, big) for what the rows do not cover
-- Controls are read from the card on the first layout: one TOPLEFT anchor on the card itself.
function nsProto:FlowCard(card, opts)
    opts = opts or {}
    opts.card = card
    opts.minHeight = card:GetHeight()
    self.cardFlows = self.cardFlows or {}
    self.cardFlows[#self.cardFlows + 1] = opts
    card.flow = opts
    return card
end

local function textHeight(fs)
    local h = fs:GetStringHeight()
    if type(h) ~= "number" or h < 1 then return FLOW_BASE_SIZE end
    return h
end

local function partHeight(w)
    if w:GetObjectType() == "FontString" then return textHeight(w) end
    return w:GetHeight()
end

-- One line that must not wrap: the size steps down until it fits, never below the default or floor.
local function fitLine(fs, font, size, room, floor)
    fs:SetFont(font, size, "")
    while size > (floor or FLOW_BASE_SIZE) and fs:GetUnboundedStringWidth() > room do
        size = size - 1
        fs:SetFont(font, size, "")
    end
    return size
end

-- Wrapped text breaks between words only, so the longest word sets the largest size that fits.
local function fitWords(ns, holder, fs)
    local font, size = ns.lastFont, ns.lastContentSize
    local longest = ""
    for word in (fs:GetText() or ""):gmatch("%S+") do
        if #word > #longest then longest = word end
    end
    holder.wordProbe = holder.wordProbe or holder:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
    holder.wordProbe:Hide()
    holder.wordProbe:SetFont(font, size, "")
    holder.wordProbe:SetText(longest)
    fs:SetFont(font, fitLine(holder.wordProbe, font, size, fs:GetWidth()), "")
end

local function fitSliderBox(ns, s)
    local font, size = ns.lastFont, ns.lastContentSize
    if not font or size <= FLOW_BASE_SIZE then return end
    if not s.boxProbe then
        s.boxProbe = s:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
        s.boxProbe:Hide()
    end
    local room = s.valueText:GetWidth() - 8
    s.boxProbe:SetFont(font, size, "")
    local low, high = s:GetMinMaxValues()
    s.boxProbe:SetText(#tostring(low) > #tostring(high) and low or high)
    s.valueText:SetFont(font, fitLine(s.boxProbe, font, size, room), "")
end

-- Returns how far the slider reaches above and below its own top edge.
local function fitSlider(ns, s, room, big)
    local size = ns.lastContentSize
    local boxH = big and math.max(SLIDER_BOX_HEIGHT, size + 8) or SLIDER_BOX_HEIGHT
    local lift = big and math.ceil(boxH / 2) - 1 or SLIDER_TITLE_LIFT
    s.valueText:SetHeight(boxH)
    s.title:ClearAllPoints()
    s.title:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, lift)
    if big then
        fitLine(s.title, ns.lastFont, size, room)
        fitSliderBox(ns, s)
    end
    return lift + textHeight(s.title), boxH / 2 + 2
end

local function collectFlowItems(flow)
    local card, items = flow.card, {}
    local function consider(w)
        if w:GetNumPoints() ~= 1 then return end
        local point, rel, relPoint, x, y = w:GetPoint(1)
        if point ~= "TOPLEFT" or relPoint ~= "TOPLEFT" or (rel and rel ~= card) then return end
        local top = -y
        items[#items + 1] = {
            w = w, x = x, y = top, order = #items,
            row = flow.rows and flow.rows[w] or (w.isSettingsSlider and top - 16 or top),
        }
    end
    for _, child in ipairs({ card:GetChildren() }) do consider(child) end
    for _, region in ipairs({ card:GetRegions() }) do
        if region:GetObjectType() == "FontString" then consider(region) end
    end
    table.sort(items, function(a, b)
        if a.row ~= b.row then return a.row < b.row end
        return a.order < b.order
    end)
    return items
end

local function measureFlowItem(ns, flow, item, big)
    local w = item.w
    local width
    if w.isSettingsSlider then
        local room = math.min(SLIDER_ROOM, flow.card:GetWidth() - item.x - 10)
        item.above, item.below = fitSlider(ns, w, room, big)
        width = SLIDER_ROOM
    elseif w.isSettingsCheckbox then
        if big then fitWords(ns, w, w.text) end
        -- The label is centered on the pill, so a wrapped one grows both ways.
        local over = math.max(0, (textHeight(w.text) - w:GetHeight()) / 2)
        item.above, item.below = over, w:GetHeight() + over
        width = w:GetWidth() + 8 + w.text:GetWidth()
    else
        item.above = 0
        item.below = partHeight(w)
        width = w:GetWidth()
    end
    local chain = flow.chains and flow.chains[w]
    if chain then
        for i = 1, #chain, 2 do
            local link = chain[i + 1]
            item.below = item.below + chain[i] + partHeight(link)
        end
        width = flow.card:GetWidth()
    end
    item.right = item.x >= FLOW_RIGHT_COLUMN
    item.left = not item.right
    if item.left and item.x + width > 260 then item.right = true end
end

function nsProto:ReflowCard(card)
    local flow = card and card.flow
    if not flow or not self.lastFont then return end
    flow.items = flow.items or collectFlowItems(flow)
    local big = self.lastContentSize > FLOW_BASE_SIZE
    local items, shift, i = flow.items, 0, 1
    local leftEnd, rightEnd = FLOW_TOP - FLOW_GAP, FLOW_TOP - FLOW_GAP
    while i <= #items do
        local last = i
        while items[last + 1] and items[last + 1].row == items[i].row do last = last + 1 end
        -- One shift for the whole row, so both columns stay level.
        for k = i, last do
            local item = items[k]
            if item.w:IsShown() then
                measureFlowItem(self, flow, item, big)
                if big then
                    local top = item.y - item.above - FLOW_GAP
                    if item.left then shift = math.max(shift, leftEnd - top) end
                    if item.right then shift = math.max(shift, rightEnd - top) end
                end
            end
        end
        for k = i, last do
            local item = items[k]
            if item.w:IsShown() then
                item.w:ClearAllPoints()
                item.w:SetPoint("TOPLEFT", card, "TOPLEFT", item.x, -(item.y + shift))
                local bottom = item.y + shift + item.below
                if item.left then leftEnd = math.max(leftEnd, bottom) end
                if item.right then rightEnd = math.max(rightEnd, bottom) end
            end
        end
        i = last + 1
    end
    local h = flow.minHeight
    if big then h = math.max(h + shift, math.max(leftEnd, rightEnd) + FLOW_BOTTOM) end
    card:SetHeight(h)
    if flow.after then flow.after(card, big) end
end

function nsProto:ReflowCards()
    for _, flow in ipairs(self.cardFlows or {}) do self:ReflowCard(flow.card) end
end

-- Height of cards and headings stacked in one tab: numbers are gaps, the rest is measured.
function nsProto:StackHeight(stack)
    local total = 0
    for _, part in ipairs(stack) do
        if type(part) == "number" then
            total = total + part
        else
            total = total + partHeight(part)
        end
    end
    return total
end

-- Puts a heading inside a card built without one: what hangs on the card's top edge moves down.
-- Call it before FlowCard.
local CARD_HEADING_ROOM = 24
function nsProto:AddCardHeading(card, labelKey)
    local parts = { card:GetChildren() }
    for _, region in ipairs({ card:GetRegions() }) do
        if region:GetObjectType() == "FontString" then parts[#parts + 1] = region end
    end
    for _, w in ipairs(parts) do
        local point, rel, relPoint, x, y = w:GetPoint(1)
        if w:GetNumPoints() == 1 and point == relPoint and point:find("^TOP") and (not rel or rel == card) then
            w:ClearAllPoints()
            w:SetPoint(point, card, point, x, y - CARD_HEADING_ROOM)
        end
    end
    card:SetHeight(card:GetHeight() + CARD_HEADING_ROOM)
    card.heading = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.heading:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -14)
    return self:RegisterLabel(card.heading, labelKey)
end

-- Keeps a button's caption on one line between two insets: the menu size steps down to 10, and
-- what is still too long ends in dots. Follows a new caption and a new font.
local BUTTON_TEXT_FLOOR = 10
local function fitButtonText(ns, btn)
    if not ns.lastFont then return end
    fitLine(btn.text, ns.lastFont, ns.lastMenuSize, btn:GetWidth() - btn.fitInsets, BUTTON_TEXT_FLOOR)
end
function nsProto:KeepTextFit(btn, left, right, justify)
    btn.text:ClearAllPoints()
    btn.text:SetPoint("LEFT", btn, "LEFT", left, 0)
    btn.text:SetPoint("RIGHT", btn, "RIGHT", -right, 0)
    btn.text:SetJustifyH(justify or "CENTER")
    btn.text:SetWordWrap(false)
    btn.fitInsets = left + right
    self.fitButtons = self.fitButtons or {}
    self.fitButtons[#self.fitButtons + 1] = btn
    hooksecurefunc(btn.text, "SetText", function() fitButtonText(self, btn) end)
    btn:HookScript("OnSizeChanged", function() fitButtonText(self, btn) end)
    fitButtonText(self, btn)
end

-- A button that opens a menu to pick one value. The caption shows the current one, the menu marks it.
-- opts = {
--   labelKey, tooltipKey   the setting's name: the menu title, and "Name: value" as the caption
--   items      function returning { { value = , text = }, ... }
--   get, set   the current value, nil while the settings are not loaded / the picked value
--   textOf     function(value) for a value that is not in the list (optional)
--   emptyText  function returning the greyed line of an empty list (optional)
-- }
-- Values change outside the menu too (login, profile): call RefreshChoices after that.
local MENU_SCROLL_FROM, MENU_SCROLL_HEIGHT = 20, 400
function nsProto:CreateChoiceButton(parent, opts)
    local btn = self:LocaleButton(parent, opts.labelKey, opts.tooltipKey)
    btn.arrow = btn:CreateTexture(nil, "OVERLAY")
    btn.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Down")
    btn.arrow:SetSize(12, 12)
    btn.arrow:SetPoint("RIGHT", btn, "RIGHT", -6, -2)
    self:KeepTextFit(btn, 8, 22, "LEFT")

    function btn.RefreshChoice()
        local name, value = self:LocaleString(opts.labelKey) or "", opts.get()
        if value == nil then return btn.text:SetText(name) end
        local text
        for _, item in ipairs(opts.items()) do
            if item.value == value then text = item.text end
        end
        btn.text:SetText(name .. ": " .. (text or opts.textOf and opts.textOf(value) or tostring(value)))
    end
    btn:SetScript("OnClick", function()
        MenuUtil.CreateContextMenu(btn, function(_, root)
            local items = opts.items()
            root:CreateTitle(self:LocaleString(opts.labelKey))
            if #items == 0 and opts.emptyText then
                root:CreateButton(opts.emptyText(), function() end):SetEnabled(false)
            end
            if #items > MENU_SCROLL_FROM then root:SetScrollMode(MENU_SCROLL_HEIGHT) end
            for _, item in ipairs(items) do
                root:CreateRadio(item.text, function(v) return opts.get() == v end, function(v)
                    opts.set(v)
                    btn.RefreshChoice()
                end, item.value)
            end
        end)
    end)
    self.choiceButtons = self.choiceButtons or {}
    self.choiceButtons[#self.choiceButtons + 1] = btn
    btn.RefreshChoice()
    return btn
end

function nsProto:RefreshChoices()
    for _, btn in ipairs(self.choiceButtons or {}) do btn.RefreshChoice() end
end

-- A row of tabs and one panel per tab.
-- opts = {
--   host, panelHost   where the buttons sit; panelHost (default host) carries the panels
--   labelKeys         one locale key per tab
--   x, y              the row's top left on host, width its full width (default 500)
--   onShow            function(index) after a switch
-- }
-- Returns { buttons, panels, current } with Show(index), PlaceAt(y), and Reveal(widget), which opens
-- the tab a widget stands on. The caller shows the first tab.
local TAB_HEIGHT, TAB_GAP, TAB_INSET = 26, 7, 22
function nsProto:CreateTabs(opts)
    local tabs = { buttons = {}, panels = {} }
    local x, count = opts.x or 0, #opts.labelKeys
    local width = math.floor(((opts.width or 500) - (count - 1) * TAB_GAP) / count)
    function tabs.PlaceAt(y)
        for i, btn in ipairs(tabs.buttons) do
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", opts.host, "TOPLEFT", x + (i - 1) * (width + TAB_GAP), -y)
        end
    end
    function tabs.Refresh()
        for _, btn in ipairs(tabs.buttons) do btn:Refresh() end
    end
    function tabs.Show(index)
        tabs.current = index
        for i, panel in ipairs(tabs.panels) do panel:SetShown(i == index) end
        tabs.Refresh()
        -- Text on a closed tab may have answered with an old height.
        for _, flow in ipairs(self.cardFlows or {}) do
            if flow.card:GetParent() == tabs.panels[index] then self:ReflowCard(flow.card) end
        end
        if opts.onShow then opts.onShow(index) end
    end
    function tabs.Reveal(widget)
        local frame = widget
        while frame do
            for i, panel in ipairs(tabs.panels) do
                if frame == panel then
                    if i ~= tabs.current then tabs.Show(i) end
                    return true
                end
            end
            frame = frame:GetParent()
        end
        return false
    end
    for i, key in ipairs(opts.labelKeys) do
        local btn = self:CreateToggleChip(opts.host, "")
        btn:SetSize(width, TAB_HEIGHT)
        self:KeepTextFit(btn, TAB_INSET, TAB_INSET)
        self:BindLocale(btn, key)
        btn.Refresh = function()
            btn:PaintChip(i == tabs.current)
            if not btn.chipOn then btn.text:SetTextColor(0.8, 0.8, 0.8) end
        end
        btn:SetScript("OnClick", function() tabs.Show(i) end)
        tabs.buttons[i] = btn
        local panel = CreateFrame("Frame", nil, opts.panelHost or opts.host)
        panel:SetAllPoints()
        panel:Hide()
        tabs.panels[i] = panel
    end
    tabs.PlaceAt(opts.y or 0)
    self.tabStrips = self.tabStrips or {}
    self.tabStrips[#self.tabStrips + 1] = tabs
    return tabs
end

-- UI Factory: styled single-line EditBox matching the card look — dark inset fill, rounded
-- corners, subtle resting border, accent-colored border while focused. Registers the box with
-- this namespace for font updates and wires the common OnEscapePressed=ClearFocus behavior.
-- Caller sets size/point and its own OnTextChanged (and SetMaxLetters where needed). The rounded
-- mask is (re)applied on OnSizeChanged like CreateCard does, because the box has no size yet at
-- creation time and ApplyRoundedMask would silently no-op on it here.
-- Defined dot-style with an explicit `ns` receiver for the same reason as CreateModernButton
-- above: the focus-color callback below is conventionally named `self` for the edit box itself.
function nsProto.CreateStyledEditBox(ns, parent, name)
    -- Border lives on a sibling chrome Frame. Retail EditBoxes clip a BackdropTemplate along
    -- the bottom edge, so the focus colour cannot sit on the EditBox itself. Callers still
    -- SetSize/SetPoint the returned EditBox (Lua cannot replace those C methods in game);
    -- chrome follows via SetAllPoints so it stays aligned with the label above.
    local eb = CreateFrame("EditBox", name, parent)
    eb:SetAutoFocus(false)
    eb:SetTextInsets(10, 10, 0, 0)
    if eb.SetTextColor then eb:SetTextColor(1, 1, 1) end
    if eb.SetFontObject then eb:SetFontObject("GameFontHighlight") end

    local chrome = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    chrome:SetAllPoints(eb)
    chrome:EnableMouse(false)
    ns:SetPixelBackdrop(chrome, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    chrome:SetBackdropColor(0.03, 0.05, 0.08, 0.9)
    chrome:SetBackdropBorderColor(0.15, 0.2, 0.26, 1)
    if chrome.SetFrameLevel and eb.GetFrameLevel and eb.SetFrameLevel then
        local lvl = eb:GetFrameLevel() or 1
        chrome:SetFrameLevel(lvl)
        eb:SetFrameLevel(lvl + 1)
    end
    eb.kartChrome = chrome

    eb:HookScript("OnSizeChanged", function()
        ns:ApplyRoundedMask(chrome, KAUI.CORNER_RADIUS_LG)
    end)
    eb:HookScript("OnShow", function() chrome:Show() end)
    eb:HookScript("OnHide", function() chrome:Hide() end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function(self)
        local r, g, b = ns:AccentColor()
        chrome:SetBackdropBorderColor(r, g, b, 1)
    end)
    eb:SetScript("OnEditFocusLost", function(self)
        chrome:SetBackdropBorderColor(0.15, 0.2, 0.26, 1)
    end)
    ns:RegisterEditBox(eb)
    return eb
end

-- Generic single-line input dialog, replacing three near-identical hand-rolled dialogs (LC sync
-- target, officer note, save profile). Hand-rolled rather than StaticPopup because retail's
-- StaticPopup doesn't reliably expose its edit box to OnAccept.
-- opts = { title, okLabel, cancelLabel, allowEmpty, emptyMessage, maxLetters, initialText, onAccept }
-- okLabel/cancelLabel fall back to Blizzard's own localized ACCEPT/CANCEL strings if the consumer
-- doesn't supply its own -- this library has no locale table of its own to fall back to instead.
-- Defined dot-style with an explicit `ns` receiver for the same reason as CreateModernButton
-- above: the drag callbacks below are conventionally named `self` for the dialog frame itself.
-- The dialog itself is held on self.inputDialog, not a file-local: a file-local would be a single
-- dialog shared by every namespace, so after a split whichever namespace opened it first would
-- own its RegisterStrataFrame/RegisterEditBox registrations forever, and the second namespace's
-- font and frame-strata settings would never reach a dialog it doesn't actually own. Frame names
-- are derived from the namespace's own name for the same reason, rather than a hardcoded prefix.
function nsProto.ShowInputDialog(ns, opts)
    if not ns.inputDialog then
        local f = CreateFrame("Frame", ns.name .. "_InputDialog", UIParent, "BackdropTemplate")
        f:SetSize(300, 120)
        f:SetPoint("CENTER")
        ns:RegisterStrataFrame(f, true)
        ns:ApplyPopupArtwork(f)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        -- Clamped, like every Blizzard frame and like BuffChecker and the raidlead bar already were.
        -- Without it a window can be dragged past the edge of the game window -- reported from a live
        -- test in windowed mode on two monitors, where the desktop beyond the edge is real screen and
        -- there is nothing to stop the drag. KAUI.IsSavedPosOnScreen already refuses to RESTORE an
        -- off-screen position, so this is the other half: not getting there in the first place.
        f:SetClampedToScreen(true)
        f:SetScript("OnDragStart", function(self)
            self:StartMoving()
            ns:WatchDrag(self)
        end)
        f:SetScript("OnDragStop", function(self)
            ns:EndDragWatch(self)
            self:StopMovingOrSizing()
        end)
        table.insert(UISpecialFrames, f:GetName())

        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.title:SetPoint("TOP", 0, -14)
        f.title:SetWidth(270)
        f.title:SetWordWrap(true)

        f.editBox = ns:CreateStyledEditBox(f, ns.name .. "_InputDialogEditBox")
        f.editBox:SetSize(260, 26)
        f.editBox:SetPoint("TOP", 0, -46)
        f.editBox:SetFontObject("GameFontHighlightSmall")

        local function accept()
            local o = f.opts
            local text = KAUtil.TrimString(f.editBox:GetText() or "")
            if text == "" and not o.allowEmpty then
                if o.emptyMessage then UIErrorsFrame:AddMessage(o.emptyMessage, 1, 0.1, 0.1, 1, 3) end
                return
            end
            f:Hide()
            o.onAccept(text)
        end

        f.btnOK = ns:CreateModernButton(f, ACCEPT)
        f.btnOK:SetSize(120, 26)
        f.btnOK:SetPoint("BOTTOMLEFT", 15, 12)
        f.btnOK:SetScript("OnClick", accept)

        f.btnCancel = ns:CreateModernButton(f, CANCEL)
        f.btnCancel:SetSize(120, 26)
        f.btnCancel:SetPoint("BOTTOMRIGHT", -15, 12)
        f.btnCancel:SetScript("OnClick", function() f:Hide() end)

        f.editBox:SetScript("OnEnterPressed", accept)
        f.editBox:SetScript("OnEscapePressed", function() f:Hide() end)
        ns.inputDialog = f
    end
    local f = ns.inputDialog
    f.opts = opts
    f.title:SetText(opts.title)
    -- Re-set both button captions each show so they follow the consumer's own currently active
    -- language -- this addon lets the user pick a language independent of their WoW client
    -- locale, so a caption resolved from ACCEPT/CANCEL (the client's language) would show the
    -- wrong one whenever the two differ.
    f.btnOK.text:SetText(opts.okLabel or ACCEPT)
    f.btnCancel.text:SetText(opts.cancelLabel or CANCEL)
    f.editBox:SetMaxLetters(opts.maxLetters or 64)
    f.editBox:SetText(opts.initialText or "")
    if opts.hideCancel then
        f.btnCancel:Hide()
        f.btnOK:ClearAllPoints()
        f.btnOK:SetPoint("BOTTOM", f, "BOTTOM", 0, 12)
    else
        f.btnCancel:Show()
        f.btnOK:ClearAllPoints()
        f.btnOK:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 15, 12)
        f.btnCancel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -15, 12)
    end
    f:Show()
    f.editBox:SetFocus()
    if (opts.initialText or "") ~= "" then f.editBox:HighlightText() end
end

-- opts.store may be the settings table itself, or a zero-argument function that returns it.
-- Resolved fresh at every read/write instead of once at creation time: a consumer that builds
-- its widgets at file load time (as this addon's do, before its own ADDON_LOADED handler has
-- created the real SavedVariables table) would otherwise capture whatever opts.store was at that
-- moment -- typically nil -- and every click/drag afterwards would write into that same stale
-- capture forever. Passing a resolver function instead defers the lookup to callback time, which
-- is what the old key-string API did implicitly by reading a global inside the handler; a
-- consumer whose store already exists at creation time can keep passing the table directly.
local function ResolveStore(store)
    if type(store) == "function" then return store() end
    return store
end

-- opts = {
--   name             frame name, or nil for an anonymous frame
--   label            visible text
--   store            the table holding the setting, or a function returning it -- see ResolveStore above
--   key              the field inside store
--   y                TOPLEFT y offset
--   onChanged        called after the value changes; replaces the old direct UpdateStyles call
--   tooltip          tooltip body text
-- }
-- The settings table is passed per call rather than injected once into the library: after a
-- split there would be two stores and one setter, and the last consumer to initialise would
-- silently win.
-- Toggle-switch style: a pill-shaped track (34x16) with a round dot that slides between left
-- (off) and right (on). Still a real CheckButton under the hood so GetChecked/SetChecked and the
-- existing OnClick wiring below are unchanged for every call site.
-- Defined dot-style with an explicit `ns` receiver for the same reason as CreateModernButton
-- above: refreshVisual below is conventionally named `self` for the checkbox itself.
function nsProto.CreateSettingsCheckbox(ns, parent, opts)
    local cb = CreateFrame("CheckButton", opts.name, parent, "BackdropTemplate")
    cb:SetSize(34, 16)
    cb.isSettingsCheckbox = true
    cb:SetPoint("TOPLEFT", 20, opts.y)

    ns:SetPixelBackdrop(cb, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    cb:SetBackdropColor(0, 0, 0, 0.5)
    cb:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    -- Pill track is fully rounded: half its own height, which is below the too-small-to-round
    -- floor, so it needs its own mask call with a radius large enough to round the full end-caps
    -- rather than going through the generic small-corner path.
    ns:ApplyRoundedMask(cb, 8)

    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 8, 0)
    cb.text:SetText((opts.labelKey and ns:LocaleString(opts.labelKey)) or opts.label or "")
    ns:RegisterLabel(cb.text)

    -- Sliding dot: positioned left when unchecked, right when checked. Reused as the "checked
    -- texture" so WoW's own CheckButton show/hide-on-check logic still drives visibility, but its
    -- position (not just visibility) is updated in the click handler below.
    local dot = cb:CreateTexture(nil, "OVERLAY")
    dot:SetTexture("Interface\\Buttons\\WHITE8X8")
    dot:SetSize(12, 12)
    dot:SetPoint("LEFT", cb, "LEFT", 2, 0)
    cb:SetCheckedTexture(dot)
    ns:RegisterCheckVisual(dot)

    -- Checked texture only shows/hides by default; here it must always render (the dot represents
    -- "off" position too) — track color communicates on/off state.
    dot:Show()

    local function refreshVisual(self)
        dot:Show() -- override native CheckButton show/hide-on-check behavior; the dot must always
                   -- be visible, only its position communicates checked/unchecked state
        local checked = self:GetChecked()
        dot:ClearAllPoints()
        if checked then
            dot:SetPoint("RIGHT", self, "RIGHT", -2, 0)
        else
            dot:SetPoint("LEFT", self, "LEFT", 2, 0)
        end
        local r, g, bl = ns:AccentColor()
        -- The knub is always light so it reads on both the dark off-track and the accent on-track.
        -- ApplyStyle paints RegisterCheckVisual textures in accent; this runs after that and wins.
        if dot.SetColorTexture then dot:SetColorTexture(1, 1, 1, 1) end
        if checked then
            -- Full accent at high alpha: Darken+0.5 on a dark card made ON/OFF nearly identical.
            self:SetBackdropColor(r, g, bl, 0.95)
            self:SetBackdropBorderColor(r, g, bl, 1)
        else
            self:SetBackdropColor(0.22, 0.22, 0.22, 0.95)
            self:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
        end
    end

    cb:SetScript("OnClick", function(self)
        ResolveStore(opts.store)[opts.key] = self:GetChecked()
        refreshVisual(self)
        if opts.onChanged then opts.onChanged() end
    end)
    -- Profile load calls SetChecked, which does not fire OnClick. Keep the knub in sync.
    local rawSetChecked = cb.SetChecked
    function cb:SetChecked(value)
        rawSetChecked(self, value)
        refreshVisual(self)
    end
    -- Initial state (e.g. when the panel is first built, before any user click) still needs the
    -- dot in the correct position — CheckButton's own SetChecked (called elsewhere when settings
    -- load) doesn't fire OnClick, so hook OnShow as a catch-all.
    cb:HookScript("OnShow", function(self) refreshVisual(self) end)

    -- Exposes refreshVisual so ApplyStyle can re-sync this checkbox's track color to a
    -- freshly-changed accent color, the same way it already does for the dot (via this
    -- namespace's check-visual registry) and slider thumbs/glows (via its slider-thumb registry).
    cb.RefreshVisual = function() refreshVisual(cb) end
    ns:RegisterToggleCheckbox(cb)

    cb.tooltipText = (opts.tooltipKey and ns:LocaleString(opts.tooltipKey)) or opts.tooltip
    if opts.labelKey or opts.tooltipKey then ns:BindLocale(cb, opts.labelKey, opts.tooltipKey) end
    cb:SetScript("OnEnter", function(self)
        if not self.tooltipText then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.text:GetText() or "", 1, 1, 1)
        GameTooltip:AddLine(self.tooltipText, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return cb
end

-- opts = {
--   name             frame name, or nil for an anonymous frame
--   label            visible text
--   min, max         value range
--   store            the table holding the setting, or a function returning it -- see ResolveStore above
--   key              the field inside store
--   y                TOPLEFT y offset (the label sits 16px above this)
--   tooltip          tooltip body text
--   onChanged        called after the value changes. A slider that needs no reaction simply omits
--                    it -- there is no separate opt-out flag, and there must not be one: the
--                    former skipStyleRefresh existed to suppress a hardcoded UpdateStyles call
--                    that no longer exists, and had quietly become a switch that swallowed the
--                    caller's own callback with no error and no symptom (B9).
-- }
-- Defined dot-style with an explicit `ns` receiver for the same reason as CreateModernButton
-- above: the OnValueChanged/OnShow/OnEnter callbacks below are conventionally named `self` for
-- the slider itself.
function nsProto.CreateSettingsSlider(ns, parent, opts)
    local s = CreateFrame("Slider", opts.name, parent, "BackdropTemplate")
    -- Track is only the slider's own width so the thumb does not travel under the number box.
    -- The box hangs to the right; do not clip it to the 4px-tall track.
    s:SetSize(140, 4)
    s.isSettingsSlider = true
    if s.SetClipsChildren then s:SetClipsChildren(false) end
    -- The track stays a 4px line; the thumb and glow draw larger. WoW hit-tests the slider
    -- FRAME, not the thumb texture, so a 4px frame is nearly ungrabbable — you aim at the
    -- circle and miss. Expand the hit rect to the glow without moving the track or the box.
    s:SetHitRectInsets(0, 0, -10, -10)
    s:SetPoint("TOPLEFT", 20, opts.y - 16) -- 16px space reserved for the label above
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(opts.min, opts.max)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)

    ns:SetPixelBackdrop(s, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    s:SetBackdropColor(0, 0, 0, 0.5)
    s:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    ns:ApplyRoundedMask(s, 2) -- track is only 4px tall; skips rounding via the min-size guard, kept for future-proofing if track height changes

    s.title = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.title:SetPoint("BOTTOMLEFT", s, "TOPLEFT", 0, 4)
    s.title:SetText((opts.labelKey and ns:LocaleString(opts.labelKey)) or opts.label or "")
    ns:RegisterLabel(s.title)

    s.valueText = CreateFrame("EditBox", nil, s, "BackdropTemplate")
    s.valueText:SetPoint("LEFT", s, "RIGHT", 8, 0)
    s.valueText:SetSize(44, 20)
    s.valueText:SetFontObject("GameFontHighlightSmall")
    s.valueText:SetJustifyH("CENTER")
    s.valueText:SetAutoFocus(false)
    s.valueText:SetTextInsets(4, 4, 0, 0)
    ns:SetPixelBackdrop(s.valueText, {
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    s.valueText:SetBackdropColor(0.03, 0.05, 0.08, 0.9)
    s.valueText:SetBackdropBorderColor(0.15, 0.2, 0.26, 1)
    ns:RegisterEditBox(s.valueText)

    if opts.valueIsText then
        s.valueText:EnableMouse(false)
        s.valueText:EnableKeyboard(false)
    else
        s.valueText:SetNumeric(true)
        local function commit(self)
            local typed = tonumber(self:GetText())
            if typed then
                -- Clamp rather than reject: someone typing 500 into a 50-150 slider means "as far
                -- as it goes", and silently discarding the entry would just look broken.
                s:SetValue(math.max(opts.min, math.min(opts.max, math.floor(typed))))
            end
            -- Always re-render from the slider's actual value, so a rejected or clamped entry can
            -- never leave a number on screen that the setting does not hold.
            self:SetText(math.floor(s:GetValue()))
            self:ClearFocus()
        end
        s.valueText:SetScript("OnEnterPressed", commit)
        s.valueText:SetScript("OnEditFocusLost", commit)
        s.valueText:SetScript("OnEscapePressed", function(self)
            self:SetText(math.floor(s:GetValue()))
            self:ClearFocus()
        end)
        s.valueText:HookScript("OnEditFocusGained", function(self)
            local r, g, b = ns:AccentColor()
            self:SetBackdropBorderColor(r, g, b, 1)
        end)
        s.valueText:HookScript("OnEditFocusLost", function(self)
            self:SetBackdropBorderColor(0.15, 0.2, 0.26, 1)
        end)
    end

    -- Soft glow behind the thumb, hidden by default, faded in on hover/drag via alpha rather
    -- than Show/Hide so it never fights another script over the frame's visibility. WHITE8X8 is
    -- a square: without the same circle mask as the thumb, hover paints a box around the knob.
    local glow = s:CreateTexture(nil, "BACKGROUND")
    glow:SetSize(24, 24)
    glow:SetTexture("Interface\\Buttons\\WHITE8X8")
    glow:SetAlpha(0)
    ns:RegisterSliderThumb(glow) -- colored alongside the thumb in ApplyStyle

    local thumb = s:CreateTexture(nil, "ARTWORK")
    thumb:SetSize(14, 14)
    thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
    s:SetThumbTexture(thumb)
    ns:RegisterSliderThumb(thumb)
    local function maskAsCircle(tex)
        local mask = s:CreateMaskTexture(nil, "OVERLAY")
        local maskOk = pcall(function()
            mask:SetTexture("Interface\\Masks\\CircleMaskScalable", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(tex)
            tex:AddMaskTexture(mask)
        end)
        if not maskOk then mask:Hide() end
        return maskOk
    end
    maskAsCircle(thumb)
    if not maskAsCircle(glow) then glow:SetAlpha(0) end

    local function positionGlow()
        glow:ClearAllPoints()
        glow:SetPoint("CENTER", thumb, "CENTER")
    end

    s:SetScript("OnValueChanged", function(self, value)
        local val = math.floor(value)
        ResolveStore(opts.store)[opts.key] = val
        self.valueText:SetText(val)
        positionGlow()
        if opts.onChanged then opts.onChanged() end
    end)
    s:SetScript("OnEnter", function() glow:SetAlpha(0.35) end)
    s:SetScript("OnLeave", function() if not s.isDragging then glow:SetAlpha(0) end end)
    s:HookScript("OnMouseDown", function() s.isDragging = true; glow:SetAlpha(0.5) end)
    s:HookScript("OnMouseUp", function() s.isDragging = false; glow:SetAlpha(0) end)

    -- A slider whose saved value equals its minimum never fires OnValueChanged (SetValue(min) is a
    -- no-op on a fresh slider), so valueText would stay blank until the first drag. Populate it on
    -- show from the current value.
    s:HookScript("OnShow", function(self)
        self.valueText:SetText(math.floor(self:GetValue()))
    end)

    s.tooltipText = (opts.tooltipKey and ns:LocaleString(opts.tooltipKey)) or opts.tooltip
    if opts.labelKey or opts.tooltipKey then ns:BindLocale(s, opts.labelKey, opts.tooltipKey) end
    s:HookScript("OnEnter", function(self)
        if not self.tooltipText then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.title:GetText() or "", 1, 1, 1)
        GameTooltip:AddLine(self.tooltipText, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    s:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return s
end

-- opts = { store, rKey, gKey, bKey, onApply }
-- onApply runs after both the live-update and the cancel path, so the consumer restyles
-- itself instead of the library reaching into the addon.
function nsProto:OpenColorPicker(opts)
    -- The ORIGINAL 0-100 integers are kept for the cancel path below, not re-derived from the
    -- 0-1 values handed to the picker: round-tripping through /100 and math.floor(x*100) loses
    -- a whole unit for 29, 57 and 58 (binary floating point), so cancelling silently darkened
    -- the colour instead of restoring exactly what was there.
    local store = opts.store
    local origR = store[opts.rKey] or 100
    local origG = store[opts.gKey] or 100
    local origB = store[opts.bKey] or 100
    local startR, startG, startB = origR / 100, origG / 100, origB / 100

    local function onUpdate()
        local r, g, b
        if ColorPickerFrame.GetColorRGB then
            r, g, b = ColorPickerFrame:GetColorRGB()
        end
        if not r then return end
        -- Round (+0.5), don't truncate: the picker returns 0-1 floats and plain flooring drops
        -- a full unit off most of them (0.29 * 100 is 28.999…), so every pick drifted darker.
        store[opts.rKey] = math.floor(r * 100 + 0.5)
        store[opts.gKey] = math.floor(g * 100 + 0.5)
        store[opts.bKey] = math.floor(b * 100 + 0.5)
        if opts.onApply then opts.onApply() end
    end

    local function onCancel()
        store[opts.rKey] = origR
        store[opts.gKey] = origG
        store[opts.bKey] = origB
        if opts.onApply then opts.onApply() end
    end

    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = startR, g = startG, b = startB,
            swatchFunc = onUpdate,
            cancelFunc = onCancel,
        })
    end
end

local function refitButtons(ns)
    for _, btn in ipairs(ns.fitButtons or {}) do fitButtonText(ns, btn) end
    for _, tabs in ipairs(ns.tabStrips or {}) do tabs.Refresh() end
end

-- Applies font and accent colour across every registered widget. Everything consumer-specific
-- -- window alpha, window scale, the minimap icon tint, a particular window's title font --
-- stays in the consumer's own UpdateStyles.
function nsProto:ApplyStyle(spec)
    local font        = spec.font
    local menuSize    = spec.menuSize or 11
    local contentSize = spec.contentSize or 12

    self.accent = spec.accent or self.accent
    local r, g, b = self.accent[1], self.accent[2], self.accent[3]

    self.background = spec.background or self.background

    if spec.strata then
        self.strata = spec.strata
        self:ApplyFrameStrata()
    end

    -- Remembered so a widget created LATER can be styled the moment it registers -- see
    -- RegisterLabel. Without this, anything built lazily (loot-history rows, for instance) keeps
    -- Blizzard's default font until the next settings change happens to restyle it.
    self.lastFont, self.lastMenuSize, self.lastContentSize = font, menuSize, contentSize

    for _, fs in ipairs(self.buttonTexts) do fs:SetFont(font, menuSize, "") end
    for _, eb in ipairs(self.editBoxes) do
        eb:SetFont(font, contentSize, "")
        if eb.SetTextColor then eb:SetTextColor(1, 1, 1) end
    end
    for _, fs in ipairs(self.labels) do fs:SetFont(font, contentSize, "") end
    for _, fs in ipairs(self.headings or {}) do
        fs:SetFont(font, menuSize + HEADING_EXTRA, "")
        if fs.SetTextColor then fs:SetTextColor(1, 1, 1) end
    end
    for _, fs in ipairs(self.closeButtonTexts) do fs:SetFont(font, CLOSE_BUTTON_GLYPH_SIZE, "OUTLINE") end

    for _, tex in ipairs(self.sliderThumbs) do tex:SetColorTexture(r, g, b, 1) end
    for _, tex in ipairs(self.checkVisuals) do tex:SetColorTexture(r, g, b, 1) end
    for _, tex in ipairs(self.accentLines) do tex:SetColorTexture(r, g, b, 0.6) end
    for _, entry in ipairs(self.accentTextures) do entry[1]:SetColorTexture(r, g, b, entry[2]) end

    -- Not simple SetColorTexture calls: these depend on Darken() with different amounts and on
    -- the widget's current checked/active state, so they cannot fold into the loops above.
    for _, btn in ipairs(self.tabButtons) do
        if btn.RefreshActiveColor then btn:RefreshActiveColor() end
        if btn.RefreshModuleChipColor then btn:RefreshModuleChipColor() end
    end
    for _, cb in ipairs(self.toggleCheckboxes) do
        if cb.RefreshVisual then cb:RefreshVisual() end
    end
    refitButtons(self)
    self:RefreshSwatches()
    self:ReflowCards()
end
