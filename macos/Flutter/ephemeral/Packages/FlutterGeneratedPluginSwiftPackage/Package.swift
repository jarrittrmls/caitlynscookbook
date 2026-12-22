// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.
//
// Generated file. Do not edit.
//

import PackageDescription

let package = Package(
    name: "FlutterGeneratedPluginSwiftPackage",
    platforms: [
        .macOS("12.0")
    ],
    products: [
        .library(name: "FlutterGeneratedPluginSwiftPackage", type: .static, targets: ["FlutterGeneratedPluginSwiftPackage"])
    ],
    dependencies: [
        .package(name: "file_selector_macos", path: "../.packages/file_selector_macos-0.9.5+2"),
        .package(name: "firebase_core", path: "../.packages/firebase_core"),
        .package(name: "cloud_firestore", path: "../.packages/cloud_firestore-7.3.0"),
        .package(name: "cloud_functions", path: "../.packages/cloud_functions-7.2.0"),
        .package(name: "firebase_auth", path: "../.packages/firebase_auth-7.2.0"),
        .package(name: "firebase_storage", path: "../.packages/firebase_storage-14.2.0"),
        .package(name: "flutter_image_compress_macos", path: "../.packages/flutter_image_compress_macos-1.1.0"),
        .package(name: "package_info_plus", path: "../.packages/package_info_plus-10.2.2"),
        .package(name: "share_plus", path: "../.packages/share_plus-13.3.1"),
        .package(name: "sqflite_darwin", path: "../.packages/sqflite_darwin-2.4.6"),
        .package(name: "url_launcher_macos", path: "../.packages/url_launcher_macos-3.2.6"),
        .package(name: "wakelock_plus", path: "../.packages/wakelock_plus-1.8.2"),
        .package(name: "webview_flutter_wkwebview", path: "../.packages/webview_flutter_wkwebview-3.27.2"),
        .package(name: "FlutterFramework", path: "../.packages/FlutterFramework")
    ],
    targets: [
        .target(
            name: "FlutterGeneratedPluginSwiftPackage",
            dependencies: [
                .product(name: "file-selector-macos", package: "file_selector_macos"),
                .product(name: "firebase-core", package: "firebase_core"),
                .product(name: "cloud-firestore", package: "cloud_firestore"),
                .product(name: "cloud-functions", package: "cloud_functions"),
                .product(name: "firebase-auth", package: "firebase_auth"),
                .product(name: "firebase-storage", package: "firebase_storage"),
                .product(name: "flutter-image-compress-macos", package: "flutter_image_compress_macos"),
                .product(name: "package-info-plus", package: "package_info_plus"),
                .product(name: "share-plus", package: "share_plus"),
                .product(name: "sqflite-darwin", package: "sqflite_darwin"),
                .product(name: "url-launcher-macos", package: "url_launcher_macos"),
                .product(name: "wakelock-plus", package: "wakelock_plus"),
                .product(name: "webview-flutter-wkwebview", package: "webview_flutter_wkwebview"),
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
)
