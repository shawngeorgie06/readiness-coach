import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

/// Device-visible build label. Prefer what Xcode actually installed
/// (`CFBundleShortVersionString` / `CFBundleVersion`) so the You/Today
/// labels cannot drift from MARKETING_VERSION.
enum AppBuild {
    /// Fallback only if Info.plist keys are missing (previews / tests).
    private static let fallbackMarketing = "1.3.8"
    private static let fallbackBuild = "28"

    static var marketing: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? fallbackMarketing
    }

    static var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? fallbackBuild
    }

    /// e.g. "1.1.2" — keep short for inline UI.
    static var stamp: String { marketing }

    /// e.g. "v1.1.2 (4)" — hard to miss on You / Settings.
    static var label: String { "v\(marketing) (\(build))" }
}

/// Formats sleep/stage durations as hours + minutes (not decimal hours).
enum DurationFormat {
    /// Compact tile text: `7h 54m`, `45m`, `8h`.
    static func short(_ hours: Double) -> String {
        let parts = components(hours)
        if parts.hours == 0 { return "\(parts.minutes)m" }
        if parts.minutes == 0 { return "\(parts.hours)h" }
        return "\(parts.hours)h \(parts.minutes)m"
    }

    /// Sentence text: `7 hr 54 min`.
    static func long(_ hours: Double) -> String {
        let parts = components(hours)
        if parts.hours == 0 { return "\(parts.minutes) min" }
        if parts.minutes == 0 {
            return parts.hours == 1 ? "1 hour" : "\(parts.hours) hours"
        }
        return "\(parts.hours) hr \(parts.minutes) min"
    }

    private static func components(_ hours: Double) -> (hours: Int, minutes: Int) {
        let total = max(0, Int((hours * 60).rounded()))
        return (total / 60, total % 60)
    }
}

/// Shared copy for the 0–21 workout strain scale.
enum StrainExplain {
    static let scaleBlurb =
        "Strain rates how hard a workout was on a 0–21 scale (same idea as common recovery wearables). It’s computed from session duration and how hard your heart worked vs your resting-to-max reserve, then capped at 21. Easy days land low; long or high-intensity sessions push toward the top. Strain feeds the Load pillar of readiness."

    static let shortBlurb =
        "0–21 effort score from duration + heart-rate intensity (capped at 21)."
}

/// Readiness is the weighted sum of three pillars. These weights mirror the
/// backend's scoring and are only ever displayed, never used to compute.
enum Pillar: CaseIterable, Identifiable {
    case recovery, sleep, load

    var id: Self { self }

    var title: String {
        switch self {
        case .recovery: return "Recovery"
        case .sleep: return "Sleep"
        case .load: return "Load"
        }
    }

    /// Share of the readiness score, as shown to the user.
    var weightPercent: Int {
        switch self {
        case .recovery: return 40
        case .sleep: return 35
        case .load: return 25
        }
    }

    var summary: String {
        switch self {
        case .recovery: return "HRV and resting heart rate vs your baseline"
        case .sleep: return "Last night's duration and quality vs your need"
        case .load: return "Recent training strain vs your norm"
        }
    }

    var systemImage: String {
        switch self {
        case .recovery: return "heart.fill"
        case .sleep: return "moon.fill"
        case .load: return "flame.fill"
        }
    }

    var color: Color {
        switch self {
        case .recovery: return Palette.recovery
        case .sleep: return Palette.sleep
        case .load: return Palette.load
        }
    }

    func score(in pillars: Pillars) -> PillarScore {
        switch self {
        case .recovery: return pillars.recovery
        case .sleep: return pillars.sleep
        case .load: return pillars.load
        }
    }
}

/// Poster colors for app surfaces, controls and data series.
enum Palette {
    static let canvas = Poster.paper
    static let surface = Poster.paper
    static let surfaceHi = Color.adaptive(light: 0xF3EBE1, dark: 0x292930)
    static let hairline = Poster.ink.opacity(0.22)
    static let track = Poster.ink.opacity(0.10)

    static let textPrimary = Poster.ink
    static let textSecondary = Poster.inkSoft
    static let textTertiary = Poster.inkMuted
    static let stroke = Poster.ink
    static let strokeSoft = hairline
    static let accent = Color.adaptive(light: 0x2E4BFF, dark: 0x9CA9FF)

    static let recovery = Color.adaptive(light: 0x19697A, dark: 0x75CADD)
    static let sleep = accent
    static let load = Color.adaptive(light: 0x84365F, dark: 0xE29AC2)

    static let success = Color.adaptive(light: 0x146646, dark: 0x79D9B0)
    static let warn = Color.adaptive(light: 0x795013, dark: 0xF1C478)
    static let danger = Color.adaptive(light: 0xAD3022, dark: 0xFF9581)

    static let elevated = surface
    static let mint = recovery
    static let lavender = sleep

    static func decisionColor(_ d: Decision) -> Color { d.band.color }
    static func band(for score: Double) -> Color { ScoreBand(score: score).color }
}

/// Where a 0–100 score sits, at the backend's push/maintain cutoffs (75 / 50).
/// Scores only: comparison deltas use each metric's server band instead.
enum ScoreBand: Equatable {
    case high, mid, low

    /// Banded on the displayed (rounded) value, so a numeral that reads "75"
    /// is never coloured as below 75.
    init(score: Double) {
        let shown = score.rounded()
        if shown >= 75 { self = .high } else if shown >= 50 { self = .mid } else { self = .low }
    }

