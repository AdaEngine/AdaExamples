// swift-tools-version: 6.2
import PackageDescription
import Foundation

// Build.cmd stages this exact revision as a root dependency so SwiftPM can
// load Ada's two nested packages (Gravity and StudioCore) on Windows.
let engineRevision = "1c334f42b271fb59286d29dd4e0a0f56ea2e0630"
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
            linkerSettings: ["xaudio2", "ole32", "user32"].map { .linkedLibrary($0, .when(platforms: [.windows])) }),
        .executableTarget(
            name: "ZergRush",
            dependencies: [.target(name: "BeatClock")]
                + ["AdaEngine", "AdaPlatform", "AdaRender", "AdaScene", "AdaCorePipelines", "AdaAnimation",
                   "AdaAssets", "AdaUI", "Math"].map {
                    .product(name: $0, package: sdk == nil ? "Ada" : "AdaEngine")
                },
            linkerSettings: [.unsafeFlags([
                "-Xclang-linker", "-mexec-model=reactor",
                "-Xlinker", "--export-if-defined=main",
                "-Xlinker", "--export-if-defined=__main_argc_argv",
                "-Xlinker", "-z", "-Xlinker", "stack-size=8388608",
                "-Xlinker", "--strip-all",
            ], .when(platforms: [.wasi]))]),
    ]
)
