// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "star_sphere_assistant",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "star-sphere-assistant", targets: ["star_sphere_assistant"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "star_sphere_assistant",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
