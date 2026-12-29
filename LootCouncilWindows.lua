-- Shared chrome for the three council windows. The vote window uses the full
-- header. Panel and trade still call Dress with no options, and that path
-- stays the old movable frame: a later rebuild opts in.
local addonName, KART = ...
if KART.IS_FOREVER then return end

local KAUI = LibStub("KAUI-1.0")
local KAUtil = LibStub("KAUtil-1.0")
local KASC = LibStub("KASC-1.0")

KART.LCWindows = KART.LCWindows or {}
local LCWindows = KART.LCWindows

-- Same border the history export uses. Copied here rather than shared: the
-- three council windows are the only callers, and the table is not logic.
local WINDOW_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
}

local tracked = {}
local sampleLabel, sampleBtn

local function Text(key)
    local pack = KART.L
    local line = pack and pack[key]
    if type(line) == "string" then return line end
    return key
end

local function UI()
    return KART.UI
end

local function PaintBackdrop(window, bg, border)
    local ui = UI()
    if not ui or not ui.SetPixelBackdrop then return end
    ui:SetPixelBackdrop(window, WINDOW_BACKDROP)
    -- Region:SetBackdropColor has no single widget page; the call is the
    -- backdrop setter SetPixelBackdrop already uses.
    window:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    window:SetBackdropBorderColor(border[1], border[2], border[3], border[4])
end

-- GetUnboundedStringWidth is FontString.lua:134. GetStringWidth
-- (FontString.lua:115) stops at the box once wrapping is off, so a line
-- that was narrowed would stay narrowed. The full width is the one to trust.
function LCWindows.TextWidth(fs)
    if not fs then return 0 end
    local w
    if fs.GetUnboundedStringWidth then w = fs:GetUnboundedStringWidth() end
    if type(w) ~= "number" or w < 1 then
        w = fs.GetStringWidth and fs:GetStringWidth() or 0
    end
    if type(w) ~= "number" or w < 0 then return 0 end
    return w
end

-- A list that now shows something else starts at the top. Call it before UpdateScrollVisibility.
function LCWindows.TopFor(scroll, key)
    if scroll._lcTopFor == key then return end
    scroll._lcTopFor = key
    scroll:SetVerticalScroll(0)
end

-- One anchor plus an explicit size. A glyph wider than the 26px button would
-- stick into its neighbour, so the drawn width is capped.
-- FontString:SetWordWrap is FontString.lua:245. SetSize is ScriptRegionResizing.lua:77.
function LCWindows.FitText(fs, maxW, height)
    if not fs then return 0 end
    if not fs._lcKind then fs._lcKind = "text" end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    local w = LCWindows.TextWidth(fs)
    if w < 1 then w = 1 end
    if type(maxW) == "number" and w > maxW then w = maxW end
    local h = height
    if type(h) ~= "number" or h < 1 then
        h = fs.GetStringHeight and fs:GetStringHeight() or 14
    end
    if type(h) ~= "number" or h < 1 then h = 14 end
    fs:SetSize(w, h)
    return w
end

-- The title keeps its full width when the row has room. Spare room goes to
-- the suffix. A title that itself does not fit is the one that gets capped,
-- and then the suffix is hidden.
function LCWindows.FitTitle(title, tag, room, height)
    local titleFull = LCWindows.TextWidth(title)
    local tagOn = tag and tag.IsShown and tag:IsShown()
    local tagFull = tagOn and LCWindows.TextWidth(tag) or 0
    local gap = tagFull > 0 and 6 or 0
    if type(room) ~= "number" or room < 1 then room = titleFull + gap + tagFull end
    local titleW, tagW
    if titleFull + gap + tagFull <= room + 0.01 then
        titleW, tagW = titleFull, tagFull
    elseif titleFull <= room then
        titleW = titleFull
        tagW = room - titleFull - gap
        if tagW < 1 then tagW = 0 end
    else
        titleW, tagW = room, 0
    end
    if titleW < 1 then titleW = 1 end
    LCWindows.FitText(title, titleW, height)
    if tagOn then
        if tagW < 1 then
            tag:Hide()
        else
            LCWindows.FitText(tag, tagW, height)
            tag:Show()
        end
    end
    return titleW, tagW
