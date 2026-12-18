import DockyCore
import Observation
import SwiftUI

/// Die Eingabe eines neuen Tokens; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class GitHubTokenForm {
    var input = ""
    private(set) var message: String.LocalizationValue?

    func save(with service: DispatchService) {
        guard let token = GitHubToken.normalized(input) else {
            message = "github.token.invalid"
            return
        }
        // Der Token bleibt nicht im Feld stehen.
        input = ""
        message = nil
        Task {
            if !(await service.save(token: token)) { message = "github.token.saveFailed" }
        }
    }

    func delete(with service: DispatchService) {
        input = ""
        message = nil
        Task {
            await service.deleteToken()
            if service.storeFailed { message = "github.token.deleteFailed" }
        }
    }
}

/// Der GitHub-Zugang im Bearbeiten-Fenster des Dispatch-Widgets.
struct GitHubAccountSections: View {
    let model: AppModel
    @Bindable var form: GitHubTokenForm

    init(model: AppModel) {
        self.model = model
        form = model.gitHubTokenForm
    }

    var body: some View {
        let service = model.widgets.dispatch
        Group {
            Section {
                LabeledContent {
                    Text(verbatim: status(service))
                } label: {
                    Text("github.status", bundle: .docky)
                }
                if service.tokenState == .locked || service.tokenState == .unread {
                    Button { service.readToken(allowsInteraction: true) } label: {
                        Text(service.tokenState == .locked ? "github.token.allow" : "github.token.read", bundle: .docky)
                    }
                    if service.tokenState == .locked { RowHint("github.token.locked.hint") }
                }
            } header: {
                Text("github.status", bundle: .docky)
            }
            Section {
                SecureField(String(localized: "github.token", bundle: .docky), text: $form.input)
                    .onSubmit { form.save(with: service) }
                HStack {
                    Button { form.save(with: service) } label: {
                        Text(service.tokenState == .available ? "github.token.replace" : "github.token.save", bundle: .docky)
                    }
                    .disabled(form.input.isEmpty)
                    Spacer()
                    Button(role: .destructive) { form.delete(with: service) } label: {
                        Text("github.token.delete", bundle: .docky)
                    }
                    .disabled(service.tokenState == .missing)
                }
                if let message = form.message {
                    WarningRow(verbatim: String(localized: message, bundle: .docky))
                }
            } header: {
                Text("github.token", bundle: .docky)
            } footer: {
                Footnote("github.token.hint")
            }
            Section {
                Text("github.rights.list", bundle: .docky)
                Link(destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!) {
                    Text("github.token.create", bundle: .docky)
                }
            } header: {
                Text("github.rights", bundle: .docky)
            }
        }
    }

    private func status(_ service: DispatchService) -> String {
        let key: String.LocalizationValue = switch service.tokenState {
        case .unread: "github.status.unread"
        case .missing: "github.status.missing"
        case .locked: "dispatch.locked"
        case .available:
            service.cache.block?.problem == .unauthorized ? "dispatch.invalidToken" : "github.status.saved"
        }
        return String(localized: key, bundle: .docky)
    }
}
