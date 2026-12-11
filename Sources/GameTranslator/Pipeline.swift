import ScreenCaptureKit
import SwiftUI

/// 화면 → 글 덩어리 찾기 → 번역 → 표시의 흐름을 돌리는 곳. 화면(ContentView)은 이 상태를 그리기만 한다.
@MainActor
final class Pipeline: ObservableObject {
    struct Translation {
        var speaker: String?       // 화자 이름 (한국어)
        var quick = ""             // 애플 번역
        var refined = ""           // 로컬 모델 번역 (만들어지는 대로 채워짐)
        var quickSeconds: Double?
        var refinedSeconds: Double?
        var best: String { refined.isEmpty ? quick : refined }
        /// 덮개에 쓸 글: 로컬 모델이 다 끝나야 바꿔 낀다 (만들어지는 중간 글로 덮개가 흔들리지 않게). 오류 문구는 안 씀.
        var settled: String {
            if refinedSeconds != nil, !refined.isEmpty { return refined }
            return quick.hasPrefix("⚠︎") ? "" : quick
        }
    }

    /// 번역을 어디에 보여줄지
    enum DisplayMode: String, CaseIterable {
        case overlay  // 원문 위에 덮기
        case band     // 화면 위/아래 자막 띠
        case off
    }

    /// 원문 위에 덮어 놓은 번역 하나
    struct Overlay: Identifiable {
        let block: TextBlock
        let text: String
        let speaker: String?
        let tone: Tone
        let speakerTone: Tone?
        /// 같은 글이 화면 두 곳에 있을 수 있어서(메뉴의 '데이터 없음' 칸들) 자리까지 넣는다
        var id: String { block.id + "@\(Int(block.box.midX * 50)),\(Int(block.box.midY * 50))" }
    }

    /// 마지막 정확 인식에서 찾은 글 하나와, 그때의 자리 그림(원문이 바뀌었는지 비교용)·덮개 색
    private struct Seen {
        let block: TextBlock
        let reference: [Double]
        let tone: Tone
        let speakerTone: Tone?
    }

    struct Item: Identifiable {
        let block: TextBlock
        let translation: Translation
        var id: String { block.id }
    }

    struct Entry: Identifiable {
        let id = UUID()
        let speaker: String?
        let japanese: String
        let translation: String
    }

    static let displayKey = "@display"

    // 읽을 곳
    @Published var displays: [SCDisplay] = []
    @Published var windows: [SCWindow] = []
    @Published var source: Capture.Source?
    @Published var preview: CGImage?                       // 마지막으로 찍은 화면
    @Published private(set) var liveBlocks: [TextBlock] = []  // 그 화면에서 찾은 글 덩어리 (사진 위 상자)

    // 번역 상태
    @Published private(set) var stableBlocks: [TextBlock] = []  // 지금 화면에 있는 글 (읽은 뒤 원문이 그대로인 것)
    @Published private(set) var latestBlock: TextBlock?         // 가장 최근에 나타난 글 (자막에 뜸)
    @Published private(set) var cache: [String: Translation] = [:]
    @Published private(set) var history: [Entry] = []
    @Published private(set) var overlays: [Overlay] = []         // 지금 원문 위에 덮어 놓은 번역
    @Published var status = "읽을 곳을 고르고 시작을 누르세요."
    @Published private(set) var running = false

