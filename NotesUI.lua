local addonName, KART = ...
local NT = KART.NT
local KAUI = LibStub("KAUI-1.0")

-- Notes panel. Sync and the event frame stay in NotesSync.lua and register at
-- file load, whether or not this panel is built.

-- =====================================================================
--  Notes panel
-- =====================================================================

local ROW_H = 28
local ROW_GAP = 3

local function rowUnderMouse()
    local foci = GetMouseFoci and GetMouseFoci()
    if type(foci) ~= "table" then return nil end
    for n = 1, #foci do
        local f = foci[n]
        while f do
            if f.encID and f.index then return f end
            f = f.GetParent and f:GetParent()
        end
    end
    return nil
end

-- During a drag the source keeps mouse capture, so GetMouseFoci stays on it.
-- Cursor geometry is what actually follows the pointer across rows.
local function rowAtCursor()
    local panel = NT.bossListFrame
    if not panel or not panel.rows then return nil end
    if type(GetCursorPosition) == "function" then
        local cx, cy = GetCursorPosition()
        if cx and cy then
            for _, r in ipairs(panel.rows) do
                if r.IsShown and r:IsShown() then
                    local scale = r.GetEffectiveScale and r:GetEffectiveScale() or 1
                    if scale and scale ~= 0 then
                        local x, y = cx / scale, cy / scale
                        local left = r.GetLeft and r:GetLeft()
                        local right = r.GetRight and r:GetRight()
                        local top = r.GetTop and r:GetTop()
                        local bottom = r.GetBottom and r:GetBottom()
                        if left and right and top and bottom
                            and x >= left and x <= right
                            and y <= top and y >= bottom then
                            return r
                        end
                    end
                end
            end
        end
    end
    return rowUnderMouse()
end

local function paintDragHighlight(source)
    local panel = NT.bossListFrame
    if not panel or not panel.rows then return end
    local dest = rowAtCursor()
    local ar, ag, ab = 0.3, 0.7, 1
    if KART.UI and KART.UI.AccentColor then
        ar, ag, ab = KART.UI:AccentColor()
    end
    for _, r in ipairs(panel.rows) do
        if r.SetAlpha then
            if r == source then
                r:SetAlpha(0.45)
            else
                r:SetAlpha(1)
            end
        end
        if r.nameText and r.nameText.SetTextColor then
            if dest and r == dest and r ~= source then
                r.nameText:SetTextColor(ar, ag, ab)
            else
                r.nameText:SetTextColor(1, 1, 1)
            end
        end
        if r.dropTint then
            if dest and r == dest and r ~= source then
                if r.dropTint.SetColorTexture then
                    r.dropTint:SetColorTexture(ar, ag, ab, 0.28)
                end
                if r.dropTint.Show then r.dropTint:Show() end
            elseif r.dropTint.Hide then
                r.dropTint:Hide()
            end
        end
    end
end

local function clearDragHighlight()
    local panel = NT.bossListFrame
    if not panel or not panel.rows then return end
    for _, r in ipairs(panel.rows) do
        if r.SetAlpha then r:SetAlpha(1) end
        if r.nameText and r.nameText.SetTextColor then
            r.nameText:SetTextColor(1, 1, 1)
        end
        if r.dropTint and r.dropTint.Hide then r.dropTint:Hide() end
        if r.SetScript then r:SetScript("OnUpdate", nil) end
    end
end

