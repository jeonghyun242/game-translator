import Foundation
import Translation

/// 번역 엔진의 공통 모양. 결과를 만들어지는 대로(누적 문자열) 흘려보낸다.
/// 새 엔진(다른 로컬 모델, 클라우드 API 등)은 이 모양만 맞추면 끼울 수 있다.
protocol Translator {
    var name: String { get }
    func translate(_ text: String, glossary: Glossary) -> AsyncThrowingStream<String, Error>
}

enum TranslatorError: LocalizedError {
    case notReady(String)
    var errorDescription: String? {
        switch self { case .notReady(let message): return message }
    }
}

// MARK: - 애플 번역: 맥 내장, 무료·오프라인, 0.1초 안팎. 문맥은 모른다.

final class AppleTranslator: Translator {
    let name = "애플 번역"
    private var session: TranslationSession?

    func translate(_ text: String, glossary: Glossary) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let session = try await self.readySession()
                    // 용어집 기능이 없어서 원문의 이름·호칭을 미리 한국어로 바꿔 넣는다
                    let result = try await session.translate(glossary.substitute(text))
                    continuation.yield(result.targetText)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private func readySession() async throws -> TranslationSession {
        if let session { return session }
        let ja = Locale.Language(identifier: "ja"), ko = Locale.Language(identifier: "ko")
        guard await LanguageAvailability().status(from: ja, to: ko) == .installed else {
            throw TranslatorError.notReady("시스템 설정 → 일반 → 언어 및 지역 → 번역 언어에서 일본어·한국어를 받아 주세요.")
        }
        let newSession = TranslationSession(installedSource: ja, target: ko)
        session = newSession
        return newSession
    }
}

// MARK: - Ollama 로컬 모델: 기본은 Hy-MT2 7B (번역 특화, Apache-2.0). 느리지만 더 정확하다.

final class OllamaTranslator: Translator {
    let model: String
    let endpoint = URL(string: "http://localhost:11434/api/chat")!
    var name: String { "로컬 모델(\(model))" }

    init(model: String) { self.model = model }

    /// Hy-MT2 모델 카드의 용어집(Terminology) 프롬프트 형식
    func prompt(_ text: String, glossary: Glossary) -> String {
        let refs = glossary.matches(in: text).map { "\($0.ja) translates to \($0.ko)" }
        let head = refs.isEmpty ? "" : "Reference the following translations:\n" + refs.joined(separator: "\n") + "\n\n"
        return head + "Translate the following text into Korean. Note that you must ONLY output "
            + "the translated result without any additional explanation:\n\n" + text
    }

    func translate(_ text: String, glossary: Glossary) -> AsyncThrowingStream<String, Error> {
        let body: [String: Any] = [
            "model": model,
            "stream": true,
            "keep_alive": "30m",  // 대사를 오래 읽는 동안 모델이 메모리에서 내려가지 않게 (다시 올리면 수 초)
            "messages": [["role": "user", "content": prompt(text, glossary: glossary)]],
            // temperature 0: 같은 대사는 늘 같은 번역 / num_predict: 끝없이 생성하는 사고 방지
            "options": ["temperature": 0, "top_p": 0.6, "top_k": 20, "repeat_penalty": 1.05, "num_predict": 512],
        ]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let notReady = TranslatorError.notReady(
            "Ollama에 연결하지 못했어요. Ollama를 켜고 `ollama pull \(model)`로 모델을 받아 주세요.")

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw notReady }
                    var output = ""
                    for try await line in bytes.lines {  // Ollama는 한 줄에 JSON 조각 하나씩 보낸다
                        guard let chunk = try? JSONDecoder().decode(OllamaChunk.self, from: Data(line.utf8))
                        else { continue }
                        output += chunk.message?.content ?? ""
                        continuation.yield(output.trimmingCharacters(in: .whitespacesAndNewlines))
                        if chunk.done { break }
                    }
                    continuation.finish()
                } catch let error as URLError where error.code == .cannotConnectToHost {
                    continuation.finish(throwing: notReady)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }  // 다음 대사가 오면 하던 번역을 멈춘다
        }
    }
}

private struct OllamaChunk: Decodable {
    struct Message: Decodable { let content: String }
    let message: Message?
    let done: Bool
}
