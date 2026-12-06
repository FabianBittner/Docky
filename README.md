# Docky

**Ein eigenständiges Dock für macOS – mit Widgets, Vollbild-Launcher und Notch.**

Docky ersetzt oder ergänzt das Apple-Dock durch eine frei konfigurierbare Leiste: Apps, Ordner,
Dateien, Systemelemente und Live-Widgets stehen nebeneinander, am Bildschirmrand oder frei
schwebend. Dazu kommen ein Vollbild-Launcher, eine interaktive Notch, ein Verlauf der
Zwischenablage und eine Musiksteuerung. Docky läuft als Menüleisten-App, lokal und ohne Konto,
Lizenz oder Telemetrie.

![Plattform](https://img.shields.io/badge/macOS-15%2B-black) ![Swift](https://img.shields.io/badge/Swift-6-orange) ![Verteilung](https://img.shields.io/badge/Verteilung-lokal-lightgrey)

---

## Inhalt
- [Funktionen](#funktionen)
- [Installation](#installation)
- [Erste Schritte](#erste-schritte)
- [Einstellungen im Überblick](#einstellungen-im-überblick)
- [Aktualisieren](#aktualisieren)
- [Datenschutz und Netzzugriffe](#datenschutz-und-netzzugriffe)
- [Berechtigungen](#berechtigungen)
- [Daten und Sicherheit](#daten-und-sicherheit)
- [Grenzen](#grenzen)
- [Entwicklung](#entwicklung)

## Funktionen

| Bereich | Was Docky bietet |
|---|---|
| **Dock** | Apps, Finder-Ordner mit Vorschau, App-Ordner, Dateien, Trennstriche und Systemelemente (Finder, Downloads, Programme, Zwischenablage, Papierkorb). Am Rand (unten, links, rechts, oben) oder frei schwebend, je Monitor gemerkt. Mehrere Leisten mit eigenem Bildschirm und eigener Ausrichtung. |
| **Apple-Dock** | Parallel betreiben, automatisch ausblenden oder unterdrücken; angeheftete Apps übernehmen. Jede Änderung wird gesichert und beim Ausschalten, Beenden und nach einem Absturz vollständig zurückgenommen. |
| **Widgets** | Uhr, Wetter, System (CPU, RAM, Temperatur), Musik, Kalender, Pomodoro, GIF (eigene Datei oder Suche bei Giphy), Hintergrundbild, Tool-Bar, ÖPNV-Abfahrten (Berlin/Brandenburg), Dispatch (GitHub-Issues und PRs), Akku. Zwei Breiten, zwei Designs. |
| **Launcher** | Vollbild-Raster mit Ordnern und Kategorien, Suche über Apps, Dateien, Zwischenablage und Emoji, eingebauter Rechner, eigene Hintergründe bis hin zu Video und Live-Wetter. |
| **Notch** | An der Kameraaussparung bzw. als Pille: Widgets, Ablage mit AirDrop, Zwischenablage, Timer, Musik und Hinweise (Akku, Bluetooth, Termine). |
| **Zwischenablage** | Durchsuchbarer Verlauf mit Ausschlussliste für Apps und Screenshot-Ordner; standardmäßig aus. |
| **Musik** | Spotify und Apple Music steuern, Vollbild-Player mit Leuchtrand zum Takt. |
| **Aussehen** | Hell, dunkel oder systemweit; Hintergründe, Farbpaletten (auch aus einem Foto erzeugt), Presets und Schreibtischbild. |

### Widget-Designs
Unter **Einstellungen → Aussehen** gilt ein Design für alle Widgets und Dock-Kacheln:

- **Klassisch** (Standard): farbige Ringe, Verläufe, runde Schrift.
- **Instrument**: ruhige, matte Flächen, je Widget ein dominanter Wert in schmalen
  Tabellenziffern und thematische Anzeigen (Segmentbalken, Zellen, Anzeigetafel). Eine einzige
  Signalfarbe (Bernstein) erscheint nur, wenn sie etwas bedeutet – etwa bei hoher Last oder
  veralteten Daten.

Beide berücksichtigen „Kontrast erhöhen“ und „Bewegung reduzieren“. Widgets sind quadratisch
oder breit, damit sie auch im senkrechten Dock bündig stehen.

## Installation

Voraussetzungen: macOS 15 oder neuer, Swift 6 (Xcode oder nur die Command Line Tools).

```sh
git clone <repo> && cd Docky
scripts/build-app.sh            # erzeugt build/Docky.app (Release, ad-hoc signiert)
open build/Docky.app
```

Mit `scripts/build-app.sh ~/Applications/Docky.app` landet die App an einem anderen Ort. Soll
Docky beim Anmelden starten, lässt sich das unter **Einstellungen → Allgemein** einschalten.

## Erste Schritte

- **Einblenden:** Zeiger an den Bildschirmrand, an dem das Dock steht (anfangs unten), oder
  <kbd>⌃⌥⌘D</kbd>. Ein erneutes Öffnen der laufenden App zeigt die Einstellungen.
- **Einträge:** Apps aus dem Finder ins Dock ziehen oder über das Kontextmenü hinzufügen; durch
  Ziehen sortieren. Eine App auf eine andere gezogen ergibt einen App-Ordner, eine Datei auf eine
  App gezogen wird damit geöffnet.
- **Widgets:** Kontextmenü → „Widgets…“ öffnet die Galerie; „Widget bearbeiten…“ ändert Stil und
  Optionen. Von jeder Art sind mehrere möglich.
- **Kontextmenü:** enthält außerdem Systemelemente, die Dock-Einstellungen, „Dock ausblenden“ und
  „Docky beenden“.
- **Kürzel:** Launcher <kbd>⌘4</kbd>, Zwischenablage <kbd>⌃⌥⌘V</kbd>; alle änderbar.

## Einstellungen im Überblick

| Reiter | Inhalt |
|---|---|
| Allgemein | Dock ein/aus, bei der Anmeldung starten, Tastenkürzel |
| Dock | Modus (am Bildschirmrand mit Wahl des Rands, oder frei schwebend mit horizontaler/vertikaler Ausrichtung), Größe, maximale Länge, laufende Apps, Namen unter Symbolen |
| Aussehen | Erscheinung, Widget-Design, Hintergründe, Paletten, Presets, Schreibtischbild |
| Apple-Dock | Verhalten des Apple-Docks, Apps übernehmen |
| Musik | Player verbinden, Vollbild-Player, Leuchtrand |
| Zwischenablage | Verlauf, Kürzel, Limit, ausgeschlossene Apps, Screenshot-Ordner |
| Launcher | Kürzel, Bildschirmecke, Aussehen, Ordnerraster, zusätzliche App-Ordner |
| Notch | Verhalten je Bildschirm, Ruheanzeige, Hinweise, Startseite |
| GitHub | Token für das Dispatch-Widget (nur Schlüsselbund) |
| Info | Version, Status der Datendatei, Aktualisieren |

## Aktualisieren

Docky merkt sich beim Bauen Quellordner und Commit. Beim Start, stündlich und nach dem
Ruhezustand prüft es `origin/main`. Gibt es Neues, erscheint unter **Einstellungen → Info**
„Aktualisieren und neu starten“. Installiert wird nur auf Klick: Docky spult `main` im
Quellordner vor, baut nach `build/update/Docky.app`, prüft das Ergebnis und tauscht die laufende
App aus. Scheitert ein Schritt, bleibt die bisherige App erhalten.

Voraussetzungen: Der Quellordner ist ein sauberer Git-Checkout auf `main`, `git fetch` gelingt
ohne Rückfrage, und der Ordner der App ist beschreibbar. Docky verwirft, stasht oder überschreibt
nichts und wechselt keinen Branch.

## Datenschutz und Netzzugriffe

Docky sendet nur, was eine eingeschaltete Funktion braucht:

| Dienst | Wofür | Was gesendet wird |
|---|---|---|
| [Open-Meteo](https://open-meteo.com) | Wetter | Suchbegriff, Koordinaten des gewählten Orts |
| [v6.bvg.transport.rest](https://v6.bvg.transport.rest), ersatzweise [v6.vbb.transport.rest](https://v6.vbb.transport.rest) | Abfahrten | Suchbegriff, gewählte Haltestelle (inoffizielle Dienste) |
| `api.github.com` | Dispatch-Widget | nur lesende Abfragen für die gewählten Repos, mit Fine-grained Token aus dem Schlüsselbund |
| Spotify | Cover | Bildadresse des laufenden Titels |
| `origin` des Quellordners | Aktualisieren | `git fetch`, stündlich |

Keine Telemetrie, keine Konten, keine Analyse.

## Berechtigungen

Docky fragt erst, wenn eine Funktion eine Berechtigung braucht. Fehlt sie, bleibt die Funktion
sichtbar und zeigt einen Hinweis. Weil das Bundle ad-hoc signiert ist, kann macOS Freigaben nach
einem Neubau erneut verlangen.

| Berechtigung | Wofür |
|---|---|
| Dateien und Ordner | Ordnerinhalte, Downloads, Screenshots |
| Festplattenvollzugriff | Papierkorb ansehen und zurücklegen |
| Bedienungshilfen | Safari-Fenster, Bildschirm sperren, Ansicht der Aktivitätsanzeige |
| Systemaudio aufnehmen | Leuchtrand zum Takt (nur Pegel, standardmäßig aus) |
| Bluetooth | Geräte-Hinweise und Akku-Widget (standardmäßig aus) |
| Kalender | Kalender-Widget, Termin-Hinweise |
| Automation | Spotify, Apple Music, Dunkelmodus |
| Aus anderen Apps einsetzen | Verlauf der Zwischenablage |

## Daten und Sicherheit

Alles liegt in `~/Library/Application Support/Docky/`:

- `docky.json` – Leisten, Einträge und Einstellungen. Eine beschädigte Datei wird als
  `docky.corrupt-<Zeit>.json` aufgehoben, nie gelöscht; vor einer Schema-Migration entsteht eine
  Sicherung. Stammt die Datei von einer neueren Version, schreibt Docky nichts.
- `apple-dock-backup.json`, `wallpaper-backup.json` – Sicherungen der Systemeinstellungen, bis
  sie nachweislich wiederhergestellt sind.
- `launcher.json`, `shelf.json`, `pomodoro.json`, `countdown.json` – weitere Zustände.
- `weather.json`, `transit.json`, `dispatch.json` – Zwischenspeicher (Dispatch enthält
  Issue-Titel, nie den Token).
- `Icons/`, `Backgrounds/`, `GIFs/`, `LauncherBackgrounds/`, `Wallpapers/`, `Clipboard/` – selbst
  gewählte Dateien und der Verlauf der Zwischenablage.

Dateien werden nie ohne Bestätigung endgültig gelöscht.

## Grenzen

- **Private Schnittstellen:** nur eine, begründet: Die Chiptemperatur kommt über
  `IOHIDEventSystemClient`, weil macOS sie sonst nur mit Administratorrechten herausgibt. Fällt
  sie nach einem Update aus, zeigt das Widget den Wärmezustand.
- **Deshalb nicht möglich:** Pinch-Geste, Bildschirmhelligkeit, Fokus-Status und Nachrichten in
  der Notch.
- **Zubehör-Akkus:** Apple-Maus, -Tastatur und -Trackpad über die (undokumentierte) IORegistry;
  andere Bluetooth-Geräte, vor allem Kopfhörer, ohne Wert. iPhone, iPad und Watch fehlen.
- **Schreibtischbild** nur für den sichtbaren Space; „Bei Aufnahme ausblenden“ beachten nicht
  alle Aufnahmeprogramme.

## Entwicklung

```sh
swift build                                   # Debug-Build
swift test                                    # Tests (Swift Testing)
swift test --filter TransitTests              # eine Suite
scripts/build-app.sh                          # App-Bundle bauen
build/Docky.app/Contents/MacOS/Docky --render-widgets <Ordner>   # alle Widgets als PNG
```

**Aufbau:** Das Swift Package trennt die Logik im Library-Target `DockyCore` (ohne UI, mit
Unit-Tests) von der App im Executable-Target `Docky` (SwiftUI, AppKit für Fenster wie `NSPanel`).
Der gesamte persistente Zustand ist ein `DockyDocument`, das tolerant decodiert und versioniert
migriert wird. Änderungen am Apple-Dock laufen ausschließlich über `AppleDockManager`
(sichern → schreiben → nachweislich wiederherstellen).

**Arbeitsweise:** Aufgaben sind GitHub-Issues und werden in der Reihenfolge ihrer Nummern
umgesetzt, je Issue ein Pull Request. Architektur, Konventionen und Regeln für Erweiterungen
stehen in [`CLAUDE.md`](CLAUDE.md). Die Oberfläche ist zweisprachig (Deutsch, Englisch).

Docky hat eigenen Namen, eigenes Design und eigene Grafiken; es übernimmt keine Assets oder Texte
anderer Apps.

**Unterstützen:** Docky ist ein Hobbyprojekt. Wenn es dir gefällt, freue ich mich über einen Kaffee auf [Ko-fi](https://ko-fi.com/fabianbittner).
