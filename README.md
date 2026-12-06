# Docky

Eigenes Dock für macOS: Leiste mit Apps, Ordnern, Systemelementen und Widgets, dazu ein
Vollbild-Launcher und eine Notch. Funktional angelehnt an bekannte Launcher-Apps, mit eigenem Namen, Design und eigenen Grafiken.

## Umfang
- Dock: Basis, Anordnen, frei schwebend, Umgang mit dem Apple-Dock, Apps, Ordner, Dateien, Systemelemente
- Aussehen: Hintergründe, Farbpaletten, Presets
- Widgets: Uhr, Wetter, System, Musik, Kalender, Pomodoro, GIF, Katzen, Hintergrundbild, Tool-Bar,
  Abfahrten (VBB), Dispatch (GitHub), Akku
- Zwischenablage-Verlauf und Screenshots
- Vollbild-Launcher: Raster, Ordner, Kategorien, Suche, Rechner, Emoji, Aussehen, Widgets
- Notch bzw. Pille: Widgets, Ablage mit AirDrop, Zwischenablage, Timer, Musik, Hinweise
- Musiksteuerung (Spotify, Apple Music), Vollbild-Player und Leuchtrand

## Widget-Design
Unter Einstellungen → Aussehen wählt man für alle Widgets und Dock-Kacheln gemeinsam eines von zwei
Designs. „Klassisch“ (Standard) arbeitet mit farbigen Ringen, Verläufen und runder Schrift.
„Instrument“ folgt der Leitidee: ruhige, matte Flächen, je Widget ein
dominanter Wert in schmalen Tabellenziffern und Anzeigen, die zum Thema passen (Segmentbalken,
Zellen, Anzeigetafel, Kursband). Die eine Signalfarbe (Bernstein) erscheint nur, wenn sie etwas
bedeutet, etwa bei hoher Last, laufender Fokusrunde, „heute“ oder veralteten Wetterdaten.
„Kontrast erhöhen“ und „Bewegung reduzieren“ aus den Systemeinstellungen werden beachtet.
Widgets gibt es in zwei Breiten: quadratisch oder breit (drei Symbolgrößen), damit sie auch im Dock
links oder rechts bündig stehen.
`Docky --render-widgets <Ordner>` zeichnet alle Vorlagen in beiden Designs hell und dunkel als PNG.

## Bauen
Benötigt macOS 15 oder neuer und Swift 6 (Xcode oder Command Line Tools).

```sh
swift build              # Debug-Build
swift test               # Tests
scripts/build-app.sh     # erzeugt build/Docky.app (Release, ad-hoc signiert)
scripts/build-app.sh ~/Applications/Docky.app   # an einen anderen Ort, der Name endet auf .app
open build/Docky.app
```

Docky erscheint nur in der Menüleiste; erneutes Öffnen der laufenden App zeigt die Einstellungen. Das Dock blendet sich ein, wenn der Zeiger dort den
Bildschirmrand berührt, wo es steht (anfangs unten), oder mit ⌃⌥⌘D (änderbar unter Einstellungen → Allgemein).

Einträge lassen sich durch Ziehen sortieren. Apps zieht man aus dem Finder ins Dock oder fügt sie
über das Kontextmenü hinzu; eine Datei, auf eine App gezogen, wird mit ihr geöffnet.

Unter Einstellungen → Dock steht das Dock unten, links, rechts oder oben (unter Menüleiste und
Notch); seitlich ist es senkrecht, blendet sich an diesem Rand ein und ist so breit wie das
breiteste Widget.
Dort lässt es sich auch frei schwebend aufstellen und am Griff links
verschieben; jede Position gilt je Monitor. Andere Fenster können das schwebende Dock überdecken;
das Tastenkürzel holt es nach vorn.

Enthält die Datendatei mehrere Leisten, bekommt jede ein eigenes Fenster (anlegen lassen sie sich
in der App noch nicht). Je Leiste wählt man Rand, Ausrichtung (Anfang, Mitte, Ende), Bildschirm
und, ob sie bei abgestecktem Bildschirm verschwindet oder auf den Hauptbildschirm ausweicht.
Leisten weichen einander aus; gleiche Kürzel schalten sie gemeinsam.

