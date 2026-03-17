import ArgumentParser
import Foundation
import SwiftDataCtlClient

@main
struct SwiftDataCtlCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "swiftdatactl",
        abstract: "CLI for SwiftDataCtl host connectivity",
        subcommands: [Discover.self, Ping.self]
    )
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

    mutating func validate() throws {
        let usingService = service != nil
        let usingHostPort = host != nil || port != nil

        if usingService == usingHostPort {
            throw ValidationError("Specify either --service OR --host/--port")
        }

        if usingHostPort && (host == nil || port == nil) {
            throw ValidationError("--host and --port must be provided together")
        }
    }

    mutating func run() async throws {
        let target: SwiftDataCtlTarget

        if let service {
            target = .bonjour(name: service, type: serviceType, domain: domain)
        } else {
            target = .hostPort(host: host!, port: port!)
        }

        let client = SwiftDataCtlClient(target: target, token: token)

        let start = Date()
        let response = try await client.ping()
        let latency = Date().timeIntervalSince(start) * 1000

        print("pong \(response.serverName) time=\(Int(latency))ms serverTime=\(response.serverTimeMillis)")
    }
}
