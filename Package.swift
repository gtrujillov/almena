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
        .package(url: "https://github.com/alex-pinkus/tree-sitter-swift", revision: "e7b65eeb55258f819729afed53c48e3075c0b21d"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-typescript", exact: "0.23.2"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-python", exact: "0.23.6"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-java", exact: "0.23.5"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-go", exact: "0.25.0"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-rust", exact: "0.24.2"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-ruby", exact: "0.23.1"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-c-sharp", exact: "0.25.1"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-php", exact: "0.26.0"),
        .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-kotlin", exact: "1.2.0"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-cpp", exact: "0.23.4")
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
                .product(name: "TreeSitterSwift", package: "tree-sitter-swift"),
                .product(name: "TreeSitterTypeScript", package: "tree-sitter-typescript"),
                .product(name: "TreeSitterPython", package: "tree-sitter-python"),
                .product(name: "TreeSitterJava", package: "tree-sitter-java"),
                .product(name: "TreeSitterGo", package: "tree-sitter-go"),
                .product(name: "TreeSitterRust", package: "tree-sitter-rust"),
                .product(name: "TreeSitterRuby", package: "tree-sitter-ruby"),
                .product(name: "TreeSitterCSharp", package: "tree-sitter-c-sharp"),
                .product(name: "TreeSitterPHP", package: "tree-sitter-php"),
                .product(name: "TreeSitterKotlin", package: "tree-sitter-kotlin"),
                .product(name: "TreeSitterCPP", package: "tree-sitter-cpp")
            ]
        ),
        .testTarget(name: "AlmenaTests", dependencies: ["Almena", "CodeFacts", "almena-indexer"])
    ],
    swiftLanguageModes: [.v5]
)
