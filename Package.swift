// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "myatlas",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "myatlas", targets: ["myatlas"]),
        .library(name: "MyAtlasCore", targets: ["MyAtlasCore"])
    ],
    dependencies: [
        .package(
            url: "https://github.com/maplibre/maplibre-gl-native-distribution.git",
            from: "6.31.0"
        )
    ],
    targets: [
        .target(name: "MyAtlasCore"),
        .target(
            name: "myatlas",
            dependencies: [
                "MyAtlasCore",
                .product(name: "MapLibre", package: "maplibre-gl-native-distribution", condition: .when(platforms: [.iOS]))
            ],
            path: "myatlas",
            exclude: [
                "Info.plist",
                "xtool-info.plist",
                "Resources"
            ]
        ),
        .testTarget(
            name: "MyAtlasCoreTests",
            dependencies: ["MyAtlasCore"]
        )
    ]
)
