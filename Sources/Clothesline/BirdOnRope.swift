import SwiftUI

struct BirdOnRope: View {
    static let artScale: CGFloat = 0.52
    static let headroom: CGFloat = 23

    let kind: BirdKind
    let width: CGFloat
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rest = BirdPose(offset: 0, direction: 1)
    @State private var motion: BirdMotion?

    private var canMove: Bool { active && !reduceMotion && width >= 250 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motion == nil || !canMove)) { timeline in
            Canvas { context, _ in
                drawBird(in: context, pose: motion?.pose(at: timeline.date) ?? rest)
            }
        }
        .onChange(of: canMove) { _, moving in
            if !moving, let motion {
                rest = motion.interrupted(at: .now)
                self.motion = nil
            }
        }
        .task(id: canMove) {
            guard canMove else { return }
            do {
                try await Task.sleep(for: .milliseconds(380))
                try await animate(.perch(BirdPerch(start: .now, perch: rest, gesture: .glance)))
                while !Task.isCancelled {
                    let target = rest.offset < BirdWalk.distance / 2 ? BirdWalk.distance : 0
                    try await animate(.walk(BirdWalk(start: .now, from: rest.offset, to: target)))
                    try await Task.sleep(for: .seconds(Double.random(in: 0.6...1.3)))
                    try await animate(.perch(BirdPerch(start: .now, perch: rest, gesture: .blink)))
                    try await Task.sleep(for: .seconds(Double.random(in: 1.2...2.0)))
                    try await animate(.flight(BirdFlight(start: .now, perch: rest, reach: min(62, width * 0.13))))
                    try await Task.sleep(for: .seconds(Double.random(in: 2.5...4.5)))
                    let gesture = BirdPerch.Gesture.allCases.randomElement() ?? .glance
                    try await animate(.perch(BirdPerch(start: .now, perch: rest, gesture: gesture)))
                    try await Task.sleep(for: .seconds(Double.random(in: 4.5...8)))
                }
            } catch { /* The next active interval starts from the resting pose. */ }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func animate(_ next: BirdMotion) async throws {
        try Task.checkCancellation()
        motion = next
        try await Task.sleep(for: .seconds(next.duration))
        try Task.checkCancellation()
        rest = next.pose(at: .distantFuture).settled()
        motion = nil
    }

    private func drawBird(in context: GraphicsContext, pose: BirdPose) {
        let scale = Self.artScale
        let x = min(150, width * 0.15) + pose.offset
        let ropeY = Layout.ropeY(x: x, width: width) + Self.headroom
        // Keep the head and the raised wings inside the screen-edge panel.
        let lift = min(pose.flight?.lift ?? 0, max(0, ropeY - 32))
        let y = ropeY - lift
        var drawing = context
        drawing.translateBy(x: x, y: y)
        drawing.scaleBy(x: scale * pose.direction, y: scale)

        func foot(_ hip: CGFloat, _ toe: CGFloat, _ lift: CGFloat, color: Color) {
            let toeX = x + toe * scale * pose.direction
            let toeY = (Layout.ropeY(x: toeX, width: width) + Self.headroom - ropeY) / scale - lift
            drawing.stroke(Path {
                $0.move(to: CGPoint(x: hip, y: -10 - pose.bounce))
                $0.addQuadCurve(to: CGPoint(x: toe, y: toeY),
                                control: CGPoint(x: hip + 2, y: -5))
                $0.addQuadCurve(to: CGPoint(x: toe + 4, y: toeY + 1.7),
                                control: CGPoint(x: toe + 4, y: toeY - 2))
            }, with: .color(color), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
        }
        foot(-5, pose.backToe, pose.backLift, color: Color(red: 0.48, green: 0.32, blue: 0.23))
        foot(4, pose.frontToe, pose.frontLift, color: Color(red: 0.67, green: 0.45, blue: 0.30))
        drawing.translateBy(x: 0, y: -pose.bounce)
        if let flight = pose.flight { drawing.rotate(by: .radians(flight.pitch)) }

        let colors = Colors(kind)
        func paint(_ shade: GraphicsContext.Shading, _ shape: (inout Path) -> Void) {
            drawing.fill(Path(shape), with: shade)
        }
        func blend(_ top: Color, _ bottom: Color) -> GraphicsContext.Shading {
            .linearGradient(Gradient(colors: [top, bottom]), startPoint: CGPoint(x: 0, y: -48),
                            endPoint: CGPoint(x: 0, y: -7))
        }
        if let flight = pose.flight {
            drawFlightWing(in: drawing, posture: flight, color: colors.shade, far: true)
        }
        paint(.color(colors.shade)) {
            $0.move(to: CGPoint(x: -12, y: -19))
            $0.addQuadCurve(to: CGPoint(x: -39, y: -14), control: CGPoint(x: -27, y: -13))
            $0.addQuadCurve(to: CGPoint(x: -16, y: -27), control: CGPoint(x: -30, y: -20))
            $0.closeSubpath()
        }
        paint(blend(colors.back, colors.shade)) {
            $0.move(to: CGPoint(x: -22, y: -22))
            $0.addCurve(to: CGPoint(x: 25, y: -38), control1: CGPoint(x: -24, y: -38), control2: CGPoint(x: 23, y: -47))
            $0.addCurve(to: CGPoint(x: 15, y: -11), control1: CGPoint(x: 27, y: -29), control2: CGPoint(x: 24, y: -18))
            $0.addCurve(to: CGPoint(x: -22, y: -22), control1: CGPoint(x: 4, y: -4), control2: CGPoint(x: -21, y: -10))
            $0.closeSubpath()
        }
        paint(blend(colors.breast, colors.belly)) {
            $0.move(to: CGPoint(x: 7, y: -44))
            $0.addCurve(to: CGPoint(x: 19, y: -15), control1: CGPoint(x: 26, y: -45), control2: CGPoint(x: 29, y: -26))
            $0.addCurve(to: CGPoint(x: -13, y: -14), control1: CGPoint(x: 10, y: -6), control2: CGPoint(x: -6, y: -6))
            $0.addQuadCurve(to: CGPoint(x: 7, y: -44), control: CGPoint(x: 0, y: -31))
            $0.closeSubpath()
        }
        if let flight = pose.flight {
            drawFlightWing(in: drawing, posture: flight, color: colors.wing, far: false)
        } else {
            paint(blend(colors.back, colors.wing)) {
                $0.move(to: CGPoint(x: -23, y: -24))
                $0.addCurve(to: CGPoint(x: 3, y: -28), control1: CGPoint(x: -19, y: -39), control2: CGPoint(x: 5, y: -40))
                $0.addCurve(to: CGPoint(x: -23, y: -24), control1: CGPoint(x: -4, y: -13), control2: CGPoint(x: -27, y: -14))
                $0.closeSubpath()
            }
            drawing.stroke(Path {
                $0.move(to: CGPoint(x: -19, y: -24))
                $0.addQuadCurve(to: CGPoint(x: -1, y: -29), control: CGPoint(x: -9, y: -21))
            }, with: .color(colors.breast.opacity(0.32)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }

        if kind == .songThrush {
            let speckles: [CGPoint] = [CGPoint(x: 14, y: -28), CGPoint(x: 18, y: -24), CGPoint(x: 8, y: -24),
                                      CGPoint(x: 5, y: -19), CGPoint(x: 12, y: -19), CGPoint(x: 1, y: -15),
                                      CGPoint(x: 9, y: -13)]
            for point in speckles {
                paint(.color(colors.shade)) {
                    $0.move(to: CGPoint(x: point.x - 1.2, y: point.y - 1))
                    $0.addQuadCurve(to: CGPoint(x: point.x + 1.4, y: point.y - 0.4),
                                    control: CGPoint(x: point.x, y: point.y - 2.1))
                    $0.addLine(to: CGPoint(x: point.x - 0.2, y: point.y + 2))
                    $0.closeSubpath()
                }
            }
        }

        drawing.translateBy(x: 5 + pose.headReach, y: -34)
        drawing.rotate(by: .radians(pose.headTilt))
        drawing.translateBy(x: -5, y: 34)
        paint(.color(colors.back)) {
            $0.move(to: CGPoint(x: -4, y: -35))
            $0.addCurve(to: CGPoint(x: 25, y: -41), control1: CGPoint(x: -4, y: -54), control2: CGPoint(x: 22, y: -56))
            $0.addQuadCurve(to: CGPoint(x: 9, y: -31), control: CGPoint(x: 25, y: -29))
            $0.closeSubpath()
        }
        if kind == .blackcap {
            paint(.color(colors.shade)) {
                $0.move(to: CGPoint(x: -2, y: -42))
                $0.addCurve(to: CGPoint(x: 24, y: -42), control1: CGPoint(x: 2, y: -54), control2: CGPoint(x: 20, y: -54))
                $0.addQuadCurve(to: CGPoint(x: -2, y: -42), control: CGPoint(x: 13, y: -46))
                $0.closeSubpath()
            }
        } else if kind == .robin {
            paint(.color(colors.breast)) {
                $0.move(to: CGPoint(x: 11, y: -46))
                $0.addQuadCurve(to: CGPoint(x: 24, y: -37), control: CGPoint(x: 24, y: -46))
                $0.addQuadCurve(to: CGPoint(x: 9, y: -27), control: CGPoint(x: 22, y: -27))
                $0.addQuadCurve(to: CGPoint(x: 11, y: -46), control: CGPoint(x: 6, y: -38))
                $0.closeSubpath()
            }
        }
        paint(.color(colors.shade)) {
            $0.move(to: CGPoint(x: 23, y: -41))
            $0.addLine(to: CGPoint(x: 33, y: -39))
            $0.addLine(to: CGPoint(x: 23, y: -36.6))
            $0.closeSubpath()
        }
        let eyeHeight = max(0.75, 4 * pose.eyeOpening)
        let ringHeight = max(0.85, 5 * pose.eyeOpening)
        drawing.fill(Path(ellipseIn: CGRect(x: 15.5, y: -42 - ringHeight / 2, width: 5, height: ringHeight)),
                     with: .color(colors.belly))
        drawing.fill(Path(ellipseIn: CGRect(x: 16.1, y: -42 - eyeHeight / 2, width: 4, height: eyeHeight)),
                     with: .color(.black.opacity(0.86)))
        if pose.eyeOpening > 0.7 {
            drawing.fill(Path(ellipseIn: CGRect(x: 18.1, y: -43.8, width: 1.25, height: 1.25)),
                         with: .color(.white.opacity(0.9)))
        }
    }

    private func drawFlightWing(in context: GraphicsContext, posture: BirdFlight.Posture,
                                color: Color, far: Bool) {
        let spread = posture.wingSpread
        let tip = CGPoint(x: -23 - spread * (far ? 10 : 14),
                          y: -24 - spread * (posture.flap * 19 + (far ? 5 : 1)))
        let feather = CGPoint(x: tip.x + 6, y: tip.y + 3)
        context.fill(Path {
            $0.move(to: CGPoint(x: 2, y: -29))
            $0.addQuadCurve(to: tip, control: CGPoint(x: -9, y: tip.y - 7))
            $0.addLine(to: feather)
            $0.addLine(to: CGPoint(x: feather.x - 2, y: feather.y + 3))
            $0.addQuadCurve(to: CGPoint(x: -4, y: -20),
                            control: CGPoint(x: -17, y: tip.y + 13))
            $0.addQuadCurve(to: CGPoint(x: 2, y: -29), control: CGPoint(x: 4, y: -23))
            $0.closeSubpath()
        }, with: .color(color))
    }

    private struct Colors {
        let back, shade, wing, breast, belly: Color

        init(_ kind: BirdKind) {
            switch kind {
            case .songThrush:
                back = Color(red: 0.62, green: 0.46, blue: 0.31)
                shade = Color(red: 0.34, green: 0.24, blue: 0.17)
                wing = Color(red: 0.47, green: 0.31, blue: 0.21)
                breast = Color(red: 1, green: 0.94, blue: 0.81)
                belly = Color(red: 0.88, green: 0.75, blue: 0.58)
            case .robin:
                back = Color(red: 0.57, green: 0.48, blue: 0.35)
                shade = Color(red: 0.35, green: 0.28, blue: 0.20)
                wing = Color(red: 0.44, green: 0.36, blue: 0.27)
                breast = Color(red: 0.95, green: 0.54, blue: 0.29)
                belly = Color(red: 0.89, green: 0.79, blue: 0.66)
            case .blackcap:
                back = Color(red: 0.59, green: 0.58, blue: 0.53)
                shade = Color(red: 0.19, green: 0.20, blue: 0.19)
                wing = Color(red: 0.40, green: 0.41, blue: 0.36)
                breast = Color(red: 0.94, green: 0.91, blue: 0.83)
                belly = Color(red: 0.74, green: 0.72, blue: 0.65)
            }
        }
    }
}
