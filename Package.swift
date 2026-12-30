// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Almena",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Almena", targets: ["Almena"]),
        .executable(name: "almena-indexer", targets: ["almena-indexer"])
    ],
    // macOS uses ImageIO and Compression instead of SwiftTerm's PortableGraphics.
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6", traits: []),
        .package(url: "https://github.com/tree-sitter/tree-sitter", exact: "0.25.10"),
        // 0.7.6 with its generated files, which the ordinary tag does not include.
        .package(url: "https://github.com/alex-pinkus/tree-sitter-swift", revision: "e7b65eeb55258f819729afed53c48e3075c0b21d")
    ],
    targets: [
        .target(name: "CodeFacts"),
        .executableTarget(
            name: "Almena",
            dependencies: ["CodeFacts", .product(name: "SwiftTerm", package: "SwiftTerm")],
            resources: [.copy("Resources/Agents.json"), .copy("Resources/Languages")]
        ),
        // Reads code written by others, so it is a program of its own, without network and without permission to write.
        .executableTarget(
            name: "almena-indexer",
            dependencies: [
                "CodeFacts",
                .product(name: "TreeSitter", package: "tree-sitter"),
                .product(name: "TreeSitterSwift", package: "tree-sitter-swift")
            ]
        ),
        .testTarget(name: "AlmenaTests", dependencies: ["Almena", "CodeFacts", "almena-indexer"])
    ],
    swiftLanguageModes: [.v5]
)
