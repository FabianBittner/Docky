import DockyCore
import SwiftUI

struct InfoTab: View {
    let model: AppModel

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        Form {
            LabeledContent {
                Text(verbatim: version)
            } label: {
                Text("info.version", bundle: .docky)
            }

            LabeledContent {
                Text(verbatim: model.fileURL.path(percentEncoded: false))
                    .textSelection(.enabled)
                    .multilineTextAlignment(.trailing)
            } label: {
                Text("info.dataFile", bundle: .docky)
            }

            if let hint {
                Label {
                    hint.textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var hint: Text? {
        switch model.status {
        case .ok, .created:
            nil
        case let .migrated(_, backupURL):
            Text("info.status.migrated \(backupURL.lastPathComponent)", bundle: .docky)
        case let .recoveredFromCorrupt(backupURL):
            Text("info.status.recovered \(backupURL.lastPathComponent)", bundle: .docky)
        case .readOnlyNewerVersion:
            Text("info.status.newerVersion", bundle: .docky)
        case .readOnlyInaccessible:
            Text("info.status.inaccessible", bundle: .docky)
        }
    }
}
