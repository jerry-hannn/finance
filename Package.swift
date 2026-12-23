// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DuetCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DuetCore",
            targets: ["DuetCore"]
        )
    ],
    targets: [
        .target(
            name: "DuetCore",
            path: "Packages/DuetCore/Sources/DuetCore"
        ),
        .testTarget(
            name: "DuetCoreTests",
            dependencies: ["DuetCore"],
            path: "Packages/DuetCore/Tests/DuetCoreTests"
        )
    ]
)
