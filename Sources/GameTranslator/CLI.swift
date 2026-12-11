import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// 사진 한 장 → 글 덩어리 찾기 → 덩어리마다 두 엔진 번역을 출력. 앱 화면 없이 흐름을 확인할 때 쓴다.
/// --render 결과.png 를 주면 앱의 덮개와 같은 그림을 사진 위에 덮어서 저장한다 (애플 번역만 써서 빠르게).
enum CLI {
    static func run(_ args: [String]) async {
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1) else { return nil }
            return args[i + 1]
        }
        guard let path = value("--image"),
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              var image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { print("사진을 읽지 못했어요."); return }

        if let crop = value("--crop") {  // 픽셀 좌표 x,y,w,h (왼쪽 위 기준)
            let n = crop.split(separator: ",").compactMap { Double($0) }
            if n.count == 4, let cropped = image.cropping(to: CGRect(x: n[0], y: n[1], width: n[2], height: n[3])) {
                image = cropped
            }
        }

        let glossary = Glossary.load()
        print("용어집 \(glossary.entries.count)개")
        var start = Date()
        let blocks = TextLayout.blocks(from: (try? OCR.lines(in: image)) ?? [])
        print("[글 찾기 \(seconds(since: start))] \(blocks.count)개")

        if let output = value("--render") {
            await render(image, blocks: blocks, glossary: glossary, to: output)
            return
        }

        let model = value("--model") ?? "hf.co/tencent/Hy-MT2-7B-GGUF:Q4_K_M"
        let translators: [Translator] = [AppleTranslator(), OllamaTranslator(model: model)]
        for block in blocks {
            print("\n" + (block.speaker.map { "[\($0)] " } ?? "") + block.text)
            for translator in translators {
                start = Date()
                var last = ""
                do {
                    for try await partial in translator.translate(block.text, glossary: glossary) { last = partial }
                } catch {
                    last = "⚠︎ \(error.localizedDescription)"
                }
                print("  [\(translator.name) \(seconds(since: start))] \(last)")
            }
        }
    }

    private static func render(_ image: CGImage, blocks: [TextBlock], glossary: Glossary, to output: String) async {
        let apple = AppleTranslator()
        let pixels = CGSize(width: image.width, height: image.height)
        var overlays: [Pipeline.Overlay] = []
        for block in blocks {
            var text = "", speaker: String?
            do {
                for try await p in apple.translate(block.text, glossary: glossary) { text = p }
                if let name = block.speaker {
                    speaker = glossary.entries[name]
                    if speaker == nil { for try await p in apple.translate(name, glossary: glossary) { speaker = p } }
                }
            } catch { print("번역 실패: \(error.localizedDescription)"); continue }
            print((speaker.map { "[\($0)] " } ?? "") + text)
            overlays.append(Pipeline.Overlay(
                block: block, text: text, speaker: speaker,
                tone: Tone.sample(image, in: block.cover(in: pixels)),
                speakerTone: block.speakerCover(in: pixels).map { Tone.sample(image, in: $0) }))
        }
        let finished = overlays
        let done: Bool = await MainActor.run {
            let content = ZStack {
                Image(decorative: image, scale: 1).resizable()
                OverlayLayer(overlays: finished, size: pixels)
            }
            .frame(width: pixels.width, height: pixels.height)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 1
            guard let picture = renderer.cgImage,
                  let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: output) as CFURL,
                                                             UTType.png.identifier as CFString, 1, nil)
            else { return false }
            CGImageDestinationAddImage(dest, picture, nil)
            return CGImageDestinationFinalize(dest)
        }
        print(done ? "덮어 본 사진: \(output)" : "사진을 저장하지 못했어요.")
    }

    private static func seconds(since date: Date) -> String {
        String(format: "%.2fs", Date().timeIntervalSince(date))
    }
}
