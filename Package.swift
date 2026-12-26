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
            name: "AppKitCoordinator",
            targets: ["AppKitCoordinator"]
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
        .target(
            name: "AppKitCoordinator",
            dependencies: [
                .product(
                    name: "ObjCRuntimeToolbox",
                    package: "FrameworkToolbox",
                    condition: .when(platforms: [.macOS], traits: ["StateRestoration"])
                ),
            ]
        ),
        .target(
            name: "RxCoordinator",
            dependencies: [
                "AppKitCoordinator",
                .product(name: "RxSwift", package: "RxSwift"),
                .product(name: "RxCocoa", package: "RxSwift"),
            ]
        ),
        .testTarget(
            name: "AppKitCoordinatorTests",
            dependencies: ["AppKitCoordinator"]
        ),
        .testTarget(
            name: "RxCoordinatorTests",
            dependencies: [
                "AppKitCoordinator",
                "RxCoordinator",
                .product(name: "RxSwift", package: "RxSwift"),
            ]
        ),
    ],
    // Stays in the Swift 5 mode until both platform modules pass their behaviour tests.
    swiftLanguageModes: [.v5]
)
