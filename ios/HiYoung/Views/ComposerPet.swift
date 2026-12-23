import SwiftUI

enum ComposerJob: Equatable {
    case idle, thinking, writing, acting, waiting, done, failed, stopped

    var active: Bool {
        switch self {
        case .thinking, .writing, .acting, .waiting: true
        default: false
        }
    }

    static func reply(running: Bool, progress: ReplyProgress, streaming: Bool, hasReply: Bool, failed: Bool) -> Self {
        if running {
            if progress.activity != nil { return .acting }
            return streaming ? .writing : .thinking
        }
        if progress.steps.last?.status == .stopped { return .stopped }
        if failed || progress.steps.last?.status == .failed { return .failed }
        return hasReply ? .done : .idle
    }

    func reaction(after previous: Self) -> PetMood? {
        guard previous.active else { return nil }
        if self == .done { return .success }
        if self == .failed { return .oops }
        return nil
    }

    func mood(listening: Bool, preparing: Bool, typing: Bool) -> PetMood {
        if listening { return .listening }
        if self == .waiting { return .waiting }
        if preparing || self == .acting { return .acting }
        if self == .thinking { return .thinking }
        if self == .writing { return .writing }
        return typing ? .typing : .idle
    }
}

struct ComposerPet: View {
    let dialogue: TaskDialogue
    let listening: Bool
    @Environment(AppStore.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var position: CGFloat = 0.25
    @GestureState private var drag: CGFloat = 0
    @State private var start = Date.now
    @State private var reaction: PetMood?

    static func center(width: CGFloat, position: CGFloat, drag: CGFloat = 0) -> CGFloat {
        let inset = min(width / 2, 31)
        return min(width - inset, max(inset, width * position + drag))
    }

    private struct Context: Equatable {
        let thread: String
        let job: ComposerJob
        let mood: PetMood
        let animated: Bool
    }

    private var job: ComposerJob {
        if dialogue.prompt != nil || app.live.confirming { return .waiting }
        if dialogue.busy { return .acting }
        if dialogue.failed { return .failed }
        if let id = app.generatingID, id != app.currentID { return .idle }
        return .reply(running: app.generatingID != nil, progress: app.replyProgress,
                      streaming: !app.streaming.isEmpty, hasReply: app.current?.lines.last?.body.role == .assistant,
                      failed: app.lastReplyError != nil)
    }

    var body: some View {
        let job = job
        let mood = job.mood(listening: listening, preparing: app.importing, typing: !app.draft.text.isEmpty)
        let state = Context(thread: app.currentID, job: job, mood: mood,
                            animated: !reduceMotion && phase == .active && !app.showDrawer && app.panel == nil)
        GeometryReader { bounds in
            let width = bounds.size.width
            Button {
                if state.animated { start = .now; reaction = .affection }
            } label: {
                TimelineView(.animation(minimumInterval: 1 / 24, paused: !state.animated)) { frame in
                    let elapsed = max(0, frame.date.timeIntervalSince(start))
                    let temporary = state.animated && elapsed < 1.6 ? reaction : nil
                    let time = reaction != nil && elapsed >= 1.6 ? elapsed - 1.6 : elapsed
                    ComposerPetArt(pose: .init(mood: temporary ?? mood, time: time, reduced: !state.animated))
                }
                .frame(width: 44, height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text("豌豆伙伴", "豌豆夥伴", "WanDot companion"))
            .accessibilityIdentifier("composer.pet")
            .position(x: Self.center(width: width, position: position, drag: drag), y: 20)
            .simultaneousGesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .global)
                    .updating($drag) { value, offset, _ in offset = value.translation.width }
                    .onEnded { value in
                        guard width > 0 else { return }
                        position = Self.center(width: width, position: position, drag: value.translation.width) / width
                    }
            )
        }
        .frame(height: 40)
        .onChange(of: state) { old, new in
            start = .now
            reaction = new.animated && old.animated && old.thread == new.thread && new.mood == .idle
                ? new.job.reaction(after: old.job) : nil
        }
    }
}

enum PetMood: CaseIterable {
    case idle, typing, listening, thinking, writing, acting, waiting, success, oops, affection
}

struct ComposerPetPose: Equatable {
    enum Eyes { case open, wink, happy, sleep }
    enum Detail { case none, sprout, sleep, thought, pencil, gear, question, waves, stars, drop, heart }

