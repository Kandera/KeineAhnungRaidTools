-- The settings cards at small and large text: nothing runs out of its card, nothing covers its
-- neighbour, and up to the default size every control stands where it was built.
--
-- The stub answers 12 for every text height, so this file gives the labels a height that follows
-- font size and line width. 0.45 of the font size per character is a bit wider than the
-- default font on the client ("without flask/food" at 20 is 157px there, 162px here).

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim
local SIZES = { 8, 12, 13, 16, 20 }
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
        { "Loot", KART.LootPanel, 5 }, { "Co-Tank", KART.CoTankPanel, 6 },
        { "Notes", KART.NotesPanel, 7 },
        { "Flyout look", KART.CtFlyoutPanels[1] }, { "Flyout text", KART.CtFlyoutPanels[2] },
        { "Flyout auras", KART.CtFlyoutPanels[3] },
    }
    local skip = { [KART.CtPreviewSlot] = true }
    KART.CtFlyout:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    for _, p in ipairs(panels) do Measure(p[2]) end

    local function Cards(panel)
        local cards = {}
        for _, child in ipairs({ panel:GetChildren() }) do
            if child.shadow then cards[#cards + 1] = child end
        end
        return cards
    end
    local function Style(size)
        As(function()
            me.env.KART_Settings.contentFontSize = size
            KART.UI:ApplyStyle({ font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = size })
            KART.RefreshGuildRankChips()
            KART.NT.SizeBossCard()
            KART.RC.LayoutSettingsCard()
        end)
    end
    local function Positions()
        local out = {}
        -- One line per control: panel, card, name, offset from the card's top.
        for _, p in ipairs(panels) do
            for c, card in ipairs(Cards(p[2])) do
                if card ~= KART.RC.SettingsCard then
                    out[#out + 1] = p[1] .. c .. " h=" .. card:GetHeight()
                    for _, child in ipairs({ card:GetChildren() }) do
                        if child:GetTop() then
                            out[#out + 1] = p[1] .. c .. " " .. tostring(child:GetName()) .. " " .. (card:GetTop() - child:GetTop())
                        end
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
                As(function() KART.ShowTab(p[3]) end)
                local child = _G.KART_ContentScrollFrame:GetScrollChild()
                local last = p[2]:GetTop()
                for _, card in ipairs(cards) do last = math.min(last, card:GetBottom()) end
                T.truthy(child:GetHeight() >= p[2]:GetTop() - last,
                    ("%s, %s at %d: the scroll reaches the last card (%s >= %s)"):format(
                        locale, p[1], size, child:GetHeight(), p[2]:GetTop() - last))
            end
        end
        if size <= 12 then
            T.eq(Moved(size), "", locale .. " at " .. size .. ": every control stands where it was built")
        end
    end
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
