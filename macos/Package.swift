// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-clients",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        // Fast also in a debug build: the tests work with many entries
        .target(name: "ClientsCore", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .executableTarget(name: "NovrinClients", dependencies: [
            "ClientsCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ]),
        .testTarget(name: "ClientsCoreTests", dependencies: ["ClientsCore"]),
        .testTarget(name: "NovrinClientsTests", dependencies: ["NovrinClients", "ClientsCore"]),
    ],
    swiftLanguageModes: [.v6]
)
