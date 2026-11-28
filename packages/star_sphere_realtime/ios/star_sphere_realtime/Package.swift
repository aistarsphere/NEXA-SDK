// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "star_sphere_realtime",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "star-sphere-realtime", targets: ["star_sphere_realtime"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "star_sphere_realtime",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
