// swift-tools-version: 6.2
import Foundation
import PackageDescription

let engine = ProcessInfo.processInfo.environment["ADAENGINE_PACKAGE_PATH"].map {
    Package.Dependency.package(name: "AdaEngine", path: $0)
} ?? .package(url: "https://github.com/AdaEngine/AdaEngine.git", revision: "f3a2b2cee36f2409960963e1f98c7e65bbb62aa0")

let package = Package(
    name: "HordeSurvival",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "HordeSurvival", targets: ["HordeSurvival"])],
    dependencies: [engine],
    targets: [
        .executableTarget(
            name: "HordeSurvival",
            dependencies: ["HordeKit"],
            path: "Sources/Launcher",
            linkerSettings: [.unsafeFlags([
                "-Xclang-linker", "-mexec-model=reactor",
                "-Xlinker", "--export-if-defined=main",
                "-Xlinker", "--export-if-defined=__main_argc_argv"
            ], .when(platforms: [.wasi]))]
        ),
        .target(
            name: "HordeKit",
            dependencies: [.product(name: "AdaEngine", package: "AdaEngine")],
            path: "Sources/HordeSurvival"
        ),
        .testTarget(name: "HordeTests", dependencies: ["HordeKit"])
    ]
)
