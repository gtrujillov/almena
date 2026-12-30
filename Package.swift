// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Almena",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Almena", targets: ["Almena"])],
    // macOS uses ImageIO and Compression instead of SwiftTerm's PortableGraphics.
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6", traits: [])
    ],
    targets: [
        .executableTarget(
            name: "Almena",
            dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")],
            resources: [.copy("Resources/Agents.json"), .copy("Resources/Languages")]
        ),
        .testTarget(name: "AlmenaTests", dependencies: ["Almena"])
    ],
    swiftLanguageModes: [.v5]
)
