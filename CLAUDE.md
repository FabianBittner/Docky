# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# Docky – Arbeitsregeln

- macOS-App in Swift (SwiftUI, AppKit wo nötig, z. B. NSPanel). Mindestens macOS 15; neuere APIs (Liquid Glass) nur mit `if #available`.
- Swift Package: Logik im Library-Target `DockyCore` (ohne UI, mit Unit-Tests), App im Executable-Target `Docky`. `swift build` und `swift test` müssen laufen; ein Skript baut das `.app`-Bundle.
- Menüleisten-App (LSUIElement), keine Sandbox, Verteilung nur lokal. Keine Konten, Lizenzen, Telemetrie.
- Keine privaten APIs ohne ausdrückliche Begründung im PR; fehlt eine Berechtigung, bleibt die Funktion sichtbar mit Hinweis statt abzustürzen.
- Änderungen am Apple-Dock müssen vollständig rückgängig gemacht werden (beim Ausschalten, Beenden und nach Absturz beim nächsten Start).
- Nie ohne Bestätigung Dateien endgültig löschen.
- Eigener Name, eigenes Design, eigene Grafiken; keine Assets oder Texte anderer Apps übernehmen.
- UI-Sprache Deutsch und Englisch.
- Pro Issue nur dessen Umfang bauen.

Die Aufgaben sind GitHub-Issues (`gh issue view <n>`), abzuarbeiten in der Reihenfolge ihrer Nummern.

## Befehle

```sh
swift build                                   # Debug-Build
swift test                                    # alle Tests (Swift Testing, nicht XCTest)
swift test --filter DocumentStoreTests        # eine Suite
swift test --filter DocumentStoreTests/unknownItemTypeIsSkipped   # ein Test
scripts/build-app.sh                          # build/Docky.app (Release, ad-hoc signiert)
scripts/build-app.sh <Ziel.app>               # an einen anderen Ort
open build/Docky.app
```

Einen Linter oder Formatter gibt es nicht.

Gebaut wird nur mit den Command Line Tools: Das SwiftUI-Makro `@State` ist dort nicht verfügbar. View-Zustand gehört in ein `@Observable`-Objekt.

## Architektur

**Datenfluss.** `DockyDocument` (Leisten und globale Einstellungen) ist der gesamte persistente Zustand. Jede `DockBar` hat eigene Einträge und `DockBarSettings` und wird einzeln angezeigt. Leisten-UI ändert sie über `updateBar(id:)` und adressiert Einträge mit Leisten- plus Eintrags-ID (Eintrags-IDs wiederholen sich zwischen Leisten). `primaryBar` (die erste), `items` und die Eintragsbefehle des Dokuments sind nur für Launcher, Apple-Dock-Import, Apps-Tab, Allgemein und Menüleiste. `AppDelegate` besitzt das eine `AppModel`; die Views ändern per Binding direkt `model.document`. Dessen `didSet` speichert entprellt (500 ms) über `DocumentStore`, beim Beenden schreibt `flush()` synchron. Ziel ist `~/Library/Application Support/Docky/docky.json`.

**Dock.** `DockManager` besitzt alles App-Weite (Beobachter, Maus-Monitore, laufende Apps, Kürzel, Ordner-, Zwischenablage- und Hover-Fenster, Kacheln, 5-Sekunden-Takt) und je Leiste einen `DockController`. Der entscheidet über sein Fenster (Zeiger, Vollbild, offene Menüs) und fragt dafür `DockVisibility`; er meldet selbst keine Beobachter an, weil er mit der Leiste verschwindet. Welcher Bildschirm gilt, sagt `ScreenResolver` (ändert das Dokument nie), wo die Leisten ohne Überlappung stehen, `BarArrangement` (unabhängig von der Sichtbarkeit; Wunschmaße aus `DockState.demand`). Leisten am selben Rand stehen dort je in eigener Reihe in Dokumentreihenfolge und erscheinen gemeinsam (`BarArrangement.edgeGroup`). Der Modus `.appleDock` zählt als Rand (`DockMode.staysAtEdge`); `DockManager` setzt seine Seite auf die des Apple-Docks. `DockState` setzt aus gespeicherten Einträgen und laufenden Apps die `DockEntry`-Liste samt `DockLayout` zusammen; `DockView` zeichnet sie nur. Alle Mausereignisse (Klick, Ziehen, Scrollen, Kontextmenü, Dateien von außen) laufen über `DockContainerView`, deshalb haben die SwiftUI-Views darin keine eigenen Gesten. Entscheidungen gehören als reine Typen nach `DockyCore`. Ordnerfenster (`Folders/`) sind reines AppKit.

