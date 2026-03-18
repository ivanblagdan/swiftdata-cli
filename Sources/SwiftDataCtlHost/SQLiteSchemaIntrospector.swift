import Foundation
import SQLite3
import SwiftDataCtlProtocol

enum SQLiteSchemaIntrospectorError: Error {
    case openFailed(String)
    case prepareFailed(sql: String, message: String)
    case stepFailed(sql: String, message: String)
}

enum SQLiteSchemaIntrospector {
    static func describe(databaseID: String, sqliteURL: URL) throws -> DatabaseSchema {
        let db = try openDatabase(sqliteURL)
        defer { sqlite3_close(db) }

        let tableNames = try loadTableNames(db)

        let tables = try tableNames.map { tableName in
            let columns = try loadColumns(db, tableName: tableName)
            let indexes = try loadIndexes(db, tableName: tableName)
            let foreignKeys = try loadForeignKeys(db, tableName: tableName)

            return SchemaTable(
                name: tableName,
                columns: columns,
                indexes: indexes,
                foreignKeys: foreignKeys
            )
        }

        return DatabaseSchema(databaseID: databaseID, tables: tables)
    }

    private static func openDatabase(_ sqliteURL: URL) throws -> OpaquePointer {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let rc = sqlite3_open_v2(sqliteURL.path, &db, flags, nil)

        guard rc == SQLITE_OK, let db else {
            let message = sqliteMessage(db)
            if let db {
                sqlite3_close(db)
            }
            throw SQLiteSchemaIntrospectorError.openFailed(message)
        }

        return db
    }

    private static func loadTableNames(_ db: OpaquePointer) throws -> [String] {
        let sql = "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
        let statement = try prepare(db, sql: sql)
        defer { sqlite3_finalize(statement) }

        var names: [String] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                if let name = columnText(statement, at: 0) {
                    names.append(name)
                }
                continue
            }

            if rc == SQLITE_DONE {
                return names
            }

            throw SQLiteSchemaIntrospectorError.stepFailed(sql: sql, message: sqliteMessage(db))
        }
    }

    private static func loadColumns(_ db: OpaquePointer, tableName: String) throws -> [SchemaColumn] {
        let sql = "PRAGMA table_info('\(escapeSingleQuotes(tableName))')"
        let statement = try prepare(db, sql: sql)
        defer { sqlite3_finalize(statement) }

        var columns: [SchemaColumn] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                columns.append(
                    SchemaColumn(
                        ordinal: Int(sqlite3_column_int(statement, 0)),
                        name: columnText(statement, at: 1) ?? "",
                        declaredType: columnText(statement, at: 2) ?? "",
                        isNotNull: sqlite3_column_int(statement, 3) != 0,
                        defaultValue: columnText(statement, at: 4),
                        primaryKeyPosition: Int(sqlite3_column_int(statement, 5))
                    )
                )
                continue
            }

            if rc == SQLITE_DONE {
                return columns
            }

            throw SQLiteSchemaIntrospectorError.stepFailed(sql: sql, message: sqliteMessage(db))
        }
    }

    private static func loadForeignKeys(_ db: OpaquePointer, tableName: String) throws -> [SchemaForeignKey] {
        let sql = "PRAGMA foreign_key_list('\(escapeSingleQuotes(tableName))')"
        let statement = try prepare(db, sql: sql)
        defer { sqlite3_finalize(statement) }

        var foreignKeys: [SchemaForeignKey] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                foreignKeys.append(
                    SchemaForeignKey(
                        id: Int(sqlite3_column_int(statement, 0)),
                        sequence: Int(sqlite3_column_int(statement, 1)),
                        fromColumn: columnText(statement, at: 3) ?? "",
                        toTable: columnText(statement, at: 2) ?? "",
                        toColumn: columnText(statement, at: 4),
                        onUpdate: columnText(statement, at: 5) ?? "",
                        onDelete: columnText(statement, at: 6) ?? "",
                        match: columnText(statement, at: 7) ?? ""
                    )
                )
                continue
            }

            if rc == SQLITE_DONE {
                return foreignKeys
            }

            throw SQLiteSchemaIntrospectorError.stepFailed(sql: sql, message: sqliteMessage(db))
        }
    }

    private static func loadIndexes(_ db: OpaquePointer, tableName: String) throws -> [SchemaIndex] {
        let sql = "PRAGMA index_list('\(escapeSingleQuotes(tableName))')"
        let statement = try prepare(db, sql: sql)
        defer { sqlite3_finalize(statement) }

        var indexes: [SchemaIndex] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                let indexName = columnText(statement, at: 1) ?? ""
                let columns = try loadIndexColumns(db, indexName: indexName)

                indexes.append(
                    SchemaIndex(
                        name: indexName,
                        isUnique: sqlite3_column_int(statement, 2) != 0,
                        origin: columnText(statement, at: 3) ?? "",
                        isPartial: sqlite3_column_int(statement, 4) != 0,
                        columns: columns
                    )
                )
                continue
            }

            if rc == SQLITE_DONE {
                return indexes
            }

            throw SQLiteSchemaIntrospectorError.stepFailed(sql: sql, message: sqliteMessage(db))
        }
    }

    private static func loadIndexColumns(_ db: OpaquePointer, indexName: String) throws -> [String] {
        let sql = "PRAGMA index_info('\(escapeSingleQuotes(indexName))')"
        let statement = try prepare(db, sql: sql)
        defer { sqlite3_finalize(statement) }

        var columns: [String] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                if let name = columnText(statement, at: 2) {
                    columns.append(name)
                }
                continue
            }

            if rc == SQLITE_DONE {
                return columns
            }

            throw SQLiteSchemaIntrospectorError.stepFailed(sql: sql, message: sqliteMessage(db))
        }
    }

    private static func prepare(_ db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &statement, nil)

        guard rc == SQLITE_OK, let statement else {
            throw SQLiteSchemaIntrospectorError.prepareFailed(sql: sql, message: sqliteMessage(db))
        }

        return statement
    }

    private static func columnText(_ statement: OpaquePointer, at index: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, index) else {
            return nil
        }

        return String(cString: value)
    }

    private static func sqliteMessage(_ db: OpaquePointer?) -> String {
        guard let db, let message = sqlite3_errmsg(db) else {
            return "Unknown SQLite error"
        }

        return String(cString: message)
    }

    private static func escapeSingleQuotes(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "''")
    }
}
