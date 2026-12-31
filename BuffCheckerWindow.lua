local addonName, KART = ...
local KAUtil = LibStub("KAUtil-1.0")
local KAUI = LibStub("KAUI-1.0")
local KASC = LibStub("KASC-1.0")
local L = KART.L

-- Buff Check window and row paint. The scan is KART.ScanBuffRoster in BuffChecker.lua.
-- Showing this window does not register the KASC receivers. Those stay in
-- BuffCheckerComms.lua, which loads even when this file does not.

-- Advanced-only. `known` false paints "? / ?". Zero pots uses DANGER; flasks are the
-- second number either way. Not fed into MissingBuffs.
local function PaintConsText(fs, known, pots, flasks)
    if not fs then return end
    if not known then
        fs:SetText("? / ?")
        fs:SetTextColor(0.5, 0.5, 0.5)
        return
    end
    fs:SetText((pots or 0) .. " / " .. (flasks or 0))
    if (pots or 0) == 0 then
        fs:SetTextColor(unpack(KART.DANGER))
    else
        fs:SetTextColor(1, 1, 1)
    end
end

-- Buff Check Logik & UI
function KART.CreateBuffCheckFrame()
    if KART.BuffCheckFrame then return end
    local f = CreateFrame("Frame", "KART_BuffCheckFrame", UIParent, "BackdropTemplate")
    -- Two extra columns (HS/SS) need a wider default than the old 710. A saved narrower
    -- width would clip repair; bump it on create, once.
    local BC_BASE_WIDTH, BC_CONTENT_WIDTH = 790, 740
    local w = KART_Settings.bcWidth or BC_BASE_WIDTH
    if w < BC_BASE_WIDTH then w = BC_BASE_WIDTH end
    f:SetSize(w, KART_Settings.bcHeight or 450)
    f:SetPoint(KART_Settings.bcPoint or "CENTER", UIParent, KART_Settings.bcRelativePoint or "CENTER", KART_Settings.bcX or 200, KART_Settings.bcY or 0)
    f:SetMovable(true)
    -- This window stores its position as point/relativePoint/offset (not the TOPLEFT-from-
    -- BOTTOMLEFT pair the LC popups use, so KAUI.IsSavedPosOnScreen doesn't apply). Let WoW keep it
    -- on screen instead: without this, a position saved on a wider monitor or at a different UI
    -- scale restores fully off screen, and since this frame isn't in UISpecialFrames and is only
    -- repositioned by dragging, the only way back is a full settings reset.
    f:SetClampedToScreen(true)
    f:SetResizable(true)
    -- Max height is capped to the screen: taller than that and SetClampedToScreen pins the window
    -- against the top edge with its bottom — including the resize grip and the mode/refresh/report
    -- buttons — off screen and unreachable.
    f:SetResizeBounds(BC_BASE_WIDTH, 250, 1200, math.max(600, math.floor(UIParent:GetHeight())))
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not IsShiftKeyDown() then
            self:StartMoving()
            if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
        end
    end)
    f:SetScript("OnDragStop", function(self)
        if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(self) end
        self:StopMovingOrSizing() 
        local point, _, relativePoint, xOfs, yOfs = self:GetPoint()
        KART_Settings.bcPoint = point
        KART_Settings.bcRelativePoint = relativePoint
        KART_Settings.bcX = xOfs
        KART_Settings.bcY = yOfs
    end)
    KART.UI:ApplyPopupArtwork(f)
    KART.UI:RegisterStrataFrame(f)
    KART.UI:AddShowFade(f)
    KART.UI:ApplyPopupChrome(f, { title = L.BC_TITLE })
    -- How many raiders are without flask or food, beside the title.
    f.missingCount = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.missingCount:SetPoint("LEFT", f.title, "RIGHT", 10, 0)
    f.missingCount:SetTextColor(unpack(KART.WARNING))
    KART.UI:RegisterLabel(f.missingCount)
    f.missingCount:Hide()

    -- Header Labels
    local offsets = {35, 145, 185, 225, 265, 310, 355, 395, 445, 495, 545, 590, 635, 680}
    f.headerStrings = {}
    
    -- Rows live in the scroll child (inset 10px from the window). Ready/name headers
    -- used the window's x and sat left of their columns; buff headers already matched
    -- because those icons subtract the same 10px.
    local ROW_INSET = 10
    local hRdy = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hRdy:SetPoint("TOPLEFT", f, "TOPLEFT", ROW_INSET + 12, -35)
    hRdy:SetText("Rdy") -- intentional: short abbreviation kept un-localized by design (review 2026-07-24)
    hRdy:SetTextColor(0.8, 0.8, 0.8)
    f.hRdy = hRdy

    -- Versteckter Header für Item-Level
    local hIlvl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hIlvl:SetPoint("TOPLEFT", f, "TOPLEFT", offsets[2], -35)
    hIlvl:SetText(L.BC_LABEL_ILVL)
    hIlvl:SetTextColor(0.8, 0.8, 0.8)
    hIlvl:Hide()
    f.hIlvl = hIlvl

    -- Advanced-only bag counts: fleeting pots / flasks. Not a BuffData column, so /Report
    -- never sees it. Occupies the default flask slot, which is hidden in this view.
    local CONS_COL = 9
    local hCons = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hCons:SetPoint("TOPLEFT", f, "TOPLEFT", offsets[CONS_COL], -35)
    hCons:SetText(L.BC_LABEL_CONS)
    hCons:SetTextColor(0.8, 0.8, 0.8)
    hCons:Hide()
    f.hCons = hCons
    f.consCol = CONS_COL

    -- Erstes Label: Name
    local hName = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hName:SetPoint("TOPLEFT", f, "TOPLEFT", ROW_INSET + offsets[1], -35)
    hName:SetText(L.BC_NAME)
    hName:SetTextColor(0.8, 0.8, 0.8)
    f.hName = hName

    -- Dynamische Buff-Header
    for i, data in ipairs(KART.BuffData) do
        local h = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", f, "TOPLEFT", offsets[data.col], -35)
        h:SetText(data.label)
        h:SetTextColor(0.8, 0.8, 0.8)
        f.headerStrings[i] = h
    end

    -- ScrollFrame für die Spielerliste
    local sf = CreateFrame("ScrollFrame", "KART_BuffCheckScrollFrame", f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 10, -55)
    sf:SetPoint("BOTTOMRIGHT", -30, 40)

    local buffScrollThumb = KART.UI:StripScrollbarTextures(sf)
    if buffScrollThumb then buffScrollThumb:SetSize(8, 30) end
    KART.UI:RegisterAccentTexture(buffScrollThumb, 0.6)

    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(BC_CONTENT_WIDTH, 1)
    sf:SetScrollChild(content)
    f.scrollContent = content

    -- Pool für Zeilen (max 40 Spieler)
    f.rows = {}
    for i = 1, 40 do
        local row = CreateFrame("Frame", nil, content)
        row:SetSize(BC_CONTENT_WIDTH, 26)
        row:SetPoint("TOPLEFT", 0, -(i-1)*26)

        -- Subtle alternating background so a dense 40-row player grid is easier to scan
        -- horizontally. Colored per-row in KART.UpdateBuffCheck (parity depends on the row's
        -- position in the currently-visible list, not its pool index, since rows are reused/
        -- reordered as group membership changes).
        row.stripeBg = row:CreateTexture(nil, "BACKGROUND")
        row.stripeBg:SetAllPoints(row)
        row.stripeBg:SetColorTexture(1, 1, 1, 1) -- placeholder; recolored via SetColorTexture (incl. alpha) per-frame below

        row.rcIcon = row:CreateTexture(nil, "OVERLAY")
        row.rcIcon:SetSize(14, 14)
        row.rcIcon:SetPoint("LEFT", row, "LEFT", 12, 0)
        
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row, "LEFT", offsets[1], 0)
        row.name:SetWidth(82) -- leaves just enough room for the reason icon before the next column
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false) -- Verhindert Zeilenumbrüche, nutzt stattdessen den neuen Platz beim Resizen

        -- Kleines Hinweis-Icon statt Inline-Text für Ready-Check-Begründungen: unabhängig von der
        -- Textlänge, kein Überlappen mit den Buff-Icons mehr nötig (siehe voller Text im Tooltip).
        row.reasonIcon = row:CreateTexture(nil, "OVERLAY")
        row.reasonIcon:SetSize(14, 14)
        row.reasonIcon:SetPoint("LEFT", row.name, "RIGHT", 2, 0)
        row.reasonIcon:SetTexture("Interface\\Common\\help-i")
        row.reasonIcon:SetVertexColor(1, 0.85, 0.1)
        row.reasonIcon:Hide()

        -- Textures are regions, not frames, so they take no mouse scripts of their own (same reason
        -- the Loot Council panel overlays hitbox frames on its note FontStrings). Put the tooltip on
        -- a small frame tracking the icon instead, shown/hidden alongside it. The reason text lives
        -- on row.reasonIcon, which is what the row update writes to.
        row.reasonHitbox = CreateFrame("Frame", nil, row)
        row.reasonHitbox:SetSize(16, 16)
        row.reasonHitbox:SetPoint("CENTER", row.reasonIcon)
        row.reasonHitbox:EnableMouse(true)
        row.reasonHitbox:Hide()
        row.reasonHitbox:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(row.reasonIcon.reasonText or "", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row.reasonHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

        row.ilvlText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.ilvlText:SetPoint("LEFT", row, "LEFT", offsets[2] - 10, 0)
        row.ilvlText:Hide()

        row.consText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.consText:SetPoint("LEFT", row, "LEFT", offsets[CONS_COL] - 10, 0)
        row.consText:Hide()
        
        row.indicators = {}
        for j, data in ipairs(KART.BuffData) do
            if not data.isRepair and not data.isGearCheck and not data.isAddonCheck then
                local tex = row:CreateTexture(nil, "OVERLAY")
                tex:SetSize(20, 20)
                tex:SetPoint("LEFT", offsets[data.col] - 10, 0)
                tex:SetTexture(data.icon)
                KAUI.CropSpellIcon(tex)
                row.indicators[j] = tex
            else
                local frame = CreateFrame("Frame", nil, row)
                frame:SetSize(35, 20)
                frame:SetPoint("LEFT", offsets[data.col] - 10, 0)
                
                local text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                text:SetPoint("LEFT", 0, 0)
                frame.text = text
                
                frame:EnableMouse(true)
                frame:SetScript("OnEnter", function(self)
                    if self.addonTip then
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(self.tooltipTitle or "", 1, 1, 1)
                        GameTooltip:AddLine(self.addonTip, 0.8, 0.8, 0.8)
                        GameTooltip:Show()
                    elseif self.tooltipTitle and self.missingSlots then
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetText(self.tooltipTitle, 1, 1, 1)
                        
                        local slots = KAUtil.SplitString(self.missingSlots, ",")
                        local countMap = {}
                        local uniqueSlots = {}
                        for _, s in ipairs(slots) do
                            if not countMap[s] then countMap[s] = 0 table.insert(uniqueSlots, s) end
                            countMap[s] = countMap[s] + 1
                        end
                        for _, s in ipairs(uniqueSlots) do
                            -- Entries are a slot number, "w"-suffixed when that slot carries the wrong
                            -- enchant rather than none (see KAGS.CountMissingGear). Both variants of a
                            -- slot keep their own line, so the player can tell the two cases apart.
                            local id, wrong = s:match("^(%d+)(w?)$")
                            id = id or s
                            local name = KART.SlotNames[id] or string.format(L.BC_SLOT_FALLBACK, id)
                            if wrong == "w" then name = name .. " " .. L.BC_SLOT_WRONG_ENCHANT end
                            local amt = countMap[s]
                            local amtStr = amt > 1 and (" (x" .. amt .. ")") or ""
                            GameTooltip:AddLine("- " .. name .. amtStr, 1, 0.2, 0.2)
                        end
                        GameTooltip:Show()
                    end
                end)
                frame:SetScript("OnLeave", function(self) GameTooltip:Hide() end)
                row.indicators[j] = frame
            end
        end
        row:Hide()
        f.rows[i] = row
    end

    -- Debounced, and matching the responders' own answer cooldown in KASC. One click asks the whole
    -- raid five questions and every KART client answers all five: 100 outbound messages in a 20-man
    -- raid. A few impatient clicks used to overrun Blizzard's chat rate limiter, which drops the
    -- overflow silently and without retry -- so clicking again to make the missing data appear was
    -- precisely what stopped it from appearing (B16).
    local REQUEST_COOLDOWN = 5
    local lastRequest = -REQUEST_COOLDOWN
    local function RequestAdvancedData()
        if not IsInGroup() then return end
        if GetTime() - lastRequest < REQUEST_COOLDOWN then return end
        lastRequest = GetTime()
        KASC:Send("REQ_OIL")
        KASC:Send("REQ_ILVL")
        KASC:Send("REQ_GEAR")
        KASC:Send("REQ_HS")
        KART.RequestFleetingCounts()
    end

    local modeBtn = KART.UI:CreateModernButton(f, L.BTN_MODE_ADVANCED)
    modeBtn:SetPoint("BOTTOMLEFT", 10, 10)
    modeBtn:SetSize(150, 22)
    modeBtn:SetScript("OnClick", function() 
        if KART.BuffCheckMode == "advanced" then
            KART.BuffCheckMode = "default"
            modeBtn.text:SetText(L.BTN_MODE_ADVANCED)
        else
            KART.BuffCheckMode = "advanced"
            modeBtn.text:SetText(L.BTN_MODE_DEFAULT)
            -- Einmaliges Abrufen beim Wechseln auf die erweiterte Ansicht
            RequestAdvancedData()
        end
        KART.UpdateBuffCheck()
    end)
    f.modeBtn = modeBtn

    f.refreshBtn = KART.UI:CreateModernButton(f, L.BTN_REFRESH)
    f.refreshBtn:SetPoint("BOTTOM", -45, 10)
    f.refreshBtn:SetSize(80, 22)
    f.refreshBtn:SetScript("OnClick", function() 
        -- Alle erweiterten Daten einmalig abrufen (verhindert Dauerspam)
        RequestAdvancedData()
        KART.UpdateBuffCheck()
        KART.RequestDurability()
        local lib = LibStub and LibStub("LibDurability", true)
        if lib and lib.RequestDurability then
            lib:RequestDurability()
        end
    end)

    f.reportBtn = KART.UI:CreateModernButton(f, L.BTN_REPORT, L.TIP_REPORT)
    f.reportBtn:SetPoint("BOTTOM", 45, 10)
    f.reportBtn:SetSize(80, 22)
    f.reportBtn:SetScript("OnClick", function()
        if IsShiftKeyDown() then
            KART.WhisperMissingConsumables()
        else
            KART.ReportMissingBuffs()
        end
    end)

    f.bagBtn = KART.UI:CreateModernButton(f, L.BTN_BAG_CHECK, L.TIP_BAG_CHECK)
    f.bagBtn:SetPoint("LEFT", f.reportBtn, "RIGHT", 8, 0)
    f.bagBtn:SetSize(110, 22)
    f.bagBtn:SetScript("OnClick", function()
        KART.RequestFleetingCounts()
        KART.UpdateBuffCheck()
    end)
    f.bagBtn:Hide()

    f.okBanner = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.okBanner:SetPoint("BOTTOMLEFT", 170, 14)
    f.okBanner:SetPoint("BOTTOMRIGHT", -40, 14)
    f.okBanner:SetJustifyH("LEFT")
    f.okBanner:SetText(L.BC_ALL_CONSUMABLES_OK)
    KART.UI:RegisterLabel(f.okBanner)
    f.okBanner:Hide()

    -- Invisible hit area over the resize corner baked into the artwork (bottom right);
    -- HIGHLIGHT-layer texture shows automatically on hover.
    f.resizeBtn = CreateFrame("Button", nil, f)
    f.resizeBtn:SetSize(20, 20)
    f.resizeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    local resizeHover = f.resizeBtn:CreateTexture(nil, "HIGHLIGHT")
    resizeHover:SetAllPoints()
    resizeHover:SetColorTexture(1, 1, 1, 0.08)
    f.resizeBtn:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    f.resizeBtn:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        KART_Settings.bcWidth = f:GetWidth()
        KART_Settings.bcHeight = f:GetHeight()
        -- Persist the anchor too, not just the size. StartSizing("BOTTOMRIGHT") keeps the TOP-LEFT
        -- corner fixed, but the saved anchor may be CENTER (the default) — restoring a now-wider
        -- window against a centred anchor shifts it sideways by half the growth on the next reload.
        local point, _, relativePoint, xOfs, yOfs = f:GetPoint()
        KART_Settings.bcPoint = point
        KART_Settings.bcRelativePoint = relativePoint
        KART_Settings.bcX = xOfs
        KART_Settings.bcY = yOfs
    end)

    -- Dynamisches Verschieben der Spalten, wenn das Fenster breiter gezogen wird.
    -- HookScript, NOT SetScript: KART.UI:ApplyPopupArtwork already hooked OnSizeChanged to re-scale the
    -- background artwork's inset offsets, and SetScript would replace that whole handler chain. This
    -- is the only resizable KART window, i.e. the only one where that rescale actually matters.
    f:HookScript("OnSizeChanged", function(self, width, height)
        local extra = width - BC_BASE_WIDTH
        if extra < 0 then extra = 0 end
        
        if self.scrollContent then
            self.scrollContent:SetWidth(BC_CONTENT_WIDTH + extra)
        end
        
        if self.headerStrings then
            for i, h in ipairs(self.headerStrings) do
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", self, "TOPLEFT", offsets[KART.BuffData[i].col] + extra, -35)
            end
        end
        if self.hIlvl then
            self.hIlvl:ClearAllPoints()
            self.hIlvl:SetPoint("TOPLEFT", self, "TOPLEFT", offsets[2] + extra, -35)
        end
        if self.hCons then
            self.hCons:ClearAllPoints()
            self.hCons:SetPoint("TOPLEFT", self, "TOPLEFT", offsets[self.consCol] + extra, -35)
        end
        
        for i = 1, 40 do
            local row = self.rows[i]
            if row then
                row:SetWidth(BC_CONTENT_WIDTH + extra)
                if row.name then row.name:SetWidth(82 + extra) end
                if row.ilvlText then
                    row.ilvlText:ClearAllPoints()
                    row.ilvlText:SetPoint("LEFT", row, "LEFT", offsets[2] - 10 + extra, 0)
                end
                if row.consText then
                    row.consText:ClearAllPoints()
                    row.consText:SetPoint("LEFT", row, "LEFT", offsets[self.consCol] - 10 + extra, 0)
                end
                for j, ind in ipairs(row.indicators) do
                    ind:ClearAllPoints()
                    ind:SetPoint("LEFT", row, "LEFT", offsets[KART.BuffData[j].col] - 10 + extra, 0)
                end
            end
        end
    end)

    -- Einmaliges Auslösen, falls das Fenster beim Start direkt mit einer breiteren Breite geladen wurde
    local KART_OnSizeChanged = f:GetScript("OnSizeChanged")
    if KART_OnSizeChanged then KART_OnSizeChanged(f, f:GetWidth(), f:GetHeight()) end

    f:Hide()
    KART.BuffCheckFrame = f
    if KART.RegisterEditModeFrame then
        KART.RegisterEditModeFrame(f, "EDIT_MODE_LABEL_BUFFCHECK")
    end
    KART.UpdateStyles()
