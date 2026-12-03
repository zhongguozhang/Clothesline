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
    private var laneEnd: CGFloat { min(70, width * 0.21) }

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
                    try await idle(for: 0.35...0.65)
                    try await animate(.perch(BirdPerch(start: .now, perch: rest, gesture: .preen)))
                    try await idle(for: 0.55...1.0)

                    let direction: CGFloat = rest.offset < laneEnd / 2 ? 1 : -1
                    let walkTarget = min(laneEnd, max(0, rest.offset + direction * BirdWalk.distance))
                    try await animate(.walk(BirdWalk(start: .now, from: rest.offset, to: walkTarget)))
                    try await idle(for: 0.55...1.15)

                    let roomAhead = direction > 0 ? laneEnd - rest.offset : rest.offset
                    let hopDirection = roomAhead >= 12 ? direction : -direction
                    let hopTarget = min(laneEnd, max(0, rest.offset + 13 * hopDirection))
                    try await animate(.hop(BirdHop(start: .now, perch: rest, to: hopTarget)))
                    try await idle(for: 1.2...2.4)

                    // Pick the destination while perched. The bird faces it throughout the flight.
                    let ahead = rest.direction > 0 ? laneEnd : 0
                    let flightTarget = abs(ahead - rest.offset) >= 18 ? ahead : laneEnd - ahead
                    try await animate(.flight(BirdFlight(start: .now, perch: rest, to: flightTarget)))
                    try await idle(for: 2.6...4.4)
                    try await animate(.perch(BirdPerch(start: .now, perch: rest, gesture: .blink)))
                    try await idle(for: 4.5...8)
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

    private func idle(for range: ClosedRange<Double>) async throws {
        try await Task.sleep(for: .seconds(Double.random(in: range)))
    }

    private func drawBird(in context: GraphicsContext, pose: BirdPose) {
        let scale = Self.artScale
        let x = min(150, width * 0.15) + pose.offset
        let ropeY = Layout.ropeY(x: x, width: width) + Self.headroom
        // Keep the head and the raised wings inside the screen-edge panel.
        let bodyLift = min(pose.airborneLift, max(0, ropeY - 31))
        let y = ropeY - bodyLift
        let facing: CGFloat = pose.direction < 0 ? -1 : 1
        var drawing = context
        drawing.translateBy(x: x, y: y)
        drawing.scaleBy(x: scale * facing, y: scale)

        func foot(_ hip: CGFloat, _ toe: CGFloat, _ toeLift: CGFloat, color: Color) {
            let toeX = x + toe * scale * facing
            let toeY = (Layout.ropeY(x: toeX, width: width) + Self.headroom - ropeY) / scale - toeLift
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
        drawing.rotate(by: .radians(Double(pose.flight?.pitch ?? pose.bodyPitch)))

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
            // Let the shoulder feathers lift visibly as the bill reaches them.
            let featherLift = 3 * pose.preenAmount
            paint(blend(colors.back, colors.wing)) {
                $0.move(to: CGPoint(x: -23, y: -24))
                $0.addCurve(to: CGPoint(x: 3, y: -28 - featherLift),
                            control1: CGPoint(x: -19, y: -39 - featherLift),
                            control2: CGPoint(x: 5, y: -40 - featherLift))
                $0.addCurve(to: CGPoint(x: -23, y: -24), control1: CGPoint(x: -4, y: -13), control2: CGPoint(x: -27, y: -14))
                $0.closeSubpath()
            }
            drawing.stroke(Path {
                $0.move(to: CGPoint(x: -19, y: -24))
                $0.addQuadCurve(to: CGPoint(x: -1, y: -29 - featherLift),
                                control: CGPoint(x: -9, y: -21 - featherLift / 2))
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

        let headPivot = CGPoint(x: 5 + 13 * pose.preenAmount, y: -34 - 6 * pose.preenAmount)
        drawing.translateBy(x: headPivot.x + pose.headReach, y: headPivot.y + pose.headDrop)
        drawing.rotate(by: .radians(pose.headTilt))
        drawing.translateBy(x: -headPivot.x, y: -headPivot.y)
        let neckX = -4 + 5 * pose.preenAmount
        paint(.color(colors.back)) {
            $0.move(to: CGPoint(x: neckX, y: -35))
            $0.addCurve(to: CGPoint(x: 25, y: -41),
                        control1: CGPoint(x: neckX - 1, y: -54), control2: CGPoint(x: 22, y: -56))
            $0.addQuadCurve(to: CGPoint(x: 9, y: -31), control: CGPoint(x: 25, y: -29))
            $0.addQuadCurve(to: CGPoint(x: neckX, y: -35), control: CGPoint(x: neckX, y: -29))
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