end

local function FitGlyph(btn)
    local text = btn and btn.text
    if not text then return end
    text._lcKind = "text"
    LCWindows.FitText(text, 16, text.GetStringHeight and text:GetStringHeight() or 20)
end

-- Minimized is the saved key. Escape and the close button do not write it.
-- Only the minimize button does. _lcBar is the bar that × leaves while the
-- window has something left to do. It is not saved and ends with the next Show.
function LCWindows.Minimized(frame)
    if not frame then return false end
    if frame._lcBar then return true end
    local key = frame._lcMinKey
    if not key or type(KART_Settings) ~= "table" then return false end
    return KART_Settings[key] == true
end

function LCWindows.SetMinimized(frame, on)
    if not frame then return end
    local want = on and true or false
    frame._lcBar = nil
    local key = frame._lcMinKey
    if key and type(KART_Settings) == "table" then
        KART_Settings[key] = want
    end
    frame.minimized = want
    local btn = frame.minBtn
    if btn and btn.text then
        btn.text:SetText(on and "+" or "–")
        FitGlyph(btn)
        btn.tooltipText = Text(on and "LC_TIP_RESTORE" or "LC_TIP_MIN")
    end
    if frame._lcRelayout then frame._lcRelayout() end
end

-- The rule for × on every council window. _lcPending says whether something is
-- left to do. _lcBarStays is the vote window: its bar has no close until then.
function LCWindows.CloseKeepsBar(frame)
    if not frame._lcPending or not frame._lcPending() then return false end
    return frame._lcBarStays == true or not LCWindows.Minimized(frame)
end

function LCWindows.Close(frame)
    if not LCWindows.CloseKeepsBar(frame) then
        frame:Hide()
    elseif not LCWindows.Minimized(frame) then
        frame._lcBar = true
        frame._lcRelayout()
    end
end

-- The bar that × left goes once nothing is left to do. A saved bar stays.
local function DropDoneBars()
    for i = 1, #tracked do
        local frame = tracked[i]
        if frame._lcBar and not frame._lcPending() then LCWindows.Close(frame) end
    end
end

-- A minimized bar drops its name from UISpecialFrames on the next frame, so
-- the next Escape reaches the game menu. The saved key stays as it was.
--
-- CloseAllWindows is Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua:1179 (Gethe wow-ui-source, live).
-- It calls CloseWindows, and CloseWindows securecalls CloseSpecialWindows at
-- :1172. CloseSpecialWindows is defined at :1110 and walks UISpecialFrames
-- with pairs, hiding each shown frame. Escape is registered at :1194 with
-- RegisterGameMenuEscHandler(..., CloseAllWindows). CloseAllWindows_WithExceptions
-- at :1190 is the loss-of-control path and calls the same CloseAllWindows.
-- table.remove inside the Hide that walk just called shifts the next name
-- out, so one Escape would skip the trade window. The name comes off on the
-- next frame. A second call while that drop is waiting does not schedule
-- another, and putting the name back cancels the drop. C_Timer.After is
-- UITimerDocumentation.lua:8.
local escapeDrop = {}

local function DropEscapeName(name)
    escapeDrop[name] = nil
    if type(UISpecialFrames) ~= "table" then return end
    -- tDeleteItem is TableUtil.lua.annotated.lua:60. It removes every copy.
    tDeleteItem(UISpecialFrames, name)
end

function LCWindows.SetEscape(frame, on)
    if not frame or not frame.GetName then return end
    local name = frame:GetName()
    if type(name) ~= "string" or name == "" then return end
    if type(UISpecialFrames) ~= "table" then return end
    if on then
        escapeDrop[name] = nil
        -- tInsertUnique is TableUtil.lua.annotated.lua:229. Nil means it was already there.
        tInsertUnique(UISpecialFrames, name)
        return
    end
    if escapeDrop[name] then return end
    -- tIndexOf is TableUtil.lua.annotated.lua:72.
    if tIndexOf(UISpecialFrames, name) then
        escapeDrop[name] = true
        C_Timer.After(0, function()
            if escapeDrop[name] then DropEscapeName(name) end
        end)
    end
end

