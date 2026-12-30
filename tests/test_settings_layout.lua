-- The settings cards at small and large text: nothing runs out of its card, nothing covers its
-- neighbour, and up to the default size every control stands where it was built.
--
-- The stub answers 12 for every text height, so this file gives the labels a height that follows
-- font size and line width. 0.45 of the font size per character is a bit wider than the
-- default font on the client ("without flask/food" at 20 is 157px there, 162px here).

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim
local SIZES = { 8, 12, 14, 16, 20 }
local NO_SCROLL = { Settings = true, ["Co-Tank 2"] = true, ["Co-Tank 3"] = true, ["Notes 2"] = true }
local SLOP = 0.5

local function CharWidth(fs) return 0.45 * (fs._fontSize or 12) end
local function Visible(text)
    text = (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("||", "|")
    return (text:gsub("[\128-\191]", ""))
end
-- Greedy wrap: line count and the widest line, in pixels.
local function Lines(fs)
    local text, cw = Visible(fs:GetText()), CharWidth(fs)
    if text == "" then return 0, 0 end
    local room = fs._sizedW and fs._explicitW or math.huge
    if fs:CanWordWrap() == false then return 1, math.min(room, #text * cw) end
    local lines, cur, widest = 1, 0, 0
    for word in text:gmatch("%S+") do
        local w = #word * cw
        local with = cur > 0 and cur + cw + w or w
        if cur > 0 and with > room then
            lines, cur = lines + 1, w
        else
            cur = with
        end
        widest = math.max(widest, cur)
    end
    return lines, widest
end

local function IsText(w) return w:GetObjectType() == "FontString" end
local function Measure(frame)
    for _, region in ipairs({ frame:GetRegions() }) do
        if IsText(region) then
            function region:GetStringHeight()
                local n = Lines(self)
                return n * (self._fontSize or 12)
            end
            function region:GetUnboundedStringWidth() return #Visible(self:GetText()) * CharWidth(self) end
            function region:GetStringWidth() return select(2, Lines(self)) end
        end
    end
    for _, child in ipairs({ frame:GetChildren() }) do Measure(child) end
end

local CONTROL = { Button = true, CheckButton = true, EditBox = true, Slider = true }
local function Collect(frame, out, skip)
    for _, region in ipairs({ frame:GetRegions() }) do
        -- A button's caption lives inside the button and follows the menu size.
        if IsText(region) and region:IsShown() and frame:GetObjectType() ~= "Button"
            and Visible(region:GetText()) ~= "" and region:GetTop() then
            local _, w = Lines(region)
            local l, t = region:GetLeft(), region:GetTop()
            out[#out + 1] = { l = l, r = l + w, t = t, b = t - region:GetStringHeight(),
                name = Visible(region:GetText()) }
        end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child:IsShown() and not skip[child] then
            if CONTROL[child:GetObjectType()] and child:GetTop() then
                out[#out + 1] = { l = child:GetLeft(), r = child:GetRight(), t = child:GetTop(),
                    b = child:GetBottom(), name = child:GetObjectType() .. " " .. tostring(child:GetName()) }
            end
            if child:GetObjectType() ~= "Button" and child:GetObjectType() ~= "ScrollFrame" then
                Collect(child, out, skip)
            end
        end
    end
end

local function Hits(a, b)
    return a.l < b.r - SLOP and b.l < a.r - SLOP and a.b < b.t - SLOP and b.b < a.t - SLOP
end

local function Problems(card, skip)
    local rects, bad = {}, {}
    Collect(card, rects, skip)
    local l, r, t, b = card:GetLeft(), card:GetRight(), card:GetTop(), card:GetBottom()
    for i, a in ipairs(rects) do
        if a.l < l - SLOP or a.r > r + SLOP or a.t > t + SLOP or a.b < b - SLOP then
            bad[#bad + 1] = "outside: " .. a.name
        end
        for k = i + 1, #rects do
            if Hits(a, rects[k]) then bad[#bad + 1] = a.name .. " x " .. rects[k].name end
        end
    end
    return bad, #rects
end

for _, locale in ipairs({ "enUS", "deDE" }) do
    local sim = F.NewRaid()
    local me = sim.byName.Bramor
    local KART = me.KART
    local function As(fn) return RaidSim.As(me, fn) end
    As(function()
        for k, v in pairs(KART["L_" .. locale]) do KART.L[k] = v end
        KART.CreateTabTitle = KART.CreateTabTitle or function() end
        for _, path in ipairs({
            "MainFrame.lua", "SettingsUI.lua", "BreakTimer.lua", "Notes.lua", "NotesSync.lua",
            "NotesUI.lua", "CoTank.lua", "CoTankUI.lua", "CoTankTaunt.lua", "CoTankSettings.lua",
            "LootCouncilSession.lua", "LootCouncilComms.lua", "LootCouncilLoot.lua",
        }) do
            local chunk = assert(loadstring(assert(io.open(path, "r")):read("*a"), "@" .. path))
            setfenv(chunk, me.env)
            chunk("KeineAhnungRaidTools", KART)
        end
        KART.RC.BuildSettingsCard()
        KART.UI:ApplyLocaleRefreshers()
    end)

    local panels = {
        { "Automation", KART.PromotePanel, 1 }, { "Raidlead", KART.RaidleadPanel, 2 },
        { "Buff-Checker", KART.BuffCheckPanel, 3 }, { "Settings", KART.SettingsPanel, 4 },
        { "Co-Tank 1", KART.SubTabs[6].panels[1], 6, 1 }, { "Co-Tank 2", KART.SubTabs[6].panels[2], 6, 2 },
        { "Co-Tank 3", KART.SubTabs[6].panels[3], 6, 3 },
        { "Notes 1", KART.SubTabs[7].panels[1], 7, 1 }, { "Notes 2", KART.SubTabs[7].panels[2], 7, 2 },
        { "Flyout look", KART.CtFlyoutTabs.panels[1] }, { "Flyout text", KART.CtFlyoutTabs.panels[2] },
        { "Flyout auras", KART.CtFlyoutTabs.panels[3] },
    }
    local skip = { [KART.CtPreviewSlot] = true }
    KART.CtFlyout:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    for _, p in ipairs(panels) do Measure(p[2]) end
    Measure(KART.LootPanel)

    local function Cards(panel)
        local cards = {}
        for _, child in ipairs({ panel:GetChildren() }) do
            if child.shadow then cards[#cards + 1] = child end
        end
        return cards
    end
    local function Style(size, menuSize)
        As(function()
            me.env.KART_Settings.contentFontSize = size
            KART.UI:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = menuSize or 11, contentSize = size })
            KART.RefreshGuildRankChips()
            KART.NT.SizeBossCard()
            KART.RC.LayoutLootPage()
        end)
    end
    local function Positions()
        local out = {}
        -- One line per control: panel, card, name, offset from the card's top.
        for _, p in ipairs(panels) do
            for c, card in ipairs(Cards(p[2])) do
                out[#out + 1] = p[1] .. c .. " h=" .. card:GetHeight()
                for _, child in ipairs({ card:GetChildren() }) do
                    if child:GetTop() then
                        out[#out + 1] = p[1] .. c .. " " .. tostring(child:GetName()) .. " " .. (card:GetTop() - child:GetTop())
                    end
                end
            end
        end
        return out
    end
    -- Against the same font without the flow: what hangs below a label follows it at any size.
    local function Moved(size)
        local flows = KART.UI.cardFlows
        local now, diff = Positions(), {}
        for _, flow in ipairs(flows) do
            for _, item in ipairs(flow.items) do
                T.eq(-select(5, item.w:GetPoint(1)), item.y, "a control keeps its built offset")
            end
        end
        KART.UI.cardFlows = nil
        for _, flow in ipairs(flows) do flow.card.flow = nil; flow.card:SetHeight(flow.minHeight) end
        Style(size)
        local built = Positions()
        for _, flow in ipairs(flows) do flow.card.flow = flow end
        KART.UI.cardFlows = flows
        Style(size)
        for i = 1, math.max(#built, #now) do
            if built[i] ~= now[i] then diff[#diff + 1] = tostring(built[i]) .. " -> " .. tostring(now[i]) end
        end
        return table.concat(diff, "\n")
    end
    for _, size in ipairs(SIZES) do
        Style(size)
        for _, p in ipairs(panels) do
            local cards, seen = Cards(p[2]), 0
            T.truthy(#cards > 0, p[1] .. " has cards")
            for c, card in ipairs(cards) do
                local bad, n = Problems(card, skip)
                seen = seen + n
                -- Up to the default size the built offsets stand, checked below.
                if size > 12 then
                    T.eq(table.concat(bad, "\n"), "",
                        ("%s, %s card %d at %d: nothing overlaps or runs out"):format(locale, p[1], c, size))
                end
            end
            T.truthy(seen > 0, p[1] .. " shows something to check")
            if p[3] then
                As(function()
                    KART.ShowTab(p[3])
                    if p[4] then KART.SubTabs[p[3]].Show(p[4]) end
                end)
                local child = _G.KART_ContentScrollFrame:GetScrollChild()
                local last = p[2]:GetTop()
                for _, card in ipairs(cards) do last = math.min(last, card:GetBottom()) end
                T.truthy(child:GetHeight() >= p[2]:GetTop() - last,
                    ("%s, %s at %d: the scroll reaches the last card (%s >= %s)"):format(
                        locale, p[1], size, child:GetHeight(), p[2]:GetTop() - last))
                if NO_SCROLL[p[1]] and size <= 14 then
                    T.truthy(p[2]:GetTop() - last <= 471, ("%s, %s at %d fits the window: %s"):format(
                        locale, p[1], size, p[2]:GetTop() - last))
                end
                if p[4] then
                    T.truthy(child:GetHeight() <= math.max(471, p[2]:GetTop() - last + 24),
                        p[1] .. ": the scroll ends with the open tab")
                end
            end
        end
        if size <= 12 then
            T.eq(Moved(size), "", locale .. " at " .. size .. ": every control stands where it was built")
        end
    end
    -- Every caption that must stay on one line, at small and large menu text; a menu with each of its
    -- entries. Real font names are longer and may end in dots.
    for _, menuSize in ipairs({ 11, 14, 20 }) do
        Style(12, menuSize)
        local function Fits(btn)
            local w = btn.text:GetUnboundedStringWidth()
            T.truthy(w <= btn:GetWidth() - btn.fitInsets, ("%s at menu size %d: \"%s\" fits (%s of %s)"):format(
                locale, menuSize, btn.text:GetText(), w, btn:GetWidth() - btn.fitInsets))
        end
        for _, btn in ipairs(KART.UI.fitButtons) do Fits(btn) end
        for _, btn in ipairs(KART.UI.choiceButtons) do
            As(function() btn:GetScript("OnClick")(btn) end)
            for _, entry in ipairs(KARTTEST.lastMenu.entries) do
                T.truthy(entry.text, btn.labelKey .. ": every entry has a text")
                if entry.radio then
                    btn.text:SetText(KART.L[btn.labelKey] .. ": " .. entry.text)
                    Fits(btn)
                end
            end
            btn.RefreshChoice()
        end
    end
    -- The loot page: three tabs, as the lead and as a raider, with the longest status line shown.
    -- Up to size 14 no tab scrolls. 471 is the window's 715 less its margins, header and footer.
    local RC = KART.RC
    local mayEdit = KART.LC.MayEditSheet
    local function Longest()
        local text = ""
        for _, key in ipairs({ "LC_SHEET_GAP", "LC_SHEET_EMPTY", "LC_SHEET_BADCHAR", "LC_SHEET_NORIGHT" }) do
            if #KART.L[key] > #text then text = KART.L[key] end
        end
        return text
    end
    for _, role in ipairs({ "lead", "raider" }) do
        KART.LC.MayEditSheet = function() return role == "lead" end
        As(function()
            KART.ShowTab(5)
            RC.RefreshSheetEnablement()
        end)
        for _, size in ipairs({ 12, 14, 16, 20 }) do
            RC.SheetNotice:SetText(role == "lead" and Longest() or "")
            if role == "lead" then
                RC.PathReason:SetText(KART.L.LC_REASON_SOLO_PLAN:format(KART.L.LC_CHIP_KART, KART.L.LC_CHIP_RC))
            end
            Style(size)
            for tab = 1, 3 do
                As(function() RC.ShowLootTab(tab) end)
                local what = ("%s, loot tab %d as %s at %d"):format(locale, tab, role, size)
                local cards = Cards(KART.LootPanel)
                for _, card in ipairs(Cards(RC.LootTabPanels[tab])) do cards[#cards + 1] = card end
                local shown, low = {}, KART.LootPanel:GetTop()
                for _, card in ipairs(cards) do
                    if card:IsShown() then
                        T.eq(table.concat(Problems(card, {}), "\n"), "", what .. ": nothing overlaps or runs out")
                        shown[#shown + 1] = card
                    end
                end
                for i = 1, 3 do
                    local btn = RC.LootTabs[i]
                    shown[#shown + 1] = btn
                    T.truthy(btn.text:GetUnboundedStringWidth() + 2 * 22 <= btn:GetWidth(), what .. ": tab label " .. i)
                end
                if RC.ReasonBar:IsShown() then
                    shown[#shown + 1] = RC.ReasonBar
                    T.truthy(RC.PathReason:GetStringHeight() <= RC.ReasonBar:GetHeight(), what .. ": the reason fits")
                end
                T.eq(#shown, ({ 5, 8, 7 })[tab], what .. ": the cards of this tab")
                for i, a in ipairs(shown) do
                    low = math.min(low, a:GetBottom())
                    for k = i + 1, #shown do
                        T.eq(a:GetLeft() < shown[k]:GetRight() and shown[k]:GetLeft() < a:GetRight()
                            and a:GetBottom() < shown[k]:GetTop() and shown[k]:GetBottom() < a:GetTop(), false,
                            what .. ": blocks " .. i .. " and " .. k .. " stand apart")
                    end
                end
                local used = KART.LootPanel:GetTop() - low
                T.truthy(_G.KART_ContentScrollFrame:GetScrollChild():GetHeight() >= used, what .. ": the scroll reaches the end")
                if size <= 14 then T.truthy(RC.lootPageHeight <= 471, what .. ": no scrolling, " .. RC.lootPageHeight) end
            end
        end
    end
    KART.LC.MayEditSheet = mayEdit
    -- The aura note takes room only while it shows.
    Style(20)
    local note, engine = KART.CtAuraEngineNote, KART.CT.AuraEngineAvailable
    local function CardWith(live)
        KART.CT.AuraEngineAvailable = function() return live end
        As(function() KART.CT.RefreshAuraEngineNote() end)
        T.eq(note:IsShown(), not live, "the note follows the aura engine")
        return KART.CtPreviewCard:GetHeight()
    end
    local with, without = CardWith(false), CardWith(true)
    T.truthy(without < with, ("%s: a hidden aura note leaves no gap (%s < %s)"):format(locale, without, with))
    KART.CT.AuraEngineAvailable = engine
    As(function() KART.CT.RefreshAuraEngineNote() end)
    Style(12)
    T.eq(Moved(12), "", locale .. ": back at the default size the cards are as built")
end
