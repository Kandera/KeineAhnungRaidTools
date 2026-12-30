[English](https://github.com/Kandera/KeineAhnungRaidTools/blob/main/README.md) | **Deutsch**

# Keine Ahnung Raid Tools (KART)

Ein leichtgewichtiges, modulares World of Warcraft Addon für Raid- und Gruppenleiter. Einladungen, Bereitschaft, kompakte Raidlead-Leiste, Co-Tank, und ab 4.1 Load & Send der nächsten [Northern-Sky](https://github.com/Reloe/NorthernSkyRaidTools)-Shared-Note nach einem Kill.

## Funktionen

### 1. Automation
Alle automatischen Gruppen-Funktionen in einem Tab:
*   **Keyword-Invite:** Reagiert auf konfigurierbare Schlagworte (z. B. "inv", "+") auf den Kanälen, die du einschaltest: Flüstern, Battle.net, Gilde und Offizier. Gilde und Offizier sind standardmäßig aus, damit normaler Chat nicht einlädt. Wenn ein Stichwort passte, die Einladung aber nicht rausging, antwortet KART auf demselben Kanal (auch Battle.net).
*   **Auto-Promote:** Befördert vordefinierte Spieler zu Assistenten, sobald sie beitreten. Jeder Eintrag ist ein Charaktername oder ein NSRT-Nickname, gilt also auch nach einem Alt-Wechsel. Befördern wartet, bis der Kampf vorbei ist.
*   **Auto-Raid:** Wandelt die Gruppe in einen Schlachtzug um, sobald ein 6. Spieler um eine Einladung bittet; eine volle 5er-Gruppe bleibt eine Gruppe.

### 2. Raidlead-Leiste
Eine kompakte, verschiebbare Leiste:
*   **Schlachtzugs-Symbole** und **Welt-Marker.** Rechtsklick auf einen Marker in der Leiste löscht genau diesen Marker.
*   **Ready-Check** und ein nativer **Pull-Timer** (kein BigWigs/DBM; Standard 10 Sekunden). Der Knopf zeigt einen laufenden Countdown, ein Klick bricht ihn ab.
*   **Look:** Skalierung, Button-Größe, Deckkraft und Ebene (auch unter der Weltkarte). Optional automatisch im Kampf ausblenden. Optional Blizzards Raid-Manager ausblenden, solange die Leiste an ist; Northern Sky bleibt.
*   **Tastenbelegung** im Raidlead-Tab (Ready-Check, Welt-Marker löschen, Pull-Timer, Buff-Checker). Einmal gesetzt, funktionieren die Bindings auch während einer Kampfsperre.

### 3. Erweiterter Ready-Check
*   Wenn Spieler auf "Nicht bereit" klicken, wählen sie einen kurzen Grund (Bio, Trinken, 1 Min) oder Freitext. Der Lead sieht das im Chat und als Hinweis-Icon im Buff-Checker (voller Text beim Hovern).

### 4. Buff-Checker & KART Sync
Fenster zur Raid-Vorbereitung:
*   **Stat-Check:** Intelligenz, Ausdauer, Mal der Wildnis, Schlachtruf, Segen der Bronze und Himmelszorn. WoW Forever prüft andere Buffs, siehe Abschnitt 9.
*   **Verbrauchsgüter:** Essen, Fläschchen, Runen, plus **Gesundheitsstein** (Stein in den Taschen) und **Seelenstein**.
*   **Erweiterte Ansicht (Gear-Check):** Item-Level, fehlende Verzauberungen und Edelsteine, mit Tooltip für die Slots.
*   **Flüchtige Taschen (Erweitert):** wie viele Kessel-Tränke und Fläschchen jeder KART-Spieler hat (`Pot / Fläsch`). **Taschen-Check** fragt die Raid danach und schreibt nichts in den Chat. Die Fläschchen-Spalte in der Ready-Check-Ansicht bleibt die Aura.
*   **Waffenöl & KART Sync:** Versteckte Addon-Nachrichten lesen Öl auch, wenn der Spieler zu weit weg ist.
*   **Haltbarkeit** von jedem Raider, der KART hat. Wer KART nicht hat, braucht weiter *LibDurability*. **Bericht** postet fehlende Buffs in Raid oder Gruppe; Umschalt-Klick auf Posten flüstert Fläschchen und Essen an alle, denen etwas fehlt. Die Zahl neben dem Titel zählt, wem eins von beiden fehlt.
*   Öffnet sich bei einer Bereitschaftsabfrage. Lässt sich deaktivieren, um CPU zu sparen; der Hintergrund-Sync (Öl/ilvl/Gear für andere) bleibt an.
*   **Advanced** zeigt, ob RC, NSRT und WowUtils aktuell, veraltet oder fehlend sind. **Addon-Versionen prüfen** unter Settings schickt Raidern, die hinterherhinken, ein Fenster.
*   Der freie Slot unter Buff Check öffnet Rollenabfrage, Umwandeln und Ping-Einschränkung.

### 5. Co-Tank-Fenster
*   Aus, bis du es im Co-Tank-Tab einschaltest. Der Tab zeigt eine Vorschau in der Stadt. Der Testmodus lässt die erfundene Zeile nach dem Schließen stehen.
*   Live: Leben, Debuffs und Buffs des anderen Tanks. Optionale Gruppen-/Instanzfilter (Dungeons bleiben aus; Raids standardmäßig an); die Taunt-Anzeige und ihr Ton folgen ihnen auch. Entsperren zum Platzieren ohne Gruppe. Linksklick zielt den anderen Tank an.
*   Die Seite hat drei Reiter: **Co-Tank**, **Taunt & Swap** und **Meldungen**. Aussehen, Text und Auren öffnen sich in einem Begleitfenster (Balkentextur und optionaler Verlauf, LibSharedMedia wenn installiert).
*   Optional: **Taunt-Anzeige** auf dem Bildschirm, **Übernehmen**-Button und Taunt-Swap-Zeile. Die Zeile kann sich selbst vorlesen, höchstens eine Zeile alle 3 Sekunden. Das bleibt aus, bis du Sprache wählst. Die Anzeige kann eine Warnung spielen. Auf Retail piept der eigene Taunt mit, weil das Spiel nicht sagt, wer gespottet hat. Aus, bis du ihn einschaltest.
*   Optional: ein blinkender Hinweis **Keine Aggro**, wenn du Tank bist, im Kampf, und dein Ziel nicht von dir getankt wird. Aus, bis du es einschaltest. Im Bearbeiten-Modus platzieren.

### 6. NSRT Notes
Nach einem Kill — und wenn der Lead den Raid betritt — lädt KART die nächste Northern-Sky-**Shared-Note** und sendet sie, damit Heiler nicht auf dem vorherigen Boss hängen bleiben.
*   Die Notizen-Seite hat zwei Reiter: **Raid-Ablauf** (Operator, Boss-Reihenfolge, Teilen) und **Import & Einrichtung**. Geteilte Notizen fügst du auf dem zweiten ein. **Notizen löschen** neben Import leert die NSRT-Shared-Library und das Paste-Feld.
*   Die Liste startet in Encounter-Journal-Reihenfolge, danach Extra-Notizen. Ziehen zum Umsortieren (Zielzeile leuchtet), auslassen oder einen Boss anklicken, um dort zu starten. Ein Pull im normalen, heroischen oder mythischen Raid setzt den Start für den ganzen Raid auf diesen Boss, auch über einen angeklickten Boss. Ein ausgelassener Boss bleibt ausgelassen. Jede Zeile zeigt die Schwierigkeit. Außerhalb des Raids folgt sie der Raid-Einstellung der Gruppe, wenn die Normal, Heroisch oder Mythisch ist. Einladen und Entfernen tauschen den Roster dieses Bosses, gelesen aus der invitelist seiner NSRT-Notiz. Ein eingefügter einzelner Boss ersetzt nur diesen Boss; die anderen Notizen und Listen bleiben. Ein ausgegrauter Button heißt: Dieser Boss hat keine Liste.
*   Ein **Notiz-Operator** (oft Caller von draußen) besitzt die Liste, wenn er in der Gruppe ist, Assistent ist und nicht veraltet. Nur der Raidlead setzt den Operatornamen. Der Lead sendet, wenn der Operator fehlt oder kein KART hat.
*   **Teilen jetzt** wartet, solange der Raid im Kampf ist, auch wenn du draußen bist. In der Stadt gilt die veröffentlichte Schwierigkeit des Leads, kein lokales Raten. Die Statuszeile zeigt, wer senden würde.

### 7. Loot
Die Loot-Einstellungen sitzen im Reiter **Loot**, direkt unter Notizen und über Einstellungen.
Der Chip am Reiter zeigt **KART**, solange KARTs Loot-Council für diesen Raid an ist, **RC**, solange der Begleiter der Weg ist und RCLootCouncil geladen ist, und sonst **OFF**.
Ein Knopf **Loot-Historie** neben der Statuszeile öffnet die Historie bei KART, bei RC und wenn der Weg aus ist.
Die Seite hat drei Reiter. **Persönlich** enthält deine eigenen Schalter: Council-Loot passen, Trade-Erinnerung und Nicknames im RC-Fenster. **Council & Regeln** und **Antworten** bilden zusammen das Blatt, und ein Knopf sendet beide. Im Raid ändert sie nur der Raidlead, alle anderen sehen sie gesperrt. Der Raidlead startet auf „Council & Regeln“, ein Raider auf „Persönlich“.

Der Standardweg ist der RCLootCouncil-Begleiter. Der Raidlead kann das Blatt allein vorbereiten. Dabei geht nichts raus, und der raidweite Schalter bleibt, wie er war. Im Raid geht das gespeicherte Blatt raus, wenn dieser Lead es sendet, oder automatisch, sobald er den Raid leitet und jemand Neues dazukommt. Das automatische Senden ist eine persönliche Checkbox, standardmäßig an, und es läuft nicht in einer 5er-Gruppe. Es gibt kein Verteiler-Feld. Alle Council-Mitglieder können im Panel vergeben. Der Raidlead hat anfangs den Lead: Er führt die Vergabeliste und kann den Lead im Panel weitergeben.

Antwortknöpfe, die Council-Liste und vier Council-Regeln reisen mit dem Blatt. Jede Antwort hat einen Schalter **Notiz nötig**: Wer sie wählt, schreibt erst eine Notiz, und die Antwort geht mit ihr raus. Die Regeln, alle standardmäßig aus: Vergaben im Raid-Chat ansagen (der Lead postet, auf Englisch), das Council-Fenster allen Raidern zeigen, alle Raider abstimmen lassen (vergeben bleibt beim Council) und mehrere Stimmen pro Item erlauben. Eine laufende Session behält die Regeln, mit denen sie begann. Council-Mitglieder müssen beim Senden in der Gruppe sein, damit ihre Charaktere aufgelöst werden. Council-Loot passen ist persönlich und standardmäßig an: alle außer dem Raidlead passen diese Items, und der Raidlead würfelt sie ein und sammelt sie. Wer ein Senden verpasst hat, behält den vorherigen Weg bis zum nächsten. Der Client des Raidleads sendet erneut, wenn jemand Neues beitritt. Nach dem Senden nennt eine Chat-Zeile dem Lead, wie viele Council-Namen im Raid sind und welche fehlen.

#### Council-Fenster
Auf dem KART-Weg öffnet sich die Council-Session nach einem Bosskill im Gildenraid von selbst. Stirbt inzwischen ein weiterer Boss, öffnet sich seine Session, sobald der Lead die laufende beendet. Bleibt Loot ohne Session, öffnet der Raidlead mit `/kart loot` eine für die handelbaren Items in seinen Taschen. Das Council nutzt drei Fenster.
Das × lässt in jedem Fenster eine kleine Leiste stehen, solange dort etwas zu tun ist: eine Antwort, ein Drop zu vergeben oder ein Item zu übergeben. Beim Lead bleibt sie bis zum Ende der Session. Ist das erledigt, geht die Leiste weg. Auf der Council- und der Handelsleiste schließt ein zweites × sie, und `/kart council` öffnet die Fenster wieder.
Das Loot-Fenster zeigt jeden Drop mit den Antwortknöpfen, und Escape lässt es offen. Solange das Council an ist, öffnet sich Blizzards eigenes Beutefenster nicht von selbst.
Das Council-Fenster zeigt die Drops und die Kandidaten. Escape blendet es aus, und wer nur zuschaut, schließt es mit einem ×. Nur der Minimieren-Knopf wird gemerkt. Ein Historie-Knopf in der Fußleiste öffnet die Loot-Historie und bleibt nach dem Session-Ende. Die Loot-Historie nutzt denselben Rahmen, minimiert auf einen Zähler und exportiert JSON in einem eigenen Dialog. Bei Vergaben auf dem KART-Weg öffnet ein Klick auf eine Zeile mit Datum in der Akzentfarbe alle Bewerber: Antwort, Wunsch, Notiz, Tier-Teile und Stimmen, der Gewinner oben. Nur Lead und Council speichern sie, und der Export enthält sie nicht. Eine größere Schrift vergrößert Spalten, Knöpfe und Seitenzahl, ohne sie abzuschneiden, und zeigt Bonus Loot, Personal Loot auf Englisch oder Deutsch und einen leeren Grund als BonusLoot, PersoLoot und No Reason. Leert der Raidleiter die Historie, ist sie bei allen im Raid weg; wer nicht da ist, behält seine.
Mit Rechtsklick auf einen Kandidaten ändert ein Council-Mitglied dessen Antwort; die Notiz bleibt, und ein Stern mit Tooltip zeigt, wer sie gesetzt hat.
Mit WowUtils zeigt eine Spalte Wunsch, was jeder Kandidat für dieses Item auf dieser Schwierigkeit eingetragen hat; im Tooltip stehen Notiz und Sim-Gewinn.
Die Tier-Spalte wird grün („3>4“), wenn der Drop das 2er- oder 4er-Set voll macht; für Tier-Token außer dem Slumbering Coil Curio muss RCLootCouncil installiert sein.
Dasselbe Menü vergibt oder korrigiert einen Drop als Entzaubern, Banking oder Nichts, und Historie und Export zeigen statt der Antwort das englische Wort (Disenchant, Banking, Nothing).
Das Handelsfenster gruppiert nach Gewinner, legt die Items auf dem KART-Pfad ins Blizzard-Fenster und schließt ein paar Sekunden nach der letzten Übergabe. Übergeben ist eine Zeile erst, wenn ihr Gewinner das Item hat. Ein Item, das du noch nicht übergeben hast, bleibt nach dem nächsten Boss und nach einem Reload drin, bis vier Stunden nach seinem Kill; per Rechtsklick lässt du es ungehandelt. Ohne offene Übergabe steht dort, dass es wartet. Ein Rezept, das nicht gebunden ist, bleibt handelbar, und ein Chatlink-Klick folgt der Taste, die du dafür gelegt hast. Ein bis zum Anlegen kontogebundenes Item bleibt gesperrt, eine Zeile sperrt, wenn die Handelsfrist um ist, und das Panel-Icon folgt der Chatlink-Taste.

Auf dem RC-Weg **[RCLootCouncil](https://www.curseforge.com/wow/addons/rclootcouncil) installieren** für Session, Abstimmung, Trade-UI und Loot-Historie. **WowUtils** (Addon + Bridge) malt Sim-Spalten ins RC-Abstimmungsfenster. Der KART-Weg braucht RCLootCouncil nicht.

KART ergänzt drei Hooks auf dem RC-Weg:

*   **Council per Nickname:** Im Loot-Reiter trägt der Raidlead Council als NSRT-Nicknames (oder Charakternamen) ein. KART schreibt nur die GUIDs von Mitgliedern, deren aktueller Alt im Raid steht, in RCs Council-Liste. Solange keiner der eingetragenen Namen in der Gruppe ist, bleibt RCs Liste, wie sie war.
*   **Award-Weiterleitung:** Council klickt Award in RC; KART flüstert dem Raidlead, dessen Client RCs `Award()` aufruft, während der Lead weiter handelt.
*   **Trade-Erinnerung für Gewinner:** Wenn du ein Item gewinnst, listet ein kleines Fenster, was dir noch zusteht, damit du zum Lead laufen kannst. Eine Zeile fällt weg, sobald du das Item im Trade wirklich bekommst. Der Lead nutzt weiter RCs Trade-UI. Schalter im Loot-Reiter (standardmäßig an); `/kart owed` öffnet die Liste erneut.

In dieser Gilde ist KART raidpflichtig. Auf dem Standardweg brauchen die anderen weiterhin RCLootCouncil und WowUtils (Addon + Bridge). Die Desktop-App **KART Companion** nutzt nur der Maintainer privat, um die Loot-Historie mit WowUtils auszutauschen. Raider brauchen sie nicht, und sie ist nicht die WowUtils-Bridge.

### 8. Anpassung (Settings)
*   Farben, Transparenz, Schriftarten. Fenster und Textfelder schließen oder abwählen mit ESC.
*   Deutsch und Englisch. Minimap-Icon oder Addon Compartment.
*   **Bearbeiten-Modus** dunkelt die Welt ab mit einem Fertig-Banner, damit jedes eingeschaltete Modul-Fenster in der Stadt platziert werden kann, ohne gespeicherte Sperren zu ändern.
*   Changelog-Panel im Spiel; Footer-Links für CurseForge, Wago und GitHub (Box zum Kopieren).
*   Versionscheck: `/kart v`. Buff-Checker lässt sich deaktivieren.

### 9. WoW Forever
Derselbe Ordner lädt dort als **KART Forever**. Was anders ist:
*   **Buff-Checker:** Intelligenz, Ausdauer, Mal der Wildnis und ein Paladin-Segen in ihren Vanilla-Rängen; Essen, Fläschchen oder Elixier, Gesundheitsstein, Haltbarkeit. Jedes Waffenöl und jede Verzauberung zählt, ein Zauberstab braucht kein Zielfernrohr. Advanced zeigt Itemlevel, Öl, Verzauberungen und WowUtils.
*   **Auto-Combat-Log:** Raids und Dungeons.
*   **Pausentimer:** `/kartbreak <Minuten>`, mit oder ohne Bossmod. Die Pausenbilder sind ein Schalter in den Einstellungen. Ein Pull-Countdown schließt das Fenster. Am Ende kommt ein Ton, und ein Reload behält die Restzeit.
*   **CoTank:** Vanilla-Spotts und -Defensives. Die Main-Tank-Markierung im Raid zählt als Tank, wenn niemand eine Rolle setzt.
*   Loot Council und Loot-Historie bleiben auf Retail.

## Voraussetzungen

*   **[Northern Sky Raid Tools](https://github.com/Reloe/NorthernSkyRaidTools)** — Shared Notes (Notes-Tab) und Nicknames für Auto-Promote und die Council-Liste auf beiden Loot-Wegen. Ein Nickname, der spät ankommt, wird von selbst übernommen. Charakternamen gelten, wenn kein Nickname da ist.
*   **RCLootCouncil** — Loot Council auf dem Standardweg. Der KART-Weg braucht es nicht.
*   **WowUtils-Addon** — Spalten im RC-Abstimmungsfenster.
*   **WowUtils-Bridge** — WowUtils-Datenpipe (nicht die KART-Companion-Tray-App).

## Slash-Befehle

| Befehl | Beschreibung |
| :--- | :--- |
| `/kart` | Hauptfenster öffnen oder schließen. |
| `/kart version` (`/kart v`) | KART-Version von Gilden-/Raid-/Gruppenmitgliedern abfragen. |
| `/kart taunt` | Bittet den anderen Tank zu übernehmen (Co-Tank). |
| `/kart owed` | Liste der dir noch zustehenden Items erneut öffnen. |
| `/kart ench [raid]` | **Wartungswerkzeug.** Enchant-IDs für Tabellenpflege ausgeben. |
| `/kart loot` | Raidlead: handelbare Items aus den eigenen Taschen auswählen und dafür eine Council-Session öffnen. |
| `/kart council test` | Öffnet allein eine Loot-Council-Session. `stop` beendet sie. Eine echte Session bleibt unberührt. |
| `/kart council status` | Eine Zeile: Schalter, Test, Session, Vergaben, Lead, Blatt. |
| `/kart probe` | Misst diesen Client und speichert die Messung. |
| `/kart help` (`/kart h`) | Diese Befehlsliste. |
| `/kartbreak <Minuten>` | Nur WoW Forever. Startet einen Pausentimer für den Raid; `0` beendet ihn. |

## Installation
1. Lade den Ordner `KeineAhnungRaidTools` herunter.
2. Kopiere ihn nach `_retail_\Interface\AddOns\` oder `_forever_\Interface\AddOns\`. Derselbe Ordner bedient beide. Auf Forever heißt das Addon in der Liste **KART Forever**; Loot Council und Loot-Historie bleiben auf Retail.
3. Starte das Spiel und aktiviere das Addon in der Addon-Liste.

## Mitwirkende
*   **Autor:** Kandera

## Fremde Bibliotheken
Unverändert mitgeliefert, jede unter ihrer eigenen Lizenz:

*   **[Ace3](https://www.wowace.com/projects/ace3)** (AceComm-3.0, CallbackHandler-1.0) — © Ace3 Development Team, BSD-artige Lizenz.
*   **ChatThrottleLib** von Mikk — gemeinfrei (Public Domain).

## Lizenz
Dieses Projekt lizenziert unter der MIT-Lizenz - siehe die LICENSE.md Datei für Details.

*Erstellt für die Gilde "Keine Ahnung".*
