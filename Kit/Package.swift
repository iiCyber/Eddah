// swift-tools-version: 6.1
import PackageDescription

// The logic and the data of Eddah, without any UI. It also builds on Linux, so `swift test` runs there quickly.
let package = Package(
  name: "EddahKit",
  platforms: [.iOS(.v18), .macOS(.v15)],
  products: [
    .library(name: "EddahCore", targets: ["EddahCore"]),
    .library(name: "EddahData", targets: ["EddahData"]),
  ],
  dependencies: [
    .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1")
  ],
  targets: [
    .target(name: "EddahCore"),
    .target(name: "EddahData", dependencies: ["EddahCore", .product(name: "GRDB", package: "GRDB.swift")]),
    .testTarget(name: "EddahCoreTests", dependencies: ["EddahCore"]),
    .testTarget(name: "EddahDataTests", dependencies: ["EddahData"], resources: [.copy("Fixtures")]),
  ]
)
