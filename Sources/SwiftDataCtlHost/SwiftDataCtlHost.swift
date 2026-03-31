import Foundation
import Network
import SwiftData
import SwiftDataCtlProtocol

private final class ResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if hasResumed {
            return false
        }

        hasResumed = true
        return true
    }
}

public struct SwiftDataCtlHostOptions: Sendable {
    public var serviceType: String
    public var serviceName: String?
    public var authToken: String
    public var port: UInt16?
    public var maxFrameBytes: Int
    public var maxRowsPerQuery: Int
    public var maxSQLBytes: Int

    public init(
        serviceType: String = "_swiftdatactl._tcp",
        serviceName: String? = nil,
        authToken: String,
        port: UInt16? = nil,
        maxFrameBytes: Int = SwiftDataCtlWire.maxFrameBytes,
        maxRowsPerQuery: Int = 1_000,
        maxSQLBytes: Int = 20_000
    ) {
        self.serviceType = serviceType
        self.serviceName = serviceName
        self.authToken = authToken
        self.port = port
        self.maxFrameBytes = maxFrameBytes
        self.maxRowsPerQuery = maxRowsPerQuery
        self.maxSQLBytes = maxSQLBytes
    }
}

public struct SwiftDataCtlStore: @unchecked Sendable {
    public let id: String
    public let displayName: String
    public let container: ModelContainer
    public let sqliteURL: URL
    public let readOnly: Bool

    public init(
        id: String,
        displayName: String,
        container: ModelContainer,
        sqliteURL: URL,
        readOnly: Bool = true
    ) {
        self.id = id
        self.displayName = displayName
        self.container = container
        self.sqliteURL = sqliteURL
        self.readOnly = readOnly
    }
}

public enum SwiftDataCtlHostError: Error {
    case alreadyRunning
    case invalidPort(UInt16)
    case invalidMaxRowsPerQuery(Int)
    case invalidMaxSQLBytes(Int)
    case invalidStoreID(String)
    case duplicateStoreID(String)
    case autoLocateNoCandidates(searchDirectories: [URL], filenameHints: [String])
    case autoLocateNoSwiftDataStore(scannedCandidates: [URL], requiredTableNames: [String])
    case autoLocateAmbiguous(candidates: [URL])
    case autoLocateSQLiteInspectionFailed(url: URL, message: String)
    case sqliteURLMustBeFileURL(URL)
    case sqliteFileMissing(URL)
    case sqlitePathIsDirectory(URL)
    case sqliteFileUnreadable(URL)
    case listenerFailed(NWError)
}

