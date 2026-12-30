-- LC6d geometry for the vote window, the council panel, and the trade window.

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
    "LootHistoryRC.lua",
    "LootCouncilComms.lua",
    "LootCouncilRelevance.lua",
    "LootCouncilWindows.lua",
    "LootCouncilTrade.lua",
    "LootCouncilLoot.lua",
    "LootCouncilBags.lua",
    "LootCouncilVote.lua",
    "LootCouncilTier.lua",
    "LootCouncilWishlist.lua",
    "LootCouncilPanel.lua",
})
local sinja = sim.byName.Sinja
local lastRaid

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

local function kindOf(widget)
    local kind = widget._lcKind
    if KINDS[kind] then return kind end
    local ty = widget.GetObjectType and widget:GetObjectType()
    -- A template or SetFont is what draws. A FontString with neither is not text.
    if widget._font or widget._fontObject then return "text" end
    if ty == "Button" or ty == "CheckButton" then return "button" end
    if ty == "EditBox" then return "edit" end
    return nil
end

local function clipped(widget)
    local scroll = scrollOf(widget)
    if not scroll then return false end
    local inner, outer = boxOf(widget), boxOf(scroll)
    if not inner or not outer then return true end
    -- Only a row that has scrolled out of the viewport is cut. A widget
    -- that sticks sideways into the track is still on screen.
    if inner.t > outer.t + SLOP then return true end
    if inner.b < outer.b - SLOP then return true end
    return false
end

