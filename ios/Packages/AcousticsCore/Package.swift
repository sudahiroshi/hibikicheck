// swift-tools-version: 6.0
import PackageDescription

/// 残響時間測定の信号処理をまとめたパッケージ。
///
/// UI には依存せず、macOS 上でテストできることを条件とする（spec 3.1、16.1）。
///
/// `acoustics-verify` は開発用のコマンドラインツール（spec 15.6 の独立検証に使う）。
/// アプリはライブラリ製品 `AcousticsCore` だけを参照するため、アプリのビルドには含まれない。
let package = Package(
  name: "AcousticsCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "AcousticsCore", targets: ["AcousticsCore"]),
    .executable(name: "acoustics-verify", targets: ["acoustics-verify"]),
  ],
  targets: [
    .target(name: "AcousticsCore"),
    .executableTarget(name: "acoustics-verify", dependencies: ["AcousticsCore"]),
    .testTarget(name: "AcousticsCoreTests", dependencies: ["AcousticsCore"]),
  ]
)
