import DockyCore
import Observation
import SwiftUI

/// Die Repo-Auswahl im Bearbeiten-Fenster.
@MainActor @Observable
final class DispatchRepoPicker {
    var input = ""
    private(set) var available: [DispatchRepo] = []
    private(set) var message: String?
    private(set) var isLoading = false

    /// Übernimmt die Eingabe; sie bleibt stehen, wenn sie nicht taugt.
    func add(to options: Binding<DispatchOptions>) {
        guard let repo = DispatchRepo(input) else {
            message = String(localized: "dispatch.repo.invalid", bundle: .docky)
            return
        }
        guard options.wrappedValue.add(repo) || options.wrappedValue.repos.contains(repo) else {
            message = String(localized: "dispatch.repo.full \(DispatchOptions.maxRepos)", bundle: .docky)
            return
        }
        input = ""
        message = nil
    }

    func load(with service: DispatchService) {
        guard !isLoading else { return }
        isLoading = true
        message = nil
        Task {
            switch await service.repositories() {
            case let .success(repos):
                available = repos
                if repos.isEmpty { message = String(localized: "dispatch.repo.none", bundle: .docky) }
            case let .failure(problem):
                let notice: DispatchNotice = switch service.tokenState {
                case .missing: .missingToken
                case .locked: .keychainLocked
                case .unread, .available: .problem(problem)
                }
                message = DispatchWidgetView.message(notice)
            }
            isLoading = false
        }
    }
}

struct DispatchEditor: View {
    let options: Binding<DispatchOptions>
    let model: AppModel
    @Bindable var picker: DispatchRepoPicker

    var body: some View {
        let current = options.wrappedValue
        Picker(selection: options.style) {
            ForEach(DispatchStyle.allCases, id: \.self) { style in
                Text(verbatim: WidgetTemplate.title(style)).tag(style)
            }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        Section {
            ForEach(current.repos, id: \.key) { repo in
                LabeledContent {
                    Button { options.wrappedValue.remove(repo) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("dispatch.repo.remove", bundle: .docky))
                } label: {
                    Text(verbatim: repo.fullName)
                }
            }
            HStack {
                TextField(String(localized: "dispatch.repo.placeholder", bundle: .docky), text: $picker.input)
                    .onSubmit { picker.add(to: options) }
                    .labelsHidden()
                Button { picker.add(to: options) } label: { Text("panel.add", bundle: .docky) }
            }
            if let message = picker.message {
                Text(verbatim: message).foregroundStyle(.secondary)
            }
        } header: {
            Text("dispatch.repos", bundle: .docky)
        } footer: {
            Text("dispatch.privacy", bundle: .docky)
        }
        Section {
            Button { picker.load(with: model.widgets.dispatch) } label: {
                Text(picker.isLoading ? "dispatch.loading" : "dispatch.repo.load", bundle: .docky)
            }
            .disabled(picker.isLoading)
            ForEach(picker.available.filter { !current.repos.contains($0) }, id: \.key) { repo in
                LabeledContent {
                    Button { options.wrappedValue.add(repo) } label: { Text("panel.add", bundle: .docky) }
                        .disabled(current.repos.count >= DispatchOptions.maxRepos)
                } label: {
                    Text(verbatim: repo.fullName)
                }
            }
        }
        GitHubAccountSections(model: model)
    }
}