-- Saved point only when it is still reachable. Otherwise the design anchor.
-- SetPoint is ScriptRegionResizing.lua:63.
function LCWindows.PlaceDefault(frame)
    if not frame then return end
    local pos
    local key = frame._lcPosKey
    if key and type(KART_Settings) == "table" then pos = KART_Settings[key] end
    frame:ClearAllPoints()
    if type(pos) == "table" and KAUI.IsSavedPosOnScreen(pos.x, pos.y) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
        return
    end
    frame:SetPoint("TOPLEFT", UIParent, "CENTER", frame._lcDefX or 0, frame._lcDefY or 0)
end

local function Track(frame)
    for i = 1, #tracked do
        if tracked[i] == frame then return end
    end
    tracked[#tracked + 1] = frame
end

function LCWindows.ResetPos()
    if type(KART_Settings) == "table" then
        KART_Settings.lcVotePos = nil
        KART_Settings.lcPanelPos = nil
        KART_Settings.lcTradePos = nil
        KART_Settings.lcVoteMin = false
        KART_Settings.lcPanelMin = false
        KART_Settings.lcTradeMin = false
        KART_Settings.lcHistoryMin = false
        -- The history window too: a point or a scale that has grown past the
        -- screen comes back with the other three.
        KART_Settings.lcHistoryWindowPos = nil
        KART_Settings.lcHistoryScale = 100
    end
    for i = 1, #tracked do
        local frame = tracked[i]
        frame._lcBar = nil
        LCWindows.PlaceDefault(frame)
        if frame._lcRelayout then frame._lcRelayout() end
    end
end

local function SavePos(window)
    local key = window._lcPosKey
    if not key or type(KART_Settings) ~= "table" then return end
    -- GetLeft is ScriptRegion.lua:60. GetTop is ScriptRegion.lua:98.
    local x, y = window:GetLeft(), window:GetTop()
    if type(x) ~= "number" or type(y) ~= "number" then return end
    KART_Settings[key] = { x = x, y = y }
end

-- A drag and a click both end in OnMouseUp. The drag flag stays set until
-- that mouse-up, so releasing a drag does not also expand the bar.
local function ArmSavedDrag(window)
    window:SetScript("OnDragStart", function(self)
        self._lcDragged = true
        self:StartMoving()
        local ui = UI()
        if ui and ui.WatchDrag then ui:WatchDrag(self) end
    end)
    window:SetScript("OnDragStop", function(self)
        local ui = UI()
        if ui and ui.EndDragWatch then ui:EndDragWatch(self) end
        self:StopMovingOrSizing()
        SavePos(self)
    end)
    window:SetScript("OnMouseUp", function(self)
        if self._lcDragged then
            self._lcDragged = false
            return
        end
        if LCWindows.Minimized(self) then
            LCWindows.SetMinimized(self, false)
        end
    end)
end

local function ArmPlainDrag(window)
    window:SetScript("OnDragStart", function(self)
        self:StartMoving()
        local ui = UI()
        if ui and ui.WatchDrag then ui:WatchDrag(self) end
    end)
    window:SetScript("OnDragStop", function(self)
        local ui = UI()
        if ui and ui.EndDragWatch then ui:EndDragWatch(self) end
        self:StopMovingOrSizing()
    end)
end

local function EnsureChrome(window)
    if window._lcChrome then return end
    window:SetMovable(true)
    window:EnableMouse(true)
    -- Frame:SetClampedToScreen is Frame.lua:412. RegisterForDrag is Frame.lua:363.
    window:SetClampedToScreen(true)
    window:RegisterForDrag("LeftButton")
    window._lcChrome = true
end

local function CloseButton(window, x, y)
    local ui = UI()
    if not ui or not ui.CreateHeaderIconButton then return nil end
    local btn = window.close
    if not btn then
        btn = ui:CreateHeaderIconButton(window, "×", function() LCWindows.Close(window) end)
        window.close = btn
        window.closeBtn = btn
        btn._lcKind = "button"
    end
    btn:ClearAllPoints()
    btn:SetPoint("TOPRIGHT", window, "TOPRIGHT", x, y)
    FitGlyph(btn)
    return btn
end

local function MinButton(window, closeBtn)
    local ui = UI()
    if not ui or not ui.CreateHeaderIconButton or not closeBtn then return nil end
    local btn = window.minBtn
    if not btn then
        btn = ui:CreateHeaderIconButton(window, "–", function()
            LCWindows.SetMinimized(window, not LCWindows.Minimized(window))
        end)
        window.minBtn = btn
        btn._lcKind = "button"
        btn.tooltipText = Text("LC_TIP_MIN")
    end
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    FitGlyph(btn)
    return btn
end

local function EnsureTitle(window, titleKey)
    if window.title then return window.title end
    local title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title._lcKind = "text"
    -- FontString:SetJustifyH is FontString.lua:182.
    if title.SetJustifyH then title:SetJustifyH("LEFT") end
    local ui = UI()
    if ui and ui.RegisterLabel then ui:RegisterLabel(title, titleKey) end
    title:SetText(Text(titleKey))
    window.title = title
    return title
end

-- The caller may set the same fields before Dress. Options fill whatever
-- is still empty, so an older call that only passes a title keeps working.
local function TakeOpts(window, opts)
    if type(opts) ~= "table" then return end
    if type(opts.posKey) == "string" then window._lcPosKey = opts.posKey end
    if type(opts.minKey) == "string" then window._lcMinKey = opts.minKey end
    if type(opts.minWidth13) == "number" then window._lcMinW13 = opts.minWidth13 end
    if type(opts.minWidth20) == "number" then window._lcMinW20 = opts.minWidth20 end
    if type(opts.width) == "number" then window._lcWidth = opts.width end
    if type(opts.anchor) == "table" then
        if type(opts.anchor.x) == "number" then window._lcDefX = opts.anchor.x end
        if type(opts.anchor.y) == "number" then window._lcDefY = opts.anchor.y end
    end
    if opts.escape == true and not window._lcEscape and KART.RegisterEscapeFrame then
        window._lcEscape = true
        KART.RegisterEscapeFrame(window)
    end
end

-- No options: today's panel and trade. Options: the design header.
function LCWindows.Dress(window, opts)
    if not window then return end
    EnsureChrome(window)
    if not opts then
        if window._lcPlain then return end
        ArmPlainDrag(window)
        PaintBackdrop(window, { 0.05, 0.05, 0.05, 0.92 }, { 0, 0, 0, 1 })
        CloseButton(window, -4, -4)
        window._lcPlain = true
        return
    end
    if window._lcDressed then return end
    TakeOpts(window, opts)
    ArmSavedDrag(window)
    local ui = UI()
    if ui and ui.ApplyPopupArtwork then ui:ApplyPopupArtwork(window) end
    if ui and ui.RegisterStrataFrame then ui:RegisterStrataFrame(window) end
    if ui and ui.AddShowFade then ui:AddShowFade(window) end
    PaintBackdrop(window, { 0.06, 0.06, 0.07, 0.94 }, { 0.18, 0.18, 0.22, 1 })
    local closeBtn = CloseButton(window, -6, -4)
    MinButton(window, closeBtn)
    EnsureTitle(window, opts.titleKey)
    if ui and ui.CreateHeaderLine and not window.headerLine then
        ui:CreateHeaderLine(window, -34)
    end
    Track(window)
    window._lcDressed = true
    LCWindows.PlaceHeaderButtons(window, LCWindows.Metrics().headerH)
end

local function LineOf(fs, fallback)
    if not fs or not fs.GetStringHeight then return fallback end
    local ok, h = pcall(fs.GetStringHeight, fs)
    if not ok or type(h) ~= "number" or h < 1 then return fallback end
    return math.ceil(h)
end

local function EnsureSamples()
    if sampleLabel then return end
    sampleLabel = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sampleLabel:SetText("Ag")
    sampleLabel:Hide()
    sampleBtn = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sampleBtn:SetText("Ag")
    sampleBtn:Hide()
    local ui = UI()
    if ui and ui.RegisterLabel then ui:RegisterLabel(sampleLabel) end
    if ui and ui.RegisterButtonText then ui:RegisterButtonText(sampleBtn) end
end

function LCWindows.Metrics()
    EnsureSamples()
    local lineH = LineOf(sampleLabel, 14)
    local btnLineH = LineOf(sampleBtn, 12)
    local subH = math.max(11, lineH - 2)
    local headerH = math.max(34, lineH + 18)
    local btnH = math.max(24, btnLineH + 10)
    -- Column widths are drawn for the default content font of 12 and grow with it.
    local _, size = sampleLabel:GetFont()
    local m = {
        grow = math.max(1, (tonumber(size) or 12) / 12),
        lineH = lineH,
        subH = subH,
        btnLineH = btnLineH,
        headerH = headerH,
        btnH = btnH,
        editH = math.max(22, lineH + 8),
        rowH = math.max(26, lineH + 8),
        tableHeadH = math.max(24, lineH + 10),
        dropRowH = math.max(46, lineH + subH + 16),
        dropHeadH = math.max(58, lineH + subH + 26),
        actionBarH = math.max(40, btnH + 16),
        scrollTrackW = 14,
        badgeH = math.max(20, lineH + 6),
    }
    LCWindows.last = m
    return m
end

function LCWindows.MinWidth(frame, metrics)
    local m = metrics or LCWindows.Metrics()
    if not frame then return 0 end
    if m.headerH >= 40 then return frame._lcMinW20 or 0 end
    return frame._lcMinW13 or 0
end

-- Close and minimize sit on the header midline. TOPRIGHT -4 put the glyph
-- top on the same line only while the header was 34px tall.
-- SetPoint is ScriptRegionResizing.lua:63.
function LCWindows.PlaceHeaderButtons(frame, headerH)
    if not frame then return end
    local closeBtn = frame.close or frame.closeBtn
    if not closeBtn then return end
    local y = -(tonumber(headerH) or 34) / 2
    closeBtn:ClearAllPoints()
    closeBtn:SetPoint("RIGHT", frame, "TOPRIGHT", -6, y)
    if frame.minBtn then
        frame.minBtn:ClearAllPoints()
        frame.minBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    end
end

-- Minimized windows take the accent edge. An open window uses the quiet border.
function LCWindows.PaintBorder(frame, minimized)
    if not frame or not frame._lcDressed or not frame.SetBackdropBorderColor then return end
    frame.minimized = minimized and true or false
    if minimized then
        local r, g, b = 0.45, 0.55, 0.85
        local ui = UI()
        if ui and ui.AccentColor then r, g, b = ui:AccentColor() end
        frame:SetBackdropBorderColor(r, g, b, 0.8)
        return
    end
    frame:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
end

-- Cap a left-anchored title so it stops `gap` px before `stop`, after leaving
-- `reserved` px for a tag that sits between them.
function LCWindows.CapTitle(title, stop, gap, height, reserved)
    if not title then return 0 end
    local left = title.GetLeft and title:GetLeft()
    local edge = stop and stop.GetLeft and stop:GetLeft()
    local room
    if type(left) == "number" and type(edge) == "number" then
        room = edge - left - (gap or 6) - (reserved or 0)
    end
    if type(room) ~= "number" or room < 1 then
        room = LCWindows.TextWidth(title)
        if room < 1 then room = 1 end
    end
    return LCWindows.FitText(title, room, height)
end

function LCWindows.MoveHeaderLine(frame, headerH)
    local line = frame and frame.headerLine
    if not line then return end
    line:ClearAllPoints()
    local ui = UI()
    if ui and ui.PinPixelLine then
        ui:PinPixelLine(line)
    else
        line:SetHeight(1)
    end
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -headerH)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -headerH)
end

