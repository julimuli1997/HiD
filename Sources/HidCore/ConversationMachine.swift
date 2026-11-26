import Foundation

/// The single owner of turn state (client adapter "Platform baseline": one actor owns
/// turn state). The reducer is pure: `(state, action) -> effects`, so every transition in
/// spec §15 is reproducible in a test with no UI, no audio and no network.
///
/// Actions for a phase that is not in progress return no effects — that is the fence that
/// makes a late provider callback harmless (ADR §4 rule 6, §9.4).
public struct ConversationMachine: Sendable {
    public let env: HidRuntimeEnvironment

    public init(env: HidRuntimeEnvironment = HidRuntimeEnvironment()) {
        self.env = env
    }

    public func reduce(_ state: inout AppState, _ action: Action) -> [Effect] {
        switch action {
        case .tapTalk(let speaker):
            return tapTalk(&state, speaker: speaker)
        case .micPermissionChanged(let permission):
            return micPermissionChanged(&state, permission)
        case .rationaleDismissed:
            state.pendingSpeaker = nil
            return []
        case .partial(let text):
            return partial(&state, text)
        case .captureVoiced(let frames):
            return captureVoiced(&state, frames: frames)
        case .stopTapped:
            return stopTapped(&state)
        case .vadEnded:
            return stopTapped(&state, endReason: .vad)
        case .asrFinal(let turnID, let text):
            return asrFinal(&state, turnID: turnID, text: text)
        case .translationSucceeded(let turnID, let text):
            return translationSucceeded(&state, turnID: turnID, text: text)
        case .translationFailed(let turnID, let failure):
            return translationFailed(&state, turnID: turnID, failure: failure)
        case .cancelTranslation(let turnID):
            return translationCancelledByUser(&state, turnID: turnID)
        case .retryTranslation(let turnID):
            return retryTranslation(&state, turnID: turnID)
        case .tick(let now):
            return tick(&state, now: now)
        case .setAutoplay(let enabled):
            state.autoplay = enabled
            return []
        case .setUILanguage(let language):
            state.uiLanguage = language
            return []
        case .setConsent(let consent):
            state.consent = consent
            return []
        case .playTapped(let turnID):
            return playTapped(&state, turnID: turnID)
        case .pauseTapped:
            return pausePlayback(&state)
        case .playbackFinished(let turnID):
            return playbackFinished(&state, turnID: turnID)
        case .audioPrepared(let turnID):
            return audioPrepared(&state, turnID: turnID)
        case .audioUnavailable(let turnID):
            return audioUnavailable(&state, turnID: turnID)
        case .voiceUnavailable(let turnID):
            return voiceUnavailable(&state, turnID: turnID)
        case .clearConfirmed:
            return clear(&state)
        case .backgrounded:
            return sceneLeft(&state, reason: .background)
        case .interrupted(let reason):
            return sceneLeft(&state, reason: reason)
        case .foregrounded:
            // §9.3: the dock always comes back idle; no capture session is ever restored.
            return []
        case .reachabilityChanged(let status):
            return reachability(&state, status)
        case .pairAvailabilityChanged(let value):
            state.pair = value
            return [.diagnostic(DiagnosticEvent(name: .pairAvailabilityChange, [.pair: value.rawValue]))]
                + availabilityEffects(&state)
        case .packsChanged(let value):
            state.packs = value
            return [.diagnostic(DiagnosticEvent(name: .packsChange, [.packs: value.rawValue]))]
                + availabilityEffects(&state)
        case .toastExpired:
            state.toast = nil
            state.toastDeadline = nil
            return []
        }
    }

    // MARK: - Turn start (§7, §15 T1–T3)

