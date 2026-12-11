import SwiftUI

/// 찍은 화면 위에 찾은 글 덩어리를 상자로 그려 보여준다 (초록: 글, 주황: 이름표가 붙은 대사).
/// '일부만 읽기'를 켜면 드래그로 읽을 영역(노랑)을 고를 수 있다.
struct RegionPicker: View {
    let image: CGImage?
    @Binding var region: CGRect
    let showRegion: Bool
    let blocks: [TextBlock]

    var body: some View {
        GeometryReader { geo in
            if let image {
                let shown = fitted(CGSize(width: image.width, height: image.height), in: geo.size)
                ZStack {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: shown.width, height: shown.height)
                        .position(x: shown.midX, y: shown.midY)
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        Rectangle()
                            .stroke(block.speaker == nil ? Color.green : Color.orange, lineWidth: 2)
                            .frame(width: block.box.width * shown.width, height: block.box.height * shown.height)
                            .position(x: shown.minX + block.box.midX * shown.width,
                                      y: shown.minY + block.box.midY * shown.height)
                    }
                    if showRegion {
                        Rectangle()
                            .fill(.yellow.opacity(0.12))
                            .stroke(.yellow, lineWidth: 2)
                            .frame(width: region.width * shown.width, height: region.height * shown.height)
                            .position(x: shown.minX + region.midX * shown.width,
                                      y: shown.minY + region.midY * shown.height)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 4).onChanged { drag in
                    guard showRegion else { return }
                    let a = normalized(drag.startLocation, in: shown)
                    let b = normalized(drag.location, in: shown)
                    region = CGRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                    width: abs(a.x - b.x), height: abs(a.y - b.y))
                })
            } else {
                Text("화면 사진이 아직 없어요")
                    .foregroundStyle(.secondary)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .frame(minHeight: 260)
    }

    /// 사진을 비율 유지로 맞췄을 때 실제로 그려지는 사각형
    private func fitted(_ size: CGSize, in box: CGSize) -> CGRect {
        let scale = min(box.width / size.width, box.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    /// 화면 좌표 → 사진 안의 비율 좌표 (0~1로 자름)
    private func normalized(_ p: CGPoint, in r: CGRect) -> CGPoint {
        CGPoint(x: min(max((p.x - r.minX) / r.width, 0), 1),
                y: min(max((p.y - r.minY) / r.height, 0), 1))
    }
}
