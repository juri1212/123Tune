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
        .executable(name: "tune-sim", targets: ["TuneSim"]),
    ],
    targets: [
        .target(name: "TuneProtocol"),
        .target(name: "TuneTrack", dependencies: ["TuneProtocol"]),
        .executableTarget(
            name: "TuneSim",
            dependencies: ["TuneProtocol"],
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
    ]
)
