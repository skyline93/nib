// swift-tools-version:5.9
import PackageDescription

// NibKit holds everything that reads the host (CPU / GPU / memory /
// network) plus the pure formatting helpers; it has no UI, so it can be
// unit-tested. Nib is the thin AppKit + SwiftUI shell on top.
let package = Package(
    name: "Nib",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "NibKit", path: "Sources/NibKit"),
        .executableTarget(name: "Nib", dependencies: ["NibKit"], path: "Sources/Nib"),
        .testTarget(name: "NibKitTests", dependencies: ["NibKit"], path: "Tests/NibKitTests"),
    ]
)
