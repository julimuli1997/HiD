import Foundation

/// One resolved string. `isProvisional` is the only thing standing between the app and
/// shipping invented product copy: a provisional entry always names the gap it belongs to,
/// and `CopyDeckTests` fails if the mark is missing.
public struct CopyEntry: Sendable, Equatable {
    public let text: String
    public let isProvisional: Bool
    public let gap: SpecGapID?
    /// §11.4 and the empty-state caption are printed in Hungarian *and* German for every
    /// chrome language — they are read by both people on purpose (D10).
    public let isBilingual: Bool

    public init(text: String, isProvisional: Bool = false, gap: SpecGapID? = nil, isBilingual: Bool = false) {
        self.text = text
        self.isProvisional = isProvisional
        self.gap = gap
        self.isBilingual = isBilingual
    }
}

/// The spec §17 copy deck, transcribed unchanged. Chrome is single-language (D10); the
/// endonyms `Magyar` / `Deutsch` never translate (D9).
///
/// Keys the spec does not define are **not** invented here silently: they carry
/// `isProvisional: true` and the `SpecGapID` that must close them, and their strings are
/// flagged in `docs/SPEC-GAPS.md` as pending design v1.1 (`t_4f7272c5`).
public enum CopyDeck {

    public static func resolve(_ key: CopyKey, language: UILanguage) -> CopyEntry {
        switch key {
        // MARK: §17.1 dock, cards and status

        case .dockSpeakerA:
            return CopyEntry(text: "Magyar")
        case .dockSpeakerB:
            return CopyEntry(text: "Deutsch")
        case .dockStop:
            return CopyEntry(text: "Stop")
        case .dockListening:
            return CopyEntry(text: pick(language, en: "Listening", hu: "Hallgatom", de: "Ich höre zu"))
        case .dockPlaying:
            return CopyEntry(text: pick(
                language,
                en: "Playing translation",
                hu: "Fordítás lejátszása",
                de: "Übersetzung wird abgespielt"
            ))
        case .dockMicOffDuringPlayback:
            return CopyEntry(text: pick(
                language,
                en: "Microphone off while audio plays",
                hu: "A mikrofon lejátszás közben ki van kapcsolva",
                de: "Mikrofon während der Wiedergabe aus"
            ))
        case .dockTypeInstead:
            return CopyEntry(text: pick(language, en: "Type instead", hu: "Inkább gépelés", de: "Stattdessen tippen"))
        case .cardTranslating:
            return CopyEntry(text: pick(language, en: "Translating…", hu: "Fordítás…", de: "Wird übersetzt…"))
        case .cardStillTranslating:
            return CopyEntry(text: pick(language, en: "Still translating…", hu: "Még fordít…", de: "Wird noch übersetzt…"))
        case .cardSlowBody:
            return CopyEntry(text: pick(
                language,
                en: "This is taking longer than usual. The connection may be slow — there is no time estimate.",
                hu: "A szokásosnál tovább tart. A kapcsolat lassú lehet — nincs időbecslés.",
                de: "Das dauert länger als üblich. Die Verbindung ist vielleicht langsam — es gibt keine Zeitschätzung."
            ))
        case .cardCancel:
            return CopyEntry(text: pick(language, en: "Cancel", hu: "Mégse", de: "Abbrechen"))
        case .cardRetry:
            return CopyEntry(text: pick(language, en: "Retry", hu: "Újra", de: "Erneut versuchen"))
        case .cardRetryAudio:
            return CopyEntry(text: pick(language, en: "Retry audio", hu: "Hang újra", de: "Audio erneut"))
        case .cardAudioUnavailable:
            return CopyEntry(text: pick(
                language,
                en: "Audio unavailable · text only",
                hu: "Hang nem elérhető · csak szöveg",
                de: "Audio nicht verfügbar · nur Text"
            ))
        case .cardNoVoice:
            return CopyEntry(text: pick(
                language,
                en: "No voice for German on this iPhone",
                hu: "Nincs német hang ezen az iPhone-on",
                de: "Keine deutsche Stimme auf diesem iPhone"
            ))
        case .cardFailed:
            return CopyEntry(text: pick(
                language,
                en: "Translation failed",
                hu: "A fordítás nem sikerült",
                de: "Übersetzung fehlgeschlagen"
            ))
        case .cardNotTranslated:
            return CopyEntry(text: pick(language, en: "Not translated", hu: "Nincs lefordítva", de: "Nicht übersetzt"))
        case .cardTurnEndedLeft:
            return CopyEntry(text: pick(
                language,
                en: "Turn ended when you left the app",
                hu: "A kör akkor ért véget, amikor elhagyta az appot",
                de: "Der Beitrag endete, als Sie die App verließen"
            ))
        case .cardTurnEndedInterruption:
            return CopyEntry(text: pick(
                language,
                en: "Turn ended by an interruption",
                hu: "A kört egy megszakítás zárta le",
                de: "Der Beitrag wurde unterbrochen"
            ))
        case .cardStoppedAtOneMinute:
            return CopyEntry(text: pick(
                language,
                en: "Stopped at 1:00",
                hu: "1:00-nál leállítva",
                de: "Bei 1:00 gestoppt"
            ))
        case .cardListeningPrompt:
            return CopyEntry(text: pick(
                language,
                en: "Listening… speak now",
                hu: "Hallgatom… beszéljen",
                de: "Ich höre zu… sprechen Sie"
            ))

        // MARK: §17.2 reasons

        case .errorNoConnection:
            return CopyEntry(text: pick(language, en: "No connection", hu: "Nincs kapcsolat", de: "Keine Verbindung"))
        case .errorServiceUnavailable:
            return CopyEntry(text: pick(
                language,
                en: "Service unavailable",
                hu: "A szolgáltatás nem elérhető",
                de: "Dienst nicht verfügbar"
            ))
        case .errorTimeout:
            return CopyEntry(text: pick(
                language,
                en: "Service took too long",
                hu: "A szolgáltatás túl sokáig tartott",
                de: "Dienst hat zu lange gebraucht"
            ))
        case .errorCouldNotProcess:
            return CopyEntry(text: pick(
                language,
                en: "Couldn't process this recording",
                hu: "Ezt a felvételt nem sikerült feldolgozni",
                de: "Diese Aufnahme konnte nicht verarbeitet werden"
            ))

        // MARK: §11.4 — always bilingual

        case .clearConfirmationBody:
            return CopyEntry(
                text: "Minden beszélgetés törlődik erről a telefonról. Ez nem vonható vissza.\n"
                    + "Alle Übersetzungen werden von diesem Telefon gelöscht. Das kann nicht rückgängig gemacht werden.",
                isBilingual: true
            )

        // MARK: spec gaps — PROVISIONAL, do not ship as final copy

        case .cardCancelledByUser:
            // B1: §17 has no string for a translation the user cancelled, and §4.5 permits
            // only the three service reasons. This is the minimum neutral rendering; the
            // designer decides the final wording in spec v1.1.
            return CopyEntry(
                text: pick(
                    language,
                    en: "Not translated · Cancelled",
                    hu: "Nincs lefordítva · Megszakítva",
                    de: "Nicht übersetzt · Abgebrochen"
                ),
                isProvisional: true,
                gap: .b1CancelledTranslationCopy
            )
        case .cardNothingHeard:
            // B6: §4.5/§15-T10 define only `< 300 ms → F4`; stopping after the silence hint
            // is undefined. Provisional: keep the card and say nothing was heard.
            return CopyEntry(
                text: pick(language, en: "Nothing heard", hu: "Nem hallottam semmit", de: "Nichts gehört"),
                isProvisional: true,
                gap: .b6StopWithoutWords
            )
        }
    }

