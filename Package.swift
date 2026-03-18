// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "swiftdata-cli",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "SwiftDataCtlProtocol", targets: ["SwiftDataCtlProtocol"]),
        .library(name: "SwiftDataCtlHost", targets: ["SwiftDataCtlHost"]),
        .library(name: "SwiftDataCtlClient", targets: ["SwiftDataCtlClient"]),
        .executable(name: "swiftdatactl", targets: ["swiftdatactl"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0")
    ],
    targets: [
        .target(
            name: "SwiftDataCtlProtocol"
        ),
        .target(
            name: "SwiftDataCtlHost",
            dependencies: ["SwiftDataCtlProtocol"],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .target(
            name: "SwiftDataCtlClient",
            dependencies: ["SwiftDataCtlProtocol"]
        ),
        .executableTarget(
            name: "swiftdatactl",
            dependencies: [
                "SwiftDataCtlClient",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        )
    ]
)
