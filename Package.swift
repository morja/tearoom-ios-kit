// swift-tools-version:6.2
import PackageDescription

// Small shared Swift libraries for the tearoom.one apps (ADR-0001). No external packages.
let package = Package(
    name: "tearoom-ios-kit",
    // iOS is the target (ADR-0001); macOS only so `swift test` runs the pure rules on the Mac (ADR-0004).
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "TearoomUnlock", targets: ["TearoomUnlock"]),
        .library(name: "TearoomReview", targets: ["TearoomReview"]),
    ],
    targets: [
        // One permanent one-time purchase through StoreKit 2: the rules and the flow, no storage, no text (ADR-0002).
        .target(name: "TearoomUnlock", path: "Sources/TearoomUnlock"),

        // The rules without StoreKit. The flow tests against `Unlock.storekit` live in the same folder but compile only
        // in the test host app (`TestHost/`), because StoreKitTest needs an app around it (ADR-0004).
        .testTarget(
            name: "TearoomUnlockTests",
            dependencies: ["TearoomUnlock"],
            path: "Tests/TearoomUnlockTests",
            exclude: ["Unlock.storekit"]
        ),

        // When to ask for a rating: the one rule of every app, pure, no StoreKit, no storage, no text (ADR-0005).
        .target(name: "TearoomReview", path: "Sources/TearoomReview"),
        .testTarget(name: "TearoomReviewTests", dependencies: ["TearoomReview"], path: "Tests/TearoomReviewTests"),
    ]
)
