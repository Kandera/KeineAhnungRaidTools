-- LC6d geometry for the vote window and the trade window. Panel rules wait
-- until that frame sets _lcDesign. G7 and S2-S4 and S6 stay on the panel.

local F = dofile("tests/raid_fixture.lua")
local RaidSim = F.RaidSim

local BRAMOR = "Player-1096-0A1B2C3D"
local MERRIT = "Player-1096-0A1B2C3E"
local CORVIN = "Player-1096-0A1B2C3F"
local ALRIC = "Player-1096-0A1B2C40"
local SINJA = "Player-1096-0A1B2C41"

local sim, bramor, merrit, alric = F.NewRaid({
    "LootCouncilSession.lua",
    "LootHistory.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilVote.lua",
    "LootCouncilPanel.lua",
})
local sinja = sim.byName.Sinja

local SCALES = { 0.64, 0.711, 0.85, 1.0 }
local FONTS = { { menu = 11, content = 13 }, { menu = 20, content = 20 } }
local SLOP = 0.5
local KINDS = { text = true, button = true, edit = true, icon = true, badge = true, thumb = true }

local function refill()
    for _, client in ipairs(sim.clients) do
        local ctl = client.CTL
        if ctl then
            ctl.HardThrottlingBeginTime = -math.huge
            ctl.avail = ctl.BURST
            ctl.bQueueing = false
            if ctl.Frame then ctl.Frame:Hide() end
            if ctl.Prio then
                for _, prio in pairs(ctl.Prio) do
                    prio.ByName = {}
                    prio.avail = 0
                    if prio.Ring then prio.Ring.pos = nil end
                    if prio.Blocked then prio.Blocked.pos = nil end
                end
            end
        end
    end
end

local function boxOf(widget)
    if not widget or not widget.GetLeft then return nil end
    local left, bottom = widget:GetLeft(), widget:GetBottom()
    local right, top = widget:GetRight(), widget:GetTop()
    if type(left) ~= "number" or type(bottom) ~= "number" then return nil end
    if type(right) ~= "number" or type(top) ~= "number" then return nil end
    return { l = left, b = bottom, r = right, t = top }
end

local function overlaps(a, b)
    return a.l < b.r - SLOP and b.l < a.r - SLOP and a.b < b.t - SLOP and b.b < a.t - SLOP
end

local function ancestor(node, root)
    local guard = 0
    while node and guard < 30 do
        if node == root then return true end
        if not node.GetParent then return false end
        node = node:GetParent()
        guard = guard + 1
    end
    return false
end

local function scrollOf(widget)
    local node = widget and widget.GetParent and widget:GetParent()
    local guard = 0
    while node and guard < 30 do
        if node._lcKind == "scroll" then return node end
        if not node.GetParent then return nil end
        node = node:GetParent()
        guard = guard + 1
    end
    return nil
end

local function fullyInside(inner, outer)
    return inner.l >= outer.l - SLOP and inner.r <= outer.r + SLOP
        and inner.t <= outer.t + SLOP and inner.b >= outer.b - SLOP
end

local function clipped(widget)
    local scroll = scrollOf(widget)
    if not scroll then return false end
    local inner, outer = boxOf(widget), boxOf(scroll)
    if not inner or not outer then return true end
    return not fullyInside(inner, outer)
end