Ziehen zwischen Leisten läuft über `DockManager.dragOver` und `transferItem`; welche Kürzel aktiv sind, entscheidet `activeHotKeys()`.

**Flache Leiste.** `DockBarSettings.style == .slim` (nur am Rand und am Apple-Dock, sonst gelten Kacheln; `DockBar.isSlim`). Maße, offene Karte, Umriss und Zeigerlogik sind reine Typen in `SlimBar.swift` (`SlimExpansion`, `SlimHover`, `SlimOutline`); `SlimDockView` zeichnet, `SlimGlyph` zeigt je Widget-Art den einen Wert im Streifen, `DockWidget.detailed` wählt den Stil auf der Karte. Das Fenster ist in Ruhe nur so groß wie der Streifen und wächst erst beim Öffnen. Die Karte geht mit Abstand `SlimBar.cardGap` über dem Streifen auf; Streifen und Nachbarn bleiben, wo sie sind. Kein Hover-Fenster mit Einzelheiten, die Karte ist die ausführliche Fassung. Verläufe in Widgets als `.background { … }`, nicht `.background(Verlauf)`: Sonst zeichnet SwiftUI sie in verschobenen Kacheln an falscher Stelle. Screenshots mit `--render-slim <Ordner>`.

Die Vollbild-Erkennung (`FullScreenDetector`) beruht auf gemessenem Fensterverhalten, unter anderem auf dem Fenster des Apple-Docks. Wer das Apple-Dock verändert, muss sie prüfen.

**Widgets.** Ein Widget ist `DockWidget` (nicht `Widget`, das ist ein SwiftUI-Protokoll) mit eigenen Options-Typen in `DockyCore`. Eine neue Art braucht: Case in `WidgetKind` und `DockWidget`, beide Codable-Methoden in `DockItem`, `WidgetView`, `WidgetTemplate`, Editor, `DockWidget.detailed`, `SlimGlyph`, `DockManager.showDetails`/`hasDetails`. Datenquellen liegen im `WidgetHub` (`model.widgets`); sie arbeiten nur, solange jemand zusieht: Jede Oberfläche meldet ihren Bedarf mit `tick(_:consumer:)` und meldet ihn mit `pause(consumer:)` ab (`WidgetDemand` vereint ihn). Nur der Zwischenablage-Verlauf läuft unabhängig davon. `WidgetView` ohne `state` ist die Vorschau und zeigt Beispieldaten, ohne Quellen anzusprechen.

Jedes Widget gibt es in beiden Designs (`DockySettings.widgetDesign`): klassisch (Standard, Views
in `Widgets/Classic/` oder eine Verzweigung nach `design`) und „Instrument“. Nur Letzteres nutzt
`DesignTokens`, `InstrumentFont` und die Bausteine aus `Design/`, die Signalfarbe nur über
`Signal`. Breiten kommen aus `WidgetWidth` (quadratisch oder breit), keine eigenen Werte.
Screenshots mit `--render-widgets`
(`build/Docky.app/Contents/MacOS/Docky --render-widgets <Ordner>`, zeichnet ohne Daten oder System
anzufassen).

Widgets haben keine eigenen Gesten. Klickflächen stehen als Rechtecke in `DockyCore` (`MusicWidgetGeometry`), die View zeichnet an denselben Stellen.

**Dispatch-Widget.** Liest nur: Alle Anfragen an GitHub entstehen in `GitHubAPI` (nur `GET`, nur
api.github.com, auch nach Weiterleitungen). Was abgefragt werden darf, entscheiden
`DispatchSchedule` und `DispatchFetcher`; der Zwischenspeicher `dispatch.json` (0600) hält ETags.
`DispatchService` beginnt Anfragen nur bei sichtbarem Dock mit Dispatch-Widget oder auf Knopfdruck.