-- FontString:SetFont is FontString.lua:161. The pill is measured after this,
-- or it keeps the template width and clips the word.
local function ApplyBadgeFont(label)
    local style = UI()
    if not label or not label.SetFont or not style then return end
    local font = style.lastFont
    if type(font) ~= "string" or font == "" then return end
    local size = style.lastContentSize
    if type(size) ~= "number" or size < 1 then size = 13 end
    label:SetFont(font, size, "")
end

-- GetUnboundedStringWidth is FontString.lua:134. GetStringWidth
-- (FontString.lua:115) is the width already limited by the line's box.
local function BadgeTextWidth(label)
    local tw = 0
    if label and label.GetUnboundedStringWidth then
        tw = label:GetUnboundedStringWidth()
    end
    if type(tw) ~= "number" or tw < 1 then
        tw = label and label.GetStringWidth and label:GetStringWidth() or 0
    end
    if type(tw) ~= "number" or tw < 1 then tw = 8 end
    return tw
end

-- Compact status pill. The pill grows to the full line. A cap here is what
-- cut "1 / 4 awarded" and the ready-check answer down to "✓…".
-- SetBadge(text, r, g, b, bgAlpha).
function LCWindows.CreateBadge(parent)
    local badge = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    -- ScriptRegion:EnableMouse is ScriptRegion.lua:34. A Frame does not
    -- receive OnEnter until this is on, so the badge tooltip never showed.
    badge:EnableMouse(true)
    badge._lcKind = "badge"
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge.text:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badge.text._lcKind = "text"
    local ui = UI()
    if ui and ui.RegisterLabel then ui:RegisterLabel(badge.text) end
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(badge, WINDOW_BACKDROP)
    end
    function badge:SetBadge(text, r, g, b, bgAlpha)
        local label = self.text
        ApplyBadgeFont(label)
        label:SetText(text or "")
        local floorH = LCWindows.Metrics().badgeH
        local h = self.badgeH or floorH
        if type(h) ~= "number" or h < floorH then h = floorH end
        local tw = BadgeTextWidth(label)
        local w = tw + 16
        if w < h then w = h end
        self:SetSize(w, h)
        -- FontString:SetWordWrap is FontString.lua:245. SetMaxLines is
        -- FontString.lua:190. The line keeps its full width; a smaller box
        -- is the clip.
        if label.SetWordWrap then label:SetWordWrap(false) end
        if label.SetMaxLines then label:SetMaxLines(1) end
        -- Two pixels of air. At a crooked scale the last glyph sits on a
        -- fraction and the client ellipsizes it when the box is exactly tw.
        -- FontString:SetSize is ScriptRegionResizing.lua:77.
        label:SetSize(math.ceil(tw) + 2, math.max(h - 4, 1))
        if label.SetTextColor then label:SetTextColor(1, 1, 1) end
        r, g, b = r or 0.62, g or 0.64, b or 0.68
        self:SetBackdropColor(r, g, b, bgAlpha or 0.35)
        self:SetBackdropBorderColor(r, g, b, 0.9)
    end
    -- GameTooltip:SetOwner is GameTooltip.lua:171. SetText is GameTooltip.lua:190.
    badge:SetScript("OnEnter", function(self)
        if not self.tooltipText or not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- GameTooltip:SetText is GameTooltip.lua:190. The last argument wraps.
        if GameTooltip.SetText then GameTooltip:SetText(self.tooltipText, 1, 1, 1, nil, true) end
        if GameTooltip.Show then GameTooltip:Show() end
    end)
    badge:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    return badge
