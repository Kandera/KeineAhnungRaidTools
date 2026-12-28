local addonName, KART = ...

-- Window chrome: Edit Mode, the in-game changelog, Escape-closable frames, the minimap
-- button, and the settings search index. KART.UI and the shared helpers stay in Utils.lua.

-- =====================================================================
--  Sidebar chrome: Edit Mode (session) and in-game changelog
-- =====================================================================
KART.editModeActive = false
KART.editModeFrames = {}

function KART.IsEditModeActive()
    return KART.editModeActive == true
end

function KART.RegisterEditModeFrame(frame, labelKey)
    if not frame then return end
    KART.editModeFrames = KART.editModeFrames or {}
    for _, entry in ipairs(KART.editModeFrames) do
        if entry.frame == frame then
            entry.labelKey = labelKey or entry.labelKey
            return
        end
    end
    KART.editModeFrames[#KART.editModeFrames + 1] = { frame = frame, labelKey = labelKey }
end

local function Locale(key, fallback)
    local L = KART.L
    return (L and L[key]) or fallback
end

local function EnsureEditModeOverlay()
    if KART.EditModeDim then return end
    local dim = CreateFrame("Frame", "KART_EditModeDim", UIParent)
    dim:SetAllPoints(UIParent)
    dim:SetFrameStrata("FULLSCREEN")
    dim:SetFrameLevel(1)
    dim:EnableMouse(true)
    local tex = dim:CreateTexture(nil, "BACKGROUND")
    tex:SetAllPoints()
    tex:SetColorTexture(0, 0, 0, 0.45)
    dim:Hide()
    KART.EditModeDim = dim

    local banner = CreateFrame("Frame", "KART_EditModeBanner", UIParent, "BackdropTemplate")
    banner:SetSize(460, 44)
    banner:SetPoint("TOP", UIParent, "TOP", 0, -20)
    banner:SetFrameStrata("FULLSCREEN")
    banner:SetFrameLevel(100)
    banner:EnableMouse(true)
    if KART.UI and KART.UI.SetPixelBackdrop then
        KART.UI:SetPixelBackdrop(banner, {
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        banner:SetBackdropColor(0.06, 0.07, 0.08, 0.96)
        banner:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
    end
    banner.title = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    banner.title:SetPoint("LEFT", 16, 0)
    banner.title:SetText(Locale("EDIT_MODE_BANNER", "Edit Mode — drag frames"))
    local done = KART.UI and KART.UI.CreateModernButton
        and KART.UI:CreateModernButton(banner, Locale("BTN_EDIT_MODE_DONE", "Done"))
    if done then
        done:SetSize(80, 24)
        done:SetPoint("RIGHT", banner, "RIGHT", -12, 0)
        done:SetScript("OnClick", function() KART.SetEditModeActive(false) end)
        KART.BtnEditModeDone = done
    end
    banner:Hide()
    KART.EditModeBanner = banner
    if KART.RegisterEscapeFrame then KART.RegisterEscapeFrame(banner) end
    banner:HookScript("OnHide", function()
        if KART.editModeActive then KART.SetEditModeActive(false) end
    end)
end

-- SetFrameStrata / SetFrameLevel on the raidlead bar (SecureActionButtonTemplate children)
-- and Co-Tank row (SecureUnitButtonTemplate) is protected. Combat skip; keep kartEditStrata
-- so PLAYER_REGEN_ENABLED can restore via RefreshEditModeChrome.
local function PaintEditOutline(frame, labelKey, shown)
    if not frame then return end
    local locked = InCombatLockdown()
    local outline = frame.kartEditOutline
    if not shown then
        if outline then outline:Hide() end
        if frame.kartEditStrata then
            if locked then return end
            frame:SetFrameStrata(frame.kartEditStrata)
            if frame.kartEditLevel then frame:SetFrameLevel(frame.kartEditLevel) end
            frame.kartEditStrata, frame.kartEditLevel = nil, nil
        end
        return
    end
    if not outline then
        outline = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        outline:SetAllPoints(frame)
        if KART.UI and KART.UI.SetPixelBackdrop then
            KART.UI:SetPixelBackdrop(outline, {
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
            })
            outline:SetBackdropColor(0, 0, 0, 0)
        end
        outline.label = outline:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        outline.label:SetPoint("BOTTOMLEFT", outline, "TOPLEFT", 0, 3)
        frame.kartEditOutline = outline
    end
    local r, g, b = 0.3, 0.7, 1
    if KART.UI and KART.UI.AccentColor then r, g, b = KART.UI:AccentColor() end
    if outline.SetBackdropBorderColor then outline:SetBackdropBorderColor(r, g, b, 1) end
    if outline.label then
        outline.label:SetText(Locale(labelKey, labelKey or ""))
        outline.label:SetTextColor(r, g, b)
    end
    if not frame.kartEditStrata then
        frame.kartEditStrata = frame.GetFrameStrata and frame:GetFrameStrata() or "MEDIUM"
        frame.kartEditLevel = frame.GetFrameLevel and frame:GetFrameLevel() or 1
    end
    if not locked then
        frame:SetFrameStrata("FULLSCREEN")
        if frame.SetFrameLevel then frame:SetFrameLevel(40) end
    end
    outline:Show()
end

function KART.RefreshEditModeChrome()
    local on = KART.IsEditModeActive()
    for _, entry in ipairs(KART.editModeFrames or {}) do
        local frame = entry.frame
        local visible = on and frame and frame.IsShown and frame:IsShown()
        PaintEditOutline(frame, entry.labelKey, visible)
    end
end

function KART.SetEditModeActive(active)
    active = active and true or false
    if active and InCombatLockdown() then
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00KART:|r " .. Locale("EDIT_MODE_COMBAT", "Edit Mode cannot start in combat."))
        end
        return
    end
    if KART.editModeActive == active then return end
    KART.editModeActive = active
    EnsureEditModeOverlay()
    if KART.EditModeBanner and KART.EditModeBanner.title then
        KART.EditModeBanner.title:SetText(Locale("EDIT_MODE_BANNER", "Edit Mode — drag frames"))
    end
    if KART.BtnEditModeDone and KART.BtnEditModeDone.text then
        KART.BtnEditModeDone.text:SetText(Locale("BTN_EDIT_MODE_DONE", "Done"))
    end
    if active then
        KART.EditModeDim:Show()
        KART.EditModeBanner:Show()
    else
        KART.EditModeBanner:Hide()
        KART.EditModeDim:Hide()
    end
    if KART.RefreshEditModeToggle then KART.RefreshEditModeToggle() end
    -- Chrome first so a leave restores saved strata, then the bar reapplies yield-to-map.
    KART.RefreshEditModeChrome()
    if KART.UpdateRaidleadBarVisibility then KART.UpdateRaidleadBarVisibility() end
    if KART.CT and KART.CT.Refresh then KART.CT.Refresh() end
    if KART.SyncBuffCheckForEditMode then KART.SyncBuffCheckForEditMode() end
end

function KART.CopyLink(url)
    if not url or url == "" then return end
    local L = KART.L or {}
    -- CopyToClipboard is a protected Blizzard call (ADDON_ACTION_FORBIDDEN). Show the URL
    -- in an edit box so the player can copy it with Ctrl+C, which the client allows.
    if KART.UI and KART.UI.ShowInputDialog then
        KART.UI:ShowInputDialog({
            title = L.LINK_COPY_TITLE or "Copy this link (Ctrl+C)",
            initialText = url,
            maxLetters = 256,
            allowEmpty = true,
            hideCancel = true,
            okLabel = L.BTN_CLOSE or CLOSE,
            onAccept = function() end,
        })
        return
    end
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00KART:|r " .. url, 1, 1, 0)
    end
end

-- Short player-facing history for the sidebar changelog panel. Full history stays in CHANGELOG.md.
KART.InGameChangelog = {
    {
        version = "5.0.0",
        entries = {
            "**/kart council test, /kart council status, and /kart probe.** A solo session, one status line, and a client reading. A test session does not touch a real one.",
            "**The break window closes when a pull starts.** It plays a sound when the time runs out, and a reload brings it back with the time that is left.",
            "**The pull button shows the countdown.** A click cancels it, and the button says so when the countdown does not change.",
            "**Pasting one boss's note keeps the other bosses' Invite and Remove.** Each row takes its list from that boss's NSRT note. A button that cannot act is greyed out.",
            "**Council rules on the sheet.** The raid leader can announce awards in raid chat, show the council window to all raiders, let all raiders vote, and allow several votes per item. All off by default.",
            "**Click your own vote again to take it back.** Without the window-for-all rule, /kart council keeps the council window to the council.",
            "**Council right-click: change a raider's answer, or award as Disenchant, Banking, or Nothing.** Those three do not count as recent wins.",
            "**Durability no longer needs another addon.** Each raider who has KART sends their own. A raider without KART still shows it when LibDurability is there.",
            "**Outside the raid, the note list uses the group's raid difficulty.** The map stays a guess until someone is inside. Sharing still waits for that.",
            "**The Taunt Swap line can read itself aloud.** That stays off until you choose Speech. It reads at most one line every 3 seconds.",
            "**A raid pull moves the note list to that boss for the whole raid, even over a clicked boss.** Normal, Heroic and Mythic only. A skipped boss stays skipped.",
            "**The taunt alert follows the Co-Tank group and instance filters.** It stays off in arenas, battlegrounds, and outside a raid group unless you turn those filters off.",
            "**The loot council reads a winner when the loot history updates.** A timer keeps checking as well.",
            "**A loot roll whose item the game will not show no longer throws an error.** The loot council leaves that roll to you.",
            "**A drop the game will not show is reported as missing from the loot council, not as counted.**",
            "**Clearing the loot history empties it for everyone in the raid on the KART path too.** Raiders who are not there keep theirs, and cleared awards of the open session no longer come back.",
            "**A long line in the changelog window wraps instead of running out of it.**",
            "**Thin dividers stay one solid pixel.**",
            "**A window drag ends when the mouse button comes up.**",
            "**Dragging the raidlead bar in combat no longer causes a blocked action.** A drag of the bar or the Co-Tank row ends when combat starts.",
            "**An error in the RC companion reaches the error window.** The same error is shown once, and RC's own award call is left alone.",
            "**A buff report waits until chat is open.** It goes out once when the lock ends. The window says the report goes out after the fight. Whispers from that window wait too, and it says how many go out after the fight. A taunt callout during that lock is skipped.",
            "**A BoE recipe stays tradable.** The trade window no longer locks it, and a chat-link click follows the key you bound.",
            "**A warbound item stays locked.** The trade row locks when its window ends, and the panel icon follows the chat-link key.",
            "**A stuck trade is written down.** /kart probe trade off stops that reading.",
            "**Council window scrollbars can be dragged.**",
            "**RC's council is no longer emptied while none of the council names is in the group yet.** Sync to RC says so.",
            "**Escape and the close button hide the council panel.** They do not leave the minimized bar. The minimize button still does.",
            "**Council text grows back when the font does.** A narrowed line is measured again and does not stay an ellipsis. The vote title stays whole when there is room; the test tag shortens first.",
            "**The trade window keeps a 16px gap until you drag it.** Growing the window leaves that gap in place.",
            "**A dragged trade window stays where you put it.** It moves back only when it would leave the screen. The 16px gap stays on the default spot.",
            "**An item you still have to trade stays on the trade window after the next boss and after a reload.** It leaves when handed, taken back, or four hours after its kill. Right-click it to leave it untraded.",
            "**A council test paints its stand-ins in class colors.** The six names are a death knight, mage, priest, paladin, rogue, and shaman.",
            "**A council test leaves your own history open.** Stopping the test still closes the test preview.",
            "**The trade window shows three winners.** It grows with the cards, up to the screen, and each card lines the name and the items up on the left.",
            "**Council vote window.** Each drop is a card with the answer buttons. Escape leaves it open.",
            "**Council panel.** Drops, candidates, and the pen. Ending a session that still has open drops asks first.",
            "**Loot council trade window.** Items for one winner sit on one card, and a trade with that winner fills the Blizzard window.",
            "**Council marks use the ready-check icon.** Chosen answers and handed items show it. The minimize tip says Restore.",
            "**Council buttons open at your font size.** A font of 20 is already applied the first time.",
            "**Title size and window background are the standard again.** The sliders have been gone since July, and old saved values no longer apply.",
            "**Notes, loot history and break messages wait out a boss fight.** If the game blocks addon messages during an encounter, they are sent afterwards instead of being lost.",
            "**Co-Tank: \"Hide Long Duration\" is translated.** German clients showed its label and tooltip in English.",
            "**Co-Tank health text stays up in combat.** The bar color follows the health there too.",
            "**The taunt alert can play a sound.** Your own taunt plays it too. Off until you turn it on.",
            "**The Co-Tank preview can show a secret health bar.** A switch on the Co-Tank tab wraps the sample.",
            "**Co-Tank can blink \"NO AGGRO\".** Off until you turn it on, for tanks in combat whose target is attackable and not on them. Place it in Edit Mode.",
            "**Loot settings sit on their own tab.** Under Notes and above Settings.",
            "**The Loot tab shows KART, RC, or OFF.** The sheet can be prepared alone. The raid leader sends it, and there is no distributor name box.",
            "**The sheet button confirms the save.** Alone it says Save the sheet. In a raid it says the sheet was sent. A refusal stays on the card.",
            "**Council badges show the full word.** The vote window minimizes while an answer is still missing.",
            "**The pen label stays inside its button.** A long name no longer covers the minimize button, and badge text keeps a little room so the last letter is not cut off.",
            "**One Escape handles the council panel and the trade window.** The panel minimizes, the trade window closes, and the next Escape reaches the game menu.",
            "**Alone, the loot switch shows the next raid.** The line under it names what is active and what is saved, and the Loot tab says what is prepared.",
            "**The Loot tab opens loot history.** The button under the status line opens it on KART, on RC, and while the path is off.",
            "**The council panel opens loot history.** A History button in the footer stays after the session ends.",
            "**A ready check in a running Mythic+ key or boss fight no longer breaks the buff check.**",
            "**Loot history uses the council frame.** It minimizes to a count, and the JSON export dialog matches that frame.",
            "**Loot history follows a larger font.** Columns, buttons and the page count grow and stay whole, and Bonus Loot, Personal Loot in English or German, and an empty reason show as BonusLoot, PersoLoot, and No Reason.",
        },
    },
    {
        version = "4.7.0",
        entries = {
            "**KART also runs on WoW Forever**, as KART Forever, from the same release. Loot council and loot history stay on retail.",
            "**Raid marker macros no longer blame KART.** Marking a target works without BigWigs or DBM.",
        },
    },
    {
        version = "4.6.4",
        entries = {
            "**Declared compatibility with retail patch 12.1.7:** Added Interface version `120107` to the TOC.",
        },
    },
    {
        version = "4.6.3",
        entries = {
            "**Declared compatibility with retail patch 12.1.5:** Added Interface version `120105` to the TOC.",
        },
    },
    {
        version = "4.6.2",
        entries = {
            "**Starting a break no longer errors.** The picture roll no longer calls `math.randomseed`, which WoW does not provide.",
        },
    },
    {
        version = "4.6.1",
        entries = {
            "**Break pictures follow the raid lead's checkbox.** Starting a break tells every KART client to roll its own picture from the pool. Only the raid lead's checkbox has to be on.",
        },
    },
    {
        version = "4.6.0",
        entries = {
            "**Another guild picture** in the break window.",
            "**A council award writes RC's history.** The relay uses the same callback as RC's own Yes button, so the row is not missing from RC or from KART.",
            "**KART loot history is taken from that RC award again**, including the response.",
        },
    },
    {
        version = "4.5.0",
        entries = {
            "**Loot history records every RC award** and syncs it to the other assistants, even when RC's own history drops the row.",
            "**The loot history window is back** (`/kart history`), with filters, JSON export, a scale slider, and a button that hides bonus rolls. Search matches the item and the winner's name.",
            "**`/rc history` opens KART's history.** `/rclc history` still opens RC's.",
            "**RC's voting frame lists what that player already received**, from KART, and follows the more-info arrow. Bonus loot stays out of that list.",
        },
    },
    {
        version = "4.4.0",
        entries = {
            "**A Taunt Alert symbol** shows a taunt on your target or a boss, with a size slider.",
            "**The Taunt Alert can hide your own taunt.**",
            "**Chat taunt announce is gone.** The take-it button and Taunt Swap line stay.",
            "**Invite online guild members by rank** from the Automation tab. Select one or more ranks, then confirm the invite.",
            "**Another guild picture** in the break window.",
            "**The Co-Tank tab no longer errors as the addon loads.**",
            "**The Taunt Alert no longer errors when a boss aura updates.**",
            "**The Taunt Alert no longer errors when a spellcast unit is secret (for example targettarget).**",
            "**The Taunt Alert shows only the taunt icon, not other auras on the boss.**",
            "**The Taunt Alert shows a taunt on your target or a boss without the other tank needing KART.**",
        },
    },
    {
        version = "4.3.0",
        entries = {
            "**A break window opens on `/break`**, with the length, the local end time, and optional guild pictures.",
        },
    },
    {
        version = "4.2.0",
        entries = {
            "**Buff Check Advanced shows fleeting potion and flask counts, with a Bag Check button.**",
            "**The winner trade reminder drops a row when you actually receive the item.**",
        },
    },
    {
        version = "4.1.0",
        entries = {
            "**NSRT Notes** loads and shares the next Northern Sky shared note after a kill.",
            "**Notes in town wait for the lead's difficulty** before sharing.",
            "**A tab in the note operator name is ignored.**",
            "**Opening Buff Check asks who has a healthstone.**",
            "**A kill shares the next note once**, even when the operator is in the raid.",
            "**Share now and the kill flush no longer send the same note twice.**",
            "**The lead still shares** when the note operator has no KART.",
            "**A Battle.net keyword that cannot invite still replies** on Battle.net.",
            "**The WoWUtils tab is gone.** Notes paste loads notes and invites.",
            "**Share now in town loads the marked note**, even when you are not in a raid.",
            "**Every Notes list row shows the difficulty.**",
            "**Delete notes** next to Import clears shared Northern Sky notes and the paste box.",
            "**Dragging a boss on the Notes list highlights where it will land.**",
            "**Importing notes starts from the Encounter Journal order.**",
            "**Opening the Notes tab no longer errors** when you are not in a raid.",
            "**The Notes tab lists imported bosses** when you are not in the raid.",
            "**Co-Tank frame opacity tints the whole row**, including auras and the border.",
            "**The Notes list shows every imported note**, including a one-boss raid.",
            "**Click a boss on the Notes list to start there.** Earlier bosses stay on the list.",
            "**Skip on the Notes list stays inside the card.**",
            "**Shared notes can be pasted on the Notes tab.**",
            "**Only the raid leader can set the note operator.**",
            "**Share now waits** while the raid is in combat, including when you are outside.",
            "**The Notes status line shows who would send.**",
            "**Boss notes can be dragged to reorder.**",
            "**Tonight strip** shows who is in, who is missing flask or food, and whether RC is on.",
            "**Auto-promote waits until combat ends.**",
            "**Trading from RC's Trade UI no longer leaves you stuck in a trade.**",
            "**Buff Check shows Healthstone and Soulstone.**",
            "**Flasks are found by this season's spells.**",
            "**Healthstone reads the stone in your bags.**",
            "**A healthstone you have not heard about is grey.**",
            "**Empty WoWUtils and RC cards say what to do.**",
            "**Co-Tank no longer creates leftover frames** when live aura strips are unavailable.",
            "**The tonight strip flask/food count matches the Buff Check window.**",
            "**Leaving Edit Mode in combat no longer errors** on the raidlead bar or Co-Tank row.",
            "**Opening the world map no longer errors** on the raidlead bar.",
            "**Shift-click Report whispers** flask and food to whoever is missing them.",
            "**Sidebar tabs have icons**, and the store links use their real marks.",
            "**Taunt group, dungeon and raid filters sit on one chip row.**",
            "**The Co-Tank frame stays off in dungeons.**",
            "**Co-Tank frame** for the other tank's health, debuffs and buffs, off until you enable it.",
            "**A Settings button under the Co-Tank preview** opens Look, Text and Auras.",
            "**Co-Tank Look, Text and Auras** open in a companion panel beside the main window.",
            "**Say when you taunt**, and an on-screen button that asks the other tank to take it.",
            "**Invite channel chips** for whisper, Battle.net, guild and officer chat.",
            "**Auto-reply whispers** when a keyword matched but the invite could not go out.",
            "**Sidebar module chips and Edit Mode** for placing module frames in town without changing saved locks.",
            "**Edit Mode dims the world** with a Done banner so every enabled module can be placed in town.",
            "**Raidlead bar look settings** for scale, button size and opacity.",
            "**Raidlead bar layer** is its own slider, with a switch to sit under the world map.",
            "**Settings sliders have a number box** to the right of the track.",
            "**Automation and WoWUtils have ON chips** like the other modules.",
            "**The Co-Tank companion window can be dragged.**",
            "**The Taunt Swap line can be dragged in Edit Mode.**",
            "**NSRT nicknames in RC stay plain text.**",
            "**Winning an item opens a trade reminder** so you can walk to the raid leader; switch it off on the Loot tab.",
        },
    },
    {
        version = "4.0.1",
        entries = {
            "**Right-click a world or target marker on the raidlead bar to clear that marker.**",
            "**The raidlead bar sits under the world map**, and can auto-hide in combat.",
            "**Sync to RC** pushes the council nickname list into RCLootCouncil on demand.",
            "**WoWUtils import keeps every name on a boss**, not just the first.",
            "**The buff checker no longer errors in combat** when WoW hides aura data from addons.",
        },
    },
}

-- KART Forever's own list. The retail history above is about content Forever does not have, so a
-- Forever player sees only what changed for Forever. Same line format, same popup.
KART.InGameChangelogForever = {
    {
        version = "5.0.0",
        entries = {
            "**Durability no longer needs another addon.** Each raider who has KART sends their own. A raider without KART still shows it when LibDurability is there.",
            "**Outside the raid, the note list uses the group's raid difficulty.** The map stays a guess until someone is inside. Sharing still waits for that.",
            "**The Taunt Swap line can read itself aloud.** That stays off until you choose Speech. It reads at most one line every 3 seconds.",
            "**A raid pull moves the note list to that boss for the whole raid, even over a clicked boss.** Normal, Heroic and Mythic only. A skipped boss stays skipped.",
            "**Thin dividers stay one solid pixel.**",
            "**A window drag ends when the mouse button comes up.**",
            "**Dragging the raidlead bar in combat no longer causes a blocked action.** A drag of the bar or the Co-Tank row ends when combat starts.",
            "**Title size and window background are the standard again.** The sliders have been gone since July, and old saved values no longer apply.",
            "**Notes and break messages wait out a boss fight.** If the game blocks addon messages during an encounter, they are sent afterwards instead of being lost.",
            "**Co-Tank: \"Hide Long Duration\" is translated.** German clients showed its label and tooltip in English.",
            "**Co-Tank can blink \"NO AGGRO\".** Off until you turn it on, for tanks in combat whose target is attackable and not on them. Place it in Edit Mode.",
            "**The break window plays a sound when the time runs out.** A reload brings it back with the time that is left, and a pull countdown closes it.",
            "**The taunt alert can play a sound.** Off until you turn it on.",
            "**The taunt alert follows the Co-Tank group and instance filters.** It stays off in arenas, battlegrounds, and outside a raid group unless you turn those filters off.",
        },
    },
    {
        version = "4.7.0",
        entries = {
            "**KART Forever is here.** Loot council and loot history stay on retail.",
            "**The buff check uses vanilla raid buffs.** Any oil or enchant counts; Battle Shout, Soulstone and the RC and NSRT columns are gone.",
            "**Auto combat log offers Raids and Dungeons.**",
            "**The break timer is `/kartbreak`.** It shows the break pictures, with or without a boss mod.",
            "**CoTank uses vanilla taunts and defensives.** A raid's Main Tank mark counts when nobody sets a role.",
            "**Raid marker macros no longer blame KART.**",
        },
    },
}

-- The list the changelog popup shows on this client.
function KART.ActiveChangelog()
    if KART.IS_FOREVER then return KART.InGameChangelogForever end
    return KART.InGameChangelog
end

-- Split a changelog.md-style line into the short lead and the following note.
-- Lead is the **...** span; a line with no stars is all lead. The popup draws
-- those as two FontStrings (WoW cannot mix size in one string).
function KART.ParseChangelogLine(line)
    line = tostring(line or "")
    local lead, rest = line:match("^%*%*(.-)%*%*%s*(.*)$")
    if not lead then return line, "" end
    return lead, rest or ""
end

-- =====================================================================
--  Escape-closable windows, and surviving a stun
-- =====================================================================
-- Every window in this addon that Escape should close is registered in Blizzard's UISpecialFrames.
-- That list has a second reader nobody wired for: PLAYER_CONTROL_LOST runs
-- CloseAllWindows_WithExceptions. In the live
-- Blizzard_UIParentPanelManager/Shared/UIParentPanelManager.lua (Gethe
-- wow-ui-source) that function is line 1190 and calls CloseAllWindows (:1179).
-- CloseAllWindows calls CloseWindows, which securecalls CloseSpecialWindows at
-- :1172. CloseSpecialWindows (:1110) walks UISpecialFrames with pairs and
-- hides every shown frame. Escape itself is RegisterGameMenuEscHandler at
-- :1194, aimed at CloseAllWindows. The "exceptions" are UIPanels only, so
-- there is nothing an addon frame can opt out of.
--
-- The result, reported from a live raid on 2026-08-05: the first trash pull that stuns or fears
-- somebody takes their vote window, the council panel, the trade reminder and the loot history with
-- it, in the middle of a loot round. Nothing is lost -- the frames are only hidden -- but the person
-- voting has no window to vote in and no reason to suspect one existed.
--
-- The repair is deliberately NOT "leave UISpecialFrames": Escape closing these windows is wanted.
-- Instead, a hide that lands in the SAME frame as PLAYER_CONTROL_LOST is treated as Blizzard's and
-- undone -- whether it arrives before our handler or after it. A hide the player asked for --
-- Escape, the "x" -- happens in some other frame and is left alone, apart from the vanishingly rare
-- case of pressing Escape in the same instant a stun lands, which costs one frame of a window
-- staying open.
local controlLossWindow = false
local hiddenByControlLoss = {}
-- The hides of the current frame, kept so a Blizzard handler that runs BEFORE ours is not lost.
-- GetTime() is constant within a frame, which is what makes "same frame" cheap to ask.
local thisFrameHides, thisFrameAt = {}, nil

function KART.RegisterEscapeFrame(frame)
    local name = frame and frame.GetName and frame:GetName()
    if not name then return end
    table.insert(UISpecialFrames, name)
    frame:HookScript("OnHide", function(self)
        local now = GetTime()
        if now ~= thisFrameAt then
            wipe(thisFrameHides)
            thisFrameAt = now
        end
        thisFrameHides[#thisFrameHides + 1] = self
        if controlLossWindow then hiddenByControlLoss[#hiddenByControlLoss + 1] = self end
    end)
end

-- Called from Core.lua's PLAYER_CONTROL_LOST handler. Which of the two handlers runs first, ours or
-- Blizzard's, is decided by registration order -- and UIParent registers the event in its OnLoad,
-- so Blizzard going first is the likely case, not the exotic one. This therefore looks both ways:
-- backwards at the hides already booked in this frame, and forwards through the window below. It
-- does not snapshot what is currently shown, which reads empty in exactly the backwards case.
function KART.OnControlLost()
    if controlLossWindow then return end
    controlLossWindow = true
    if GetTime() == thisFrameAt then
        for _, frame in ipairs(thisFrameHides) do
            hiddenByControlLoss[#hiddenByControlLoss + 1] = frame
        end
    end
    C_Timer.After(0, function()
        controlLossWindow = false
        for _, frame in ipairs(hiddenByControlLoss) do frame:Show() end
        wipe(hiddenByControlLoss)
    end)
end

function KART.UpdateMinimapButton()
    local dbIcon = LibStub("LibDBIcon-1.0", true)
    if not dbIcon then return end
    -- LibDBIcon keeps its own visibility flag inside the saved table it was registered with, and
    -- both Register and Refresh decide whether to show the button from THAT flag alone -- not from
    -- our checkbox. Leaving it unwritten meant the Refresh below immediately undid our own Hide,
    -- and a fresh login re-showed the icon however the checkbox was set (B4). Write it first so
    -- every path agrees.
    KART_Settings.minimap.hide = not KART_Settings.showMinimapIcon
    if KART_Settings.showMinimapIcon then
        dbIcon:Show("KeineAhnungRaidTools")
    else
        dbIcon:Hide("KeineAhnungRaidTools")
    end
    -- LibDBIcon only reads minimapPos out of its saved table when told to refresh. A profile switch
    -- swaps that table's contents (Profiles.lua keeps the table's identity for exactly this reason),
    -- so without this the icon keeps the previous profile's angle until the next drag or reload.
    if dbIcon.Refresh then
        pcall(dbIcon.Refresh, dbIcon, "KeineAhnungRaidTools", KART_Settings.minimap)
    end
end

-- Maps each main-window tab-content panel to its ShowTab index. Index 5 is
-- the Loot tab. Used by KART.BuildSearchIndex to figure out which tab a
-- given label belongs to, by walking up the label's parent chain until one
-- of these panels is found.
local SEARCH_TAB_PANELS = {
    { panel = "PromotePanel", tabIndex = 1 },
    { panel = "RaidleadPanel", tabIndex = 2 },
    { panel = "BuffCheckPanel", tabIndex = 3 },
    { panel = "SettingsPanel", tabIndex = 4 },
    { panel = "LootPanel", tabIndex = 5 },
    { panel = "CoTankPanel", tabIndex = 6 },
    { panel = "NotesPanel", tabIndex = 7 },
}

-- Builds the settings search index by walking KART.UI's label registry — every settings label
-- already gets registered there by its creation site (checkboxes, sliders, card titles, hints,
-- tab titles), so no per-widget registration is needed here. A label whose parent chain never
-- reaches one of the main tab panels (e.g. one that belongs to a popup window like Loot
-- History) is silently skipped, which is how "only the main tabs are searchable" enforces itself.
function KART.BuildSearchIndex()
    local index = {}
    for _, fs in ipairs(KART.UI:GetLabels()) do
        local text = fs:GetText()
        -- Skip hidden labels: a FontString keeps its text after :Hide(), so a conditionally-shown one
        -- (e.g. the co-tank fatigue checkbox, hidden on WoW Forever) would stay searchable and its result row would
        -- scroll to and highlight an invisible, zero-content strip of the panel.
        if text and text ~= "" and fs:IsShown() then
            local ancestor = fs:GetParent()
            local tabIndex
            while ancestor and not tabIndex do
                for _, entry in ipairs(SEARCH_TAB_PANELS) do
                    if ancestor == KART[entry.panel] then
                        tabIndex = entry.tabIndex
                        break
                    end
                end
                ancestor = ancestor:GetParent()
            end
            if tabIndex then
                table.insert(index, { text = text, tabIndex = tabIndex, widget = fs })
            end
        end
    end
    return index
end