**Kurs-Widget.** Krypto über `KrakenPublicAPI` (nur `GET`, nur api.kraken.com unter `/0/public/`), Aktien und Devisen über `YahooChartAPI` (nur `GET`, nur query1/query2.finance.yahoo.com unter `/v8/finance/chart/`); beide haben `isAllowed`, die Sitzung in `TickerService` lehnt andere Weiterleitungen ab. Der einzige private Pfad ist `POST /0/private/Balance` in `KrakenPrivateAPI.balanceRequest`; Order, Auszahlungen und alles andere gibt es nicht und darf es nicht geben, das Signieren (`KrakenSignature`) bleibt `internal`. Der Schlüssel (Recht nur „Query Funds“) liegt nur im Schlüsselbund (`local.docky.Docky.kraken`, Format `KrakenCredentials.encoded`), von selbst höchstens einmal je Start ohne Dialog gelesen; Bestände und deren Preise bleiben im Speicher und stehen nie in `ticker.json` (nur öffentliche Kurse) oder `docky.json`. Das Depot wird nur für sichtbare Leisten mit `showsPortfolio` abgefragt. Zum Ausprobieren einen Ersatz-`TokenStore` oder einen eigenen Service-Namen verwenden.

**Kurzbefehl-Widget.** `ShortcutService` ruft `/usr/bin/shortcuts` nur über `CommandRunner` auf (mit offener Standardeingabe wartet das Programm ewig) und startet nur auf Klick. Sonne und Mond (`SkyWidget.swift`) werden offline berechnet.

**GIF-Suche.** Das GIF-Widget sucht bei Giphy (`GiphyAPI` in `DockyCore`: nur `GET`, nur giphy.com; `GifSearch` im Editor). Der API-Schlüssel liegt wie der GitHub-Token nur im Schlüsselbund (eigener Service) und wird nur auf Klick gelesen. Ein gewähltes GIF wird geladen, geprüft (`GIFLimits`) und als lokale Datei abgelegt; danach läuft alles wie bei einer eigenen Datei.

**Geheimnisse** wie der GitHub-Token (Eingabe im Bearbeiten-Fenster des Dispatch-Widgets, `GitHubAccountSections`, keine eigene Einstellungsseite) liegen nur im Schlüsselbund (`TokenStore`,
`KeychainTokenStore`), nie im Dokument, in Dateien oder Logs. Von selbst wird höchstens einmal je
Start und ohne Systemdialog gelesen; einen Dialog darf nur ein Klick auslösen (nach einem Neubau
mit Ad-hoc-Signatur fragt macOS erneut). Zum Ausprobieren einen Ersatz-`TokenStore` oder einen
eigenen Service-Namen verwenden.

**Einstellungen.** `SettingsView`: Seitenleiste nach `SettingsTab.groups`, je Seite eine `SettingsPage` (Kopf mit Symbol und Zweck). Bausteine in `SettingsKit.swift`: `Footnote`, `RowHint`, `WarningRow`, `ValueSlider` (zeigt immer den Wert), `ChoiceCards` mit Bildern aus `Illustrations.swift`. Keine eigenen Schriften oder Abstände je Seite; Kürzel nur auf der Seite „Tastenkürzel“. Screenshots aller Seiten mit `--render-settings <Ordner>`. Was auf der Seite „Leisten“ steht, gilt für die gewählte Leiste (auch „Laufende Apps“, `DockBarSettings.runningApps`); die Apps des Apple-Docks gehen in die Leisten nach `appleDockImportTarget`.

**Weitere Oberflächen.** `LauncherController` (Anordnung in `launcher.json`, nicht im Dokument),
`NoticeController` (kleine Pille unter der Menüleiste für kurze Hinweise; `NoticeCenter` beobachtet das
System, `preview` zeigt Beispiele) und `PlayerController` hängen wie das Dock an `AppModel.observe`.
`WidgetView` zeigt Widgets im Dock und im Launcher; ihre Daten kommen aus dem `WidgetContext`.
Eine Notch und ein Schreibtischbild gibt es nicht mehr und sollen es nicht geben.

**Aktualisieren.** `UpdateService` (`model.updates`) hält den Zustand und den Zeitplan. `Updater`
vergleicht den ins Info.plist geschriebenen Commit (`DockyCommit`) mit `origin/main`, spult im
Quellordner (`DockySourcePath`) vor und baut nach `build/update/Docky.app`; Befehle laufen über
`CommandRunner`. `BundleReplacer` startet ein Shell-Skript, das auf das Ende von Docky wartet und
das Bundle tauscht. Beendet wird nur über `NSApp.terminate`, damit das Apple-Dock zurückgesetzt wird.

