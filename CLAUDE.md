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
