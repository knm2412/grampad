// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Grampad",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic: zeroing, averaging, steadiness, calibration. No UI and no trackpad, so it can be tested alone.
        .target(name: "ScaleCore"),
        .executableTarget(name: "Grampad", dependencies: ["ScaleCore"]),
        // Command Line Tools ship without XCTest, so tests are a plain executable.
        .executableTarget(name: "SelfTest", dependencies: ["ScaleCore"]),
    ]
)
