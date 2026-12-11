import CoreGraphics
import Foundation

/// 화면에서 찾은 글 덩어리 하나 (대사 한 마디, 퍼즐 문제문 한 문단, 메뉴 문구 등)
struct TextBlock: Identifiable {
    var speaker: String?     // 대사 위 이름표 (예: 勇者)
    var text: String
    var box: CGRect          // 비율 좌표 (0~1, 왼쪽 위 기준)
    var lineHeight: CGFloat  // 줄들 중 가장 큰 글자 높이
    var confidence: Float    // 줄들 중 가장 높은 인식 확신도
    var speakerBox: CGRect? = nil  // 이름표 자리 (비율 좌표) → 덮개로 이름도 덮는다

    var id: String { (speaker ?? "") + "|" + text }

    /// '일부만 읽기' 영역 안의 좌표 → 창 전체 기준 좌표
    func mapped(into region: CGRect) -> TextBlock {
        func map(_ r: CGRect) -> CGRect {
            CGRect(x: region.minX + r.minX * region.width, y: region.minY + r.minY * region.height,
                   width: r.width * region.width, height: r.height * region.height)
        }
        var copy = self
        copy.box = map(box)
        copy.lineHeight = lineHeight * region.height
        copy.speakerBox = speakerBox.map(map)
        return copy
    }
}

/// 찾은 줄들을 글 덩어리로 묶는 규칙.
/// 특정 게임의 좌표를 박아 두지 않고, 글자 크기·줄 간격·위치 관계만 본다.
enum TextLayout {
    static func blocks(from lines: [TextLine]) -> [TextBlock] {
        let withoutRuby = removeFurigana(lines)
        let plates = withoutRuby.filter { isNamePlate($0, among: withoutRuby) }
        let body = withoutRuby
            .filter { line in !plates.contains { $0.box == line.box } }
            .sorted { $0.box.minY < $1.box.minY }

        // 위에서부터 내려가며, 앞 덩어리에 이어지는 줄이면 붙이고 아니면 새 덩어리
        var blocks: [TextBlock] = []
        for line in body {
            if let i = blocks.lastIndex(where: { continues($0, with: line) }) {
                blocks[i].text += line.text
                blocks[i].box = blocks[i].box.union(line.box)
                blocks[i].confidence = max(blocks[i].confidence, line.confidence)
                blocks[i].lineHeight = max(blocks[i].lineHeight, line.box.height)
            } else {
                blocks.append(TextBlock(speaker: nil, text: line.text, box: line.box,
                                        lineHeight: line.box.height, confidence: line.confidence))
            }
        }

        // 이름표는 바로 아래 덩어리의 화자로 붙인다
        for plate in plates {
            let candidates = blocks.indices.filter { isBelow(blocks[$0], plate) }
            if let i = candidates.min(by: { blocks[$0].box.minY < blocks[$1].box.minY }) {
                blocks[i].speaker = plate.text
                blocks[i].speakerBox = plate.box
            }
        }
        return blocks.filter(isMeaningful)
    }

    /// 같은 문단의 다음 줄: 글자 크기가 비슷하고, 바로 아래 붙어 있고, 왼쪽이나 가운데가 맞는다.
    /// (Vision이 주는 줄 높이는 내용에 따라 0.029~0.043처럼 50%까지 흔들려서 크기 기준은 느슨하게 둔다)
    /// 일본어 글자가 하나도 없는 줄(AUTO, 1, Jay 같은 표시)은 이어 붙이지 않는다 → 칸이 다른 글이 줄줄이 엮이지 않게.
    private static func continues(_ block: TextBlock, with line: TextLine) -> Bool {
        let h = block.lineHeight
        let ratio = line.box.height / h
        let aligned = abs(line.box.minX - block.box.minX) < h * 1.5 || abs(line.box.midX - block.box.midX) < h * 1.5
        return ratio > 0.6 && ratio < 1.6
            && line.box.minY > block.box.minY
            && line.box.minY - block.box.maxY < h * 0.8
            && overlapsHorizontally(block.box, line.box)
            && aligned
            && line.text.unicodeScalars.contains(where: isJapanese)
    }

    /// 후리가나: 바로 아래 줄보다 확 작고(60% 미만) 가로로 겹치는 줄
    private static func removeFurigana(_ lines: [TextLine]) -> [TextLine] {
        lines.filter { small in
            !lines.contains { big in
                small.box.height < big.box.height * 0.6
                    && big.box.minY >= small.box.minY
                    && big.box.minY - small.box.maxY < big.box.height * 0.5
                    && overlapsHorizontally(small.box, big.box)
            }
        }
    }

    /// 이름표: 짧고(10자 이하) 히라가나·문장부호가 없으며, 바로 아래에 같거나 더 큰 글줄이 왼쪽을 맞춰 있는 줄
    private static func isNamePlate(_ line: TextLine, among lines: [TextLine]) -> Bool {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        let punctuation = "、。！？!?…「」".unicodeScalars
        guard (1...10).contains(text.count),
              !text.unicodeScalars.contains(where: { isHiragana($0) || punctuation.contains($0) })
        else { return false }
        return lines.contains { below in
            below.box.minY > line.box.minY
                && below.box.minY - line.box.maxY < below.box.height
                && line.box.height <= below.box.height
                && abs(below.box.minX - line.box.minX) < below.box.height * 2
        }
    }

    private static func isBelow(_ block: TextBlock, _ plate: TextLine) -> Bool {
        block.box.minY > plate.box.minY
            && block.box.minY - plate.box.maxY < block.lineHeight
            && abs(block.box.minX - plate.box.minX) < block.lineHeight * 2
    }

    /// 번역할 가치가 있는 덩어리: 확신도 0.5 이상, 글자 2개 이상, 가나 비율 20% 이상(= 일본어 문장)
    /// → 버튼 글씨(OK！, NEW！), 그림 속 잡음(6∞, シッ), 일본어가 아닌 글자를 거른다
    private static func isMeaningful(_ block: TextBlock) -> Bool {
        let letters = block.text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        let kana = letters.filter { (0x3040...0x30FF).contains($0.value) }
        return block.confidence >= 0.5
            && letters.count >= 2
            && Double(kana.count) / Double(letters.count) >= 0.2
    }

    private static func isHiragana(_ s: Unicode.Scalar) -> Bool { (0x3040...0x309F).contains(s.value) }
    /// 가나 또는 한자
    private static func isJapanese(_ s: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(s.value) || (0x4E00...0x9FFF).contains(s.value)
    }

    private static func overlapsHorizontally(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX
    }
}
