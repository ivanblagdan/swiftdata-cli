import Foundation

public struct ProtocolVersion: Codable, Sendable, Equatable {
    public let major: Int
    public let minor: Int

    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    public static let current = ProtocolVersion(major: 1, minor: 0)
}

public enum SwiftDataCtlCapability: String, Codable, Sendable, CaseIterable {
    case ping
    case listDatabases
    case schema
    case query
}

public struct HelloRequest: Codable, Sendable {
    public let protocolVersion: ProtocolVersion
    public let token: String
    public let clientName: String

    public init(
        protocolVersion: ProtocolVersion = .current,
        token: String,
        clientName: String
    ) {
        self.protocolVersion = protocolVersion
        self.token = token
        self.clientName = clientName
    }
}

public struct HelloResponse: Codable, Sendable {
    public let protocolVersion: ProtocolVersion
    public let serverName: String
    public let capabilities: [SwiftDataCtlCapability]

    public init(
        protocolVersion: ProtocolVersion,
        serverName: String,
        capabilities: [SwiftDataCtlCapability]
    ) {
        self.protocolVersion = protocolVersion
        self.serverName = serverName
        self.capabilities = capabilities
    }
}

public struct PingRequest: Codable, Sendable {
    public let nonce: String?

    public init(nonce: String? = nil) {
        self.nonce = nonce
    }
}

public struct PingResponse: Codable, Sendable {
    public let serverName: String
    public let serverTimeMillis: Int64

    public init(serverName: String, serverTimeMillis: Int64) {
        self.serverName = serverName
        self.serverTimeMillis = serverTimeMillis
    }
}

public struct ListDatabasesRequest: Codable, Sendable {
    public init() {}
}

public struct DatabaseSummary: Codable, Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let sqliteURL: URL
    public let readOnly: Bool

    public init(id: String, displayName: String, sqliteURL: URL, readOnly: Bool) {
        self.id = id
        self.displayName = displayName
        self.sqliteURL = sqliteURL
        self.readOnly = readOnly
    }
}

public struct ListDatabasesResponse: Codable, Sendable {
    public let databases: [DatabaseSummary]

    public init(databases: [DatabaseSummary]) {
        self.databases = databases
    }
}

public struct SchemaRequest: Codable, Sendable {
    public let databaseID: String

    public init(databaseID: String) {
        self.databaseID = databaseID
    }
}

public struct DatabaseSchema: Codable, Sendable, Equatable {
    public let databaseID: String
    public let tables: [SchemaTable]

    public init(databaseID: String, tables: [SchemaTable]) {
        self.databaseID = databaseID
        self.tables = tables
    }
}

public struct SchemaTable: Codable, Sendable, Equatable {
    public let name: String
    public let columns: [SchemaColumn]
    public let indexes: [SchemaIndex]
    public let foreignKeys: [SchemaForeignKey]

    public init(
        name: String,
        columns: [SchemaColumn],
        indexes: [SchemaIndex],
        foreignKeys: [SchemaForeignKey]
    ) {
        self.name = name
        self.columns = columns
        self.indexes = indexes
        self.foreignKeys = foreignKeys
    }
}

public struct SchemaColumn: Codable, Sendable, Equatable {
    public let ordinal: Int
    public let name: String
    public let declaredType: String
    public let isNotNull: Bool
    public let defaultValue: String?
    public let primaryKeyPosition: Int

    public init(
        ordinal: Int,
        name: String,
        declaredType: String,
        isNotNull: Bool,
        defaultValue: String?,
        primaryKeyPosition: Int
    ) {
        self.ordinal = ordinal
        self.name = name
        self.declaredType = declaredType
        self.isNotNull = isNotNull
        self.defaultValue = defaultValue
        self.primaryKeyPosition = primaryKeyPosition
    }
}

public struct SchemaIndex: Codable, Sendable, Equatable {
    public let name: String
    public let isUnique: Bool
    public let origin: String
    public let isPartial: Bool
    public let columns: [String]

    public init(
        name: String,
        isUnique: Bool,
        origin: String,
        isPartial: Bool,
        columns: [String]
    ) {
        self.name = name
        self.isUnique = isUnique
        self.origin = origin
        self.isPartial = isPartial
        self.columns = columns
    }
}

public struct SchemaForeignKey: Codable, Sendable, Equatable {
    public let id: Int
    public let sequence: Int
    public let fromColumn: String
    public let toTable: String
    public let toColumn: String?
    public let onUpdate: String
    public let onDelete: String
    public let match: String