    // 설정 (다음 실행 때도 기억)
    @Published var useRegion = Settings.bool("useRegion", false) { didSet { Settings.set(useRegion, "useRegion") } }
    @Published var region = Settings.rect("region", CGRect(x: 0.05, y: 0.75, width: 0.9, height: 0.22)) {
        didSet { Settings.setRect(region, "region") }
    }
    @Published var useLocalModel = Settings.bool("useLocalModel", true) { didSet { Settings.set(useLocalModel, "useLocalModel") } }
    @Published var ollamaModel = Settings.string("ollamaModel") ?? "hf.co/tencent/Hy-MT2-7B-GGUF:Q4_K_M" {
        didSet { Settings.set(ollamaModel, "ollamaModel") }
    }
    @Published var displayMode = DisplayMode(rawValue: Settings.string("displayMode") ?? "") ?? .overlay {
        didSet { Settings.set(displayMode.rawValue, "displayMode"); updateSubtitle(); updateOverlayWindow() }
    }
    @Published var subtitleAtTop = Settings.bool("subtitleAtTop", true) {
        didSet { Settings.set(subtitleAtTop, "subtitleAtTop"); updateSubtitle() }
    }
    @Published var autoStart = Settings.bool("autoStart", true) {
        didSet {
            Settings.set(autoStart, "autoStart")
            if !autoStart { watcher?.cancel(); watcher = nil }
        }
    }
    let interval: Duration = .milliseconds(150)  // 빠른 확인 사이 쉬는 시간 (한 번 확인에 0.1초쯤 걸림)

    var items: [Item] { stableBlocks.map { Item(block: $0, translation: cache[$0.id] ?? Translation()) } }
    var latest: Item? { latestBlock.map { Item(block: $0, translation: cache[$0.id] ?? Translation()) } }

    /// 자막에 띄울 한 줄: "용사: 가자!"
    var subtitleText: String {
        guard let latest, !latest.translation.best.isEmpty else { return "" }
        return (latest.translation.speaker.map { "\($0): " } ?? "") + latest.translation.best
    }

    private(set) var glossary = Glossary.load()
    private let apple = AppleTranslator()
    private lazy var subtitle = SubtitlePanel(pipeline: self)
    private lazy var overlayPanel = OverlayPanel(pipeline: self)
    private var runningSource: Capture.Source?  // 지금 읽고 있는 곳 (목록에서 다른 걸 골라도 멈추기 전까지는 그대로)
    private var loop: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var failures = 0                 // 화면을 연속으로 못 찍은 횟수
    private var seen: [Seen] = []            // 마지막으로 정확하게 읽은 글들
    private var lastSpots: [CGRect] = []     // 지난번 확인 때 글자 자리
    private var readSpots: [CGRect]?         // 마지막으로 정확하게 읽었을 때 글자 자리
    private var lastRead = Date.distantPast
    private var acceptedIDs: Set<String> = []  // 번역하기로 한 (지금 화면의) 글
    private var lastReadIDs: Set<String> = []
    private var tickCount = 0
    private var speakerNames: [String: String] = [:]  // 한 번 번역한 이름표 이름 (勇者 → 용사)
    private var appleQueue: [TextBlock] = []
    private var localQueue: [TextBlock] = []
    private var appleWorker: Task<Void, Never>?
    private var localWorker: Task<Void, Never>?

    // MARK: - 읽을 곳 고르기

    /// 앱을 열 때: 목록을 가져오고, 지난번에 쓰던 곳이 있으면 자동으로 시작(또는 창이 뜨기를 기다림)
    func launch() async {
        await refreshSources()
        guard autoStart, let saved = Settings.string("sourceApp") else { return }
        if saved == Self.displayKey {
            if let display = displays.first { source = .display(display.displayID); start() }
        } else if let window = windows.first(where: { Capture.appName($0) == saved }) {
            source = .window(window.windowID)
            start()
        } else {
            watch(for: saved)
        }
    }

    func refreshSources() async {
        do {
            (displays, windows) = try await Capture.choices()
            if source == nil, let main = displays.first { source = .display(main.displayID) }
            await refreshPreview()
        } catch {
            status = "화면 목록을 못 가져왔어요. 시스템 설정 → 개인정보 보호 및 보안 → 화면 기록에서 허용한 뒤 앱을 다시 여세요. (\(error.localizedDescription))"
        }
    }

    func refreshPreview() async {
        guard let source else { return }
        do {
            preview = try await Capture.image(with: Capture.filter(for: source))
        } catch {
            status = "사진을 찍지 못했어요: \(error.localizedDescription)"
        }
    }

