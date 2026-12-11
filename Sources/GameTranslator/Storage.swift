import CoreGraphics
import Foundation

/// 다음 실행 때도 기억할 설정 (macOS 기본 설정 저장소 UserDefaults)
enum Settings {
    private static let defaults = UserDefaults.standard

    static func bool(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
    static func string(_ key: String) -> String? { defaults.string(forKey: key) }
    static func set(_ value: Any?, _ key: String) { defaults.set(value, forKey: key) }

    static func rect(_ key: String, _ fallback: CGRect) -> CGRect {
        guard let a = defaults.array(forKey: key) as? [Double], a.count == 4 else { return fallback }
        return CGRect(x: a[0], y: a[1], width: a[2], height: a[3])
    }

    static func setRect(_ r: CGRect, _ key: String) {
        defaults.set([r.minX, r.minY, r.width, r.height], forKey: key)
    }
}

/// 무엇을 읽어서 어떻게 번역했는지 한 줄씩 남기는 기록.
/// 오역이 나왔을 때 인식 문제인지 번역 문제인지 가리려는 용도. 게임 대사가 담기므로 저장소 밖에 둔다.
enum TranslationLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".game-translator/log.jsonl")

    static func append(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        handle.seekToEndOfFile()
        handle.write(data + Data("\n".utf8))
    }
}
