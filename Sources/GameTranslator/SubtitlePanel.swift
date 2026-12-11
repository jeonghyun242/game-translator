import AppKit
import SwiftUI

/// 전체 화면(AirPlay 미러링 등) 위에도 뜨는 자막 띠.
/// 마우스는 그대로 통과시켜서 아래 화면을 가리기만 하고 조작은 막지 않는다.
@MainActor
final class SubtitlePanel {
    private let panel: NSPanel

    init(pipeline: Pipeline) {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .screenSaver  // 전체 화면 앱보다 위
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: SubtitleView(pipeline: pipeline))
    }

    /// displayID가 있으면 그 화면에, 없으면 주 화면에 띄운다
    func show(on displayID: CGDirectDisplayID?, atTop: Bool) {
        let screen = NSScreen.screens.first { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
        } ?? NSScreen.main
        guard let frame = screen?.frame else { return }
        let width = frame.width * 0.8, height: CGFloat = 150, margin: CGFloat = 24
        let y = atTop ? frame.maxY - height - margin : frame.minY + margin
        panel.setFrame(NSRect(x: frame.midX - width / 2, y: y, width: width, height: height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

private struct SubtitleView: View {
    @ObservedObject var pipeline: Pipeline

    var body: some View {
        // 로컬 모델 번역이 오기 전까지는 애플 번역을 보여준다 (화자가 있으면 "용사: …")
        let text = pipeline.subtitleText
        VStack {
            if !text.isEmpty {
                Text(text)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: pipeline.subtitleAtTop ? .top : .bottom)
    }
}
