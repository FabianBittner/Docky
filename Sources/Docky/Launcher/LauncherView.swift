import DockyCore
import SwiftUI

struct LauncherView: View {
    let state: LauncherState

    var body: some View {
        ZStack {
            // Klick ins Leere schließt.
            Color.black.opacity(0.35)
                .background(.ultraThinMaterial)
                .contentShape(Rectangle())
                .onTapGesture { state.cancel() }
            Text("launcher.close.hint", bundle: .docky)
                .font(.title3)
                .foregroundStyle(.secondary)
                .allowsHitTesting(false)
        }
        .padding(.top, 0)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}
