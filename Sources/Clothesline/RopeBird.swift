import AVFoundation
import SwiftUI

enum BirdKind: String, CaseIterable {
    case songThrush = "song-thrush"
    case robin
    case blackcap

    var menuLabel: String {
        switch self {
        case .songThrush: return "欧歌鸫"
        case .robin: return "欧亚鸲"
        case .blackcap: return "黑顶林莺"
        }
    }

    var audioURL: URL? {
        Bundle.main.url(forResource: rawValue, withExtension: "mp3", subdirectory: "BirdAudio")
    }
}

enum BirdChoice: Equatable {
    case hidden, random, fixed(BirdKind)

    static let menuChoices: [Self] = BirdKind.allCases.map(Self.fixed) + [.random, .hidden]

    init(_ saved: String?) {
        switch saved {
        case "hidden": self = .hidden
        case "random": self = .random
        default: self = .fixed(saved.flatMap(BirdKind.init(rawValue:)) ?? .songThrush)
        }
    }

    var storedValue: String {
        switch self {
        case .hidden: return "hidden"
        case .random: return "random"
        case .fixed(let kind): return kind.rawValue
        }
    }

    var menuLabel: String {
        switch self {
        case .hidden: return "隐藏小鸟"
        case .random: return "随机（每次启动）"
        case .fixed(let kind): return kind.menuLabel
        }
    }

    func resolve(sessionBird: BirdKind) -> BirdKind? {
        switch self {
        case .hidden: return nil
        case .random: return sessionBird
        case .fixed(let kind): return kind
        }
    }
}

struct BirdPresentation: Equatable {
    var kind: BirdKind?
    var revealed: Bool
    var busy: Bool
    var songEnabled: Bool
}

@MainActor
final class RopeBirdAudio {
    private var presentation: BirdPresentation?
    private var pendingSong: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var maySing = false
    private var lastSongTime: TimeInterval?
    private var previewing = false

    func update(_ next: BirdPresentation) {
        guard next != presentation else { return }
        let previous = presentation
        presentation = next
        pendingSong?.cancel()
        pendingSong = nil

        if !next.revealed {
            maySing = false
        } else if previous?.revealed != true || previous?.kind == nil {
            maySing = !next.busy
        }
        if next.busy { maySing = false }
        if (previous?.revealed == true && !next.revealed)
            || next.busy || previous?.kind != next.kind
            || (previous?.songEnabled == true && !next.songEnabled && !previewing) {
            fadeOut()
        }

        guard next.revealed, next.songEnabled, maySing, !next.busy, let kind = next.kind,
              kind.audioURL != nil else { return }
        pendingSong = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.1)) }
            catch { return }
            guard let self, self.presentation == next, self.maySing else { return }
            self.maySing = false
            if let last = self.lastSongTime, ProcessInfo.processInfo.systemUptime - last < 14 { return }
            self.play(kind, asPreview: false)
        }
    }

    func preview(_ kind: BirdKind) {
        pendingSong?.cancel()
        pendingSong = nil
        maySing = false
        play(kind, asPreview: true)
    }

    private func play(_ kind: BirdKind, asPreview: Bool) {
        guard let url = kind.audioURL, let clip = try? AVAudioPlayer(contentsOf: url) else { return }
        stopNow()
        player = clip
        previewing = asPreview
        clip.volume = 0
        guard clip.play() else { stopNow(); return }
        clip.setVolume(1, fadeDuration: 0.035)
        lastSongTime = ProcessInfo.processInfo.systemUptime
    }

    private func fadeOut() {
        guard let clip = player, clip.isPlaying else { stopNow(); return }
        stopTask?.cancel()
        clip.setVolume(0, fadeDuration: 0.22)
        stopTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(225)) }
            catch { return }
            self?.stopNow()
        }
    }

    private func stopNow() {
        stopTask?.cancel()
        stopTask = nil
        player?.stop()
        player = nil
        previewing = false
    }

    func stop() {
        pendingSong?.cancel()
        pendingSong = nil
        stopNow()
        presentation = nil
        maySing = false
    }
}

struct BirdPose {
    let offset: CGFloat
    let direction: CGFloat
    var backToe: CGFloat = -6
    var frontToe: CGFloat = 5
    var backLift: CGFloat = 0
    var frontLift: CGFloat = 0
    var bounce: CGFloat = 0
    var airborneLift: CGFloat = 0
    var bodyPitch: CGFloat = 0
    var flight: BirdFlight.Posture?
    var headTilt: CGFloat = 0
    var headReach: CGFloat = 0
    var headDrop: CGFloat = 0
    var preenAmount: CGFloat = 0
    var eyeOpening: CGFloat = 1

    func settled() -> Self { Self(offset: offset, direction: direction) }
}

private func birdEase(_ value: CGFloat) -> CGFloat {
    let t = min(1, max(0, value))
    return t * t * (3 - 2 * t)
}

struct BirdPerch {
    enum Gesture: CaseIterable {
        case glance, blink, preen
    }

    static let duration = 1.45
    let start: Date
    let perch: BirdPose
    let gesture: Gesture

