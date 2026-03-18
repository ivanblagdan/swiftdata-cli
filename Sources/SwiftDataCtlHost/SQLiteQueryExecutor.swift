import Foundation
import SQLite3
import SwiftDataCtlProtocol

enum SQLiteQueryExecutorError: Error {
    case openFailed(String)
    case emptyStatement
    case prepareFailed(String)
    case multipleStatements
    case statementNotReadOnly
    case parameterCountMismatch(expected: Int, actual: Int)
    case invalidBase64Parameter(index: Int)
    case bindFailed(index: Int, message: String)
    case stepFailed(String)
}

enum SQLiteQueryExecutor {
    static func execute(
        sqliteURL: URL,
        sql: String,
        params: [SQLValue],
        maxRows: Int
    ) throws -> QueryResult {
        let start = DispatchTime.now().uptimeNanoseconds

        let db = try openDatabase(sqliteURL)
        defer { sqlite3_close(db) }

        let statement = try prepareStatement(db: db, sql: sql)
        defer { sqlite3_finalize(statement) }

        guard sqlite3_stmt_readonly(statement) != 0 else {
            throw SQLiteQueryExecutorError.statementNotReadOnly
        }

        try bind(params: params, to: statement, db: db)

        let columns = columnNames(statement)
        var rows: [[SQLValue]] = []
        rows.reserveCapacity(min(maxRows, 256))

        var truncated = false

        while true {
            let rc = sqlite3_step(statement)

            if rc == SQLITE_ROW {
                if rows.count >= maxRows {
                    truncated = true
                    break
                }

                rows.append(readRow(statement))
                continue
            }

            if rc == SQLITE_DONE {
                break
            }

            throw SQLiteQueryExecutorError.stepFailed(sqliteMessage(db))
        }

        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        return QueryResult(
            columns: columns,
            rows: rows,
            truncated: truncated,
            elapsedMillis: Int64(elapsed / 1_000_000)
        )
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
            throw SQLiteQueryExecutorError.openFailed(message)
        }

        return db
    }

    private static func prepareStatement(db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        var tailString = ""

        let rc = sql.withCString { cSQL -> Int32 in
            var tail: UnsafePointer<CChar>?
            let rc = sqlite3_prepare_v2(db, cSQL, -1, &statement, &tail)
            if let tail {
                tailString = String(cString: tail)
            }
            return rc
        }

        guard rc == SQLITE_OK else {
            throw SQLiteQueryExecutorError.prepareFailed(sqliteMessage(db))
        }

        guard let statement else {
            throw SQLiteQueryExecutorError.emptyStatement
        }

        if !tailString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw SQLiteQueryExecutorError.multipleStatements
        }

        return statement
    }

    private static func bind(params: [SQLValue], to statement: OpaquePointer, db: OpaquePointer) throws {
        let expected = Int(sqlite3_bind_parameter_count(statement))
        guard expected == params.count else {
            throw SQLiteQueryExecutorError.parameterCountMismatch(expected: expected, actual: params.count)
        }

        for (offset, value) in params.enumerated() {
            let index = Int32(offset + 1)
            let rc: Int32

            switch value {
            case .null:
                rc = sqlite3_bind_null(statement, index)

            case .integer(let integer):
                rc = sqlite3_bind_int64(statement, index, integer)

            case .real(let real):
                rc = sqlite3_bind_double(statement, index, real)

            case .text(let text):
                rc = sqlite3_bind_text(statement, index, text, -1, sqliteTransientDestructor)

            case .blobBase64(let base64):
                guard let data = Data(base64Encoded: base64) else {
                    throw SQLiteQueryExecutorError.invalidBase64Parameter(index: offset)
                }

                rc = data.withUnsafeBytes { bytes in
                    sqlite3_bind_blob(statement, index, bytes.baseAddress, Int32(data.count), sqliteTransientDestructor)
                }
            }

            guard rc == SQLITE_OK else {
                throw SQLiteQueryExecutorError.bindFailed(index: offset, message: sqliteMessage(db))
            }
        }
    }

    private static func columnNames(_ statement: OpaquePointer) -> [String] {
        let count = Int(sqlite3_column_count(statement))
        return (0..<count).map { index in
            guard let name = sqlite3_column_name(statement, Int32(index)) else {
                return ""
            }

            return String(cString: name)
        }
    }

    private static func readRow(_ statement: OpaquePointer) -> [SQLValue] {
        let count = Int(sqlite3_column_count(statement))
        var row: [SQLValue] = []
        row.reserveCapacity(count)

        for index in 0..<count {
            row.append(readValue(statement, column: Int32(index)))
        }

        return row
    }

    private static func readValue(_ statement: OpaquePointer, column: Int32) -> SQLValue {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_NULL:
            return .null

        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(statement, column))

        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(statement, column))

        case SQLITE_TEXT:
            guard let text = sqlite3_column_text(statement, column) else {
                return .null
            }
            return .text(String(cString: text))

        case SQLITE_BLOB:
            let length = Int(sqlite3_column_bytes(statement, column))
            if length == 0 {
                return .blobBase64("")
            }

            guard let bytes = sqlite3_column_blob(statement, column) else {
                return .blobBase64("")
            }

            let data = Data(bytes: bytes, count: length)
            return .blobBase64(data.base64EncodedString())

        default:
            return .null
        }
    }

    private static func sqliteMessage(_ db: OpaquePointer?) -> String {
        guard let db, let message = sqlite3_errmsg(db) else {
            return "Unknown SQLite error"
        }

        return String(cString: message)
    }
}

private let sqliteTransientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