end

function KART.SyncBuffCheckForEditMode()
    local s = KART_Settings
    if KART.IsEditModeActive and KART.IsEditModeActive() and s and s.bcModuleEnabled then
        if not KART.BuffCheckFrame then KART.CreateBuffCheckFrame() end
        if KART.BuffCheckFrame and not KART.BuffCheckFrame:IsShown() then
            KART.editModeOpenedBuffCheck = true
            KART.BuffCheckFrame:Show()
            -- Sample rows: an unpainted window shows the headers of both views on top of each other.
            KART.UpdateBuffCheck(true)
        end
    elseif KART.editModeOpenedBuffCheck then
        KART.editModeOpenedBuffCheck = nil
        if KART.BuffCheckFrame then KART.BuffCheckFrame:Hide() end
    end
    if KART.RefreshEditModeChrome then KART.RefreshEditModeChrome() end
end

-- Master switch for the whole Buff-Checker window/UI (saves CPU for raiders who don't need it).
-- Does NOT affect the answers this client sends. REQ_OIL, REQ_ILVL, REQ_ENCH and REQ_GEAR are
-- answered in KASC; REQ_HS and REQ_CONS are answered in BuffCheckerComms. Those keep answering
-- regardless, so the raid leader still gets accurate data about this player.
-- Incoming OIL, ILVL, ENCH, GEAR, HS and CONS replies are registered in BuffCheckerComms.lua
-- at file load. This switch does not register or drop them.
local lastHsRequest = -5
function KART.ShowBuffCheck()
    if KART_Settings.bcModuleEnabled == false then
        print("|cff00ff00KART:|r " .. KART.L.BC_MODULE_DISABLED_MSG)
        return
    end
    if not KART.BuffCheckFrame then
        KART.CreateBuffCheckFrame()
    end
    KART.BuffCheckFrame:Show()
    KART.UpdateBuffCheck()
    -- Durability is on the default view. KART raiders answer REQ_DUR; the lib
    -- request on ready check and Refresh still covers a raider without KART.
    KART.RequestDurability()
    -- Healthstone is on the default view; REQ_HS used to fire only from Advanced/Refresh.
    if IsInGroup() then
        local now = GetTime()
        if now - lastHsRequest >= 5 then
            lastHsRequest = now
            KASC:Send("REQ_HS")
            -- Mode survives Hide. A ready check that reopens Advanced must
            -- ask for bag counts, not only the default-view healthstone bit.
            if KART.BuffCheckMode == "advanced" then
                KART.RequestFleetingCounts()
            end
        end
    end
end

-- Throttling für Performance-Optimierung
local isThrottled = false
function KART.UpdateBuffCheckThrottled()
    if isThrottled or not KART.BuffCheckFrame or not KART.BuffCheckFrame:IsShown() then return end
    isThrottled = true
    C_Timer.After(1, function()
        isThrottled = false
        -- Re-check visibility: the window may have been closed during the 1s throttle window, in
        -- which case a full row rebuild is wasted work.
        if KART.BuffCheckFrame and KART.BuffCheckFrame:IsShown() then
            -- Preserve preview mode (see KART.UpdateBuffCheck): a refresh triggered while the
            -- settings preview is on screen must re-render the preview, not swap in live rows.
            KART.UpdateBuffCheck(KART.BuffCheckPreviewActive)
        end
    end)
end

local function SetRepairIndicator(ind, has)
    local textObj = ind.text or ind
    textObj:SetText(math.floor(has) .. "%")
    if has < 20 then textObj:SetTextColor(unpack(KART.DANGER))
    elseif has < 50 then textObj:SetTextColor(unpack(KART.WARNING))
    else textObj:SetTextColor(unpack(KART.SUCCESS)) end
    ind.tooltipTitle = nil
    ind.missingSlots = nil
end

local function SetGearIndicator(ind, has, buffData)
    local textObj = ind.text or ind
    if has == "unknown" or not has then
        textObj:SetText("?") -- intentional: status glyph kept un-localized by design (review 2026-07-24)
        textObj:SetTextColor(0.5, 0.5, 0.5)
        ind.missingSlots = nil
    elseif has == "0" then
        textObj:SetText("OK") -- intentional: status glyph kept un-localized by design (review 2026-07-24)
        textObj:SetTextColor(unpack(KART.SUCCESS))
        ind.missingSlots = nil
    else
        local count = select(2, has:gsub(",", "")) + 1
        textObj:SetText("-" .. count)
        textObj:SetTextColor(unpack(KART.DANGER))
        ind.missingSlots = has
        ind.tooltipTitle = buffData.reportLabel or buffData.label
    end
end

local function SetAddonIndicator(ind, has, buffData, extra)
    local textObj = ind.text or ind
    ind.missingSlots = nil
    ind.tooltipTitle = buffData.label
    -- ASCII like Ench/Gems "OK": Friz Quadrata has no check/cross, so ✓/✗ render as empty boxes.
    if has == "ok" then
        textObj:SetText("OK")
        textObj:SetTextColor(unpack(KART.SUCCESS))
        ind.addonTip = extra
    elseif has == "old" then
        textObj:SetText("OLD")
        textObj:SetTextColor(unpack(KART.DANGER))
        ind.addonTip = extra
    elseif has == "missing" then
        textObj:SetText("-")
        textObj:SetTextColor(0.5, 0.5, 0.5)
        ind.addonTip = (L and L.BC_ADDON_NOT_INSTALLED) or "not installed"
    else
        textObj:SetText("?")
        textObj:SetTextColor(0.5, 0.5, 0.5)
        ind.addonTip = (L and L.BC_ADDON_NO_HELLO) or "no KART handshake yet"
    end
end

local function setInd(row, idx, has, buffData, classes, extra)
    local ind = row.indicators[idx]
    if not ind then return end
    local classNeeded = buffData.class

    if buffData.isRepair then
        SetRepairIndicator(ind, has)
        return
    end

    if buffData.isGearCheck then
        SetGearIndicator(ind, has, buffData)
        return
    end

    if buffData.isAddonCheck then
        SetAddonIndicator(ind, has, buffData, extra)
        return
    end

    if has == "na" then
        ind:SetAlpha(0.1)
        ind:SetVertexColor(0.5, 0.5, 0.5)
        return
    end
    -- "unknown" is a non-empty string, which is truthy — without the extra clause a
    -- raider who has not answered looks like they have the buff (full-color icon).
    ind:SetDesaturated(not has or has == "unknown")
    if has == "expiring" then
        ind:SetAlpha(1.0)
        ind:SetVertexColor(1, 0.8, 0)
    elseif has == "best" then
        ind:SetAlpha(1.0)
        ind:SetVertexColor(unpack(KART.SUCCESS))
    elseif has == "wrong" then
        ind:SetAlpha(1.0)
        ind:SetVertexColor(0.8, 0.3, 0.9) -- Lila für falschen Rang
    elseif has == "unknown" then
        ind:SetAlpha(0.3)
        ind:SetVertexColor(0.5, 0.5, 0.5) -- Grau für fremde Spieler
    elseif has then
        ind:SetAlpha(1.0)
        ind:SetVertexColor(1, 1, 1)
    elseif classNeeded and not classes[classNeeded] then
        ind:SetAlpha(0.1)
        ind:SetVertexColor(0.5, 0.5, 0.5)
    else
        ind:SetAlpha(0.6)
        ind:SetVertexColor(unpack(KART.DANGER))
    end
end

-- SendChatMessage takes at most 255 bytes, and a longer line is not truncated into something the
-- raid can still read -- it does not arrive at all. Two of the checks report NAMES (food and flask,
-- the two most commonly missing things in any raid), and the list used to be concatenated into one
-- message however long it came out. So on the pull where fifteen people have no food, the report
-- silently did nothing: worst exactly when it matters most, with nothing printed on either side.
--
-- Split on name boundaries, never inside one, and repeat the label on each line so the second line
-- still says what it is about. A single name that does not fit on its own cannot be helped; it goes
-- out as its own line and the client refuses that one rather than the whole report.
local CHAT_MSG_MAX = 255

local function SplitNameLines(prefix, names)
    local lines, current = {}, nil
    for _, name in ipairs(names) do
        local candidate = current and (current .. ", " .. name) or (prefix .. name)
        if current and #candidate > CHAT_MSG_MAX then
            lines[#lines + 1] = current
            current = prefix .. name
        else
            current = candidate
        end
    end
    if current then lines[#lines + 1] = current end
    return lines
end

function KART.ConsumablesComplete()
    local missing = KART.MissingBuffs
    if not missing then return true end
    for _, buff in ipairs(KART.BuffData) do
        if buff.whisper then
            local list = missing[buff.id]
            if list and #list > 0 then return false end
        end
    end
    return true
end

local function RefreshOkBanner(isPreview)
    local f = KART.BuffCheckFrame
    if not f or not f.okBanner then return end
    local n = (isPreview or not IsInGroup()) and 0 or KART.CountListedFlaskFood()
    f.missingCount:SetText(n > 0 and string.format(L.BC_MISSING_COUNT, n) or "")
    f.missingCount:SetShown(n > 0)
    if isPreview or not IsInGroup() or not KART.ConsumablesComplete() then
        f.okBanner:Hide()
    else
        f.okBanner:SetText(L.BC_ALL_CONSUMABLES_OK)
        f.okBanner:Show()
    end
end

-- One whisper per raider, flask and food only. Class buffs stay on the raid Report click.
-- Names are snapshotted now for the same reason ReportMissingBuffs snapshots: MissingBuffs is
-- wiped on the next render, which can land before a staggered C_Timer.After fires.
function KART.WhisperMissingConsumables()
    if not IsInGroup() or not KART.MissingBuffs then return end
    local me = Ambiguate(UnitName("player") or "", "short")
    local byPlayer, order = {}, {}
    for _, buff in ipairs(KART.BuffData) do
        if buff.whisper then
            local list = KART.MissingBuffs[buff.id]
            if list then
                for _, name in ipairs(list) do
                    local short = Ambiguate(name, "short")
                    if short ~= me then
                        if not byPlayer[short] then
                            byPlayer[short] = {}
                            order[#order + 1] = short
                        end
                        byPlayer[short][#byPlayer[short] + 1] = buff.reportLabel or buff.label
                    end
                end
            end
        end
    end
    local delay = 0
    local pending, heldCount = 0, 0
    for _, name in ipairs(order) do
        local msg = string.format(L.BC_WHISPER_MISSING, table.concat(byPlayer[name], ", "))
        local target = name
        pending = pending + 1
        C_Timer.After(delay, function()
            -- The list still matters after the pull, so a locked whisper is sent once
            -- when chat opens again. One local line per click, with the count.
            local sent = KAUtil.SendChat(msg, "WHISPER", nil, target, "whisper")
            if sent == false then heldCount = heldCount + 1 end
            pending = pending - 1
            local pattern = L.BC_WHISPER_LATER
            if pending == 0 and heldCount > 0
                and type(pattern) == "string" and pattern ~= "" then
                print("|cff00ff00KART:|r " .. string.format(pattern, heldCount))
            end
        end)
        delay = delay + 0.5
    end
end

function KART.ReportMissingBuffs()
    if not IsInGroup() or not KART.MissingBuffs then return end
    -- Reviewed 2026-07-25, intentional: RAID/PARTY only, never INSTANCE_CHAT. /Report targets the
    -- organized premade raids this tool is for; posting into LFR/LFG instance chat is deliberately
    -- not supported. Do not re-flag.
    local channel = IsInRaid() and "RAID" or "PARTY"
    -- One token per click. Lines from the previous click of this channel are dropped
    -- here, not inside each timer, so the lines of this click stay together.
    local epoch = KAUtil.BeginHeldReport(channel)

    local delay = 0
    local toldHold = false
    for _, buff in ipairs(KART.BuffData) do
        local list = KART.MissingBuffs[buff.id]
        if list and #list > 0 then
            -- Built now, not inside the timer: this table is wiped/refilled by UpdateBuffCheck
            -- (roster, durability and ready-check ticks all trigger it), so reading it when the
            -- staggered message actually fires up to N*0.5s later could report a stale or empty
            -- player list.
            local label = L.BC_MISSING .. (buff.reportLabel or buff.label)
            local lines
            if buff.report == "buff" then
                lines = { label }
            elseif buff.report == "item" then
                lines = SplitNameLines(label .. ": ", list)
            end
            for _, line in ipairs(lines or {}) do
                C_Timer.After(delay, function()
                    local sent = KAUtil.SendChat(line, channel, nil, nil, "report", epoch)
                    -- Chat is locked, so this is a local line, once per click.
                    if sent == false and not toldHold then
                        toldHold = true
                        print("|cff00ff00KART:|r " .. (L.BC_REPORT_LATER or ""))
                    end
                end)
                delay = delay + 0.5 -- Verzögerung zwischen den Nachrichten zum Schutz vor Disconnects
            end
        end
    end
end

-- WoW FontStrings don't clip or ellipsize automatically when SetWordWrap(false) — text wider than
-- the string's SetWidth just overflows past it into whatever's anchored next (here, the reason
-- icon). Truncates to the widest prefix that fits maxWidth, so the name column never runs into the
-- next column regardless of the user's chosen content font size or how long the name-realm string is.
-- Snaps a byte index back to the end of a full UTF-8 character so a multi-byte glyph (German
-- umlauts are 2 bytes) is never sliced in half — a half glyph renders as a broken "?" box. A UTF-8
-- continuation byte is 0x80-0xBF; if the byte right after i is one, i sits inside a character, so
-- back up until the next byte starts a new character (or the string ends).
local function Utf8Floor(s, i)
    while i > 0 do
        local nb = s:byte(i + 1)
        if not nb or nb < 128 or nb >= 192 then return i end
        i = i - 1
    end
    return i
end

local function SetTruncatedName(fontString, text, maxWidth)
    fontString:SetText(text)
    if fontString:GetStringWidth() <= maxWidth then return end
    local lo, hi, best = 1, #text, ""
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local candidate = text:sub(1, Utf8Floor(text, mid)) .. "..."
        fontString:SetText(candidate)
        if fontString:GetStringWidth() <= maxWidth then
            best = candidate
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    fontString:SetText(best ~= "" and best or "...")
end

local function ShowBuffCheckHeaders()
    if KART.BuffCheckMode == "advanced" then
        for i, h in ipairs(KART.BuffCheckFrame.headerStrings) do
            if KART.BuffData[i].page == "advanced" then h:Show() else h:Hide() end
        end
        KART.BuffCheckFrame.hIlvl:Show()
        if KART.BuffCheckFrame.hCons and not KART.IS_FOREVER then KART.BuffCheckFrame.hCons:Show() end
        if KART.BuffCheckFrame.bagBtn and not KART.IS_FOREVER then KART.BuffCheckFrame.bagBtn:Show() end
    else
        for i, h in ipairs(KART.BuffCheckFrame.headerStrings) do
            if KART.BuffData[i].page == "advanced" then h:Hide() else h:Show() end
        end
        KART.BuffCheckFrame.hIlvl:Hide()
        if KART.BuffCheckFrame.hCons then KART.BuffCheckFrame.hCons:Hide() end
        if KART.BuffCheckFrame.bagBtn then KART.BuffCheckFrame.bagBtn:Hide() end
    end
end

local function PaintPreviewIndicator(ind, data, i, j)
    if KART.BuffCheckMode == "advanced" then
        if data.page == "advanced" then ind:Show() else ind:Hide() end
    else
        if data.page == "advanced" then ind:Hide() else ind:Show() end
    end

    if data.isGearCheck then
        local textObj = ind.text or ind
        if i == 2 then textObj:SetText("-1"); textObj:SetTextColor(unpack(KART.DANGER)); ind.missingSlots = "5"; ind.tooltipTitle = data.reportLabel or data.label
        else textObj:SetText("OK"); textObj:SetTextColor(unpack(KART.SUCCESS)); ind.missingSlots = nil end
    elseif data.isAddonCheck then
        local textObj = ind.text or ind
        if i == 1 then
            textObj:SetText("OK"); textObj:SetTextColor(unpack(KART.SUCCESS))
        elseif i == 2 then
            textObj:SetText("OLD"); textObj:SetTextColor(unpack(KART.DANGER))
        elseif i == 3 then
            textObj:SetText("-"); textObj:SetTextColor(0.5, 0.5, 0.5)
        else
            textObj:SetText("?"); textObj:SetTextColor(0.5, 0.5, 0.5)
        end
    elseif not data.isRepair then
        ind:SetDesaturated(false)
        if i == 1 and j == 7 then -- Beispiel für auslaufendes Food
            ind:SetAlpha(1.0)
            ind:SetVertexColor(1, 0.8, 0) -- Gelb
        elseif (i + j) % 3 == 0 then
            ind:SetAlpha(0.6)
            ind:SetVertexColor(unpack(KART.DANGER)) -- Fehlend (Rot)
        elseif data.isOil and i == 2 then
            ind:SetAlpha(1.0)
            ind:SetVertexColor(0.8, 0.3, 0.9) -- Lila für Preview
        elseif data.isOil then
            ind:SetAlpha(1.0)
            ind:SetVertexColor(unpack(KART.SUCCESS)) -- best rank, matches setInd's "best" branch
        else
            ind:SetAlpha(1.0)
            ind:SetVertexColor(1, 1, 1) -- Vorhanden
        end
    else
        local textObj = ind.text or ind
        textObj:SetText("85%")
        textObj:SetTextColor(unpack(KART.SUCCESS))
    end
end

local function PaintPreviewRow(row, i, rcPreview, rcReasonsPreview)
    if row.stripeBg then
        if i % 2 == 0 then
            local lr, lg, lb = KART.UI:GetRowStripeColor()
            row.stripeBg:SetColorTexture(lr, lg, lb, 0.5)
            row.stripeBg:Show()
        else
            row.stripeBg:Hide()
        end
    end

    row.name:SetText(L.BC_EXAMPLE_PLAYER .. i)
    row.name:SetTextColor(0.5, 0.5, 1)

    local rc = rcPreview[i]
    -- Only "notready" shows a reason icon in the live path (see the row update below), so the
    -- preview must match — "waiting" never carries a reason.
    local reason = (rc == "notready") and rcReasonsPreview[i] or nil
    if reason then
        row.reasonIcon.reasonText = reason
        row.reasonIcon:Show()
        row.reasonHitbox:Show()
    else
        row.reasonIcon:Hide()
        row.reasonHitbox:Hide()
    end

    KART.SetReadyCheckIcon(row.rcIcon, rc)

    if KART.BuffCheckMode == "advanced" then
        row.ilvlText:SetText(string.format("%.1f", 620 + i))
        row.ilvlText:SetTextColor(0.2, 1, 0.2)
        row.ilvlText:Show()
        PaintConsText(row.consText, true, 12 + i, 1)
        if row.consText then row.consText:Show() end
    else
        row.ilvlText:Hide()
        if row.consText then row.consText:Hide() end
    end

    for j, data in ipairs(KART.BuffData) do
        PaintPreviewIndicator(row.indicators[j], data, i, j)
    end
    row:Show()
end

local function PaintPreviewRows()
    -- Intentional: these preview sample reasons stay hardcoded German by design — sample data
    -- for the settings preview only, never shown in the live ready-check (review 2026-07-24).
    -- Indexed 1..5 explicitly by the loop below (the embedded nil means # / ipairs would stop
    -- early — don't convert these to ipairs). Only "notready" rows carry a reason, matching the
    -- live path, so both sample reasons sit on the one "notready" row: the long one demonstrates
    -- the tooltip wrapping that the reason icon exists for.
    local rcPreview = {"ready", "notready", "waiting", nil, "ready"}
    local rcReasonsPreview = {nil, "Muss kurz zur Tür, der Postbote hat geklingelt", nil, nil, nil}
    for i = 1, 5 do
        PaintPreviewRow(KART.BuffCheckFrame.rows[i], i, rcPreview, rcReasonsPreview)
    end
end

local function PaintLiveRow(row, player, i)
    if row.stripeBg then
        if i % 2 == 0 then
            local lr, lg, lb = KART.UI:GetRowStripeColor()
            row.stripeBg:SetColorTexture(lr, lg, lb, 0.5)
            row.stripeBg:Show()
        else
            row.stripeBg:Hide()
        end
    end

    if KART_Settings.grayOffline then
        row:SetAlpha(player.connected and 1.0 or 0.4)
    else
        row:SetAlpha(1.0)
    end

    KART.SetReadyCheckIcon(row.rcIcon, player.rcStatus)
    SetTruncatedName(row.name, player.name, row.name:GetWidth())
    local cr, cg, cb = KAUtil.ClassColor(player.class)
    if not cr then cr, cg, cb = 1, 1, 1 end
    row.name:SetTextColor(cr, cg, cb)

    if player.reason then
        row.reasonIcon.reasonText = player.reason
        row.reasonIcon:Show()
        row.reasonHitbox:Show()
    else
        row.reasonIcon:Hide()
        row.reasonHitbox:Hide()
    end

    if player.ilvlKnown then
        row.ilvlText:SetText(string.format("%.1f", player.ilvl))
        row.ilvlText:SetTextColor(1, 1, 1)
    else
        row.ilvlText:SetText("?")
        row.ilvlText:SetTextColor(0.5, 0.5, 0.5)
    end
    if KART.BuffCheckMode == "advanced" then
        row.ilvlText:Show()
        PaintConsText(row.consText, player.consKnown, player.consPots, player.consFlasks)
        if row.consText then row.consText:Show() end
    else
        row.ilvlText:Hide()
        if row.consText then row.consText:Hide() end
    end

    for j, buff in ipairs(KART.BuffData) do
        local has = player.states[buff.id]
        if buff.isRepair then has = player.repair end
        local extra
        if buff.isAddonCheck then
            if UnitIsUnit(player.unit, "player") then
                extra = KART.NeighborVersion(buff.isAddonCheck)
            else
                extra = player.shortName and KART.PlayerAddonVersions
                    and KART.PlayerAddonVersions[player.shortName]
                    and KART.PlayerAddonVersions[player.shortName][buff.isAddonCheck]
            end
        end
        setInd(row, j, has, buff, KART.ClassCache, extra)
        if KART.BuffCheckMode == "advanced" then
            if buff.page == "advanced" then row.indicators[j]:Show() else row.indicators[j]:Hide() end
        else
            if buff.page == "advanced" then row.indicators[j]:Hide() else row.indicators[j]:Show() end
        end
    end
    row:Show()
end

local function PaintLiveRows(snap)
    local rows = KART.BuffCheckFrame.rows
    for i, player in ipairs(snap.players) do
        local row = rows[i]
        if not row then break end
        PaintLiveRow(row, player, i)
    end
    KART.BuffCheckFrame.scrollContent:SetHeight(math.min(#snap.players, 40) * 26)
    RefreshOkBanner(false)
end

function KART.UpdateBuffCheck(isPreview)
    if not KART.BuffCheckFrame then return end
    -- Remember which mode the window is currently rendering. The throttled refresh (fired by roster
    -- events, incoming sync data and KART.UpdateStyles) has no argument of its own, so without this
    -- it would re-render the settings preview as live data — replacing the sample rows the moment
    -- the user touches the very sliders the preview exists to demonstrate.
    KART.BuffCheckPreviewActive = isPreview and true or false

    -- Table-Wiederverwendung für bessere Performance
    KART.MissingBuffs = KART.MissingBuffs or {}
    KART.ClassCache = KART.ClassCache or {}
    wipe(KART.ClassCache)

    for _, buff in ipairs(KART.BuffData) do
        if buff.report or buff.whisper then
            KART.MissingBuffs[buff.id] = KART.MissingBuffs[buff.id] or {}
            wipe(KART.MissingBuffs[buff.id])
        end
    end

    -- Alle Zeilen verstecken
    for _, row in ipairs(KART.BuffCheckFrame.rows) do row:Hide() end

    ShowBuffCheckHeaders()

    if isPreview then
        PaintPreviewRows()
        KART.BuffCheckFrame.scrollContent:SetHeight(5 * 26)
        RefreshOkBanner(true)
        return
    end

    local snap = KART.ScanBuffRoster()
    PaintLiveRows(snap)
    if KART.RefreshStatusStripThrottled then KART.RefreshStatusStripThrottled() end
end

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
-- The buff-check rows are not part of KART.UI's generic registries. Names are truncated by
-- measuring the current font (SetTruncatedName), so the repaint stays after the SetFont calls.
if KART.RegisterModule then
    local function RefreshBuffCheckStyle()
        if not KART.BuffCheckFrame or not KART_Settings then return end
        local fontPath = KART.UI:GetFontPath(KART_Settings.fontName)
        local titleSize = 12
        local contentSize = KART_Settings.contentFontSize or 12
        -- Artwork background: only the ground texture fades with buffCheckAlpha so rows,
        -- buttons and text stay fully readable at low opacities.
        if KART.BuffCheckFrame.bg then
            KART.BuffCheckFrame.bg:SetAlpha((KART_Settings.buffCheckAlpha or 90) / 100)
        end
        if KART.BuffCheckFrame.title then
            KART.BuffCheckFrame.title:SetFont(fontPath, titleSize, "OUTLINE")
            KART.BuffCheckFrame.title:SetTextColor(1, 1, 1)
        end
        -- Headers im BuffChecker
        if KART.BuffCheckFrame.hName then KART.BuffCheckFrame.hName:SetFont(fontPath, 10, "") end
        if KART.BuffCheckFrame.hRdy then KART.BuffCheckFrame.hRdy:SetFont(fontPath, 10, "") end
        if KART.BuffCheckFrame.hIlvl then KART.BuffCheckFrame.hIlvl:SetFont(fontPath, 10, "") end
        if KART.BuffCheckFrame.hCons then KART.BuffCheckFrame.hCons:SetFont(fontPath, 10, "") end
        if KART.BuffCheckFrame.headerStrings then
            for _, h in pairs(KART.BuffCheckFrame.headerStrings) do
                h:SetFont(fontPath, 10, "")
            end
        end
        -- Spielerzeilen im BuffChecker
        if KART.BuffCheckFrame.rows then
            for _, row in ipairs(KART.BuffCheckFrame.rows) do
                if row.name then row.name:SetFont(fontPath, contentSize, "") end
                if row.ilvlText then row.ilvlText:SetFont(fontPath, contentSize, "") end
                -- "20 / 40" has 50 px until the next column.
                if row.consText then row.consText:SetFont(fontPath, math.min(contentSize, 14), "") end
                for _, ind in pairs(row.indicators) do
                    if ind.SetFont then ind:SetFont(fontPath, contentSize, "") end
                    if ind.text and ind.text.SetFont then ind.text:SetFont(fontPath, contentSize, "") end
                end
            end
        end
        if KART.BuffCheckFrame:IsShown() and KART.UpdateBuffCheckThrottled then
            KART.UpdateBuffCheckThrottled()
        end
    end

    KART.RegisterModule("buffcheck", {
        OnEnteringWorld = KART.RegisterLibDurability,
        OnStyleUpdate = RefreshBuffCheckStyle,
    })
end