    private func tapTalk(_ state: inout AppState, speaker: Speaker) -> [Effect] {
        // D6: capture and playback never overlap; while audio plays the buttons are absent.
        if state.playback.isActive { return [] }
        // ADR §4 rule 7 / client adapter §2: no new capture within 250 ms of output.
        if let endedAt = state.lastPlaybackEndedAt,
           state.now.timeIntervalSince(endedAt) * 1_000 < Double(env.timings.playbackGuardMS) {
            return []
        }
        // ADR §4 rule 1: one active turn per connection.
        if state.activeTurnID != nil { return [] }
        // §8.1: speech is online-only; the dock is already disabled, this is the guard.
        if state.network == .offline && !state.offlinePairAvailable { return [] }
        // §8.7: pair unavailable disables the dock until a positive re-check.
        if state.pair == .unavailable { return [] }
        // §7.3: denied/restricted never captures; the banner explains why.
        if state.mic == .denied || state.mic == .restricted { return [] }
        // ADR §8: without consent the broker is never called. G1 records that the spec has
        // no surface for the ADR's "Don't send" choice.
        if state.consent == .declined { return [gap(&state, .g1LocalModeConsentSurface)] }

        // §7.1 T2: first use asks for the rationale *before* the system prompt.
        if state.mic == .undetermined {
            state.pendingSpeaker = speaker
            return [.presentRationale]
        }

        return openTurn(&state, speaker: speaker)
    }

    private func openTurn(_ state: inout AppState, speaker: Speaker) -> [Effect] {
        let direction = Direction(speaker: speaker)
        let turn = Turn(direction: direction, startedAt: state.now)
        state.turns.append(turn)
        state.activeTurnID = turn.id
        state.pendingSpeaker = nil
        return [
            .openCapture(turnID: turn.id, direction: direction),
            .sendStart(turnID: turn.id, direction: direction),
            .announce("Listening, \(direction.source.englishName)"),
            .diagnostic(DiagnosticEvent(
                name: .turnStart,
                turnID: turn.id,
                [.direction: direction.wireCode, .phase: "listening"]
            ))
        ]
    }

    private func micPermissionChanged(_ state: inout AppState, _ permission: MicPermission) -> [Effect] {
        let previous = state.mic
        state.mic = permission
        var effects: [Effect] = [
            .diagnostic(DiagnosticEvent(name: .permissionChange, [.permission: permission.rawValue]))
        ]

        switch permission {
        case .granted:
            if previous == .denied || previous == .restricted {
                // §7.4: returning from Settings re-enables the dock and confirms once.
                effects.append(.announce("Microphone is ready"))
            }
            if let speaker = state.pendingSpeaker {
                effects.append(contentsOf: openTurn(&state, speaker: speaker))
            }
        case .denied, .restricted:
            state.pendingSpeaker = nil
            // A revoke mid-turn cannot continue capturing: end it as incomplete (§9.2).
            if let id = state.activeTurnID, let turn = state.turn(id), turn.phase.isCapturing {
                finishIncomplete(&state, turnID: id, reason: .interruption, cancel: .user, &effects)
            }
        case .undetermined:
            state.pendingSpeaker = nil
        }
        effects.append(contentsOf: availabilityEffects(&state))
        return effects
    }

    // MARK: - Capture (§4.2, D3)

