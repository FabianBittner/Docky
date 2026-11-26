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

Docky erscheint nur in der Menüleiste; erneutes Öffnen der laufenden App zeigt die Einstellungen. Das Dock blendet sich ein, wenn der Zeiger den unteren
Bildschirmrand berührt, oder mit ⌃⌥⌘D (änderbar unter Einstellungen → Allgemein).

Einträge lassen sich durch Ziehen sortieren. Apps zieht man aus dem Finder ins Dock oder fügt sie
über das Kontextmenü hinzu; eine Datei, auf eine App gezogen, wird mit ihr geöffnet.

Unter Einstellungen → Dock lässt sich das Dock frei schwebend aufstellen und am Griff links
verschieben; jede Position gilt je Monitor.

Unter Einstellungen → Apple-Dock lässt sich das Apple-Dock ausblenden oder unterdrücken und seine
angehefteten Apps übernehmen. Die ursprünglichen Einstellungen stehen solange in
`apple-dock-backup.json` neben der Datendatei; beim Beenden werden sie wiederhergestellt.

Zieht man eine App auf eine andere, entsteht ein App-Ordner. Finder-Ordner zeigen ihren Inhalt mit
Vorschaubildern in einem Fenster über dem Dock.

Die Daten (Dock-Einträge und Einstellungen) liegen in `~/Library/Application Support/Docky/docky.json`.
Selbst gewählte Symbole werden nach `Icons/` daneben kopiert.
Eine beschädigte Datei wird als `docky.corrupt-<Zeitstempel>.json` daneben aufgehoben.