    // MARK: local-pipeline copy (SPEECH-V1-LOCAL-DELTA §2 and §4)
    //
    // Deliberately **not** `CopyKey` cases: `CopyKey` is the closed §17 set, and neither string
    // exists there because both states only arise once the engines are local (there is no
    // partial before Stop, and there is no broker voice to fall back to). The app lane owns
    // this copy (`t_2c30250d`); the B1–B6/G registry is deliberately left untouched.

    /// §Delta 1: with a partial-free ASR stage the source line stays empty until Stop. The card
    /// says so instead of standing blank, and it never invents placeholder text.
    public static func listeningWithoutTranscript(language: UILanguage) -> CopyEntry {
        CopyEntry(
            text: pick(
                language,
                en: "Listening… the transcript appears when you stop.",
                hu: "Hallgatom… a leirat megállításkor jelenik meg.",
                de: "Ich höre zu… der Text erscheint, wenn Sie stoppen."
            ),
            isProvisional: true
        )
    }

    /// §Delta 3: no installed voice matches the target locale exactly. The language is named by
    /// its endonym (D9: never translated) and the one place a voice can be added is named in the
    /// chrome language. Never a server, never a cloud voice.
    public static func noVoiceInstructions(target: Language, language: UILanguage) -> CopyEntry {
        CopyEntry(
            text: pick(
                language,
                en: "No \(target.endonym) voice on this iPhone — add one in "
                    + "Settings → Accessibility → Spoken Content → Voices.",
                hu: "Nincs \(target.endonym) hang ezen az iPhone-on — adja hozzá: "
                    + "Beállítások → Kisegítő lehetőségek → Felolvasott tartalom → Hangok.",
                de: "Keine \(target.endonym)-Stimme auf diesem iPhone — hinzufügen unter "
                    + "Einstellungen → Bedienungshilfen → Gesprochene Inhalte → Stimmen."
            ),
            isProvisional: true
        )
    }

    private static func pick(_ language: UILanguage, en: String, hu: String, de: String) -> String {
        switch language {
        case .english: en
        case .hungarian: hu
        case .german: de
        }
    }
}