local function collect(root)
    local out = {}
    local function walk(frame)
        local kids = { frame:GetChildren() }
        for n = 1, #kids do
            local child = kids[n]
            if child and child.IsVisible and child:IsVisible() then
                local kind = child._lcKind
                if not kind and (child._font or child._fontObject) then kind = "text" end
                if KINDS[kind] then
                    out[#out + 1] = { frame = child, kind = kind, box = boxOf(child), cut = clipped(child) }
                end
                walk(child)
            end
        end
    end
    walk(root)
    return out
end

local function tagOf(item)
    local frame = item.frame
    local name = frame.GetName and frame:GetName()
    if type(name) == "string" and name ~= "" then return item.kind .. " " .. name end
    local text = frame.GetText and frame:GetText()
    if type(text) == "string" and text ~= "" then
        if #text > 24 then text = text:sub(1, 24) end
        return item.kind .. " '" .. text .. "'"
    end
    return item.kind
end

local function checkContain(window, items, tag)
    local outer = boxOf(window)
    T.truthy(outer, tag .. " window has a rectangle")
    if not outer then return end
    for n = 1, #items do
        local item = items[n]
        local inner = item.box
        T.truthy(inner, tag .. " " .. tagOf(item) .. " has a rectangle")
        if inner then
            T.eq(inner.l >= outer.l - SLOP, true, tag .. " " .. tagOf(item) .. " stays left of the window")
            T.eq(inner.r <= outer.r + SLOP, true, tag .. " " .. tagOf(item) .. " stays right of the window")
            if not item.cut then
                T.eq(inner.t <= outer.t + SLOP, true, tag .. " " .. tagOf(item) .. " stays under the window top")
                T.eq(inner.b >= outer.b - SLOP, true, tag .. " " .. tagOf(item) .. " stays above the window bottom")
            end
        end
    end
end

local function interactive(kind)
    return kind == "button" or kind == "edit"
end

local function checkGaps(items, tag)
    for a = 1, #items do
        local left = items[a]
        if interactive(left.kind) and not left.cut and left.box then
            for b = a + 1, #items do
                local right = items[b]
                if interactive(right.kind) and not right.cut and right.box
                    and left.frame:GetParent() == right.frame:GetParent() then
                    T.eq(overlaps(left.box, right.box), false,
                        tag .. " " .. tagOf(left) .. " clears " .. tagOf(right))
                end
            end
        end
    end
end

local function hitsText(kind)
    return kind == "button" or kind == "icon" or kind == "badge" or kind == "text"
end

local function checkText(items, tag)
    for a = 1, #items do
        local left = items[a]
        if left.kind == "text" and not left.cut and left.box then
            for b = 1, #items do
                local right = items[b]
                if a ~= b and hitsText(right.kind) and not right.cut and right.box
                    and not ancestor(left.frame, right.frame)
                    and not ancestor(right.frame, left.frame)
                    and overlaps(left.box, right.box) then
                    T.eq(false, true, tag .. " " .. tagOf(left) .. " hits " .. tagOf(right))
                end
            end
        end
    end
end

local function checkButtons(items, tag)
    for n = 1, #items do
        local item = items[n]
        if item.kind == "button" then
            local btn = item.frame
            local label = btn.text or btn.label
            if label and label.GetStringHeight and label.GetStringWidth then
                local sh, sw = label:GetStringHeight(), label:GetStringWidth()
                if type(sh) == "number" and type(sw) == "number" then
                    T.eq(btn:GetHeight() + SLOP >= sh + 6, true, tag .. " " .. tagOf(item) .. " is tall enough")
                    local parent = btn:GetParent()
                    local pw = parent and parent.GetWidth and parent:GetWidth() or (sw + 12)
                    local need = math.min(pw, sw + 12)
                    local wrap = label.GetWordWrap and label:GetWordWrap()
                    T.eq(btn:GetWidth() + SLOP >= need or wrap == false, true,
                        tag .. " " .. tagOf(item) .. " is wide enough")
                end
            end
        end
    end
end

local function lowest(widgets)
    local y = nil
    for n = 1, #widgets do
        local widget = widgets[n]
        if widget and widget.IsShown and widget:IsShown() then
            local bottom = widget:GetBottom()
            if type(bottom) == "number" and (not y or bottom < y) then y = bottom end
        end
    end
    return y
end

local function checkCards(client, tag)
    local vote = client.KART.LCVote
    local window = vote.Window()
    local cards = vote.Cards(client.KART.LC.State())
    for n = 1, #cards do
        local card = vote.CardFrame(n)
        T.truthy(card and card:IsShown(), tag .. " card " .. n .. " is shown")
        if card and card:IsShown() and card.btnZone and card.noteBox then
            local head = lowest({ card.icon, card.name, card.meta })
            local zoneTop = card.btnZone:GetTop()
            local zoneBottom = card.btnZone:GetBottom()
            local noteTop = card.noteBox:GetTop()
            T.eq(type(head) == "number" and head >= zoneTop + 4 - SLOP, true,
                tag .. " card " .. n .. " keeps the buttons below the name")
            T.eq(type(zoneBottom) == "number" and zoneBottom >= noteTop + 4 - SLOP, true,
                tag .. " card " .. n .. " keeps the note below the buttons")
            local nxt = vote.CardFrame(n + 1)
            if nxt and nxt:IsShown() then
                T.eq(nxt:GetTop() <= card:GetBottom() - 6 + SLOP, true,
                    tag .. " card " .. (n + 1) .. " sits below card " .. n)
            end
        end
    end
    local scroll = window.scroll
    if window.warnFooter and window.warnFooter:IsShown() then
        local warn, btn = window.warnText, window.settingsBtn
        T.eq(warn:GetRight() + 8 <= btn:GetLeft() + SLOP, true, tag .. " warning clears the settings button")
        T.eq(scroll:GetBottom() >= window.warnFooter:GetTop() + 6 - SLOP, true,
            tag .. " scroll clears the warning")
    elseif #cards > 0 and scroll and scroll:IsShown() then
        T.eq(scroll:GetBottom() >= window:GetBottom() + 8 - SLOP, true,
            tag .. " scroll keeps the bottom inset")
    end
end

local function checkWindow(client, drops, scale, content)
    local tag = string.format("drops %d scale %s font %d", drops, tostring(scale), content)
    local window = client.KART.LCVote.Window()
    local items = collect(window)
    checkContain(window, items, tag)
    checkGaps(items, tag)
    checkText(items, tag)
    checkButtons(items, tag)
    checkCards(client, tag)
    T.eq(window:GetHeight() <= 452 + SLOP, true, tag .. " stays within 452")
    local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
    local left, top = window:GetLeft(), window:GetTop()
    T.eq(math.abs(left - (vw / 2 - 658)) <= 1, true, tag .. " uses the design left")
    T.eq(math.abs(top - (vh / 2 + 352)) <= 1, true, tag .. " uses the design top")
    T.eq(left >= -SLOP and window:GetRight() <= vw + SLOP, true, tag .. " stays inside the width")
    T.eq(window:GetBottom() >= -SLOP and top <= vh + SLOP, true, tag .. " stays inside the height")
    local track = window.scroll and window.scroll.track
    if drops == 1 then
        T.eq(track and track:IsShown(), false, tag .. " hides the scroll track")
    elseif drops >= 4 then
        T.eq(track and track:IsShown(), true, tag .. " shows the scroll track")
    end
end

local function lay(client, menu, content)
    RaidSim.As(client, function()
        client.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = menu, contentSize = content,
        })
        local vote = client.KART.LCVote.Window()
        client.KART.LCWindows.PlaceDefault(vote)
        client.KART.LCWindows.Layout()
    end)
