import SwiftUI

/// A restrained accent for a sheet's purpose; body copy always stays neutral.
enum SheetTone {
    case neutral, recovery, sleep, load, warning, danger

    var color: Color {
        switch self {
        case .neutral: return Poster.ink
        case .recovery: return Palette.recovery
        case .sleep: return Palette.sleep
        case .load: return Palette.load
        case .warning: return Palette.warn
        case .danger: return Palette.danger
        }
    }
}

/// Shared chrome inside a native `.sheet`. Content and actions scroll together
/// so even accessibility text sizes never lose a dismissal or confirmation.
struct SheetScaffold<Content: View>: View {
    let title: String
    let context: String
    let systemImage: String
    var tone: SheetTone = .neutral
    var onClose: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    SheetHeading(title: title, context: context, systemImage: systemImage, tone: tone, close: close)
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.margin)
                .padding(.top, 24)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .sheetSurface()
        }
        .sheetSurface()
        .presentationDragIndicator(.visible)
        .accessibilityAction(.escape, close)
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }
}

private struct SheetHeading: View {
    let title: String
    let context: String
    let systemImage: String
    let tone: SheetTone
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Image(systemName: systemImage)
                        .font(PosterFont.ui(.caption, .black))
                        .foregroundStyle(tone.color)
                        .accessibilityHidden(true)
                    PosterLabel(context)
                }
                Spacer(minLength: 16)
                PosterCloseButton("Close \(title)", action: close)
                    .keyboardShortcut(.cancelAction)
            }
            Text(title)
                .textCase(.uppercase)
                .font(PosterFont.display(30, relativeTo: .largeTitle))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            PosterRule(weight: Poster.border)
        }
    }
}

enum SheetActionKind { case primary, secondary, destructive }

/// Primary and destructive actions take the tomato main button with its shadow;
/// secondary actions are outlined.
struct SheetActionStyle: ButtonStyle {
    var kind: SheetActionKind = .primary

    func makeBody(configuration: Configuration) -> some View {
        if kind == .secondary {
            PosterOutlineButtonStyle().makeBody(configuration: configuration)
        } else {
            PosterButtonStyle().makeBody(configuration: configuration)
        }
    }
}

/// Informational and error messages share the same native sheet and readable
/// action. `systemImage` and `context` describe the actual message's subject.
struct MessageSheet: View {
    let title: String
    let message: String
    var systemImage = "info.circle"
    var tone: SheetTone = .neutral
    var context = "Readiness Coach"
    var actionTitle = "OK"

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SheetScaffold(title: title, context: context, systemImage: systemImage, tone: tone) {
            Text(message)
                .font(PosterFont.ui(.body))
                .foregroundStyle(Poster.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Button(actionTitle) { dismiss() }
                .buttonStyle(SheetActionStyle())
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

/// A presentation can resolve once. Cancellation (including a swipe dismissal)
/// never executes the action, and repeated confirmations cannot execute it twice.
struct SheetConfirmation {
    private enum Resolution { case pending, confirmed, cancelled }
    private var resolution: Resolution = .pending

    @discardableResult
    mutating func confirm(_ action: () -> Void) -> Bool {
        guard resolution == .pending else { return false }
        resolution = .confirmed
        action()
        return true
    }

    mutating func cancel() {
        guard resolution == .pending else { return }
        resolution = .cancelled
    }
}

struct ConfirmationSheet: View {
    let title: String
    let message: String
    let systemImage: String
    let actionTitle: String
    let action: () -> Void

    @State private var confirmation = SheetConfirmation()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetScaffold(title: title, context: "Data & privacy", systemImage: systemImage, tone: .danger, onClose: cancel) {
            Text(message)
                .font(PosterFont.ui(.body))
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                Button("Cancel", role: .cancel, action: cancel)
                    .buttonStyle(SheetActionStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, role: .destructive) {
                    confirmation.confirm {
                        action()
                        dismiss()
                    }
                }
                .buttonStyle(SheetActionStyle(kind: .destructive))
            }
        }
        .presentationDetents([.large])
        .onDisappear { confirmation.cancel() }
    }

    private func cancel() {
        confirmation.cancel()
        dismiss()
    }
}

extension View {
    /// Opaque brand surface, including the native sheet host and navigation bar.
    func sheetSurface() -> some View {
        self
            .foregroundStyle(Palette.textPrimary)
            .scrollContentBackground(.hidden)
            .background(Palette.surface.ignoresSafeArea())
            .toolbarBackground(Palette.surface, for: .navigationBar)
            .presentationBackground(Palette.surface)
    }
}