    private func partial(_ state: inout AppState, _ text: String) -> [Effect] {
        guard let id = state.activeTurnID,
              let index = state.turns.firstIndex(where: { $0.id == id }),
              state.turns[index].phase.isCapturing
        else { return [] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard state.turns[index].sourceText != text else { return [] }

        state.turns[index].applyPartial(text)
        // No translation effect is produced here by construction: a partial is never
        // translated (D3, ADR §4 rule 3). Only a byte count is logged, never the text.
        return [.diagnostic(DiagnosticEvent(
            name: .asrPartial,
            turnID: id,
            [.byteCount: text.utf8.count, .disposition: "provisional"]
        ))]
    }

    /// Client-owned truth for a partial-free ASR stage (SPEECH-V1-LOCAL-DELTA §2).
    ///
    /// The capture layer reports only frames its own `VADGate` released for upload, so a count
    /// above zero means the ≥3-of-5-frame (60 ms) open rule was satisfied and audio was really
    /// sent. Nothing here writes `sourceText`: a frame count is never a transcript, and the
    /// turn's text still comes from the broker's `asr.final` alone.
    private func captureVoiced(_ state: inout AppState, frames: Int) -> [Effect] {
        guard frames > 0 else { return [] }
        guard let id = state.activeTurnID,
              let index = state.turns.firstIndex(where: { $0.id == id }),
              state.turns[index].phase.isCapturing
        else { return [] }

        let hadContent = state.turns[index].hasContent
        state.turns[index].recordVoicedFrames(frames)
        guard state.turns[index].hasContent else { return [] }

        // §4.6: the hint is an invitation for a turn with nothing in it. Like the first
        // partial, the first released frame ends it.
        let wasHinted = state.turns[index].silenceHintVisible
        state.turns[index].setSilenceHint(false)
        guard !hadContent else { return [] }

        return [
            .diagnostic(DiagnosticEvent(
                name: .captureVoiced,
                turnID: id,
                [.count: state.turns[index].capturedVoicedFrames,
                 .disposition: wasHinted ? "voiced_after_hint" : "voiced"]
            ))
        ]
    }

    // MARK: - Stop (§4.3, §15 T6–T10)

    private func stopTapped(_ state: inout AppState, endReason: EndReason = .stop) -> [Effect] {
        guard let id = state.activeTurnID,
              let index = state.turns.firstIndex(where: { $0.id == id }),
              state.turns[index].phase.isCapturing
        else { return [] }

        let elapsedMS = Int(state.now.timeIntervalSince(state.turns[index].startedAt) * 1_000)
        let silenceHintShown = state.turns[index].silenceHintVisible
        let hasContent = state.turns[index].hasContent
        state.activeTurnID = nil

        var effects: [Effect] = [.closeCapture]

        // T10: a tap with no words and no time is not a turn at all — no card, no toast.
        if !hasContent && (elapsedMS < env.timings.minTurnMS || !silenceHintShown) {
            state.turns.remove(at: index)
            state.retiredTurnIDs.append(id)
            effects.append(.sendCancel(turnID: id, reason: .user))
            effects.append(.diagnostic(DiagnosticEvent(
                name: .turnStop, turnID: id, [.disposition: "discarded_f4", .durationMS: elapsedMS]
            )))
            return effects
        }

        // B6: the state users actually reach — hint shown, nothing said, Stop — is not
        // defined by the spec. Take the policy decision and report it as a gap.
        if !hasContent {
            switch env.policy.b6NoWordsStop {
            case .keepCardWithNothingHeard:
                state.turns[index].setPhase(.incomplete)
                state.turns[index].setFooter(.cardNothingHeard)
                effects.append(.sendEnd(turnID: id, reason: endReason))
            case .dropSilently:
                state.turns.remove(at: index)
                state.retiredTurnIDs.append(id)
                effects.append(.sendCancel(turnID: id, reason: .user))
            }
            effects.append(gap(&state, .b6StopWithoutWords))
            effects.append(.diagnostic(DiagnosticEvent(
                name: .turnStop, turnID: id, [.disposition: "no_words", .durationMS: elapsedMS]
            )))
            return effects
        }

        // T8: the 60 s ceiling auto-stops and says so, in one line, once.
        if elapsedMS >= env.timings.maxTurnMS {
            state.turns[index].setStoppedAtCeiling(true)
            state.turns[index].setFooter(.cardStoppedAtOneMinute)
        }
        state.turns[index].freezeSource(nil)
        state.turns[index].setPhase(.translating)
        state.turns[index].setTranslationStartedAt(state.now)
        state.turns[index].setSilenceHint(false)

        effects.append(.sendEnd(turnID: id, reason: endReason))
        effects.append(.diagnostic(DiagnosticEvent(
            name: .turnStop, turnID: id, [.disposition: "stopped", .durationMS: elapsedMS]
        )))
        return effects
    }

    // MARK: - ASR final and translation (§4.4, §4.5)

    private func asrFinal(_ state: inout AppState, turnID: TurnID, text: String) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "asr.final")
        }
        guard state.turns[index].phase.isTranslating || state.turns[index].phase == .finalSource else {
            return staleDrop(&state, turnID: turnID, stage: "asr.final")
        }
        // ADR §4 rule 4: exactly one logical final per stage.
        guard state.turns[index].submittedSourceText == nil else { return [] }

        state.turns[index].freezeSource(text)
        state.turns[index].markSubmitted(text: text)
        state.turns[index].setPhase(.translating)

        var effects: [Effect] = [.diagnostic(DiagnosticEvent(
            name: .asrFinal, turnID: turnID, [.byteCount: text.utf8.count, .disposition: "committed"]
        ))]
        // Cloud mode translates inside the broker stream; typed/local modes translate over
        // REST. Either way the committed final is the only text that is ever translated.
        if state.translationRoute == .client {
            effects.append(.requestTranslation(
                turnID: turnID,
                text: text,
                direction: state.turns[index].direction
            ))
        }
        return effects
    }

    private func translationSucceeded(_ state: inout AppState, turnID: TurnID, text: String) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "mt.final")
        }
        guard state.turns[index].phase.isTranslating else {
            // §9.4: two results for the same turn — first wins, second dropped.
            return []
        }
        let direction = state.turns[index].direction
        state.turns[index].setTargetText(text)
        state.turns[index].setPhase(.done)
        state.turns[index].setFailure(nil)
        state.turns[index].setFooter(nil)

        var effects: [Effect] = [.diagnostic(DiagnosticEvent(
            name: .translationFinal, turnID: turnID, [.byteCount: text.utf8.count]
        ))]
        if state.autoplay {
            state.turns[index].setAudio(.preparing)
            effects.append(.prepareSpeech(turnID: turnID, text: text, locale: direction.targetLocale))
        } else {
            state.turns[index].setAudio(.none)
        }
        effects.append(.announce("\(direction.targetPanelAccessibilityLabel): \(text)"))
        return effects
    }

    private func translationFailed(
        _ state: inout AppState,
        turnID: TurnID,
        failure: TranslationFailure
    ) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "mt.error")
        }
        guard state.turns[index].phase.isTranslating else {
            return staleDrop(&state, turnID: turnID, stage: "mt.error")
        }
        state.turns[index].setPhase(.failed)
        state.turns[index].setFailure(failure)
        state.turns[index].setFooter(failure.footerKey)
        state.turns[index].setAudio(.none)
        state.turns[index].setCancelAffordance(false)
        return [
            .diagnostic(DiagnosticEvent(
                name: .translationFailure,
                turnID: turnID,
                [.code: failure.diagnosticCode, .disposition: "failed"]
            )),
            .announce(failure.announcement)
        ]
    }

    /// T16 / T18: the *user* ended the wait. Never rendered as "Translation failed" —
    /// the copy for this state is spec gap B1.
    private func translationCancelledByUser(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "mt.cancel")
        }
        guard state.turns[index].phase.isTranslating else { return [] }
        state.turns[index].setPhase(.failed)
        state.turns[index].setFailure(.cancelledByUser)
        state.turns[index].setFooter(.cardCancelledByUser)
        state.turns[index].setCancelAffordance(false)
        return [
            .cancelTranslation(turnID: turnID),
            gap(&state, .b1CancelledTranslationCopy),
            .diagnostic(DiagnosticEvent(
                name: .turnCancel, turnID: turnID, [.reason: "user", .disposition: "cancelled"]
            ))
        ]
    }

    /// §8.6: Retry re-sends the **final text**; audio is never re-recorded. Offline it
    /// fails immediately instead of showing a spinner first.
    private func retryTranslation(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }),
              state.turns[index].phase == .failed,
              let text = state.turns[index].submittedSourceText
        else { return [] }

        if state.network == .offline {
            state.turns[index].setFailure(.noConnection)
            state.turns[index].setFooter(.errorNoConnection)
            return []
        }

        let direction = state.turns[index].direction
        state.turns[index].setPhase(.translating)
        state.turns[index].setFailure(nil)
        state.turns[index].setFooter(nil)
        state.turns[index].setTargetText(nil)
        state.turns[index].setCancelAffordance(false)
        return [
            .requestTranslation(turnID: turnID, text: text, direction: direction),
            .diagnostic(DiagnosticEvent(name: .translationRequest, turnID: turnID, [.disposition: "retry"]))
        ]
    }

    // MARK: - Time (§4.6, §4.9)

    private func tick(_ state: inout AppState, now: Date) -> [Effect] {
        state.now = now
        var effects: [Effect] = []

        if let deadline = state.toastDeadline, now >= deadline {
            state.toast = nil
            state.toastDeadline = nil
        }

        // --- the capturing turn: silence hint and the hard ceiling ---
        if let id = state.activeTurnID,
           let index = state.turns.firstIndex(where: { $0.id == id }),
           state.turns[index].phase.isCapturing {
            let elapsed = now.timeIntervalSince(state.turns[index].startedAt) * 1_000

            // §4.6: 3 s with no words is an invitation, not an error.
            if !state.turns[index].hasContent,
               !state.turns[index].silenceHintVisible,
               elapsed >= Double(env.timings.silenceHintMS) {
                state.turns[index].setSilenceHint(true)
            }

            // §4.2 T8: the 60 s ceiling auto-stops the turn and keeps the one-line note.
            if elapsed >= Double(env.timings.maxTurnMS) {
                effects.append(contentsOf: autoStop(&state, turnID: id, index: index, elapsedMS: Int(elapsed)))
            }
        }

        // --- every waiting translation: 4 s / 12 s copy thresholds (no ETA ever) ---
        for index in state.turns.indices where state.turns[index].phase.isTranslating {
            guard let translationStarted = state.turns[index].translationStartedAt else { continue }
            let waiting = now.timeIntervalSince(translationStarted) * 1_000
            if waiting >= Double(env.timings.cancelAvailableMS), !state.turns[index].cancelAffordanceVisible {
                state.turns[index].setCancelAffordance(true)
                state.turns[index].setPhase(.slowTranslating)
            } else if waiting >= Double(env.timings.slowTranslationMS),
                      state.turns[index].phase == .translating {
                state.turns[index].setPhase(.slowTranslating)
            }
        }

        // §6.4: preparing audio may take at most 2 s before the turn falls to F2.
        if case .preparing(let playingID) = state.playback,
           let prepareStarted = state.audioPrepareStartedAt,
           now.timeIntervalSince(prepareStarted) * 1_000 >= Double(env.timings.audioPrepareTimeoutMS) {
            effects.append(contentsOf: audioUnavailable(&state, turnID: playingID))
        }

        return effects
    }

    // MARK: - Playback (§6.3, §6.4, T19–T22)

    private func playTapped(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return []
        }
        let turn = state.turns[index]
        guard turn.phase == .done || turn.phase == .audioUnavailable else { return [] }
        // D6 / ADR §4 rule 7: playback can never start while the mic is open.
        guard state.activeTurnID == nil else { return [] }
        // §6.4 tap cooldown.
        if let lastTap = state.lastPlaybackTapAt,
           state.now.timeIntervalSince(lastTap) * 1_000 < Double(env.timings.replayCooldownMS) {
            return []
        }
        guard state.playback.turnID != turnID else { return [] }
        guard turn.audio != .unavailable else { return [] }

        var effects: [Effect] = []
        // §6.4: starting playback stops any other playback.
        if let other = state.playback.turnID, other != turnID,
           let otherIndex = state.turns.firstIndex(where: { $0.id == other }) {
            state.turns[otherIndex].setAudio(.ready)
            effects.append(.stopPlayback)
        }

        state.lastPlaybackTapAt = state.now

        // §6.4 "Preparing audio": the engine may synthesise for at most 2 s.
        if turn.audio != .ready {
            state.playback = .preparing(turnID)
            state.audioPrepareStartedAt = state.now
            state.turns[index].setAudio(.preparing)
            effects.append(.prepareSpeech(
                turnID: turnID,
                text: turn.targetText ?? "",
                locale: turn.direction.targetLocale
            ))
            return effects
        }

        state.playback = .playing(turnID)
        state.turns[index].setAudio(.playing)
        effects.append(.startPlayback(turnID: turnID, locale: turn.direction.targetLocale))
        effects.append(.diagnostic(DiagnosticEvent(
            name: .playbackStart, turnID: turnID, [.direction: turn.direction.wireCode]
        )))
        return effects
    }

    private func pausePlayback(_ state: inout AppState) -> [Effect] {
        guard let id = state.playback.turnID else { return [] }
        if let index = state.turns.firstIndex(where: { $0.id == id }) {
            state.turns[index].setAudio(.ready)
        }
        state.playback = .idle
        state.lastPlaybackEndedAt = state.now
        return [.stopPlayback]
    }

    private func playbackFinished(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard state.playback.turnID == turnID else { return [] }
        if let index = state.turns.firstIndex(where: { $0.id == turnID }) {
            state.turns[index].setAudio(.ready)
        }
        state.playback = .idle
        state.lastPlaybackEndedAt = state.now
        return [.diagnostic(DiagnosticEvent(name: .playbackFinish, turnID: turnID))]
    }

    private func audioPrepared(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return [] }
        guard state.turns[index].phase == .done else { return [] }
        state.turns[index].setAudio(.ready)

        // Synthesis finished for a playback the user already started.
        if case .preparing(let preparingID) = state.playback, preparingID == turnID {
            state.playback = .playing(turnID)
            state.audioPrepareStartedAt = nil
            state.turns[index].setAudio(.playing)
            return [
                .startPlayback(turnID: turnID, locale: state.turns[index].direction.targetLocale),
                .diagnostic(DiagnosticEvent(
                    name: .playbackStart, turnID: turnID,
                    [.direction: state.turns[index].direction.wireCode, .disposition: "after_prepare"]
                ))
            ]
        }

        // Autoplay only ever plays what is already finished, and never over a capture.
        if state.autoplay, !state.playback.isActive, state.activeTurnID == nil {
            return playTapped(&state, turnID: turnID)
        }
        return []
    }

    private func audioUnavailable(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return [] }
        guard state.turns[index].phase == .done else { return [] }
        state.turns[index].setAudio(.unavailable)
        state.turns[index].setAudioUnavailableCause(.engine)
        state.turns[index].setPhase(.audioUnavailable)
        state.turns[index].setFooter(.cardAudioUnavailable)
        if state.playback.turnID == turnID { state.playback = .idle }
        return [
            .stopPlayback,
            .diagnostic(DiagnosticEvent(
                name: .playbackUnavailable, turnID: turnID, [.disposition: "text_only"]
            ))
        ]
    }

    /// §Delta 3: no installed Apple voice matches the target locale **exactly**, and there is no
    /// broker TTS any more (`/v1/synthesize` answers `422 tts.voice_unavailable`). The
    /// translation is the complete result, so the turn moves to F2 — never to `failed` — keeps
    /// the target text on screen and carries no footer: the card explains the local fix
    /// (`CopyDeck.noVoiceInstructions`) instead. No cloud voice, no wrong-language voice.
    private func voiceUnavailable(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "tts.play")
        }
        // Only a finished translation can lose its audio; anything else is not this state.
        guard state.turns[index].phase == .done else { return [] }

        let target = state.turns[index].direction.target
        state.turns[index].setAudio(.unavailable)
        state.turns[index].setAudioUnavailableCause(.noLocalVoice)
        state.turns[index].setPhase(.audioUnavailable)
        state.turns[index].setFooter(nil)
        state.turns[index].setCancelAffordance(false)
        if state.playback.turnID == turnID { state.playback = .idle }

        return [
            .stopPlayback,
            .diagnostic(DiagnosticEvent(
                name: .playbackUnavailable,
                turnID: turnID,
                [.disposition: "no_local_voice", .direction: state.turns[index].direction.wireCode]
            )),
            // §12.2: one actionable announcement, never repeated on re-render.
            .announce("Audio unavailable, no \(target.englishName) voice installed, text only")
        ]
    }

    // MARK: - Clear (§11.3, T30–T32)

    private func clear(_ state: inout AppState) -> [Effect] {
        var effects: [Effect] = []
        let ids = state.turns.map(\.id)
        state.retiredTurnIDs.append(contentsOf: ids)

        if let active = state.activeTurnID {
            effects.append(.closeCapture)
            effects.append(.sendCancel(turnID: active, reason: .user))
        }
        if state.playback.isActive { effects.append(.stopPlayback) }

        state.turns.removeAll()
        state.activeTurnID = nil
        state.playback = .idle
        state.pendingSpeaker = nil
        state.toast = .conversationCleared
        state.toastDeadline = state.now.addingTimeInterval(Double(env.timings.toastDwellMS) / 1_000)

        effects.append(.toast(.conversationCleared))
        effects.append(.diagnostic(DiagnosticEvent(
            name: .clearConfirmed, [.count: ids.count, .disposition: "cleared"]
        )))
        return effects
    }

    // MARK: - Scene lifecycle (§9.1–§9.3)

    private func sceneLeft(_ state: inout AppState, reason: TurnIncompleteReason) -> [Effect] {
        var effects: [Effect] = []
        if let id = state.activeTurnID,
           let index = state.turns.firstIndex(where: { $0.id == id }),
           state.turns[index].phase.isCapturing {
            finishIncomplete(
                &state,
                turnID: id,
                reason: reason,
                cancel: reason == .background ? .background : .route_change,
                &effects
            )
        }
        if state.playback.isActive {
            effects.append(.stopPlayback)
            state.playback = .idle
        }
        // G2: ADR §8 clears the transcript on background, spec §9.1 keeps the turns. The
        // app keeps them (the F3 card is the documented behaviour) and reports the conflict.
        if !state.turns.isEmpty {
            effects.append(gap(&state, .g2BackgroundRetention))
        }
        return effects
    }

    private func autoStop(
        _ state: inout AppState,
        turnID: TurnID,
        index: Int,
        elapsedMS: Int
    ) -> [Effect] {
        state.activeTurnID = nil
        state.turns[index].setStoppedAtCeiling(true)
        state.turns[index].setFooter(.cardStoppedAtOneMinute)
        state.turns[index].setSilenceHint(false)

        var effects: [Effect] = [.closeCapture]
        if state.turns[index].hasContent {
            state.turns[index].freezeSource(nil)
            state.turns[index].setPhase(.translating)
            effects.append(.sendEnd(turnID: turnID, reason: .stop))
        } else {
            state.turns[index].setPhase(.incomplete)
            effects.append(.sendCancel(turnID: turnID, reason: .user))
        }
        effects.append(.diagnostic(DiagnosticEvent(
            name: .turnStop, turnID: turnID, [.disposition: "auto_stop_ceiling", .durationMS: elapsedMS]
        )))
        return effects
    }

    // MARK: - Reachability (§8.5)

    private func reachability(_ state: inout AppState, _ status: NetworkStatus) -> [Effect] {
        let previous = state.network
        state.network = status
        var effects: [Effect] = [
            .diagnostic(DiagnosticEvent(name: .reachabilityChange, [.network: status.rawValue]))
        ]

        // §8.5: a turn in flight fails at once; no spinner-then-error theatre.
        if status == .offline, previous == .online,
           let id = state.activeTurnID,
           let index = state.turns.firstIndex(where: { $0.id == id }) {
            if state.turns[index].phase.isCapturing {
                finishIncomplete(&state, turnID: id, reason: .interruption, cancel: .overflow, &effects)
            } else if state.turns[index].phase.isTranslating {
                effects.append(contentsOf: translationFailed(&state, turnID: id, failure: .noConnection))
            }
        }
        if status == .offline {
            // Any turn still waiting without a live socket also fails immediately.
            for turn in state.turns where turn.phase.isTranslating {
                effects.append(contentsOf: translationFailed(&state, turnID: turn.id, failure: .noConnection))
            }
        }
        effects.append(contentsOf: availabilityEffects(&state))
        return effects
    }

    // MARK: - Shared

    private func finishIncomplete(
        _ state: inout AppState,
        turnID: TurnID,
        reason: TurnIncompleteReason,
        cancel: CancelReason,
        _ effects: inout [Effect]
    ) {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return }
        state.turns[index].setPhase(.incomplete)
        state.turns[index].setFooter(
            reason == .background ? .cardTurnEndedLeft : .cardTurnEndedInterruption
        )
        state.activeTurnID = nil
        effects.append(.closeCapture)
        effects.append(.sendCancel(turnID: turnID, reason: cancel))
        effects.append(.diagnostic(DiagnosticEvent(
            name: reason == .background ? .sceneBackground : .sceneInterrupt,
            turnID: turnID,
            [.reason: reason.rawValue]
        )))
    }

    /// A callback for a turn that is no longer live (cancelled, cleared, replaced) changes
    /// nothing. Cleared conversations are silent (no toast would resurface content); a
    /// cancelled turn the user was watching shows one explanatory toast (§9.4).
    private func staleDrop(_ state: inout AppState, turnID: TurnID, stage: String) -> [Effect] {
        let wasCleared = state.retiredTurnIDs.contains(turnID)
        var effects: [Effect] = [
            .diagnostic(DiagnosticEvent(
                name: .turnStaleDropped, turnID: turnID, [.stage: stage, .disposition: "dropped"]
            ))
        ]
        if !wasCleared, state.turns.contains(where: { $0.id == turnID }) {
            effects.append(.toast(.staleResultDiscarded))
            state.toast = .staleResultDiscarded
            state.toastDeadline = state.now.addingTimeInterval(Double(env.timings.toastDwellMS) / 1_000)
        }
        return effects
    }

    private func gap(_ state: inout AppState, _ id: SpecGapID) -> Effect {
        if !state.specGapTrail.contains(id) { state.specGapTrail.append(id) }
        return .specGap(id)
    }

    /// Every availability change re-evaluates banner precedence and reports B2 when more
    /// than one action-required condition is true at the same time.
    private func availabilityEffects(_ state: inout AppState) -> [Effect] {
        var effects: [Effect] = []
        if state.simultaneousActionRequiredConditions > 1 {
            effects.append(gap(&state, .b2BannerPrecedence))
        }
        return effects
    }
}

extension TurnIncompleteReason {
    var rawValue: String {
        switch self {
        case .background: "background"
        case .interruption: "interruption"
        }
    }
}

extension TranslationFailure {
    var diagnosticCode: String {
        switch self {
        case .noConnection: "client.no_connection"
        case .serviceUnavailable: "mt.provider_unavailable"
        case .timeout: "mt.timeout"
        case .couldNotProcess: "asr.bad_audio"
        case .cancelledByUser: "turn.cancelled"
        }
    }

    /// §12.2: one actionable announcement per failure, never repeated on re-render.
    var announcement: String {
        switch self {
        case .noConnection:
            "Translation failed, no connection, Retry available"
        case .serviceUnavailable:
            "Translation failed, service unavailable, Retry available"
        case .timeout:
            "Translation failed, service took too long, Retry available"
        case .couldNotProcess:
            "Translation failed, this recording could not be processed, Retry available"
        case .cancelledByUser:
            "Translation cancelled"
        }
    }
}
