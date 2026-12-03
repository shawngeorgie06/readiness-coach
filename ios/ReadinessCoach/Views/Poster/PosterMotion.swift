import SwiftUI

/// Poster motion: things land with a bounce, everything else moves directly
/// and settles in about half a second. Reduced Motion swaps every move for a fade.
enum PosterMotion {
    /// Entrances and moves that don't land: fast out, soft stop.
    static func snap(_ duration: Double = 0.5) -> Animation {
        .timingCurve(0.2, 0.8, 0.2, 1, duration: duration)
    }

    /// The main button sinking into its shadow.
    static let press = Animation.easeIn(duration: 0.07)
    /// The main button springing back.
    static let release = Animation.spring(response: 0.26, dampingFraction: 0.5)
    /// A big number rolling to its new value.
    static let roll = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.55)
    /// The Reduced Motion stand-in for every entrance.
    static let fade = Animation.easeOut(duration: 0.25)

    /// How long the sticker takes to slap on, and how long after the screen appears.
    static let slapDuration = 0.44
    static let slapDelay = 0.15
    /// The headline rises in, then its tomato box sweeps on behind the word.
    static let headlineDuration = 0.5
    static let sweepDuration = 0.26
    static let sweepDelay = 0.2
    /// Charts play one clock: bars stagger up, then the line draws on.
    static let chartDuration = 0.72
    /// When the last bar is up, and the line can start.
    static let barsDone = 0.38
    /// A line with no bars under it starts almost at once.
    static let lineOnlyStart = 0.14

    /// Fast-out ease, close to `snap` and cheap to evaluate per mark.
    static func easeOut(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return 1 - pow(1 - t, 3)
    }

    /// Ease-out that overshoots a little before settling: for marks that land.
    static func backOut(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        let t = x
        let s = 1.70158
        return 1 + (s + 1) * pow(t - 1, 3) + s * pow(t - 1, 2)
    }

    /// Where `progress` (0…1 of `duration`) is inside a window starting at
    /// `start` seconds and lasting `length` seconds, as 0…1.
    static func window(_ progress: Double, start: Double, length: Double, of duration: Double = chartDuration) -> Double {
        guard length > 0 else { return progress * duration >= start ? 1 : 0 }
        return min(max((progress * duration - start) / length, 0), 1)
    }

    /// Bar `index` of `count`: rises over 0.2 s, left to right, all up at `barsDone`.
    static func barRise(_ progress: Double, index: Int, count: Int) -> Double {
        let length = 0.2
        let spread = barsDone - length
        let start = count > 1 ? spread * Double(index) / Double(count - 1) : 0
        return easeOut(window(progress, start: start, length: length))
    }

    /// The line draws on over 0.3 s from `start`: after the bars by default.
    static func lineDraw(_ progress: Double, start: Double = barsDone) -> Double {
        easeOut(window(progress, start: start, length: 0.3))
    }

    /// The end dot pops as the line reaches it.
    static func endPop(_ progress: Double, lineStart: Double = barsDone) -> Double {
        backOut(window(progress, start: lineStart + 0.24, length: 0.1))
    }

    /// A sticker mid-slap: too big and too tilted, then settling at 4°.
    struct Pose: Equatable {
        let scale: Double
        let degrees: Double
        let opacity: Double
    }

    static let restingPose = Pose(scale: 1, degrees: 4, opacity: 1)

    /// The slap's keyframes as progress runs 0…1.
    static func slap(_ progress: Double) -> Pose {
        let keys: [(at: Double, pose: Pose)] = [
            (0, Pose(scale: 1.5, degrees: -14, opacity: 0)),
            (0.45, Pose(scale: 0.9, degrees: 8, opacity: 1)),
            (0.75, Pose(scale: 1.04, degrees: 2, opacity: 1)),
            (1, restingPose),
        ]
        let t = min(max(progress, 0), 1)
        guard let next = keys.firstIndex(where: { $0.at >= t }), next > 0 else { return keys[0].pose }
        let a = keys[next - 1], b = keys[next]
        let f = easeOut((t - a.at) / (b.at - a.at))
        func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * f }
        return Pose(
            scale: mix(a.pose.scale, b.pose.scale),
            degrees: mix(a.pose.degrees, b.pose.degrees),
            opacity: mix(a.pose.opacity, b.pose.opacity)
        )
    }
}

/// Plays a 0…1 entrance once per view lifetime, so data refreshes and tab
/// switches don't replay it. Under Reduced Motion the content is drawn
/// finished and fades in.
struct PosterEntrance<Content: View>: View {
    var duration: Double = PosterMotion.chartDuration
    var delay: Double = 0
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: Double = 0

    var body: some View {
        content(reduceMotion ? 1 : progress)
            .opacity(reduceMotion ? progress : 1)
            .posterEntrance($progress, duration: duration, delay: delay)
    }
}

extension View {
    /// Runs `progress` from 0 to 1 once, the first time this view is on
    /// screen with `active` true. Keep `progress` in a view that outlives the
    /// branches the animated content moves between, so it doesn't replay.
    /// Under Reduced Motion it runs as a short fade.
    func posterEntrance(
        _ progress: Binding<Double>, when active: Bool = true,
        duration: Double = PosterMotion.chartDuration, delay: Double = 0
    ) -> some View {
        modifier(PosterEntranceTrigger(progress: progress, active: active, duration: duration, delay: delay))
    }
}

private struct PosterEntranceTrigger: ViewModifier {
    @Binding var progress: Double
    let active: Bool
    let duration: Double
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onAppear(perform: start)
            .onChange(of: active) { start() }
    }

    private func start() {
        guard active, progress < 1 else { return }
        withAnimation(reduceMotion ? PosterMotion.fade.delay(delay) : .linear(duration: duration).delay(delay)) {
            progress = 1
        }
    }
}

/// Applies a sticker slap pose for an animatable progress.
struct PosterSlapEffect: ViewModifier, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let pose = PosterMotion.slap(progress)
        content
            .scaleEffect(pose.scale)
            .rotationEffect(.degrees(pose.degrees))
            .opacity(pose.opacity)
    }
}