Unter Einstellungen → Apple-Dock lässt sich das Apple-Dock ausblenden oder unterdrücken und seine
angehefteten Apps übernehmen. Die ursprünglichen Einstellungen stehen solange in
`apple-dock-backup.json` neben der Datendatei; beim Beenden werden sie wiederhergestellt.

Zieht man eine App auf eine andere, entsteht ein App-Ordner. Finder-Ordner zeigen ihren Inhalt mit
Vorschaubildern in einem Fenster über dem Dock.

Über das Kontextmenü kommen Systemelemente ins Dock (Finder, Downloads-Stapel, Programme,
Zwischenablage, Papierkorb) und über „Widgets…“ die Galerie mit Uhr, Wetter, System und Musik.
Ein Klick auf ein System-Widget
öffnet die Aktivitätsanzeige in der passenden Ansicht (ohne Bedienungshilfen wird sie dafür neu
gestartet). Von jeder Widget-Art sind mehrere möglich; „Widget bearbeiten…“ ändert Stil und Einstellungen.

Der Verlauf der Zwischenablage ist ausgeschaltet, bis man ihn einschaltet, und öffnet sich über
den Dock-Eintrag oder mit ⌃⌥⌘V.

Unter Einstellungen → Aussehen stehen Hintergründe, Farbpaletten und Presets, dazu das
Hintergrundbild für den Schreibtisch. Solange es eingeschaltet ist, setzt Docky es beim Start,
bei geänderten Bildschirmen und auf Wunsch stündlich neu, auch ohne das Widget im Dock.

## Aktualisieren
Docky merkt sich beim Bauen den Quellordner und den Commit. Beim Start, stündlich und nach dem
Ruhezustand (falls überfällig) holt es `origin/main`. Fehlen der laufenden App Commits, erscheint
unter Einstellungen → Info „Aktualisieren und neu starten“, und der Reiter bekommt ein anderes
Symbol. Dort lässt sich auch von Hand prüfen. Installiert wird nur auf Klick: Docky spult `main`
im Quellordner vor, baut nach `build/update/Docky.app`, prüft das Ergebnis, beendet sich, tauscht
die laufende App an ihrem Ort aus und öffnet sie wieder. Scheitert etwas, bleibt die bisherige
App erhalten bzw. wird wiederhergestellt.

Voraussetzungen: Der Quellordner ist ein Git-Checkout auf `main` ohne nicht committete Änderungen,
`git fetch` gelingt ohne Rückfrage (SSH-Schlüssel im Agenten oder gespeicherte Zugangsdaten) und
der Ordner der App ist beschreibbar. Docky verwirft, stasht oder überschreibt nichts und wechselt
keinen Branch. Wird der Quellordner verschoben, einmal neu bauen. Bei `swift run` fehlt die
Funktion. Weil jeder Neubau neu ad-hoc signiert ist, kann macOS danach Freigaben erneut verlangen.

## Launcher
Öffnet mit ⌘4, über die Menüleiste, einen Dock-Eintrag oder eine Bildschirmecke (Einstellungen →
Launcher). Das Kürzel gilt in allen Apps und lässt sich ändern oder abschalten. Tippen sucht,
Tab wechselt zwischen Apps, Dateien, Zwischenablage und Emoji, Esc schließt.

## Notch
Sitzt an der Kameraaussparung, auf anderen Bildschirmen als Pille, und klappt beim Klick auf
(wahlweise beim Darüberfahren). Unter Einstellungen → Notch je Bildschirm abschaltbar.

## Akku-Widget
Zeigt den Akku des Mac und von Zubehör als Zellen, den niedrigsten Stand zuerst: klein das
dringendste Gerät, breit eine Zelle je Gerät samt Restzeit und Verlauf der letzten Stunde. Die
Warnschwellen sind die der Notch-Hinweise und lassen sich auch im Widget-Editor ändern. Gemessen
wird nur, solange das Widget zu sehen ist (höchstens alle 30 Sekunden); der Verlauf bleibt im
Speicher und hat deshalb Lücken.

