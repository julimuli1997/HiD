import Foundation

/// The single owner of turn state. The reducer is pure: `(state, action) -> effects`, so every
/// transition is reproducible in a test with no UI, no audio and no network.
///
/// The talk-tap chain is the spine (delta §1.3): pair → microphone → configuration → consent →
/// transport → capture. Nothing before step 8 opens the microphone, opens a socket or sends a byte,
/// and the chain's order is the banner's order (§1.5). Actions for a phase that is not in progress
/// return no effects — the fence that makes a late provider callback harmless.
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
            return rationaleDismissed(&state)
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
            // Autoplay never converts playback into a cloud action (§7.2).
            state.autoplay = enabled
            // The switch is an ordinary preference: it survives process death (owner report
            // 2026-11-26). The reducer only asks; the app layer performs the one write.
            return [.persistSettings]
        case .setUILanguage(let language):
            state.uiLanguage = language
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
        case .nothingHeard(let turnID):
            return nothingHeard(&state, turnID: turnID)
        case .clearConfirmed:
            return clear(&state)
        case .backgrounded:
            return sceneLeft(&state, reason: .background)
        case .interrupted(let reason):
            return sceneLeft(&state, reason: reason)
        case .audioRouteChanged(let reason):
            // Only a route change that takes the input away may end a capture. The app's own
            // `setCategory`/`setActive` posts `.categoryChange`/`.routeConfigurationChange` on
            // every turn start — treating those as interruptions cancelled every turn before its
            // first frame (measured on the device, 2026-11-26). The ignored ones are logged so
            // the behaviour is visible in the field instead of being silent.
            guard AudioRoutePolicy.interruptsTurn(reason) else {
                return [.diagnostic(DiagnosticEvent(
                    name: .audioRouteIgnored, [.reason: reason.rawValue]
                ))]
            }
            return sceneLeft(&state, reason: .interruption)
        case .foregrounded:
            // base §9.3 + delta §8.2 `T69`: the dock comes back idle, the app layer re-reads the
            // axes, and **no** capture, sheet or probe starts here.
            return []
        case .reachabilityChanged(let status):
            return reachability(&state, status)
        case .pairAvailabilityChanged(let value):
            state.pair = value
            return [.diagnostic(DiagnosticEvent(name: .pairAvailabilityChange, [.pair: value.rawValue]))]
        case .packsChanged(let value):
            state.packs = value
            return [.diagnostic(DiagnosticEvent(name: .packsChange, [.packs: value.rawValue]))]
        case .localCapabilityChanged(let value):
            state.localCapability = value
            return [.diagnostic(DiagnosticEvent(name: .packsChange, [.packs: value.rawValue]))]
        case .localVoiceChanged(let value):
            state.localVoice = value
            return []
        case .toastExpired:
            state.toast = nil
            state.toastDeadline = nil
            return []

        // MARK: cloud consent (§3, §8.2 T52–T59)

        case .consentSheetOpened:
            guard state.consent != .granted else { return [] }
            state.consent = .sheetOpen
            return [.presentConsentSheet]
        case .grantConsent:
            return grantConsent(&state)
        case .declineConsent:
            return declineConsent(&state)
        case .revokeConsent:
            return revokeConsent(&state)
        case .consentSheetClosed:
            // A sheet that closes without a decision leaves consent as it was; only
            // `declineConsent` writes `CN3`.
            if state.consent == .sheetOpen { state.consent = .declined }
            return []

        // MARK: setup (§2, §6.2, §6.3)

        case .brokerConfigChanged(let config):
            state.brokerConfig = config
            return []
        case .authenticatedExchangeSucceeded:
            // The **only** producer of `C2`: a real authenticated request, never a save, a retry, a
            // reconnect, a foreground return or a health line (§6.3).
            state.brokerConfig = .verified(at: state.now)
            state.lastAuthenticatedAt = state.now
            state.broker = .reachable
            return []
        case .credentialRejected:
            return credentialRejected(&state)
        case .brokerReachabilityChanged(let reachability):
            return brokerReachabilityChanged(&state, reachability)
        case .transportAttemptSucceeded:
            guard state.broker == .unreachable else { return [] }
            state.broker = .reachable
            return [.announce(CopyDeck.resolve(.a11yAnnounceB07).text)]
        case .transportAttemptFailed:
            state.broker = .unreachable
            return []

        // MARK: transport losses (§5.2 `B06a`, `B06b`)

        case .transportLostWhileListening:
            return transportLostWhileListening(&state)
        case .transportLostWhileTranslating(let dispatched):
            return transportLostWhileTranslating(&state, dispatched: dispatched)
        }
    }

    // MARK: - The chain (§1.3)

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

        // 1 — pair
        if state.pair == .unavailable { return [] }
        // 2 — microphone permission
        if state.mic == .denied || state.mic == .restricted { return [] }
        // 3 — rationale, then the system prompt. `Allow` re-enters at step 4, never at step 8.
        if state.mic == .undetermined {
            state.pendingSpeaker = speaker
            return [.presentRationale]
        }
        // 4 — configuration: `C0` → `B01`, `C3` → `B02`. No sheet, no socket, no capture.
        guard state.brokerConfig.isSetUp else { return [] }
        // 5 — consent: `CN0` presents the sheet; `CN3`/`CN4` are already disabled by their banner.
        switch state.consent {
        case .granted:
            break
        case .notAsked:
            state.consent = .sheetOpen
            state.pendingConsentSpeaker = speaker
            return [.presentConsentSheet]
        case .sheetOpen, .declined, .revoked:
            return []
        }
        // 6 — reachability
        guard state.network.hasPath else { return [] }
        // 7 — broker. `unreachable` blocks (`B05b`); `serviceNotEnabled`/`providerAuthFailed` do
        // **not** (`B05c` keeps the dock enabled and lets the tap reach the service).
        if state.broker == .unreachable { return [] }

        // 8 — capture
        return openTurn(&state, speaker: speaker)
    }

    private func openTurn(_ state: inout AppState, speaker: Speaker) -> [Effect] {
        let direction = Direction(speaker: speaker)
        let turn = Turn(direction: direction, startedAt: state.now)
        state.turns.append(turn)
        state.activeTurnID = turn.id
        state.pendingSpeaker = nil
        state.pendingConsentSpeaker = nil
        state.translationRoute = .brokerStream
        return [
            .openCapture(turnID: turn.id, direction: direction),
            .sendStart(turnID: turn.id, direction: direction),
            // The one announcement whose entire job is "the microphone is open for **you**" —
            // issued in the speaker's language, not in English (delta §10.4).
            .announce(listeningAnnouncement(for: direction.source)),
            .diagnostic(DiagnosticEvent(
                name: .turnStart,
                turnID: turn.id,
                [.direction: direction.wireCode, .phase: "listening"]
            ))
        ]
    }

    private func listeningAnnouncement(for language: Language) -> String {
        switch language {
        case .hungarian: CopyDeck.resolve(.a11yAnnounceListeningHu).text
        case .german: CopyDeck.resolve(.a11yAnnounceListeningDe).text
        }
    }

    private func rationaleDismissed(_ state: inout AppState) -> [Effect] {
        // `P1` dismissal changes **nothing** except closing the sheet: `mic` stays undetermined, the
        // dock stays enabled, and the next tap re-opens `P1` (§4.4).
        state.pendingSpeaker = nil
        return [.announce(CopyDeck.resolve(.a11yAnnounceMicRationaleDismissed).text)]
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
                // §4.3: the round trip confirms once, then recomputes the slot. With a rank 1–7
                // blocker true the info banner is not drawn — the toast and announcement fire.
                state.toast = .micTurnedOn
                state.toastDeadline = state.now.addingTimeInterval(Double(env.timings.toastDwellMS) / 1_000)
                state.micReadyUntil = state.now.addingTimeInterval(Double(env.timings.micReadyDwellMS) / 1_000)
                effects.append(.toast(.micTurnedOn))
                effects.append(.announce(CopyDeck.resolve(.bannerMicReadyTitle).text))
            }
            // `Allow` re-enters the chain at step 4 — it never captures by itself.
            if let speaker = state.pendingSpeaker {
                state.pendingSpeaker = nil
                effects.append(contentsOf: tapTalk(&state, speaker: speaker))
            }
        case .denied, .restricted:
            state.pendingSpeaker = nil
            // A revoke mid-turn cannot continue capturing: end it as incomplete.
            if let id = state.activeTurnID, let turn = state.turn(id), turn.phase.isCapturing {
                finishIncomplete(&state, turnID: id, reason: .interruption, cancel: .user, &effects)
            }
        case .undetermined:
            state.pendingSpeaker = nil
        }
        return effects
    }

    // MARK: - Capture (base §4.2, D3)

    private func partial(_ state: inout AppState, _ text: String) -> [Effect] {
        guard let id = state.activeTurnID,
              let index = state.turns.firstIndex(where: { $0.id == id }),
              state.turns[index].phase.isCapturing
        else { return [] }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard state.turns[index].sourceText != text else { return [] }

        state.turns[index].applyPartial(text)
        // A partial is never translated (D3, ADR §4 rule 3). Only a byte count is logged.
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

    // MARK: - Stop (base §4.3, T6–T10)

    private func stopTapped(_ state: inout AppState, endReason: EndReason = .stop) -> [Effect] {
        guard let id = state.activeTurnID,
              let index = state.turns.firstIndex(where: { $0.id == id }),
              state.turns[index].phase.isCapturing
        else { return [] }

        let elapsedMS = Int(state.now.timeIntervalSince(state.turns[index].startedAt) * 1_000)
        state.activeTurnID = nil

        var effects: [Effect] = [.closeCapture]

        // T10 / `F4`: a tap shorter than `minTurnMS` is not a turn at all — no card, no toast.
        //
        // This is the **only** local discard left. It no longer requires `silenceHintVisible`:
        // with a partial-free ASR stage nothing is transcribed before `end`, so "no text yet" is
        // true of every legitimate 1–3 s utterance and made the old rule delete real speech
        // (`QCD-101`, QC `t_f09d4914`). Time is the discriminator, never the absence of text.
        if !state.turns[index].hasContent && elapsedMS < env.timings.minTurnMS {
            state.turns.remove(at: index)
            state.retiredTurnIDs.append(id)
            effects.append(.sendCancel(turnID: id, reason: .user))
            effects.append(.diagnostic(DiagnosticEvent(
                name: .turnStop, turnID: id, [.disposition: "discarded_f4", .durationMS: elapsedMS]
            )))
            return effects
        }

        // T8: the 60 s ceiling auto-stops and says so, in one line, once.
        if elapsedMS >= env.timings.maxTurnMS {
            state.turns[index].setStoppedAtCeiling(true)
            state.turns[index].setFooter(.cardStoppedAtOneMinute)
        }
        // `freezeSource(nil)` keeps whatever the server already streamed; when it streamed
        // nothing (the local case) the line stays empty until `asr.final` fills it. The turn is
        // finalized either way: the broker owns the "was there speech?" verdict, which arrives as
        // `asr.final` (→ translation) or `asr.no_speech`/`pcm.empty` (→ `F7`, `nothingHeard`).
        state.turns[index].freezeSource(nil)
        state.turns[index].setPhase(.translating)
        state.turns[index].setTranslationStartedAt(state.now)
        state.turns[index].setSilenceHint(false)
        state.turns[index].setSentState(.speechSent)

        effects.append(.sendEnd(turnID: id, reason: endReason))
        effects.append(.diagnostic(DiagnosticEvent(
            name: .turnStop, turnID: id,
            [.disposition: state.turns[index].hasContent ? "stopped" : "stopped_awaiting_asr",
             .durationMS: elapsedMS]
        )))
        return effects
    }

    /// `F7` by **server verdict** (`asr.no_speech`, or `pcm.empty` when the client's own gate
    /// suppressed a silent turn). The card stays — unless the documented `dropSilently` policy is
    /// configured — and says `Not translated · Nothing heard`; nothing was translated.
    private func nothingHeard(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "asr.no_speech")
        }
        // Only a turn that is still waiting for its transcript can become "nothing heard".
        guard state.turns[index].phase.isTranslating,
              state.turns[index].submittedSourceText == nil
        else { return [] }

        let effects: [Effect] = [
            .diagnostic(DiagnosticEvent(
                name: .asrFinal, turnID: turnID, [.byteCount: 0, .disposition: "no_speech"]
            ))
        ]

        switch env.policy.b6NoWordsStop {
        case .keepCardWithNothingHeard:
            state.turns[index].setPhase(.rejected)
            state.turns[index].setReasonKey(.cardNothingHeard)
            state.turns[index].setFooter(nil)
            state.turns[index].setAudio(.none)
            state.turns[index].setCancelAffordance(false)
            state.turns[index].setSentState(.speechSent)
        case .dropSilently:
            state.turns.remove(at: index)
            state.retiredTurnIDs.append(turnID)
        }
        return effects
    }


    // MARK: - ASR final and translation (base §4.4, §4.5)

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
        // The cloud turn translates inside the broker stream; `Retry` translates over REST.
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
        state.turns[index].setReasonKey(nil)
        state.turns[index].setSentState(nil)
        // The broker answered an authenticated request: `C1 → C2`, and only that (§6.3).
        state.brokerConfig = .verified(at: state.now)
        state.broker = .reachable
        state.lastAuthenticatedAt = state.now

        var effects: [Effect] = [.diagnostic(DiagnosticEvent(
            name: .translationFinal, turnID: turnID, [.byteCount: text.utf8.count]
        ))]
        // Autoplay is local-only and needs an exact-locale voice. A missing voice never turns
        // autoplay into a cloud egress (§7.2).
        if state.autoplay, state.localVoice == .exact {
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
        state.turns[index].setReasonKey(nil)
        state.turns[index].setFooter(failure.footerKey)
        state.turns[index].setAudio(.none)
        state.turns[index].setCancelAffordance(false)
        state.activeTurnID = nil
        return [
            .diagnostic(DiagnosticEvent(
                name: .translationFailure,
                turnID: turnID,
                [.code: failure.diagnosticCode, .disposition: "failed"]
            )),
            .announce(failure.announcement)
        ]
    }

    /// `F1-cancelled`: the *user* ended the wait. Never rendered as "Translation failed".
    private func translationCancelledByUser(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "mt.cancel")
        }
        guard state.turns[index].phase.isTranslating else { return [] }
        state.turns[index].setPhase(.failed)
        state.turns[index].setFailure(.cancelledByUser)
        state.turns[index].setFooter(.cardCancelled)
        state.turns[index].setReasonKey(.cardCancelled)
        state.turns[index].setCancelAffordance(false)
        state.activeTurnID = nil
        return [
            .cancelTranslation(turnID: turnID),
            .announce(CopyDeck.resolve(.cardCancelled).text),
            .diagnostic(DiagnosticEvent(
                name: .turnCancel, turnID: turnID, [.reason: "user", .disposition: "cancelled"]
            ))
        ]
    }

    /// `Retry` sends **that card's frozen final text**, and only when every gate is open (§5.5).
    /// On `F8` it re-runs the gate chain, which presents the sheet while `CN4`.
    private func retryTranslation(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return [] }

        if state.turns[index].phase == .consentOff {
            // Re-run the chain from the start: nothing is sent until the owner agrees again.
            return tapTalk(&state, speaker: state.turns[index].direction.speaker)
        }

        guard state.turns[index].phase == .failed || state.turns[index].phase == .rejected,
              let text = state.turns[index].submittedSourceText
        else { return [] }
        // A closed gate changes nothing; the control keeps its hit rect and its value.
        guard state.retryEnabled else { return [] }

        let direction = state.turns[index].direction
        state.translationRoute = .client
        state.turns[index].setPhase(.translating)
        state.turns[index].setFailure(nil)
        state.turns[index].setReasonKey(nil)
        state.turns[index].setFooter(nil)
        state.turns[index].setTargetText(nil)
        state.turns[index].setCancelAffordance(false)
        state.turns[index].setSentState(.textSent)
        state.turns[index].setTranslationStartedAt(state.now)
        state.activeTurnID = turnID
        return [
            .requestTranslation(turnID: turnID, text: text, direction: direction),
            .diagnostic(DiagnosticEvent(name: .translationRequest, turnID: turnID, [.disposition: "retry"]))
        ]
    }

    // MARK: - Time (base §4.6, §4.9)

    private func tick(_ state: inout AppState, now: Date) -> [Effect] {
        state.now = now
        var effects: [Effect] = []

        if let deadline = state.toastDeadline, now >= deadline {
            state.toast = nil
            state.toastDeadline = nil
        }
        if let ready = state.micReadyUntil, now >= ready {
            state.micReadyUntil = nil
        }

        // --- the capturing turn: silence hint and the hard ceiling ---
        if let id = state.activeTurnID,
           let index = state.turns.firstIndex(where: { $0.id == id }),
           state.turns[index].phase.isCapturing {
            let elapsed = now.timeIntervalSince(state.turns[index].startedAt) * 1_000

            if !state.turns[index].hasContent,
               !state.turns[index].silenceHintVisible,
               elapsed >= Double(env.timings.silenceHintMS) {
                state.turns[index].setSilenceHint(true)
            }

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

        // `Preparing` has one scope in the local pipeline: 2 s (base §6.4). There is no cloud
        // synthesis to wait for — `/v1/synthesize` is `422 tts.voice_unavailable`.
        if case .preparing(let playingID) = state.playback,
           let prepareStarted = state.audioPrepareStartedAt {
            if now.timeIntervalSince(prepareStarted) * 1_000 >= Double(env.timings.audioPrepareTimeoutMS) {
                effects.append(contentsOf: audioUnavailable(&state, turnID: playingID))
            }
        }

        return effects
    }

    // MARK: - Playback (base §6.3/§6.4, delta §7)

    private func playTapped(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return [] }
        let turn = state.turns[index]
        guard turn.phase == .done || turn.phase == .audioUnavailable else { return [] }
        // `F2` from a missing exact-locale voice is not retryable audio: there is no second source
        // and no server to ask. Only an engine failure may be retried.
        guard turn.audioUnavailableCause != .noLocalVoice else { return [] }
        // D6 / ADR §4 rule 7: playback can never start while the mic is open.
        guard state.activeTurnID == nil else { return [] }
        if let lastTap = state.lastPlaybackTapAt,
           state.now.timeIntervalSince(lastTap) * 1_000 < Double(env.timings.replayCooldownMS) {
            return []
        }
        guard state.playback.turnID != turnID else { return [] }
        // `Retry audio` exists on the **local** path only, and only with an exact voice (§7.2).
        guard turn.audio != .unavailable else { return [] }
        guard state.localVoice == .exact else { return [] }

        var effects: [Effect] = []
        if let other = state.playback.turnID, other != turnID,
           let otherIndex = state.turns.firstIndex(where: { $0.id == other }) {
            state.turns[otherIndex].setAudio(.ready)
            effects.append(.stopPlayback)
        }

        state.lastPlaybackTapAt = state.now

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

    /// `T02a` used to be a **cloud** control here. It is gone: with `tts: none` on the broker
    /// (`ADR-003` §11.1) the only audio source is the installed Apple voice, so a missing voice
    /// must not offer a network round trip (`QCD-105`). The card keeps its text and shows local
    /// instructions instead (`voiceUnavailable`).
    private func pausePlayback(_ state: inout AppState) -> [Effect] {
        guard let id = state.playback.turnID else { return [] }
        if let index = state.turns.firstIndex(where: { $0.id == id }) {
            state.turns[index].setAudio(.ready)
        }
        state.playback = .idle
        state.audioPrepareStartedAt = nil
        state.lastPlaybackEndedAt = state.now
        return [.stopPlayback]
    }

    private func playbackFinished(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard state.playback.turnID == turnID else { return [] }
        if let index = state.turns.firstIndex(where: { $0.id == turnID }) {
            state.turns[index].setAudio(.ready)
        }
        state.playback = .idle
        state.audioPrepareStartedAt = nil
        state.lastPlaybackEndedAt = state.now
        return [.diagnostic(DiagnosticEvent(name: .playbackFinish, turnID: turnID))]
    }

    private func audioPrepared(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return [] }
        guard state.turns[index].phase == .done else { return [] }
        state.turns[index].setAudio(.ready)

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

        // Autoplay only ever plays what is already finished, never over a capture, and only when
        // an exact-locale local voice exists (there is no cloud voice any more).
        if state.autoplay, !state.playback.isActive, state.activeTurnID == nil,
           state.localVoice == .exact {
            return playTapped(&state, turnID: turnID)
        }
        return []
    }

    private func audioUnavailable(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else { return [] }
        guard state.turns[index].phase == .done || state.turns[index].phase == .audioUnavailable else {
            return []
        }
        state.turns[index].setAudio(.unavailable)
        state.turns[index].setAudioUnavailableCause(.engine)
        // Failure is text-safe: the turn stays a completed translation with its text intact (§7.3).
        state.turns[index].setFooter(.cardAudioUnavailable)
        if state.playback.turnID == turnID { state.playback = .idle }
        state.audioPrepareStartedAt = nil
        return [
            .stopPlayback,
            .diagnostic(DiagnosticEvent(
                name: .playbackUnavailable,
                turnID: turnID,
                [.disposition: "text_only"]
            ))
        ]
    }

    /// §Delta 3: no installed Apple voice matches the target locale **exactly**, and there is no
    /// broker TTS any more (`/v1/synthesize` answers `422 tts.voice_unavailable`). The translation
    /// is the complete result, so the turn moves to `F2` — never to `failed` — keeps the target
    /// text on screen and carries no footer: the card explains the local fix
    /// (`CopyDeck.noVoiceInstructions`) instead. No cloud voice, no wrong-language voice.
    private func voiceUnavailable(_ state: inout AppState, turnID: TurnID) -> [Effect] {
        guard let index = state.turns.firstIndex(where: { $0.id == turnID }) else {
            return staleDrop(&state, turnID: turnID, stage: "tts.prepare")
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
        state.audioPrepareStartedAt = nil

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

    // MARK: - Cloud consent (§3, §8.2 T52–T59)

    private func grantConsent(_ state: inout AppState) -> [Effect] {
        // Accept the affirm only from a state the sheet can be in; a stray action cannot raise consent.
        guard state.consent == .sheetOpen || state.consent == .declined || state.consent == .revoked else {
            return []
        }
        state.consent = .granted
        state.pendingConsentSpeaker = nil
        state.toast = .consentTurnedOn
        state.toastDeadline = state.now.addingTimeInterval(Double(env.timings.toastDwellMS) / 1_000)
        // Granting starts **nothing**: no turn, no socket, no capture (§3.4).
        return [
            .toast(.consentTurnedOn),
            .announce(CopyDeck.resolve(.a11yAnnounceConsentGranted).text),
            .diagnostic(DiagnosticEvent(name: .clearConfirmed, [.disposition: "consent_granted"]))
        ]
    }

    private func declineConsent(_ state: inout AppState) -> [Effect] {
        state.consent = .declined
        state.pendingConsentSpeaker = nil
        return [
            .announce(CopyDeck.resolve(.a11yAnnounceConsentDeclined).text),
            .diagnostic(DiagnosticEvent(name: .clearConfirmed, [.disposition: "consent_declined"]))
        ]
    }

    /// The `Preparing` cap and the failure rendering need the in-flight turn, and `Stop` clears
    /// `activeTurnID` before the request is answered — so "in flight" is the active turn **or** the
    /// last turn still waiting for a translation.
    private func inFlightTurnIndex(_ state: AppState) -> Int? {
        if let id = state.activeTurnID,
           let index = state.turns.firstIndex(where: { $0.id == id }),
           state.turns[index].phase.isCapturing || state.turns[index].phase.isTranslating {
            return index
        }
        return state.turns.lastIndex { $0.phase.isTranslating || $0.phase.isCapturing }
    }

    /// `T56`: revocation closes the socket, cancels queued work, stops cloud playback and turns an
    /// in-flight card into `F8`. It never touches `C`, `mic` or the stored item, and it claims no
    /// recall and no deletion (§3.6).
    private func revokeConsent(_ state: inout AppState) -> [Effect] {
        let index = inFlightTurnIndex(state)
        let wasRunning = index.map {
            state.turns[$0].phase.isCapturing || state.turns[$0].phase.isTranslating
        } ?? false
        state.consent = .revoked
        state.pendingConsentSpeaker = nil

        var effects: [Effect] = []
        if let index {
            let id = state.turns[index].id
            if state.turns[index].phase.isCapturing {
                state.turns[index].freezeSource(nil)
                effects.append(.closeCapture)
                effects.append(.sendCancel(turnID: id, reason: .user))
            } else if state.turns[index].phase.isTranslating {
                effects.append(.cancelTranslation(turnID: id))
            }
            let hadContent = state.turns[index].hasContent
            state.turns[index].setPhase(.consentOff)
            state.turns[index].setFailure(nil)
            state.turns[index].setReasonKey(.errorConsentOff)
            state.turns[index].setFooter(.errorConsentOff)
            state.turns[index].setAudio(.none)
            state.turns[index].setCancelAffordance(false)
            state.turns[index].setSentState(hadContent ? .speechSent : nil)
            state.activeTurnID = nil
        }
        if state.playback.isActive {
            effects.append(.stopPlayback)
            state.playback = .idle
            state.audioPrepareStartedAt = nil
        }
        // One announcement for the frame — `.midTurn` adds that the turn stopped (§10 R1a).
        let key: CopyKey = wasRunning
            ? .a11yAnnounceConsentRevokedMidTurn
            : .a11yAnnounceConsentRevoked
        effects.append(.announce(CopyDeck.resolve(key).text))
        effects.append(.diagnostic(DiagnosticEvent(
            name: .clearConfirmed,
            [.disposition: "consent_revoked", .stage: wasRunning ? "mid_turn" : "idle"]
        )))
        return effects
    }

    // MARK: - Setup outcomes (§6.2, §6.3)

    private func credentialRejected(_ state: inout AppState) -> [Effect] {
        state.brokerConfig = .rejected
        state.broker = .unknown
        var effects: [Effect] = [.diagnostic(DiagnosticEvent(
            name: .authToken, [.disposition: "rejected"]
        ))]
        if let index = inFlightTurnIndex(state),
           state.turns[index].phase.isCapturing || state.turns[index].phase.isTranslating {
            let id = state.turns[index].id
            if state.turns[index].phase.isCapturing {
                effects.append(.closeCapture)
                effects.append(.sendCancel(turnID: id, reason: .user))
            } else {
                effects.append(.cancelTranslation(turnID: id))
            }
            state.turns[index].setPhase(.failed)
            state.turns[index].setFailure(.serviceAccessDenied)
            state.turns[index].setReasonKey(.cardReasonServiceAccessDenied)
            state.turns[index].setFooter(.cardReasonServiceAccessDenied)
            state.turns[index].setAudio(.none)
            state.turns[index].setCancelAffordance(false)
            state.activeTurnID = nil
            effects.append(.announce(CopyDeck.resolve(.a11yAnnounceB02MidTurn).text))
        } else {
            effects.append(.announce(CopyDeck.resolve(.a11yAnnounceB02).text))
        }
        return effects
    }

    private func brokerReachabilityChanged(
        _ state: inout AppState,
        _ reachability: BrokerReachability
    ) -> [Effect] {
        let previous = state.broker
        state.broker = reachability
        var effects: [Effect] = [.diagnostic(DiagnosticEvent(
            name: .reachabilityChange, [.stage: "broker", .disposition: reachability.diagnosticLabel]
        ))]
        // `B07` is one announcement from the transition and **nothing else**: no replay, no resume,
        // no resend, no consent change (§5.2, §1.5 rule 8).
        if previous == .unreachable, reachability == .reachable {
            effects.append(.announce(CopyDeck.resolve(.a11yAnnounceB07).text))
        }
        // A provider-level answer lands mid-turn: the request cannot complete.
        if reachability == .serviceNotEnabled || reachability == .providerAuthFailed,
           let index = inFlightTurnIndex(state), state.turns[index].phase.isTranslating {
            effects.append(contentsOf: translationFailed(
                &state, turnID: state.turns[index].id, failure: .serviceUnavailable
            ))
        }
        return effects
    }

    // MARK: - Transport losses (§5.2)

    private func transportLostWhileListening(_ state: inout AppState) -> [Effect] {
        guard let id = state.activeTurnID,
              let index = state.turns.firstIndex(where: { $0.id == id }),
              state.turns[index].phase.isCapturing
        else { return [] }
        state.turns[index].setPhase(.incomplete)
        state.turns[index].setReasonKey(.cardReasonConnectionLostWhileListening)
        state.turns[index].setFooter(nil)
        state.turns[index].setSentState(.speechSent)
        state.turns[index].setSilenceHint(false)
        state.activeTurnID = nil
        return [
            .closeCapture,
            .sendCancel(turnID: id, reason: .overflow),
            .announce(CopyDeck.resolve(.a11yAnnounceB06r).text),
            .diagnostic(DiagnosticEvent(
                name: .turnStop, turnID: id, [.reason: "transport_lost_listening", .disposition: "incomplete"]
            ))
        ]
    }

    private func transportLostWhileTranslating(_ state: inout AppState, dispatched: Bool) -> [Effect] {
        guard !state.turns.isEmpty else { return [] }
        guard let index = inFlightTurnIndex(state), state.turns[index].phase.isTranslating else {
            return []
        }
        let id = state.turns[index].id
        state.turns[index].setPhase(.failed)
        state.turns[index].setFailure(.noConnection)
        state.turns[index].setReasonKey(.errorNoConnection)
        state.turns[index].setFooter(.errorNoConnection)
        state.turns[index].setSentState(dispatched ? .textSent : .speechSent)
        state.turns[index].setCancelAffordance(false)
        state.activeTurnID = nil
        return [
            .announce(CopyDeck.resolve(.a11yAnnounceB06t).text),
            .diagnostic(DiagnosticEvent(
                name: .translationFailure,
                turnID: id,
                [.code: "client.no_connection", .disposition: "transport_lost"]
            ))
        ]
    }

    // MARK: - Clear (base §11.3, T30–T32)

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
        state.pendingConsentSpeaker = nil
        // Clear ends the session: consent drops to `CN0`, the Keychain item is untouched (§3.7).
        state.consent = .notAsked
        state.toast = .conversationCleared
        state.toastDeadline = state.now.addingTimeInterval(Double(env.timings.toastDwellMS) / 1_000)

        effects.append(.toast(.conversationCleared))
        effects.append(.diagnostic(DiagnosticEvent(
            name: .clearConfirmed, [.count: ids.count, .disposition: "cleared"]
        )))
        return effects
    }

    // MARK: - Scene lifecycle (base §9.1–§9.3)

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
        // A sheet does not survive the scene leaving, and it does not re-present on return
        // (§8.2 `T58`). A sheet with no decision yet drops to `CN3` — the same as `Not now`.
        if state.consent == .sheetOpen { state.consent = .declined }
        state.pendingConsentSpeaker = nil
        if state.playback.isActive {
            effects.append(.stopPlayback)
            state.playback = .idle
            state.audioPrepareStartedAt = nil
        }
        // G2 stays open: the app keeps the turns (base §9.1) and reports the conflict.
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
            state.turns[index].setSentState(.speechSent)
            effects.append(.sendEnd(turnID: turnID, reason: .stop))
        } else {
            state.turns[index].setPhase(.rejected)
            state.turns[index].setReasonKey(.cardNothingHeard)
            effects.append(.sendCancel(turnID: turnID, reason: .user))
        }
        effects.append(.diagnostic(DiagnosticEvent(
            name: .turnStop, turnID: turnID, [.disposition: "auto_stop_ceiling", .durationMS: elapsedMS]
        )))
        return effects
    }

    // MARK: - Reachability (base §8.5, delta §5.2 `B07`)

    private func reachability(_ state: inout AppState, _ status: NetworkStatus) -> [Effect] {
        let previous = state.network
        state.network = status
        var effects: [Effect] = [
            .diagnostic(DiagnosticEvent(name: .reachabilityChange, [.network: status.rawValue]))
        ]

        if !status.hasPath, previous.hasPath,
           let id = state.activeTurnID,
           let index = state.turns.firstIndex(where: { $0.id == id }) {
            if state.turns[index].phase.isCapturing {
                // `B06a`: capture ends, the words stay, nothing is re-sent.
                state.turns[index].setPhase(.incomplete)
                state.turns[index].setReasonKey(.cardReasonConnectionLostWhileListening)
                state.turns[index].setFooter(nil)
                state.turns[index].setSentState(.speechSent)
                state.turns[index].setSilenceHint(false)
                state.activeTurnID = nil
                effects.append(.closeCapture)
                effects.append(.sendCancel(turnID: id, reason: .overflow))
                effects.append(.announce(CopyDeck.resolve(.a11yAnnounceB06r).text))
            } else if state.turns[index].phase.isTranslating {
                state.turns[index].setSentState(.textSent)
                effects.append(contentsOf: translationFailed(&state, turnID: id, failure: .noConnection))
            }
        }
        if !status.hasPath {
            for turn in state.turns where turn.phase.isTranslating {
                effects.append(contentsOf: translationFailed(&state, turnID: turn.id, failure: .noConnection))
            }
        }
        // `B07`: the return of a path is one announcement and nothing else — no replay, no resend.
        if status.hasPath, !previous.hasPath {
            effects.append(.announce(CopyDeck.resolve(.a11yAnnounceB07).text))
        }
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

    /// A callback for a turn that is no longer live (cancelled, cleared, revoked) changes nothing.
    /// A cleared conversation is silent; a cancelled turn the user was watching shows one toast.
    private func staleDrop(_ state: inout AppState, turnID: TurnID, stage: String) -> [Effect] {
        let wasCleared = state.retiredTurnIDs.contains(turnID)
        var effects: [Effect] = [
            .diagnostic(DiagnosticEvent(
                name: .turnStaleDropped, turnID: turnID, [.stage: stage, .disposition: "dropped"]
            ))
        ]
        // Revocation and transport losses explain themselves on the card, so they are silent
        // (§5.4: resurfacing content after a privacy action is the one thing revocation prevents).
        let revoked = state.turns.first { $0.id == turnID }?.phase == .consentOff
        if !wasCleared, !revoked, state.turns.contains(where: { $0.id == turnID }) {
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
}

extension TurnIncompleteReason {
    var rawValue: String {
        switch self {
        case .background: "background"
        case .interruption: "interruption"
        }
    }
}

extension BrokerReachability {
    var diagnosticLabel: String {
        switch self {
        case .unknown: "unknown"
        case .reachable: "reachable"
        case .unreachable: "unreachable"
        case .serviceNotEnabled: "service_not_enabled"
        case .providerAuthFailed: "provider_auth_failed"
        }
    }
}

extension TranslationFailure {
    var diagnosticCode: String {
        switch self {
        case .noConnection: "client.no_connection"
        case .serviceUnavailable: "mt.provider_unavailable"
        case .timeout: "mt.timeout"
        case .asrTimeout: "asr.timeout"
        case .couldNotProcess: "asr.bad_audio"
        case .cancelledByUser: "turn.cancelled"
        case .serviceAccessDenied: "auth.token_invalid"
        }
    }

    /// One actionable announcement per failure, never repeated on re-render. It names the reason
    /// and the availability of `Retry`; it never contains content.
    var announcement: String {
        switch self {
        case .noConnection:
            "Translation failed, no connection, Retry available"
        case .serviceUnavailable:
            "Translation failed, service unavailable, Retry available"
        case .timeout:
            "Translation failed, service took too long, Retry available"
        case .asrTimeout:
            "Speech recognition failed, service took too long, Retry available"
        case .couldNotProcess:
            "Translation failed, this recording could not be processed, Retry available"
        case .cancelledByUser:
            "Translation cancelled"
        case .serviceAccessDenied:
            CopyDeck.resolve(.a11yAnnounceB02MidTurn).text
        }
    }
}
