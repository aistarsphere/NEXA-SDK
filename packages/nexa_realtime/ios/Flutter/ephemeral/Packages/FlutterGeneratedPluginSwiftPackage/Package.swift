// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.
//
// Generated file. Do not edit.
//

import PackageDescription

let package = Package(
    name: "FlutterGeneratedPluginSwiftPackage",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "FlutterGeneratedPluginSwiftPackage", type: .static, targets: ["FlutterGeneratedPluginSwiftPackage"])
    ],
    dependencies: [
        .package(name: "connectivity_plus", path: "../.packages/connectivity_plus-7.3.2"),
        .package(name: "device_info_plus", path: "../.packages/device_info_plus-13.3.0"),
        .package(name: "flutter_webrtc", path: "../.packages/flutter_webrtc-1.6.2+hotfix.4"),
        .package(name: "livekit_client", path: "../.packages/livekit_client-2.13.1"),
        .package(name: "star_sphere_realtime", path: "../.packages/star_sphere_realtime"),
        .package(name: "FlutterFramework", path: "../.packages/FlutterFramework")
    ],
    targets: [
        .target(
            name: "FlutterGeneratedPluginSwiftPackage",
            dependencies: [
                .product(name: "connectivity-plus", package: "connectivity_plus"),
                .product(name: "device-info-plus", package: "device_info_plus"),
                .product(name: "flutter-webrtc", package: "flutter_webrtc"),
                .product(name: "livekit-client", package: "livekit_client"),
                .product(name: "star-sphere-realtime", package: "star_sphere_realtime"),
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
