// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Underglass",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Underglass", targets: ["Underglass"])
    ],
    targets: [
        .executableTarget(
            name: "Underglass",
            path: "Sources/Underglass",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SystemConfiguration")
            ]
        )
    ]
)
