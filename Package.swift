// swift-tools-version: 6.4

import PackageDescription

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
            name: "SwiftCoordinator"
        ),
        // What both platform modules share. Not a product: the platform modules
        // re-export it.
        .target(
            name: "CoordinatorSupport",
            dependencies: ["SwiftCoordinator"]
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
            ]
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
            ]
        ),
        .testTarget(
            name: "SwiftCoordinatorTests",
            dependencies: ["SwiftCoordinator"]
        ),
        .testTarget(
            name: "AppKitCoordinatorTests",
            dependencies: ["AppKitCoordinator"]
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
            ]
        ),
    ],
    // Stays in the Swift 5 mode until both platform modules pass their behaviour tests.
    swiftLanguageModes: [.v5]
)
