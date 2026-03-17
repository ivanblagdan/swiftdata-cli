import SwiftUI

@main
struct SwiftDataCtlFixtureAppApp: App {
    @StateObject private var state: FixtureAppState

    init() {
        do {
            let appState = try FixtureAppState()
            _state = StateObject(wrappedValue: appState)
        } catch {
            fatalError("Failed to initialize fixture app: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .task {
                    state.startHostIfNeeded()
                }
        }
        .modelContainer(state.store.container)
    }
}
