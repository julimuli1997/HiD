import Foundation

/// One resolved string.
///
/// `speechLocale` is set on the two halves of a paired (Hungarian/German) surface so the view can
/// hand the line to `PronouncedText` with `NSAttributedString.Key.accessibilitySpeechLanguage` —
/// the mechanism the base spec calls `accessibilityLanguage` (delta §9.1 correction).
///
/// `isProvisional` marks the one documented class of shipping candidate that is not native-reviewed
/// yet (delta §10.3). No behaviour depends on it.
public struct CopyEntry: Sendable, Equatable {
    public let text: String
    public let isProvisional: Bool
    public let gap: SpecGapID?
    public let speechLocale: String?

    public init(
        text: String,
        isProvisional: Bool = false,
        gap: SpecGapID? = nil,
        speechLocale: String? = nil
    ) {
        self.text = text
        self.isProvisional = isProvisional
        self.gap = gap
        self.speechLocale = speechLocale
    }

    /// True for one half of a paired surface, which always carries its own speech locale.
    public var isPairedElement: Bool { speechLocale != nil }
}

/// The copy deck, resolved from `CopyDeckTable` — which `tools/generate_copy_deck.py` derives from
/// the two normative documents in this tree (`docs/translation-ux-spec.md` v1.1.1 §17 and
/// `docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md` §10).
///
/// The deck is **closed**: nothing outside it may be rendered. A key that is not in the table
/// resolves to its own key name with `isProvisional = true`, so a missing row fails a test instead
/// of shipping a blank label.
public enum CopyDeck {

    public static func resolve(_ key: CopyKey) -> CopyEntry {
        if let text = CopyDeckTable.english[key.rawValue] {
            return CopyEntry(text: text)
        }
        // A paired key written with its language suffix (`…paired.hu`) still resolves.
        if let element = pairedElement(forSuffixedKey: key.rawValue) {
            return element
        }
        return CopyEntry(text: key.rawValue, isProvisional: true, gap: nil)
    }

    /// Chrome is English (base §17, delta §10). The parameter is accepted because callers still
    /// pass the chrome language they are rendering; it only changes the *paired* elements, which
    /// are addressed through `resolve(_ set: PairedSet, language:)`.
    public static func resolve(_ key: CopyKey, language: UILanguage) -> CopyEntry {
        if let element = pairedElement(forSuffixedKey: key.rawValue) {
            return element
        }
        _ = language
        return resolve(key)
    }

    /// One half of a paired surface. `language` must be Hungarian or German; English is not a
    /// paired language and falls back to Hungarian so a caller cannot render an empty block.
    public static func resolve(_ set: PairedSet, language: UILanguage) -> CopyEntry {
        guard let pair = CopyDeckTable.paired[set.rawValue] else {
            return CopyEntry(text: set.rawValue, isProvisional: true)
        }
        switch language {
        case .german:
            return CopyEntry(text: pair.de, speechLocale: "de-DE")
        case .hungarian, .english:
            return CopyEntry(text: pair.hu, speechLocale: "hu-HU")
        }
    }

    /// True when the set exists in the generated table.
    public static func hasPaired(_ set: PairedSet) -> Bool {
        CopyDeckTable.paired[set.rawValue] != nil
    }

    // MARK: local-pipeline copy (SPEECH-V1-LOCAL-DELTA §2 and §4)
    //
    // Deliberately **not** `CopyKey` cases: `CopyKey` is the closed §17 set, and neither string
    // exists there because both states only arise once the engines are local (there is no partial
    // before Stop, and there is no broker voice to fall back to). The B1–B6/G registry is
    // deliberately left untouched.

    /// §Delta 1: with a partial-free ASR stage the source line stays empty until Stop. The card
    /// says so instead of standing blank, and it never invents placeholder text.
    public static func listeningWithoutTranscript(language: UILanguage) -> CopyEntry {
        let text: String
        switch language {
        case .english: text = "Listening… the transcript appears when you stop."
        case .hungarian: text = "Hallgatom… a leirat megállításkor jelenik meg."
        case .german: text = "Ich höre zu… der Text erscheint, wenn Sie stoppen."
        }
        return CopyEntry(text: text, isProvisional: true)
    }

    /// §Delta 3: no installed voice matches the target locale exactly. The language is named by
    /// its endonym (D9: never translated) and the one place a voice can be added is named in the
    /// chrome language. Never a server, never a cloud voice.
    public static func noVoiceInstructions(target: Language, language: UILanguage) -> CopyEntry {
        let text: String
        switch language {
        case .english:
            text = "No \(target.endonym) voice on this iPhone — add one in "
                + "Settings → Accessibility → Spoken Content → Voices."
        case .hungarian:
            text = "Nincs \(target.endonym) hang ezen az iPhone-on — adja hozzá: "
                + "Beállítások → Kisegítő lehetőségek → Felolvasott tartalom → Hangok."
        case .german:
            text = "Keine \(target.endonym)-Stimme auf diesem iPhone — hinzufügen unter "
                + "Einstellungen → Bedienungshilfen → Gesprochene Inhalte → Stimmen."
        }
        return CopyEntry(text: text, isProvisional: true)
    }

    /// `card.noVoice`, `a11y.value.unavailable.reason`,
    /// `a11y.dock.summary.disabled` and `dock.caption.overflow` carry positional placeholders.
    /// `String(format:)` is the only formatter used, so the deck's `%@` and `%1$@` stay as issued.
    public static func format(_ key: CopyKey, _ arguments: CVarArg...) -> String {
        String(format: resolve(key).text, arguments: arguments)
    }

    private static func pairedElement(forSuffixedKey raw: String) -> CopyEntry? {
        for suffix in [".hu", ".de"] where raw.hasSuffix(suffix) {
            let base = String(raw.dropLast(suffix.count))
            guard let pair = CopyDeckTable.paired[base] else { return nil }
            return CopyEntry(
                text: suffix == ".de" ? pair.de : pair.hu,
                speechLocale: suffix == ".de" ? "de-DE" : "hu-HU"
            )
        }
        return nil
    }
}
