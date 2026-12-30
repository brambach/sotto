// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sotto",
    platforms: [.macOS("15.4")],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: [])
    ],
    targets: [
        .target(name: "SottoCore"),
        .executableTarget(name: "Sotto", dependencies: ["SottoCore"]),
        .executableTarget(name: "SottoEngine", dependencies: [
            "SottoCore", .product(name: "FluidAudio", package: "FluidAudio")
        ]),
        .testTarget(name: "SottoCoreTests", dependencies: ["SottoCore", "Sotto"])
    ]
)
