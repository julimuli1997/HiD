import Foundation

/// The two languages the product supports. Fixed pair, no catalogue, no detection
/// (spec §2.1 D2; ADR §4 rule 2).
public enum Language: String, Sendable, Codable, CaseIterable, Hashable {
    case hungarian = "hu-HU"
    case german = "de-DE"

    /// BCP-47 locale used for ASR, TTS and the per-line VoiceOver pronunciation language
    /// (`NSAttributedString.Key.accessibilitySpeechLanguage` in the app layer).
    public var locale: String { rawValue }

    /// Short code used by the offline engines (whisper.cpp, ML Kit) and by the wire
    /// `direction` enum ("hu-de" / "de-hu").
    public var shortCode: String {
        switch self {
        case .hungarian: "hu"
        case .german: "de"
        }
    }

    /// Endonym — never translated, never localised (spec §2.1 D9).
    public var endonym: String {
        switch self {
        case .hungarian: "Magyar"
        case .german: "Deutsch"
        }
    }

    /// English name, used only inside generated accessibility sentences.
    public var englishName: String {
        switch self {
        case .hungarian: "Hungarian"
        case .german: "German"
        }
    }

    public var other: Language {
        switch self {
        case .hungarian: .german
        case .german: .hungarian
        }
    }

    /// Uppercase language tag for the card header / target panel (spec §6.1).
    public var tag: String { endonym.uppercased() }
}

/// Speaker A is the Hungarian speaker, speaker B the German speaker (spec §2.1 D2).
/// Which language a person speaks is decided by *which button they tapped*, never by
/// inspecting the audio.
public enum Speaker: String, Sendable, Codable, CaseIterable, Hashable {
    case a, b

    public var letter: String {
        switch self {
        case .a: "A"
        case .b: "B"
        }
    }

    /// The language this speaker talks in.
    public var language: Language {
        switch self {
        case .a: .hungarian
        case .b: .german
        }
    }
}

/// A turn's locked translation pair. Created when the speaker taps their language and
/// never re-derived afterwards (spec §15 T11 / ADR §4 rule 2: a wrong pick means
/// cancel + new turn, not a re-route).
public struct Direction: Sendable, Hashable, Codable {
    public let speaker: Speaker

    public init(speaker: Speaker) {
        self.speaker = speaker
    }

    public var source: Language { speaker.language }
    public var target: Language { speaker.language.other }

    /// Wire enum from `speech-v1.events.json` (`$defs/direction`).
    public var wireCode: String { "\(source.shortCode)-\(target.shortCode)" }

    public var sourceLocale: String { source.locale }
    public var targetLocale: String { target.locale }
    public var targetLocaleShort: String { target.shortCode }

    /// Spec §6.1 "Direction line": `MAGYAR → DEUTSCH`.
    public var headerLine: String { "\(source.tag) → \(target.tag)" }

    /// Spec §12.1 item 1 — the card header read as one element.
    public var accessibilitySentence: String {
        "Speaker \(speaker.letter), \(source.englishName), translated to \(target.englishName)"
    }

    /// Spec §6.1 "Language tag" on the target panel.
    public var targetLanguageTag: String { target.tag }

    /// Spec §6.4 / §17.1 `card.playTarget`.
    public var playAccessibilityLabel: String { "Play \(target.englishName) translation" }

    /// The sentence the target panel is announced with (§12.1 item 3).
    public var targetPanelAccessibilityLabel: String { "\(target.englishName) translation" }

    public init?(wireCode: String) {
        switch wireCode {
        case "hu-de": self.init(speaker: .a)
        case "de-hu": self.init(speaker: .b)
        default: return nil
        }
    }
}
