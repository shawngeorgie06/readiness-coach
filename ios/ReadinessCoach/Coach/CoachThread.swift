import NaturalLanguage
import SwiftUI

enum CoachPaper {
    static let background = Color(hex: 0xF5F3EB)
    static let ink = Color(hex: 0x222B24)
    static let secondary = Color(hex: 0x465649)
    static let accent = Color(hex: 0x254D35)
    static let rail = Color(hex: 0x63836B)
    static let bubble = Color(hex: 0xE4E8DA)
    static let rule = Color(hex: 0xB8BDB0)
    static let error = Color(hex: 0x91392B)
}

/// The chat: user bubbles on the right, coach answers on the left, a typing
/// indicator while the coach is working and an inline retry when it fails.
struct CoachThread: View {
    let messages: [CoachMessage]
    let onRetry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(messages) { message in
                row(message)
                    .transition(arrival)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.45, dampingFraction: 0.85), value: messages)
    }

    /// New messages rise a little as they fade in; Reduce Motion drops the rise.
    private var arrival: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14))
    }

    @ViewBuilder
    private func row(_ message: CoachMessage) -> some View {
        switch message.role {
        case .user:
            UserBubble(text: message.text)
        case .coach:
            CoachAnswer(message: message, onRetry: onRetry)
        }
    }
}

private struct UserBubble: View {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: typeSize.isAccessibilitySize ? 24 : 56)
            VStack(alignment: .trailing, spacing: 4) {
                Text("YOU")
                    .font(.caption2.monospaced().weight(.semibold))
                    .foregroundStyle(CoachPaper.accent)
                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoachPaper.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                UnevenRoundedRectangle(
                    topLeadingRadius: 15, bottomLeadingRadius: 15,
                    bottomTrailingRadius: 3, topTrailingRadius: 15
                )
                .fill(CoachPaper.bubble)
            }
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(text)")
    }
}

/// The coach's mark: a small sparkle in a circle.
struct CoachAvatar: View {
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(Palette.canvas)
            .frame(width: size, height: size)
            .background(Palette.accent, in: Circle())
            .accessibilityHidden(true)
    }
}

private struct CoachAnswer: View {
    let message: CoachMessage
    let onRetry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("COACH")
            } icon: {
                Circle().fill(CoachPaper.rail).frame(width: 7, height: 7)
            }
            .font(.caption2.monospaced().weight(.bold))
            .foregroundStyle(CoachPaper.accent)
            .accessibilityHidden(true)
            content
        }
        .padding(.leading, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .leading) {
            Rectangle().fill(CoachPaper.rail).frame(width: 2)
                .accessibilityHidden(true)
        }
    }

    /// An answer rises into place; Reduce Motion fades it instead.
    private var swap: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8))
    }

    @ViewBuilder
    private var content: some View {
        switch message.state {
        case .pending:
            TypingIndicator()
                .transition(.opacity)
        case .failed:
            VStack(alignment: .leading, spacing: 4) {
                Text("Couldn't get an answer")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoachPaper.error)
                Text((message.failure ?? .other).message)
                    .font(.subheadline)
                    .foregroundStyle(CoachPaper.secondary)
                Button("Try again", action: onRetry)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoachPaper.accent)
                    .frame(minHeight: Space.target)
            }
            .transition(.opacity)
        case .done:
            VStack(alignment: .leading, spacing: 10) {
                if !message.text.isEmpty {
                    answerText
                        .textSelection(.enabled)
                }
                if let note = message.lockNote {
                    Label {
                        Text(note)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "lock.fill")
                    }
                    .font(.footnote)
                    .foregroundStyle(CoachPaper.secondary)
                    .labelStyle(TopAlignedLabelStyle())
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Coach: \(CoachMarkdown.plain(message.wireText))")
            .transition(swap)
        }
    }
    @ViewBuilder
    private var answerText: some View {
        let rendered = CoachMarkdown.render(message.text)
        let text = String(rendered.characters)
        let end = CoachReplyLead.end(in: text)
        if let end {
            let split = rendered.characters.index(rendered.startIndex, offsetBy: text.distance(from: text.startIndex, to: end))
            Text(AttributedString(rendered[..<split]))
                .font(.title3.weight(.semibold))
                .fontDesign(.serif)
                .foregroundStyle(CoachPaper.ink)
                .fixedSize(horizontal: false, vertical: true)
            let rest = text[end...].drop(while: \.isWhitespace)
            if !rest.isEmpty {
                let start = rendered.characters.index(split, offsetBy: text.distance(from: end, to: rest.startIndex))
                Text(AttributedString(rendered[start...]))
                    .font(.subheadline)
                    .foregroundStyle(CoachPaper.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(rendered)
                .font(.body)
                .foregroundStyle(CoachPaper.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

}

enum CoachReplyLead {
    static func end(in text: String) -> String.Index? {
        guard let start = text.firstIndex(where: { !$0.isWhitespace }),
              text.range(of: #"^(?:[-*+•]|[0-9]+[.)])(?:\s|$)|^#"#,
                         options: .regularExpression, range: start..<text.endIndex) == nil else { return nil }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        let sentence = tokenizer.tokenRange(at: start)
        guard let last = text[sentence].lastIndex(where: { !$0.isWhitespace }), last >= start else { return nil }
        let end = text.index(after: last)
        let lead = text[start..<end]
        guard lead.count <= 100, !lead.contains(where: \.isNewline) else { return nil }
        return end
    }
}

private struct TopAlignedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            configuration.icon.font(.caption)
            configuration.title
        }
    }
}

/// Three dots that rise in turn. Under Reduce Motion they hold still and
/// the whole indicator simply fades in and out.
struct TypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var active = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(CoachPaper.secondary)
                    .frame(width: 7, height: 7)
                    .offset(y: reduceMotion ? 0 : (active ? -4 : 2))
                    .opacity(reduceMotion ? (active ? 1 : 0.35) : 1)
                    .animation(
                        .easeInOut(duration: 0.55).repeatForever(autoreverses: true)
                            .delay(reduceMotion ? 0 : Double(index) * 0.16),
                        value: active
                    )
            }
        }
        .frame(minHeight: 28)
        .padding(.horizontal, 2)
        .onAppear { active = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Coach is typing")
    }
}

// MARK: - Chips

/// Suggested questions that wrap onto as many lines as they need.
struct CoachChips: View {
    let questions: [String]
    let onAsk: (String) -> Void

    var body: some View {
        ChipFlow(spacing: 8) {
            ForEach(questions, id: \.self) { question in
                Button { onAsk(question) } label: {
                    Text(question)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CoachPaper.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: Space.target, alignment: .leading)
                        .overlay(Capsule().strokeBorder(CoachPaper.rail, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ask: \(question)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Left-aligned wrapping layout. A child wider than the row takes the full row.
struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return arrange(width: width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, frame) in result.frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width, width.isFinite {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return (CGSize(width: width.isFinite ? width : usedWidth, height: y + rowHeight), frames)
    }
}
