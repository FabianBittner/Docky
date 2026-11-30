import Foundation

/// Tauscht das App-Bundle aus, sobald die laufende App beendet ist. Das übernimmt ein kleines
/// Shell-Skript, das Docky überlebt.
public enum BundleReplacer {
    /// Fest; alle Pfade kommen als Argumente, nichts wird hineingesetzt.
    /// Die Sicherung wird erst gelöscht, wenn das neue Bundle geöffnet ist.
    static let script = #"""
    pid=$1 staged=$2 target=$3 opener=$4
    trap '' HUP INT TERM

    # Ohne Zeitgrenze: Beim Beenden kann noch eine Rückfrage offen sein.
    while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done

    # Neu und eindeutig, neben dem Ziel, damit das Umbenennen auf demselben Volume bleibt.
    if ! work=$(mktemp -d "$(dirname "$target")/.docky-update.XXXXXX"); then
        "$opener" "$target"
        exit 1
    fi

    restore() {
        if [ -e "$work/old.app" ]; then
            if { [ -e "$target" ] && ! mv "$target" "$work/failed.app"; } || ! mv "$work/old.app" "$target"; then
                # Die Sicherung bleibt liegen und wird von dort gestartet.
                "$opener" "$work/old.app"
                exit 1
            fi
        fi
        rm -rf "$work"
        "$opener" "$target"
        exit 1
    }

    ditto "$staged" "$work/new.app" || restore
    mv "$target" "$work/old.app" || restore
    mv "$work/new.app" "$target" || restore
    "$opener" "$target" || restore
    rm -rf "$work"
    """#

    /// Die Umgebung bleibt die der App, weil `open` sie an das neue Docky weiterreichen kann.
    public static func helperEnvironment() -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        return environment
    }

    /// Startet den Helfer und kehrt sofort zurück. Er wartet auf das Ende von `processID`.
    /// `Process` gibt ihm eine eigene Prozessgruppe.
    @discardableResult
    public static func start(
        waitingFor processID: Int32,
        staged: URL,
        target: URL,
        opener: String = "/usr/bin/open",
        environment: [String: String] = helperEnvironment()
    ) throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", script, "docky-replace",
            String(processID), staged.path, target.path, opener,
        ]
        process.environment = environment
        process.currentDirectoryURL = URL(filePath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return process
    }
}
