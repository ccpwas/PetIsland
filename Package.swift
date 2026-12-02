// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchPet",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotchPet", targets: ["NotchPet"])
    ],
    targets: [
        .executableTarget(
            name: "NotchPet",
            path: "Sources/NotchPet"
        )
    ]
)
