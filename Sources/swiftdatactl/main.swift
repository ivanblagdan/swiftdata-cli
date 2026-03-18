import ArgumentParser
import Foundation
import SwiftDataCtlClient
import SwiftDataCtlProtocol

@main
struct SwiftDataCtlCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "swiftdatactl",
        abstract: "CLI for SwiftDataCtl host connectivity",
        subcommands: [Discover.self, Ping.self, Databases.self, Schema.self, Query.self]
    )
}

private enum CLIExitCode {
    static let network: Int32 = 70
    static let auth: Int32 = 71
    static let protocolMismatch: Int32 = 72
    static let databaseNotFound: Int32 = 73
    static let sqlInvalid: Int32 = 74
    static let sqlNotAllowed: Int32 = 75
    static let invalidRequest: Int32 = 76
    static let remoteInternal: Int32 = 77
    static let localFailure: Int32 = 79
}

private func resolveTarget(
    service: String?,
    serviceType: String,
    domain: String,
    host: String?,
    port: UInt16?
) throws -> SwiftDataCtlTarget {
    let usingService = service != nil
    let usingHostPort = host != nil || port != nil

    if usingService == usingHostPort {
        throw ValidationError("Specify either --service OR --host/--port")
    }

    if usingHostPort && (host == nil || port == nil) {
        throw ValidationError("--host and --port must be provided together")
    }

    if let service {
        return .bonjour(name: service, type: serviceType, domain: domain)
    }

    return .hostPort(host: host!, port: port!)
}

private func renderSQLValue(_ value: SQLValue) -> String {
    switch value {
    case .null:
        return "NULL"
    case .integer(let integer):
        return String(integer)
    case .real(let real):
        return String(real)
    case .text(let text):
        return text
    case .blobBase64(let encoded):
        return "<blob:\(encoded)>"
    }
}

private func writeStandardError(_ message: String) {
    let line = "error: \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
}

private func exitWithError(_ message: String, code: Int32) throws -> Never {
    writeStandardError(message)
    throw ExitCode(code)
}

private func mapAndExit(_ error: Error) throws -> Never {
    if let exitCode = error as? ExitCode {
        throw exitCode
    }

    if let validationError = error as? ValidationError {
        throw validationError
    }

    if let cleanExit = error as? CleanExit {
        throw cleanExit
    }

    if let discoveryError = error as? SwiftDataCtlDiscoveryError {
        switch discoveryError {
        case .browserFailed(let nwError):
            try exitWithError("service discovery failed: \(nwError)", code: CLIExitCode.network)
        }
    }

    if let clientError = error as? SwiftDataCtlClientError {
        switch clientError {
        case .invalidTargetPort(let port):
            try exitWithError("invalid target port: \(port)", code: CLIExitCode.localFailure)

        case .connectionFailed(let nwError):
            try exitWithError("connection failed: \(nwError)", code: CLIExitCode.network)

        case .connectionCancelled:
            try exitWithError("connection cancelled", code: CLIExitCode.network)

        case .unexpectedResponse:
            try exitWithError("protocol violation: unexpected server response", code: CLIExitCode.protocolMismatch)

        case .remote(let remoteError):
            switch remoteError.code {
            case .authRequired, .authFailed:
                try exitWithError("authentication failed: \(remoteError.message)", code: CLIExitCode.auth)

            case .protocolMismatch:
                try exitWithError("protocol mismatch: \(remoteError.message)", code: CLIExitCode.protocolMismatch)

            case .databaseNotFound:
                try exitWithError("database not found: \(remoteError.message)", code: CLIExitCode.databaseNotFound)

            case .sqlInvalid:
                try exitWithError("invalid sql: \(remoteError.message)", code: CLIExitCode.sqlInvalid)

            case .sqlNotAllowed:
                try exitWithError("sql not allowed: \(remoteError.message)", code: CLIExitCode.sqlNotAllowed)

            case .invalidRequest:
                try exitWithError("invalid request: \(remoteError.message)", code: CLIExitCode.invalidRequest)

            case .internalError:
                try exitWithError("remote internal error: \(remoteError.message)", code: CLIExitCode.remoteInternal)
            }
        }
    }

    try exitWithError(String(describing: error), code: CLIExitCode.localFailure)
}

private func runWithMappedErrors(_ operation: () async throws -> Void) async throws {
    do {
        try await operation()
    } catch {
        try mapAndExit(error)
    }
}

struct Discover: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Discover SwiftDataCtl hosts over Bonjour"
    )

    @Option(name: .long, help: "Bonjour service type")
    var serviceType: String = "_swiftdatactl._tcp"

    @Option(name: .long, help: "Bonjour domain (optional)")
    var domain: String?

    @Option(name: .long, help: "Discovery timeout in seconds")
    var timeout: Double = 3

    mutating func run() async throws {
        try await runWithMappedErrors {
            let services = try await SwiftDataCtlDiscovery.discover(
                serviceType: serviceType,
                domain: domain,
                timeoutSeconds: timeout
            )

            if services.isEmpty {
                print("No hosts found")
                return
            }

            for service in services {
                print("\(service.name)  \(service.type).\(service.domain)")
            }
        }
    }
}

struct Ping: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Ping a SwiftDataCtl host"
    )

    @Option(name: .long, help: "Auth token")
    var token: String

    @Option(name: .long, help: "Bonjour service name")
    var service: String?

    @Option(name: .long, help: "Bonjour service type")
    var serviceType: String = "_swiftdatactl._tcp"

    @Option(name: .long, help: "Bonjour domain")
    var domain: String = "local."

    @Option(name: .long, help: "Direct host")
    var host: String?

    @Option(name: .long, help: "Direct port")
    var port: UInt16?

    mutating func run() async throws {
        try await runWithMappedErrors {
            let target = try resolveTarget(
                service: service,
                serviceType: serviceType,
                domain: domain,
                host: host,
                port: port
            )

            let client = SwiftDataCtlClient(target: target, token: token)

            let start = Date()
            let response = try await client.ping()
            let latency = Date().timeIntervalSince(start) * 1000

            print("pong \(response.serverName) time=\(Int(latency))ms serverTime=\(response.serverTimeMillis)")
        }
    }
}

