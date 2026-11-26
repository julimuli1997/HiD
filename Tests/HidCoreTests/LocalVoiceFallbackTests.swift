import XCTest
@testable import HidCore

/// Delta 3 of `docs/SPEECH-V1-LOCAL-DELTA.md`: there is no broker TTS any more
/// (`/v1/synthesize` answers `422 tts.voice_unavailable`), so a missing exact-locale voice must
/// end as **text plus local instructions** — never as a failed turn, never as a cloud voice,
/// never as a wrong-language voice (audit `t_73f156fd` QCD-105).
final class LocalVoiceFallbackTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // HidCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repo root

    private func source(_ relative: String) throws -> String {
        let text = try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
        // Comments discuss the things that must not ship; only code counts.
        return text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    // MARK: the turn stays a complete result

    func testMissingVoiceKeepsTheTranslationAndIsNotAFailedTurn() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")

        let effects = h.send(.voiceUnavailable(turnID: id))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .audioUnavailable, "F2: the text is the result, only audio is missing")
        XCTAssertNil(turn.failure, "a missing voice is not a translation failure")
        XCTAssertEqual(turn.targetText, "Guten Tag!", "the translation stays on screen, selectable")
        XCTAssertEqual(turn.audio, .unavailable)
        XCTAssertEqual(turn.audioUnavailableCause, .noLocalVoice)
        XCTAssertNil(turn.footer, "the card carries the local-voice instruction, not 'Audio unavailable'")
        XCTAssertEqual(h.state.playback, .idle)
        XCTAssertTrue(
            effects.contains {
                if case .diagnostic(let event) = $0 {
                    return event.name == .playbackUnavailable && event.value(.disposition) == "no_local_voice"
                }
                return false
            },
            "the outcome is recorded once, content-free"
        )
    }

    func testMissingVoiceIsIgnoredForATurnThatHasNotFinished() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó"))

        let effects = h.send(.voiceUnavailable(turnID: id))

        XCTAssertEqual(effects, [])
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .listening)
    }

    /// A replay after the voice report must not open a second audio path.
    func testTheUnavailableTurnIsNotReplayableAnyMore() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.voiceUnavailable(turnID: id))

        let effects = h.send(.playTapped(id))

        XCTAssertEqual(effects, [], "the play control is disabled: no broker call, no substitution")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).audio, .unavailable)
    }

    // MARK: the instruction copy

    func testTheInstructionNamesSettingsAndTheTargetLanguageInEveryChrome() {
        for language in UILanguage.allCases {
            for target in Language.allCases {
                let text = CopyDeck.noVoiceInstructions(target: target, language: language).text
                XCTAssertFalse(text.isEmpty, "\(language.rawValue) has no local-voice instruction")
                XCTAssertTrue(text.contains(target.endonym),
                              "the instruction must name \(target.endonym), never another language")
            }
        }
        XCTAssertTrue(CopyDeck.noVoiceInstructions(target: .german, language: .english).text
            .contains("Settings → Accessibility → Spoken Content → Voices"))
        XCTAssertTrue(CopyDeck.noVoiceInstructions(target: .german, language: .german).text
            .contains("Einstellungen → Bedienungshilfen → Gesprochene Inhalte → Stimmen"))
        XCTAssertTrue(CopyDeck.noVoiceInstructions(target: .german, language: .hungarian).text
            .contains("Beállítások → Kisegítő lehetőségek → Felolvasott tartalom → Hangok"))
    }

    func testTheInstructionNeverPointsAtAServerOrACloudVoice() {
        for language in UILanguage.allCases {
            let text = CopyDeck.noVoiceInstructions(target: .hungarian, language: language).text
            for banned in ["Server", "server", "cloud", "Cloud", "Azure", "online", "Online", "stream"] {
                XCTAssertFalse(text.contains(banned),
                               "local-voice copy must not point anywhere else (\(banned)): \(text)")
            }
        }
    }

    func testTheListeningLineSaysTheTranscriptArrivesWhenYouStop() {
        for language in UILanguage.allCases {
            XCTAssertFalse(CopyDeck.listeningWithoutTranscript(language: language).text.isEmpty)
        }
        XCTAssertTrue(CopyDeck.listeningWithoutTranscript(language: .english).text.contains("when you stop"))
        XCTAssertTrue(CopyDeck.listeningWithoutTranscript(language: .hungarian).text.contains("megállításkor"))
        XCTAssertTrue(CopyDeck.listeningWithoutTranscript(language: .german).text.contains("stoppen"))
    }

    // MARK: the client can no longer reach a cloud voice

    func testThePlaybackPathHasNoBrokerSynthesisFallback() throws {
        let playback = try source("Sources/HidApp/Playback.swift")
        XCTAssertFalse(playback.contains("broker.synthesize"), "the local pipeline has no broker TTS")
        XCTAssertFalse(playback.contains("synthesize("), "playback must not call any synthesis endpoint")
        XCTAssertFalse(playback.contains("fallbackAudio"), "no second audio source may exist")
        XCTAssertFalse(playback.contains("prepareCloud"), "no cloud preparation path may exist")
        XCTAssertTrue(playback.contains("noVoiceForLocale"), "a missing exact voice is reported, not substituted")
        XCTAssertTrue(playback.contains("exactVoice(for:"), "TV-14: near-miss locales stay refused")

        let broker = try source("Sources/HidApp/BrokerSession.swift")
        XCTAssertFalse(broker.contains("func synthesize"), "/v1/synthesize is a 422 in the local pipeline")
        XCTAssertFalse(broker.contains("synthesizeURL"), "the client must not even build the URL")

        let model = try source("Sources/HidApp/AppModel.swift")
        XCTAssertTrue(model.contains(".voiceUnavailable(turnID:"),
                      "the app routes a missing voice to its own action, not to a generic audio failure")
    }

    func testTheCoreHasNoCloudPlayPath() throws {
        let surfaces = try source("Sources/HidCore/Surfaces.swift")
        XCTAssertFalse(surfaces.contains("cloudPlayEligible"), "T02a is gone: no cloud play control")
        let actions = try source("Sources/HidCore/Actions.swift")
        XCTAssertFalse(actions.contains("requestCloudSpeech"), "no effect may ask for cloud audio")
        XCTAssertFalse(actions.contains("cloudPlayTapped"), "no action may ask for cloud audio")
        let machine = try source("Sources/HidCore/ConversationMachine.swift")
        XCTAssertFalse(machine.contains("cloudPlaybackTurnID"), "no parallel cloud playback state")
        XCTAssertTrue(machine.contains("private func voiceUnavailable"), "F2 keeps the local path")
    }

    func testTheCaptureLayerReportsOnlyFramesTheGateReleased() throws {
        let capture = try source("Sources/HidApp/AudioCapture.swift")
        XCTAssertTrue(capture.contains("onVoicedFrame"),
                      "the client's own VAD truth has to reach the machine")
        XCTAssertTrue(capture.contains(".opened"), "the opening frame counts")
        XCTAssertTrue(capture.contains(".sending"), "frames uploaded while open count")
    }

    func testTheCardShowsListeningStateAndTheLocalVoiceInstructions() throws {
        let view = try source("Sources/HidApp/ConversationView.swift")
        XCTAssertTrue(view.contains("listeningHint"), "a partial-free turn shows its listening state")
        XCTAssertTrue(view.contains("noVoiceHint"), "the card renders the local-voice instruction")
        XCTAssertTrue(view.contains("hasSourceText"), "the text line keys off text, not off content")
    }
}
