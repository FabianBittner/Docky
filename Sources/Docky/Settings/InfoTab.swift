import DockyCore
import SwiftUI

struct InfoTab: View {
    let model: AppModel

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        SettingsPage(tab: .info) {
            Section {
                LabeledContent {
                    Text(verbatim: version).monospacedDigit()
                } label: {
                    Text("info.version", bundle: .docky)
                }
                LabeledContent {
                    HStack {
                        Text(verbatim: model.fileURL.path(percentEncoded: false))
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([model.fileURL])
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                        .help(Text("info.showInFinder", bundle: .docky))
                    }
                } label: {
                    Text("info.dataFile", bundle: .docky)
                }
                if let hint { WarningRow(hint) }
            } header: {
                Text("info.section.docky", bundle: .docky)
            }

            UpdateSection(updates: model.updates)
        }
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

private struct UpdateSection: View {
    let updates: UpdateService

    var body: some View {
        Section {
            if let source = updates.source, updates.sourceDirectoryExists {
                controls(source)
            } else {
                Label {
                    unavailableHint.textSelection(.enabled)
                } icon: {
                    Image(systemName: "info.circle")
                }
            }
        } header: {
            Text("info.update", bundle: .docky)
        }
    }

    @ViewBuilder
    private func controls(_ source: UpdateSource) -> some View {
        LabeledContent {
            Text(verbatim: source.shortCommit)
                .monospaced()
                .textSelection(.enabled)
        } label: {
            Text("info.update.commit", bundle: .docky)
        }

        LabeledContent {
            status
        } label: {
            Text("info.update.status", bundle: .docky)
        }

        LabeledContent {
            if let date = updates.lastCheck {
                Text(date, format: .dateTime.day().month().hour().minute())
            } else {
                Text("info.update.never", bundle: .docky)
            }
        } label: {
            Text("info.update.lastCheck", bundle: .docky)
        }

        HStack {
            Button {
                updates.checkNow()
            } label: {
                Text("info.update.checkNow", bundle: .docky)
            }
            .disabled(updates.activity != .idle)

            Spacer()

            if isUpdating {
                ProgressView().controlSize(.small)
            }
            if updates.isUpdateAvailable {
                Button {
                    updates.updateAndRestart()
                } label: {
                    Text("info.update.install", bundle: .docky)
                }
                .buttonStyle(.borderedProminent)
                .disabled(updates.activity != .idle)
            }
        }

        if let failure = updates.updateFailure {
            problem(failure)
        }
        if let error = updates.checkError {
            problem(.update(error))
        }
    }

    private var isUpdating: Bool {
        switch updates.activity {
        case .updating, .restarting: true
        case .idle, .checking: false
        }
    }

    private var status: Text {
        let key: LocalizedStringKey = switch updates.activity {
        case .checking: "info.update.checking"
        case .updating(.preflight): "info.update.preflight"
        case .updating(.fetching): "info.update.fetching"
        case .updating(.comparing), .updating(.merging): "info.update.merging"
        case .updating(.building): "info.update.building"
        case .updating(.verifying): "info.update.verifying"
        case .restarting: "info.update.restarting"
        case .idle:
            if updates.isUpdateAvailable {
                "info.update.available"
            } else if updates.checkError != nil {
                "info.update.checkFailed"
            } else if updates.lastCheck == nil {
                "info.update.unknown"
            } else {
                "info.update.current"
            }
        }
        return Text(key, bundle: .docky)
    }

    private var unavailableHint: Text {
        if let source = updates.source {
            Text("info.update.sourceMissing \(source.directory.path)", bundle: .docky)
        } else {
            Text("info.update.noSource", bundle: .docky)
        }
    }

    private func problem(_ failure: UpdateService.Failure) -> some View {
        let (message, output) = describe(failure)
        return Label {
            VStack(alignment: .leading, spacing: 4) {
                message
                if let output, !output.isEmpty {
                    Text(verbatim: output)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
    }

    private func describe(_ failure: UpdateService.Failure) -> (Text, String?) {
        switch failure {
        case let .restart(reason):
            (Text("info.update.error.restart", bundle: .docky), reason)
        case let .other(reason):
            (Text("info.update.error.other", bundle: .docky), reason)
        case let .update(error):
            switch error {
            case let .notACheckout(output):
                (Text("info.update.error.notACheckout", bundle: .docky), output)
            case let .wrongBranch(branch?):
                (Text("info.update.error.wrongBranch \(branch)", bundle: .docky), nil)
            case .wrongBranch(nil):
                (Text("info.update.error.detached", bundle: .docky), nil)
            case let .dirtyTree(output):
                (Text("info.update.error.dirty", bundle: .docky), output)
            case .translocated:
                (Text("info.update.error.translocated", bundle: .docky), nil)
            case let .targetNotWritable(path):
                (Text("info.update.error.notWritable \(path)", bundle: .docky), nil)
            case let .invalidTarget(path):
                (Text("info.update.error.invalidTarget \(path)", bundle: .docky), nil)
            case let .commandFailed(step, output):
                (Text(failureKey(step), bundle: .docky), output)
            case let .timedOut(step, output):
                (Text("info.update.error.timeout", bundle: .docky) + Text(verbatim: " ")
                    + Text(failureKey(step), bundle: .docky), output)
            case .headMoved:
                (Text("info.update.error.headMoved", bundle: .docky), nil)
            case let .wrongIdentifier(identifier):
                (Text("info.update.error.wrongIdentifier", bundle: .docky), identifier)
            case let .wrongCommit(commit):
                (Text("info.update.error.wrongCommit", bundle: .docky), commit)
            }
        }
    }

    private func failureKey(_ step: UpdateStep) -> LocalizedStringKey {
        switch step {
        case .preflight: "info.update.error.preflight"
        case .fetching: "info.update.error.fetch"
        case .comparing: "info.update.error.compare"
        case .merging: "info.update.error.merge"
        case .building: "info.update.error.build"
        case .verifying: "info.update.error.verify"
        }
    }
}