end

-- Item icon. The click and the tooltip live here. The name is a font string,
-- so it cannot take a click of its own.
-- GameTooltip:SetOwner is GameTooltip.lua:171. SetHyperlink is GameTooltip.lua:287.
-- IsModifiedClick is Core/Data/Wiki.lua:7314.
-- HandleModifiedItemClick is live FrameXML, branch live, blob
-- 3dada3313f637099f6f1fa75393f2186b1ff963f,
-- Interface/AddOns/Blizzard_ItemButton/Mainline/ItemButtonTemplate.lua:372-404.
-- CHATLINK inserts, DRESSUP tries the item on, EXPANDITEM opens azerite or a
-- profession. ChatEdit_InsertLink remains the fallback when those two are
-- missing (Deprecated_ChatFrame.lua:43).
-- C_Item.GetItemInfo's 3rd return is the quality (ItemDocumentation.lua:224).
-- A Midnight link carries the same number as |cnIQn: before the item is cached.
function LCWindows.ModifiedItemClick(link)
    if type(link) ~= "string" or link == "" then return false end
    if type(IsModifiedClick) == "function" and type(HandleModifiedItemClick) == "function" then
        if IsModifiedClick("CHATLINK") or IsModifiedClick("DRESSUP")
            or IsModifiedClick("EXPANDITEM") then
            return HandleModifiedItemClick(link) and true or false
        end
        return false
    end
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown()
        and type(ChatEdit_InsertLink) == "function" then
        ChatEdit_InsertLink(link)
        return true
    end
    return false
