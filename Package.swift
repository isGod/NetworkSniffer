// swift-tools-version:5.5
import PackageDescription

let package = Package(
    name: "NetworkSniffer",
    platforms: [
        .iOS(.v13)
    ],
    products: [
        .library(name: "NetworkSniffer", targets: ["NetworkSniffer"])
    ],
    targets: [
        .target(
            name: "NetworkSniffer",
            path: "Sources/NetworkSniffer"
        )
    ]
)
