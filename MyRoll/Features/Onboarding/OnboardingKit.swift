import SwiftUI

/// The whole screen, edge to edge, and the parts of it that belong to iOS.
struct OnboardingFrame: Equatable {
    var width: CGFloat = 0
    var height: CGFloat = 0
    /// Height of the status bar area.
    var top: CGFloat = 0
    /// Height of the home indicator area.
    var bottom: CGFloat = 0
}

private struct OnboardingFrameKey: EnvironmentKey { static let defaultValue = OnboardingFrame() }
private struct StaysStillKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var onboardingFrame: OnboardingFrame {
        get { self[OnboardingFrameKey.self] }
        set { self[OnboardingFrameKey.self] = newValue }
    }

    /// Reduce Motion is on: screens show their finished state and nothing loops.
    var staysStill: Bool {
        get { self[StaysStillKey.self] }
        set { self[StaysStillKey.self] = newValue }
    }
}

// MARK: - Motion

/// Android's animation curves.
enum Motion {
    static func glide(_ seconds: Double) -> Animation { .timingCurve(0.2, 0.8, 0.2, 1, duration: seconds) }
    static func standard(_ seconds: Double) -> Animation { .timingCurve(0.4, 0, 0.2, 1, duration: seconds) }

    static let glideCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
    static let standardCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.4, y: 0), endControlPoint: UnitPoint(x: 0.2, y: 1))
    static let settleCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.65, y: 0), endControlPoint: UnitPoint(x: 0.25, y: 1))

    static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    /// 0 to 1, again and again.
    static func loop(_ time: Double, every seconds: Double) -> Double {
        (max(time, 0) / seconds).truncatingRemainder(dividingBy: 1)
    }

    /// 0 to 1 and back, again and again.
    static func swing(_ time: Double, every seconds: Double, delay: Double = 0) -> Double {
        guard time > delay else { return 0 }
        let part = ((time - delay) / seconds).truncatingRemainder(dividingBy: 2)
        return standardCurve.value(at: part > 1 ? 2 - part : part)
    }
}

/// Redraws its content with the seconds since it appeared. Stands at 0 with Reduce Motion.
struct Loop<Content: View>: View {
    @ViewBuilder let content: (Double) -> Content

    @Environment(\.staysStill) private var staysStill
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(paused: staysStill)) { timeline in
            content(staysStill ? 0 : max(0, timeline.date.timeIntervalSince(start)))
        }
    }
}

private enum EntranceStyle {
    /// Grows past its size, then settles. `turn` is when it is largest.
    case pop(from: Double, peak: Double, turn: Double, isEased: Bool)
    case rise
    case tile
}

private struct EntranceEffect: ViewModifier, Animatable {
    let style: EntranceStyle
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .opacity(opacity)
            .offset(y: rise)
    }

    private var eased: Double { Motion.standardCurve.value(at: progress) }

    private var scale: Double {
        switch style {
        case let .pop(from, peak, turn, isEased):
            if progress < turn {
                let part = progress / turn
                return from + (peak - from) * (isEased ? Motion.standardCurve.value(at: part) : part)
            }
            return peak - (peak - 1) * (progress - turn) / (1 - turn)
        case .rise: return 1
        case .tile: return 0.96 + 0.04 * eased
        }
    }

    private var opacity: Double {
        switch style {
        case let .pop(_, _, turn, _): return min(progress / turn, 1)
        case .rise, .tile: return eased
        }
    }

    private var rise: Double {
        switch style {
        case .pop: return 0
        case .rise, .tile: return (1 - eased) * 18
        }
    }
}

private struct Entrance: ViewModifier {
    let style: EntranceStyle
    let delay: Double
    let seconds: Double

    @Environment(\.staysStill) private var staysStill
    @State private var progress = 0.0

    func body(content: Content) -> some View {
        content
            .modifier(EntranceEffect(style: style, progress: staysStill ? 1 : progress))
            .onAppear {
                withAnimation(.linear(duration: seconds).delay(delay)) { progress = 1 }
            }
    }
}

extension View {
    func pop(delay: Double = 0, seconds: Double = 0.45) -> some View {
        modifier(Entrance(style: .pop(from: 0.4, peak: 1.12, turn: 0.6, isEased: true), delay: delay, seconds: seconds))
    }

    /// The check mark on a picked mission.
    func popCheck() -> some View {
        modifier(Entrance(style: .pop(from: 0.4, peak: 1.18, turn: 0.6, isEased: false), delay: 0, seconds: 0.45))
    }

