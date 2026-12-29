local addonName, KART = ...
if KART.IS_FOREVER then return end

-- /kart loot: a council session for what already lies in the raid leader's bags. It is
-- the one way back for every drop that did not get a session after its kill.
-- The window only picks. LootCouncilLoot.lua knows the bags and opens the session, and
-- the solo test shows the same window with its own copies.

KART.LCBags = KART.LCBags or {}
local Bags = KART.LCBags
local LCWindows = KART.LCWindows

local WIDTH, PAD, GAP = 380, 12, 4
local MAX_ROWS = 10
local ROW_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
}

local frame, onOpen
local items, rows, skipped = {}, {}, {}

local function Say(text)
    print("|cff00ff00KART:|r " .. text)
end

local function Chosen()
    local out = {}
    for i = 1, #items do
        if not skipped[i] then out[#out + 1] = items[i] end
    end
    return out
end

local function PaintRow(row, on)
    local ui = KART.UI
    row:SetAlpha(on and 1 or 0.45)
    row.check:SetShown(on)
    local r, g, b = 0.18, 0.18, 0.22
    if on then r, g, b = ui:AccentColor() end
    row:SetBackdropBorderColor(r, g, b, 1)
end

local function NewRow(i)
    local ui = KART.UI
    local row = CreateFrame("Button", nil, frame.scroll.child, "BackdropTemplate")
    row._lcKind = "button"
    ui:SetPixelBackdrop(row, ROW_BACKDROP)
    row:SetBackdropColor(0.08, 0.08, 0.09, 0.92)
    row.icon = LCWindows.CreateItemIcon(row, 22)
    row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetJustifyH("LEFT")
    ui:RegisterLabel(row.name)
    row.check = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.check:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.check:SetText(LCWindows.CheckIcon(14))
    row:SetScript("OnClick", function()
        skipped[i] = not skipped[i]
        Bags.Layout()
    end)
    rows[i] = row
    return row
end

local function Build()
    if frame then return end
    local ui = KART.UI
    frame = CreateFrame("Frame", "KART_LCBags", UIParent, "BackdropTemplate")
    LCWindows.Dress(frame, { titleKey = "LC_LOOT_TITLE", anchor = { x = -WIDTH / 2, y = 200 }, escape = true })
    -- A question, not a window to keep around.
    frame.minBtn:Hide()
    frame.scroll = ui:CreateScrollArea(frame, nil, { trackWidth = 14, alpha = 0.6 })
    frame.scroll._lcKind = "scroll"
    local btn = ui:CreateModernButton(frame, "")
    btn._lcKind = "button"
    btn.text._lcKind = "text"
    btn:SetScript("OnClick", function()
        local chosen = Chosen()
        frame:Hide()
        if #chosen > 0 and onOpen then onOpen(chosen) end
    end)
    frame.openBtn = btn
    frame:Hide()
end

function Bags.Layout()
    if not frame then return end
    local m = LCWindows.Metrics()
    local rowH = math.max(m.rowH, 30)
    local listH = #items * (rowH + GAP) - GAP
    local viewH = math.min(listH, MAX_ROWS * (rowH + GAP) - GAP)
    frame:SetSize(WIDTH, m.headerH + PAD + viewH + m.actionBarH)
    LCWindows.PlaceHeaderButtons(frame, m.headerH)
    LCWindows.MoveHeaderLine(frame, m.headerH)
    frame.title:ClearAllPoints()
    frame.title:SetPoint("LEFT", frame, "TOPLEFT", 14, -m.headerH / 2)
    LCWindows.CapTitle(frame.title, frame.close, 6, m.lineH)

    local scroll = frame.scroll
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -(m.headerH + PAD))
    scroll:SetSize(WIDTH - 2 * PAD, viewH)
    LCWindows.TopFor(scroll, items)
    scroll:UpdateScrollVisibility(listH)
    local rowW = WIDTH - 2 * PAD - (listH > viewH and m.scrollTrackW or 0)
    for i = 1, math.max(#items, #rows) do
        local row = rows[i] or NewRow(i)
        row:SetShown(items[i] ~= nil)
        if items[i] then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", scroll.child, "TOPLEFT", 0, -(i - 1) * (rowH + GAP))
            row:SetSize(rowW, rowH)
            row.icon:SetItem(items[i].link)
            row.name:SetText(items[i].link)
            -- Left of it the icon, right of it the check mark.
            LCWindows.FitText(row.name, rowW - 66, m.lineH)
            PaintRow(row, not skipped[i])
        end
    end

    local btn, n = frame.openBtn, #Chosen()
    btn.text:SetText(string.format(KART.L.LC_LOOT_OPEN, n))
    btn:SetSize(math.min(LCWindows.TextWidth(btn.text) + 24, WIDTH - 2 * PAD), m.btnH)
    btn:ClearAllPoints()
    btn:SetPoint("BOTTOM", frame, "BOTTOM", 0, (m.actionBarH - m.btnH) / 2)
    if n > 0 then btn:Enable() else btn:Disable() end
end

-- list holds one table with a link per item. open gets the ones that stayed chosen.
function Bags.Show(list, open)
    Build()
    items, onOpen, skipped = list, open, {}
    LCWindows.PlaceDefault(frame)
    Bags.Layout()
    frame:Show()
end

function Bags.Window()
    return frame
end

function Bags.Row(i)
    return rows[i]
end

function Bags.Command()
    local loot = KART.LCLoot
    local why = loot.BagsRefusal()
    if why then return Say(why) end
    local list = loot.BagItems()
    if #list == 0 then return Say(KART.L.LC_LOOT_NONE) end
    Bags.Show(list, function(chosen)
        -- A kill can have opened its session while the window was up.
        local late = loot.BagsRefusal()
        if late then return Say(late) end
        local ok, failed = loot.OpenBags(chosen)
        if not ok then Say(string.format(KART.L.LC_LOOT_FAILED, tostring(failed))) end
    end)
end
