import SwiftUI

/// How trustworthy the score on screen is right now.
enum DataFreshness: Equatable {
    case noData
    case fresh
    case aging(relative: String)
    case stale(scoreDay: String)
    case offline
}

enum SyncFreshness {
    static func localCalendarDay(now: Date = Date()) -> String {
        APIClient.deviceLocalDate(now: now)
    }

    static func evaluate(today: TodayDTO?, settings: AppSettings, errorMessage: String?) -> DataFreshness {
        guard let today else { return .noData }
        if errorMessage != nil { return .offline }

        let scoreDay = String(today.date.prefix(10))
        if scoreDay != localCalendarDay() {
            return .stale(scoreDay: scoreDay)
        }

        if let refreshed = settings.lastRefreshAt {
            let age = Date().timeIntervalSince(refreshed)
            if age > 2 * 3600, let relative = settings.lastRefreshRelativeText {
                return .aging(relative: relative)
            }
        }
        return .fresh
    }

    static func detailLine(
        _ freshness: DataFreshness,
        settings: AppSettings,
        summary: String?,
        uploadError: String? = nil
    ) -> String? {
        if let uploadError {
            return uploadPendingMessage(uploadError)
        }
        switch freshness {
        case .noData:
            return "Sync Health data to compute today's readiness."
        case .fresh:
            if let summary = userFacingSummary(summary) { return summary }
            if let relative = settings.lastRefreshRelativeText {
                return "Last refreshed \(relative)."
            }
            return nil
        case .aging:
            if let summary = userFacingSummary(summary) { return summary }
            return "Open the app or pull to refresh for the latest score."
        case .stale(let scoreDay):
            return "Showing score for \(StatusLineModel.formattedDay(scoreDay)). Pull to refresh for today."
        case .offline:
            return "Couldn't reach the server — showing your last saved score."
        }
    }

    /// Hides stale HealthKit read errors from profile/Today lines when the score is otherwise fine.
    private static func userFacingSummary(_ summary: String?) -> String? {
        guard let summary, !summary.isEmpty else { return nil }
        if summary.hasPrefix("Couldn't read Health") { return nil }
        if summary.hasPrefix("Couldn't upload Health") { return nil }
        return summary
    }

    private static func uploadPendingMessage(_ error: String) -> String {
        let detail = error.localizedCaseInsensitiveContains("timed out")
            ? "the upload timed out"
            : error
        return "Score is loaded, but new Health data didn’t upload (\(detail)). Pull to retry."
    }

}
