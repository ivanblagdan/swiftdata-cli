import Foundation
import SQLite3

public struct SwiftDataCtlAutoLocateOptions: Sendable {
    public var searchDirectories: [URL]
    public var filenameHints: [String]
    public var requiredTableNames: [String]

    public init(
        searchDirectories: [URL] = [],
        filenameHints: [String] = [],
        requiredTableNames: [String] = ["Z_PRIMARYKEY", "Z_METADATA"]
    ) {
        self.searchDirectories = searchDirectories
        self.filenameHints = filenameHints
        self.requiredTableNames = requiredTableNames
    }
}

enum SwiftDataSQLiteAutoLocator {
    static func locateSQLiteURL(options: SwiftDataCtlAutoLocateOptions) throws -> URL {
        let searchDirectories = options.searchDirectories.isEmpty
            ? defaultSearchDirectories()
            : options.searchDirectories

        let sqliteCandidates = collectSQLiteCandidates(
            under: searchDirectories,
            filenameHints: options.filenameHints
        )

        guard !sqliteCandidates.isEmpty else {
            throw SwiftDataCtlHostError.autoLocateNoCandidates(
                searchDirectories: searchDirectories,
                filenameHints: options.filenameHints
            )
        }

        let matchingStores = try sqliteCandidates.filter { candidate in
            try hasRequiredTables(candidate, requiredTableNames: options.requiredTableNames)
        }

        guard !matchingStores.isEmpty else {
            throw SwiftDataCtlHostError.autoLocateNoSwiftDataStore(
                scannedCandidates: sqliteCandidates,
                requiredTableNames: options.requiredTableNames
            )
        }

        guard matchingStores.count == 1 else {
            throw SwiftDataCtlHostError.autoLocateAmbiguous(candidates: matchingStores)
        }

        return matchingStores[0]
    }

    private static func defaultSearchDirectories() -> [URL] {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
    }

    private static func collectSQLiteCandidates(
        under directories: [URL],
        filenameHints: [String]
    ) -> [URL] {
        let normalizedHints = filenameHints.map { $0.lowercased() }
        var urlsByPath: [String: URL] = [:]

        for directory in directories {
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else {
                continue
            }

            for case let fileURL as URL in enumerator {
                guard fileURL.pathExtension.lowercased() == "sqlite" else {
                    continue
                }

                if !normalizedHints.isEmpty {
                    let candidateName = fileURL.lastPathComponent.lowercased()
                    let matchesHint = normalizedHints.contains { hint in
                        candidateName.contains(hint)
                    }

                    if !matchesHint {
                        continue
                    }
                }

                urlsByPath[fileURL.standardizedFileURL.path] = fileURL.standardizedFileURL
            }
        }

        return urlsByPath.values.sorted { lhs, rhs in
            lhs.path < rhs.path
        }
    }

    private static func hasRequiredTables(_ sqliteURL: URL, requiredTableNames: [String]) throws -> Bool {
        if requiredTableNames.isEmpty {
            return true
        }

        var db: OpaquePointer?
        let rc = sqlite3_open_v2(sqliteURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)

        guard rc == SQLITE_OK, let db else {
            if let db {
                sqlite3_close(db)
            }
            return false
        }

        defer { sqlite3_close(db) }

        for requiredTableName in requiredTableNames {
            guard try containsTable(named: requiredTableName, db: db, sqliteURL: sqliteURL) else {
                return false
            }
        }

        return true
    }

    private static func containsTable(named tableName: String, db: OpaquePointer, sqliteURL: URL) throws -> Bool {
        let sql = "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SwiftDataCtlHostError.autoLocateSQLiteInspectionFailed(
                url: sqliteURL,
                message: sqliteMessage(db)
            )
        }

        defer { sqlite3_finalize(statement) }

        guard sqlite3_bind_text(statement, 1, tableName, -1, autoLocateSQLiteTransientDestructor) == SQLITE_OK else {
            throw SwiftDataCtlHostError.autoLocateSQLiteInspectionFailed(
                url: sqliteURL,
                message: sqliteMessage(db)
            )
        }

        let step = sqlite3_step(statement)
        if step == SQLITE_ROW {
            return true
        }

        if step == SQLITE_DONE {
            return false
        }

        throw SwiftDataCtlHostError.autoLocateSQLiteInspectionFailed(
            url: sqliteURL,
            message: sqliteMessage(db)
        )
    }

    private static func sqliteMessage(_ db: OpaquePointer?) -> String {
        guard let db, let message = sqlite3_errmsg(db) else {
            return "Unknown SQLite error"
        }

        return String(cString: message)
    }
}

private let autoLocateSQLiteTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
