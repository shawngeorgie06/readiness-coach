import SwiftUI
import UIKit

/// A multiline question with a real Send key. Handling the native replacement
/// event distinguishes Return from a pasted paragraph, at any cursor position.
struct CoachQuestionField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let onSubmit: () -> Void
    var minLines: Int = 2

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = UIColor(Poster.ink)
        view.tintColor = UIColor(Poster.ink)
        view.font = Self.font()
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .send
        view.enablesReturnKeyAutomatically = true
        view.isScrollEnabled = false
        view.accessibilityLabel = "Your question for the coach"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        let font = Self.font()
        if view.font != font { view.font = font }
        if isFocused, !view.isFirstResponder, view.window != nil {
            view.becomeFirstResponder()
        } else if !isFocused, view.isFirstResponder {
            view.resignFirstResponder()
        }
    }

    /// Archivo Medium at the body size, scaled for Dynamic Type like `PosterFont.ui(.body)`.
    private static func font() -> UIFont {
        let base = UIFont(name: PosterFont.Weight.medium.rawValue, size: 16) ?? .preferredFont(forTextStyle: .body)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        let line = uiView.font?.lineHeight ?? 22
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let height = min(max(fitted.height, line * CGFloat(minLines)), line * 6)
        uiView.isScrollEnabled = fitted.height > height + 1
        return CGSize(width: width, height: height)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CoachQuestionField

        init(_ parent: CoachQuestionField) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
            textView.invalidateIntrinsicContentSize()
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.isFocused { parent.isFocused = false }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", textView.markedTextRange == nil else { return true }
            parent.text = textView.text
            parent.isFocused = false
            textView.resignFirstResponder()
            parent.onSubmit()
            return false
        }
    }
}