end

local function LinkQuality(link)
    if type(link) ~= "string" then return nil end
    if C_Item and C_Item.GetItemInfo then
        local quality = select(3, C_Item.GetItemInfo(link))
        if type(quality) == "number" then return quality end
    end
    local tagged = link:match("|cnIQ(%d+):")
    if tagged then return tonumber(tagged) end
    return nil
end

-- The quality color of an item link, or the caller's own color without one.
-- C_Item.GetItemQualityColor is ItemDocumentation.lua:339.
function LCWindows.QualityColor(link, r, g, b)
    local quality = LinkQuality(link)
    if quality and C_Item.GetItemQualityColor then
        local qr, qg, qb = C_Item.GetItemQualityColor(quality)
        if type(qr) == "number" then return qr, qg, qb end
    end
    return r, g, b
end

-- The class token of a raider, nil when unknown. A test raider has no unit.
function LCWindows.ClassFile(guid)
    local unit = KASC.Identity.FindUnitForKey(guid)
    local token = unit and select(2, UnitClass(unit))
    if not token and KART.LCTest then token = KART.LCTest.ClassFile(guid) end
    return token
end

-- The class color of a raider, or the caller's own color.
function LCWindows.ClassColor(guid, r, g, b)
    local cr, cg, cb = KAUtil.ClassColor(LCWindows.ClassFile(guid))
    if cr then return cr, cg, cb end
    return r, g, b
