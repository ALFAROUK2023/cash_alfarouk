// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CashAlfarouk",
    defaultLocalization: "ar",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "CashAlfarouk",
            targets: ["CashAlfarouk"]
        )
    ],
    targets: [
        .target(
            name: "CashAlfarouk",
            path: "CashAlfarouk",
            exclude: [
                "Assets.xcassets",
                "Info.plist"
            ],
            linkerSettings: [
                .linkedLibrary("z")
            ]
        ),
        .testTarget(
            name: "CashAlfaroukTests",
            dependencies: ["CashAlfarouk"],
            path: "CashAlfaroukTests"
        )
    ]
)
