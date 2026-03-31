import Foundation
import SwiftData
import SwiftDataCtlHost

@MainActor
final class FixtureAppState: ObservableObject {
    let store: FixtureStore
    let serviceName: String
    let token: String

    @Published var hostStatus: String = "starting"
    @Published var lastError: String?

    private let host: SwiftDataCtlHost

    init() throws {
        self.serviceName = FixtureLaunchOptions.serviceName
        self.token = FixtureLaunchOptions.token

        self.store = try FixtureStore.make(reset: FixtureLaunchOptions.resetStore)
        try FixtureSeeder.seedIfNeeded(into: store.container)

        self.host = SwiftDataCtlHost(
            options: SwiftDataCtlHostOptions(
                serviceName: serviceName,
                authToken: token
            )
        )
    }

    func startHostIfNeeded() {
        guard hostStatus == "starting" else {
            return
        }

        Task {
            do {
                try await host.register(
                    container: store.container,
                    id: "main",
                    displayName: "Fixture Main",
                    readOnly: true,
                    autoLocate: SwiftDataCtlAutoLocateOptions(
                        filenameHints: ["Fixture.sqlite"]
                    )
                )
                try await host.start()
                let port = await host.listeningPort ?? 0
                hostStatus = "running on \(port)"
            } catch {
                hostStatus = "failed"
                lastError = String(describing: error)
            }
        }
    }
}

enum FixtureLaunchOptions {
    static var resetStore: Bool {
        ProcessInfo.processInfo.arguments.contains("--reset-fixture-store")
    }

    static var token: String {
        if let value = argumentValue(after: "--swiftdatactl-token") {
            return value
        }

        if let environmentValue = ProcessInfo.processInfo.environment["SWIFTDATACTL_TOKEN"],
           !environmentValue.isEmpty {
            return environmentValue
        }

        fatalError(
            "Missing SwiftDataCtl token. Pass --swiftdatactl-token <value> or SWIFTDATACTL_TOKEN env var."
        )
    }

    static var serviceName: String {
        argumentValue(after: "--swiftdatactl-service") ?? "swiftdatactl-fixture"
    }

    private static func argumentValue(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else {
            return nil
        }

        return arguments[index + 1]
    }
}
