import Foundation

/// 게임별 용어집: 일본어 → 한국어 (이름, 호칭 등).
/// 파일 위치: ~/.game-translator/glossary.json  예) {"先生": "선생님"}
/// 게임 내용이 담기므로 저장소 밖에 둔다.
struct Glossary {
    var entries: [String: String] = [:]

    static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".game-translator/glossary.json")

    static func load(from url: URL = defaultURL) -> Glossary {
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data)
        else { return Glossary() }
        return Glossary(entries: dict)
    }

    /// 원문에 실제로 나오는 항목만, 긴 것부터 ("勇者様"를 "勇者"보다 먼저 바꾸려고)
    func matches(in text: String) -> [(ja: String, ko: String)] {
        entries.filter { text.contains($0.key) }
            .sorted { $0.key.count > $1.key.count }
            .map { (ja: $0.key, ko: $0.value) }
    }

    /// 용어집 기능이 없는 엔진(애플 번역)용: 원문에서 미리 한국어로 바꿔 넣기
    func substitute(_ text: String) -> String {
        matches(in: text).reduce(text) { $0.replacingOccurrences(of: $1.ja, with: $1.ko) }
    }
}