end

local function checkMin(client, label)
    RaidSim.As(client, function()
        local windows = client.KART.LCWindows
        local vote = client.KART.LCVote.Window()
        local left, top = vote:GetLeft(), vote:GetTop()
        windows.SetMinimized(vote, true)
        local metrics = windows.last
        T.eq(math.abs((vote:GetLeft() or 0) - left) < SLOP, true, label .. " keeps the left edge")
        T.eq(math.abs((vote:GetTop() or 0) - top) < SLOP, true, label .. " keeps the top edge")
        T.eq(math.abs(vote:GetHeight() - metrics.headerH) < SLOP, true, label .. " header height")
        T.eq(math.abs(vote:GetWidth() - windows.MinWidth(vote, metrics)) < SLOP, true,
            label .. " min width")
        T.eq(vote.scroll:IsShown(), false, label .. " hides the scroll")
        T.eq(vote.warnFooter:IsShown(), false, label .. " hides the footer")
        T.eq(vote.headerLine:IsShown(), false, label .. " hides the header line")
        T.eq(vote.penBtn ~= nil and vote.penBtn:IsShown() or false, false, label .. " hides the pen")
        local pool = 1
        while client.KART.LCVote.CardFrame(pool) do
            T.eq(client.KART.LCVote.CardFrame(pool):IsShown(), false, label .. " hides card " .. pool)
            pool = pool + 1
        end
        local title, badge = vote.title, vote.progressBadge
        local minBtn, closeBtn = vote.minBtn, vote.closeBtn
        T.eq(title:GetRight() + 6 <= badge:GetLeft() + SLOP, true, label .. " title clears the badge")
        T.eq(badge:GetRight() + 6 <= minBtn:GetLeft() + SLOP, true, label .. " badge clears minimize")
        T.eq(minBtn:GetRight() + 2 <= closeBtn:GetLeft() + SLOP, true, label .. " minimize clears close")
        T.eq(closeBtn:GetRight() <= vote:GetRight() - 4 + SLOP, true, label .. " close stays inset")
        client.KART.LCVote.Show()
        client.KART.LCVote.Refresh()
        client.KART.LCVote.Layout(0)
        T.eq(math.abs(vote:GetHeight() - metrics.headerH) < SLOP, true, label .. " stays minimized")
        T.eq(client.env.KART_Settings.lcVoteMin, true, label .. " remembers minimize")
        windows.SetMinimized(vote, false)
        T.eq(math.abs((vote:GetLeft() or 0) - left) < SLOP, true, label .. " expand keeps the left edge")
        T.eq(math.abs((vote:GetTop() or 0) - top) < SLOP, true, label .. " expand keeps the top edge")
    end)
