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

public enum SwiftDataCtlErrorCode: String, Codable, Sendable {
    case authRequired = "auth_required"
    case authFailed = "auth_failed"
    case protocolMismatch = "protocol_mismatch"
    case invalidRequest = "invalid_request"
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
}

public enum SwiftDataCtlResponsePayload: Codable, Sendable {
    case hello(HelloResponse)
    case ping(PingResponse)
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
