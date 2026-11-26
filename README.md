# Docky

Eigenes Dock für macOS: Leiste mit Apps, Ordnern, Systemelementen und Widgets.
Funktional angelehnt an den Dock-Modus bekannter Launcher-Apps, mit eigenem Namen, Design und eigenen Grafiken.

## Umfang (v1)
- Dock: Basis, Anordnen, frei schwebend, Umgang mit dem Apple-Dock, Apps, Ordner, Systemelemente
- Widgets: Uhr, Wetter, System, Musik (Spotify)
- Zwischenablage-Verlauf und Screenshots
- Musiksteuerung: Spotify, Apple Music, andere (soweit macOS es zulässt)

Aufgaben stehen als GitHub-Issues in der Reihenfolge ihrer Nummern.

## Bauen
Benötigt macOS 15 oder neuer und Swift 6 (Xcode oder Command Line Tools).

```sh
swift build              # Debug-Build
swift test               # Tests
scripts/build-app.sh     # erzeugt build/Docky.app (Release, ad-hoc signiert)
open build/Docky.app
```

Docky erscheint nur in der Menüleiste. Das Dock blendet sich ein, wenn der Zeiger den unteren
Bildschirmrand berührt, oder mit ⌃⌥⌘D (änderbar unter Einstellungen → Allgemein).

Die Daten (Dock-Einträge und Einstellungen) liegen in `~/Library/Application Support/Docky/docky.json`.
Eine beschädigte Datei wird als `docky.corrupt-<Zeitstempel>.json` daneben aufgehoben.
