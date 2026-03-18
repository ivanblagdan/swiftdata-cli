import Foundation
import Network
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

public enum SwiftDataCtlTarget: Sendable {
    case hostPort(host: String, port: UInt16)
    case bonjour(name: String, type: String = "_swiftdatactl._tcp", domain: String = "local.")

    var endpoint: NWEndpoint {
        switch self {
        case .hostPort(let host, let port):
            let nwPort = NWEndpoint.Port(rawValue: port)!
            return .hostPort(host: NWEndpoint.Host(host), port: nwPort)
        case .bonjour(let name, let type, let domain):
            return .service(name: name, type: type, domain: domain, interface: nil)
        }
    }
}

public enum SwiftDataCtlClientError: Error {
    case invalidTargetPort(UInt16)
    case connectionFailed(NWError)
    case connectionCancelled
    case remote(SwiftDataCtlError)
    case unexpectedResponse
}

public actor SwiftDataCtlClient {
    private let target: SwiftDataCtlTarget
    private let token: String
    private let clientName: String
    private let queue = DispatchQueue(label: "SwiftDataCtlClient.connection")

    public init(target: SwiftDataCtlTarget, token: String, clientName: String = "swiftdatactl") {
        self.target = target
        self.token = token
        self.clientName = clientName
    }

    public func ping() async throws -> PingResponse {
        let connection = try await openConnection()
        defer { connection.cancel() }

        let transport = ConnectionFrameTransport(
            connection: connection,
            maxFrameBytes: SwiftDataCtlWire.maxFrameBytes
        )

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        try await authenticate(
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        let pingResponse = try await sendRequest(
            payload: .ping(PingRequest()),
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        switch pingResponse.payload {
        case .ping(let payload):
            return payload
        case .error(let error):
            throw SwiftDataCtlClientError.remote(error)
        default:
            throw SwiftDataCtlClientError.unexpectedResponse
        }
    }

    public func listDatabases() async throws -> [DatabaseSummary] {
        let connection = try await openConnection()
        defer { connection.cancel() }

        let transport = ConnectionFrameTransport(
            connection: connection,
            maxFrameBytes: SwiftDataCtlWire.maxFrameBytes
        )

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        try await authenticate(
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        let response = try await sendRequest(
            payload: .listDatabases(ListDatabasesRequest()),
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        switch response.payload {
        case .listDatabases(let payload):
            return payload.databases
        case .error(let error):
            throw SwiftDataCtlClientError.remote(error)
        default:
            throw SwiftDataCtlClientError.unexpectedResponse
        }
    }

    public func schema(databaseID: String) async throws -> DatabaseSchema {
        let connection = try await openConnection()
        defer { connection.cancel() }

        let transport = ConnectionFrameTransport(
            connection: connection,
            maxFrameBytes: SwiftDataCtlWire.maxFrameBytes
        )

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        try await authenticate(
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        let response = try await sendRequest(
            payload: .schema(SchemaRequest(databaseID: databaseID)),
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        switch response.payload {
        case .schema(let payload):
            return payload.schema
        case .error(let error):
            throw SwiftDataCtlClientError.remote(error)
        default:
            throw SwiftDataCtlClientError.unexpectedResponse
        }
    }

    public func query(
        databaseID: String,
        sql: String,
        params: [SQLValue] = [],
        maxRows: Int? = nil
    ) async throws -> QueryResult {
        let connection = try await openConnection()
        defer { connection.cancel() }

        let transport = ConnectionFrameTransport(
            connection: connection,
            maxFrameBytes: SwiftDataCtlWire.maxFrameBytes
        )

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        try await authenticate(
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        let response = try await sendRequest(
            payload: .query(
                QueryRequest(
                    databaseID: databaseID,
                    sql: sql,
                    params: params,
                    maxRows: maxRows
                )
            ),
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        switch response.payload {
        case .query(let payload):
            return payload.result
        case .error(let error):
            throw SwiftDataCtlClientError.remote(error)
        default:
            throw SwiftDataCtlClientError.unexpectedResponse
        }
    }

    private func openConnection() async throws -> NWConnection {
        if case .hostPort(_, let port) = target,
           NWEndpoint.Port(rawValue: port) == nil {
            throw SwiftDataCtlClientError.invalidTargetPort(port)
        }

        let connection = NWConnection(to: target.endpoint, using: .tcp)

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<NWConnection, Error>) in
            let resumeGate = ResumeGate()

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard resumeGate.claim() else { return }
                    continuation.resume(returning: connection)
                case .failed(let error):
                    guard resumeGate.claim() else { return }
                    continuation.resume(throwing: SwiftDataCtlClientError.connectionFailed(error))
                case .cancelled:
                    guard resumeGate.claim() else { return }
                    continuation.resume(throwing: SwiftDataCtlClientError.connectionCancelled)
                default:
                    break
                }
            }

            connection.start(queue: queue)
        }
    }

    private func authenticate(
        transport: ConnectionFrameTransport,
        encoder: JSONEncoder,
        decoder: JSONDecoder
    ) async throws {
        let response = try await sendRequest(
            payload: .hello(
                HelloRequest(
                    protocolVersion: .current,
                    token: token,
                    clientName: clientName
                )
            ),
            transport: transport,
            encoder: encoder,
            decoder: decoder
        )

        switch response.payload {
        case .hello:
            return
        case .error(let error):
            throw SwiftDataCtlClientError.remote(error)
        default:
            throw SwiftDataCtlClientError.unexpectedResponse
        }
    }

    private func sendRequest(
        payload: SwiftDataCtlRequestPayload,
        transport: ConnectionFrameTransport,
        encoder: JSONEncoder,
        decoder: JSONDecoder
    ) async throws -> SwiftDataCtlResponse {
        let request = SwiftDataCtlRequest(
            id: UUID().uuidString,
            payload: payload
        )

        let requestData = try encoder.encode(request)
        try await transport.sendFrame(requestData)

        let responseData = try await transport.receiveFrame()
        return try decoder.decode(SwiftDataCtlResponse.self, from: responseData)
    }
}
