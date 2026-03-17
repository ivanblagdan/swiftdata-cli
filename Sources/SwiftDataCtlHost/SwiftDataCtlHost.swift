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

public struct SwiftDataCtlHostOptions: Sendable {
    public var serviceType: String
    public var serviceName: String?
    public var authToken: String
    public var port: UInt16?
    public var maxFrameBytes: Int

    public init(
        serviceType: String = "_swiftdatactl._tcp",
        serviceName: String? = nil,
        authToken: String,
        port: UInt16? = nil,
        maxFrameBytes: Int = SwiftDataCtlWire.maxFrameBytes
    ) {
        self.serviceType = serviceType
        self.serviceName = serviceName
        self.authToken = authToken
        self.port = port
        self.maxFrameBytes = maxFrameBytes
    }
}

public enum SwiftDataCtlHostError: Error {
    case alreadyRunning
    case invalidPort(UInt16)
    case listenerFailed(NWError)
}

public actor SwiftDataCtlHost {
    private let options: SwiftDataCtlHostOptions
    private let queue = DispatchQueue(label: "SwiftDataCtlHost.listener")

    private var listener: NWListener?

    public init(options: SwiftDataCtlHostOptions) {
        self.options = options
    }

    public var isRunning: Bool {
        listener != nil
    }

    public var listeningPort: UInt16? {
        listener?.port?.rawValue
    }

    public func start() async throws {
        guard listener == nil else {
            throw SwiftDataCtlHostError.alreadyRunning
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
                        capabilities: [.ping]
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
        }
    }
}
