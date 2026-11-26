// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AsKeptKit",
    platforms: [
        .macOS(.v15),
        .iOS(.v18),
    ],
    products: [
        .library(name: "AsKeptCore", targets: ["AsKeptCore"]),
        .library(name: "AsKeptStore", targets: ["AsKeptStore"]),
        .library(name: "AsKeptArchive", targets: ["AsKeptArchive"]),
        .library(name: "AsKeptFixtures", targets: ["AsKeptFixtures"]),
        .executable(name: "askept-age", targets: ["askept-age"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "5.1.2"),
    ],
    targets: [
        .target(name: "AsKeptCore", dependencies: [.product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))]),
        .target(name: "AsKeptFilesystem"),
        .target(name: "Miniz", exclude: ["LICENSE", "UPSTREAM.md"], cSettings: [.define("MINIZ_NO_ZLIB_COMPATIBLE_NAMES")]),
        .target(
            name: "AsKeptStore",
            dependencies: [
                "AsKeptCore",
                "AsKeptFilesystem",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            resources: [.copy("Schema/schema.sql")]
        ),
        .target(name: "AsKeptArchive", dependencies: [
            "AsKeptCore",
            "AsKeptFilesystem",
            "Miniz",
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
            .product(name: "CryptoExtras", package: "swift-crypto"),
        ]),
        .executableTarget(name: "askept-age", dependencies: ["AsKeptArchive"]),
        .target(name: "AsKeptFixtures", dependencies: ["AsKeptCore"]),
        .testTarget(name: "AsKeptCoreTests", dependencies: ["AsKeptCore"]),
        .testTarget(
            name: "AsKeptStoreTests",
            dependencies: [
                "AsKeptCore",
                "AsKeptStore",
                "AsKeptArchive",
                "AsKeptFixtures",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            exclude: ["Fixtures/db/v1.sqlite"]
        ),
        .testTarget(
            name: "AsKeptArchiveTests",
            dependencies: ["AsKeptArchive", "AsKeptCore", "AsKeptFixtures"],
            exclude: ["Fixtures"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
