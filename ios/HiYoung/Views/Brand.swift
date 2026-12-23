import SwiftUI

enum Brand {
    static let lime = Color(red: 169 / 255, green: 234 / 255, blue: 106 / 255)
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.97, alpha: 1)
            : UIColor(red: 0.059, green: 0.067, blue: 0.082, alpha: 1)
    })
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.082, green: 0.082, blue: 0.09, alpha: 1) : .white
    })
    static let glyph = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .init(white: 0.97, alpha: 1) : .init(red: 0.157, green: 0.161, blue: 0.18, alpha: 1)
    })
    static let hair = ink.opacity(0.115)
    static let fill = ink.opacity(0.058)

    static func accent(for accent: ThemeAccent, colorScheme: ColorScheme = .light) -> Color {
        accent.tintColor(colorScheme: colorScheme)
    }
}

enum AppName {
    static var localized: String { displayName() }
    static func displayName(for language: AppLanguage = .current) -> String {
        L10n.appDisplayName(for: language)
    }
}

struct BrandTitle: View {
    @Environment(\.appLanguage) private var appLanguage
    var body: some View {
        Text(verbatim: AppName.displayName(for: appLanguage))
            .font(.system(.callout, design: .rounded, weight: .medium))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(Brand.ink)
    }
}

struct Wordmark: View {
    var height: CGFloat = 27
    var body: some View {
        let unit = height / 24
        HStack(alignment: .center, spacing: 0) {
            HiMark(size: height, animated: false)
            Image("SoYoungLetters").resizable().renderingMode(.template)
                .scaledToFit().frame(height: height).foregroundStyle(Brand.glyph)
            Image("HarnessLetters").resizable().renderingMode(.template)
                .frame(width: 52 * unit, height: 14 * unit)
                .foregroundStyle(Brand.paper)
                .background(Brand.glyph, in: RoundedRectangle(cornerRadius: 2 * unit))
                .offset(y: 0.5 * unit)
        }
        .fixedSize().environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore).accessibilityLabel("SoYoung HARNESS")
    }
}

/// The desktop WanDotFace artwork uses a 24-unit square and a 22-unit green disc.
struct WandouAvatar: View {
    var responding: Bool
    var diameter: CGFloat?
    var gaze: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var scaledSide: CGFloat = 22
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let side = diameter.map { $0 * 24 / 22 } ?? scaledSide
        let unit = side / 24
        let eye = 2.96 * unit
        ZStack {
            Circle().fill(Brand.lime).padding(unit)
            HStack(spacing: 8 * unit - eye) {
                Circle().frame(width: eye, height: eye)
                Circle().frame(width: eye, height: eye)
            }
            .foregroundStyle(Color(white: 23 / 255))
            .keyframeAnimator(initialValue: CGFloat(1), repeating: responding && !reduceMotion && phase == .active) { eyes, height in
                eyes.scaleEffect(x: 1, y: height)
            } keyframes: { _ in
                LinearKeyframe(1, duration: 2)
                CubicKeyframe(0.09, duration: 0.09)
                CubicKeyframe(1, duration: 0.10)
                LinearKeyframe(1, duration: 2.40)
                CubicKeyframe(0.09, duration: 0.09)
                CubicKeyframe(1, duration: 0.10)
                LinearKeyframe(1, duration: 0.62)
            }
            .offset(x: gaze, y: -2.5 * unit)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

struct HiMark: View {
    var size: CGFloat
    var animated: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Image("HiGlyph").resizable().renderingMode(.original)
            .frame(width: size, height: size)
            .overlay {
                if animated {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || phase != .active)) { frame in
                        BrandPea(size: size, time: reduceMotion ? 0 : frame.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    let dot = BrandPea.restingFrame(in: size)
                    Circle().fill(Brand.lime)
                        .frame(width: dot.width, height: dot.height)
                        .position(x: dot.midX, y: dot.midY)
                }
            }
            .accessibilityHidden(true)
    }
}

// The desktop companion uses a 30-second idle sequence and a separate breathing cycle.
struct BrandPea: View {
    let size: CGFloat
    let time: TimeInterval

    // The first circle is at (313, 332) in the 53 26 660 660 viewBox.
    static func restingFrame(in side: CGFloat) -> CGRect {
        let unit = side / 660
        return CGRect(x: 231 * unit, y: 277 * unit, width: 58 * unit, height: 58 * unit)
    }

    private typealias Track = [(Double, Double)]

    var body: some View {
        // The canvas covers the whole mark so the moving dot can leave its resting bounds.
        Canvas { context, _ in
            let t = time.truncatingRemainder(dividingBy: 30) * 100 / 30
            func value(_ track: Track) -> Double {
                for (a, b) in zip(track, track.dropFirst()) where t <= b.0 {
                    let x = max(0, (t - a.0) / (b.0 - a.0))
                    let blend = x * x * (3 - 2 * x)
                    return a.1 + blend * (b.1 - a.1)
                }
                return track.last?.1 ?? 0
            }
            let breathing = (1 - cos(time * 2 * .pi / 3.8)) / 2
            let x = value([(0,0),(6,0),(8,-5),(12,-5),(15,0),(38,0),(40,6),(44,6),(47,0)])
            let y = value([(0,0),(21.5,0),(22.2,-10),(22.9,0)]) - 2 * breathing
            let sx = value([(0,1),(21,1),(21.5,1.07),(22.2,0.98),(22.9,1.09),(24,1),(74,1),(77,1.055),(86,1.055),(87,0.96),(88,1.02),(90,1)])
            let sy = value([(0,1),(21,1),(21.5,0.90),(22.2,1.02),(22.9,0.91),(24,1),(74,1),(77,0.90),(86,0.90),(87,1.05),(88,0.98),(90,1)])
            let dot = Self.restingFrame(in: size)
            let unit = dot.width / 60
            context.translateBy(x: dot.midX + x * unit, y: dot.maxY + y * unit)
            context.scaleBy(x: unit * sx * (1 - 0.01 * breathing), y: unit * sy * (1 + 0.01 * breathing))
            context.translateBy(x: 0, y: -30)
            context.fill(Path(ellipseIn: CGRect(x: -30, y: -30, width: 60, height: 60)), with: .color(Brand.lime))
        }
        .frame(width: size, height: size)
    }
}