    var lift: CGFloat = 0
    var pressure: CGFloat = 0
    var gaze: CGFloat = 0
    var lookY: CGFloat = 0
    var tilt: Double = 0
    var blink: CGFloat = 1
    var eyes = Eyes.open
    var cheeks: CGFloat = 0
    var detail = Detail.none
    var amount: CGFloat = 1
    var phase: Double = 0

    init(mood: PetMood, time: TimeInterval, reduced: Bool = false) {
        let t = time.truncatingRemainder(dividingBy: 42)
        func wave(_ period: Double) -> Double { sin(time * 2 * .pi / period) }
        func pulse(_ period: Double) -> Double { (1 - cos(time * 2 * .pi / period)) / 2 }
        func window(_ start: Double, _ end: Double, _ ramp: Double) -> Double {
            let x = min(1, max(0, min(t - start, end - t) / ramp))
            return x * x * (3 - 2 * x)
        }
        func bounce(_ start: Double, _ strength: Double) -> (CGFloat, CGFloat) {
            let age = t - start
            let f = min(1, max(0, (age - 0.1) / 0.4))
            let hop = 4 * f * (1 - f)
            let squash = max(0, 1 - abs(age - 0.1) / 0.1) + max(0, 1 - abs(age - 0.5) / 0.1)
            return (strength * hop, 0.11 * squash - 0.04 * hop)
        }
        if reduced {
            switch mood {
            case .listening: detail = .waves
            case .thinking: detail = .thought
            case .writing: detail = .pencil
            case .acting: detail = .gear
            case .waiting: detail = .question
            default: break
            }
            return
        }
        pressure = 0.028 * pulse(3.8)
        blink = min(1, max(0.08, abs(t.truncatingRemainder(dividingBy: 4.8) - 2.1) / 0.11))
        switch mood {
        case .idle:
            let peek = window(1, 4.2, 0.8) - window(18, 21.5, 0.9)
            let wink = window(4.4, 5.9, 0.3)
            let leaves = window(7.5, 12, 1)
            let sleep = window(26, 35, 1.3)
            let hop = bounce(14, 5)
            lift = hop.0
            pressure += hop.1 + sleep * 0.09
            gaze = peek * 2.8
            lookY = -leaves * 2 + sleep * 2
            tilt = 12 * peek - 10 * wink + 14 * sleep
            cheeks = wink
            if sleep > 0.45 { eyes = .sleep }
            else if (4.85...5.32).contains(t) { eyes = .wink }
            else if lift > 2 { eyes = .happy }
            if leaves > 0 { detail = .sprout }
            if sleep > 0 { detail = .sleep }
            amount = max(leaves, sleep)
            phase = t.truncatingRemainder(dividingBy: 2) / 2
        case .typing:
            lookY = 3; gaze = 2.3 * wave(3.2); tilt = 4
        case .listening:
            tilt = -8; gaze = -2.5; detail = .waves; phase = time / 0.9
        case .thinking:
            gaze = 2; lookY = -2; tilt = -7 + 3 * wave(3); detail = .thought; phase = time / 1.8
        case .writing:
            lookY = 2.7; gaze = 2 * wave(1.9); detail = .pencil; phase = wave(0.68)
        case .acting:
            pressure = 0.055 * pulse(1.2); tilt = 6 * wave(1.8); detail = .gear; phase = time / 3
        case .waiting:
            tilt = 15; gaze = 2; lookY = -1; detail = .question; phase = pulse(2.5)
        case .success, .affection:
            amount = window(0, 1.6, 0.28)
            (lift, pressure) = mood == .success && t > 0.61 ? bounce(0.61, 4) : bounce(0, 8)
            eyes = amount > 0.35 ? .happy : .open
            cheeks = amount
            detail = mood == .success ? .stars : .heart
            phase = t / 1.6
        case .oops:
            amount = window(0, 1.6, 0.32)
            pressure = 0.09 * amount; tilt = -12 * amount; lookY = 2 * amount
            detail = .drop; phase = t / 1.6
        }
    }
}

struct ComposerPetArt: View {
    let pose: ComposerPetPose
    private let leaf = Color(red: 0.37, green: 0.68, blue: 0.17)
    private let amber = Color(red: 0.96, green: 0.64, blue: 0.15)

