**English** | [Deutsch](https://github.com/Kandera/KeineAhnungRaidTools/blob/main/README-de.md)

# Keine Ahnung Raid Tools (KART)

A lightweight, modular World of Warcraft addon for raid and group leaders. Invites, readiness, a compact raidlead bar, Co-Tank, and — from 4.1 — Load & Send of the next [Northern Sky](https://github.com/Reloe/NorthernSkyRaidTools) shared note after a kill.

## Features

### 1. Automation
All automatic group functions on one tab:
*   **Keyword Invite:** Reacts to configurable keywords (e.g. "inv", "+") on the channels you enable: whisper, Battle.net, guild, and officer chat. Guild and officer are off by default so casual chat does not invite. If a keyword matched but the invite could not go out, KART replies on that same channel (including Battle.net).
*   **Auto-Promote:** Promotes predefined players to assistant when they join. Each entry is a character name or an NSRT nickname, so it still applies after they switch alts. Promote waits until combat ends.
*   **Auto-Raid:** Converts the group to a raid when a 6th player requests an invite; a full 5-man party stays a party.

### 2. Raid Lead Bar
A compact, movable bar:
*   **Raid Target Icons** and **World Markers.** Right-click a marker on the bar to clear that marker.
*   **Ready Check** and a native **Pull Timer** (no BigWigs/DBM; default 10 seconds). The button shows a running countdown, and a click cancels it.
*   **Look:** scale, button size, bar opacity, and layer (including under the world map). Optional combat auto-hide. Optional hide of Blizzard's raid manager while the bar is shown; Northern Sky is not touched.
*   **Keybinds** on the Raidlead tab (Ready Check, clear world markers, Pull Timer, Buff Checker). Once set, they keep working through combat lockdown.

### 3. Enhanced Ready Check
*   When players click "Not Ready", they pick a short reason (AFK, drink, 1 min) or type free text. The lead sees it in chat and as a hint icon on the Buff Checker (full text on hover).

### 4. Buff Checker & KART Sync
Raid-readiness window:
*   **Stat Check:** Intellect, Stamina, Mark of the Wild, Battle Shout, Blessing of the Bronze, and Skyfury. WoW Forever checks other buffs, see section 9.
*   **Consumables:** Food, Flask, Rune, plus **Healthstone** (the stone in bags) and **Soulstone**.
*   **Extended View (Gear Check):** Item level, missing enchants and gems, with a tooltip for which slots.
*   **Fleeting bags (Advanced):** how many cauldron potions and flasks each KART player has (`pots / flasks`). **Bag Check** asks the raid for those counts and does not post to chat. The Flask column on the ready-check view is still the aura.
*   **Weapon Oil & KART Sync:** Hidden addon messages read oil even when the player is too far to inspect.
*   **Durability** from each raider who has KART. A raider without KART still needs *LibDurability*. **Report** posts missing buffs to raid or party; Shift-click Report whispers flask and food to whoever is missing them. The number beside the title counts who is without one of the two.
*   Opens on a ready check. Can be disabled to save CPU; background sync (oil/ilvl/gear for others) stays on.
*   **Advanced** shows whether RC, NSRT and WowUtils are current, outdated, or missing. **Check Addon Versions** on Settings sends a window to raiders who are behind.
*   The empty slot under Buff Check opens Role Poll, Convert, and Restrict Pings.

### 5. Co-Tank frame
*   Off until you enable it on the Co-Tank tab. The tab previews the row in town. Test mode keeps the invented row after you close the window.
*   Live: other tank's health, debuffs and buffs. Optional group/instance filters (dungeons stay off; raids on by default); the taunt alert and its sound follow them too. Unlock to place it without a group. Left-click targets the other tank.
*   The page has three tabs: **Co-Tank**, **Taunt & Swap**, and **On-Screen Lines**. Look, Text and Auras open in a companion panel (bar texture and optional gradient, LibSharedMedia when installed).
*   Optional: on-screen **taunt alert**, **take it** button, and Taunt Swap line. The line can read itself aloud, at most one line every 3 seconds. That stays off until you choose Speech. The alert can play a warning sound. On retail your own taunt plays it too, because the game does not say who cast it. Off until you turn it on.
*   Optional: a blinking **No Aggro** warning when you are a tank in combat and not tanking your target. Off until you turn it on. Place it in Edit Mode.

### 6. NSRT Notes
After a kill — and when the lead zones into the raid — KART loads and shares the next Northern Sky **shared** note so healers are not stuck on the previous boss.
*   The Notes page has two tabs: **Raid Night** (operator, boss order, share) and **Import & Setup**. Paste imported shared notes on the second. **Delete notes** next to Import clears the NSRT shared library and the paste box.
*   The list is Encounter Journal order, then extra notes. Drag to reorder (drop target highlights), skip, or click a boss to start there. A Normal, Heroic or Mythic raid pull moves the start to that boss for the whole raid, also over a boss someone clicked. A skipped boss stays skipped. Each row shows difficulty. Outside the raid that difficulty follows the group's raid setting when it is Normal, Heroic or Mythic. Invite and Remove swap that boss's roster, read from its NSRT note's invitelist. Pasting one boss replaces only that boss; the other notes and lists stay. A greyed-out button means that boss has no list.
*   A designated **note operator** (often calling from town) owns the list when they are in the group, assistant, and not stale. Only the raid leader sets the operator name. The lead sends if the operator is missing or has no KART.
*   **Share now** waits while the raid is in combat, including when you are outside. In town, share uses the lead's published difficulty, not a local guess. The status line shows who would send.

### 7. Loot
Loot settings sit on the **Loot** tab, directly under Notes and above Settings.
The tab's chip reads **KART** while KART's loot council is on for this raid, **RC** while the companion is the path and RCLootCouncil is loaded, and **OFF** otherwise.
A **Loot history** button beside the status line opens the history on KART, on RC, and while the path is off.
The page has three tabs. **Personal** holds your own switches: passing council loot, the trade reminder, and nicknames in the RC window. **Council & rules** and **Answers** make up the sheet, and one button sends both. Only the raid leader changes them in a raid; everyone else sees them locked. The raid leader starts on Council & rules, a raider on Personal.

The default path is the RCLootCouncil companion. The raid leader can prepare the sheet while solo. Nothing is sent, and the raid-wide switch stays as it was. In a raid the saved sheet goes out when that leader sends it, or automatically when they lead the raid and someone new arrives. That automatic send is a personal checkbox, on by default, and it does not run in a 5-player group. There is no distributor name box. All council members can award from the panel. The raid leader starts as the lead: they keep the award list and can pass the lead on in the panel.

Answer buttons, the council list, and four council rules travel with the sheet. Each answer has a **Note required** switch: a raider who picks that answer writes a note first, and the answer goes out with it. The rules, all off by default: announce awards in raid chat (the lead posts, in English), show the council window to all raiders, let all raiders vote (awarding stays with the council), and allow several votes per item. A running session keeps the rules it started with. Council members have to be in the group when the sheet is sent, so their characters can be resolved. Passing council loot is personal and on by default: everyone except the raid leader passes those items, and the raid leader rolls and collects them. A raider who missed a send keeps the previous path until the next one. The raid leader's client sends again when someone new joins. After a send, one chat line tells the leader how many council names are in the raid and which are missing.

#### Council windows
On the KART path the council session opens by itself after a boss kill in a guild raid. If another boss dies meanwhile, its session opens as soon as the lead ends the current one. If loot ends up without a session, the raid leader types `/kart loot` and opens one for the tradable items in their bags. The council uses three windows.
The × on each window leaves a small bar while something is left to do there: an answer, a drop to award, or an item to hand over. The lead's bar stays until the session ends. The bar goes away once that is done. On the council and the trade bar a second × closes it, and `/kart council` opens the windows again.
The Loot window lists each drop with the answer buttons, and Escape leaves it open. While the council is on, Blizzard's own loot window does not open by itself.
The council panel lists the drops and the candidates. Escape hides it, and whoever only watches closes it with one ×. Only the minimize button is remembered. Council text grows back when the font does, and a vote title stays whole when the row has room. A History button in the footer opens the loot history and stays after the session ends. The loot history window uses the same frame, minimizes to a count, and exports JSON from its own dialog. For awards on the KART path, a row with its date in the accent color opens all candidates on click: answer, wish, note, tier pieces and votes, the winner on top. Only the lead and the council store them, and the export does not contain them. A larger font grows the columns, the buttons and the page count without cutting them, and shows Bonus Loot, Personal Loot in English or German, and an empty reason as BonusLoot, PersoLoot, and No Reason. When the raid leader clears the history, it is emptied for everyone in the raid; raiders who are not there keep theirs.
A right-click on a candidate lets a council member change that raider's answer; the raider's note stays, and a star with a tooltip shows who set it.
With WowUtils loaded, a Wish column shows what each candidate marked for this item at this difficulty; the tooltip has the note and the sim gain.
The Tier column turns green ("3>4") when the drop completes the 2-set or 4-set; for tier tokens other than the Slumbering Coil Curio this needs RCLootCouncil installed.
The same menu awards or corrects a drop as Disenchant, Banking, or Nothing, and history and export show that word instead of the answer.
The trade window groups items by winner, fills the Blizzard trade on the KART path, and closes a few seconds after the last handoff. A row is handed over only once its winner has the item. An item you have not handed yet stays on it after the next boss and after a reload, until four hours after its kill; right-click it to leave it untraded. With nothing to hand over it says it is waiting. A recipe that is not bound stays tradable, and a chat-link click follows the key you bound. A warbound item stays locked, a row locks when its trade window ends, and the panel icon follows the chat-link key.

On the RC path, **install [RCLootCouncil](https://www.curseforge.com/wow/addons/rclootcouncil)** for session, voting, trade UI and loot history. **WowUtils** (addon + Bridge) paints sim columns on RC's voting frame. The KART path does not need RCLootCouncil.

KART adds three hooks on the RC path:

*   **Council by nickname:** On the Loot tab, the raid leader lists council as NSRT nicknames (or character names). KART pushes only GUIDs of members whose current alt is in the raid into RC's council list. While none of the listed names is in the group, RC's list stays as it was.
*   **Award relay:** Council clicks Award in RC; KART whispers the raid leader, whose client calls RC's `Award()` so the lead can keep trading.
*   **Winner trade reminder:** When you win an item, a small window lists what you are owed so you can walk to the lead. A row drops when you actually receive that item in trade. The lead still uses RC's Trade UI. Toggle on the Loot tab (on by default); `/kart owed` reopens it.

This guild runs KART as a raid requirement. On the default path, other raiders still need RCLootCouncil and WowUtils (addon + Bridge). The desktop **KART Companion** tray app is used privately by the maintainer only, to exchange the loot history with WowUtils. Raiders do not need it, and it is not the WowUtils Bridge.

### 8. Customization (Settings)
*   Colors, transparency, fonts. Windows and text fields close or deselect with ESC.
*   English and German. Minimap icon or Addon Compartment.
*   **Edit Mode** dims the world with a Done banner so every enabled module frame can be placed in town without changing saved locks.
*   In-game changelog panel; footer links for CurseForge, Wago and GitHub (copy-from box).
*   Version check: `/kart v`. Modular disable for the Buff Checker.

### 9. WoW Forever
The same folder loads there as **KART Forever**. What differs:
*   **Buff Checker:** Intellect, Stamina, Mark of the Wild and a paladin blessing in their vanilla ranks; food, flask or elixir, healthstone, durability. Any weapon oil or enchant counts, and a wand needs no scope. Advanced shows item level, oil, enchants and WowUtils.
*   **Auto combat log:** Raids and Dungeons.
*   **Break timer:** `/kartbreak <minutes>`, with or without a boss mod. Break pictures are a switch on Settings. A pull countdown closes the window. The end plays a sound, and a reload keeps the time that is left.
*   **CoTank:** vanilla taunts and defensives. The raid's Main Tank mark counts as a tank when nobody sets a role.
*   Loot council and loot history stay on retail.

## Requirements

*   **[Northern Sky Raid Tools](https://github.com/Reloe/NorthernSkyRaidTools)** — shared notes (Notes tab) and nicknames for auto-promote and the council list on both loot paths. A nickname that arrives late is picked up on its own. Character names still work when a nickname is absent.
*   **RCLootCouncil** — loot council on the default path. The KART path does not need it.
*   **WowUtils addon** — RC voting-frame columns.
*   **WowUtils Bridge** — WowUtils' data pipe (not the KART Companion tray app).

## Slash Commands

| Command | Description |
| :--- | :--- |
| `/kart` | Opens or closes the main configuration window. |
| `/kart version` (`/kart v`) | Requests the KART version from everyone in your current guild, raid, or party, and prints the responses. |
| `/kart taunt` | Asks the other tank to take over (Co-Tank). |
| `/kart owed` | Reopens the list of items you are still owed. |
| `/kart ench [raid]` | **Maintenance tool, not for regular play.** Prints enchant IDs for tier-table maintenance. |
| `/kart loot` | Raid leader: pick tradable items from your bags and open a council session for them. |
| `/kart council test` | Opens a solo loot-council session. `stop` ends it. It does not touch a real session. |
| `/kart council status` | One line: switch, test, session, awards, lead, sheet. |
| `/kart probe` | Measures this client and saves the reading. |
| `/kart help` (`/kart h`) | Prints this command list. |
| `/kartbreak <minutes>` | WoW Forever only. Starts a break timer for the raid; `0` ends it. |

## Installation
1. Download the `KeineAhnungRaidTools` folder.
2. Copy it into `_retail_\Interface\AddOns\` or `_forever_\Interface\AddOns\`. The same folder serves both. On Forever the addon list shows **KART Forever**; loot council and loot history stay on retail.
3. Start the game and enable the addon in the addon list.

## Contributors
*   **Author:** Kandera

## Third-party libraries
Bundled unmodified, each under its own license:

*   **[Ace3](https://www.wowace.com/projects/ace3)** (AceComm-3.0, CallbackHandler-1.0) — © Ace3 Development Team, BSD-style license.
*   **ChatThrottleLib** by Mikk — released into the Public Domain.

## License
This project is licensed under the MIT License - see the LICENSE.md file for details.

*Made for the guild "Keine Ahnung".*