local function collect(root)
    local out, seen = {}, {}
    local function take(widget)
        if not widget or seen[widget] then return end
        seen[widget] = true
        if not widget.IsVisible or not widget:IsVisible() then return end
        local kind = kindOf(widget)
        if not kind then return end
        out[#out + 1] = { frame = widget, kind = kind, box = boxOf(widget), cut = clipped(widget) }
    end
    local function walk(frame)
        if not frame then return end
        local kids = { frame:GetChildren() }
        for n = 1, #kids do
            local child = kids[n]
            take(child)
            if child and child.GetChildren then walk(child) end
        end
        if frame.GetRegions then
            local regions = { frame:GetRegions() }
            for n = 1, #regions do take(regions[n]) end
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

-- The grip is the hit target on the thumb. When the track is up it has to
-- share the thumb's top, and a scroll has to move both.
local function gripFollows(scroll, tag, mustMove)
    local trackShown = scroll and scroll.track and scroll.track:IsShown() and true or false
    if mustMove then
        T.eq(trackShown, true, tag .. " shows the scroll track")
    end
    if not trackShown then return end
    local grip, thumb = scroll.thumbGrip, scroll.thumb
    T.truthy(grip and grip:IsShown(), tag .. " shows the scroll grip")
    if not grip or not thumb or not grip:IsShown() or not thumb:IsShown() then return end
    local function sameTop(note)
        local gripTop, thumbTop = grip:GetTop(), thumb:GetTop()
        T.eq(type(gripTop) == "number" and type(thumbTop) == "number"
            and math.abs(gripTop - thumbTop) <= SLOP, true, tag .. " " .. note)
    end
    sameTop("grip starts with the thumb")
    local child = scroll.child
    local cur = scroll.GetVerticalScroll and scroll:GetVerticalScroll() or 0
    if type(cur) ~= "number" then cur = 0 end
    local view = scroll:GetHeight() or 0
    local h = child and child.GetHeight and child:GetHeight() or 0
    local range = h - view
    local moved = false
    if range > 8 and scroll.SetVerticalScroll and scroll.UpdateScrollVisibility then
        local before = grip:GetTop()
        scroll:SetVerticalScroll(range / 2)
        scroll:UpdateScrollVisibility(h)
        sameTop("grip follows the thumb")
        local after = grip:GetTop()
        T.eq(type(before) == "number" and type(after) == "number" and after < before - 1, true,
            tag .. " grip moves down the track")
        scroll:SetVerticalScroll(cur)
        scroll:UpdateScrollVisibility(h)
        moved = true
    end
    if mustMove then
        T.eq(moved, true, tag .. " scrolls the grip")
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
    gripFollows(window.scroll, tag)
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
        T.eq(vote.scroll.track:IsShown(), true, label .. " shows the track again")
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

local function drain(limit)
    if not KARTTEST.PumpComms then return true end
    for _ = 1, limit or 80 do
        KARTTEST.now = (KARTTEST.now or 0) + 0.1
        if KARTTEST.PumpComms(0.1) then return true end
    end
    return false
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

-- One drop per other raider. The holder then has one card per winner, and
-- enough cards at font 20 grow past the screen so the trade track appears.
-- Twelve gives do not fit in the shared 80-slice drain: ChatThrottleLib still
-- holds the later awards, and the holder paints too few cards to pass the screen.
local function awardWinners(drops)
    stockBags(drops)
    local raid = lastRaid or {}
    local given = 0
    for i = 1, #raid do
        if given >= drops then break end
        local guid = raid[i]
        if guid ~= BRAMOR then
            given = given + 1
            local key = merrit.KART.LCSession.DropKey(249300 + given, 1, 3204, 5000)
            emit({
                kind = "CL_GIVEN",
                dropKey = key,
                winnerGUID = guid,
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
    end
    T.eq(drain(400), true, given .. " winner awards leave the queue")
    RaidSim.As(bramor, function()
        bramor.KART.LCTrade.Show()
        T.eq(bramor.KART.LCTrade.Cards(), given, given .. " winners are separate cards")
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

-- A centered line reports its anchor, which is the left of the box. The
-- ink starts in the middle unless the line is left aligned, which is what
-- the client draws and what the stub's default CENTER is there to catch.
local function inkLeft(fs)
    local left = fs and fs.GetLeft and fs:GetLeft()
    if type(left) ~= "number" then return nil end
    local justify = fs.GetJustifyH and fs:GetJustifyH() or "CENTER"
    if justify == "LEFT" then return left end
    local width = fs:GetWidth() or 0
    local textW = fs.GetStringWidth and fs:GetStringWidth() or 0
    if justify == "RIGHT" then return left + math.max(0, width - textW) end
    return left + math.max(0, (width - textW) / 2)
end

local function expectCardHeight(m, rows, hintOn)
    local head = math.max(26, m.lineH + 12)
    local extra = hintOn and (4 + m.subH) or 0
    return head + rows * m.rowH + 8 + extra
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
        if voteWin then windows.PlaceDefault(voteWin) end
        windows.PlaceDefault(window)
        windows.Layout()
        T.eq(window._lcDesign, true, tag .. " opts into the design rules")
        T.eq(window:IsShown(), true, tag .. " is shown")
        T.deep_eq({ trade.CardFrame(1):GetBackdropBorderColor() }, { 0.18, 0.18, 0.22, 1 },
            tag .. " cards have the dark border")
        local items = collect(window)
        checkContain(window, items, tag)
        checkGaps(items, tag)
        checkText(items, tag)
        checkButtons(items, tag)
        local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
        T.eq(window:GetHeight() <= vh - 32 + SLOP, true, tag .. " stays within the screen")
        local left, top = window:GetLeft(), window:GetTop()
        T.eq(math.abs(left - (vw / 2 - 658)) <= 1, true, tag .. " uses the design left")
        local designTop = vh / 2 - 116
        if designTop - window:GetHeight() >= 16 - SLOP then
            T.eq(math.abs(top - designTop) <= 1, true, tag .. " uses the design top")
        else
            T.eq(window:GetBottom() >= 16 - SLOP, true, tag .. " keeps the bottom margin")
        end
        T.eq(left >= -SLOP and window:GetRight() <= vw + SLOP, true, tag .. " stays inside the width")
        T.eq(window:GetBottom() >= 16 - SLOP and top <= vh - 16 + SLOP, true,
            tag .. " stays inside the height")
        if voteWin and voteWin:IsShown() and voteWin._lcDesign then
            local voteBottom = voteWin:GetBottom()
            local slot = (voteBottom or 0) - 32
            if window:GetHeight() <= slot + SLOP then
                T.eq(type(voteBottom) == "number" and voteBottom + SLOP >= top + 16, true,
                    tag .. " clears the vote window")
            else
                T.eq(window:GetBottom() >= 16 - SLOP, true,
                    tag .. " stays on screen over the vote window")
            end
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
        local metrics = windows.Metrics()
        T.eq(math.abs(card:GetHeight() - expectCardHeight(metrics, #rows, expectHint)) <= SLOP, true,
            tag .. " card height is the head, the rows, and the pad")
        local nameInk = inkLeft(card.name)
        T.eq(card.name:GetJustifyH(), "LEFT", tag .. " aligns the winner to the left")
        T.eq(type(nameInk) == "number" and nameInk <= card:GetLeft() + 16 + SLOP, true,
            tag .. " starts the winner on the left of the card")
        if #rows >= 1 then
            local row = rows[1]
            local rowInk = inkLeft(row.name)
            T.eq(row.name:GetJustifyH(), "LEFT", tag .. " aligns the item to the left")
            T.eq(row.icon:GetLeft() <= card:GetLeft() + 16 + SLOP, true,
                tag .. " starts the item row on the left of the card")
            T.eq(type(rowInk) == "number" and rowInk <= row.icon:GetRight() + 6 + SLOP, true,
                tag .. " starts the item name at the icon")
            -- The holder paints a clock and a status. The winner's owed row
            -- keeps the held line on the right and hides both.
            if card.kind == "trade" then
                T.eq(row.clock:IsShown(), true, tag .. " shows the clock")
                T.eq(row.clock:GetJustifyH(), "RIGHT", tag .. " aligns the clock to the right")
                T.truthy(row.clock:GetText():find("^%dh %d%dm$"), tag .. " shows hours and minutes")
                T.eq(row.clock:GetUnboundedStringWidth() <= row.clock:GetWidth() + SLOP, true,
                    tag .. " does not cut the clock")
                T.eq(row.name:GetRight() - row.name:GetLeft() >= 100, true,
                    tag .. " leaves room for the item name")
                T.eq(row.status:IsShown(), true, tag .. " shows the status")
                local clockRight = row.clock:GetRight()
                local statusLeft = row.status:GetLeft()
                T.eq(type(clockRight) == "number" and type(statusLeft) == "number"
                    and clockRight <= statusLeft + SLOP, true,
                    tag .. " keeps the clock left of the status")
            else
                T.eq(row.held:IsShown(), true, tag .. " shows the held line")
                T.eq(row.held:GetJustifyH(), "RIGHT", tag .. " aligns the held line to the right")
                T.eq(row.clock:IsShown(), false, tag .. " hides the clock on a note row")
                T.eq(row.status:IsShown(), false, tag .. " hides the status on a note row")
            end
        end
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
        gripFollows(window.scroll, tag)
    end)
end

local function placeTop(window, top)
    local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
    local left = window:GetLeft() or 0
    window:ClearAllPoints()
    window:SetPoint("TOPLEFT", UIParent, "CENTER", left - vw / 2, top - vh / 2)
end

local function releaseDrag(window)
    local stop = window.GetScript and window:GetScript("OnDragStop")
    if stop then stop(window) end
end

local function tickTrades()
    local n = 0
    for i = 1, #(KARTTEST.timers or {}) do
        local entry = KARTTEST.timers[i]
        if entry.every == 1 and entry.fn then
            entry.fn()
            n = n + 1
        end
    end
    return n
end

-- A 2px gap is the player's choice. Only a window that has left the screen
-- comes back, and it comes back to the edge rather than to the 16px slot.
local function checkTradeEdge(scale)
    local tag = "trade edge scale " .. tostring(scale)
    KARTTEST.uiScale = scale
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        local windows = bramor.KART.LCWindows
        local window = trade.Frame()
        if not window:IsShown() then trade.Show() end
        trade.Refresh()
        local left = window:GetLeft()
        local height = window:GetHeight()
        bramor.env.KART_Settings.lcTradePos = nil
        placeTop(window, 2 + height)
        releaseDrag(window)
        local parked = window:GetBottom()
        trade.Refresh()
        T.eq(math.abs((window:GetBottom() or -1) - parked) <= SLOP, true,
            tag .. " keeps a 2px gap after refresh")
        T.eq(tickTrades() >= 1, true, tag .. " has a trade ticker")
        T.eq(math.abs((window:GetBottom() or -1) - parked) <= SLOP, true,
            tag .. " keeps a 2px gap after the ticker")
        T.eq(math.abs((window:GetLeft() or 0) - (left or 0)) <= SLOP, true,
            tag .. " keeps the left edge")
        placeTop(window, height - 40)
        trade.Refresh()
        local bottom = window:GetBottom()
        T.eq(type(bottom) == "number" and bottom >= -SLOP and bottom < 8, true,
            tag .. " pulls an off-screen window to the edge")
        local _, vh = UIParent:GetWidth(), UIParent:GetHeight()
        placeTop(window, vh + 40)
        trade.Refresh()
        local top = window:GetTop()
        T.eq(type(top) == "number" and top <= vh + SLOP and top > vh - 8, true,
            tag .. " pulls a window above the screen down to the edge")
        bramor.env.KART_Settings.lcTradePos = nil
        windows.PlaceDefault(window)
        windows.Layout()
    end)
end

local function checkTradeMin(client, label)
    RaidSim.As(client, function()
        local windows = client.KART.LCWindows
        local trade = client.KART.LCTrade
        local frame = trade.Frame()
        windows.PlaceDefault(frame)
        windows.Layout()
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
        link = _G.GetTradePlayerItemLink,
    }
    local filled, cursor, cursorLink = {}, false, nil
    local frame = { shown = true }
    function frame:IsShown() return self.shown end
    _G.TradeFrame = frame
    _G.GetTradePlayerItemInfo = function(slot)
        if filled[slot] then return "Item" end
        return nil
    end
    _G.GetTradePlayerItemLink = function(slot)
        local value = filled[slot]
        if type(value) == "string" then return value end
        if value then return cursorLink end
        return nil
    end
    _G.ClickTradeButton = function(slot)
        hookSaved.clicks = (hookSaved.clicks or 0) + 1
        if not cursor then return end
        filled[slot] = cursorLink or true
        cursor = false
        -- The slot event is the handoff's confirmation. AdvanceTime does not
        -- restore the frame owner, so name the client that scheduled the click.
        local owner = KARTTEST.frameOwner
        if RaidSim.active then KARTTEST.frameOwner = RaidSim.active.name end
        KARTTEST.FireEvent("TRADE_PLAYER_ITEM_CHANGED", slot)
        KARTTEST.frameOwner = owner
    end
    _G.CursorHasItem = function() return cursor end
    _G.ClearCursor = function() cursor = false end
    _G.C_Container.PickupContainerItem = function(bag, slot)
        hookSaved.picks = (hookSaved.picks or 0) + 1
        cursorLink = _G.C_Container.GetContainerItemLink(bag, slot)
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
    _G.GetTradePlayerItemLink = hookSaved.link
    if hookSaved.pickupRestore then
        _G.C_Container.PickupContainerItem = hookSaved.pickupRestore
    end
    KARTTEST.inCombat = hookSaved.combat
    KARTTEST.tradePartnerUnit = hookSaved.partner
    hookSaved = nil
end

local function awardGroups()
    stockBags(6)
    local winners = { SINJA, CORVIN, ALRIC }
    local n = 0
    for w = 1, #winners do
        for _ = 1, 2 do
            n = n + 1
            local key = merrit.KART.LCSession.DropKey(249300 + n, 1, 3204, 5000)
            emit({
                kind = "CL_GIVEN",
                dropKey = key,
                winnerGUID = winners[w],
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
    end
    drain()
    RaidSim.As(bramor, function()
        bramor.KART.LCTrade.Show()
        T.eq(bramor.KART.LCTrade.Cards(), 3, "three winners are three cards")
    end)
end

-- context is the creation context of the links. 11 is no raid difficulty.
local function prepare(drops, raiders, grouped, context)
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
            link = "|cff0070dd|Hitem:" .. id .. "::::::::80:250::" .. (context or 11) .. ":1:1:::::|h[Item " .. n .. "]|h|r",
        }
    end
    local raid = { BRAMOR, MERRIT, CORVIN, ALRIC, SINJA }
    local count = raiders or 5
    if count < 5 then count = 5 end
    for n = 6, count do
        raid[n] = string.format("Player-1096-%08X", 0xA1B00000 + n)
    end
    lastRaid = raid
    local sessionId = "geo-" .. drops
    if #raid > 5 then sessionId = sessionId .. "-r" .. #raid end
    if context then sessionId = sessionId .. "-c" .. context end
    RaidSim.As(merrit, function()
        T.eq(merrit.KART.LC.Broadcast({
            kind = "CL_OPENED",
            logNo = 1,
            generation = 1,
            sessionId = sessionId,
            encounter = 3204,
            killedAt = 5000,
            drops = list,
            raid = raid,
            writer = MERRIT,
            sheetHash = merrit.KART.LC.SheetHash(),
        }), true, drops .. " drops open")
    end)
    RaidSim.As(alric, function() alric.KART.LCVote.Show() end)
    T.eq(#alric.KART.LCVote.Cards(alric.KART.LC.State()), drops, drops .. " cards are open")
    if grouped == "each" then awardWinners(drops)
    elseif grouped then awardGroups()
    else award(drops) end
end

-- ===== Panel geometry =====
-- Kept in one block so a rebase onto the basis can take this section whole.

local function placePanel(client)
    RaidSim.As(client, function()
        local panel = client.KART.LCPanel
        if not panel.IsShown() then
            panel.Show()
            return
        end
        client.KART.LCWindows.PlaceDefault(panel.Window())
        -- A new session paints on the next tick. The matrix reads this client
        -- immediately, so refresh here. The font round trip calls Layout only.
        panel.Refresh()
    end)
end

local function insideViewport(window, tag)
    local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
    local left, top = window:GetLeft(), window:GetTop()
    T.eq(type(left) == "number" and left >= -SLOP and window:GetRight() <= vw + SLOP, true,
        tag .. " stays inside the width")
    T.eq(type(top) == "number" and window:GetBottom() >= -SLOP and top <= vh + SLOP, true,
        tag .. " stays inside the height")
end

local function checkGap(client, tag)
    local vote = client.KART.LCVote.Window()
    local panel = client.KART.LCPanel.Window()
    if not vote or not panel or not vote:IsShown() or not panel:IsShown() then return end
    if not vote._lcDesign or not panel._lcDesign then return end
    T.eq(vote:GetRight() + 16 <= panel:GetLeft() + SLOP, true,
        tag .. " keeps 16px between the vote window and the panel")
    insideViewport(vote, tag .. " vote")
    insideViewport(panel, tag .. " panel")
end

-- G5. One council member has all three windows at the design anchor.
-- Minimizing only makes a window narrower or shorter, so the open trio is
-- the tight gap. The eight combinations still have to hold.
local function checkTrio(client, tag)
    local vote = client.KART.LCVote.Window()
    local panel = client.KART.LCPanel.Window()
    local trade = client.KART.LCTrade.Frame()
    T.eq(vote and vote:IsShown() and panel and panel:IsShown() and trade and trade:IsShown(),
        true, tag .. " shows the vote window, the panel, and the trade window")
    if not vote or not panel or not trade then return end
    T.eq(vote:GetRight() + 16 <= panel:GetLeft() + SLOP, true,
        tag .. " keeps 16px between the vote window and the panel")
    T.eq(trade:GetRight() + 16 <= panel:GetLeft() + SLOP, true,
        tag .. " keeps 16px between the trade window and the panel")
    local voteBottom = vote:GetBottom()
    local slot = (voteBottom or 0) - 32
    if trade:GetHeight() <= slot + SLOP then
        T.eq(type(voteBottom) == "number" and voteBottom + SLOP >= trade:GetTop() + 16, true,
            tag .. " keeps 16px between the vote window and the trade window")
    else
        T.eq(trade:GetBottom() >= 16 - SLOP, true,
            tag .. " stays on screen when the trade window overlaps the vote window")
    end
    insideViewport(vote, tag .. " vote")
    insideViewport(panel, tag .. " panel")
    insideViewport(trade, tag .. " trade")
end

local function unionBox(widgets)
    local box
    for n = 1, #widgets do
        local widget = widgets[n]
        if widget and widget.IsShown and widget:IsShown() then
            local nextBox = boxOf(widget)
            if nextBox then
                if not box then
                    box = { l = nextBox.l, r = nextBox.r, b = nextBox.b, t = nextBox.t }
                else
                    if nextBox.l < box.l then box.l = nextBox.l end
                    if nextBox.r > box.r then box.r = nextBox.r end
                    if nextBox.b < box.b then box.b = nextBox.b end
                    if nextBox.t > box.t then box.t = nextBox.t end
                end
            end
        end
    end
    return box
end

local function checkColumns(row, tag)
    local cols = row.cols
    local gear = unionBox({
        row.gearIcons[1], row.gearLevels[1], row.gearIcons[2], row.gearLevels[2], cols.gear,
    })
    local cells = {
        boxOf(cols.name), boxOf(cols.answer), boxOf(cols.note), gear,
        boxOf(cols.tier), boxOf(cols.lot), boxOf(cols.vote),
    }
    if row.mine and row.mine:IsShown() then cells[#cells + 1] = boxOf(row.mine) end
    local prev
    for n = 1, #cells do
        local box = cells[n]
        T.truthy(box, tag .. " column " .. n .. " has a rectangle")
        if box and prev then
            T.eq(box.l + SLOP >= prev, true, tag .. " column " .. n .. " starts after the previous")
        end
        if box then prev = box.r end
    end
    if prev then
        T.eq(prev <= row:GetRight() + SLOP, true, tag .. " last column stays in the row")
    end
    if row.mine and row.mine:IsShown() then
        T.eq(#cells, 8, tag .. " shows eight columns")
    end
end

local function shownCandidateRows(panel)
    local rows = {}
    for n = 1, #(lastRaid or {}) do
        local row = panel.CandidateRow(lastRaid[n])
        if row and row:IsShown() then rows[#rows + 1] = row end
    end
    return rows
end

local function rowHitsScroll(row, scroll)
    local inner, outer = boxOf(row), boxOf(scroll)
    if not inner or not outer then return false end
    return overlaps(inner, outer)
end

local function checkHands(client, window, tag)
    local panel = client.KART.LCPanel
    local child = panel.ScrollChild()
    for n = 1, #(lastRaid or {}) do
        local hand = panel.HandButton(lastRaid[n])
        if hand then
            T.eq(hand:GetParent() == child, false, tag .. " keeps a hand button out of the scroll child")
            T.eq(ancestor(hand, window.tableScroll), false, tag .. " keeps a hand button out of the scroll")
            T.eq(hand:IsShown(), false, tag .. " keeps a hand button hidden")
        end
    end
    local line = window.headerLine
    local bottom
    if window.penBtn and window.penBtn:IsShown() then bottom = window.penBtn:GetBottom() end
    if not bottom and window.penBadge and window.penBadge:IsShown() then
        bottom = window.penBadge:GetBottom()
    end
    if bottom and line and line:IsShown() then
        T.eq(bottom + SLOP >= line:GetTop(), true, tag .. " keeps the pen above the header line")
    end
end

local function checkActions(client, window, tag)
    local panel = client.KART.LCPanel
    local buttons = {
        panel.BallotButton(), panel.AwardButton(), panel.CorrectButton(),
        panel.TakeButton(), panel.HistoryButton(), panel.EndButton(),
    }
    local shown, bottom = {}, nil
    for n = 1, #buttons do
        local btn = buttons[n]
        if btn and btn:IsShown() then
            shown[#shown + 1] = btn
            local y = btn:GetBottom()
            if not bottom then bottom = y end
            T.eq(math.abs((y or 0) - (bottom or 0)) <= SLOP, true, tag .. " lines the action buttons up")
        end
    end
    local div = window.actionDiv
    local left, right = window:GetLeft(), window:GetRight()
    for n = 1, #shown do
        local btn = shown[n]
        T.eq(btn:GetTop() <= div:GetBottom() + SLOP, true, tag .. " keeps an action under the divider")
        T.eq(btn:GetLeft() >= left + 12 - SLOP, true, tag .. " keeps an action inside the left inset")
        T.eq(btn:GetRight() <= right - 12 + SLOP, true, tag .. " keeps an action inside the right inset")
        for m = n + 1, #shown do
            local other = boxOf(shown[m])
            local mine = boxOf(btn)
            if mine and other then
                T.eq(overlaps(mine, other), false, tag .. " keeps the action buttons apart")
            end
        end
    end
end

local function checkPanel(client, drops, scale, content)
    local tag = string.format("panel drops %d scale %s font %d", drops, tostring(scale), content)
    local panel = client.KART.LCPanel
    local window = panel.Window()
    T.eq(window and window._lcDesign, true, tag .. " opts into the design rules")
    if not window then return end
    local items = collect(window)
    checkContain(window, items, tag)
    checkGaps(items, tag)
    checkText(items, tag)
    checkButtons(items, tag)
    local metrics = client.KART.LCWindows.last
    local wantH = metrics.headerH >= 40 and 600 or 560
    -- As wide as the font asks for, as far as the screen has room.
    local room = UIParent:GetWidth() / 2 + 170
    local want = 60 + 780 * math.max(1, math.min(content / 12, room / 840))
    T.eq(math.abs(window:GetWidth() - want) <= 10, true, tag .. " grows with the font")
    T.eq(math.abs(window:GetHeight() - wantH) <= 1, true, tag .. " uses the formula height")
    T.eq(window:GetHeight() <= 600 + SLOP, true, tag .. " stays within 600")
    local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
    T.eq(math.abs(window:GetLeft() - (vw / 2 - 182)) <= 1, true, tag .. " uses the design left")
    T.eq(math.abs(window:GetTop() - (vh / 2 + 352)) <= 1, true, tag .. " uses the design top")
    insideViewport(window, tag)
    local row = panel.CandidateRow(ALRIC)
    if row and row:IsShown() then checkColumns(row, tag) end
    checkHands(client, window, tag)
    checkActions(client, window, tag)
    checkGap(client, tag)
    T.truthy(panel.Selected(), tag .. " selects a drop")
    local rows = shownCandidateRows(panel)
    local hit = false
    for n = 1, #rows do
        if rowHitsScroll(rows[n], window.tableScroll) then hit = true end
    end
    T.eq(hit, true, tag .. " shows a candidate in the table")
    if #(lastRaid or {}) <= 6 then
        T.eq(window.tableScroll.track:IsShown(), false, tag .. " hides the candidate track")
    end
    local dropShown = drops >= 8 and content >= 20
    T.eq(window.dropScroll.track:IsShown(), dropShown, tag .. " drop track follows the drop count")
    if row and row.tipLines and row.tipLines.tier then
        T.eq(#row.tipLines.tier, 5, tag .. " lists five tier slots")
    end
    gripFollows(window.tableScroll, tag .. " candidates")
    gripFollows(window.dropScroll, tag .. " drops")
end

local function checkPanelMin(client, tag)
    local panel = client.KART.LCPanel
    local window = panel.Window()
    local windows = client.KART.LCWindows
    local metrics = windows.last
    T.eq(math.abs(window:GetHeight() - metrics.headerH) <= SLOP, true, tag .. " uses the header height")
    T.eq(math.abs(window:GetWidth() - windows.MinWidth(window, metrics)) <= SLOP, true,
        tag .. " uses the min width")
    T.eq(window.penBtn:IsShown(), false, tag .. " hides the pen")
    T.eq(window.headerLine:IsShown(), false, tag .. " hides the header line")
    T.eq(window.tableScroll:IsShown(), false, tag .. " hides the table")
    local title, badge = window.title, window.progressBadge
    local minBtn, closeBtn = window.minBtn, window.closeBtn
    T.eq(title:GetRight() + 6 <= badge:GetLeft() + SLOP, true, tag .. " title clears the badge")
    T.eq(badge:GetRight() + 6 <= minBtn:GetLeft() + SLOP, true, tag .. " badge clears minimize")
    T.eq(minBtn:GetRight() + 2 <= closeBtn:GetLeft() + SLOP, true, tag .. " minimize clears close")
    T.eq(closeBtn:GetRight() <= window:GetRight() - 4 + SLOP, true, tag .. " close stays inset")
    local _, _, _, alpha = window:GetBackdropBorderColor()
    T.eq(alpha, 0.8, tag .. " uses the accent border")
    local text = badge.text and badge.text:GetText() or ""
    T.eq(string.find(text, " / ", 1, true), nil, tag .. " uses the short count")
    for n = 1, #(lastRaid or {}) do
        local row = panel.CandidateRow(lastRaid[n])
        if row then T.eq(row:IsShown(), false, tag .. " hides the candidate rows") end
    end
    checkGap(client, tag)
end

-- 0.64 and 1 keep the overlap walk. 0.711 and 0.85 still lay the three
-- windows out, then only check the viewport. The walk at every scale is
-- what pushed the suite toward 5s.
local function edgeScale(scale)
    return scale == 0.64 or scale == 1
end

local function checkViewport(drops, scale, content)
    local tag = string.format("drops %d scale %s font %d", drops, tostring(scale), content)
    local vote = alric.KART.LCVote.Window()
    local panel = alric.KART.LCPanel.Window()
    local trade = bramor.KART.LCTrade.Frame()
    T.eq(vote and vote:IsShown() and panel and panel:IsShown() and trade and trade:IsShown(),
        true, tag .. " shows the vote window, the panel, and the trade window")
    if vote then insideViewport(vote, tag .. " vote") end
    if panel then insideViewport(panel, tag .. " panel") end
    if trade then insideViewport(trade, tag .. " trade") end
end

local function matrix(drops)
    for s = 1, #SCALES do
        local scale = SCALES[s]
        KARTTEST.uiScale = scale
        for f = 1, #FONTS do
            local font = FONTS[f]
            if edgeScale(scale) then
                lay(alric, font.menu, font.content)
                checkWindow(alric, drops, scale, font.content)
                placePanel(alric)
                checkPanel(alric, drops, scale, font.content)
                layTrade(bramor, font.menu, font.content)
                checkTrade(bramor, drops, scale, font.content, drops > 6)
            else
                lay(alric, font.menu, font.content)
                placePanel(alric)
                layTrade(bramor, font.menu, font.content)
                checkViewport(drops, scale, font.content)
            end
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

-- The three mutants from the review. Each one used to pass the old walker.
local function proveWalker()
    local host = CreateFrame("Frame", nil, UIParent)
    host:SetSize(400, 80)
    host:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -20)
    local title = host:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetFont("Fonts\\FRIZQT__.TTF", 13, "")
    title:SetText("Council")
    title:SetPoint("TOPLEFT", host, "TOPLEFT", 14, -10)
    title:SetSize(80, 15)
    local headerBtn = CreateFrame("Button", nil, host)
    headerBtn:SetSize(26, 26)
    headerBtn:SetPoint("TOPRIGHT", host, "TOPRIGHT", -8, -8)
    headerBtn._lcKind = "button"
    local stray = CreateFrame("Button", nil, host)
    stray:SetSize(26, 26)
    stray:SetPoint("TOPRIGHT", host, "TOPRIGHT", -8, -8)
    local function buttonGaps(items)
        local n = 0
        for a = 1, #items do
            local left = items[a]
            if left.kind == "button" and left.box then
                for b = a + 1, #items do
                    local right = items[b]
                    if right.kind == "button" and right.box
                        and left.frame:GetParent() == right.frame:GetParent()
                        and overlaps(left.box, right.box) then
                        n = n + 1
                    end
                end
            end
        end
        return n
    end
    local function textHits(items)
        local n = 0
        for a = 1, #items do
            local left = items[a]
            if left.kind == "text" and left.box then
                for b = 1, #items do
                    local right = items[b]
                    if a ~= b and hitsText(right.kind) and right.box
                        and not ancestor(left.frame, right.frame)
                        and not ancestor(right.frame, left.frame)
                        and overlaps(left.box, right.box) then
                        n = n + 1
                    end
                end
            end
        end
        return n
    end
    T.eq(buttonGaps(collect(host)) >= 1, true, "a button with no kind over the header is seen")
    local loose = host:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    loose:SetFont("Fonts\\FRIZQT__.TTF", 13, "")
    loose:SetText("Council")
    loose:SetPoint("TOPLEFT", host, "TOPLEFT", 14, -10)
    T.eq(loose:GetWidth() > 20, true, "an unsized font string uses its text width")
    T.eq(loose:GetHeight() > 10, true, "an unsized font string uses its line height")
    T.eq(textHits(collect(host)) >= 1, true, "text with no size over the title is seen")
    local row = CreateFrame("Frame", nil, host)
    row:SetSize(400, 30)
    row:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, 0)
    local cover = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    cover:SetFont("Fonts\\FRIZQT__.TTF", 13, "")
    cover:SetText(string.rep("W", 80))
    cover:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    local drawn = alric.KART.LCWindows.FitText(cover)
    for i = 1, 12 do
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(16, 22)
        btn:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * 18, -2)
        btn._lcKind = "button"
    end
    T.eq(drawn > 200, true, "FitText without a height keeps the measured width (" .. tostring(drawn) .. ")")
    T.eq(textHits(collect(row)), 12, "FitText without a size is caught on every button it covers")
    host:Hide()
end

-- ===== Wish column =====
-- WowUtilsAPI in the shape of wowutils 1.0.13: GetWishlist is keyed
-- "difficulty-item", GetDroptimizers is specs[specId][simId].items[itemId][n].

local function wish(itemId, difficultyId, priorityId, priority, note)
    return { itemId = itemId, difficultyId = difficultyId, priorityId = priorityId,
        priority = priority, note = note, equipmentSlot = 1, updated = 1 }
end

local function wowUtils(wishes, sims)
    local calls = {}
    alric.env.WowUtilsAPI = {
        GetWishlist = function(guid)
            calls[guid] = (calls[guid] or 0) + 1
            local list = wishes[guid]
            if not list then return nil end
            local out = {}
            for i = 1, #list do out[list[i].difficultyId .. "-" .. list[i].itemId] = list[i] end
            return out, 0, 1
        end,
        GetDroptimizers = function(guid)
            return sims and sims[guid] and { specs = { [62] = sims[guid] } } or nil, 0, 1
        end,
    }
    return calls
end

-- The lookup alone, on a state of its own.
local function wishLookup()
    local find = alric.KART.LCWishlist.Find
    local seq = 0
    local function ask(id, link, guid)
        seq = seq + 1
        local state = {
            sessionId = "wish-" .. seq, raid = { [ALRIC] = true },
            drops = { d = { itemID = id, link = link } },
        }
        local hit
        local fine, msg = pcall(RaidSim.As, alric, function()
            state.any = alric.KART.LCWishlist.Any(state)
            hit = find(state, "d", guid or ALRIC)
        end)
        T.eq(fine, true, "the wish lookup does not raise (" .. tostring(msg) .. ")")
        return hit, state.any
    end
    local function link(id, context)
        return "|cnIQ4:|Hitem:" .. id .. "::::::::90:250::" .. context .. ":1:13335:::::|h[X]|h|r"
    end
    -- Real links of a mythic kill (tests/fixtures/lc7a_evening.lua).
    local token = "|cnIQ4:|Hitem:270909::::::::90:250::6:2:13707:13335:1:28:7359:::::|h[Slumbering Coil Curio]|h|r"
    local cowl = "|cnIQ4:|Hitem:271874::::::::90:250::6:6:6652:13696:13662:13335:13848:13846:1:28:7359:::::|h[Cowl]|h|r"

    wowUtils({ [ALRIC] = {
        wish(271874, 16, 2, "Major Upgrade", "last slot"), wish(271874, 15, 1, "Best in Slot"),
        wish(270909, 16, 3, "Sidegrade"), wish(271438, 16, 1, "Best in Slot"),
        wish(500, 14, 4, "N"), wish(500, 17, 5, "L"), wish(500, 8, 1, "Key"),
    } })
    local hit, any = ask(271874, cowl)
    T.eq(any, true, "a wish of a candidate is something to show")
    T.eq(hit.label, "Major Upgrade", "the wish of the drop's difficulty counts")
    T.eq(hit.rank, 2, "with its priority")
    T.eq(hit.note, "last slot", "and its note")
    T.eq(ask(271874, link(271874, 5)).label, "Best in Slot", "a heroic link finds the heroic wish")
    T.eq(ask(500, link(500, 3)).label, "N", "context 3 is normal")
    T.eq(ask(500, link(500, 4)).label, "L", "context 4 is raid finder")
    T.is_nil(ask(500, link(500, 6)), "a wish at another difficulty does not count")
    T.is_nil(ask(500, link(500, 11)), "a link outside the raid difficulties has no wish")
    T.is_nil(ask(500, nil), "a drop without a link has no wish")
    T.eq(ask(270909, token).label, "Sidegrade", "a wish for the token itself wins")

    -- The sims name the token of a piece. A catalyst source is no token.
    local function piece(source, gain)
        return { gain = gain, difficultyId = 16, sourceItem = source }
    end
    local sims = { [ALRIC] = {
        a = { baseline = 1000, simmedAt = 77, items = {
            [271438] = { piece({ itemId = 270909 }, 10), piece({ itemId = 270909 }, 25) },
            [271439] = { piece({ itemId = 600, catalyst = true }, 90) },
            [271440] = { piece({ itemId = 270909 }, 5) }, [271441] = { piece({ itemId = 270909 }, 5) },
            [500] = { { gain = 10, difficultyId = 16 }, { gain = 900, difficultyId = 15 } },
        } },
        b = { simmedAt = 88, items = { [500] = { { gainPercent = 3.5, difficultyId = 16 } } } },
        c = { baseline = 0, items = { [501] = { { gain = 5, difficultyId = 16 } } } },
    } }
    wowUtils({ [ALRIC] = { wish(271440, 16, 2, "Major Upgrade"), wish(271438, 16, 1, "Best in Slot"),
        wish(271441, 16, 3, "Sidegrade"), wish(271439, 16, 1, "Best in Slot") } }, sims)
    hit = ask(270909, token)
    T.eq(hit.label, "Best in Slot", "the highest wish for a piece of the token counts")
    T.eq(hit.gain, 2.5, "with the best sim of the token, gain by baseline")
    T.is_nil(ask(600, link(600, 6)), "a catalyst source is not a token")
    hit = ask(500, link(500, 6))
    T.is_nil(hit.label, "a sim without a wish has no label")
    T.eq(hit.gain, 3.5, "QE Live sends the percentage, the best one counts")
    T.eq(hit.simmedAt, 88, "with the time of that sim")
    T.is_nil(ask(501, link(501, 6)), "a baseline of 0 has no percentage")

    -- No addon, an older API, errors and junk: nothing to show, no error.
    local function boom() error("wowutils broke") end
    local function junk() return "junk" end
    local function odd()
        return { 1, "x", { itemId = 500 }, { itemId = 500, difficultyId = 16, priority = 7 } }
    end
    local function oddSims()
        return { specs = { 1, { 2, { items = 3 }, { items = { [500] = 4, [501] = { 5, {} } } } } } }
    end
    for name, api in pairs({
        gone = false, text = "x", empty = {},
        throws = { GetWishlist = boom, GetDroptimizers = boom },
        junk = { GetWishlist = junk, GetDroptimizers = junk },
        odd = { GetWishlist = odd, GetDroptimizers = oddSims },
    }) do
        alric.env.WowUtilsAPI = api or nil
        hit, any = ask(500, link(500, 6))
        T.is_nil(hit, "WowUtils " .. name .. " shows nothing")
        T.eq(any, name == "odd", "WowUtils " .. name .. " and the column")
    end

    local calls = wowUtils({ [ALRIC] = { wish(500, 16, 1, "Best in Slot") } })
    KARTTEST.secretValues[SINJA] = true
    hit = ask(500, link(500, 6), SINJA)
    KARTTEST.secretValues[SINJA] = nil
    T.is_nil(hit, "a secret GUID has no wish")
    T.is_nil(calls[SINJA], "and is not handed to WowUtils")
end

-- Every shown widget of the panel, relative to the window. The title and the
-- pen are the same in all of these sessions.
local function panelBoxes(window)
    local out = {}
    local left, top = window:GetLeft(), window:GetTop()
    for _, item in ipairs(collect(window)) do
        local box = item.box
        if box then
            out[#out + 1] = string.format("%s %.2f %.2f %.2f %.2f", item.kind or "?",
                box.l - left, box.r - left, box.t - top, box.b - top)
        end
    end
    table.sort(out)
    return table.concat(out, "\n")
end

local function wishColumn()
    local panel = alric.KART.LCPanel
    local L = alric.KART.L
    local function open(context)
        prepare(2, nil, nil, context)
        placePanel(alric)
        return panel.Window()
    end
    local function order()
        local rows = shownCandidateRows(panel)
        table.sort(rows, function(a, b) return a:GetTop() > b:GetTop() end)
        local names = {}
        for i = 1, #rows do names[i] = alric.KART.LC.PersonName(rows[i].guid) end
        return table.concat(names, " ")
    end

    KARTTEST.uiScale = 0.64
    lay(alric, 11, 13)
    local window = open(3)
    local before = panelBoxes(window)
    lay(alric, 11, 12)
    T.eq(window:GetWidth(), 840, "without WowUtils the panel keeps its width")
    T.eq(panel.HeaderButton("wish"):IsShown(), false, "and has no wish header")

    local calls = wowUtils({
        [ALRIC] = { wish(249301, 16, 3, "Sidegrade") },
        [CORVIN] = { wish(249301, 16, 1, "Best in Slot for |cffff0000everything", "a|b") },
        [SINJA] = { wish(249301, 16, 5, "Do not want") },
        [BRAMOR] = { wish(249301, 15, 1, "Best in Slot") },
    }, { [CORVIN] = { a = {
        baseline = 1000, simmedAt = GetServerTime() - 3 * 86400 - 60,
        items = { [249301] = { { gain = 25, difficultyId = 16 } } },
    } }, [ALRIC] = { a = { items = { [249301] = { { gainPercent = -1, difficultyId = 16 } } } } },
        [MERRIT] = { a = { items = { [249301] = { { gainPercent = 1.53, difficultyId = 16 } } } } } })
    window = open(6)
    T.eq(window:GetWidth(), 940, "with a wish the panel grows by the column")
    local small = { vote = panel.HeaderButton("vote").label:GetWidth(), rail = window.dropScroll:GetWidth(),
        wish = panel.CandidateRow(ALRIC).cols.wish:GetWidth() }
    lay(alric, 11, 14)
    T.eq(panel.HeaderButton("vote").label:GetWidth() >= math.floor(small.vote * 14 / 12), true,
        "a larger font widens the header text")
    T.eq(panel.CandidateRow(ALRIC).cols.wish:GetWidth() >= math.floor(small.wish * 14 / 12), true, "the cells")
    T.eq(window.dropScroll:GetWidth() >= math.floor(small.rail * 14 / 12), true, "and the drop list")
    lay(alric, 11, 12)
    T.eq(window:GetWidth(), 940, "a smaller font takes it back")
    T.eq(panel.HeaderButton("wish").label:GetText(), L.LC_COL_WISH, "the column has its header")
    for _, scale in ipairs({ 0.64, 1 }) do
        for _, font in ipairs(FONTS) do
            KARTTEST.uiScale = scale
            lay(alric, font.menu, font.content)
            placePanel(alric)
            local tag = string.format("wish scale %s font %d", tostring(scale), font.content)
            local items = collect(window)
            checkContain(window, items, tag)
            checkGaps(items, tag)
            checkText(items, tag)
            checkButtons(items, tag)
            checkActions(alric, window, tag)
            local cols = panel.CandidateRow(CORVIN).cols
            T.eq(cols.answer:GetRight() <= cols.wish:GetLeft(), true, tag .. " follows the answer")
            T.eq(cols.wish:GetRight() <= cols.note:GetLeft(), true, tag .. " stays clear of the note")
            checkColumns(panel.CandidateRow(CORVIN), tag)
            -- The right edges keep the insets they have without the column.
            local right = window:GetRight()
            local function inset(widget, want, what)
                T.eq(math.abs(right - widget:GetRight() - want) <= SLOP, true, tag .. " widens " .. what)
            end
            inset(window.dropHead, 12, "the drop head")
            inset(window.tableCard, 12, "the table")
            inset(panel.HeaderButton("name"):GetParent(), 12, "the header row")
            inset(window.tableScroll, 16, "the scroll area")
            for _, item in ipairs(items) do
                if item.kind == "text" and item.frame:GetParent() == window.dropHead then
                    inset(item.frame, right - window.dropHeadStatus:GetLeft() + 10, "the item name")
                end
            end
        end
    end
    -- A 1365 wide screen has no room for 940 beside the vote window. The
    -- client's clamp moves the panel left there.
    T.eq(window:IsClampedToScreen(), true, "the wide panel cannot leave the screen")

    KARTTEST.uiScale = 0.64
    lay(alric, 11, 13)
    RaidSim.As(alric, function()
        panel.Select(alric.KART.LCSession.DropKey(249301, 1, 3204, 5000))
        panel.Refresh()
    end)
    local function cell(guid) return panel.CandidateRow(guid).cols.wish end
    T.eq(cell(ALRIC):GetText(), "Sidegrade", "the cell shows the label")
    T.eq(cell(CORVIN):GetText(), "Best in Slot for ||cffff0000everything", "a label cannot color the panel")
    T.eq(cell(BRAMOR):GetText(), "", "a heroic wish is not shown on a mythic drop")
    T.eq(cell(MERRIT):GetText(), "+1.5%", "a sim without a wish shows its gain")
    local r, g, b = cell(SINJA):GetTextColor()
    local red = alric.KART.DANGER
    T.eq(r == red[1] and g == red[2] and b == red[3], true, "Do not want is red")
    r, g, b = cell(ALRIC):GetTextColor()
    T.eq(r == 0.90 and g == 0.70 and b == 0.20, true, "the third priority has the color of the third answer")
    T.eq(panel.CandidateRow(ALRIC).tipLines.wish[2], string.format(L.LC_WISH_SIM, -1),
        "a sim without a time has no age")
    local tip = panel.CandidateRow(CORVIN).tipLines.wish
    T.eq(tip[1].text, "Best in Slot for ||cffff0000everything", "the tooltip has the full label")
    T.eq(tip[2], "a||b", "the note")
    T.eq(tip[3], string.format(L.LC_WISH_SIM_AGE, 2.5, 3), "and the sim gain with its age")
    T.is_nil(panel.CandidateRow(BRAMOR).tipLines.wish, "no wish has no tooltip")

    RaidSim.As(alric, function() panel.HeaderButton("wish"):Click() end)
    T.eq(order(), "Corvin Alric Sinja Merrit Bramor", "the wish sorts by priority, then the sims, nothing last")

    for _ = 1, 3 do RaidSim.As(alric, function() panel.Refresh() end) end
    T.eq(calls[CORVIN], 1, "a repaint does not ask WowUtils again")
    T.eq(calls[MERRIT], 1, "not for a candidate without data either")

    -- The next session has nothing: the same rows go back to the old places.
    wowUtils({})
    window = open(5)
    T.eq(panelBoxes(window) == before, true, "without a wish every widget is back in its old place")
    T.eq(panel.CandidateRow(CORVIN).cols.wish.tipHit:IsShown(), false, "and no hidden cell takes the mouse")
    local sorted = panel.HeaderButton("answer").label:GetText()
    T.eq(sorted ~= L.LC_COL_ANSWER, true, "the sort falls back to the answer")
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

    -- BackdropTemplateMixin:SetBackdrop is Backdrop.lua:53. Without the
    -- inherit the method is nil and the call errors, which is what the
    -- client does. CreateItemIcon used to be that button.
    local bare = CreateFrame("Button", nil, UIParent)
    local bareOk, bareErr = pcall(function() bare:SetBackdrop({}) end)
    T.eq(bareOk, false, "SetBackdrop without BackdropTemplate errors")
    T.eq(type(bareErr) == "string" and bareErr:find("SetBackdrop", 1, true) ~= nil, true,
        "the missing backdrop names SetBackdrop")
    RaidSim.As(alric, function()
        local icon = alric.KART.LCWindows.CreateItemIcon(UIParent, 34)
        local r, g, b, a = icon:GetBackdropColor()
        T.eq(r, 0.06, "an item icon starts on a dark ground")
        T.eq(g, 0.06, "an item icon ground stays neutral")
        T.eq(b, 0.08, "an item icon ground is slightly blue")
        T.eq(a, 1, "an item icon ground is opaque")
    end)
    proveWalker()

    local fresh = UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    T.eq(fresh:GetJustifyH(), "CENTER", "a font string starts centered, like the client")

    prepare(6, nil, true)
    local function checkThree(scale, content)
        local tag = string.format("three winners scale %s font %d", tostring(scale), content)
        KARTTEST.uiScale = scale
        layTrade(bramor, content == 20 and 20 or 11, content)
        RaidSim.As(bramor, function()
            local windows = bramor.KART.LCWindows
            local trade = bramor.KART.LCTrade
            local window = trade.Frame()
            local panel = bramor.KART.LCPanel
            bramor.KART.LCVote.Show()
            panel.Show()
            local vote = bramor.KART.LCVote.Window()
            windows.PlaceDefault(vote)
            windows.PlaceDefault(panel.Window())
            windows.PlaceDefault(window)
            windows.Layout()
            T.eq(trade.Cards(), 3, tag .. " shows three cards")
            local vh = UIParent:GetHeight()
            T.eq(window:GetHeight() <= vh - 32 + SLOP, true, tag .. " stays within the screen")
            T.eq(window:GetBottom() >= 16 - SLOP, true, tag .. " keeps the bottom margin")
            local count = string.format(bramor.KART.L.LC_TRADE_COUNT, 2)
            local metrics = windows.Metrics()
            local floorY = window:GetTop()
            for i = 1, 3 do
                local card = trade.CardFrame(i)
                T.truthy(card and card:IsShown(), tag .. " shows card " .. i)
                if not card then return end
                T.eq(card.name:GetText():find(count, 1, true) ~= nil, true,
                    tag .. " names the item count")
                T.eq(math.abs(card:GetHeight() - expectCardHeight(metrics, 2, false)) <= SLOP, true,
                    tag .. " sizes card " .. i)
                local rows = itemRows(card)
                T.eq(#rows, 2, tag .. " gives card " .. i .. " two items")
                if card:GetBottom() < floorY then floorY = card:GetBottom() end
            end
            T.eq(floorY >= window:GetBottom() - SLOP, true, tag .. " shows all three cards")
            T.eq(window:GetRight() + 16 <= panel.Window():GetLeft() + SLOP, true,
                tag .. " keeps 16px clear of the panel")
            local voteBottom = vote:GetBottom()
            local slot = (voteBottom or 0) - 32
            if window:GetHeight() <= slot + SLOP then
                T.eq(voteBottom + SLOP >= window:GetTop() + 16, true, tag .. " clears the vote window")
            end
        end)
    end
    checkThree(0.64, 13)
    checkThree(0.64, 20)
    checkThree(1, 13)
    checkThree(1, 20)

    -- Font 13 lifts three winners off the design top. Font 20 grows that
    -- same window. The 16px margin stays because nobody dragged it.
    KARTTEST.uiScale = 1
    bramor.env.KART_Settings.lcTradePos = nil
    layTrade(bramor, 11, 13)
    RaidSim.As(bramor, function()
        local trade = bramor.KART.LCTrade
        local window = trade.Frame()
        local vh = UIParent:GetHeight()
        local designTop = vh / 2 - 116
        local height13 = window:GetHeight()
        T.eq(trade.Cards(), 3, "three winners are open before the font grows")
        T.eq(math.abs((window:GetTop() or 0) - designTop) > 1, true,
            "font 13 lifts three winners off the design top")
        T.eq(window:GetBottom() >= 16 - SLOP, true, "font 13 keeps the 16px bottom")
        bramor.KART.UI:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
        })
        bramor.KART.LCWindows.Layout()
        local bottom = window:GetBottom()
        T.eq(window:GetHeight() > height13 + 1, true, "font 20 grows the trade window")
        T.eq(type(bottom) == "number" and math.abs(bottom - 16) <= SLOP, true,
            "font 20 keeps the 16px bottom after the lift")
        T.is_nil(bramor.env.KART_Settings.lcTradePos, "a lift does not store a player position")
    end)

    for _, drops in ipairs({ 1, 2, 4, 8 }) do
        prepare(drops)
        matrix(drops)
    end

    -- Eight drops at content 20 is the tall vote. Alric opens all three.
    RaidSim.As(alric, function()
        local windows = alric.KART.LCWindows
        windows.Open()
        windows.SetMinimized(alric.KART.LCVote.Window(), false)
        windows.SetMinimized(alric.KART.LCPanel.Window(), false)
        windows.SetMinimized(alric.KART.LCTrade.Frame(), false)
    end)
    checkTrio(alric, "eight drops")
    RaidSim.As(alric, function() alric.KART.LCTrade.Hide() end)

    KARTTEST.uiScale = 1
    lay(merrit, 20, 20)
    placePanel(merrit)
    checkPanel(merrit, 8, 1, 20)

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

    RaidSim.As(alric, function()
        local card = alric.KART.LCVote.CardFrame(1)
        local stripe = card and card.accent
        T.truthy(stripe, "a vote card keeps an accent stripe")
        if not stripe then return end
        local ui = alric.KART.UI
        local ar, ag, ab = ui:AccentColor()
        ui:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 13,
            accent = { 0.2, 0.4, 0.8 },
        })
        local r, g, b, a = stripe:GetColorTexture()
        T.eq(r, 0.2, "a vote accent follows a later style")
        T.eq(g, 0.4, "a vote accent follows the green")
        T.eq(b, 0.8, "a vote accent follows the blue")
        T.eq(a, 1, "a vote accent stays opaque")
        ui:ApplyStyle({
            font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 13,
            accent = { ar, ag, ab },
        })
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
    local panelRow = alric.KART.LCPanel.CandidateRow(ALRIC)
    local takeBtn = alric.KART.LCPanel.TakeButton()
    local rowH13 = panelRow:GetHeight()
    local takeW13 = takeBtn:GetWidth()
    T.eq(math.abs(rowH13 - small.rowH) <= SLOP, true, "a candidate row uses rowH at font 13")
    lay(alric, 20, 20)
    local grown = alric.KART.LCWindows.last
    T.eq(grown.headerH > small.headerH, true, "headerH grows with the font")
    T.eq(grown.btnH > small.btnH, true, "btnH grows with the font")
    T.eq(grown.editH > small.editH, true, "editH grows with the font")
    T.eq(grown.rowH > small.rowH, true, "rowH grows with the font")
    T.eq(panelRow:GetHeight() > rowH13, true, "a candidate row grows with the font")
    T.eq(takeBtn:GetWidth() > takeW13, true, "the take button grows with the font")
    lay(alric, 11, 13)
    T.eq(math.abs(panelRow:GetHeight() - rowH13) <= SLOP, true, "a candidate row shrinks with the font")
    T.eq(math.abs(takeBtn:GetWidth() - takeW13) <= SLOP, true, "the take button shrinks with the font")
    layTrade(bramor, 11, 13)
    checkWindow(alric, 8, 1, 13)
    checkTrade(bramor, 8, 1, 13, true)
    checkMin(alric, "font 13 after the style round trip")
    checkTradeMin(bramor, "trade font 13 after the style round trip")
    checkTradeEdge(0.64)
    checkTradeEdge(1)

    KARTTEST.uiScale = 768 / 1080
    RaidSim.As(alric, function()
        local vote = alric.KART.LCVote.Window()
        alric.env.KART_Settings.lcVotePos = { x = 80, y = 90 }
        alric.env.KART_Settings.lcVoteMin = true
        alric.env.KART_Settings.lcHistoryMin = true
        alric.KART.LCWindows.PlaceDefault(vote)
        T.eq(math.abs(vote:GetLeft() - 80) < SLOP, true, "a saved point moves the window")
        alric.env.SlashCmdList.KART("council resetpos")
        T.is_nil(alric.env.KART_Settings.lcVotePos, "resetpos clears the vote point")
        T.eq(alric.env.KART_Settings.lcVoteMin, false, "resetpos clears minimize")
        T.eq(alric.env.KART_Settings.lcPanelMin, false, "resetpos clears the panel flag")
        T.eq(alric.env.KART_Settings.lcTradeMin, false, "resetpos clears the trade flag")
        T.eq(alric.env.KART_Settings.lcHistoryMin, false, "resetpos clears the history flag")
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

    T.eq(escapeHas("KART_LCPanel"), true, "escape closes the panel")
    T.eq(escapeHas("KART_LCVote"), false, "escape still leaves the vote window open")

    RaidSim.As(merrit, function()
        merrit.KART.LCPanel.Show()
        local pen = merrit.KART.LCPanel.PenButton()
        T.eq(pen:IsShown(), true, "the writer sees the pen")
        pen:Click()
        local entries = (KARTTEST.lastMenu or {}).entries or {}
        T.eq(entries[1] and entries[1].kind, "title", "the pen menu titles the council")
        T.eq(entries[1] and entries[1].text, merrit.KART.L.LC_MENU_COUNCIL,
            "the council title is localized")
        T.eq(entries[2] and entries[2].text, "Alric", "the council group lists Alric")
        T.eq(entries[3] and entries[3].kind, "divider", "the pen menu splits the raid")
        T.eq(entries[4] and entries[4].text, merrit.KART.L.LC_MENU_RAID, "the raid title is localized")
        T.eq(entries[5] and entries[5].text, "Bramor", "the raid list starts with Bramor")
        T.eq(entries[6] and entries[6].text, "Corvin", "the raid list includes Corvin")
        T.eq(entries[7] and entries[7].text, "Sinja", "the raid list includes Sinja")
    end)

    prepare(1, 6)
    KARTTEST.uiScale = 1
    lay(alric, 11, 13)
    placePanel(alric)
    T.eq(alric.KART.LCPanel.Window().tableScroll.track:IsShown(), false,
        "six candidates hide the candidate track")
    local six = 0
    for n = 1, #lastRaid do
        local row = alric.KART.LCPanel.CandidateRow(lastRaid[n])
        if row and row:IsShown() then six = six + 1 end
    end
    T.eq(six, 6, "six candidates are listed")

    local ringA = KARTTEST.AddItem({ id = 249311, name = "Ring A", ilvl = 639 })
    local ringB = KARTTEST.AddItem({ id = 249312, name = "Ring B", ilvl = 642 })
    KARTTEST.equipLocs[249301] = "INVTYPE_FINGER"
    RaidSim.As(alric, function()
        local state = alric.KART.LC.State()
        state.loadouts = state.loadouts or {}
        state.loadouts[ALRIC] = { gear = { [11] = ringA.link, [12] = ringB.link } }
        alric.KART.LCPanel.Refresh()
        local row = alric.KART.LCPanel.CandidateRow(ALRIC)
        local other = alric.KART.LCPanel.CandidateRow(SINJA)
        local gear = alric.KART.LCPanel.HeaderButton("gear")
        local left = gear:GetLeft()
        T.eq(row.cols.gear:IsShown(), false, "known gear hides the text")
        T.eq(row.gearIcons[1]:IsShown() and row.gearIcons[2]:IsShown(), true, "both gear slots show an icon")
        T.eq(row.gearIcons[1]:GetWidth(), 20, "a gear icon is 20 wide")
        T.eq(row.gearLevels[1]:GetText(), "639", "slot 1 shows its item level")
        T.eq(row.gearLevels[2]:GetText(), "642", "slot 2 shows its item level")
        T.eq(math.abs(row.gearIcons[1]:GetLeft() - left) <= 1, true, "slot 1 starts at the gear column")
        T.eq(math.abs(row.gearIcons[2]:GetLeft() - (left + gear:GetWidth() / 2)) <= 1, true, "slot 2 starts in the middle of it")
        T.eq(math.abs(row.gearLevels[1]:GetLeft() - (left + 23)) <= 1, true, "the item level sits 3px after the icon")
        T.eq(overlaps(boxOf(row.gearIcons[1]), boxOf(row.gearLevels[1])), false, "an icon clears its item level")
        T.eq(overlaps(boxOf(row.gearLevels[1]), boxOf(row.gearIcons[2])), false, "slot 1 clears slot 2")
        T.eq(other.cols.gear:IsShown(), true, "missing gear shows the dash")
        T.eq(other.cols.gear:GetText(), alric.KART.L.LC_DASH, "missing gear is a dash")
        T.eq(other.gearIcons[1]:IsShown(), false, "missing gear hides the icons")
    end)
    KARTTEST.equipLocs[249301] = nil
    KARTTEST.items[249311] = nil
    KARTTEST.items[249312] = nil

    local function oneMin(voteOn, panelOn, tradeOn, tag)
        RaidSim.As(alric, function()
            local windows = alric.KART.LCWindows
            local vote = alric.KART.LCVote.Window()
            local window = alric.KART.LCPanel.Window()
            local trade = alric.KART.LCTrade.Frame()
            windows.PlaceDefault(vote)
            windows.PlaceDefault(window)
            windows.PlaceDefault(trade)
            windows.SetMinimized(vote, voteOn)
            windows.SetMinimized(window, panelOn)
            windows.SetMinimized(trade, tradeOn)
            -- The panel's own minimized checks stay on the two cases that
            -- already covered them. The trio gap runs for every combination.
            if panelOn and not tradeOn then
                checkPanelMin(alric, tag)
            elseif not panelOn and voteOn and not tradeOn then
                local red, _, _, alpha = window:GetBackdropBorderColor()
                T.eq(alpha, 1, tag .. " keeps the quiet border")
                T.eq(red, 0.18, tag .. " keeps the quiet border color")
            end
            checkTrio(alric, tag)
            windows.SetMinimized(vote, false)
            windows.SetMinimized(window, false)
            windows.SetMinimized(trade, false)
        end)
    end
    RaidSim.As(alric, function() alric.KART.LCWindows.Open() end)
    local onOff = { false, true }
    for s = 1, #SCALES do
        KARTTEST.uiScale = SCALES[s]
        for f = 1, #FONTS do
            local font = FONTS[f]
            lay(alric, font.menu, font.content)
            placePanel(alric)
            local tag = string.format("min scale %s font %d", tostring(SCALES[s]), font.content)
            -- All eight combinations at scale 1, both fonts. The other scales
            -- keep the open trio and the panel checks. A full pass at every
            -- scale lays the windows out often enough to push the suite over 5s.
            local full = SCALES[s] == 1
            for v = 1, 2 do
                for p = 1, 2 do
                    for t = 1, 2 do
                        local voteOn, panelOn, tradeOn = onOff[v], onOff[p], onOff[t]
                        local openCase = not voteOn and not panelOn and not tradeOn
                        local panelCase = panelOn and not tradeOn
                        local quietCase = voteOn and not panelOn and not tradeOn
                        if full or openCase or panelCase or quietCase then
                            local part = tag
                            if voteOn then part = part .. " vote" end
                            if panelOn then part = part .. " panel" end
                            if tradeOn then part = part .. " trade" end
                            if openCase then part = part .. " open" end
                            oneMin(voteOn, panelOn, tradeOn, part)
                        end
                    end
                end
            end
        end
    end
    RaidSim.As(alric, function() alric.KART.LCTrade.Hide() end)

    prepare(1, 25)
    KARTTEST.uiScale = 1
    lay(alric, 11, 13)
    placePanel(alric)
    local crowded = alric.KART.LCPanel.Window()
    T.eq(crowded.tableScroll.track:IsShown(), true, "twenty five candidates show the candidate track")
    T.eq(crowded.tableScroll.track:GetRight() <= crowded.tableScroll:GetRight() + SLOP, true,
        "the candidate track stays inside the scroll")
    T.eq(crowded.tableScroll.track:GetLeft() >= crowded.tableScroll:GetLeft() - SLOP, true,
        "the candidate track stays inside on the left")
    local listed, seen = 0, false
    for n = 1, #lastRaid do
        local row = alric.KART.LCPanel.CandidateRow(lastRaid[n])
        if row and row:IsShown() then
            listed = listed + 1
            if rowHitsScroll(row, crowded.tableScroll) then seen = true end
        end
    end
    T.eq(listed, 25, "twenty five candidates are listed")
    T.eq(seen, true, "a candidate stays inside the scroll view")

    -- Writer, large font. History sits immediately left of End session.
    local function checkHistoryEnd(scale)
        KARTTEST.uiScale = scale
        local tag = string.format("history scale %s", tostring(scale))
        RaidSim.As(merrit, function()
            merrit.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
            })
            local panel = merrit.KART.LCPanel
            local window = panel.Window()
            merrit.KART.LCWindows.SetMinimized(window, false)
            panel.Show()
            panel.Refresh()
            local history, ending = panel.HistoryButton(), panel.EndButton()
            T.eq(history and history:IsShown(), true, tag .. " shows history")
            T.eq(ending and ending:IsShown(), true, tag .. " shows end session")
            T.eq(history:GetRight() + 8 <= ending:GetLeft() + SLOP, true,
                tag .. " keeps history clear of end session")
            T.eq(ending:GetRight() <= window:GetRight() - 12 + SLOP, true,
                tag .. " keeps end session inside the right inset")
            T.eq(history:GetLeft() >= window:GetLeft() + 12 - SLOP, true,
                tag .. " keeps history inside the left inset")
            T.eq(math.abs((history:GetBottom() or 0) - (ending:GetBottom() or 0)) <= SLOP, true,
                tag .. " lines history up with end session")
        end)
    end
    checkHistoryEnd(0.64)
    checkHistoryEnd(1)
    KARTTEST.uiScale = 1

    -- History and its export dialog. The nested matrix already skips scale
    -- combinations to stay under 5s, so this walk is only the two edge scales.
    local savedCouncil = merrit.env.KART_Settings.kartCouncilActive
    local savedStore = merrit.env.KART_LootHistory
    local savedHistScale = merrit.env.KART_Settings.lcHistoryScale
    local histLink = "|cffa335ee|Hitem:4242::::::::::::|h[Klinge der langen deutschen Nacht]|h|r"
    local histRows = {}
    for i = 1, 16 do
        histRows[i] = {
            id = "hist-" .. i, epoch = 1, time = 1787097600 + i * 60,
            item = histLink, winner = "Durchgehalten", class = "WARRIOR",
            reason = "Durchgehalten", difficulty = "Mythisch",
            note = "Eine sehr lange Notiz die in die Spalte passen muss",
            exported = i > 2,
        }
    end
    merrit.env.KART_LootHistory = histRows
    merrit.env.KART_Settings.kartCouncilActive = false
    merrit.env.KART_Settings.lcHistoryScale = 100
    merrit.env.KART_Settings.lcHistoryMin = false
    local histFilters = merrit.KART.LH.filters
    histFilters.player, histFilters.playerIds, histFilters.reason = nil, nil, nil
    histFilters.search, histFilters.hideBonus = "", false
    merrit.KART.LH._lastFilterSig = nil

    local function layHistory(menu, content)
        RaidSim.As(merrit, function()
            merrit.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = menu, contentSize = content,
            })
            local lh = merrit.KART.LH
            local windows = merrit.KART.LCWindows
            if not lh.historyWindow then lh.CreateWindow() end
            local frame = lh.historyWindow
            if windows.Minimized(frame) then windows.SetMinimized(frame, false) end
            frame:Show()
            if not lh.exportDialog then
                lh.ShowExportDialog()
            else
                lh.Layout()
            end
        end)
    end

    local function checkHistory(scale, content)
        local tag = string.format("history scale %s font %d", tostring(scale), content)
        local frame = merrit.KART.LH.historyWindow
        local dialog = merrit.KART.LH.exportDialog
        local windows = merrit.KART.LCWindows
        local metrics = windows.Metrics()
        local expectH = (metrics.headerH >= 40) and 600 or 560
        if content > 13 then
            local screen = _G.GetScreenWidth()
            local frameScale = frame:GetScale() or 1
            local rightEdge = (frame:GetLeft() or 0) + frame:GetWidth() * frameScale
            T.eq(frame:GetWidth() + SLOP >= 840, true, tag .. " keeps at least the history width")
            T.eq(rightEdge <= screen + SLOP, true, tag .. " stays inside the screen")
        else
            T.eq(math.abs(frame:GetWidth() - 840) <= SLOP, true, tag .. " uses the history width")
        end
        T.eq(math.abs(frame:GetHeight() - expectH) <= SLOP, true, tag .. " uses the history height")
        local longCount = string.format(merrit.KART.L.LH_COUNT_FORMAT, 16, 16)
        T.eq(frame.countBadge.text:GetText(), longCount, tag .. " counts every row")
        T.eq(frame.pageIndicator:IsShown(), true, tag .. " pages sixteen rows")
        local row = frame.rows and frame.rows[1]
        T.eq(row and row:IsShown(), true, tag .. " paints a row")
        if row and row:IsShown() then
            local icon = row.itemIcon or row.icon
            T.eq(row.dateText:GetRight() <= row.playerText:GetLeft() + SLOP, true,
                tag .. " keeps the date clear of the player")
            if content > 13 then
                T.eq(row.dateText:GetWidth() + SLOP >= row.dateText:GetUnboundedStringWidth(), true,
                    tag .. " does not shorten the date")
                T.eq(row.difficultyText:GetWidth() + SLOP >= row.difficultyText:GetUnboundedStringWidth(), true,
                    tag .. " does not shorten the difficulty")
                local bonus = frame.btnBonus
                T.eq(bonus:GetWidth() + SLOP >= bonus.text:GetUnboundedStringWidth(), true,
                    tag .. " sizes the bonus button to its label")
            end
            T.eq(icon:GetRight() <= row.itemText:GetLeft() + SLOP, true,
                tag .. " keeps the icon clear of the item")
            T.eq(row.deleteBtn:GetRight() <= row:GetRight() + SLOP, true,
                tag .. " keeps delete inside the row")
        end
        -- Two rows prove the stride. The rest repeat it, and the pair walk is what blows the budget.
        local shownRows = frame.rows or {}
        for i = 3, #shownRows do
            if shownRows[i] then shownRows[i]:Hide() end
        end
        local items = collect(frame)
        checkContain(frame, items, tag)
        checkGaps(items, tag)
        checkText(items, tag)
        checkButtons(items, tag)
        local expectEH = (metrics.headerH >= 40) and 400 or 360
        if content > 13 then
            -- A large font widens the dialog to its buttons, never past the screen.
            T.eq(dialog:GetWidth() + SLOP >= 540, true, tag .. " keeps at least the export width")
            T.eq(dialog:GetWidth() * (dialog:GetScale() or 1) <= _G.GetScreenWidth() + SLOP, true,
                tag .. " keeps the export dialog inside the screen")
        else
            T.eq(math.abs(dialog:GetWidth() - 540) <= SLOP, true, tag .. " uses the export width")
        end
        T.eq(math.abs(dialog:GetHeight() - expectEH) <= SLOP, true, tag .. " uses the export height")
        T.eq(dialog.btnMark:IsShown(), true, tag .. " shows mark")
        T.eq(dialog.btnMark:IsEnabled(), true, tag .. " enables mark")
        items = collect(dialog)
        checkContain(dialog, items, tag .. " export")
        checkGaps(items, tag .. " export")
        checkText(items, tag .. " export")
        checkButtons(items, tag .. " export")

        local left, top = frame:GetLeft(), frame:GetTop()
        RaidSim.As(merrit, function() frame.minBtn:Click() end)
        KARTTEST.AdvanceTime(0)
        metrics = windows.Metrics()
        T.eq(math.abs(frame:GetLeft() - left) <= SLOP, true, tag .. " minimize keeps the left edge")
        T.eq(math.abs(frame:GetTop() - top) <= SLOP, true, tag .. " minimize keeps the top edge")
        T.eq(math.abs(frame:GetHeight() - metrics.headerH) <= SLOP, true, tag .. " minimize is the header")
        T.eq(math.abs(frame:GetWidth() - windows.MinWidth(frame, metrics)) <= SLOP, true,
            tag .. " minimize uses the bar width")
        T.eq(frame.filterCard:IsShown(), false, tag .. " minimize hides the filters")
        T.eq(frame.tableCard:IsShown(), false, tag .. " minimize hides the table")
        T.eq(frame.footer:IsShown(), false, tag .. " minimize hides the footer")
        T.eq(frame.countBadge.text:GetText(), "16/16", tag .. " minimize shortens the count")
        T.eq(merrit.env.KART_Settings.lcHistoryMin, true, tag .. " minimize saves the flag")
        T.eq(escapeHas("KART_LootHistoryFrame"), false, tag .. " minimize leaves escape")
        items = collect(frame)
        checkContain(frame, items, tag .. " min")
        checkGaps(items, tag .. " min")
        checkText(items, tag .. " min")
        checkButtons(items, tag .. " min")
        RaidSim.As(merrit, function() frame.minBtn:Click() end)
        KARTTEST.AdvanceTime(0)
        T.eq(merrit.env.KART_Settings.lcHistoryMin, false, tag .. " expand clears the flag")
        T.eq(escapeHas("KART_LootHistoryFrame"), true, tag .. " expand takes escape back")
        T.eq(math.abs(frame:GetLeft() - left) <= SLOP, true, tag .. " expand keeps the left edge")
        T.eq(math.abs(frame:GetTop() - top) <= SLOP, true, tag .. " expand keeps the top edge")
    end

    local histFonts = { { 11, 13 }, { 20, 20 } }
    local histScales = { 0.64, 1 }
    for s = 1, #histScales do
        KARTTEST.uiScale = histScales[s]
        for n = 1, #histFonts do
            layHistory(histFonts[n][1], histFonts[n][2])
            checkHistory(histScales[s], histFonts[n][2])
        end
    end

    KARTTEST.uiScale = 1
    layHistory(11, 13)
    local histFrame = merrit.KART.LH.historyWindow
    local histLeft, histTop = histFrame:GetLeft(), histFrame:GetTop()
    local histH13 = histFrame:GetHeight()
    layHistory(20, 20)
    T.eq(math.abs(histFrame:GetHeight() - 600) <= SLOP, true, "font 20 grows the history window")
    RaidSim.As(merrit, function() histFrame.minBtn:Click() end)
    KARTTEST.AdvanceTime(0)
    T.eq(math.abs(histFrame:GetLeft() - histLeft) <= SLOP, true, "a minimize keeps the history left")
    T.eq(math.abs(histFrame:GetTop() - histTop) <= SLOP, true, "a minimize keeps the history top")
    RaidSim.As(merrit, function() histFrame.minBtn:Click() end)
    KARTTEST.AdvanceTime(0)
    layHistory(11, 13)
    T.eq(math.abs(histFrame:GetHeight() - histH13) <= SLOP, true, "font 13 restores the history height")
    T.eq(math.abs(histFrame:GetLeft() - histLeft) <= SLOP, true,
        "the style round trip keeps the history left")
    T.eq(math.abs(histFrame:GetTop() - histTop) <= SLOP, true,
        "the style round trip keeps the history top")

    -- Max's client: menu font 11, content font 20. The table follows the
    -- content font, so every history and export control has to as well, and
    -- a bare Layout (the open and the style pass) must not leave the page
    -- label cut to "Seite 1 /…".
    local function captionsOf(frame, dialog)
        local list = {
            { "player", frame.btnPlayer }, { "reason", frame.btnReason },
            { "bonus", frame.btnBonus }, { "reset", frame.btnReset },
            { "prev", frame.prevPageBtn }, { "next", frame.nextPageBtn },
            { "export", frame.btnExport }, { "clear", frame.btnClear },
            { "new", dialog.btnNew }, { "all", dialog.btnAll },
            { "mark", dialog.btnMark }, { "close", dialog.btnClose },
        }
        local row = frame.rows and frame.rows[1]
        if row then list[#list + 1] = { "delete", row.deleteBtn, true } end
        return list
    end
    -- A loose line at a given content font, measured the way the stub
    -- measures every caption.
    local widthProbe
    local function textWidth(content, text)
        if not widthProbe then
            widthProbe = merrit.env.UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            widthProbe:Hide()
        end
        widthProbe:SetFont("Fonts\\FRIZQT__.TTF", content, "")
        widthProbe:SetText(text)
        return widthProbe:GetUnboundedStringWidth()
    end
    local function checkCaptions(content, tag)
        local frame = merrit.KART.LH.historyWindow
        local dialog = merrit.KART.LH.exportDialog
        local list = captionsOf(frame, dialog)
        for n = 1, #list do
            local name, btn, glyph = list[n][1], list[n][2], list[n][3]
            local text = btn and btn.text
            T.eq(text and text._fontSize, content, tag .. " " .. name .. " follows the content font")
            if text and btn:IsShown() then
                T.eq(btn:GetHeight() + SLOP >= text:GetStringHeight(), true,
                    tag .. " " .. name .. " is as tall as its caption")
                if not glyph then
                    T.eq(text:GetWidth() + SLOP >= text:GetUnboundedStringWidth(), true,
                        tag .. " " .. name .. " shows its whole caption")
                    T.eq(btn:GetWidth() + SLOP >= text:GetUnboundedStringWidth(), true,
                        tag .. " " .. name .. " is as wide as its caption")
                end
            end
        end
        local arrow = tonumber((frame.btnPlayer.text:GetText() or ""):match(":(%d+)|t"))
        T.eq(arrow ~= nil and arrow >= content, true, tag .. " sizes the menu arrow to the font")
        local row = frame.rows and frame.rows[1]
        local lineH = merrit.KART.LCWindows.Metrics().lineH
        if row and row:IsShown() then
            T.eq(row.deleteBtn:GetWidth() + SLOP >= row.deleteBtn.text:GetStringHeight(), true,
                tag .. " sizes delete to the font")
            -- The x glyph takes the line plus two pixels of air.
            T.eq(row.deleteBtn:GetWidth() + SLOP >= lineH + 2, true,
                tag .. " gives delete two pixels past the content line")
        end
        -- The scale box holds "150" at the content font plus its insets,
        -- never less than 44.
        local valueNeed = math.max(44, textWidth(content, "150") + 12)
        T.eq(frame.scaleSlider.valueText:GetWidth() + SLOP >= valueNeed, true,
            tag .. " sizes the scale box to 150 at the content font")
        local ind = frame.pageIndicator
        T.eq(ind:IsShown(), true, tag .. " shows the page label")
        T.eq(ind:GetWidth() + SLOP >= ind:GetUnboundedStringWidth(), true,
            tag .. " does not cut the page label")
        -- Two pixels of air, like the council badge: the client ellipsizes
        -- a box that is exactly the string width at a crooked scale.
        T.eq(ind:GetWidth() + SLOP >= math.ceil(ind:GetUnboundedStringWidth()) + 2, true,
            tag .. " gives the page label two pixels of air")
        local title = frame.scaleSlider.title
        T.eq(title:GetWidth() + SLOP >= math.ceil(title:GetUnboundedStringWidth()) + 2, true,
            tag .. " gives the scale caption two pixels of air")
        T.eq(frame.prevPageBtn:GetRight() <= ind:GetLeft() + SLOP, true,
            tag .. " keeps the page label right of prev")
        T.eq(ind:GetRight() <= frame.nextPageBtn:GetLeft() + SLOP, true,
            tag .. " keeps the page label left of next")
        T.eq(frame.nextPageBtn:GetRight() <= frame.btnExport:GetLeft() + SLOP, true,
            tag .. " keeps the pager clear of export")
        local value = frame.scaleSlider.valueText
        T.eq(frame.prevPageBtn:GetLeft() + SLOP >= value:GetRight(), true,
            tag .. " keeps the pager clear of the scale value")
    end
    KARTTEST.uiScale = 1
    layHistory(11, 20)
    checkCaptions(20, "history menu 11 content 20")
    do
        local frame = merrit.KART.LH.historyWindow
        local dialog = merrit.KART.LH.exportDialog
        local shownRows = frame.rows or {}
        for i = 3, #shownRows do
            if shownRows[i] then shownRows[i]:Hide() end
        end
        local tag = "history menu 11 content 20"
        local items = collect(frame)
        checkContain(frame, items, tag)
        checkGaps(items, tag)
        checkText(items, tag)
        checkButtons(items, tag)
        items = collect(dialog)
        checkContain(dialog, items, tag .. " export")
        checkGaps(items, tag .. " export")
        checkText(items, tag .. " export")
        checkButtons(items, tag .. " export")
    end
    -- The dialog laid out on "all" hides mark. A switch to "new" shows it
    -- again without a new layout, so the width already has to count it.
    do
        local lh = merrit.KART.LH
        local dialog = lh.exportDialog
        local mark, close = dialog.btnMark, dialog.btnClose
        local tag = "export laid out on all, then new"
        RaidSim.As(merrit, function()
            lh.SetExportMode("all")
            lh.Layout()
        end)
        T.eq(mark:IsShown(), false, tag .. " hides mark on all")
        RaidSim.As(merrit, function() lh.SetExportMode("new") end)
        local closeNeed = math.max(48, close.text:GetUnboundedStringWidth() + 16)
        local markNeed = math.max(48, mark.text:GetUnboundedStringWidth() + 16)
        T.eq(closeNeed + 8 + markNeed + 24 > 540, true, tag .. " needs more than the export width")
        T.eq(mark:IsShown(), true, tag .. " shows mark")
        T.eq(mark.text:GetWidth() + SLOP >= mark.text:GetUnboundedStringWidth(), true,
            tag .. " shows the whole mark caption")
        T.eq(mark:GetLeft() >= dialog:GetLeft() + 12 - SLOP, true, tag .. " keeps mark inside the dialog")
        RaidSim.As(merrit, function() lh.Layout() end)
    end
    -- A narrow screen leaves only room for "1/2". The open and the style
    -- pass end on Layout with no Refresh after it, so that Layout has to fit
    -- the label itself, and a wide screen afterwards has to show it whole.
    do
        local frame = merrit.KART.LH.historyWindow
        local ind = frame.pageIndicator
        local prevScreen = _G.GetScreenWidth
        _G.GetScreenWidth = function() return 640 end
        layHistory(11, 20)
        _G.GetScreenWidth = prevScreen
        local tag = "history content 20 narrow screen"
        T.eq(ind:GetText(), "1/2", tag .. " shortens the page label")
        T.eq(ind:GetWidth() + SLOP >= ind:GetUnboundedStringWidth(), true,
            tag .. " does not cut the short page label")
        T.eq(frame.nextPageBtn:GetRight() <= frame.btnExport:GetLeft() + SLOP, true,
            tag .. " keeps the pager clear of export")
        -- The scale caption gives only what the short label still misses:
        -- the cluster then fills the gap between the scale box and export.
        local cluster = frame.nextPageBtn:GetRight() - frame.prevPageBtn:GetLeft()
        local slack = frame.btnExport:GetLeft() - frame.scaleSlider.valueText:GetRight() - cluster
        T.eq(slack <= 2 * 8 + SLOP, true, tag .. " takes no more from the scale caption than it needs")
        -- The first pass keeps its floors: 64 for the page label, 96 for export.
        T.eq(frame._lcPageCap >= 64, true, tag .. " keeps the page label reserve at 64")
        local base = frame._lcPageBase or {}
        T.eq((base.export or 0) + SLOP >= 96, true, tag .. " keeps export at 96 in the first pass")
        layHistory(11, 20)
        local full = string.format(merrit.KART.L.LH_PAGE_INDICATOR, 1, 2)
        T.eq(ind:GetText(), full, "history content 20 wide screen shows the whole page label again")
        T.eq(ind:GetWidth() + SLOP >= ind:GetUnboundedStringWidth(), true,
            "history content 20 wide screen does not cut the page label")
    end
    -- Menu 20, content 12: the controls take the content line, not the
    -- menu-font button height LCWindows.Metrics derives.
    local function checkContentHeights(tag)
        local frame = merrit.KART.LH.historyWindow
        local dialog = merrit.KART.LH.exportDialog
        local lineH = merrit.KART.LCWindows.Metrics().lineH
        local want = math.max(24, lineH + 10)
        local list = {
            frame.btnPlayer, frame.btnReason, frame.btnBonus, frame.btnReset,
            frame.prevPageBtn, frame.nextPageBtn, frame.btnExport, frame.btnClear,
            dialog.btnNew, dialog.btnAll, dialog.btnMark, dialog.btnClose,
        }
        for n = 1, #list do
            T.eq(math.abs(list[n]:GetHeight() - want) <= SLOP, true,
                tag .. " button " .. n .. " takes the content height")
        end
        T.eq(math.abs(frame.footer:GetHeight() - math.max(40, want + 16)) <= SLOP, true,
            tag .. " footer takes the content height")
        return lineH
    end
    layHistory(20, 12)
    checkCaptions(12, "history menu 20 content 12")
    checkContentHeights("history menu 20 content 12")
    -- Content 12 hides the constants behind the floors 24 and 40. Content
    -- 20 is above both floors, content 10 is below them.
    layHistory(11, 20)
    T.eq(checkContentHeights("history menu 11 content 20") + 10 > 24, true,
        "history content 20 is above the button floor")
    layHistory(11, 10)
    T.eq(checkContentHeights("history menu 11 content 10") + 10 < 24, true,
        "history content 10 is below the button floor")
    layHistory(11, 12)
    checkCaptions(12, "history back to content 12")
    do
        local frame = merrit.KART.LH.historyWindow
        local full = string.format(merrit.KART.L.LH_PAGE_INDICATOR, 1, 2)
        T.eq(frame.pageIndicator:GetText(), full, "content 12 shows the whole page label again")
    end
    -- ExportWidth past mark: long tabs widen the dialog, a screen narrower
    -- than 540 keeps 540, and a wide need stops at the screen.
    do
        local lh = merrit.KART.LH
        local dialog = lh.exportDialog
        local pack = merrit.KART.L
        local tabNew, tabAll, markLabel = pack.LH_EXPORT_TAB_NEW, pack.LH_EXPORT_TAB_ALL, pack.LH_EXPORT_MARK
        local prevScreen = _G.GetScreenWidth
        local function need(btn)
            return math.max(48, btn.text:GetUnboundedStringWidth() + 16)
        end
        pack.LH_EXPORT_TAB_NEW = "Neue nicht exportierte Awards (%d)"
        pack.LH_EXPORT_TAB_ALL = "Alle gefilterten Awards dieser Liste (%d)"
        RaidSim.As(merrit, function() lh.RefreshExportDialog() end)
        layHistory(11, 20)
        local tabsNeed = need(dialog.btnNew) + 8 + need(dialog.btnAll) + 24
        local footNeed = need(dialog.btnClose) + 8 + need(dialog.btnMark) + 24
        T.eq(tabsNeed > footNeed and tabsNeed < _G.GetScreenWidth(), true,
            "long export tabs need more than the footer and fit the screen")
        T.eq(dialog:GetWidth() + SLOP >= tabsNeed, true, "long export tabs widen the dialog")
        for _, tab in ipairs({ dialog.btnNew, dialog.btnAll }) do
            T.eq(tab:GetWidth() + SLOP >= need(tab), true, "a long export tab keeps its whole caption")
        end
        T.eq(dialog.btnAll:GetRight() <= dialog:GetRight() - 12 + SLOP, true, "long export tabs stay inside the dialog")
        pack.LH_EXPORT_TAB_NEW, pack.LH_EXPORT_TAB_ALL = tabNew, tabAll
        RaidSim.As(merrit, function() lh.RefreshExportDialog() end)

        _G.GetScreenWidth = function() return 480 end
        layHistory(11, 20)
        _G.GetScreenWidth = prevScreen
        T.eq(need(dialog.btnClose) + 8 + need(dialog.btnMark) + 24 > 540, true,
            "the export footer at content 20 needs more than 540")
        T.eq(math.abs(dialog:GetWidth() - 540) <= SLOP, true, "a 480 screen keeps the export width")

        pack.LH_EXPORT_MARK = "Alle diese Eintraege als exportiert markieren (%d)"
        RaidSim.As(merrit, function() lh.RefreshExportDialog() end)
        _G.GetScreenWidth = function() return 700 end
        layHistory(11, 20)
        _G.GetScreenWidth = prevScreen
        T.eq(need(dialog.btnClose) + 8 + need(dialog.btnMark) + 24 > 700, true,
            "the long mark caption needs more than a 700 screen")
        T.eq(dialog:GetWidth() <= 700 + SLOP, true, "a 700 screen caps the export width")
        pack.LH_EXPORT_MARK = markLabel
        RaidSim.As(merrit, function() lh.RefreshExportDialog() end)
    end
    -- A footer wider than the columns and the filters widens the window. Its
    -- need counts the scale track at its floor, the gaps, and the edges, so
    -- the track sits at 72 and the two-digit page label keeps its room.
    do
        local lh = merrit.KART.LH
        local frame = lh.historyWindow
        local pack = merrit.KART.L
        local exportLabel, clearLabel = pack.LH_BTN_EXPORT_JSON, pack.LH_BTN_CLEAR
        local prevScreen = _G.GetScreenWidth
        local rows = {}
        for i = 1, 40 do
            rows[i] = {
                id = "foot-" .. i, epoch = 1, time = 1787097600 + i,
                item = "Sword", winner = "Ann", reason = "Need", exported = true,
            }
        end
        merrit.env.KART_LootHistory = rows
        lh._lastFilterSig = nil
        lh.currentPage = 1
        pack.LH_BTN_EXPORT_JSON = "JSON exportieren fuer WoWUtils"
        pack.LH_BTN_CLEAR = "Den ganzen Verlauf leeren"
        RaidSim.As(merrit, function() merrit.KART.UI:ApplyLocaleRefreshers() end)
        _G.GetScreenWidth = function() return 2000 end
        layHistory(11, 20)
        _G.GetScreenWidth = prevScreen
        local tag = "history footer wider than the columns"
        checkCaptions(20, tag)
        T.eq(math.abs(frame.scaleSlider:GetWidth() - 72) <= SLOP, true, tag .. " keeps the scale track at 72")
        local reserve = math.max(96, math.ceil(textWidth(20, string.format(pack.LH_PAGE_INDICATOR, 88, 88))) + 2)
        local room = frame.btnExport:GetLeft() - 8 - (frame.scaleSlider.valueText:GetRight() + 8)
        T.eq(room + SLOP >= 28 + 6 + reserve + 6 + 28, true, tag .. " keeps room for a two-digit page label")
        pack.LH_BTN_EXPORT_JSON, pack.LH_BTN_CLEAR = exportLabel, clearLabel
        RaidSim.As(merrit, function() merrit.KART.UI:ApplyLocaleRefreshers() end)
        merrit.env.KART_LootHistory = histRows
        lh._lastFilterSig = nil
        lh.currentPage = 1
    end
    -- A screen too narrow for the short label even after the track and the
    -- footer buttons gave up: the scale caption gives all it has, down to a
    -- pixel, also when it is a short one.
    do
        local frame = merrit.KART.LH.historyWindow
        local title = frame.scaleSlider.title
        local caption = title:GetText()
        local prevScreen = _G.GetScreenWidth
        _G.GetScreenWidth = function() return 400 end
        layHistory(11, 20)
        _G.GetScreenWidth = prevScreen
        T.eq(title:GetWidth() <= 1 + SLOP, true, "a 400 screen takes the whole scale caption")
        title:SetText("S")
        _G.GetScreenWidth = function() return 400 end
        layHistory(11, 20)
        _G.GetScreenWidth = prevScreen
        T.eq(title:GetWidth() <= 1 + SLOP, true, "a 400 screen takes a one-letter scale caption too")
        title:SetText(caption)
        layHistory(11, 20)
    end
    layHistory(11, 13)

    local function historyRows(n, exported)
        local rows = {}
        for i = 1, n do
            rows[i] = {
                id = "fix-" .. i, epoch = 1, time = 1787097600 + i,
                item = "Sword " .. i, winner = "Ann", reason = "Need",
                exported = exported,
            }
        end
        return rows
    end

    local function checkHistoryFixes()
        local frame = merrit.KART.LH.historyWindow
        local dialog = merrit.KART.LH.exportDialog
        local windows = merrit.KART.LCWindows
        local lh = merrit.KART.LH
        local settings = merrit.env.KART_Settings
        local row = frame.rows and frame.rows[1]
        T.eq(row and row.itemIcon and row.itemIcon:IsMouseEnabled(), false,
            "the item icon does not take the mouse")

        local itemApi = merrit.env.C_Item
        local prevColor = itemApi.GetItemQualityColor
        local prevItem = KARTTEST.items[4242]
        KARTTEST.items[4242] = { id = 4242, name = "Klinge", quality = 4, cached = true }
        itemApi.GetItemQualityColor = function(q)
            if q == 4 then return 0.64, 0.21, 0.93, 1 end
            return 1, 1, 1, 1
        end
        RaidSim.As(merrit, function() lh.Refresh() end)
        local borderR, borderG, borderB = row.itemIcon:GetBackdropBorderColor()
        local iconLink = row.itemIcon.link
        itemApi.GetItemQualityColor = prevColor
        KARTTEST.items[4242] = prevItem
        T.eq(math.abs(borderR - 0.64) < 0.001 and math.abs(borderG - 0.21) < 0.001
            and math.abs(borderB - 0.93) < 0.001, true,
            "the item icon border follows the link quality")
        T.eq(iconLink, row.itemLink, "the item icon keeps the link")

        local accentR, accentG, accentB = merrit.KART.UI:AccentColor()
        local exportR, exportG, exportB = frame.btnExport:GetBackdropBorderColor()
        T.eq(math.abs(exportR - accentR) < 0.001 and math.abs(exportG - accentG) < 0.001
            and math.abs(exportB - accentB) < 0.001, true,
            "the export button takes the accent while rows are unexported")

        T.eq(frame.btnReset:IsEnabled(), false, "an idle history disables reset")
        frame._playerLabel = "ZZZ-Player"
        lh.filters.player = "zzz"
        RaidSim.As(merrit, function() lh.Refresh() end)
        T.eq(frame.btnReset:IsEnabled(), true, "a player filter enables reset")
        frame:Show()
        if windows.Minimized(frame) then windows.SetMinimized(frame, false) end
        frame.btnReset:Click()
        local allPlayers = merrit.KART.L.LH_FILTER_ALL_PLAYERS
        local playerLabel = frame.btnPlayer.text:GetText() or ""
        T.eq(playerLabel:find(allPlayers, 1, true) ~= nil, true,
            "reset restores the player filter label")

        local savedPos = settings.lcHistoryWindowPos
        settings.lcHistoryWindowPos = { x = 12, y = 34 }
        settings.lcHistoryScale = 140
        settings.lcHistoryMin = true
        frame:Show()
        RaidSim.As(merrit, function()
            windows.SetMinimized(frame, true)
            frame.close:Click()
        end)
        T.eq(frame:IsShown(), false, "close on the bar hides the history")
        T.eq(settings.lcHistoryMin, true, "close on the bar keeps the history flag")
        frame:Show()
        -- The stub answers Slider:GetValue with the frame. A number installed
        -- here is what makes SetValue run, and removing that call fails this.
        local slider = frame.scaleSlider
        local setValue
        local prevGet, prevSet = slider.GetValue, slider.SetValue
        function slider:GetValue() return 150 end
        function slider:SetValue(value) setValue = value end
        RaidSim.As(merrit, function()
            merrit.env.SlashCmdList.KART("council resetpos")
        end)
        slider.GetValue, slider.SetValue = prevGet, prevSet
        T.eq(setValue, 100, "resetpos sets the history slider")
        -- OnShow writes GetValue into the box. This stub still answers 150,
        -- so the box text is covered below, where the thumb is already 100.
        slider.valueText:SetText("127")
        function slider:GetValue() return 100 end
        settings.lcHistoryScale = 100
        frame:Show()
        RaidSim.As(merrit, function()
            merrit.env.SlashCmdList.KART("council resetpos")
        end)
        slider.GetValue, slider.SetValue = prevGet, prevSet
        T.eq(slider.valueText:GetText(), "100",
            "resetpos writes the scale box when the thumb is already there")
        T.eq(frame:IsShown(), true, "resetpos leaves the open history open")
        T.eq(frame.minBtn.text:GetText(), "–", "resetpos shows the minimize glyph")
        T.eq(frame.minBtn.tooltipText, "Minimieren", "resetpos says minimize")
        T.is_nil(settings.lcHistoryWindowPos, "resetpos clears the history point")
        T.eq(settings.lcHistoryScale, 100, "resetpos restores the history scale")
        T.eq(settings.lcHistoryMin, false, "resetpos clears the history flag")
        settings.lcHistoryWindowPos = savedPos

        local pack = merrit.KART.L
        local hint, exportLabel, clearLabel = pack.LH_EXPORT_HINT, pack.LH_BTN_EXPORT_JSON, pack.LH_BTN_CLEAR
        pack.LH_EXPORT_HINT = "HINT-PROBE"
        pack.LH_BTN_EXPORT_JSON = "EXPORT-PROBE"
        pack.LH_BTN_CLEAR = "CLEAR-PROBE"
        RaidSim.As(merrit, function() merrit.KART.UI:ApplyLocaleRefreshers() end)
        T.eq(dialog.hint:GetText(), "HINT-PROBE", "the export hint follows the locale")
        T.eq(frame.btnExport.text:GetText(), "EXPORT-PROBE", "the export button follows the locale")
        T.eq(frame.btnClear.text:GetText(), "CLEAR-PROBE", "the clear button follows the locale")
        RaidSim.As(merrit, function()
            KARTTEST.Click(frame.btnClear)
            T.eq(merrit.env.StaticPopupDialogs["KART_LH_CLEAR_CONFIRM"].text, merrit.KART.LH.ClearQuestion(),
                "the clear button asks the question of the active path")
        end)
        pack.LH_EXPORT_HINT, pack.LH_BTN_EXPORT_JSON, pack.LH_BTN_CLEAR = hint, exportLabel, clearLabel
        RaidSim.As(merrit, function() merrit.KART.UI:ApplyLocaleRefreshers() end)

        merrit.env.KART_LootHistory = {}
        lh.filters.player, lh.filters.playerIds, lh.filters.reason = nil, nil, nil
        lh.filters.search, lh.filters.hideBonus = "", false
        lh._lastFilterSig = nil
        frame.pageIndicator:SetText("")
        RaidSim.As(merrit, function() lh.Layout() end)
        local narrow = frame.pageIndicator:GetWidth()
        merrit.env.KART_LootHistory = historyRows(500, true)
        lh._lastFilterSig = nil
        RaidSim.As(merrit, function() lh.Refresh() end)
        local ind = frame.pageIndicator
        T.eq(narrow <= 1.5, true, "an empty history fits the page box to a pixel")
        T.eq(ind:IsShown(), true, "five hundred rows show the page indicator")
        T.eq(ind:GetStringWidth() > 1, true, "the page label has a width")
        T.eq(ind:GetWidth() + 0.01 >= ind:GetStringWidth(), true,
            "refresh refits the page indicator")

        merrit.env.KART_LootHistory = historyRows(300, true)
        lh._lastFilterSig = nil
        RaidSim.As(merrit, function()
            lh.ShowExportDialog()
            lh.SetExportMode("all")
        end)
        local scroll = dialog.scrollFrame
        T.eq(scroll.track:IsShown(), true, "three hundred rows show the export track")
        T.eq(scroll:GetVerticalScrollRange() > 0, true, "the export wheel has somewhere to go")
        T.eq(dialog.editBox:GetHighlightText(), dialog.editBox:GetText(),
            "ctrl+c selects the whole export")
        local edit = dialog.editBox
        local fontPath, fontSize = edit:GetFont()
        local function exportBlock(size)
            edit:SetFont(fontPath or "Fonts\\FRIZQT__.TTF", size, "")
            RaidSim.As(merrit, function() lh.SetExportMode("all") end)
            return edit:GetHeight()
        end
        local h13 = exportBlock(13)
        local view = scroll:GetHeight()
        T.eq(scroll:GetVerticalScrollRange() + 0.01 >= h13 - view, true,
            "font 13 reaches the end of the export")
        local h20 = exportBlock(20)
        T.eq(h20 > h13 * 1.8, true, "font 20 makes the export clearly taller")
        T.eq(scroll:GetVerticalScrollRange() + 0.01 >= h20 - view, true,
            "font 20 reaches the end of the export")
        local json = edit:GetText()
        local probe
        local kids = { merrit.env.UIParent:GetChildren() }
        for i = 1, #kids do
            local child = kids[i]
            if child.GetObjectType and child:GetObjectType() == "FontString"
                and child.GetText and child:GetText() == json then
                probe = child
            end
        end
        T.truthy(probe, "the export measure string holds the json")
        local prevHeight, prevWidth = probe.GetStringHeight, probe.SetWidth
        local widthSeen
        local measuredBlock = 8000
        function probe:SetWidth(w)
            widthSeen = w
            return prevWidth(self, w)
        end
        function probe:GetStringHeight()
            if type(widthSeen) ~= "number" or widthSeen < 40 then return 15 end
            return measuredBlock
        end
        probe:SetWordWrap(false)
        probe:SetNonSpaceWrap(false)
        widthSeen = nil
        RaidSim.As(merrit, function() lh.SetExportMode("new") end)
        T.eq(probe:GetWordWrap(), true, "the measure string wraps on spaces")
        T.eq(probe:GetNonSpaceWrap(), true, "the measure string wraps long tokens")
        T.eq(type(widthSeen) == "number" and widthSeen >= 40, true,
            "the measure string takes the text width")
        T.eq(edit:GetHeight() >= measuredBlock, true, "the export keeps the measured block")
        probe.GetStringHeight, probe.SetWidth = prevHeight, prevWidth
        edit:SetFont(fontPath or "Fonts\\FRIZQT__.TTF", fontSize or 13, "")
        dialog:Hide()
        merrit.env.KART_LootHistory = histRows
        lh._lastFilterSig = nil

        local function checkHistoryPageClear(scale)
            local tag = string.format("history page scale %s", tostring(scale))
            KARTTEST.uiScale = scale
            RaidSim.As(merrit, function()
                merrit.KART.UI:ApplyStyle({
                    font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
                })
                merrit.env.KART_LootHistory = historyRows(500, true)
                lh.filters.player, lh.filters.playerIds, lh.filters.reason = nil, nil, nil
                lh.filters.search, lh.filters.hideBonus = "", false
                lh._lastFilterSig = nil
                lh.currentPage = 1
                if windows.Minimized(frame) then windows.SetMinimized(frame, false) end
                frame:Show()
                lh.Layout()
                lh.currentPage = 10
                lh.Refresh()
            end)
            local pageLabel = frame.pageIndicator
            local text = pageLabel:GetText() or ""
            local page = tonumber(text:match("(%d+)"))
            local pages = tonumber(text:match("(%d+)%s*$"))
            local longForm = string.format(merrit.KART.L.LH_PAGE_INDICATOR, page or 0, pages or 0)
            local shortForm = string.format("%d/%d", page or 0, pages or 0)
            T.eq(page ~= nil and page >= 10, true, tag .. " is on page 10 or later")
            T.eq(text == longForm or text == shortForm, true,
                tag .. " uses the long page label or the short one")
            T.eq(pageLabel:GetWidth() + SLOP >= pageLabel:GetUnboundedStringWidth(), true,
                tag .. " page label is measured past its box")
            local value = frame.scaleSlider and frame.scaleSlider.valueText
            local prev = frame.prevPageBtn
            T.eq(value and prev and prev:GetLeft() + SLOP >= value:GetRight(), true,
                tag .. " keeps the page label clear of the scale")
            local nxt, exportBtn = frame.nextPageBtn, frame.btnExport
            T.eq(nxt and exportBtn and nxt:GetRight() <= exportBtn:GetLeft() + SLOP, true,
                tag .. " keeps the page label clear of export")
        end
        checkHistoryPageClear(0.64)
        checkHistoryPageClear(1)
        KARTTEST.uiScale = 1

        -- A screen that ends just right of the window makes the long page
        -- label miss, and the short one miss too, until the scale track gives
        -- up width. GetScreenWidth is UIParent.lua. The stub is only for this
        -- layout.
        local function checkHistoryPageTight()
            local tag = "history page on a narrow screen"
            local prevScreen = _G.GetScreenWidth
            _G.GetScreenWidth = function() return 640 end
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", UIParent, "CENTER", -420, 280)
            RaidSim.As(merrit, function()
                merrit.env.KART_LootHistory = historyRows(500, true)
                lh.filters.player, lh.filters.playerIds, lh.filters.reason = nil, nil, nil
                lh.filters.search, lh.filters.hideBonus = "", false
                lh._lastFilterSig = nil
                lh.currentPage = 1
                if windows.Minimized(frame) then windows.SetMinimized(frame, false) end
                frame:Show()
                lh.Layout()
                lh.currentPage = 10
                lh.Refresh()
            end)
            _G.GetScreenWidth = prevScreen
            local pageLabel = frame.pageIndicator
            local text = pageLabel:GetText() or ""
            local page = tonumber(text:match("(%d+)"))
            local pages = tonumber(text:match("(%d+)%s*$"))
            local shortForm = string.format("%d/%d", page or 0, pages or 0)
            T.eq(text, shortForm, tag .. " uses the short page label")
            T.eq(pageLabel:GetWidth() + SLOP >= pageLabel:GetUnboundedStringWidth(), true,
                tag .. " keeps the short label's full width")
            local value = frame.scaleSlider and frame.scaleSlider.valueText
            local prevBtn = frame.prevPageBtn
            T.eq(value and prevBtn and prevBtn:GetLeft() + SLOP >= value:GetRight(), true,
                tag .. " keeps the page label clear of the scale")
            local nxt, exportBtn = frame.nextPageBtn, frame.btnExport
            T.eq(nxt and exportBtn and nxt:GetRight() <= exportBtn:GetLeft() + SLOP, true,
                tag .. " keeps the page label clear of export")
            T.eq(frame.scaleSlider:GetWidth() < 72, true,
                tag .. " gives the scale track to the page label")
            -- A refresh starts from the footer's own widths, not from the
            -- last narrowing. At 920 the short label of page 10 takes part
            -- of the scale track. The same page twice takes the same part,
            -- and the shorter label of page 1 gives some of it back.
            _G.GetScreenWidth = function() return 920 end
            RaidSim.As(merrit, function()
                lh.currentPage = 1
                lh.Layout()
                lh.currentPage = 10
                lh.Refresh()
            end)
            local baseW = frame._lcPageBase and frame._lcPageBase.slider or 72
            local narrowW = frame.scaleSlider:GetWidth()
            local narrowExport = exportBtn:GetWidth()
            local narrowPrev = prevBtn:GetLeft()
            T.eq(narrowW > 1 and narrowW < baseW, true, tag .. " takes part of the scale track")
            RaidSim.As(merrit, function() lh.Refresh() end)
            T.eq(math.abs(frame.scaleSlider:GetWidth() - narrowW) < 0.01, true,
                tag .. " narrows the scale the same amount twice")
            T.eq(math.abs(exportBtn:GetWidth() - narrowExport) < 0.01, true,
                tag .. " narrows export the same amount twice")
            T.eq(math.abs(prevBtn:GetLeft() - narrowPrev) < 0.01, true,
                tag .. " keeps the page cluster where it was")
            RaidSim.As(merrit, function()
                lh.currentPage = 1
                lh.Refresh()
            end)
            _G.GetScreenWidth = prevScreen
            T.eq(pageLabel:GetText(), string.format("1/%d", pages or 0),
                tag .. " shows the first page short")
            T.eq(frame.scaleSlider:GetWidth() > narrowW, true,
                tag .. " gives the scale track back for a shorter label")
            -- One page hides the label. A refresh down to it gives the
            -- footer its own widths back.
            local base = frame._lcPageBase or {}
            _G.GetScreenWidth = function() return 920 end
            RaidSim.As(merrit, function()
                lh.currentPage = 10
                lh.Refresh()
                merrit.env.KART_LootHistory = historyRows(3, true)
                lh.Refresh()
            end)
            _G.GetScreenWidth = prevScreen
            T.eq(pageLabel:IsShown(), false, tag .. " hides the label on one page")
            T.eq(math.abs(frame.scaleSlider:GetWidth() - (base.slider or -1)) < 0.01, true,
                tag .. " gives one page the whole scale track")
            T.eq(math.abs(exportBtn:GetWidth() - (base.export or -1)) < 0.01, true,
                tag .. " gives one page the whole export button")
            T.eq(math.abs(frame.btnClear:GetWidth() - (base.clear or -1)) < 0.01, true,
                tag .. " gives one page the whole clear button")
        end
        checkHistoryPageTight()
        -- The plan is taken while the window shows only "Normal". A later
        -- filter, reset, award, delete, or open has to measure again. Date
        -- and difficulty never shrink, so a too-narrow box is a stale plan.
        local function columnFits(fs, label)
            T.truthy(fs, label .. " has a cell")
            if not fs then return end
            T.eq(fs:GetWidth() + SLOP >= fs:GetUnboundedStringWidth(), true, label)
        end
        local function showPlan()
            if windows.Minimized(frame) then windows.SetMinimized(frame, false) end
            frame:Show()
        end
        local function seedPlan(rows)
            merrit.env.KART_LootHistory = rows
            lh.filters.player, lh.filters.playerIds, lh.filters.reason = nil, nil, nil
            lh.filters.search, lh.filters.hideBonus = "", false
            lh._lastFilterSig = nil
            frame._playerLabel, frame._reasonLabel = nil, nil
        end
        local planShort = {
            id = "plan-short", epoch = 1, time = 1787097600,
            item = "Sword", winner = "Ann", reason = "Need",
            difficulty = "Normal", exported = true,
        }
        local planMythic = {
            id = "plan-mythic", epoch = 1, time = 1787097700,
            item = "Axe", winner = "Bob", reason = "Need",
            difficulty = "Mythisch", exported = true,
        }
        local planName = {
            id = "plan-name", epoch = 1, time = 1787097800,
            item = "Mace", winner = "Durchgehaltenvonlangerhand", reason = "Need",
            difficulty = "Normal", exported = true,
        }
        RaidSim.As(merrit, function()
            merrit.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
            })
            seedPlan({ planShort, planMythic })
            lh.filters.player = "Ann"
            lh.filters.playerIds = { Ann = true }
            frame._playerLabel = "Ann"
            showPlan()
            lh.Layout()
            frame.btnPlayer:Click()
            T.eq(KARTTEST.ClickMenu("Bob"), true, "the player filter lists the mythic winner")
        end)
        columnFits(frame.rows and frame.rows[1] and frame.rows[1].difficultyText,
            "a player filter keeps the mythic difficulty whole")

        RaidSim.As(merrit, function()
            seedPlan({ planShort, planMythic })
            lh.filters.player = "Ann"
            lh.filters.playerIds = { Ann = true }
            frame._playerLabel = "Ann"
            showPlan()
            lh.Layout()
            frame.btnReset:Click()
        end)
        columnFits(frame.rows and frame.rows[1] and frame.rows[1].difficultyText,
            "reset keeps the mythic difficulty whole")

        -- A reason or a name with a pipe is text on the filter buttons and in
        -- the menus, the same way the row cell escapes it.
        local pipeReason = "|T134400:0|t Need"
        local pipeRow = {
            id = "plan-pipe", epoch = 1, time = 1787097650, item = "Pipe Blade",
            winner = "Pi|pe", reason = pipeReason, difficulty = "Normal", exported = true,
        }
        local reasonLabels, playerLabels
        RaidSim.As(merrit, function()
            seedPlan({ planShort, pipeRow })
            showPlan()
            lh.Layout()
            frame.btnReason:Click()
            reasonLabels = table.concat(KARTTEST.MenuLabels(), "\n")
            T.eq(KARTTEST.ClickMenu(pipeReason:gsub("|", "||")), true,
                "the reason menu lists the escaped reason")
            frame.btnPlayer:Click()
            playerLabels = table.concat(KARTTEST.MenuLabels(), "\n")
            T.eq(KARTTEST.ClickMenu("Pi||pe"), true, "the player menu lists the escaped name")
        end)
        T.eq(reasonLabels:find(pipeReason, 1, true), nil, "the reason menu has no raw texture escape")
        T.eq((playerLabels:gsub("||", "")):find("|", 1, true), nil,
            "the player menu has no single pipe")
        T.eq(lh.filters.reason, pipeReason, "the reason filter keeps the raw value")
        local reasonCaption = frame.btnReason.text:GetText() or ""
        local playerCaption = frame.btnPlayer.text:GetText() or ""
        T.eq(reasonCaption:sub(1, #pipeReason + 2), (pipeReason:gsub("|", "||")),
            "the reason button shows the escaped reason")
        T.eq(playerCaption:sub(1, 6), "Pi||pe", "the player button shows the escaped name")
        -- The column plan measures what the cell paints: the escaped text.
        -- A raw "|T...|t" would measure as a texture and cut the cell.
        RaidSim.As(merrit, function()
            frame.btnReset:Click()
            seedPlan({ pipeRow })
            showPlan()
            lh.Layout()
        end)
        local pipeCells = frame.rows and frame.rows[1]
        columnFits(pipeCells and pipeCells.reasonText, "the plan fits an escaped reason")
        columnFits(pipeCells and pipeCells.playerText, "the plan fits an escaped name")

        -- Export and clear measure their full caption. GetStringWidth stops
        -- at the box, so a button narrowed once would stay narrow after
        -- 13 -> 20 -> 13.
        local function footerAt(size)
            RaidSim.As(merrit, function()
                merrit.KART.UI:ApplyStyle({
                    font = "Fonts\\FRIZQT__.TTF", menuSize = size, contentSize = size,
                })
                lh.Layout()
            end)
            return frame.btnExport:GetWidth(), frame.btnClear:GetWidth()
        end
        local export13, clear13 = footerAt(13)
        local export20, clear20 = footerAt(20)
        T.eq(export20 > export13 + 1, true, "font 20 widens the export button")
        T.eq(clear20 > clear13 + 1, true, "font 20 widens the clear button")
        frame.btnExport.text:SetWidth(4)
        frame.btnClear.text:SetWidth(4)
        local export20b, clear20b = footerAt(20)
        T.eq(math.abs(export20b - export20) < 0.01, true, "a narrowed export caption grows back at font 20")
        T.eq(math.abs(clear20b - clear20) < 0.01, true, "a narrowed clear caption grows back at font 20")
        local exportBack, clearBack = footerAt(13)
        T.eq(math.abs(exportBack - export13) < 0.01, true, "export is the font 13 width again")
        T.eq(math.abs(clearBack - clear13) < 0.01, true, "clear is the font 13 width again")
        footerAt(20)

        RaidSim.As(merrit, function()
            -- Older than time(), so the award paints on row 1.
            seedPlan({ {
                id = "plan-before", epoch = 1, time = 1,
                item = "Sword", winner = "Ann", reason = "Need",
                difficulty = "Normal", exported = true,
            } })
            showPlan()
            lh.Layout()
            local prevName = KARTTEST.instance.difficultyName
            local prevId = KARTTEST.instance.difficultyID
            KARTTEST.instance.difficultyName = "Mythisch"
            KARTTEST.instance.difficultyID = 16
            lh.OnAwardSuccess(9, "Ann", nil, "item:9", "Need")
            KARTTEST.AdvanceTime(0)
            KARTTEST.instance.difficultyName = prevName
            KARTTEST.instance.difficultyID = prevId
        end)
        columnFits(frame.rows and frame.rows[1] and frame.rows[1].difficultyText,
            "a mythic award keeps the difficulty whole")

        -- A bonus roll or auto-award arrives through RC's history event. It
        -- paints and replans like every other write.
        RaidSim.As(merrit, function()
            seedPlan({ {
                id = "plan-send-old", epoch = 1, time = 1,
                item = "Sword", winner = "Ann", reason = "Need",
                difficulty = "Normal", exported = true,
            } })
            showPlan()
            lh.Layout()
            lh.OnHistorySend({ lootWon = "item:77", response = "Bonus Loot" },
                "Durchgehalten", nil)
        end)
        local sendRow = frame.rows and frame.rows[1]
        T.eq(sendRow and sendRow.playerText:GetText(), "Durchgehalten",
            "a history event paints its row")
        columnFits(sendRow and sendRow.playerText, "a history event gives its name the width")

        -- Typing paints at once. The column plan waits for a quiet 0.25 s,
        -- one timer that restarts, and then runs once.
        local layoutCalls = 0
        local realLayout = lh.Layout
        lh.Layout = function(...)
            layoutCalls = layoutCalls + 1
            return realLayout(...)
        end
        local longName = "Durchgehaltenvonlangerhand"
        local function typeSearch(text)
            RaidSim.As(merrit, function()
                frame.searchBox:SetText(text)
                frame.searchBox:GetScript("OnTextChanged")(frame.searchBox)
            end)
        end
        RaidSim.As(merrit, function()
            seedPlan({
                { id = "plan-s1", epoch = 1, time = 2, item = "Sword", winner = "Ann",
                  reason = "Need", difficulty = "Normal", exported = true },
                { id = "plan-s2", epoch = 1, time = 1, item = "Helm", winner = longName,
                  reason = "Need", difficulty = "Normal", exported = true },
            })
            showPlan()
        end)
        typeSearch("ann")
        RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.3) end)
        layoutCalls = 0
        typeSearch("an")
        typeSearch("")
        T.eq(layoutCalls, 0, "typing does not lay the window out at once")
        T.eq(frame.countText:GetText() ~= nil and frame.rows[2] and frame.rows[2]:IsShown(), true,
            "clearing the search paints both rows at once")
        RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.1) end)
        typeSearch("")
        RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.2) end)
        T.eq(layoutCalls, 0, "a new key restarts the quiet time")
        RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.1) end)
        T.eq(layoutCalls, 1, "the quiet time lays the window out once")
        local longCell
        for i = 1, #(frame.rows or {}) do
            local r = frame.rows[i]
            if r:IsShown() and r.playerText:GetText() == longName then longCell = r.playerText end
        end
        columnFits(longCell, "a cleared search gives the long name its width again")
        local function headAt()
            local at = { frame:GetWidth() }
            for _, col in ipairs({ "date", "player", "item", "diff", "reason", "note" }) do
                at[#at + 1] = select(4, frame.tableHead["h" .. col]:GetPoint(1))
            end
            return table.concat(at, " ")
        end
        local allRows = headAt()
        for _, text in ipairs({ "ann", "nobody by that name" }) do
            typeSearch(text)
            RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.3) end)
            T.eq(headAt(), allRows, "the column heads stay put while searching for " .. text)
        end
        T.eq(frame.emptyLabel:IsShown() and frame.emptyLabel:GetText(), merrit.KART.L.LH_NO_MATCH,
            "a search without a hit says so")
        typeSearch("")
        RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.3) end)

        -- Ten catch-up batches in a row are one layout.
        local mayLog = lh.SenderMayLog
        lh.SenderMayLog = function() return true end
        layoutCalls = 0
        RaidSim.As(merrit, function()
            local _, epoch = lh.EnsureStore()
            for i = 1, 10 do
                local encoded = lh.EncodeRow({ id = "batch-" .. i, epoch = epoch, time = 100 + i,
                    item = "item:" .. i, winner = "Batch" .. i, reason = "Need" })
                lh.AcceptBatch(epoch .. lh.SEP .. "1" .. lh.SEP .. encoded, { sender = "Alric-TarrenMill" })
            end
        end)
        T.eq(layoutCalls, 0, "a batch does not lay the window out at once")
        RaidSim.As(merrit, function() KARTTEST.AdvanceTime(0.3) end)
        T.eq(layoutCalls, 1, "ten batches are one layout")
        lh.SenderMayLog = mayLog
        lh.Layout = realLayout

        RaidSim.As(merrit, function()
            seedPlan({ planShort })
            showPlan()
            lh.Layout()
            -- The long name lands after the plan. Forget refreshes a shown window.
            merrit.env.KART_LootHistory[#merrit.env.KART_LootHistory + 1] = planName
            lh.Forget("plan-absent")
        end)
        columnFits(frame.rows and frame.rows[1] and frame.rows[1].playerText,
            "a delete refreshes the plan for the name that remains")

        RaidSim.As(merrit, function()
            seedPlan({ planShort })
            showPlan()
            lh.Layout()
            frame:Hide()
            seedPlan({ planShort, planName })
            lh.Toggle()
        end)
        columnFits(frame.rows and frame.rows[1] and frame.rows[1].playerText,
            "opening the window gives a long name its width")

        -- Scale 127 multiplies a font-20 window that was planned at 100.
        -- The slider callback has to lay out again. PlaceHistory already
        -- applies the scale, so the callback must not loop back into it.
        -- GetLeft and GetWidth share the frame's own space. The on-screen
        -- right edge is both of them times the frame scale.
        local function historyScreenRight(box)
            local scale = box:GetScale() or 1
            return ((box:GetLeft() or 0) + (box:GetWidth() or 0)) * scale
        end
        local wideRows = {}
        for i = 1, 4 do
            wideRows[i] = {
                id = "wide-" .. i, epoch = 1, time = 1787097600 + i,
                item = "Klinge der langen deutschen Nacht die noch breiter wird",
                winner = "Durchgehaltenvonlangerhand", reason = "Durchgehalten",
                difficulty = "Mythisch",
                note = "Eine sehr lange Notiz die in die Spalte passen muss und noch mehr",
                exported = true,
            }
        end
        RaidSim.As(merrit, function()
            merrit.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
            })
            seedPlan(wideRows)
            settings.lcHistoryScale = 100
            showPlan()
            lh.Layout()
        end)
        T.eq(frame:GetWidth() > 900, true, "font 20 lays out a wide history window")
        local function fireScale(value, dragging)
            local bar = frame.scaleSlider
            bar.isDragging = dragging and true or false
            bar:GetScript("OnValueChanged")(bar, value)
        end
        local function releaseScale()
            local bar = frame.scaleSlider
            local hooks = bar:GetScriptHooks("OnMouseUp") or {}
            for i = 1, #hooks do hooks[i](bar) end
        end
        RaidSim.As(merrit, function()
            fireScale(127, false)
        end)
        local screen = _G.GetScreenWidth()
        T.eq(math.abs((frame:GetScale() or 1) - 1.27) < 0.001, true,
            "a slider change sets scale 127")
        T.eq(historyScreenRight(frame) <= screen + SLOP, true,
            "scale 127 keeps the history window on the screen")
        -- A child inherits the window's scale, so it shares the window's
        -- space. The footer sits on the window's left edge at any scale.
        T.eq(frame:GetLeft() > 1, true, "the scaled window is off the left edge")
        T.eq(math.abs(frame.footer:GetLeft() - frame:GetLeft()) < 0.01, true,
            "a child of the scaled window shares its left edge")

        RaidSim.As(merrit, function()
            settings.lcHistoryScale = 100
            lh.Layout()
            fireScale(127, true)
        end)
        T.eq(math.abs((frame:GetScale() or 1) - 1) < 0.001, true,
            "a drag does not apply the scale until mouse up")
        RaidSim.As(merrit, function() releaseScale() end)
        T.eq(math.abs((frame:GetScale() or 1) - 1.27) < 0.001, true,
            "mouse up applies scale 127")
        T.eq(historyScreenRight(frame) <= screen + SLOP, true,
            "mouse up keeps the scaled history window on the screen")

        RaidSim.As(merrit, function()
            merrit.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 13,
            })
        end)
        merrit.env.KART_LootHistory = histRows
        lh.filters.player, lh.filters.playerIds, lh.filters.reason = nil, nil, nil
        lh.filters.search, lh.filters.hideBonus = "", false
        lh._lastFilterSig = nil
        frame._playerLabel, frame._reasonLabel = nil, nil

        bramor.env.KART_Settings.lcHistoryMin = true
        local born
        RaidSim.As(bramor, function()
            born = bramor.KART.LH.CreateWindow()
        end)
        T.eq(born.minBtn.text:GetText(), "+", "a window born minimized shows plus")
        bramor.env.KART_Settings.lcHistoryMin = false
        RaidSim.As(bramor, function()
            bramor.KART.LCWindows.SetMinimized(born, false)
            born:Hide()
        end)
    end
    checkHistoryFixes()

    for i = 1, #histRows do histRows[i].exported = true end
    RaidSim.As(merrit, function()
        merrit.KART.LH.ShowExportDialog()
        local mark = merrit.KART.LH.exportDialog.btnMark
        T.eq(mark:IsShown(), true, "a finished export still shows mark")
        T.eq(mark:IsEnabled(), false, "a finished export disables mark")
        local frame = merrit.KART.LH.historyWindow
        frame:Show()
        merrit.KART.LCWindows.SetMinimized(frame, false)
        T.eq(merrit.env.KART_Settings.lcHistoryMin, false, "history is expanded before close")
        frame.close:Click()
        T.eq(frame:IsShown(), false, "close hides the history")
        T.eq(merrit.env.KART_Settings.lcHistoryMin, false, "close does not save minimize")
        merrit.KART.LH.exportDialog:Hide()
        frame:Hide()
    end)

    -- History beside the 3-card trade stand. The stand is already checked on
    -- its own. This walk runs only while that stand and the history window
    -- are both open, and only at the two edge scales.
    prepare(6, nil, true)
    local function checkHistoryOnTrade(scale, menu, content)
        local tag = string.format("history on three cards scale %s font %d", tostring(scale), content)
        KARTTEST.uiScale = scale
        layTrade(bramor, menu, content)
        RaidSim.As(bramor, function()
            local windows = bramor.KART.LCWindows
            local trade = bramor.KART.LCTrade
            local window = trade.Frame()
            local panel = bramor.KART.LCPanel
            bramor.KART.LCVote.Show()
            panel.Show()
            windows.PlaceDefault(bramor.KART.LCVote.Window())
            windows.PlaceDefault(panel.Window())
            windows.PlaceDefault(window)
            local lh = bramor.KART.LH
            if not lh.historyWindow then lh.CreateWindow() end
            local hist = lh.historyWindow
            if windows.Minimized(hist) then windows.SetMinimized(hist, false) end
            hist:Show()
            windows.Layout()
            local both = window:IsShown() and hist:IsShown()
            T.eq(trade.Cards(), 3, tag .. " keeps three cards")
            T.eq(both, true, tag .. " has the trade stand and the history open")
            if not both then return end
            local shownRows = hist.rows or {}
            for i = 3, #shownRows do
                if shownRows[i] then shownRows[i]:Hide() end
            end
            local items = collect(hist)
            checkContain(hist, items, tag)
            checkGaps(items, tag)
            checkText(items, tag)
            checkButtons(items, tag)
            hist:Hide()
        end)
    end
    checkHistoryOnTrade(0.64, 11, 13)
    checkHistoryOnTrade(0.64, 20, 20)
    checkHistoryOnTrade(1, 11, 13)
    checkHistoryOnTrade(1, 20, 20)

    merrit.env.KART_LootHistory = savedStore
    merrit.env.KART_Settings.kartCouncilActive = savedCouncil
    merrit.env.KART_Settings.lcHistoryScale = savedHistScale
    merrit.env.KART_Settings.lcHistoryMin = false
    histFilters.player, histFilters.playerIds, histFilters.reason = nil, nil, nil
    histFilters.search, histFilters.hideBonus = "", false
    KARTTEST.uiScale = 1

    -- Twelve winners at font 20 are taller than the screen, and twenty-one
    -- candidates fill the table. All four tracks have to move the grip.
    prepare(12, 21, "each")
    bramor.env.KART_Settings.lcTradePos = nil
    lay(alric, 20, 20)
    placePanel(alric)
    layTrade(bramor, 20, 20)
    RaidSim.As(alric, function()
        local windows = alric.KART.LCWindows
        windows.SetMinimized(alric.KART.LCVote.Window(), false)
        windows.SetMinimized(alric.KART.LCPanel.Window(), false)
        windows.Layout()
        alric.KART.LCPanel.Refresh()
    end)
    RaidSim.As(bramor, function()
        local windows = bramor.KART.LCWindows
        local frame = bramor.KART.LCTrade.Frame()
        windows.SetMinimized(frame, false)
        bramor.KART.LCTrade.Show()
        windows.Layout()
    end)
    local gripTag = "font 20 crowded"
    RaidSim.As(alric, function()
        local panel = alric.KART.LCPanel
        local window = panel.Window()
        local shown = 0
        for n = 1, #lastRaid do
            local row = panel.CandidateRow(lastRaid[n])
            if row and row:IsShown() then shown = shown + 1 end
        end
        T.eq(shown > 20, true, gripTag .. " lists more than twenty candidates")
        gripFollows(alric.KART.LCVote.Window().scroll, gripTag .. " vote", true)
        gripFollows(window.tableScroll, gripTag .. " candidates", true)
        gripFollows(window.dropScroll, gripTag .. " drops", true)
    end)
    RaidSim.As(bramor, function()
        local frame = bramor.KART.LCTrade.Frame()
        local scroll = frame.scroll
        local vh = UIParent:GetHeight()
        local body = scroll.child and scroll.child:GetHeight() or 0
        T.eq(math.abs(frame:GetHeight() - (vh - 32)) <= 1, true,
            gripTag .. " trade window stops at the screen")
        T.eq(body > vh, true, gripTag .. " trade content is taller than the screen")
        gripFollows(scroll, gripTag .. " trade", true)
    end)

    do
        -- A narrowed box must grow again. GetStringWidth stops at the box, so
        -- measuring with it keeps the line at the old width.
        local function cycle(windows, fs, label)
            fs:SetFont("Fonts\\FRIZQT__.TTF", 13, "")
            fs:SetWordWrap(false)
            fs:SetText("Council")
            fs:SetWidth(1)
            local w13 = windows.FitText(fs, 800, 16)
            fs:SetFont("Fonts\\FRIZQT__.TTF", 20, "")
            local w20 = windows.FitText(fs, 800, 16)
            T.eq(w20 > w13 + 1, true, label .. " font 20 widens a narrowed line")
            fs:SetFont("Fonts\\FRIZQT__.TTF", 13, "")
            fs:SetText("Council vote grows further")
            local wider = windows.FitText(fs, 800, 16)
            T.eq(wider > w13 + 1, true, label .. " a longer line widens the box again")
        end
        RaidSim.As(bramor, function()
            local windows = bramor.KART.LCWindows
            bramor.KART.LCVote.Show()
            bramor.KART.LCPanel.Show()
            bramor.KART.LCTrade.Show()
            local hist = bramor.KART.LH.historyWindow
            if not hist or not hist:IsShown() then bramor.KART.LH.Toggle() end
            hist = bramor.KART.LH.historyWindow
            local lines = {
                { fs = bramor.KART.LCVote.Window().title, label = "vote" },
                { fs = bramor.KART.LCPanel.Window().title, label = "panel" },
                { fs = bramor.KART.LCTrade.Frame().title, label = "trade" },
                { fs = hist.title, label = "history" },
            }
            for i = 1, #lines do
                cycle(windows, lines[i].fs, lines[i].label)
            end
            local state = bramor.KART.LC.State()
            if type(state) == "table" then state.test = true end
            local vote = bramor.KART.LCVote.Window()
            bramor.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 11, contentSize = 13,
            })
            vote.title:SetWidth(8)
            if vote.testTag then vote.testTag:SetWidth(8) end
            windows.Layout()
            local title = vote.title
            local full = title:GetUnboundedStringWidth()
            T.eq(title:GetText(), bramor.KART.L.LC_VOTE_TITLE,
                "the test-session title keeps its words at font 13")
            T.eq(title:GetWidth() + SLOP >= full, true,
                "the test-session title is not shortened when it fits at font 13")
            bramor.KART.UI:ApplyStyle({
                font = "Fonts\\FRIZQT__.TTF", menuSize = 20, contentSize = 20,
            })
            vote.title:SetWidth(8)
            windows.Layout()
            full = title:GetUnboundedStringWidth()
            T.eq(title:GetWidth() + SLOP >= full, true,
                "the test-session title is not shortened when it fits at font 20")
            local tag = vote.testTag
            T.eq(tag and tag:IsShown() or false, true, "the test session shows its tag")
            T.eq(tag and tag:GetText() or "", "[TEST]",
                "the tag keeps the full suffix when it fits")
            local tagFull = tag and tag:GetUnboundedStringWidth() or 0
            T.eq(tag and tag:GetWidth() + SLOP >= tagFull, true,
                "the test tag is not shortened when it fits at font 20")
            -- A tight row keeps the title. The suffix is what shortens, and
            -- it hides only once the title itself does not fit.
            T.eq(type(windows.FitTitle), "function",
                "a tight row can fit the title before the suffix")
            if windows.FitTitle and tag then
                title:SetFont("Fonts\\FRIZQT__.TTF", 13, "")
                title:SetText(bramor.KART.L.LC_VOTE_TITLE)
                tag:SetFont("Fonts\\FRIZQT__.TTF", 10, "")
                tag:SetText("[TEST]")
                tag:Show()
                local titleFull = title:GetUnboundedStringWidth()
                local suffixFull = tag:GetUnboundedStringWidth()
                windows.FitTitle(title, tag, titleFull + suffixFull + 6, 16)
                T.eq(title:GetWidth() + SLOP >= titleFull, true,
                    "a roomy row keeps the full title")
                T.eq(tag:IsShown(), true, "a roomy row keeps the suffix")
                T.eq(tag:GetWidth() + SLOP >= suffixFull, true,
                    "a roomy row keeps the full suffix")
                windows.FitTitle(title, tag, titleFull + 10, 16)
                T.eq(title:GetWidth() + SLOP >= titleFull, true,
                    "a tight row keeps the title and shortens the suffix")
                T.eq(tag:IsShown(), true, "a tight row still shows a short suffix")
                T.eq(tag:GetWidth() + 1 < suffixFull, true,
                    "a tight row shortens the suffix before the title")
                windows.FitTitle(title, tag, titleFull - 8, 16)
                T.eq(title:GetWidth() + SLOP < titleFull, true,
                    "a title that does not fit is the one that shortens")
                T.eq(tag:IsShown(), false,
                    "a title that does not fit hides the suffix")
            end
        end)
    end

    -- The /kart loot window: one item, and more than fit without scrolling.
    local function bagWindow()
        local bags = bramor.KART.LCBags
        for _, scale in ipairs({ SCALES[1], SCALES[#SCALES] }) do
            KARTTEST.uiScale = scale
            for _, font in ipairs(FONTS) do
                for _, n in ipairs({ 1, 14 }) do
                    local tag = string.format("bags %d scale %s font %d", n, tostring(scale), font.content)
                    local list = {}
                    for i = 1, n do
                        list[i] = { link = "|cff0070dd|Hitem:" .. (249300 + i)
                            .. "::::::::80:250::11:1:1:::::|h[Skullguard of the Risen Sacrifice " .. i .. "]|h|r" }
                    end
                    RaidSim.As(bramor, function() bags.Show(list, function() end) end)
                    lay(bramor, font.menu, font.content)
                    RaidSim.As(bramor, function()
                        local window = bags.Window()
                        local items = collect(window)
                        checkContain(window, items, tag)
                        checkGaps(items, tag)
                        checkText(items, tag)
                        checkButtons(items, tag)
                        local vw, vh = UIParent:GetWidth(), UIParent:GetHeight()
                        T.eq(window:GetLeft() >= 0 and window:GetRight() <= vw, true, tag .. " stays inside the width")
                        T.eq(window:GetBottom() >= 0 and window:GetTop() <= vh, true, tag .. " stays inside the height")
                        T.eq(window.scroll:GetBottom() >= window.openBtn:GetTop(), true, tag .. " list clears the button")
                        T.eq(window.minBtn:IsShown(), false, tag .. " has no minimize button")
                        T.eq(bags.Row(1):GetRight() <= window.scroll.track:GetLeft() or n == 1, true,
                            tag .. " rows clear the scroll track")
                        gripFollows(window.scroll, tag, n == 14)
                        window:Hide()
                    end)
                end
            end
        end
    end
    bagWindow()

    wishLookup()
    alric.env.WowUtilsAPI = nil
    wishColumn()

    KARTTEST.AdvanceTime(0.3)
    if os.getenv("KART_LC_UI_TIME") then
        print(string.format("lc-geometry %.4fs", os.clock() - started))
    end
end, debug.traceback)

alric.env.WowUtilsAPI = nil
KARTTEST.uiScale = savedScale or (768 / 1080)
restoreTradeHooks()
KARTTEST.bags = savedBags
KARTTEST.bagTradeTime = savedTimes
if not ok then error(err, 0) end
