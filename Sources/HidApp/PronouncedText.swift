import SwiftUI
import UIKit

/// One line of user-spoken or translated text, tagged with the language it is written in
/// so VoiceOver pronounces it correctly (spec §2.2 / decision D2: the source line is read
/// in the speaker's language, the translation line in the target language).
///
/// **Why a `UILabel` and not a SwiftUI modifier.** There is no per-line
/// pronunciation-language API in SwiftUI: `Text` has no `accessibilityLanguage(_:)`
/// member, and the string `accessibilityLanguage` does not occur anywhere in the iOS 27.2
/// `SwiftUI.swiftinterface`; `AttributeScopes.AccessibilityAttributes` has no language
/// attribute either (only punctuation, pitch, spell-out, IPA and announcement priority).
/// The platform mechanism is UIKit's `NSAttributedString.Key.accessibilitySpeechLanguage`
/// (`UIAccessibilitySpeechAttributeLanguage`, iOS 7+), which VoiceOver honours on an
/// accessibility attributed label. So the line is drawn by a `UILabel` that carries that
/// attribute and reproduces exactly the font, weight, tracking and colour the SwiftUI
/// `Text` had.
struct PronouncedText: UIViewRepresentable {
    let text: String
    /// BCP-47 tag, e.g. `hu-HU` / `de-DE`.
    let language: String
    let fontSize: CGFloat
    var weight: UIFont.Weight = .regular
    /// SwiftUI `.tracking(_:)` equivalent, in points.
    var tracking: CGFloat = 0
    let color: Color

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.backgroundColor = .clear
        label.isAccessibilityElement = true
        // Text-like sizing: yield width to the parent and grow in height instead.
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let attributed = attributed()
        label.attributedText = attributed
        // VoiceOver reads this, not `text`, so the speech language survives the hop.
        label.accessibilityAttributedLabel = attributed
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let maxWidth = proposal.width ?? .greatestFiniteMagnitude
        let fitted = uiView.sizeThatFits(
            CGSize(width: maxWidth, height: .greatestFiniteMagnitude)
        )
        // Never claim more width than offered: the label sits next to other views
        // (e.g. the partial-caret) and must stay text-sized when it is short.
        return CGSize(width: min(fitted.width, maxWidth), height: fitted.height)
    }

    private func attributed() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: weight),
            .foregroundColor: UIColor(color),
            .kern: tracking,
            .paragraphStyle: paragraph,
            // The pronunciation language: the whole reason this view exists.
            .accessibilitySpeechLanguage: language,
        ]
        return NSAttributedString(string: text, attributes: attributes)
    }
}
