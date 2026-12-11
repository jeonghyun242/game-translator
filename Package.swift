// swift-tools-version: 5.10
// (5.10: 뼈대 단계라 Swift 6의 엄격한 동시성 검사 대신 Swift 5 언어 모드로 둔다)
import PackageDescription

let package = Package(
    name: "GameTranslator",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "GameTranslator", path: "Sources/GameTranslator")
    ]
)
