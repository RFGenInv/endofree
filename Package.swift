// swift-tools-version:5.9
import PackageDescription

// Not needed to build the app: open FlightScopeBaseball.xcodeproj for that.
// This lets `swift test` check everything that isn't a screen (the Mevo+
// conversation, the physics, the stats) on any machine, no iPhone required.
let package = Package(
    name: "SwingCore",
    targets: [
        .target(name: "SwingCore", path: "FlightScopeBaseball", sources: ["Mevo", "Model", "Physics"]),
        .testTarget(name: "SwingCoreTests", dependencies: ["SwingCore"])
    ]
)