    func pose(at date: Date) -> BirdPose {
        let t = CGFloat(date.timeIntervalSince(start) / Self.duration)
        guard t > 0, t < 1 else { return perch }

        var pose = perch
        let envelope = sin(t * .pi)
        pose.bounce = sin(t * 2 * .pi) * envelope * 1.2
        let blinkAt: CGFloat = gesture == .blink ? 0.46 : 0.83
        let closure = max(0, 1 - abs(t - blinkAt) / 0.07)
        pose.eyeOpening = 1 - closure * 0.94

        switch gesture {
        case .glance:
            let lean = birdEase(min(t / 0.20, (1 - t) / 0.28))
            pose.headTilt = -0.37 * lean
            pose.headReach = 3.5 * lean
        case .preen:
            // Stay hunched between two deliberate strokes toward the wing.
            let tuck = birdEase(min(t / 0.22, (1 - t) / 0.18))
            let first = birdEase(1 - abs(t - 0.36) / 0.13)
            let second = birdEase(1 - abs(t - 0.66) / 0.13)
            let contact = tuck * (0.60 + 0.40 * max(first, second))
            pose.preenAmount = contact
            pose.headTilt = 1.55 * contact
            pose.headReach = -21 * contact
            pose.headDrop = 2 * contact
            pose.bounce -= 1.6 * tuck
        case .blink:
            break
        }
        return pose
    }
}

struct BirdWalk {
    static let duration = 1.20
    static let distance: CGFloat = 25
    let start: Date
    let from: CGFloat
    let to: CGFloat
    var direction: CGFloat { to >= from ? 1 : -1 }

    func pose(at date: Date) -> BirdPose {
        let progress = CGFloat(min(1, max(0, date.timeIntervalSince(start) / Self.duration)))
        let phase = progress * 4
        let back = (birdEase(phase) + birdEase(phase - 2)) / 2
        let front = (birdEase(phase - 1) + birdEase(phase - 3)) / 2
        let movement = (back + front) / 2
        let travel = abs(to - from) / BirdOnRope.artScale
        let footArc = sin((phase - floor(phase)) * .pi) * 4.7
        let rearFootMoves = Int(phase).isMultiple(of: 2)
        return BirdPose(offset: from + (to - from) * movement, direction: direction,
                        backToe: -6 + travel * (back - movement),
                        frontToe: 5 + travel * (front - movement),
                        backLift: rearFootMoves ? footArc : 0, frontLift: rearFootMoves ? 0 : footArc,
                        bounce: footArc * 0.27)
    }
}

struct BirdHop {
    static let pushTime = 0.11
    static let airTime = 0.33
    static let landingTime = 0.20
    static let duration = pushTime + airTime + landingTime
    let start: Date
    let perch: BirdPose
    let to: CGFloat

    func pose(at date: Date) -> BirdPose {
        let elapsed = date.timeIntervalSince(start)
        guard elapsed > 0 else { return perch }
        let direction: CGFloat = to >= perch.offset ? 1 : -1
        if elapsed < Self.pushTime {
            let push = CGFloat(elapsed / Self.pushTime)
            let crouch = sin(push * .pi)
            return BirdPose(offset: perch.offset, direction: direction,
                            bounce: -3.2 * crouch, bodyPitch: 0.16 * crouch)
        }
        let air = CGFloat((elapsed - Self.pushTime) / Self.airTime)
        if air < 1 {
            let arc = 4 * air * (1 - air)
            return BirdPose(offset: perch.offset + (to - perch.offset) * birdEase(air),
                            direction: direction, backLift: 4 * arc, frontLift: 4 * arc,
                            airborneLift: 6 * arc, bodyPitch: (2 * air - 1) * arc * 0.30)
        }
        let settle = CGFloat(min(1, (elapsed - Self.pushTime - Self.airTime) / Self.landingTime))
        let crouch = sin(settle * .pi) * (1 - settle)
        return BirdPose(offset: to, direction: direction,
                        bounce: -3.6 * crouch, bodyPitch: 0.20 * crouch)
    }
}

struct BirdFlight {
    static let airTime = 1.55
    static let landingTime = 0.26
    static let duration = airTime + landingTime
    let start: Date
    let perch: BirdPose
    let to: CGFloat

    struct Posture {
        let wingSpread: CGFloat
        let flap: CGFloat
        let pitch: CGFloat
    }

    func pose(at date: Date) -> BirdPose {
        let elapsed = date.timeIntervalSince(start)
        let t = CGFloat(elapsed / Self.airTime)
        guard t > 0 else { return perch }
        let direction: CGFloat = to >= perch.offset ? 1 : -1
        if t >= 1 {
            let settle = CGFloat(min(1, (elapsed - Self.airTime) / Self.landingTime))
            return BirdPose(offset: to, direction: direction,
                            bounce: -4 * sin(settle * .pi) * (1 - settle),
                            headTilt: 0.18 * sin(settle * .pi))
        }

        let arc = sin(t * .pi)
        let opening = birdEase(min(t / 0.11, (1 - t) / 0.14))
        let tuck = arc * 7
        return BirdPose(offset: perch.offset + (to - perch.offset) * birdEase(t), direction: direction,
                        backLift: tuck, frontLift: tuck * 0.85,
                        airborneLift: arc * 14,
                        flight: Posture(wingSpread: opening, flap: sin(t * 9 * .pi),
                                        pitch: -cos(t * .pi) * opening * 0.17))
    }
}

enum BirdMotion {
    case perch(BirdPerch)
    case walk(BirdWalk)
    case hop(BirdHop)
    case flight(BirdFlight)

    var duration: TimeInterval {
        switch self {
        case .perch: return BirdPerch.duration
        case .walk: return BirdWalk.duration
        case .hop: return BirdHop.duration
        case .flight: return BirdFlight.duration
        }
    }

    func pose(at date: Date) -> BirdPose {
        switch self {
        case .perch(let perch): return perch.pose(at: date)
        case .walk(let walk): return walk.pose(at: date)
        case .hop(let hop): return hop.pose(at: date)
        case .flight(let flight): return flight.pose(at: date)
        }
    }

    func interrupted(at date: Date) -> BirdPose {
        switch self {
        case .perch(let perch): return perch.perch
        case .walk(let walk): return walk.pose(at: date).settled()
        case .hop(let hop): return hop.perch
        case .flight(let flight): return flight.perch
        }
    }
}