    public init(
        id: Int,
        sequence: Int,
        fromColumn: String,
        toTable: String,
        toColumn: String?,
        onUpdate: String,
        onDelete: String,
        match: String
    ) {
        self.id = id
        self.sequence = sequence
        self.fromColumn = fromColumn
        self.toTable = toTable
        self.toColumn = toColumn
        self.onUpdate = onUpdate
        self.onDelete = onDelete
        self.match = match
    }
}

public struct SchemaResponse: Codable, Sendable {
    public let schema: DatabaseSchema

    public init(schema: DatabaseSchema) {
        self.schema = schema
    }
}

public enum SQLValue: Sendable, Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blobBase64(String)
}

extension SQLValue: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case integer
        case real
        case text
        case blobBase64
    }

    private enum Kind: String, Codable {
        case null
        case integer
        case real
        case text
        case blobBase64
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .type)

        switch kind {
        case .null:
            self = .null
        case .integer:
            self = .integer(try container.decode(Int64.self, forKey: .integer))
        case .real:
            self = .real(try container.decode(Double.self, forKey: .real))
        case .text:
            self = .text(try container.decode(String.self, forKey: .text))
        case .blobBase64:
            self = .blobBase64(try container.decode(String.self, forKey: .blobBase64))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .null:
            try container.encode(Kind.null, forKey: .type)
        case .integer(let value):
            try container.encode(Kind.integer, forKey: .type)
            try container.encode(value, forKey: .integer)
        case .real(let value):
            try container.encode(Kind.real, forKey: .type)
            try container.encode(value, forKey: .real)
        case .text(let value):
            try container.encode(Kind.text, forKey: .type)
            try container.encode(value, forKey: .text)
        case .blobBase64(let value):
            try container.encode(Kind.blobBase64, forKey: .type)
            try container.encode(value, forKey: .blobBase64)
        }
    }
}

public struct QueryRequest: Codable, Sendable {
    public let databaseID: String
    public let sql: String
    public let params: [SQLValue]
    public let maxRows: Int?

    public init(databaseID: String, sql: String, params: [SQLValue] = [], maxRows: Int? = nil) {
        self.databaseID = databaseID
        self.sql = sql
        self.params = params
        self.maxRows = maxRows
    }
}

public struct QueryResult: Codable, Sendable, Equatable {
    public let columns: [String]
    public let rows: [[SQLValue]]
    public let truncated: Bool
    public let elapsedMillis: Int64

    public init(columns: [String], rows: [[SQLValue]], truncated: Bool, elapsedMillis: Int64) {
        self.columns = columns
        self.rows = rows
        self.truncated = truncated
        self.elapsedMillis = elapsedMillis
    }
}

public struct QueryResponse: Codable, Sendable {
    public let result: QueryResult

    public init(result: QueryResult) {
        self.result = result
    }
}

public enum SwiftDataCtlErrorCode: String, Codable, Sendable {
    case authRequired = "auth_required"
    case authFailed = "auth_failed"
    case protocolMismatch = "protocol_mismatch"
    case invalidRequest = "invalid_request"
    case databaseNotFound = "database_not_found"
    case sqlInvalid = "sql_invalid"
    case sqlNotAllowed = "sql_not_allowed"
    case internalError = "internal_error"
}

public struct SwiftDataCtlError: Codable, Sendable, Error {
    public let code: SwiftDataCtlErrorCode
    public let message: String

    public init(code: SwiftDataCtlErrorCode, message: String) {
        self.code = code
        self.message = message
    }
}

public enum SwiftDataCtlRequestPayload: Codable, Sendable {
    case hello(HelloRequest)
    case ping(PingRequest)
    case listDatabases(ListDatabasesRequest)
    case schema(SchemaRequest)
    case query(QueryRequest)
}

public enum SwiftDataCtlResponsePayload: Codable, Sendable {
    case hello(HelloResponse)
    case ping(PingResponse)
    case listDatabases(ListDatabasesResponse)
    case schema(SchemaResponse)
    case query(QueryResponse)
    case error(SwiftDataCtlError)
}

public struct SwiftDataCtlRequest: Codable, Sendable {
    public let id: String
    public let payload: SwiftDataCtlRequestPayload

    public init(id: String, payload: SwiftDataCtlRequestPayload) {
        self.id = id
        self.payload = payload
    }
}

public struct SwiftDataCtlResponse: Codable, Sendable {
    public let id: String
    public let payload: SwiftDataCtlResponsePayload

    public init(id: String, payload: SwiftDataCtlResponsePayload) {
        self.id = id
        self.payload = payload
    }
}

public enum SwiftDataCtlWire {
    public static let maxFrameBytes = 1_048_576
}
