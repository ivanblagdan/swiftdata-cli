import Foundation
import Network

private final class DiscoveryState: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false
    private var servicesByID: [String: DiscoveredService] = [:]

    func claimResume() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if hasResumed {
            return false
        }

        hasResumed = true
        return true
    }

    func setServices(_ services: [String: DiscoveredService]) {
        lock.lock()
        servicesByID = services
        lock.unlock()
    }

    func sortedServices() -> [DiscoveredService] {
        lock.lock()
        let services = servicesByID.values.sorted { lhs, rhs in
            if lhs.name == rhs.name {
                return lhs.domain < rhs.domain
            }
            return lhs.name < rhs.name
        }
        lock.unlock()
        return services
    }
}

public struct DiscoveredService: Sendable {
    public let name: String
    public let type: String
    public let domain: String

    public init(name: String, type: String, domain: String) {
        self.name = name
        self.type = type
        self.domain = domain
    }
}

public enum SwiftDataCtlDiscoveryError: Error {
    case browserFailed(NWError)
}

public enum SwiftDataCtlDiscovery {
    public static func discover(
        serviceType: String = "_swiftdatactl._tcp",
        domain: String? = nil,
        timeoutSeconds: TimeInterval = 3
    ) async throws -> [DiscoveredService] {
        let descriptor = NWBrowser.Descriptor.bonjour(type: serviceType, domain: domain)
        let browser = NWBrowser(for: descriptor, using: .tcp)
        let queue = DispatchQueue(label: "SwiftDataCtlDiscovery.browser")

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[DiscoveredService], Error>) in
            let state = DiscoveryState()

            browser.stateUpdateHandler = { stateUpdate in
                switch stateUpdate {
                case .failed(let error):
                    guard state.claimResume() else { return }
                    browser.cancel()
                    continuation.resume(throwing: SwiftDataCtlDiscoveryError.browserFailed(error))
                default:
                    break
                }
            }

            browser.browseResultsChangedHandler = { results, _ in
                var nextByID: [String: DiscoveredService] = [:]

                for result in results {
                    guard case let .service(name, type, domain, _) = result.endpoint else {
                        continue
                    }

                    let service = DiscoveredService(name: name, type: type, domain: domain)
                    let id = "\(name)|\(type)|\(domain)"
                    nextByID[id] = service
                }

                state.setServices(nextByID)
            }

            browser.start(queue: queue)

            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                guard state.claimResume() else { return }
                browser.cancel()
                continuation.resume(returning: state.sortedServices())
            }
        }
    }
}