## Grenzen
- Akkustände von Zubehör: Maus, Tastatur und Trackpad von Apple liest Docky aus der IORegistry.
  Deren Eigenschaften sind nicht dokumentiert und können nach einem macOS-Update ausfallen. Den
  Ladezustand gibt es nur, wenn macOS ein Gerät als Stromquelle meldet. Verbundene
  Bluetooth-Geräte erscheinen ohne eigene Quelle mit „keine Angabe“, denn dafür hat macOS keine
  öffentliche Schnittstelle; das betrifft vor allem Kopfhörer. Reine Bluetooth-LE-Geräte fehlen
  womöglich ganz. iPhone, iPad, Apple Watch und USV zeigt das Widget nicht.
- Die Chiptemperatur liest Docky über eine private Schnittstelle (`IOHIDEventSystemClient`),
  weil macOS Grad-Werte sonst nicht ohne Administratorrechte herausgibt. Nach einem
  macOS-Update kann das ausfallen; dann zeigt das Widget den Wärmezustand.
- Sonst keine privaten APIs. Deshalb fehlen die Pinch-Geste, die Bildschirmhelligkeit, der Fokus-Status
  und Nachrichten in der Notch.
- Das Hintergrundbild lässt sich nur für den sichtbaren Space setzen.
- „Bei Aufnahme ausblenden“ wird nicht von allen Aufnahmeprogrammen beachtet.

## Berechtigungen
Docky fragt erst, wenn eine Funktion sie braucht. Ohne Berechtigung bleibt die Funktion sichtbar
und zeigt einen Hinweis. Weil das Bundle ad-hoc signiert ist, kann macOS Freigaben nach einem
Neubau erneut verlangen.

| Berechtigung | Wofür |
|---|---|
| Dateien und Ordner | Inhalte von Ordnern, Downloads, Screenshots |
| Festplattenvollzugriff | Papierkorb ansehen und zurücklegen |
| Bedienungshilfen | Safari: neues (privates) Fenster; Tool-Bar: Bildschirm sperren; Aktivitätsanzeige: Ansicht wechseln |
| Systemaudio aufnehmen | Leuchtrand zum Takt (standardmäßig aus; nur Pegelmessung) |
| Bluetooth | Notch-Hinweise zu Geräten; verbundene Geräte im Akku-Widget (beides standardmäßig aus) |
| Kalender | Termine im Kalender-Widget |
| Automation | Spotify und Apple Music (Einstellungen → Musik → „Verbinden“); Dunkelmodus umschalten |
| Aus anderen Apps einsetzen | Verlauf der Zwischenablage |

Netzzugriffe: Wetter von [Open-Meteo.com](https://open-meteo.com) (Suchbegriff und Koordinaten
des gewählten Orts), Abfahrten von [v6.vbb.transport.rest](https://v6.vbb.transport.rest)
(inoffizieller Dienst; Suchbegriff und gewählte Haltestelle), Cover von Spotify und stündlich
`git fetch` gegen das `origin` des Quellordners (siehe [Aktualisieren](#aktualisieren)). Dazu für
das Dispatch-Widget nur lesende Abfragen an `api.github.com`: für die im Widget gewählten Repos bei
sichtbarem Dock, die Liste der für den Token sichtbaren Repos nur auf Knopfdruck. Dafür dient ein
Fine-grained Token mit Leserechten (Einstellungen → GitHub), der nur im Schlüsselbund gespeichert
wird. Sonst nichts.

Die Daten (Leisten, Dock-Einträge und Einstellungen) liegen in `~/Library/Application Support/Docky/docky.json`.
Selbst gewählte Symbole, Bilder und GIFs werden daneben kopiert (`Icons/`, `Backgrounds/`,
`GIFs/`, `LauncherBackgrounds/`, `Wallpapers/`). Daneben liegen auch `launcher.json` (Anordnung),
`shelf.json` (Ablage), `pomodoro.json`, `countdown.json`, `wallpaper-backup.json` (bisheriges
Schreibtischbild), die Zwischenspeicher `weather.json`, `transit.json` und `dispatch.json` (Wetter,
Abfahrten, Dispatch; Letzterer enthält Issue-Titel, auch aus privaten Repos, aber nie den Token) und
der Verlauf in `Clipboard/`.
Eine beschädigte Datei wird als `docky.corrupt-<Zeitstempel>.json` daneben aufgehoben.
