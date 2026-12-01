// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CapgoCapacitorPrettyToast",
    platforms: [.iOS(.v16)],
    products: [
        .library(
            name: "CapgoCapacitorPrettyToast",
            targets: ["PrettyToastPlugin"])
    ],
    dependencies: [
        .package(url: "https://github.com/ionic-team/capacitor.git", from: "9.0.0")
    ],
    targets: [
        .target(
            name: "PrettyToastPlugin",
            dependencies: [
                .product(name: "Capacitor", package: "capacitor")
            ],
            path: "ios/Sources/PrettyToastPlugin"),
        .testTarget(
            name: "PrettyToastPluginTests",
            dependencies: ["PrettyToastPlugin"],
            path: "ios/Tests/PrettyToastPluginTests")
    ]
)
