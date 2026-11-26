import Foundation

extension Bundle {
    /// Die lokalisierten Ressourcen von Docky.
    ///
    /// Im .app-Bundle liegen sie unter `Contents/Resources`. Dort sucht der von SwiftPM
    /// erzeugte `Bundle.module`-Accessor nicht unbedingt und bricht dann ab, deshalb wird er
    /// nur außerhalb des .app-Bundles verwendet.
    static let docky: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Docky_Docky.bundle"),
           let bundle = Bundle(url: url) {
            return bundle
        }
        return .module
    }()
}