end

local savedBags = KARTTEST.bags
local savedTimes = KARTTEST.bagTradeTime

local function stockBags(drops)
    local slots = {}
    KARTTEST.bagTradeTime = {}
    for n = 1, drops do
        local link = "|cff0070dd|Hitem:" .. (249300 + n)
            .. "::::::::80:250::11:1:1:::::|h[Item " .. n .. "]|h|r"
        slots[n] = link
        KARTTEST.bagTradeTime[link] = 3600
    end
    KARTTEST.bags = { [0] = slots }
end

local function drain()
    if not KARTTEST.PumpComms then return end
    for _ = 1, 80 do
        KARTTEST.now = (KARTTEST.now or 0) + 0.1
        if KARTTEST.PumpComms(0.1) then return end
    end
end

local function emit(ev)
    RaidSim.As(merrit, function()
        local st = merrit.KART.LC.State()
        ev.logNo = (st and st.logNo or 0) + 1
        ev.generation = st and st.generation or 1
        ev.sessionId = st and st.sessionId
        local ok, why = merrit.KART.LC.Broadcast(ev)
        T.eq(ok, true, ev.kind .. " applies (" .. tostring(why) .. ")")
    end)
end

-- After the vote card count. One winner, so the holder sees one card.
-- Bags are stocked first: a missing copy does not count toward the overflow hint.
local function award(drops)
    stockBags(drops)
    for n = 1, drops do
        local key = merrit.KART.LCSession.DropKey(249300 + n, 1, 3204, 5000)
        emit({
            kind = "CL_GIVEN",
            dropKey = key,
            winnerGUID = SINJA,
            holderGUID = BRAMOR,
            awardedBy = MERRIT,
        })
        emit({
            kind = "CL_HELD",
            dropKey = key,
            playerGUID = BRAMOR,
            deadline = GetServerTime() + 4000,
        })
    end
    drain()
    RaidSim.As(bramor, function()
        bramor.KART.LCTrade.Show()
        T.eq(bramor.KART.LCTrade.Cards(), 1, drops .. " trade drops stay one card")
    end)
end

local function itemRows(card)
    local rows = {}
    local kids = { card:GetChildren() }
    for n = 1, #kids do
        local child = kids[n]
        if child.icon and child.IsShown and child:IsShown() then
            rows[#rows + 1] = child
        end
    end
    table.sort(rows, function(a, b)
        return (a:GetTop() or 0) > (b:GetTop() or 0)
    end)
    return rows
end

local function layTrade(client, menu, content)
    RaidSim.As(client, function()
        client.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = menu, contentSize = content,
        })
        local frame = client.KART.LCTrade.Frame()
        if frame then
            client.KART.LCWindows.PlaceDefault(frame)
            client.KART.LCWindows.Layout()
        end
    end)
end

