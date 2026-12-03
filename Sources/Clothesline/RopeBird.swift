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

    func settled() -> Self { Self(offset: offset, direction: direction) }
}

struct BirdWalk {
    static let duration = 0.68
    static let distance: CGFloat = 13
    let start: Date
    let from: CGFloat
    let to: CGFloat
    var direction: CGFloat { to >= from ? 1 : -1 }

    func pose(at date: Date) -> BirdPose {
        let progress = CGFloat(min(1, max(0, date.timeIntervalSince(start) / Self.duration)))
        func ease(_ t: CGFloat) -> CGFloat { t * t * (3 - 2 * t) }
        let first = ease(min(progress * 2, 1))
        let second = ease(max(progress * 2 - 1, 0))
        let movement = (first + second) / 2
        let travel = abs(to - from) / BirdOnRope.artScale
        return BirdPose(offset: from + (to - from) * movement, direction: direction,
                        backToe: -6 + travel * (first - movement),
                        frontToe: 5 + travel * (second - movement),
                        backLift: sin(first * .pi) * 4.7, frontLift: sin(second * .pi) * 4.7,
                        bounce: abs(sin(progress * 2 * .pi)) * 1.25)
    }
}