public actor SwiftDataCtlHost {
    private let options: SwiftDataCtlHostOptions
    private let queue = DispatchQueue(label: "SwiftDataCtlHost.listener")

    private var listener: NWListener?
    private var storesByID: [String: SwiftDataCtlStore] = [:]

    public init(options: SwiftDataCtlHostOptions) {
        self.options = options
    }

    public var isRunning: Bool {
        listener != nil
    }

    public var listeningPort: UInt16? {
        listener?.port?.rawValue
    }

    public func register(_ store: SwiftDataCtlStore) throws {
        let trimmedID = store.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, trimmedID == store.id else {
            throw SwiftDataCtlHostError.invalidStoreID(store.id)
        }

        guard storesByID[store.id] == nil else {
            throw SwiftDataCtlHostError.duplicateStoreID(store.id)
        }

        try validateSQLiteURL(store.sqliteURL)
        storesByID[store.id] = store
    }

    public func register(
        container: ModelContainer,
        id: String,
        displayName: String,
        readOnly: Bool = true,
        autoLocate: SwiftDataCtlAutoLocateOptions = .init()
    ) throws {
        let sqliteURL = try SwiftDataSQLiteAutoLocator.locateSQLiteURL(options: autoLocate)

        try register(
            SwiftDataCtlStore(
                id: id,
                displayName: displayName,
                container: container,
                sqliteURL: sqliteURL,
                readOnly: readOnly
            )
        )
    }

    public func unregister(id: String) {
        storesByID.removeValue(forKey: id)
    }

    public func start() async throws {
        guard listener == nil else {
            throw SwiftDataCtlHostError.alreadyRunning
        }

        guard options.maxRowsPerQuery > 0 else {
            throw SwiftDataCtlHostError.invalidMaxRowsPerQuery(options.maxRowsPerQuery)
        }

        guard options.maxSQLBytes > 0 else {
            throw SwiftDataCtlHostError.invalidMaxSQLBytes(options.maxSQLBytes)
        }

        for store in storesByID.values {
            try validateSQLiteURL(store.sqliteURL)
        }

        let nwPort: NWEndpoint.Port?
        if let configuredPort = options.port {
            guard let validPort = NWEndpoint.Port(rawValue: configuredPort) else {
                throw SwiftDataCtlHostError.invalidPort(configuredPort)
            }
            nwPort = validPort
        } else {
            nwPort = nil
        }

        let listener: NWListener
        if let nwPort {
            listener = try NWListener(using: .tcp, on: nwPort)
        } else {
            listener = try NWListener(using: .tcp)
        }

        listener.service = NWListener.Service(
            name: options.serviceName ?? defaultServiceName,
            type: options.serviceType
        )

        listener.newConnectionHandler = { [weak self] (connection: NWConnection) in
            guard let self else {
                connection.cancel()
                return
            }

            connection.start(queue: self.queue)
            Task {
                await self.handle(connection)
            }
        }

        self.listener = listener

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let resumeGate = ResumeGate()

            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard resumeGate.claim() else { return }
                    continuation.resume(returning: ())
                case .failed(let error):
                    guard resumeGate.claim() else { return }
                    continuation.resume(throwing: SwiftDataCtlHostError.listenerFailed(error))
                default:
                    break
                }
            }

            listener.start(queue: queue)
        }
    }

    public func stop() async {
        listener?.cancel()
        listener = nil
    }

    private var defaultServiceName: String {
        ProcessInfo.processInfo.processName
    }

    private func validateSQLiteURL(_ sqliteURL: URL) throws {
        guard sqliteURL.isFileURL else {
            throw SwiftDataCtlHostError.sqliteURLMustBeFileURL(sqliteURL)
        }

        let path = sqliteURL.path
        var isDirectory: ObjCBool = false

        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw SwiftDataCtlHostError.sqliteFileMissing(sqliteURL)
        }

        guard !isDirectory.boolValue else {
            throw SwiftDataCtlHostError.sqlitePathIsDirectory(sqliteURL)
        }

        guard FileManager.default.isReadableFile(atPath: path) else {
            throw SwiftDataCtlHostError.sqliteFileUnreadable(sqliteURL)
        }
    }

    private func handle(_ connection: NWConnection) async {
        defer {
            connection.cancel()
        }

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let transport = ConnectionFrameTransport(
            connection: connection,
            maxFrameBytes: options.maxFrameBytes
        )

        var isAuthenticated = false

        do {
            while true {
                let frame = try await transport.receiveFrame()
                let request = try decoder.decode(SwiftDataCtlRequest.self, from: frame)

                let response = handleRequest(request, isAuthenticated: &isAuthenticated)
                let responseData = try encoder.encode(response)

                try await transport.sendFrame(responseData)
            }
        } catch {
            // Connection closed or malformed frame. End session.
        }
    }

    private func handleRequest(
        _ request: SwiftDataCtlRequest,
        isAuthenticated: inout Bool
    ) -> SwiftDataCtlResponse {
        switch request.payload {
        case .hello(let hello):
            if hello.protocolVersion.major != ProtocolVersion.current.major {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .protocolMismatch,
                            message: "Unsupported protocol major: \(hello.protocolVersion.major)"
                        )
                    )
                )
            }

            guard hello.token == options.authToken else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .authFailed,
                            message: "Invalid token"
                        )
                    )
                )
            }

            isAuthenticated = true
            return SwiftDataCtlResponse(
                id: request.id,
                payload: .hello(
                    HelloResponse(
                        protocolVersion: .current,
                        serverName: options.serviceName ?? defaultServiceName,
                        capabilities: [.ping, .listDatabases, .schema, .query]
                    )
                )
            )

        case .ping:
            guard isAuthenticated else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .authRequired,
                            message: "Call hello first"
                        )
                    )
                )
            }

            return SwiftDataCtlResponse(
                id: request.id,
                payload: .ping(
                    PingResponse(
                        serverName: options.serviceName ?? defaultServiceName,
                        serverTimeMillis: Int64(Date().timeIntervalSince1970 * 1000)
                    )
                )
            )

        case .listDatabases:
            guard isAuthenticated else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .authRequired,
                            message: "Call hello first"
                        )
                    )
                )
            }

            let databases = storesByID.values
                .map { store in
                    DatabaseSummary(
                        id: store.id,
                        displayName: store.displayName,
                        sqliteURL: store.sqliteURL,
                        readOnly: store.readOnly
                    )
                }
                .sorted { lhs, rhs in lhs.id < rhs.id }

            return SwiftDataCtlResponse(
                id: request.id,
                payload: .listDatabases(
                    ListDatabasesResponse(databases: databases)
                )
            )

        case .schema(let schemaRequest):
            guard isAuthenticated else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .authRequired,
                            message: "Call hello first"
                        )
                    )
                )
            }

            guard let store = storesByID[schemaRequest.databaseID] else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .databaseNotFound,
                            message: "Unknown database id: \(schemaRequest.databaseID)"
                        )
                    )
                )
            }

            do {
                let schema = try SQLiteSchemaIntrospector.describe(
                    databaseID: schemaRequest.databaseID,
                    sqliteURL: store.sqliteURL
                )

                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .schema(
                        SchemaResponse(schema: schema)
                    )
                )
            } catch {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .internalError,
                            message: "Failed to read schema: \(error)"
                        )
                    )
                )
            }

        case .query(let queryRequest):
            guard isAuthenticated else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .authRequired,
                            message: "Call hello first"
                        )
                    )
                )
            }

            guard let store = storesByID[queryRequest.databaseID] else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .databaseNotFound,
                            message: "Unknown database id: \(queryRequest.databaseID)"
                        )
                    )
                )
            }

            let sqlByteCount = queryRequest.sql.lengthOfBytes(using: .utf8)
            guard sqlByteCount > 0 else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .sqlInvalid,
                            message: "SQL is empty"
                        )
                    )
                )
            }

            guard sqlByteCount <= options.maxSQLBytes else {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .sqlInvalid,
                            message: "SQL exceeds max bytes \(options.maxSQLBytes)"
                        )
                    )
                )
            }

            if let requestedMaxRows = queryRequest.maxRows, requestedMaxRows <= 0 {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .invalidRequest,
                            message: "maxRows must be greater than zero"
                        )
                    )
                )
            }

            let maxRows = min(queryRequest.maxRows ?? options.maxRowsPerQuery, options.maxRowsPerQuery)

            do {
                let queryResult = try SQLiteQueryExecutor.execute(
                    sqliteURL: store.sqliteURL,
                    sql: queryRequest.sql,
                    params: queryRequest.params,
                    maxRows: maxRows
                )

                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .query(
                        QueryResponse(result: queryResult)
                    )
                )
            } catch let queryError as SQLiteQueryExecutorError {
                let mappedError = mapQueryError(queryError)
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(mappedError)
                )
            } catch {
                return SwiftDataCtlResponse(
                    id: request.id,
                    payload: .error(
                        SwiftDataCtlError(
                            code: .internalError,
                            message: "Query failed: \(error)"
                        )
                    )
                )
            }
        }
    }

    private func mapQueryError(_ error: SQLiteQueryExecutorError) -> SwiftDataCtlError {
        switch error {
        case .multipleStatements, .statementNotReadOnly:
            return SwiftDataCtlError(
                code: .sqlNotAllowed,
                message: "Only single read-only statements are allowed"
            )

        case .emptyStatement:
            return SwiftDataCtlError(
                code: .sqlInvalid,
                message: "SQL statement is empty"
            )

        case .parameterCountMismatch(let expected, let actual):
            return SwiftDataCtlError(
                code: .sqlInvalid,
                message: "Parameter count mismatch. Expected \(expected), got \(actual)"
            )

        case .invalidBase64Parameter(let index):
            return SwiftDataCtlError(
                code: .sqlInvalid,
                message: "Parameter at index \(index) is not valid base64"
            )

        case .prepareFailed(let message),
             .bindFailed(_, let message),
             .stepFailed(let message):
            return SwiftDataCtlError(
                code: .sqlInvalid,
                message: message
            )

        case .openFailed(let message):
            return SwiftDataCtlError(
                code: .internalError,
                message: message
            )
        }
    }
}
