import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if appState.hasBootstrappedSession {
                MainTabViewV2()
                    .id(appState.accountContentGeneration)
            } else {
                ProgressView()
                    .tint(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.bgPrimary.ignoresSafeArea())
            }
        }
        .task(id: appState.hasBootstrappedSession) {
            guard appState.hasBootstrappedSession, appState.isAuthenticated else { return }
            await appState.convertAnonymousSessionIfNeeded()
            await appState.refreshCredits()
        }
        // A sign-in that finished in the background could not show the question.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, appState.hasBootstrappedSession else { return }
            Task { await appState.convertAnonymousSessionIfNeeded() }
        }
    }
}

#Preview {
    RootView()
        .environment(AppState())
}
