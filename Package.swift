// swift-tools-version: 6.0
import PackageDescription

// Híd — Hungarian ↔ German live translator.
//
// This package holds `HidCore`: every decision the app makes that does not need
// UIKit/SwiftUI/AVFoundation. It is deliberately buildable on macOS *and* Linux so the
// turn state machine, wire codecs, copy deck and diagnostics can be test-driven and
// verified without an iOS simulator (`swift test`).
//
// The SwiftUI/AVFoundation app target (`Hid`) is NOT part of this package: it is
// generated from `project.yml` (XcodeGen) and can only be built by Xcode for iOS.
let package = Package(
    name: "HidCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HidCore", targets: ["HidCore"])
    ],
    targets: [
        .target(
            name: "HidCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "HidCoreTests",
            dependencies: ["HidCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