**Systemzustand** ändern außer dem Apple-Dock nur die Tool-Bar und das Aktualisieren (Quellordner
und laufendes Bundle).

**Berechtigungen.** Neue brauchen einen Begründungstext in `scripts/build-app.sh`; der Code fragt
nur, wenn der Eintrag im Info.plist steht, und nur auf Wunsch des Benutzers.

**Aktualisieren ausprobieren** nur mit einem temporären Klon (Branch `main`, `origin` ein lokales
Bare-Repository), nie mit dem eigenen Checkout oder einem Worktree davon. `BundleReplacer` mit einer
Kopie des Bundles, eigenem `opener` und einer kurzlebigen Prozessnummer. Eine zweite laufende Docky
verändert echtes Apple-Dock und Datendatei; nur nach Rückfrage.

**Musik** läuft nur über `MusicProvider`. Player werden nie ungefragt gestartet oder nach Berechtigung gefragt (`MusicService.connect` ist die einzige Stelle).

**Zum Ausprobieren** nie die echte Zwischenablage (`ClipboardService(pasteboard:)`), den echten Papierkorb (`Trash(directory:)`) oder die Datendatei (`DocumentStore(fileURL:)`) verwenden.

**Apple-Dock.** Änderungen laufen nur über `AppleDockManager`: erst sichern, dann schreiben, die Sicherung erst nach nachgewiesener Wiederherstellung entfernen. Zum Ausprobieren `SystemDockPreferences(domain:restartsDock:)` mit einer Testdomäne verwenden, nie das echte Dock ohne Rückfrage ändern.

**Schutz der Datendatei.** `DocumentStore.load()` liefert neben dem Dokument einen `DocumentStatus`. Eine kaputte Datei wird umbenannt (`docky.corrupt-<Zeit>.json`), nie gelöscht. Stammt sie von einer neueren Schema-Version oder lässt sie sich nicht sichern, ist der Status read-only und es wird nichts geschrieben. `InfoTab` zeigt den passenden Hinweis.

**Schema erweitern.** Das Decodieren ist bewusst tolerant, und die Codable-Implementierungen sind von Hand geschrieben:

- Neues Feld je Leiste gehört in `DockBarSettings` (samt `CodingKeys`), Globales in `DockySettings`.
- Neues Feld in `DockySettings` oder `DockBarSettings`: auch in `init(from:)` mit Default-Fallback lesen, sonst geht es beim Laden verloren.
- Neue Eintragsart: `DockItemKind` plus `CodingKeys`, `TypeName` und beide Codable-Methoden in `DockItem`.
- Unlesbare Einträge werden beim Laden übersprungen und beim nächsten Speichern damit verworfen. Das trifft auch eine ältere App, die neue Arten bei gleicher Schema-Version liest.
- Inkompatible Änderung: `DockyDocument.currentSchemaVersion` erhöhen und einen `Migrator.Step` in den Default von `steps` in `Migrator.init` eintragen (`DocumentStore` nutzt `Migrator()` ohne Argumente). Vor dem ersten Überschreiben einer älteren Datei legt `DocumentStore` eine Kopie `docky.v<alt>-backup-<Zeit>.json` an (Status `.migrated`); gelingt das nicht, ist der Status read-only.

**Lokalisierung.** Texte immer mit `bundle: .docky` (`L10n.swift`) laden und in `de.lproj` und `en.lproj` pflegen. `Bundle.module` nicht direkt verwenden, das kann im `.app`-Bundle abstürzen.

**Bundle.** Das `Info.plist` (inklusive Versionsnummer) wird in `scripts/build-app.sh` erzeugt. Das Skript kopiert gezielt `Docky_Docky.bundle`; weitere Ressourcen-Bundles oder Plist-Einträge (etwa Berechtigungstexte) müssen dort ergänzt werden.

**Tests.** Testbar ist nur `DockyCore`. Tests arbeiten in eigenen temporären Verzeichnissen, nie im echten Application Support. Das `unsafeFlags`-Konstrukt in `Package.swift` ist nötig, damit Swift Testing auch nur mit den Command Line Tools gefunden wird.
