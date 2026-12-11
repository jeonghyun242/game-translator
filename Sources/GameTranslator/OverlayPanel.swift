import AppKit
import SwiftUI

/// 원문 위에 번역을 덮어 보여주는 투명한 막. 읽는 창과 같은 자리·크기로 그 창 바로 위에 붙는다.
/// 마우스는 그대로 통과시킨다. 앱은 읽는 창만 따로 찍기 때문에, 막에 그린 번역이 다시 읽히지는 않는다.
@MainActor
final class OverlayPanel {
    private let panel: NSPanel

    init(pipeline: Pipeline) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false  // 다른 앱(uxplay)을 쓰는 중에도 보이게
        panel.contentView = NSHostingView(rootView: OverlayView(pipeline: pipeline))
    }

    /// frame: 화면 좌표 (주 화면 왼쪽 위 기준, 포인트) / window: 이 창 바로 위에 놓는다 (nil이면 화면 전체 위)
    func show(at frame: CGRect, above window: CGWindowID?) {
        // 화면 좌표(아래로 갈수록 +y) → 맥 창 좌표(위로 갈수록 +y)
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? frame.maxY
        let rect = NSRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        if panel.frame != rect { panel.setFrame(rect, display: true) }
        if let window {
            // 같은 높이(일반 창)에서 읽는 창 바로 위에 둔다 → 다른 창이 그 창을 가리면 덮개도 같이 가려진다
            panel.level = .normal
            panel.order(.above, relativeTo: Int(window))
        } else {
            panel.level = .floating
            panel.orderFrontRegardless()
        }
    }

    func hide() { panel.orderOut(nil) }
}

/// 덮개 색: 원문 주변 바탕색을 따라 칠하고, 바탕 밝기에 따라 글자를 검게/희게
struct Tone {
    var background: Color
    var foreground: Color

    static let fallback = Tone(background: .black, foreground: .white)

    /// rect(픽셀) 안을 16×16으로 줄여 밝기 중간값 픽셀을 바탕색으로 본다. 글자 획은 소수라 중간값이 바탕을 고른다.
    static func sample(_ image: CGImage, in rect: CGRect) -> Tone {
        let n = 16
        guard let crop = image.cropping(to: rect.integral),
              let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return .fallback }
        context.interpolationQuality = .medium
        context.draw(crop, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let data = context.data else { return .fallback }
        let bytes = data.bindMemory(to: UInt8.self, capacity: n * n * 4)
        let pixels = (0..<n * n).map { i -> (Double, Double, Double) in
            (Double(bytes[i * 4]) / 255, Double(bytes[i * 4 + 1]) / 255, Double(bytes[i * 4 + 2]) / 255)
        }
        func luminance(_ p: (Double, Double, Double)) -> Double { 0.299 * p.0 + 0.587 * p.1 + 0.114 * p.2 }
        let middle = pixels.sorted { luminance($0) < luminance($1) }[pixels.count / 2]
        let light = luminance(middle) > 0.55
        return Tone(background: Color(red: middle.0, green: middle.1, blue: middle.2),
                    foreground: light ? Color(white: 0.08) : .white)
    }
}

extension TextBlock {
    /// 원문을 다 덮을 자리: 글 상자를 조금 넓힌다 (위쪽은 후리가나까지 덮게 더 넓게)
    func cover(in size: CGSize) -> CGRect {
        let h = lineHeight * size.height
        return CGRect(x: box.minX * size.width - h * 0.3, y: box.minY * size.height - h * 0.55,
                      width: box.width * size.width + h * 0.6, height: box.height * size.height + h * 0.85)
    }

    func speakerCover(in size: CGSize) -> CGRect? {
        guard let s = speakerBox else { return nil }
        let h = s.height * size.height
        return CGRect(x: s.minX * size.width - h * 0.3, y: s.minY * size.height - h * 0.2,
                      width: s.width * size.width + h * 0.6, height: h * 1.4)
    }
}

private struct OverlayView: View {
    @ObservedObject var pipeline: Pipeline
    var body: some View {
        GeometryReader { geo in OverlayLayer(overlays: pipeline.overlays, size: geo.size) }
    }
}

/// 덮개 그림 자체. 앱의 덮개 창과 명령줄의 '덮어 본 사진 만들기'(--render)가 같이 쓴다.
struct OverlayLayer: View {
    let overlays: [Pipeline.Overlay]
    let size: CGSize  // 덮는 창(또는 사진)의 크기

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(overlays) { overlay in
                let lineHeight = overlay.block.lineHeight * size.height
                patch(overlay.text, in: overlay.block.cover(in: size), tone: overlay.tone,
                      fontSize: lineHeight * 0.85, lines: nil)
                if let name = overlay.speaker, let rect = overlay.block.speakerCover(in: size) {
                    patch(name, in: rect, tone: overlay.speakerTone ?? overlay.tone,
                          fontSize: rect.height * 0.62, lines: 1)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// 원문 자리를 바탕색으로 칠하고 그 안에 번역을 쓴다. 넘치면 글자를 줄여서 자리에 맞춘다.
    private func patch(_ text: String, in rect: CGRect, tone: Tone, fontSize: CGFloat, lines: Int?) -> some View {
        Text(text)
            .font(.system(size: max(fontSize, 9), weight: .semibold))
            .foregroundStyle(tone.foreground)
            .lineLimit(lines)
            .minimumScaleFactor(0.35)
            .padding(.horizontal, 4)
            .frame(width: rect.width, height: rect.height, alignment: lines == 1 ? .center : .leading)
            .background(tone.background, in: RoundedRectangle(cornerRadius: 5))
            .offset(x: rect.minX, y: rect.minY)
    }
}