local function checkTrade(client, drops, scale, content, expectHint)
    local tag = string.format("trade drops %d scale %s font %d", drops, tostring(scale), content)
    RaidSim.As(client, function()
        local windows = client.KART.LCWindows
        local trade = client.KART.LCTrade
        local vote = client.KART.LCVote
        if not trade.Frame() then trade.Show() end
        if vote and vote.Show then vote.Show() end
        local window = trade.Frame()
        local voteWin = vote and vote.Window()
        windows.Layout()
        if voteWin then windows.PlaceDefault(voteWin) end
        windows.PlaceDefault(window)
        T.eq(window._lcDesign, true, tag .. " opts into the design rules")
        T.eq(window:IsShown(), true, tag .. " is shown")
        local items = collect(window)
        checkContain(window, items, tag)
        checkGaps(items, tag)
        checkText(items, tag)
        checkButtons(items, tag)
        T.eq(window:GetHeight() <= 236 + SLOP, true, tag .. " stays within 236")
        local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
        local left, top = window:GetLeft(), window:GetTop()
        T.eq(math.abs(left - (vw / 2 - 658)) <= 1, true, tag .. " uses the design left")
        T.eq(math.abs(top - (vh / 2 - 116)) <= 1, true, tag .. " uses the design top")
        T.eq(left >= -SLOP and window:GetRight() <= vw + SLOP, true, tag .. " stays inside the width")
        T.eq(window:GetBottom() >= -SLOP and top <= vh + SLOP, true, tag .. " stays inside the height")
        if voteWin and voteWin:IsShown() and voteWin._lcDesign then
            local voteBottom = voteWin:GetBottom()
            T.eq(type(voteBottom) == "number" and voteBottom + SLOP >= top + 16, true,
                tag .. " clears the vote window")
        end
        T.eq(trade.Cards(), 1, tag .. " keeps one card")
        local card = trade.CardFrame(1)
        T.truthy(card and card:IsShown(), tag .. " shows the card")
        if not card then return end
        local btn = card.tradeBtn
        T.eq(btn and btn:IsShown() or false, true, tag .. " shows one trade button")
        T.is_nil(trade.TradeButton(2), tag .. " does not open a second card")
        local rows = itemRows(card)
        T.eq(#rows, drops, tag .. " stacks one row per drop")
        if #rows >= 2 then
            local upper, lower = rows[1]:GetBottom(), rows[2]:GetTop()
            T.eq(type(upper) == "number" and type(lower) == "number" and lower <= upper + SLOP, true,
                tag .. " stacks the next row under the first")
        end
        local hintOn = card.hint and card.hint:IsShown() or false
        T.eq(hintOn, expectHint, tag .. " overflow hint")
        if hintOn then
            local hint, box = boxOf(card.hint), boxOf(card)
            T.truthy(hint and box, tag .. " hint has a rectangle")
            if hint and box then
                T.eq(fullyInside(hint, box), true, tag .. " keeps the hint inside the card")
            end
        end
    end)
end

local function checkTradeMin(client, label)
    RaidSim.As(client, function()
        local windows = client.KART.LCWindows
        local trade = client.KART.LCTrade
        local frame = trade.Frame()
        windows.PlaceDefault(frame)
        local left, top = frame:GetLeft(), frame:GetTop()
        -- A short title fits both widths, so the cap would hide a stale width.
        local titleFs = frame.title
        local keptTitle = titleFs and titleFs:GetText()
        if titleFs then titleFs:SetText(("Council trades "):rep(12)) end
        windows.SetMinimized(frame, true)
        local metrics = windows.last
        T.eq(math.abs((frame:GetLeft() or 0) - left) < SLOP, true, label .. " keeps the left edge")
        T.eq(math.abs((frame:GetTop() or 0) - top) < SLOP, true, label .. " keeps the top edge")
        T.eq(math.abs(frame:GetHeight() - metrics.headerH) < SLOP, true, label .. " header height")
        T.eq(math.abs(frame:GetWidth() - windows.MinWidth(frame, metrics)) < SLOP, true,
            label .. " min width")
        T.eq(frame.scroll:IsShown(), false, label .. " hides the scroll")
        T.eq(frame.headerLine:IsShown(), false, label .. " hides the header line")
        T.eq(frame.emptyLabel:IsShown(), false, label .. " hides the empty note")
        local pool = 1
        while trade.CardFrame(pool) do
            T.eq(trade.CardFrame(pool):IsShown(), false, label .. " hides card " .. pool)
            pool = pool + 1
        end
        local title = frame.title
        local badge = frame.countBadge or frame.progressBadge
        local minBtn = frame.minBtn
        local closeBtn = frame.closeBtn or frame.close
        T.eq(title:GetRight() + 6 <= badge:GetLeft() + SLOP, true, label .. " title clears the badge")
        T.eq(badge:GetRight() + 6 <= minBtn:GetLeft() + SLOP, true, label .. " badge clears minimize")
        T.eq(minBtn:GetRight() + 2 <= closeBtn:GetLeft() + SLOP, true, label .. " minimize clears close")
        T.eq(closeBtn:GetRight() <= frame:GetRight() - 4 + SLOP, true, label .. " close stays inset")
        local items = collect(frame)
        checkContain(frame, items, label)
        checkGaps(items, label)
        checkText(items, label)
        trade.Show()
        trade.Refresh()
        trade.Layout(0)
        T.eq(math.abs(frame:GetHeight() - metrics.headerH) < SLOP, true, label .. " stays minimized")
        T.eq(client.env.KART_Settings.lcTradeMin, true, label .. " remembers minimize")
        local narrowTitle = frame.title and frame.title:GetWidth() or 0
        windows.SetMinimized(frame, false)
        T.eq((frame.title and frame.title:GetWidth() or 0) > narrowTitle + 8, true,
            label .. " title uses the open width")
        if frame.title and keptTitle then frame.title:SetText(keptTitle) end
        trade.Layout(0)
        T.eq(math.abs((frame:GetLeft() or 0) - left) < SLOP, true, label .. " expand keeps the left edge")
        T.eq(math.abs((frame:GetTop() or 0) - top) < SLOP, true, label .. " expand keeps the top edge")
    end)
end

local hookSaved

local function installTradeHooks()
    hookSaved = {
        info = _G.GetTradePlayerItemInfo,
        click = _G.ClickTradeButton,
        clear = _G.ClearCursor,
        cursor = _G.CursorHasItem,
        frame = _G.TradeFrame,
        combat = KARTTEST.inCombat,
        partner = KARTTEST.tradePartnerUnit,
        pickupRestore = _G.C_Container.PickupContainerItem,
    }
    local filled, cursor = {}, false
    local frame = { shown = true }
    function frame:IsShown() return self.shown end
    _G.TradeFrame = frame
    _G.GetTradePlayerItemInfo = function(slot)
        if filled[slot] then return "Item" end
        return nil
    end
    _G.ClickTradeButton = function(slot)
        hookSaved.clicks = (hookSaved.clicks or 0) + 1
        if cursor then
            filled[slot] = true
            cursor = false
        end
    end
    _G.CursorHasItem = function() return cursor end
    _G.ClearCursor = function() cursor = false end
    _G.C_Container.PickupContainerItem = function()
        hookSaved.picks = (hookSaved.picks or 0) + 1
        cursor = true
    end
    hookSaved.clicks, hookSaved.picks = 0, 0
    hookSaved.filled = filled
    KARTTEST.inCombat = false
    KARTTEST.tradePartnerUnit = "raid5"
end

local function restoreTradeHooks()
    if not hookSaved then return end
    _G.GetTradePlayerItemInfo = hookSaved.info
    _G.ClickTradeButton = hookSaved.click
    _G.ClearCursor = hookSaved.clear
    _G.CursorHasItem = hookSaved.cursor
    _G.TradeFrame = hookSaved.frame
    if hookSaved.pickupRestore then
        _G.C_Container.PickupContainerItem = hookSaved.pickupRestore
    end
    KARTTEST.inCombat = hookSaved.combat
    KARTTEST.tradePartnerUnit = hookSaved.partner
    hookSaved = nil
end

local function prepare(drops)
    for _, client in ipairs(sim.clients) do
        client.KART.LC.Reset()
        client.env.KART_Settings.rcCouncilMembers = "Alric"
        client.env.KART_Settings.lcAutoPass = true
        client.env.KART_Settings.kartCouncilActive = true
        RaidSim.As(client, function() client.KART.LC.SyncBound() end)
        client.KART.LC.SetSheet({ distributor = MERRIT })
    end
    refill()
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LC.PublishSheet({ council = true, distributor = MERRIT }), true,
            drops .. " drops publish")
    end)
    local list = {}
    for n = 1, drops do
        local id = 249300 + n
        list[n] = {
            itemID = id,
            copy = 1,
            link = "|cff0070dd|Hitem:" .. id .. "::::::::80:250::11:1:1:::::|h[Item " .. n .. "]|h|r",
        }
    end
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = "geo-" .. drops,
            encounter = 3204,
            killedAt = 5000,
            drops = list,
            raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA },
            writer = MERRIT,
            sheetHash = merrit.KART.LC.SheetHash(),
        }), true, drops .. " drops open")
    end)
    RaidSim.As(alric, function() alric.KART.LCVote.Show() end)
    T.eq(#alric.KART.LCVote.Cards(alric.KART.LC.State()), drops, drops .. " cards are open")
    award(drops)
end

local function matrix(drops)
    for s = 1, #SCALES do
        local scale = SCALES[s]
        KARTTEST.uiScale = scale
        for f = 1, #FONTS do
            local font = FONTS[f]
            lay(alric, font.menu, font.content)
            checkWindow(alric, drops, scale, font.content)
            layTrade(bramor, font.menu, font.content)
            checkTrade(bramor, drops, scale, font.content, drops > 6)
        end
    end
end

local function escapeHas(name)
    local list = _G.UISpecialFrames or {}
    for n = 1, #list do
        if list[n] == name then return true end
    end
    return false
end

local savedScale = KARTTEST.uiScale
local ok, err = xpcall(function()
    local started = os.clock()

    KARTTEST.uiScale = 768 / 1080
    RaidSim.As(alric, function()
        alric.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 13,
        })
        alric.KART.LCVote.Show()
        local vote = alric.KART.LCVote.Window()
        T.eq(vote:GetHeight(), 150, "an empty vote window is 150 tall")
        T.eq(vote.scroll:IsShown(), false, "an empty vote window hides the scroll")
        T.eq(vote.noteLabel:IsShown(), true, "an empty vote window names the empty session")
        T.eq(vote._lcDesign, true, "the vote window opts into the design rules")
    end)
    T.is_nil(alric.KART.LCVote.AutoBox, "the vote window has no auto-pass box")
    T.eq(escapeHas("KART_LCVote"), false, "escape does not close the vote window")

    for _, drops in ipairs({ 1, 2, 4, 8 }) do
        prepare(drops)
        matrix(drops)
    end

    KARTTEST.uiScale = 1
    lay(alric, 11, 13)
    alric.env.KART_Settings.lcAutoPass = false
    lay(alric, 11, 13)
    checkWindow(alric, 8, 1, 13)
    T.eq(alric.KART.LCVote.Window().warnFooter:IsShown(), true, "a raider sees the warning footer")
    alric.env.KART_Settings.lcAutoPass = true
    lay(alric, 11, 13)

    RaidSim.As(bramor, function()
        bramor.env.KART_Settings.lcAutoPass = false
        bramor.KART.LCVote.Show()
        bramor.KART.LCWindows.Layout()
        T.eq(bramor.KART.LCVote.Window().warnFooter:IsShown(), false,
            "the raid lead keeps the warning hidden")
        bramor.env.KART_Settings.lcAutoPass = true
        bramor.KART.LCVote.Hide()
    end)

    KARTTEST.uiScale = 1
    lay(alric, 11, 13)
    checkMin(alric, "font 13")
    layTrade(bramor, 11, 13)
    checkTradeMin(bramor, "trade font 13")
    lay(alric, 20, 20)
    checkMin(alric, "font 20")
    layTrade(bramor, 20, 20)
    checkTradeMin(bramor, "trade font 20")

    KARTTEST.uiScale = 1
    RaidSim.As(sinja, function()
        sinja.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
        })
        sinja.KART.LCVote.Show()
        sinja.KART.LCWindows.PlaceDefault(sinja.KART.LCVote.Window())
        sinja.KART.LCWindows.Layout()
    end)
    checkWindow(sinja, 8, 1, 20)
    checkMin(sinja, "deDE font 20")
    checkTrade(sinja, 8, 1, 20, false)

    lay(alric, 11, 13)
    local small = alric.KART.LCWindows.last
    lay(alric, 20, 20)
    local grown = alric.KART.LCWindows.last
    T.eq(grown.headerH > small.headerH, true, "headerH grows with the font")
    T.eq(grown.btnH > small.btnH, true, "btnH grows with the font")
    T.eq(grown.editH > small.editH, true, "editH grows with the font")
    T.eq(grown.rowH > small.rowH, true, "rowH grows with the font")
    lay(alric, 11, 13)
    layTrade(bramor, 11, 13)
    checkWindow(alric, 8, 1, 13)
    checkTrade(bramor, 8, 1, 13, true)
    checkMin(alric, "font 13 after the style round trip")
    checkTradeMin(bramor, "trade font 13 after the style round trip")

    KARTTEST.uiScale = 768 / 1080
    RaidSim.As(alric, function()
        local vote = alric.KART.LCVote.Window()
        alric.env.KART_Settings.lcVotePos = { x = 80, y = 90 }
        alric.env.KART_Settings.lcVoteMin = true
        alric.KART.LCWindows.PlaceDefault(vote)
        T.eq(math.abs(vote:GetLeft() - 80) < SLOP, true, "a saved point moves the window")
        alric.env.SlashCmdList.KART("council resetpos")
        T.is_nil(alric.env.KART_Settings.lcVotePos, "resetpos clears the vote point")
        T.eq(alric.env.KART_Settings.lcVoteMin, false, "resetpos clears minimize")
        T.eq(alric.env.KART_Settings.lcPanelMin, false, "resetpos clears the panel flag")
        T.eq(alric.env.KART_Settings.lcTradeMin, false, "resetpos clears the trade flag")
        local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
        T.eq(math.abs(vote:GetLeft() - (vw / 2 - 658)) <= 1, true, "resetpos restores the design left")
        T.eq(math.abs(vote:GetTop() - (vh / 2 + 352)) <= 1, true, "resetpos restores the design top")
        T.eq(vote:GetHeight() > alric.KART.LCWindows.last.headerH, true, "resetpos expands the window")
    end)

    installTradeHooks()
    local key = bramor.KART.LCSession.DropKey(249301, 1, 3204, 5000)
    RaidSim.As(bramor, function()
        bramor.KART.LCTrade.Show()
        KARTTEST.FireEvent("TRADE_SHOW")
    end)
    KARTTEST.AdvanceTime(0.8)
    T.eq(hookSaved.clicks, 6, "eight ready items fill only slots 1 to 6")
    RaidSim.As(bramor, function()
        T.eq(bramor.KART.LCTrade.RowStatus(key), "trading", "a placed item reads as in trade")
        T.truthy(bramor.KART.LCTrade.Active(), "the insert stays active while the trade is open")
        KARTTEST.FireEvent("TRADE_CLOSED")
        T.is_nil(bramor.KART.LCTrade.Active(), "closing the trade drops the active insert")
        T.eq(bramor.KART.LCTrade.RowStatus(key), "ready", "a close before complete is ready again")
        KARTTEST.FireEvent("TRADE_SHOW")
        KARTTEST.FireEvent("TRADE_REQUEST_CANCEL")
    end)
    local picks = hookSaved.picks
    KARTTEST.AdvanceTime(0.8)
    T.eq(hookSaved.picks, picks, "a cancel drops the staggered insert")
    RaidSim.As(bramor, function()
        T.is_nil(bramor.KART.LCTrade.Active(), "a cancel clears the active insert")
        T.eq(bramor.KART.LCTrade.RowStatus(key), "ready", "a cancel leaves the item ready")
        bramor.env.KART_Settings.kartCouncilActive = false
        bramor.KART.LC.SyncBound()
        T.eq(bramor.KART.LCTrade.Listening(), false, "the council switch off drops the trade events")
        KARTTEST.FireEvent("TRADE_SHOW")
    end)
    KARTTEST.AdvanceTime(0.8)
    T.eq(hookSaved.picks, picks, "a trade while the council is off inserts nothing")
    T.eq(escapeHas("KART_LCTrade"), true, "escape closes the trade window")
    T.eq(escapeHas("KART_LCVote"), false, "escape still leaves the vote window")
    restoreTradeHooks()

    KARTTEST.AdvanceTime(0.3)
    if os.getenv("KART_LC_UI_TIME") then
        print(string.format("lc-geometry %.4fs", os.clock() - started))
    end
end, debug.traceback)

KARTTEST.uiScale = savedScale or (768 / 1080)
restoreTradeHooks()
KARTTEST.bags = savedBags
KARTTEST.bagTradeTime = savedTimes
if not ok then error(err, 0) end
