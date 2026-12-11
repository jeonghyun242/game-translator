import CoreGraphics
import Foundation
import ScreenCaptureKit

/// 화면을 찍어 오는 역할. (처음 실행 때 '화면 기록' 권한이 필요하다)
/// - 창 하나: QuickTime 유선 미러링 창, 에뮬레이터 창 등
/// - 화면 전체: AirPlay 무선 미러링처럼 전체 화면으로만 뜨는 것. 이 앱의 창(자막 포함)은 빼고 찍는다.
enum Capture {
    enum Source: Hashable {
        case display(CGDirectDisplayID)
        case window(CGWindowID)
    }

    /// 고를 수 있는 화면과 창 (너무 작은 창과 이 앱 자신은 뺀다).
    /// 다른 데스크톱이나 전체 화면에 있는 창(전체 화면 uxplay 등)도 찾도록 안 보이는 창까지 받되,
    /// 일반 창 높이(0)이고 제목이 있는 창만 남기고, 지금 보이는 창을 먼저 놓는다.
    static func choices() async throws -> (displays: [SCDisplay], windows: [SCWindow]) {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let windows = content.windows
            .filter { $0.frame.width >= 200 && $0.frame.height >= 150 && $0.windowLayer == 0 }
            .filter { $0.isOnScreen || !($0.title ?? "").isEmpty }
            .filter { $0.owningApplication.map { $0.processID != myPID } ?? false }
            .sorted { ($0.isOnScreen ? 0 : 1, label($0)) < ($1.isOnScreen ? 0 : 1, label($1)) }
        return (content.displays, windows)
    }

    static func appName(_ window: SCWindow) -> String? { window.owningApplication?.applicationName }

    static func label(_ window: SCWindow) -> String {
        let app = window.owningApplication?.applicationName ?? "?"
        guard let title = window.title, !title.isEmpty else { return app }
        return "\(app) — \(title)"
    }

    /// 무엇을 찍을지 정하기. 시작할 때 한 번만 만들고 계속 재사용한다.
    static func filter(for source: Source) async throws -> SCContentFilter {
        // 다른 화면 공간(전체 화면)에 있는 창도 찾도록 onScreenWindowsOnly: false
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        switch source {
        case .window(let id):
            guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.notFound }
            return SCContentFilter(desktopIndependentWindow: window)
        case .display(let id):
            guard let display = content.displays.first(where: { $0.displayID == id }) else { throw CaptureError.notFound }
            let me = content.applications.filter { $0.processID == myPID }  // 자막 띠가 다시 읽히지 않게
            return SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        }
    }

    /// 실제 픽셀 해상도로 한 장 찍기
    static func image(with filter: SCContentFilter) async throws -> CGImage {
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int(filter.contentRect.width * scale)
        config.height = Int(filter.contentRect.height * scale)
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// region: 비율 좌표 (0~1, 왼쪽 위 기준) → 창 크기가 바뀌어도 같은 자리를 가리킨다
    static func crop(_ image: CGImage, to region: CGRect) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let rect = CGRect(x: region.minX * w, y: region.minY * h,
                          width: region.width * w, height: region.height * h).integral
        return image.cropping(to: rect)
    }

    /// 읽는 곳이 지금 화면 어디에 있는지 (포인트, 주 화면 왼쪽 위 기준)와 화면에 보이는지.
    /// 덮개 창을 그 위에 맞춰 놓으려고 0.4초마다 부른다. (창 위치만 묻는 가벼운 호출)
    static func placement(of source: Source) -> (frame: CGRect, onScreen: Bool)? {
        switch source {
        case .display(let id):
            return (CGDisplayBounds(id), true)
        case .window(let id):
            guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return nil }
            // 다른 화면 공간에 있거나 최소화되면 false → 덮개를 숨긴다
            return (frame, info[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
    }

    private static var myPID: pid_t { ProcessInfo.processInfo.processIdentifier }
}

enum CaptureError: LocalizedError {
    case notFound
    var errorDescription: String? { "고른 창이나 화면을 찾지 못했어요. 목록을 새로고침해 주세요." }
}
