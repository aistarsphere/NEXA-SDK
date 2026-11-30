// swift-tools-version:6.0
// AMEER's macOS menu-bar helper: local «أمير» wake detection (the Android
// detector, ported) and the standby pill at the notch. Build the .app with
// build_helper.sh; run ./fetch_onnxruntime.sh first (the build script does).
import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let ortLib = "\(root)/Vendor/onnxruntime/lib"

let package = Package(
    name: "AmeerHelper",
    platforms: [.macOS(.v14)],
    targets: [
        // Thin C layer over ONNX Runtime's C API (headers fetched, not committed).
        .target(
            name: "COnnxRuntime",
            cSettings: [.unsafeFlags(["-I", "\(root)/Vendor/onnxruntime/include"])],
            linkerSettings: [
                .linkedLibrary("onnxruntime"),
                .unsafeFlags([
                    "-L", ortLib,
                    // Packaged app: Contents/Frameworks. Tests: the fetched copy.
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
                    "-Xlinker", "-rpath", "-Xlinker", ortLib,
                ]),
            ]
        ),
        .target(name: "WakeEngine", dependencies: ["COnnxRuntime"]),
        .executableTarget(
            name: "AmeerHelper",
            dependencies: ["WakeEngine"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "WakeEngineTests",
            dependencies: ["WakeEngine"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