    /// 화면 전체를 고른 경우: 누른 뒤 3초 안에 게임 화면을 앞에 띄우면 그 화면을 찍는다
    func delayedPreview() async {
        for left in (1...3).reversed() {
            status = "\(left)초 뒤에 찍어요. 그 사이 게임 화면을 앞에 띄우세요."
            try? await Task.sleep(for: .seconds(1))
        }
        await refreshPreview()
        status = "찍었어요."
    }

    func reloadGlossary() {
        glossary = Glossary.load()
        cache = [:]  // 용어집이 바뀌었으니 번역을 다시 하도록
        speakerNames = [:]
        acceptedIDs = []
        status = "용어집 \(glossary.entries.count)개를 불러왔어요."
    }

    // MARK: - 시작과 멈춤

    func start() {
        guard let source, !running else { return }
        watcher?.cancel()
        watcher = nil
        running = true
        runningSource = source
        resetReading()
        failures = 0
        remember(source)
        status = "읽는 중…"
        warmUp()
        updateSubtitle()
        loop = Task { [weak self] in
            let filter: SCContentFilter
            do { filter = try await Capture.filter(for: source) } catch {
                self?.status = error.localizedDescription
                self?.stop()
                return
            }
            while !Task.isCancelled {
                await self?.tick(filter)
                try? await Task.sleep(for: self?.interval ?? .milliseconds(400))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        running = false
        resetReading()
        overlays = []
        updateSubtitle()
        updateOverlayWindow()
        status = "멈췄어요."
    }

    /// 다음 실행 때 자동 시작하려고, 고른 곳을 앱 이름(예: uxplay)으로 기억한다 (창 번호는 매번 바뀜)
    private func remember(_ source: Capture.Source) {
        switch source {
        case .display:
            Settings.set(Self.displayKey, "sourceApp")
        case .window(let id):
            if let window = windows.first(where: { $0.windowID == id }), let app = Capture.appName(window) {
                Settings.set(app, "sourceApp")
            }
        }
    }

    /// 미러링이 아직 안 켜졌으면 그 앱의 창이 뜨기를 2초마다 확인하다가, 뜨면 바로 시작
    private func watch(for app: String) {
        watcher?.cancel()
        status = "'\(app)' 창을 기다리는 중… 아이패드에서 미러링을 켜면 자동으로 시작해요."
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                if let found = try? await Capture.choices(),
                   let window = found.windows.first(where: { Capture.appName($0) == app }) {
                    guard let self else { return }
                    self.displays = found.displays
                    self.windows = found.windows
                    self.source = .window(window.windowID)
                    self.watcher = nil
                    self.start()
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: - 한 번 찍고 읽기
    // 0.25초마다: ① 덮개 밑 원문이 바뀌었으면 바로 걷기 ② 글자 자리만 빠르게 보기
    // ③ 글자가 더 안 늘어나면(다 찍힘) 그때 정확 인식 한 번 → 번역

    private func tick(_ filter: SCContentFilter) async {
        guard let full = try? await Capture.image(with: filter) else {
            failures += 1
            if failures >= 5 { windowLost() }
            return
        }
        failures = 0
        tickCount += 1
        let area = useRegion ? region : CGRect(x: 0, y: 0, width: 1, height: 1)
        guard let image = Capture.crop(full, to: area) else { return }

        // ① 읽었을 때와 자리 그림이 달라진 글은 빼고 덮는다 (대사가 넘어가면 다음 확인 때 바로 사라짐)
        let present = seen.filter { !Motion.differs(Motion.thumbnail(full, $0.block.box), $0.reference) }
        show(present)

        // ② 글자 자리 (0.04초)
        let spots = await Task.detached { Motion.textSpots(in: image) }.value
        let steady = Motion.same(spots, lastSpots)
        lastSpots = spots

        // ③ 다시 읽을 때: 글자 자리가 읽었을 때와 다름 / 원문이 바뀐 글이 있음 / 아직 번역 안 한 글이 있음
        let due = present.count < seen.count
            || readSpots.map { !Motion.same(spots, $0) } ?? true
            || seen.contains { cache[$0.block.id] == nil }
        // 글자 자리가 멈췄으면 바로, 배경이 계속 움직여 안 멈추는 화면이면 1.5초마다
        if due && (steady || Date().timeIntervalSince(lastRead) > 1.5) {
            await read(full: full, image: image, area: area, spots: spots, steady: steady)
        } else if tickCount % 4 == 0 {
            preview = full  // 읽지 않을 때도 사진은 1초마다 새로
        }
    }

    private func read(full: CGImage, image: CGImage, area: CGRect, spots: [CGRect], steady: Bool) async {
        let lines = (try? await Task.detached { try OCR.lines(in: image) }.value) ?? []
        let blocks = TextLayout.blocks(from: lines).map { $0.mapped(into: area) }
        readSpots = spots
        lastRead = Date()
        preview = full
        liveBlocks = blocks

        let pixels = CGSize(width: full.width, height: full.height)
        seen = blocks.map { block in
            let old = seen.first { $0.block.id == block.id && $0.block.box.intersects(block.box) }  // 색은 처음 한 번만 잰다
            return Seen(block: block, reference: Motion.thumbnail(full, block.box),
                        tone: old?.tone ?? Tone.sample(full, in: block.cover(in: pixels)),
                        speakerTone: old?.speakerTone ?? block.speakerCover(in: pixels).map { Tone.sample(full, in: $0) })
        }

        // 글자가 멈춘 상태에서 읽은 글은 바로, 아니면 두 번 연속 같은 글로 읽혔을 때 번역 (찍히는 중간 글 거르기)
        let ready = blocks.filter { steady || lastReadIDs.contains($0.id) }
        lastReadIDs = Set(blocks.map(\.id))
        let previous = acceptedIDs
        acceptedIDs = Set(ready.map(\.id))
        for block in ready.sorted(by: { $0.text.count < $1.text.count }) where !previous.contains(block.id) {
            latestBlock = block  // 가장 긴 새 글이 마지막 → 자막 띠에 뜸
            if cache[block.id] == nil { enqueue(block) }  // 이미 번역한 글은 기억해 둔 걸 바로 쓴다
        }
        show(seen)
    }

    /// 지금 화면에 있고 번역이 끝난 글만 덮는다
    private func show(_ present: [Seen]) {
        let blocks = present.map(\.block)
        if blocks.map(\.id) != stableBlocks.map(\.id) { stableBlocks = blocks }
        let next = present.compactMap { s -> Overlay? in
            guard let t = cache[s.block.id], !t.settled.isEmpty else { return nil }
            return Overlay(block: s.block, text: t.settled, speaker: t.speaker, tone: s.tone, speakerTone: s.speakerTone)
        }
        let unchanged = next.count == overlays.count
            && zip(next, overlays).allSatisfy { $0.id == $1.id && $0.text == $1.text && $0.speaker == $1.speaker }
        if !unchanged { overlays = next }
        updateOverlayWindow()
    }

    private func resetReading() {
        seen = []
        lastSpots = []
        readSpots = nil
        lastRead = .distantPast
        acceptedIDs = []
        lastReadIDs = []
        tickCount = 0
    }

    /// 덮개 창을 읽는 창 위치에 맞춰 놓는다. 그 창이 안 보이면(다른 화면 공간·최소화) 숨긴다.
    private func updateOverlayWindow() {
        guard running, displayMode == .overlay, let source = runningSource,
              let place = Capture.placement(of: source), place.onScreen
        else { overlayPanel.hide(); return }
        var window: CGWindowID?
        if case .window(let id) = source { window = id }
        overlayPanel.show(at: place.frame, above: window)
    }

    /// 창이 사라짐 = 미러링이 끊김. 자동 시작이 켜져 있으면 다시 뜨기를 기다린다.
    private func windowLost() {
        stop()
        status = "창이 사라졌어요. (미러링이 끊김)"
        if autoStart, let saved = Settings.string("sourceApp"), saved != Self.displayKey { watch(for: saved) }
    }

    // MARK: - 번역 (애플 번역 줄과 로컬 모델 줄을 따로 세워, 새 글부터 처리)

    private func enqueue(_ block: TextBlock) {
        cache[block.id] = Translation(speaker: block.speaker.flatMap { glossary.entries[$0] ?? speakerNames[$0] })
        appleQueue.insert(block, at: 0)
        if appleWorker == nil { appleWorker = Task { await self.drainApple() } }
    }

    private func drainApple() async {
        while !appleQueue.isEmpty {
            let block = appleQueue.removeFirst()
            let glossary = self.glossary
            let start = Date()
            var t = cache[block.id] ?? Translation()
            if let name = block.speaker, t.speaker == nil {
                let korean = (try? await Self.result(of: apple.translate(name, glossary: glossary))) ?? name
                speakerNames[name] = korean  // 같은 이름은 다시 번역하지 않는다
                t.speaker = korean
            }
            do { t.quick = try await Self.result(of: apple.translate(block.text, glossary: glossary)) } catch {
                t.quick = "⚠︎ \(error.localizedDescription)"
            }
            t.quickSeconds = Date().timeIntervalSince(start)
            cache[block.id] = t
            if useLocalModel {
                localQueue.insert(block, at: 0)
                if localWorker == nil { localWorker = Task { await self.drainLocal() } }
            } else {
                finish(block)
            }
        }
        appleWorker = nil
    }

    private func drainLocal() async {
        while !localQueue.isEmpty {
            let block = localQueue.removeFirst()
            let local = OllamaTranslator(model: ollamaModel)
            let start = Date()
            do {
                for try await partial in local.translate(block.text, glossary: glossary) {
                    cache[block.id]?.refined = partial
                }
            } catch {
                status = "로컬 모델 오류: \(error.localizedDescription)"  // 애플 번역은 그대로 보인다
            }
            cache[block.id]?.refinedSeconds = Date().timeIntervalSince(start)
            finish(block)
        }
        localWorker = nil
    }

    private func finish(_ block: TextBlock) {
        let t = cache[block.id] ?? Translation()
        history.insert(Entry(speaker: t.speaker, japanese: block.text, translation: t.best), at: 0)
        if history.count > 300 { history.removeLast() }
        TranslationLog.append([
            "time": ISO8601DateFormatter().string(from: Date()),
            "speaker": block.speaker ?? "",
            "ja": block.text,
            "quick": t.quick,
            "refined": t.refined,
            "quick_s": t.quickSeconds ?? -1,
            "refined_s": t.refinedSeconds ?? -1,
        ])
    }

    private static func result(of stream: AsyncThrowingStream<String, Error>) async throws -> String {
        var last = ""
        for try await partial in stream { last = partial }
        return last
    }

    // MARK: - 그 밖

    /// 자막 띠: 읽는 중이고 켜져 있을 때만, 읽는 화면 위에 띄운다
    private func updateSubtitle() {
        guard running, displayMode == .band else { subtitle.hide(); return }
        var displayID: CGDirectDisplayID?
        if case .display(let id) = source { displayID = id }
        subtitle.show(on: displayID, atTop: subtitleAtTop)
    }

    /// 첫 대사가 늦지 않게 엔진을 미리 깨운다. (시험해 보니 처음 한 번은 인식 15초·애플 번역 4초·7B 6초가 걸림)
    private func warmUp() {
        let glossary = self.glossary
        var engines: [Translator] = [apple]
        if useLocalModel { engines.append(OllamaTranslator(model: ollamaModel)) }
        Task.detached { [engines] in
            if let blank = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage() {
                _ = try? OCR.lines(in: blank)
                _ = Motion.textSpots(in: blank)
            }
            for translator in engines {  // 실패해도 상관없음: 실제 번역 때 오류가 다시 표시된다
                do { for try await _ in translator.translate("こんにちは", glossary: glossary) {} } catch {}
            }
        }
    }
}
