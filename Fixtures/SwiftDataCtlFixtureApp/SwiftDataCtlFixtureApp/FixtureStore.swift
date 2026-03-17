import Foundation
import SwiftData

struct FixtureStore {
    let container: ModelContainer
    let sqliteURL: URL

    static func make(reset: Bool) throws -> FixtureStore {
        let sqliteURL = try makeSQLiteURL()

        if reset {
            try resetStoreFiles(at: sqliteURL)
        }

        let configuration = ModelConfiguration(url: sqliteURL)
        let container = try ModelContainer(
            for: FixtureUser.self,
            FixtureTask.self,
            configurations: configuration
        )

        return FixtureStore(container: container, sqliteURL: sqliteURL)
    }

    private static func makeSQLiteURL() throws -> URL {
        let appSupportDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        let directory = appSupportDirectory
            .appendingPathComponent("SwiftDataCtlFixtureApp", isDirectory: true)

        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        return directory.appendingPathComponent("Fixture.sqlite")
    }

    private static func resetStoreFiles(at sqliteURL: URL) throws {
        let fileManager = FileManager.default
        let sidecars = ["", "-wal", "-shm"]

        for suffix in sidecars {
            let url = URL(filePath: sqliteURL.path + suffix)
            if fileManager.fileExists(atPath: url.path()) {
                try fileManager.removeItem(at: url)
            }
        }
    }
}
