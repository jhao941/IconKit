// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "IconKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "IconKit", targets: ["IconKit"])],
    targets: [
        // Public API only: no private frameworks, nothing taken from Apple's shaders or assets.
        .target(name: "IconKit", resources: [.process("Shaders.metal")]),
        // Draws icons and compares them with the system renderer's pictures (`vitro render`).
        .executableTarget(name: "icon-compare", dependencies: ["IconKit"]),
        // Writes pictures and the numbers of `Look` for a port to check itself against.
        .executableTarget(name: "icon-reference", dependencies: ["IconKit"]),
    ],
    swiftLanguageModes: [.v5]
)
