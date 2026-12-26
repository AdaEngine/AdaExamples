// swift-tools-version: 6.2
import PackageDescription
import Foundation

// Build.cmd stages this exact revision as a root dependency so SwiftPM can
// load Ada's two nested packages (Gravity and StudioCore) on Windows.
let engineRevision = "52e848ea8fcc5307aff2e9ca768674cd3c2dab4a"
let sdk = ProcessInfo.processInfo.environment["ADAENGINE_PACKAGE_PATH"]
let engine = sdk.map { Package.Dependency.package(name: "AdaEngine", path: $0) }
    ?? .package(url: "https://github.com/AdaEngine/Ada.git", revision: engineRevision)

let package = Package(
    name: "ZergRush",
    products: [.executable(name: "ZergRush", targets: ["ZergRush"])],
    dependencies: [engine],
    targets: [
        .target(
            name: "BeatClock",
            linkerSettings: [.linkedLibrary("xaudio2"), .linkedLibrary("ole32"), .linkedLibrary("user32")]),
        .executableTarget(
            name: "ZergRush",
            dependencies: [.target(name: "BeatClock")]
                + ["AdaEngine", "AdaPlatform", "AdaRender", "AdaScene", "AdaCorePipelines", "AdaAnimation",
                   "AdaAssets", "AdaUI", "Math"].map {
                    .product(name: $0, package: sdk == nil ? "Ada" : "AdaEngine")
                }),
    ]
)
