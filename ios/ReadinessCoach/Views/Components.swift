import SwiftUI

/// A friendly error surface with a retry affordance.
struct ErrorCard: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        PosterNotice(title: "Something went wrong", message: message, actionTitle: "Retry", action: retry)
    }
}

/// Shown above cached content when the latest refresh failed, so saved data
/// never passes for current. Renders nothing otherwise.
struct StaleDataBanner<Value>: View {
    let resource: Resource<Value>
    let retry: () -> Void

    var body: some View {
        if resource.value != nil, resource.error != nil {
            PosterNotice(title: "Couldn’t refresh", message: message, actionTitle: "Retry", action: retry)
        }
    }

    private var message: String {
        guard let fetchedAt = resource.fetchedAt else { return "Showing saved data." }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return "Showing data from \(formatter.localizedString(for: fetchedAt, relativeTo: Date()))."
    }
}

/// An outlined warning card: tomato icon, ink title and copy, optional link.
struct PosterNotice: View {
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Poster.tomato)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(PosterFont.ui(.subheadline, .extraBold)).foregroundStyle(Poster.ink)
                Text(message)
                    .font(PosterFont.ui(.footnote))
                    .foregroundStyle(Poster.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(actionTitle, action: action).buttonStyle(PosterLinkStyle())
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Poster.paper, in: RoundedRectangle(cornerRadius: Poster.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Poster.radius, style: .continuous).strokeBorder(Poster.ink, lineWidth: Poster.border))
    }
}

/// An ⓘ button that explains a piece of state.
struct InfoBadge: View {
    let title: String
    let message: String
    @State private var show = false
    var body: some View {
        Button { show = true } label: {
            Image(systemName: "info.circle")
                .frame(minWidth: Space.target, minHeight: Space.target)
                .contentShape(Rectangle())
        }
            .buttonStyle(.plain).foregroundStyle(Palette.textSecondary)
            .accessibilityLabel("About \(title)")
            .sheet(isPresented: $show) {
                MessageSheet(title: title, message: message, context: "About this metric")
            }
    }
}
