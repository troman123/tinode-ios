// swift-tools-version:5.9
//
// Swift Package manifest for the Tinode iOS SDK.
//
// Why this file exists:
// The repository ships Xcode projects (TinodeSDK.xcodeproj, Tinodios.xcodeproj,
// TinodiosDB.xcodeproj) but no SwiftPM manifest, so the SDK cannot be consumed by
// projects that integrate dependencies through Swift Package Manager. This manifest
// exposes the existing `TinodeSDK/` sources as a SwiftPM library without moving,
// renaming or rewriting any source file.
//
// Scope: core SDK only. `TinodiosDB/` is deliberately NOT declared here — it depends
// on SQLite.swift and SwiftKeychainWrapper (see Podfile) and therefore needs its own
// dependency and licence review before it can be offered as a package product.

import PackageDescription

let package = Package(
    name: "TinodeSDK",

    // iOS only, and this is a hard source-level constraint rather than a packaging choice:
    // TinodeSDK/model/TheCard.swift stores and decodes avatars as `UIImage`
    // (see `cachedImage`, `init(image:)`, `var image`, `init(fn:avatar:note:)`), and UIKit
    // is unavailable on macOS. Declaring macOS here would advertise a platform on which the
    // target cannot compile. `swift build` / `swift test` run on a macOS host therefore fail
    // by design; the supported verification path is an iOS (or iOS Simulator) build.
    platforms: [
        .iOS(.v17)
    ],

    products: [
        .library(
            name: "TinodeSDK",
            targets: ["TinodeSDK"]
        )
    ],

    targets: [
        .target(
            name: "TinodeSDK",
            path: "TinodeSDK",

            // Both files belong to the Xcode framework target, not to a SwiftPM target:
            //  - Info.plist is supplied by SwiftPM itself for package products.
            //  - TinodeSDK.h is the framework umbrella header; this target is pure Swift
            //    and exposes no Objective-C interface, so the header has no consumer.
            // Leaving either in place makes SwiftPM fail with "found unhandled resource".
            exclude: [
                "Info.plist",
                "TinodeSDK.h"
            ]
        ),

        .testTarget(
            name: "TinodeSDKTests",
            dependencies: ["TinodeSDK"],
            path: "TinodeSDKTests",

            // Same reasoning as above: the test bundle's Info.plist is an Xcode artifact.
            exclude: [
                "Info.plist"
            ]
        )
    ]
)