end

-- C_Item.GetItemInfoInstant's 5th return is the icon file id (ItemDocumentation.lua:248).
local function IconFileOf(link, iconFile)
    if type(iconFile) == "number" then return iconFile end
    if type(link) == "string" and C_Item and C_Item.GetItemInfoInstant then
        local file = select(5, C_Item.GetItemInfoInstant(link))
        if type(file) == "number" then return file end
    end
    return 134400
end

function LCWindows.CreateItemIcon(parent, size)
    -- BackdropTemplateMixin:SetBackdrop is Backdrop.lua:53. A Button
    -- without that inherit has no SetBackdrop, and the first icon errors.
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    local side = size or 34
    btn:SetSize(side, side)
    btn._lcKind = "icon"
    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    tex:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    if KAUI.CropSpellIcon then KAUI.CropSpellIcon(tex) end
    btn.icon = tex
    local ui = UI()
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(btn, WINDOW_BACKDROP)
        btn:SetBackdropColor(0.06, 0.06, 0.08, 1)
        btn:SetBackdropBorderColor(0.18, 0.18, 0.22, 1)
    end
    btn:SetScript("OnEnter", function(self)
        if not self.link or not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink(self.link) end
        if GameTooltip.Show then GameTooltip:Show() end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    btn:SetScript("OnClick", function(self)
        if not self.link then return end
        LCWindows.ModifiedItemClick(self.link)
    end)
    function btn:SetItem(link, iconFile)
        self.link = link
        tex:SetTexture(IconFileOf(link, iconFile))
        local r, g, b = LCWindows.QualityColor(link, 0.18, 0.18, 0.22)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(r, g, b, 1) end
    end
    -- FontString:SetFont is FontString.lua:161. The mark stays at 10px so a
    -- later style pass cannot grow it into the item name.
    function btn:SetMark(text)
        local mark = self.mark
        if not mark then
            mark = CreateFrame("Frame", nil, self, "BackdropTemplate")
            mark._lcKind = "badge"
            if ui and ui.SetPixelBackdrop then ui:SetPixelBackdrop(mark, WINDOW_BACKDROP) end
            mark:SetBackdropColor(0.05, 0.05, 0.06, 0.92)
            mark:SetBackdropBorderColor(0, 0, 0, 0.8)
            mark.text = mark:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            mark.text._lcKind = "text"
            mark.text:SetPoint("CENTER", mark, "CENTER", 0, 0)
            self.mark = mark
        end
        if type(text) ~= "string" or text == "" then
            mark:Hide()
            return
        end
        if mark.text.SetFont then mark.text:SetFont("Fonts\\FRIZQT__.TTF", 10, "") end
        mark.text:SetText(text)
        local tw = LCWindows.FitText(mark.text, math.max(side - 8, 1), 12)
        mark:SetSize(tw + 6, 14)
        mark:ClearAllPoints()
        mark:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -1, 1)
        mark:Show()
    end
    return btn
