import SwiftUI

// Clothesline reuses the rope geometry and suspended layout ideas of Tendedero
// (Alejandro Buján, MIT). It is not affiliated with that project.
enum Layout {
    enum Size: String, CaseIterable {
        case small, medium, large
        var scale: CGFloat {
            switch self { case .small: 0.8; case .medium: 1; case .large: 1.35 }
        }
    }
    static var size: Size {
        get { Size(rawValue: UserDefaults.standard.string(forKey: "lineSize") ?? "") ?? .medium }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "lineSize") }
    }
    static var photoMaxHeight: CGFloat { (104 * size.scale).rounded() }
    static var cardWidth: CGFloat { (150 * size.scale).rounded() }
    static var spacing: CGFloat { cardWidth + 24 }
    static var panelHeight: CGFloat { photoMaxHeight + 112 }
    static let ropeTop: CGFloat = 10
    static let pinAbove: CGFloat = 9.5

    static func sag(width: CGFloat) -> CGFloat { min(30, width * 0.018) }
    static func ropeY(x: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return ropeTop }
        let f = x / width
        return ropeTop + 4 * sag(width: width) * f * (1 - f)
    }
    @MainActor static func x(index: Int, count: Int, width: CGFloat, visible: Int, scroll: CGFloat) -> CGFloat {
        if count > visible {
            let newest = width / 2 + CGFloat(visible - 1) * spacing / 2
            return newest - CGFloat(count - 1 - index) * spacing + scroll
        }
        let gaps = CGFloat(max(count - 1, 0))
        let step = gaps > 0 ? min(spacing, max(0, width - 200) / gaps) : spacing
        return width / 2 - gaps * step / 2 + CGFloat(index) * step
    }
}

struct LineView: View {
    @ObservedObject var line: Line
    private var bird: BirdPresentation {
        BirdPresentation(kind: line.birdKind, revealed: line.revealed,
                         busy: line.birdIsBusy, songEnabled: line.birdSongEnabled)
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let headroom = bird.kind == nil ? 0 : BirdOnRope.headroom
            ZStack(alignment: .topLeading) {
                ropeAndCards(width: width).offset(y: headroom)
                if let kind = bird.kind {
                    BirdOnRope(kind: kind, width: width, active: bird.revealed && !bird.busy)
                }
            }
            .offset(y: line.revealed ? 0 : -(Layout.panelHeight + headroom + 12))
            .animation(line.revealed ? .spring(response: 0.42, dampingFraction: 0.82)
                                     : .easeIn(duration: 0.22), value: line.revealed)
        }
        .onPreferenceChange(HitRectsKey.self) { line.hitRects = $0 }
        .onChange(of: bird, initial: true) { _, state in line.birdAudio.update(state) }
        .onDisappear { line.birdAudio.stop() }
    }

    private func ropeAndCards(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Rope(width: width)
            Button(action: line.showRecent) {
                Label(AppLanguage.translate("最近文件"), systemImage: "tray.full")
                    .font(.system(size: 12)).padding(8)
                    .background(.regularMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .background(GeometryReader { g in
                Color.clear.preference(key: HitRectsKey.self,
                    value: [line.drawerButtonID: g.frame(in: .global)])
            })
            .position(x: width - 70, y: Layout.panelHeight - 30)
            .zIndex(2)
            if line.items.isEmpty {
                Text(AppLanguage.translate("最新下载的文件会挂在这里"))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .position(x: width / 2, y: Layout.ropeY(x: width / 2, width: width) + 34)
            }
            ForEach(Array(line.items.enumerated()), id: \.element.id) { index, item in
                let x = Layout.x(index: index, count: line.items.count, width: width,
                                 visible: line.visibleCount, scroll: line.scroll)
                let ropeY = Layout.ropeY(x: x, width: width)
                PeggedView(item: item, position: index, line: line)
                    .frame(width: Layout.cardWidth, height: Layout.panelHeight - ropeY, alignment: .top)
                    .opacity(min(1, max(0, min(x, width - x) / 90)))
                    .position(x: x, y: ropeY - Layout.pinAbove + (Layout.panelHeight - ropeY) / 2)
            }
        }
        .frame(height: Layout.panelHeight, alignment: .topLeading)
        .animation(.spring(response: 0.55, dampingFraction: 0.78), value: line.items.map(\.id))
    }
}

struct Rope: View {
    let width: CGFloat
    private var path: Path {
        Path { p in
            p.move(to: CGPoint(x: -20, y: Layout.ropeTop))
            p.addQuadCurve(to: CGPoint(x: width + 20, y: Layout.ropeTop),
                           control: CGPoint(x: width / 2, y: Layout.ropeTop + 2 * Layout.sag(width: width)))
        }
    }
    var body: some View {
        ZStack {
            path.stroke(Color.black.opacity(0.22), lineWidth: 1.4).offset(y: 1.2).blur(radius: 1.2)
            path.stroke(Color(white: 0.55), lineWidth: 1.2)
            path.stroke(Color.white.opacity(0.45), lineWidth: 0.4).offset(y: -0.35)
        }
        .mask(LinearGradient(stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.08),
            .init(color: .black, location: 0.92), .init(color: .clear, location: 1)
        ], startPoint: .leading, endPoint: .trailing))
        .allowsHitTesting(false)
    }
}

struct HitRectsKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}
