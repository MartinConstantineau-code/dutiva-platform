// swift-tools-version: 6.2
// The UniFFI-generated Swift, compiled and run against the core, the same
// calls a watchOS or visionOS client makes. `./run.sh` stages the
// generated sources and runs `swift test`; it works on Linux and macOS.

import Foundation
import PackageDescription

// Where libdutiva_uniffi (.so / .dylib) was built.
let libDir = ProcessInfo.processInfo.environment["DUTIVA_LIB_DIR"] ?? "../../../target/debug"

let package = Package(
    name: "DutivaCoreCheck",
    targets: [
        // The C header UniFFI generates, as a Clang module.
        .target(name: "DutivaCoreFFI", path: "Sources/DutivaCoreFFI"),
        // The generated Swift, unchanged.
        .target(
            name: "DutivaCore",
            dependencies: ["DutivaCoreFFI"],
            path: "Sources/DutivaCore",
            linkerSettings: [
                .unsafeFlags(["-L", libDir, "-Xlinker", "-rpath", "-Xlinker", libDir]),
                .linkedLibrary("dutiva_uniffi"),
            ]
        ),
        .testTarget(name: "DutivaCoreTests", dependencies: ["DutivaCore"]),
    ]
)