    /// The big heart, and the check mark at the end of the practice round.
    func popBig(seconds: Double) -> some View {
        modifier(Entrance(style: .pop(from: 0.3, peak: 1.25, turn: 0.55, isEased: false), delay: 0, seconds: seconds))
    }

    func rise(delay: Double = 0, seconds: Double = 0.45) -> some View {
        modifier(Entrance(style: .rise, delay: delay, seconds: seconds))
    }

    func riseAsTile(delay: Double) -> some View {
        modifier(Entrance(style: .tile, delay: delay, seconds: 0.55))
    }
}

// MARK: - Controls

/// Doesn't fade when disabled, unlike the plain style.
struct FlatButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// The lime button at the bottom of a screen.
struct VoltButton: View {
    let title: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .scaledFont(17, weight: .heavy)
                .foregroundStyle(isEnabled ? Palette.onLime : Palette.muted)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(isEnabled ? Palette.lime : Palette.panel, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(FlatButtonStyle())
        .disabled(!isEnabled)
    }
}

/// The seven thin bars.
struct OnboardingBars: View {
    let step: OnboardingStep

    var body: some View {
        HStack(spacing: 5) {
            ForEach(OnboardingStep.allCases, id: \.rawValue) { bar in
                Capsule()
                    .fill(bar.rawValue < step.litBars ? Palette.lime : Palette.softWhite.opacity(0.22))
                    .frame(height: 3)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step.litBars) of \(OnboardingStep.allCases.count)")
    }
}

/// The bars alone, below the status bar.
struct OnboardingProgress: View {
    let step: OnboardingStep
    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        OnboardingBars(step: step)
            .padding(.horizontal, 20)
            .padding(.top, frame.top + 12)
    }
}

/// The bars with Skip at their right end.
struct OnboardingTopBar: View {
    let step: OnboardingStep
    let onSkip: () -> Void
    @Environment(\.onboardingFrame) private var frame

    var body: some View {
        HStack(spacing: 8) {
            OnboardingBars(step: step)
            Button(action: onSkip) {
                Text("Skip")
                    .scaledFont(15, weight: .semibold)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(FlatButtonStyle())
            .accessibilityIdentifier("onboarding-skip")
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .padding(.top, frame.top)
    }
}

/// A heavy title with Android's tight lines. Each line of `text` stays on one line.
struct TightTitle: View {
    let text: String
    let size: CGFloat
    let lineHeight: CGFloat
    var kerning: CGFloat = -1.2
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        let lines = text.components(separatedBy: "\n")
        // Apple's font takes 1.19 times its size for a line.
        VStack(alignment: alignment, spacing: lineHeight - size * 1.193) {
            ForEach(lines.indices, id: \.self) { line in
                Text(lines[line])
                    .scaledFont(size, weight: .black)
                    .kerning(kerning)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(Palette.softWhite)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.joined(separator: " "))
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Photo wall

/// Four columns of sample photos drifting up and down without end.
struct DriftingWall: View {
    fileprivate static let heights: [CGFloat] = [170, 230, 140, 200, 250, 160]
    fileprivate static let shifts = [0, 4, 7, 2]
    fileprivate static let gap: CGFloat = 4
    private static let seconds: [Double] = [22, 18, 26, 20]
    /// After this distance the photos repeat.
    private static let cycle = heights.reduce(0, +) + gap * CGFloat(heights.count)

    let corner: CGFloat
    var slowdown = 1.0

    var body: some View {
        Loop { time in
            HStack(spacing: Self.gap) {
                ForEach(0..<4, id: \.self) { column in
                    let part = Motion.loop(time, every: Self.seconds[column] * slowdown)
                    let progress = column % 2 == 0 ? part : 1 - part
                    Color.clear
                        .overlay(alignment: .top) {
                            WallColumn(column: column, corner: corner).offset(y: -Self.cycle * CGFloat(progress))
                        }
                        .clipped()
                }
            }
            .padding(.horizontal, 4)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Its photos twice, so the end of one round is the start of the next.
private struct WallColumn: View {
    let column: Int
    let corner: CGFloat

    var body: some View {
        let count = DriftingWall.heights.count
        VStack(spacing: DriftingWall.gap) {
            ForEach(0..<(count * 2), id: \.self) { slot in
                SamplePhoto(photo: SampleImage.roll[column * count + slot % count], width: 280)
                    .frame(height: DriftingWall.heights[(slot + DriftingWall.shifts[column]) % count])
                    .clipShape(RoundedRectangle(cornerRadius: corner))
            }
        }
    }
}