    var body: some View {
        let p = pose
        let center = 25 - p.lift + 15 * p.pressure
        ZStack {
            ZStack {
                Circle().fill(Brand.lime)
                HStack(spacing: 7) {
                    eye(closed: p.eyes == .sleep)
                    eye(closed: p.eyes == .sleep || p.eyes == .wink)
                }
                .overlay {
                    if p.cheeks > 0 {
                        HStack(spacing: 11) {
                            Capsule().frame(width: 5, height: 2.7)
                            Capsule().frame(width: 5, height: 2.7)
                        }.foregroundStyle(.pink.opacity(0.47 * p.cheeks)).offset(y: 5)
                    }
                }
                .offset(x: p.gaze, y: -3.5 + p.lookY)
                .rotationEffect(.degrees(p.tilt))
            }
            .frame(width: 30, height: 30)
            .scaleEffect(x: 1 + p.pressure, y: 1 - p.pressure)
            .position(x: 22, y: center)
            decoration(center)
        }
        .frame(width: 44, height: 40)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func eye(closed: Bool) -> some View {
        if pose.eyes == .happy {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 2.8))
                path.addQuadCurve(to: CGPoint(x: 4, y: 2.8), control: CGPoint(x: 2, y: -1.8))
            }
            .stroke(Color(white: 0.09), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(width: 4, height: 4)
        } else {
            Capsule().fill(Color(white: 0.09)).frame(width: 4, height: closed ? 1.4 : 4 * pose.blink)
        }
    }

    @ViewBuilder private func decoration(_ center: CGFloat) -> some View {
        let p = pose
        switch p.detail {
        case .none: EmptyView()
        case .sprout:
            ZStack {
                Capsule().frame(width: 1.6, height: 5).offset(y: 2)
                Ellipse().frame(width: 8, height: 4).rotationEffect(.degrees(-31)).offset(x: 3, y: -2)
                Ellipse().frame(width: 7, height: 3.8).rotationEffect(.degrees(28)).offset(x: -3, y: -1)
            }
            .foregroundStyle(leaf).scaleEffect(p.amount, anchor: .bottom).position(x: 22, y: center - 18)
        case .sleep:
            Image(systemName: "zzz").font(.system(size: 10, weight: .bold)).foregroundStyle(.blue)
                .opacity(p.amount * sin(.pi * p.phase)).position(x: 36, y: 13 - 5 * p.phase)
        case .thought:
            ForEach(0..<3) { i in
                let glow = (1 + sin((p.phase * 2 - Double(i) * 0.38) * .pi)) / 2
                Circle().fill(leaf).frame(width: 3 + glow, height: 3 + glow)
                    .opacity(0.6 + 0.4 * glow).position(x: 30 + CGFloat(i) * 5, y: 8 - CGFloat(i) - glow)
            }
        case .waves:
            ForEach(0..<3) { i in
                let h = 3 + 6 * abs(sin(.pi * (p.phase * 2 - Double(i) * 0.37)))
                Capsule().fill(leaf).frame(width: 1.8, height: h).position(x: 2 + CGFloat(i) * 3, y: 16)
            }
        case .gear:
            Image(systemName: "gearshape.fill").font(.system(size: 13)).foregroundStyle(leaf)
                .rotationEffect(.degrees(360 * p.phase)).position(x: 37, y: 11)
        case .question:
            Image(systemName: "questionmark.circle.fill").font(.system(size: 13))
                .symbolRenderingMode(.palette).foregroundStyle(.white, amber).position(x: 37, y: 11 - 2 * p.phase)
        case .pencil:
            Image(systemName: "pencil").font(.system(size: 13, weight: .bold)).foregroundStyle(amber)
                .position(x: 37 + p.phase, y: 28)
        case .stars:
            Image(systemName: "sparkle").font(.system(size: 8)).foregroundStyle(amber)
                .scaleEffect(p.amount).position(x: 6, y: 16 - 8 * p.phase)
            Image(systemName: "sparkle").font(.system(size: 10)).foregroundStyle(amber)
                .scaleEffect(p.amount).position(x: 38, y: 11 - 6 * p.phase)
        case .drop:
            Image(systemName: "drop.fill").font(.system(size: 10)).foregroundStyle(.cyan)
                .scaleEffect(p.amount).position(x: 37, y: 9 + 10 * p.phase)
        case .heart:
            Image(systemName: "heart.fill").font(.system(size: 11)).foregroundStyle(.pink)
                .scaleEffect(p.amount).position(x: 37, y: 15 - 9 * p.phase)
        }
    }
}
