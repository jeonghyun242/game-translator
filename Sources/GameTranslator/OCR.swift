import CoreGraphics
import Vision

/// 글자 한 줄. 위치는 사진 안의 비율 좌표 (0~1, 왼쪽 위 기준)
struct TextLine {
    let text: String
    let box: CGRect
    let confidence: Float
}

enum OCR {
    /// 사진 전체에서 일본어 줄을 모두 찾아 읽는다.
    /// 애플 Vision이 '글자가 어디 있는지 찾기(검출)'와 '읽기(인식)'를 한 번에 해 준다.
    static func lines(in image: CGImage) throws -> [TextLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ja-JP"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])

        return (request.results ?? []).compactMap { observation in
            guard let best = observation.topCandidates(1).first else { return nil }
            let b = observation.boundingBox  // Vision은 왼쪽 아래가 원점 → 왼쪽 위 원점으로 뒤집는다
            return TextLine(text: best.string,
                            box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height),
                            confidence: best.confidence)
        }
    }
}