-- Matching WU.bosses row for this encounter + list difficulty. Count 0 and
-- a nil index mean notes-only (Invite/Remove stay disabled).
function NT.WuPlayersFor(encID, diffName)
    if not (KART.WU and KART.WU.IndexForEncounter) then return 0, nil end
    local idx = KART.WU.IndexForEncounter(encID, diffName)
    if not idx then return 0, nil end
    local entry = KART.WU.bosses and KART.WU.bosses[idx]
    return (entry and #(entry.players or {})) or 0, idx
end

-- The boss's NSRT note carries its own invitelist; that wins. A KART paste without
-- NSRT (or a note without invitelist) falls back to the WU library.
function NT.RosterFor(encID, diffName, body)
    local WU = KART.WU
    if not WU then return nil end
    if body and WU.RosterFromText then
        local roster = WU.RosterFromText(body, encID, diffName)
        if roster then return roster end
    end
    local count, idx = NT.WuPlayersFor(encID, diffName)
    if idx and count > 0 then return WU.bosses[idx] end
    return nil
end

local function visibleBossRows()
    local key = NT.CurrentMapKey()
    if KART_Settings then NT.EnsureShape(KART_Settings) end
    local bag = KART_Settings and KART_Settings.ntOrderByInstance[key]
    local order = (bag and bag.order and #bag.order > 0) and bag.order or NT.DefaultEncounterOrder()
    local skipped = (bag and bag.skipped) or {}
    local names = {}
    for _, enc in ipairs(NT.EncountersForMap()) do
        if enc.id then
            names[enc.id] = enc.name
        end
    end
    local _, diff = NT.RaidMapDiff()
    local diffName = NT.DIFFICULTY_NAMES[diff]
    if diffName then
        order = NT.AppendMissingNoteIds(order, diffName)
    end
    local noteByEnc = {}
    if diffName then
        for _, n in ipairs(NT.ListSharedNotes(diffName)) do
            noteByEnc[n.encID] = n.name
            if not names[n.encID] then
                local _, _, headerName = NT.ParseNoteHeader(n.body)
                names[n.encID] = headerName or n.name
            end
        end
    end
    local hasNSRT = NT.HasNSRT()
    local rows = {}
    for _, id in ipairs(order) do
        if not hasNSRT or noteByEnc[id] then
            -- The note Share would send (active, else first), so the row and the raid agree.
            local roster = NT.RosterFor(id, diffName, NT.NoteBody(NT.NoteNameForEncounter(id, diffName)))
            rows[#rows + 1] = {
                id = id,
                name = NT.DisplayBossName(names[id] or tostring(id), diffName),
                skipped = skipped[id] and true or false,
                playerCount = roster and #roster.players or 0,
                roster = roster,
            }
        end
    end
    return rows, key
end

function NT.RefreshBossList() -- luacheck: ignore 561
    local panel = NT.bossListFrame
    if not panel or NT._refreshingList then return end
    NT._refreshingList = true
    local L = KART.L or {}
    if panel.rows then
        for _, row in ipairs(panel.rows) do row:Hide() end
    end
    panel.rows = panel.rows or {}

    local bosses, key = visibleBossRows()
    NT._listMapKey = key
    NT._visibleIds = {}
    for n, boss in ipairs(bosses) do NT._visibleIds[n] = boss.id end
    local cursor = KART_Settings and tonumber(KART_Settings.ntCursor) or 0

    if #bosses == 0 then
        if panel.emptyLabel then
            panel.emptyLabel:SetText(L.NT_STATUS_LAST_BOSS or "")
            panel.emptyLabel:Show()
        end
        panel:SetHeight(24)
        NT.SizeBossCard()
        NT._refreshingList = false
        return
    end
    if panel.emptyLabel then panel.emptyLabel:Hide() end

    local totalH = 0
    for i, boss in ipairs(bosses) do
        local row = panel.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, panel)
            row:SetHeight(ROW_H)
            row:EnableMouse(true)

            row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.nameText:SetPoint("LEFT", 4, 0)
            row.nameText:SetJustifyH("LEFT")
            KART.UI:RegisterLabel(row.nameText)

            row.skipStore = {}
            row.skip = KART.UI:CreateSettingsCheckbox(row, {
                name = nil, label = L.NT_SKIP, y = 0,
                store = row.skipStore, key = "skipped",
                onChanged = function()
                    if NT._refreshingList then return end
                    if row.encID and NT._listMapKey then
                        NT.SetSkipped(NT._listMapKey, row.encID, row.skip:GetChecked())
                    end
                end,
            })
            row.btnRemove = KART.UI:CreateModernButton(row, L.WU_BTN_REMOVE)
            row.btnRemove:SetSize(80, 22)
            row.btnRemove:SetPoint("RIGHT", row, "RIGHT", -4, 0)

            row.btnInvite = KART.UI:CreateModernButton(row, L.WU_BTN_INVITE)
            row.btnInvite:SetSize(80, 22)
            row.btnInvite:SetPoint("RIGHT", row.btnRemove, "LEFT", -8, 0)

            row.skip:ClearAllPoints()
            row.skip:SetPoint("RIGHT", row.btnInvite, "LEFT", -8, 0)
            -- CreateSettingsCheckbox puts the label to the right of the pill; on a
            -- right-aligned row that hangs outside the card. Flip it to the left.
            row.skip.text:ClearAllPoints()
            row.skip.text:SetPoint("RIGHT", row.skip, "LEFT", -8, 0)
            row.skip.text:SetJustifyH("RIGHT")
            row.nameText:SetPoint("RIGHT", row.skip.text, "LEFT", -10, 0)

            row.dropTint = row:CreateTexture(nil, "BACKGROUND")
            row.dropTint:SetAllPoints()
            row.dropTint:Hide()

            row:SetMovable(true)
            row:RegisterForDrag("LeftButton")
            row:SetScript("OnDragStart", function(self)
                NT._dragFrom = self.index
                self._ntDragging = true
                NT._justDragged = false
                if GameTooltip then GameTooltip:Hide() end
                paintDragHighlight(self)
                self:SetScript("OnUpdate", function()
                    paintDragHighlight(self)
                end)
                if KART.UI and KART.UI.WatchDrag then KART.UI:WatchDrag(self) end
            end)
            row:SetScript("OnDragStop", function()
                if KART.UI and KART.UI.EndDragWatch then KART.UI:EndDragWatch(row) end
                row._ntDragging = nil
                local dest = rowAtCursor()
                local from = NT._dragFrom
                NT._dragFrom = nil
                clearDragHighlight()
                local moved = from and dest and dest.index and from ~= dest.index
                NT._justDragged = moved and true or nil
                if moved then
                    NT.Move(from, dest.index)
                end
            end)
            -- A hide mid-drag drops the drag. A later show must not move a boss.
            row:HookScript("OnHide", function(self)
                if not self._ntDragging then return end
                self._ntDragging = nil
                NT._dragFrom = nil
                clearDragHighlight()
            end)
            row:SetScript("OnMouseUp", function(self, button)
                if button ~= "LeftButton" then return end
                if NT._justDragged then
                    NT._justDragged = nil
                    return
                end
                local foci = GetMouseFoci and GetMouseFoci()
                if type(foci) == "table" then
                    for n = 1, #foci do
                        local f = foci[n]
                        while f do
                            if self.skip and (f == self.skip or f == self.skip.text) then return end
                            if self.btnInvite and (f == self.btnInvite or f == self.btnInvite.text) then return end
                            if self.btnRemove and (f == self.btnRemove or f == self.btnRemove.text) then return end
                            f = f.GetParent and f:GetParent()
                        end
                    end
                end
                if self.encID then NT.SetCursor(self.encID) end
            end)
            row:SetScript("OnEnter", function(self)
                local Lx = KART.L or {}
                if not GameTooltip or not Lx.DESC_NT_SET_CURSOR then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(Lx.DESC_NT_SET_CURSOR, 1, 1, 1)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)

            panel.rows[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -((i - 1) * (ROW_H + ROW_GAP)))
        row:SetPoint("RIGHT", panel, "RIGHT", 0, 0)

        local label = i .. ". " .. NT.escapeUI(boss.name or "")
        if boss.id == cursor then label = "> " .. label end
        if (boss.playerCount or 0) > 0 then
            label = label .. " |cff888888(" .. boss.playerCount .. ")|r"
        end
        row.encID = boss.id
        row.index = i
        row.roster = boss.roster
        row.nameText:SetText(label)
        row.skip:SetChecked(boss.skipped)

        local canAct = boss.roster
            and KART.WU
            and not (KART_Settings and KART_Settings.wuModuleEnabled == false)
        if canAct then
            row.btnInvite:Enable()
            row.btnRemove:Enable()
        else
            row.btnInvite:Disable()
            row.btnRemove:Disable()
        end
        row.btnInvite:SetScript("OnClick", function()
            if row.roster and KART.WU then KART.WU.InviteRoster(row.roster) end
        end)
        row.btnRemove:SetScript("OnClick", function()
            if row.roster and KART.WU then KART.WU.RemoveRoster(row.roster) end
        end)

        row:Show()
        totalH = i * (ROW_H + ROW_GAP)
    end

    panel:SetHeight(math.max(totalH, 24))
    NT.SizeBossCard(totalH)
    NT._refreshingList = false
end

-- The card follows its rows, or the one line it shows without any. No argument: same rows,
-- new font.
function NT.SizeBossCard(rowsHeight)
    local card, panel = NT.bossListCard, NT.bossListFrame
    if not card or not panel then return end
    local label = panel.emptyLabel
    if #(NT._visibleIds or {}) == 0 and label then
        card:SetHeight(38 + 2 + math.max(12, label.GetStringHeight and label:GetStringHeight() or 12) + 12)
    elseif rowsHeight then
        card:SetHeight(math.max(rowsHeight, 24) + 52)
    end
    -- A long name wraps at the default size and would leave its row at a larger one.
    local wrap = (KART.UI and KART.UI.lastContentSize or 12) <= 12
    for _, row in ipairs(panel.rows or {}) do row.nameText:SetWordWrap(wrap) end
    if KART.UpdateScrollRange then KART.UpdateScrollRange() end
end

function NT.BuildPanel(parent)
    if NT._panelBuilt then return end
    NT._panelBuilt = true
    local L = KART.L

    -- Raid night on the first tab, what is set up once on the second.
    local stacks = {}
    local tabs = KART.UI:CreateTabs({
        host = parent, x = 20, y = 12, labelKeys = { "NT_TAB_RAID", "NT_TAB_SETUP" },
        onShow = function(tab)
            KART.TabStacks[7] = stacks[tab]
            -- The font may have changed while the boss list was on the closed tab.
            NT.SizeBossCard()
            KART.UpdateScrollRange()
        end,
    })
    KART.SubTabs[7] = tabs
    local raidTab, setupTab = tabs.panels[1], tabs.panels[2]
    local top = 46 -- 12 above the tabs, 26 for them, 8 below

    local enableCard = KART.UI:CreateCard(setupTab)
    enableCard:SetPoint("TOPLEFT", setupTab, "TOPLEFT", 20, -top)
    enableCard:SetSize(500, 88)
    KART.CbNtModuleEnabled = KART.UI:CreateSettingsCheckbox(enableCard, {
        name = "KART_NtModuleEnabled", label = L.SET_NT_MODULE_ENABLED,
        store = KART.SettingsStore, key = "ntModuleEnabled", y = -20,
        tooltip = L.DESC_NT_MODULE_ENABLED,
        onChanged = function()
            if KART.RefreshModuleChips then KART.RefreshModuleChips() end
            if KART_Settings and KART_Settings.ntModuleEnabled then
                NT.OnModuleEnabled()
            end
        end,
    })
    KART.CbNtModuleEnabled.text:SetWidth(430)
    KART.CbNtModuleEnabled.text:SetJustifyH("LEFT")

    KART.CbWuModule = KART.UI:CreateSettingsCheckbox(enableCard, {
        name = "KART_WuModuleEnabled", label = L.SET_WU_MODULE_ENABLED,
        store = KART.SettingsStore, key = "wuModuleEnabled", y = -52,
        tooltip = L.DESC_WU_MODULE_ENABLED,
        onChanged = function()
            if KART.RefreshModuleChips then KART.RefreshModuleChips() end
            NT.RefreshBossList()
        end,
    })
    KART.CbWuModule.text:SetWidth(430)
    KART.CbWuModule.text:SetJustifyH("LEFT")

    local opCard = KART.UI:CreateCard(raidTab)
    opCard:SetPoint("TOPLEFT", raidTab, "TOPLEFT", 20, -top)
    opCard:SetSize(500, 90)

    local opLabel = opCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    opLabel:SetPoint("TOPLEFT", opCard, "TOPLEFT", 20, -15)
    opLabel:SetText(L.NT_LABEL_OPERATOR)
    KART.UI:RegisterLabel(opLabel)

    NT.OperatorEditBox = KART.UI:CreateStyledEditBox(opCard, "KART_NtOperatorEditBox")
    NT.OperatorEditBox:SetSize(460, 28)
    NT.OperatorEditBox:SetPoint("TOPLEFT", opLabel, "BOTTOMLEFT", 0, -8)
    NT.OperatorEditBox:SetScript("OnTextChanged", function(self)
        if NT._syncingOperator then return end
        if not KART_Settings then return end
        if not NT.MayEditOperator() then return end
        KART_Settings.ntOperatorName = self:GetText() or ""
    end)
    NT.OperatorEditBox:SetScript("OnEditFocusLost", function(self)
        NT.CommitOperatorName(self:GetText() or "")
    end)
    NT.OperatorEditBox:SetScript("OnEnter", function(self)
        local Lx = KART.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Lx.NT_LABEL_OPERATOR, 1, 1, 1)
        GameTooltip:AddLine(Lx.DESC_NT_OPERATOR, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    NT.OperatorEditBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
    NT.SyncOperatorEditBox()

    local importCard = KART.UI:CreateCard(setupTab)
    importCard:SetPoint("TOPLEFT", enableCard, "BOTTOMLEFT", 0, -12)
    importCard:SetSize(500, 190)

    local pasteLabel = importCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pasteLabel:SetPoint("TOPLEFT", 20, -15)
    pasteLabel:SetText(L.NT_LABEL_PASTE)
    KART.UI:RegisterLabel(pasteLabel)

    local pasteBG = CreateFrame("Frame", nil, importCard, "BackdropTemplate")
    pasteBG:SetSize(460, 90)
    pasteBG:SetPoint("TOPLEFT", 20, -35)
    KART.UI:SetPixelBackdrop(pasteBG, {
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    pasteBG:SetBackdropColor(0.03, 0.05, 0.08, 0.9)
    pasteBG:SetBackdropBorderColor(0.15, 0.2, 0.26, 1)
    KART.UI:ApplyRoundedMask(pasteBG, KAUI.CORNER_RADIUS_LG)

    local pasteScroll = CreateFrame("ScrollFrame", "KART_NTPasteScroll", pasteBG, "UIPanelScrollFrameTemplate")
    pasteScroll:SetPoint("TOPLEFT", 4, -4)
    pasteScroll:SetPoint("BOTTOMRIGHT", -22, 4)
    local pasteScrollThumb = KART.UI:StripScrollbarTextures(pasteScroll)
    if pasteScrollThumb then pasteScrollThumb:SetSize(6, 16) end
    KART.UI:RegisterAccentTexture(pasteScrollThumb, 0.6)

    NT.ImportEditBox = CreateFrame("EditBox", "KART_NTImportEditBox", pasteScroll)
    NT.ImportEditBox:SetWidth(428)
    NT.ImportEditBox:SetHeight(300)
    NT.ImportEditBox:SetMultiLine(true)
    NT.ImportEditBox:SetAutoFocus(false)
    NT.ImportEditBox:SetFontObject("GameFontHighlightSmall")
    NT.ImportEditBox:SetScript("OnTextChanged", function() end)
    NT.ImportEditBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    NT.ImportEditBox:SetScript("OnEditFocusGained", function()
        local r, g, b = KART.UI:AccentColor()
        pasteBG:SetBackdropBorderColor(r, g, b, 1)
    end)
    NT.ImportEditBox:SetScript("OnEditFocusLost", function()
        pasteBG:SetBackdropBorderColor(0.15, 0.2, 0.26, 1)
    end)
    pasteScroll:SetScrollChild(NT.ImportEditBox)
    KART.UI:RegisterEditBox(NT.ImportEditBox)

    local pasteClickCatcher = CreateFrame("Frame", nil, pasteBG)
    pasteClickCatcher:SetAllPoints(pasteScroll)
    pasteClickCatcher:SetFrameLevel(math.max(pasteScroll:GetFrameLevel() - 1, 0))
    pasteClickCatcher:EnableMouse(true)
    pasteClickCatcher:SetScript("OnMouseDown", function()
        NT.ImportEditBox:SetFocus()
        NT.ImportEditBox:SetCursorPosition(#NT.ImportEditBox:GetText())
    end)

    NT.BtnImport = KART.UI:CreateModernButton(importCard, L.NT_BTN_IMPORT)
    NT.BtnImport:SetSize(180, 26)
    NT.BtnImport:SetPoint("TOPLEFT", 20, -135)
    NT.BtnImport:SetScript("OnEnter", function(self)
        local Lx = KART.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Lx.NT_BTN_IMPORT, 1, 1, 1)
        GameTooltip:AddLine(Lx.DESC_NT_PASTE, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    NT.BtnImport:SetScript("OnLeave", function() GameTooltip:Hide() end)
    NT.BtnImport:SetScript("OnClick", function()
        local Lx = KART.L or {}
        local text = NT.ImportEditBox and NT.ImportEditBox:GetText() or ""
        local status, n = NT.ImportReminderText(text)
        local msg
        if status == "ok" then
            msg = string.format(Lx.NT_STATUS_IMPORTED or "%d", n or 0)
        elseif status == "empty" then
            msg = Lx.NT_STATUS_IMPORT_EMPTY or ""
        elseif status == "parse" then
            msg = Lx.NT_STATUS_IMPORT_PARSE or ""
        else
            msg = Lx.NT_STATUS_NO_NSRT or ""
        end
        if NT.importStatusLabel and NT.importStatusLabel.SetText then
            NT.importStatusLabel:SetText(NT.escapeUI(msg))
            KART.UI:ReflowCard(NT.importCard)
            if KART.UpdateScrollRange then KART.UpdateScrollRange() end
        end
        NT.SetStatus(msg)
        if status ~= "ok" and msg ~= "" then NT.PlayerPrint(msg) end
    end)

    NT.BtnDeleteNotes = KART.UI:CreateModernButton(importCard, L.NT_BTN_DELETE)
    NT.BtnDeleteNotes:SetSize(180, 26)
    NT.BtnDeleteNotes:SetPoint("LEFT", NT.BtnImport, "RIGHT", 10, 0)
    NT.BtnDeleteNotes:SetScript("OnEnter", function(self)
        local Lx = KART.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Lx.NT_BTN_DELETE, 1, 1, 1)
        GameTooltip:AddLine(Lx.DESC_NT_DELETE, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    NT.BtnDeleteNotes:SetScript("OnLeave", function() GameTooltip:Hide() end)
    NT.BtnDeleteNotes:SetScript("OnClick", function()
        local Lx = KART.L or {}
        if StaticPopupDialogs and StaticPopupDialogs["KART_NT_DELETE_CONFIRM"] then
            StaticPopupDialogs["KART_NT_DELETE_CONFIRM"].text = Lx.NT_DELETE_CONFIRM or ""
        end
        StaticPopup_Show("KART_NT_DELETE_CONFIRM")
    end)

    NT.importStatusLabel = importCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    NT.importStatusLabel:SetPoint("TOPLEFT", 20, -168)
    NT.importStatusLabel:SetWidth(460)
    NT.importStatusLabel:SetJustifyH("LEFT")
    NT.importStatusLabel:SetTextColor(0.5, 0.5, 0.5)
    KART.UI:RegisterLabel(NT.importStatusLabel)

    local bossCard = KART.UI:CreateCard(raidTab)
    bossCard:SetPoint("TOPLEFT", opCard, "BOTTOMLEFT", 0, -12)
    bossCard:SetSize(500, 80)
    NT.bossListCard = bossCard
    local bossLabel = bossCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    bossLabel:SetPoint("TOPLEFT", bossCard, "TOPLEFT", 20, -15)
    KART.UI:RegisterLabel(bossLabel, "NT_LABEL_BOSSES")

    NT.BtnResetOrder = KART.UI:CreateModernButton(bossCard, L.NT_BTN_RESET_ORDER)
    NT.BtnResetOrder:SetSize(160, 24)
    NT.BtnResetOrder:SetPoint("TOPRIGHT", bossCard, "TOPRIGHT", -12, -10)
    NT.BtnResetOrder:SetScript("OnClick", function() NT.ResetOrder() end)

    NT.bossListFrame = CreateFrame("Frame", nil, bossCard)
    NT.bossListFrame:SetPoint("TOPLEFT", bossCard, "TOPLEFT", 16, -38)
    NT.bossListFrame:SetPoint("BOTTOMRIGHT", bossCard, "BOTTOMRIGHT", -16, 12)
    NT.bossListFrame.rows = {}

    NT.bossListFrame.emptyLabel = NT.bossListFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    NT.bossListFrame.emptyLabel:SetPoint("TOPLEFT", 4, -2)
    NT.bossListFrame.emptyLabel:SetTextColor(0.45, 0.45, 0.45)
    KART.UI:RegisterLabel(NT.bossListFrame.emptyLabel)

    local shareCard = KART.UI:CreateCard(raidTab)
    shareCard:SetPoint("TOPLEFT", bossCard, "BOTTOMLEFT", 0, -12)
    shareCard:SetSize(500, 80)

    NT.BtnShareNow = KART.UI:CreateModernButton(shareCard, L.NT_BTN_SHARE)
    NT.BtnShareNow:SetSize(180, 26)
    NT.BtnShareNow:SetPoint("TOPLEFT", 20, -16)
    NT.BtnShareNow:SetScript("OnClick", function() NT.ShareNow() end)

    NT.BtnSkipAdvance = KART.UI:CreateModernButton(shareCard, L.NT_BTN_SKIP_ADVANCE)
    NT.BtnSkipAdvance:SetSize(200, 26)
    NT.BtnSkipAdvance:SetPoint("LEFT", NT.BtnShareNow, "RIGHT", 10, 0)
    NT.BtnSkipAdvance:SetScript("OnClick", function() NT.SkipAndAdvance() end)

    NT.statusLabel = shareCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    NT.statusLabel:SetPoint("TOPLEFT", 20, -50)
    NT.statusLabel:SetWidth(460)
    NT.statusLabel:SetJustifyH("LEFT")
    NT.statusLabel:SetTextColor(0.5, 0.5, 0.5)
    KART.UI:RegisterLabel(NT.statusLabel)

    KART.UI:FlowCard(enableCard)
    KART.UI:FlowCard(opCard, { chains = { [opLabel] = { 8, NT.OperatorEditBox } } })
    KART.UI:FlowCard(importCard)
    KART.UI:FlowCard(shareCard)
    NT.importCard, NT.shareCard = importCard, shareCard
    stacks[1] = { top, opCard, 12, bossCard, 12, shareCard, 24 }
    stacks[2] = { top, enableCard, 12, importCard, 24 }

    NT.RefreshBossList()
    NT.RefreshStatus()

    if parent.HookScript then
        parent:HookScript("OnShow", function()
            -- Without the module there is nothing to run yet: the switches come first.
            if not tabs.current then tabs.Show(KART_Settings.ntModuleEnabled and 1 or 2) end
            NT.RefreshBossList()
            NT.RefreshStatus()
            NT.SyncOperatorEditBox()
        end)
    end

    KART.UI:RegisterLocaleRefresher(function()
        local Lx = KART.L
        if KART.CbNtModuleEnabled then
            KART.CbNtModuleEnabled.text:SetText(Lx.SET_NT_MODULE_ENABLED)
            KART.CbNtModuleEnabled.tooltipText = Lx.DESC_NT_MODULE_ENABLED
        end
        if KART.CbWuModule then
            KART.CbWuModule.text:SetText(Lx.SET_WU_MODULE_ENABLED)
            KART.CbWuModule.tooltipText = Lx.DESC_WU_MODULE_ENABLED
        end
        if opLabel then opLabel:SetText(Lx.NT_LABEL_OPERATOR) end
        if pasteLabel then pasteLabel:SetText(Lx.NT_LABEL_PASTE) end
        if NT.BtnImport and NT.BtnImport.text then
            NT.BtnImport.text:SetText(Lx.NT_BTN_IMPORT)
        end
        if NT.BtnDeleteNotes and NT.BtnDeleteNotes.text then
            NT.BtnDeleteNotes.text:SetText(Lx.NT_BTN_DELETE)
        end
        if NT.BtnResetOrder and NT.BtnResetOrder.text then
            NT.BtnResetOrder.text:SetText(Lx.NT_BTN_RESET_ORDER)
        end
        if NT.BtnShareNow and NT.BtnShareNow.text then
            NT.BtnShareNow.text:SetText(Lx.NT_BTN_SHARE)
        end
        if NT.BtnSkipAdvance and NT.BtnSkipAdvance.text then
            NT.BtnSkipAdvance.text:SetText(Lx.NT_BTN_SKIP_ADVANCE)
        end
        if NT.bossListFrame and NT.bossListFrame.rows then
            for _, row in ipairs(NT.bossListFrame.rows) do
                if row.skip and row.skip.text then row.skip.text:SetText(Lx.NT_SKIP) end
                if row.btnInvite and row.btnInvite.text then
                    row.btnInvite.text:SetText(Lx.WU_BTN_INVITE)
                end
                if row.btnRemove and row.btnRemove.text then
                    row.btnRemove.text:SetText(Lx.WU_BTN_REMOVE)
                end
            end
        end
        NT.RefreshStatus()
    end)
end

function NT.SyncWidgets()
    local settingsMap = {}
    if KART.CbNtModuleEnabled then settingsMap[KART.CbNtModuleEnabled] = "ntModuleEnabled" end
    if KART.CbWuModule then settingsMap[KART.CbWuModule] = "wuModuleEnabled" end
    if NT.OperatorEditBox then settingsMap[NT.OperatorEditBox] = "ntOperatorName" end
    KART.ApplySettingsMap(settingsMap)
    NT.SyncOperatorEditBox()
    NT.RefreshBossList()
    NT.RefreshStatus()
end

if KART.NotesPanel then
    NT.BuildPanel(KART.NotesPanel)
end

-- Core.lua dispatches this. The guard is for harnesses that load this file without Utils.lua.
if KART.RegisterModule then
    KART.RegisterModule("notes", {
        SyncWidgets = NT.SyncWidgets,
        OnStyleUpdate = function() NT.SizeBossCard() end,
    })
end
