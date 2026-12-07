import SwiftUI

// Shared presentation for the three pillar tabs (Recovery, Sleep, Train).
// Built from the Today foundation components; nothing here is boxed.

/// ISO-8601 instants from the API, with or without fractional seconds.
enum PillarTime {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let whole: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        return fractional.date(from: iso) ?? whole.date(from: iso)
    }
}

/// Number text without a trailing ".0": 12 → "12", 12.44 → "12.4".
func pillarNumber(_ value: Double) -> String {
    let tenths = (value * 10).rounded() / 10
    return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
}

// MARK: - Score head

/// What a pillar tab's head says. The score is today's server pillar score;
/// a missing pillar draws a dash, never a guess.
struct PillarHeadModel: Equatable {
    let pillar: Pillar
    let score: Double?
    let meaning: String
    /// Weight, then any reason to read the score with care.
    let note: String
    let hasCaveat: Bool
    let drivers: [Driver]

    init(pillar: Pillar, today: TodayDTO?, currentDay: String, detail: String? = nil) {
        self.pillar = pillar
        let pillarScore = today.map { pillar.score(in: $0.pillars) }
        score = pillarScore?.score
        drivers = pillarScore?.drivers ?? []
        meaning = detail ?? pillar.summary

        var parts = ["\(pillar.weightPercent)% of readiness"]
        var caveat = false
        if let today {
            if today.date != currentDay, let day = ChartDate.parse(today.date) {
                parts.append("Score from \(day.formatted(.dateTime.month(.abbreviated).day()))")
                caveat = true
            }
            if today.calibrating {
                parts.append("Calibrating to your baseline")
                caveat = true
            }
            if today.isLowConfidence {
                parts.append("Low confidence: some data is missing")
                caveat = true
            }
        } else {
            parts.append("No score yet")
        }
        note = parts.joined(separator: " · ")
        hasCaveat = caveat
    }

    var verdictColor: Color { score.map { ScoreBand(score: $0).color } ?? Palette.textTertiary }

    var accessibilityLabel: String {
        let value = score.map { "\(pillar.title) score \(Int($0.rounded())) out of 100" }
            ?? "\(pillar.title) score unavailable"
        return "\(value). \(meaning). \(note)."
    }
}

// MARK: - Controls and sections

/// "About …" line that expands an explanation in place.
struct AboutDisclosure: View {
    let explain: MetricExplain
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .accessibilityHidden(true)
                    Text(explain.title)
                    Image(systemName: "chevron.down")
                        .font(PosterFont.ui(.caption, .bold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                .font(PosterFont.ui(.footnote, .bold))
                .foregroundStyle(Palette.textSecondary)
                .frame(minHeight: Space.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            if isOpen {
                Text(explain.body)
                    .font(PosterFont.ui(.footnote))
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isOpen)
    }
}

/// A titled explanation shown in place.
struct MetricExplain: Identifiable, Hashable {
    let title: String
    let body: String
    var id: String { title }
}

// MARK: - States

/// Inline state for a pillar resource: a failed refresh over saved data, a
/// failed first load, or saved data from an earlier day.
/// What a resource notice says, if anything.
enum ResourceNoticeState: Equatable {
    /// A refresh failed; the saved value is still on screen.
    case refreshFailed(error: String)
    /// Nothing is saved and the load failed.
    case loadFailed(error: String)
    /// Healthy saved data from another day.
    case savedFromOtherDay(day: String, refreshing: Bool)

    /// `errorsOnly` drops the healthy saved-day notice for resources whose
    /// date is already shown elsewhere (the score head's "Score from" note).
    static func of<Value>(_ resource: Resource<Value>, currentDay: String, errorsOnly: Bool = false) -> ResourceNoticeState? {
        if let error = resource.error {
            return resource.value != nil ? .refreshFailed(error: error) : .loadFailed(error: error)
        }
        guard !errorsOnly, resource.value != nil, let day = resource.day, day != currentDay else { return nil }
        return .savedFromOtherDay(day: day, refreshing: resource.isRefreshing)
    }
}

struct ResourceNotice<Value>: View {
    let resource: Resource<Value>
    /// e.g. "recovery data".
    let noun: String
    let currentDay: String
    var errorsOnly = false
    let retry: () -> Void

    var body: some View {
        switch ResourceNoticeState.of(resource, currentDay: currentDay, errorsOnly: errorsOnly) {
        case .refreshFailed(let error):
            InlineNotice(
                title: "Couldn't refresh",
                message: "Showing \(noun) saved \(savedAgo). \(error)",
                actionTitle: "Retry",
                action: retry
            )
        case .loadFailed(let error):
            InlineNotice(
                title: "Couldn't load \(noun)",
                message: error,
                systemImage: "wifi.exclamationmark",
                color: Palette.danger,
                actionTitle: "Retry",
                action: retry
            )
        case .savedFromOtherDay(let day, let refreshing):
            InlineNotice(
                title: refreshing ? "Updating" : "Showing saved data",
                message: "This is \(noun) from \(dayText(day)).",
                systemImage: "clock",
                color: Palette.textSecondary
            )
        case nil:
            EmptyView()
        }
    }

    private var savedAgo: String {
        guard let fetchedAt = resource.fetchedAt else { return "earlier" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: fetchedAt, relativeTo: Date())
    }

    private func dayText(_ day: String) -> String {
        ChartDate.parse(day)?.formatted(.dateTime.weekday(.wide).month(.wide).day()) ?? day
    }
}