    var color: Color {
        switch self {
        case .high: return Palette.success
        case .mid: return Palette.warn
        case .low: return Palette.danger
        }
    }

    /// Numerals inside pillar gauges: ink when healthy, so
    /// colour only appears where a pillar is weak.
    var numeralColor: Color {
        switch self {
        case .high: return Palette.textPrimary
        case .mid: return Palette.warn
        case .low: return Palette.danger
        }
    }
}

extension Decision {
    /// The locked decision's colour family. Today's verdict uses this, never the
    /// score band, so an override can't look greener than the call.
    var band: ScoreBand {
        switch self {
        case .push: return .high
        case .maintain: return .mid
        case .recover: return .low
        }
    }
}

/// Display and section roles shared with the Today screen.
enum Typeface {
    /// Big score numerals. Size comes from a `@ScaledMetric` at the call site.
    static func numeral(_ size: CGFloat) -> Font {
        .custom(PosterFont.displayName, fixedSize: size).monospacedDigit()
    }
    /// Row values and vitals (~20pt at default size).
    static let value = PosterFont.display(20, relativeTo: .title3).monospacedDigit()
    /// Section titles in Archivo.
    static let sectionTitle = PosterFont.text(15, .bold, relativeTo: .subheadline)
    /// The one uppercase, letter-spaced voice: the verdict beside a head numeral.
    static let verdict = PosterFont.display(20, relativeTo: .title3)
    static let verdictTracking: CGFloat = 1.6
    /// Plan headline: 20pt bold.
    static let headline = PosterFont.text(20, .bold, relativeTo: .title3)
}

/// Spacing scale for the open layout.
enum Space {
    static let margin: CGFloat = 20
    static let section: CGFloat = 28
    static let row: CGFloat = 14
    static let tight: CGFloat = 6
    /// Minimum touch target.
    static let target: CGFloat = 44
}

/// Compact uppercase Poster section label.
struct Eyebrow: View {
    let text: String
    var color: Color = Palette.textSecondary
    var body: some View {
        PosterLabel(text, color: color)
    }
}

extension View {
    /// Prominent action using the shared Poster treatment.
    func primaryAction() -> some View { buttonStyle(PosterButtonStyle()) }

    func card() -> some View { posterCard() }

    func screenBackground() -> some View {
        self
            .foregroundStyle(Palette.textPrimary)
            .scrollContentBackground(.hidden)
            .background(Palette.canvas.ignoresSafeArea())
            .toolbarBackground(Palette.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct MetricBar: View {
    let value: Double
    let score: Double
    var height: CGFloat = 4
    var tint: Color? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animated = false
    var body: some View {
        GeometryReader { geo in
            let clamped = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.textPrimary.opacity(0.08))
                Capsule().fill(tint ?? Palette.band(for: score))
                    .frame(width: geo.size.width * (animated ? clamped : 0))
            }
        }
        .frame(height: height)
        .onAppear {
            if reduceMotion { animated = true } else {
                withAnimation(.easeOut(duration: 0.7)) { animated = true }
            }
        }
    }
}

struct Pill: View {
    enum Tone { case good, warn, accent, sleep, neutral }
    let text: String
    var tone: Tone = .neutral
    init(_ text: String, tone: Tone = .neutral) { self.text = text; self.tone = tone }
    var textColor: Color { Palette.textPrimary }
    private var color: Color {
        switch tone { case .good: return Palette.success; case .warn: return Palette.warn
        case .accent: return Palette.accent; case .sleep: return Palette.sleep; case .neutral: return Palette.textSecondary }
    }
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(textColor)
    }
}

/// Icon tint for `AetherListRow` (top-level so it isn't reparented per generic specialization).
enum AetherRowTone { case neutral, accent, mint, sleep
    var fg: Color { switch self { case .neutral: return Palette.textSecondary; case .accent: return Palette.load; case .mint: return Palette.recovery; case .sleep: return Palette.sleep } }
    var bg: Color { switch self { case .neutral: return Palette.surfaceHi; default: return fg.opacity(0.14) } }
}

struct AetherListRow<Trailing: View>: View {
    let systemImage: String
    var tone: AetherRowTone = .neutral
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage).font(.callout.weight(.semibold))
                .frame(width: 40, height: 40)
                .foregroundStyle(tone.fg)
                .background(tone.bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Palette.textPrimary)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(Palette.textSecondary) }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(14)
    }
}

struct SegmentedRange: View {
    let options: [String]
    @Binding var selection: Int
    init(_ options: [String], selection: Binding<Int>) { self.options = options; self._selection = selection }
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                Button { selection = i } label: {
                    Text(options[i]).font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(selection == i ? Palette.textPrimary : Palette.textSecondary)
                        .background(selection == i ? Palette.surfaceHi : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == i ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Small stat tile used on the pillar tabs: label, big value, optional unit and
/// delta, with a thin bar in the metric's colour.
struct MetricTile: View {
    enum Tone { case strain, recovery, sleep
        var color: Color { switch self { case .strain: return Palette.load; case .recovery: return Palette.recovery; case .sleep: return Palette.sleep } } }
    let label: String
    let value: String
    var unit: String? = nil
    var delta: String? = nil
    let fraction: Double
    let tone: Tone
    var showBar = true
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(Palette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.textPrimary)
                if let unit { Text(unit).font(.footnote.weight(.medium)).foregroundStyle(Palette.textSecondary) }
            }
            if let delta { Text(delta).font(.caption).foregroundStyle(Palette.textSecondary) }
            if showBar { MetricBar(value: fraction, score: 0, height: 4, tint: tone.color) }
        }
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
