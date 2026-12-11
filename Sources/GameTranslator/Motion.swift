import CoreGraphics
import Vision

/// 글자를 읽지 않고 화면이 바뀌었는지만 빠르게 보는 도구들.
/// - 글자 자리: 글자가 다 찍혔는지(더 늘어나지 않는지) 보는 데 쓴다. 정확 인식(0.4초)보다 10배 빠르다.
/// - 자리 그림: 덮개 밑 원문이 바뀌었는지(대사가 넘어갔는지) 보는 데 쓴다.
enum Motion {
    /// 글자가 있을 법한 자리들 (Vision 글자 영역 찾기, 2000px 기준 약 0.04초).
    /// 키가 큰 영역은 그림 속 무늬라서 뺀다 → 움직이는 배경 때문에 '안 멈춤'으로 보이지 않게.
    static func textSpots(in image: CGImage) -> [CGRect] {
        let request = VNDetectTextRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? [])
            .map(\.boundingBox)
            .filter { $0.height > 0.006 && $0.height < 0.07 }
            .sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    /// 글자 자리가 그대로인가: 개수가 같고 자리마다 차이가 아주 작음 (글자가 하나 더 찍히면 폭이 1.2%쯤 늘어난다)
    static func same(_ a: [CGRect], _ b: [CGRect]) -> Bool {
        let tolerance: CGFloat = 0.004
        return a.count == b.count && zip(a, b).allSatisfy { p, q in
            abs(p.minX - q.minX) < tolerance && abs(p.minY - q.minY) < tolerance
                && abs(p.width - q.width) < tolerance && abs(p.height - q.height) < tolerance
        }
    }

    /// 자리 그림: box(비율 좌표) 부분을 32×12 회색으로 줄인 것
    static func thumbnail(_ image: CGImage, _ box: CGRect) -> [Double] {
        let w = 32, h = 12
        let rect = CGRect(x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height),
                          width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height)).integral
        guard let crop = image.cropping(to: rect),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return [] }
        context.interpolationQuality = .medium
        context.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data else { return [] }
        let bytes = data.bindMemory(to: UInt8.self, capacity: w * h)
        return (0..<w * h).map { Double(bytes[$0]) / 255 }
    }

    /// 원문이 바뀌었나: 밝기가 0.1 넘게 바뀐 칸이 4% 넘으면.
    /// (스크린샷으로 재 보니 다른 대사끼리는 12~17%, 1~2픽셀 어긋남·화질 잡음은 0%)
    static func differs(_ a: [Double], _ b: [Double]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return true }
        let changed = zip(a, b).filter { abs($0 - $1) > 0.1 }.count
        return Double(changed) / Double(a.count) > 0.04
    }
}
