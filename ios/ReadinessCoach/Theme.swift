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
    static let hairline = Poster.ink.opacity(0.22)
    static let track = Poster.ink.opacity(0.10)

    static let textPrimary = Poster.ink
    static let textSecondary = Poster.inkSoft
    static let textTertiary = Poster.inkMuted
    static let stroke = Poster.ink
    static let strokeSoft = hairline
    static let accent = Poster.cobaltText

    // Pillar series: one each of cobalt, ink and tomato, so charts that draw
    // all three stay distinguishable.
    static let recovery = Poster.cobaltText
    static let sleep = Poster.ink
    static let load = Poster.tomatoText

    // Poster has no green or amber: healthy reads in ink, attention in tomato.
    static let success = Poster.ink
    static let warn = Poster.tomatoText
    static let danger = Poster.tomatoText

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

    /// Ink unless the score is low; only the low band takes tomato.
    var color: Color {
        switch self {
        case .high, .mid: return Poster.ink
        case .low: return Poster.tomatoText
        }
    }

    var numeralColor: Color { color }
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

extension View {
    /// Prominent action using the shared Poster treatment.
    func primaryAction() -> some View { buttonStyle(PosterButtonStyle()) }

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
