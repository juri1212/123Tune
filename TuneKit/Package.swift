// swift-tools-version: 6.2
import Foundation
import PackageDescription

// The simulator talks to Bluetooth, so macOS wants a usage description in its
// Info.plist. A command-line tool has no bundle, so the plist is embedded in
// the binary's __TEXT,__info_plist section.
let simulatorInfoPlist = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Sources/TuneSim/Info.plist")
    .path

let package = Package(
    name: "TuneKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TuneProtocol", targets: ["TuneProtocol"]),
        .library(name: "TuneTrack", targets: ["TuneTrack"]),
        .library(name: "TuneEngine", targets: ["TuneEngine"]),
        .library(name: "TuneDashCore", targets: ["TuneDashCore"]),
        .executable(name: "tune-sim", targets: ["TuneSim"]),
    ],
    targets: [
        .target(name: "TuneProtocol"),
        .target(name: "TuneTrack", dependencies: ["TuneProtocol"]),
        // The simulated engine and ignition: tune-sim streams it, the app's demo mode runs it.
        .target(name: "TuneEngine", dependencies: ["TuneProtocol"]),
        // The dashboard's logic that doesn't need UIKit, here so it can be unit tested.
        .target(name: "TuneDashCore", dependencies: ["TuneTrack"]),
        .executableTarget(
            name: "TuneSim",
            dependencies: ["TuneProtocol", "TuneEngine"],
            exclude: ["Info.plist"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("InferIsolatedConformances"),
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", simulatorInfoPlist,
                ]),
            ]
        ),
        .testTarget(name: "TuneProtocolTests", dependencies: ["TuneProtocol"]),
        .testTarget(name: "TuneTrackTests", dependencies: ["TuneTrack"]),
        .testTarget(name: "TuneEngineTests", dependencies: ["TuneEngine", "TuneProtocol"]),
        .testTarget(name: "TuneDashCoreTests", dependencies: ["TuneDashCore", "TuneTrack"]),
    ]
)
