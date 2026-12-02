// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PetIsland",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PetIsland", targets: ["PetIsland"])
    ],
    targets: [
        .executableTarget(
            name: "PetIsland",
            path: "Sources/PetIsland"
        )
    ]
)
