import Foundation
import Network

enum ConnectionFrameTransportError: Error {
    case invalidFrameLength
    case connectionClosed
}

final class ConnectionFrameTransport: @unchecked Sendable {
    private let connection: NWConnection
    private let maxFrameBytes: Int

    init(connection: NWConnection, maxFrameBytes: Int) {
        self.connection = connection
        self.maxFrameBytes = maxFrameBytes
    }

    func sendFrame(_ payload: Data) async throws {
        guard payload.count <= maxFrameBytes else {
            throw ConnectionFrameTransportError.invalidFrameLength
        }

        let length = UInt32(payload.count)
        let header = withUnsafeBytes(of: length.bigEndian) { Data($0) }
        var frame = Data()
        frame.reserveCapacity(header.count + payload.count)
        frame.append(header)
        frame.append(payload)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            })
        }
    }

    func receiveFrame() async throws -> Data {
        let header = try await receiveExactly(count: 4)
        let frameLength = header.reduce(UInt32(0)) { (partial, byte) in
            (partial << 8) | UInt32(byte)
        }

        guard frameLength > 0, Int(frameLength) <= maxFrameBytes else {
            throw ConnectionFrameTransportError.invalidFrameLength
        }

        return try await receiveExactly(count: Int(frameLength))
    }

    private func receiveExactly(count: Int) async throws -> Data {
        var buffer = Data()
        buffer.reserveCapacity(count)

        while buffer.count < count {
            let remaining = count - buffer.count
            let chunk = try await receiveChunk(maximumLength: remaining)

            if chunk.isEmpty {
                throw ConnectionFrameTransportError.connectionClosed
            }

            buffer.append(chunk)
        }

        return buffer
    }

    private func receiveChunk(maximumLength: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: maximumLength) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                    return
                }

                if isComplete {
                    continuation.resume(returning: Data())
                    return
                }

                continuation.resume(throwing: ConnectionFrameTransportError.connectionClosed)
            }
        }
    }
}
