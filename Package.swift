// swift-tools-version: 6.4

import PackageDescription

/// The default switches of a new package, on top of the Swift 6 language mode.
let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "swift-coordinator",
    platforms: [
        .macOS(.v12),
        .iOS(.v15),
        .macCatalyst(.v15),
        .tvOS(.v15),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "SwiftCoordinator",
            targets: ["SwiftCoordinator"]
        ),
        .library(
            name: "AppKitCoordinator",
            targets: ["AppKitCoordinator"]
        ),
        .library(
            name: "UIKitCoordinator",
            targets: ["UIKitCoordinator"]
        ),
        .library(
            name: "RxCoordinator",
            targets: ["RxCoordinator"]
        ),
    ],
    traits: [
        .trait(
            name: "StateRestoration",
            description: "Restores SceneCoordinator windows through AppKit state restoration. Adds a dependency on FrameworkToolbox."
        ),
        // Off by default: a client that does not enable it neither compiles the
        // restoration code nor resolves FrameworkToolbox.
        .default(enabledTraits: []),
    ],
    dependencies: [
        .package(
            url: "https://github.com/ReactiveX/RxSwift",
            from: "6.0.0"
        ),
        .package(
            url: "https://github.com/Mx-Iris/FrameworkToolbox",
            from: "0.21.0"
        ),
    ],
    targets: [
        // Routing only. Imports no user interface framework, so view models and
        // cross-platform code can depend on it alone.
        .target(
            name: "SwiftCoordinator",
            swiftSettings: swiftSettings
        ),
        // What both platform modules share. Not a product: the platform modules
        // re-export it.
        .target(
            name: "CoordinatorSupport",
            dependencies: ["SwiftCoordinator"],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "AppKitCoordinator",
            dependencies: [
                "SwiftCoordinator",
                "CoordinatorSupport",
                .product(
                    name: "ObjCRuntimeToolbox",
                    package: "FrameworkToolbox",
                    condition: .when(platforms: [.macOS], traits: ["StateRestoration"])
                ),
            ],
            swiftSettings: swiftSettings
        ),
        .target(
            name: "UIKitCoordinator",
            dependencies: [
                "SwiftCoordinator",
                "CoordinatorSupport",
            ]
        ),
        .target(
            name: "RxCoordinator",
            dependencies: [
                "SwiftCoordinator",
                "AppKitCoordinator",
                "UIKitCoordinator",
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "RxCocoa", package: "RxSwift"),
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "SwiftCoordinatorTests",
            dependencies: ["SwiftCoordinator"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "AppKitCoordinatorTests",
            dependencies: ["AppKitCoordinator"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "UIKitCoordinatorTests",
            dependencies: ["UIKitCoordinator"]
        ),
        .testTarget(
            name: "RxCoordinatorTests",
            dependencies: [
                "AppKitCoordinator",
                "UIKitCoordinator",
                "RxCoordinator",
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "RxCocoa", package: "RxSwift"),
            ],
            swiftSettings: swiftSettings
        ),
    ],
    // The language mode of the targets that do not use `swiftSettings` yet: UIKitCoordinator
    // and its tests.
    swiftLanguageModes: [.v5]
)
