-- Shared chrome for the three council windows. The vote window uses the full
-- header. Panel and trade still call Dress with no options, and that path
-- stays the old movable frame: a later rebuild opts in.
local addonName, KART = ...
if KART.IS_FOREVER then return end

local KAUI = LibStub("KAUI-1.0")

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

-- One anchor plus an explicit size. A glyph wider than the 26px button would
-- stick into its neighbour, so the drawn width is capped.
-- FontString:SetWordWrap is FontString.lua:245. SetSize is ScriptRegionResizing.lua:77.
function LCWindows.FitText(fs, maxW, height)
    if not fs then return 0 end
    if not fs._lcKind then fs._lcKind = "text" end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if fs.SetMaxLines then fs:SetMaxLines(1) end
    local w = fs.GetStringWidth and fs:GetStringWidth() or 0
    if type(w) ~= "number" or w < 1 then w = 1 end
    if type(maxW) == "number" and w > maxW then w = maxW end
    local h = height
    if type(h) ~= "number" or h < 1 then
        h = fs.GetStringHeight and fs:GetStringHeight() or 14
    end
    if type(h) ~= "number" or h < 1 then h = 14 end
    fs:SetSize(w, h)
    return w
end

local function FitGlyph(btn)
    local text = btn and btn.text
    if not text then return end
    text._lcKind = "text"
    LCWindows.FitText(text, 16, text.GetStringHeight and text:GetStringHeight() or 20)
end

function LCWindows.Minimized(frame)
    if not frame then return false end
    local key = frame._lcMinKey
    if not key or type(KART_Settings) ~= "table" then return false end
    return KART_Settings[key] == true
end

function LCWindows.SetMinimized(frame, on)
    if not frame then return end
    local key = frame._lcMinKey
    if key and type(KART_Settings) == "table" then
        KART_Settings[key] = on and true or false
    end
    local btn = frame.minBtn
    if btn and btn.text then
        btn.text:SetText(on and "+" or "–")
        FitGlyph(btn)
        btn.tooltipText = Text(on and "LC_RESTORE" or "LC_MINIMIZE")
    end
    if frame._lcRelayout then frame._lcRelayout() end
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
    end
    for i = 1, #tracked do
        local frame = tracked[i]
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
    end)
    window:SetScript("OnDragStop", function(self)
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
    window:SetScript("OnDragStart", function(self) self:StartMoving() end)
    window:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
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
        btn = ui:CreateHeaderIconButton(window, "×", function() window:Hide() end)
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
        btn.tooltipText = Text("LC_MINIMIZE")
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
    local m = {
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
        badgeH = math.max(20, lineH + 4),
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

function LCWindows.MoveHeaderLine(frame, headerH)
    local line = frame and frame.headerLine
    if not line then return end
    line:ClearAllPoints()
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -headerH)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -headerH)
end

-- Compact status pill. The text is clipped to the pill so it cannot spill
-- into the next control. SetBadge(text, r, g, b, bgAlpha).
function LCWindows.CreateBadge(parent)
    local badge = CreateFrame("Frame", nil, parent, "BackdropTemplate")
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
        label:SetText(text or "")
        local h = self.badgeH or 20
        local tw = label.GetStringWidth and label:GetStringWidth() or 0
        if type(tw) ~= "number" or tw < 1 then tw = 8 end
        local w = tw + 16
        local cap = self.maxW
        if type(cap) == "number" and w > cap then w = cap end
        if w < h then w = h end
        self:SetSize(w, h)
        local inner = w - 8
        if inner < 1 then inner = 1 end
        LCWindows.FitText(label, inner, math.max(h - 4, 1))
        r, g, b = r or 0.62, g or 0.64, b or 0.68
        self:SetBackdropColor(r, g, b, bgAlpha or 0.35)
        self:SetBackdropBorderColor(r, g, b, 0.9)
    end
    return badge
end

-- Item icon. The click and the tooltip live here. The name is a font string,
-- so it cannot take a click of its own.
-- GameTooltip:SetOwner is GameTooltip.lua:171. SetHyperlink is GameTooltip.lua:287.
-- IsShiftKeyDown is InputDocumentation.lua:86.
-- ChatEdit_InsertLink is the InsertLink alias (Deprecated_ChatFrame.lua:43);
-- ChatFrameUtil.InsertLink is ChatFrameUtilOverrides.lua:1.
function LCWindows.CreateItemIcon(parent, size)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(size or 34, size or 34)
    btn._lcKind = "icon"
    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    if KAUI.CropSpellIcon then KAUI.CropSpellIcon(tex) end
    btn.icon = tex
    local ui = UI()
    if ui and ui.SetPixelBackdrop then
        ui:SetPixelBackdrop(btn, WINDOW_BACKDROP)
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
        if not IsShiftKeyDown or not IsShiftKeyDown() then return end
        if type(ChatEdit_InsertLink) ~= "function" then return end
        ChatEdit_InsertLink(self.link)
    end)
    function btn:SetItem(link, iconFile)
        self.link = link
        local file = iconFile or 134400
        tex:SetTexture(file)
    end
    return btn
end