end

-- Ready-check mark: Blizzard_CalendarTemplates.xml draws
-- Interface\RaidFrame\ReadyCheck-Ready. Dropdown arrow:
-- Blizzard_Shared_StoreUITemplates.xml draws
-- Interface\ChatFrame\UI-ChatIcon-ScrollDown-Up.
-- A missing or tiny size uses 14, the content line at the default font.
local CHECK_TEX = "Interface\\RaidFrame\\ReadyCheck-Ready"
local ARROW_TEX = "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up"

local function IconEscape(path, size)
    local n = tonumber(size)
    if not n or n < 1 then n = 14 end
    n = math.floor(n)
    if n < 1 then n = 14 end
    return "|T" .. path .. ":" .. n .. "|t"
end

function LCWindows.CheckIcon(size)
    return IconEscape(CHECK_TEX, size)
end

function LCWindows.DropArrow(size)
    return IconEscape(ARROW_TEX, size)
end

-- Comms calls OnOpen, OnEnd, and RefreshShown. Listen adds a named listener
-- and keeps that name in place, so the call site stays these three functions.
local heard = {}

local function FireHeard(which)
    for i = 1, #heard do
        local spec = heard[i].spec
        local fn = spec and spec[which]
        if type(fn) == "function" then fn() end
    end
end

function LCWindows.Listen(id, spec)
    if type(id) ~= "string" or id == "" or type(spec) ~= "table" then return end
    for i = 1, #heard do
        if heard[i].id == id then
            heard[i].spec = spec
            return
        end
    end
    heard[#heard + 1] = { id = id, spec = spec }
end

function LCWindows.OnOpen()
    FireHeard("OnOpen")
end

function LCWindows.OnEnd()
    FireHeard("OnEnd")
end

function LCWindows.RefreshShown()
    FireHeard("RefreshShown")
end

-- A login or /reload closes every window while the session goes on. What this player still
-- has to do comes back. Only what the saved session says, nothing is asked for.
function LCWindows.Reopen()
    local lc, test = KART.LC, KART.LCTest
    if not (lc and lc.ViewOn and lc.ViewOn()) or test and test.Active and test.Active() then return end
    local vote, panel, trade = KART.LCVote, KART.LCPanel, KART.LCTrade
    if vote and vote.OwesAnswer and vote.OwesAnswer() then vote.Show() end
    if panel and panel.Pending and panel.Pending() then panel.Show() end
    if trade and trade.Waiting and trade.Waiting() then trade.Show() end
end

-- UnitGUID is UnitDocumentation.lua:458. This listener used to be assigned
-- from the panel file, which loads later and would replace the dispatcher.
LCWindows.Listen("council", {
    OnOpen = function()
        if not (KART.LC and KART.LC.ViewOn and KART.LC.ViewOn()) then return end
        if KART.LCVote and KART.LCVote.Show then KART.LCVote.Show() end
        local lc = KART.LC
        local state = lc and lc.State and lc.State()
        local me = UnitGUID("player")
        -- The writer and the council. The allView rule adds the raid, read-only.
        local panel = KART.LCPanel
        if lc and lc.MayViewPanel and lc.MayViewPanel(state, me) then
            -- A saved minimize stays. Escape and the close button do not clear it.
            if panel and panel.Show then panel.Show() end
        elseif panel and panel.Hide and type(state) == "table" and state.sessionId then
            -- A panel opened before the kill, or left from a session whose
            -- rules showed it to the raid, does not show this one (Max, 2026-12-24).
            panel.Hide()
        end
    end,
    OnEnd = function()
        if KART.LCVote and KART.LCVote.Hide then KART.LCVote.Hide() end
    end,
    RefreshShown = function()
        DropDoneBars()
        local function kick(mod)
            if mod and mod.IsShown and mod.IsShown() and mod.Refresh then mod.Refresh() end
        end
        kick(KART.LCVote)
        kick(KART.LCPanel)
        kick(KART.LCTrade)
    end,
})