struct Databases: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List databases registered in the host"
    )

    @Option(name: .long, help: "Auth token")
    var token: String

    @Option(name: .long, help: "Bonjour service name")
    var service: String?

    @Option(name: .long, help: "Bonjour service type")
    var serviceType: String = "_swiftdatactl._tcp"

    @Option(name: .long, help: "Bonjour domain")
    var domain: String = "local."

    @Option(name: .long, help: "Direct host")
    var host: String?

    @Option(name: .long, help: "Direct port")
    var port: UInt16?

    mutating func run() async throws {
        try await runWithMappedErrors {
            let target = try resolveTarget(
                service: service,
                serviceType: serviceType,
                domain: domain,
                host: host,
                port: port
            )

            let client = SwiftDataCtlClient(target: target, token: token)
            let databases = try await client.listDatabases()

            if databases.isEmpty {
                print("No databases registered")
                return
            }

            for database in databases {
                let path = database.sqliteURL.isFileURL ? database.sqliteURL.path : database.sqliteURL.absoluteString
                print("\(database.id)\t\(database.displayName)\treadOnly=\(database.readOnly)\t\(path)")
            }
        }
    }
}

struct Schema: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Describe SQLite schema for a registered database"
    )

    @Option(name: .long, help: "Auth token")
    var token: String

    @Option(name: .long, help: "Database identifier")
    var db: String

    @Flag(name: .long, help: "Emit JSON")
    var json: Bool = false

    @Option(name: .long, help: "Bonjour service name")
    var service: String?

    @Option(name: .long, help: "Bonjour service type")
    var serviceType: String = "_swiftdatactl._tcp"

    @Option(name: .long, help: "Bonjour domain")
    var domain: String = "local."

    @Option(name: .long, help: "Direct host")
    var host: String?

    @Option(name: .long, help: "Direct port")
    var port: UInt16?

    mutating func run() async throws {
        try await runWithMappedErrors {
            let target = try resolveTarget(
                service: service,
                serviceType: serviceType,
                domain: domain,
                host: host,
                port: port
            )

            let client = SwiftDataCtlClient(target: target, token: token)
            let schema = try await client.schema(databaseID: db)

            if json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(schema)
                print(String(decoding: data, as: UTF8.self))
                return
            }

            print("database \(schema.databaseID)")
            print("tables \(schema.tables.count)")

            for table in schema.tables {
                print("table \(table.name)")

                for column in table.columns {
                    var attributes: [String] = ["type=\(column.declaredType)"]
                    if column.isNotNull {
                        attributes.append("notNull=true")
                    }
                    if let defaultValue = column.defaultValue {
                        attributes.append("default=\(defaultValue)")
                    }
                    if column.primaryKeyPosition > 0 {
                        attributes.append("pk=\(column.primaryKeyPosition)")
                    }

                    print("  column \(column.name) \(attributes.joined(separator: " "))")
                }

                for index in table.indexes {
                    let columns = index.columns.joined(separator: ",")
                    print("  index \(index.name) columns=[\(columns)] unique=\(index.isUnique) origin=\(index.origin) partial=\(index.isPartial)")
                }

                for foreignKey in table.foreignKeys {
                    let toColumn = foreignKey.toColumn ?? ""
                    print("  fk id=\(foreignKey.id) seq=\(foreignKey.sequence) from=\(foreignKey.fromColumn) to=\(foreignKey.toTable).\(toColumn) onUpdate=\(foreignKey.onUpdate) onDelete=\(foreignKey.onDelete) match=\(foreignKey.match)")
                }
            }
        }
    }
}

struct Query: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Run a read-only SQL query against a registered database"
    )

    @Option(name: .long, help: "Auth token")
    var token: String

    @Option(name: .long, help: "Database identifier")
    var db: String

    @Option(name: .long, help: "SQL statement")
    var sql: String

    @Option(name: .long, help: "Optional max rows override")
    var maxRows: Int?

    @Flag(name: .long, help: "Emit JSON")
    var json: Bool = false

    @Option(name: .long, help: "Bonjour service name")
    var service: String?

    @Option(name: .long, help: "Bonjour service type")
    var serviceType: String = "_swiftdatactl._tcp"

    @Option(name: .long, help: "Bonjour domain")
    var domain: String = "local."

    @Option(name: .long, help: "Direct host")
    var host: String?

    @Option(name: .long, help: "Direct port")
    var port: UInt16?

    mutating func run() async throws {
        try await runWithMappedErrors {
            let target = try resolveTarget(
                service: service,
                serviceType: serviceType,
                domain: domain,
                host: host,
                port: port
            )

            let client = SwiftDataCtlClient(target: target, token: token)
            let result = try await client.query(
                databaseID: db,
                sql: sql,
                maxRows: maxRows
            )

            if json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(result)
                print(String(decoding: data, as: UTF8.self))
                return
            }

            if !result.columns.isEmpty {
                print(result.columns.joined(separator: "\t"))
            }

            for row in result.rows {
                print(row.map(renderSQLValue).joined(separator: "\t"))
            }

            print("rows=\(result.rows.count) elapsedMs=\(result.elapsedMillis) truncated=\(result.truncated)")
        }
    }
}
