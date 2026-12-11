import SwiftUI

/// 왼쪽: 읽을 곳·찾은 글 상자·설정 / 오른쪽: 방금 나온 글, 지금 화면의 글 전부, 지난 기록
/// (방금 나온 글은 화면 위 자막 띠로도 뜬다 → SubtitlePanel)
struct ContentView: View {
    @StateObject private var pipeline = Pipeline()

    var body: some View {
        HSplitView {
            setup.frame(minWidth: 420)
            results.frame(minWidth: 420)
        }
        .task { await pipeline.launch() }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("읽을 곳", selection: $pipeline.source) {
                    ForEach(pipeline.displays, id: \.displayID) { display in
                        Text("화면 전체 (\(display.width)×\(display.height))")
                            .tag(Optional(Capture.Source.display(display.displayID)))
                    }
                    Divider()
                    ForEach(pipeline.windows, id: \.windowID) { window in
                        Text(Capture.label(window)).tag(Optional(Capture.Source.window(window.windowID)))
                    }
                }
                Button("목록 새로고침") { Task { await pipeline.refreshSources() } }
            }
            .onChange(of: pipeline.source) {
                if !pipeline.running { Task { await pipeline.refreshPreview() } }
            }

            Text(pipeline.useRegion
                 ? "사진에서 읽을 부분을 드래그하세요."
                 : "자동으로 찾은 글: 초록 상자는 글, 주황 상자는 이름표가 붙은 대사예요.")
                .font(.caption).foregroundStyle(.secondary)
            RegionPicker(image: pipeline.preview, region: $pipeline.region,
                         showRegion: pipeline.useRegion, blocks: pipeline.liveBlocks)

            HStack {
                Button(pipeline.running ? "멈춤" : "시작") {
                    pipeline.running ? pipeline.stop() : pipeline.start()
                }
                .buttonStyle(.borderedProminent)
                .disabled(pipeline.source == nil)
                Button("사진 다시 찍기") { Task { await pipeline.refreshPreview() } }
                Button("3초 뒤 찍기") { Task { await pipeline.delayedPreview() } }
                Button("용어집 다시 읽기") { pipeline.reloadGlossary() }
            }
            Toggle("고른 창이 뜨면 자동으로 시작 (미러링을 켜면 바로)", isOn: $pipeline.autoStart)
            Toggle("일부만 읽기 (영역 지정)", isOn: $pipeline.useRegion)
            HStack {
                Picker("번역 보여주기", selection: $pipeline.displayMode) {
                    Text("원문 위에 덮기").tag(Pipeline.DisplayMode.overlay)
                    Text("자막 띠").tag(Pipeline.DisplayMode.band)
                    Text("끄기").tag(Pipeline.DisplayMode.off)
                }
                .pickerStyle(.segmented)
                if pipeline.displayMode == .band {
                    Picker("", selection: $pipeline.subtitleAtTop) {
                        Text("위").tag(true)
                        Text("아래").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 110)
                }
            }
            Toggle("로컬 모델로 더 정확하게 (느림)", isOn: $pipeline.useLocalModel)
            TextField("Ollama 모델 이름", text: $pipeline.ollamaModel)
                .textFieldStyle(.roundedBorder)
                .disabled(!pipeline.useLocalModel)
            Text(pipeline.status).font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding()
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let latest = pipeline.latest {
                Text(latest.block.text).font(.callout).foregroundStyle(.secondary)
                Text(pipeline.subtitleText).font(.title2.weight(.semibold))
                if !latest.translation.refined.isEmpty, latest.translation.refined != latest.translation.quick {
                    Text("애플 번역: \(latest.translation.quick)").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("—").foregroundStyle(.secondary)
            }
            Divider()
            List {
                Section("지금 화면의 글 \(pipeline.items.count)개") {
                    ForEach(pipeline.items) { item in
                        row(speaker: item.translation.speaker, korean: item.translation.best, japanese: item.block.text)
                    }
                }
                Section("지난 기록") {
                    ForEach(pipeline.history) { entry in
                        row(speaker: entry.speaker, korean: entry.translation, japanese: entry.japanese)
                    }
                }
            }
        }
        .padding()
        .textSelection(.enabled)
    }

    private func row(speaker: String?, korean: String, japanese: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text((speaker.map { "\($0): " } ?? "") + (korean.isEmpty ? "…" : korean))
            Text(japanese).font(.caption).foregroundStyle(.secondary)
        }
    }
}
