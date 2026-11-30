// swift-tools-version: 6.0
import PackageDescription

/// 残響時間測定の信号処理をまとめたパッケージ。
///
/// UI には依存せず、macOS 上でテストできることを条件とする（spec 3.1、16.1）。
let package = Package(
  name: "AcousticsCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "AcousticsCore", targets: ["AcousticsCore"])
  ],
  targets: [
    .target(name: "AcousticsCore"),
    .testTarget(name: "AcousticsCoreTests", dependencies: ["AcousticsCore"]),
  ]
)
