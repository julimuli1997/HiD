import HidCore
import SwiftUI

/// §5.1–§5.3 Conversation screen: pair chip, trash, gear, one banner, the turn list, the dock.
struct ConversationView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLanguages = false
    @State private var showSettings = false
    @State private var settingsFocus: SettingsEntry = .service
    @State private var showClearConfirmation = false

    private var state: AppState { model.state }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let banner = state.conversationBanner {
                    BannerView(banner: banner, model: model)
                        .padding(.horizontal, Theme.pageMargin)
                        .padding(.top, 8)
                }

                turnList
                DockView(model: model)
            }
            .background(Theme.appBackground(scheme).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showLanguages = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(model.copy(.pairChip)).font(.system(size: 14, weight: .semibold))
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Theme.card(scheme), in: Capsule())
                    }
                    .accessibilityLabel(model.copy(.navLanguages))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !state.turns.isEmpty {
                        Button {
                            showClearConfirmation = true
                        } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(model.copy(.navClear))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        settingsFocus = .service
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(model.copy(.navSettings))
                    // Stable handle for the UI tests; the label above stays what VoiceOver reads.
                    .accessibilityIdentifier("nav.settings.gear")
                }
            }
            .sheet(isPresented: $showLanguages) { LanguageSheetView(model: model) }
            .sheet(isPresented: $model.isConsentSheetPresented) { ConsentSheet(model: model) }
            .navigationDestination(isPresented: $showSettings) {
                SettingsView(model: model, focus: settingsFocus)
            }
            // `B01`/`B02`/`B05c` push `SET-1` by setting `settingsRequest`. `.task(id:)` is used
            // rather than `.onChange` because it also runs on appear: a request that arrives while
            // the screen is being built is honoured instead of dropped, and the observable state
            // mutation (`clearSettingsRequest`) happens outside SwiftUI's update transaction.
            .task(id: model.settingsRequest) {
                guard let request = model.settingsRequest else { return }
                settingsFocus = request
                showSettings = true
                model.clearSettingsRequest()
            }
            .alert(model.copy(.alertClearTitle), isPresented: $showClearConfirmation) {
                Button(model.copy(.alertClearCancel), role: .cancel) {}
                Button(model.copy(.alertClearConfirm), role: .destructive) { model.send(.clearConfirmed) }
            } message: {
                VStack {
                    Text(model.paired(.clearConfirmation, .hungarian))
                    Text(model.paired(.clearConfirmation, .german))
                }
            }
        }
    }

    @ViewBuilder
    private var turnList: some View {
        if state.turns.isEmpty {
            EmptyConversationView(model: model)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: Theme.turnGap) {
                        ForEach(state.turns) { turn in
                            TurnCardView(turn: turn, model: model)
                                .id(turn.id)
                        }
                    }
                    .padding(.horizontal, Theme.pageMargin)
                    .padding(.vertical, 10)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: state.turns.count) { _, _ in
                    if let last = state.turns.last {
                        withAnimation(Theme.cardInsertAnimation(reduceMotion: reduceMotion)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }
}

/// §5.1 empty state: the two instructions both speakers can read, no Start button.
struct EmptyConversationView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                LetterDisc(letter: "A", role: .speakerA, size: 26)
                Image(systemName: "arrow.left.arrow.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.inkTertiary(scheme))
                LetterDisc(letter: "B", role: .speakerB, size: 26)
            }
            Text(model.copy(.emptyTitle))
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.8)
                .foregroundStyle(Theme.inkPrimary(scheme))

            VStack(alignment: .leading, spacing: 12) {
                PairedLine(language: .hungarian, text: model.paired(.emptyRow, .hungarian))
                PairedLine(language: .german, text: model.paired(.emptyRow, .german))
            }
            .padding(14)
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            HStack(spacing: 6) {
                Text(model.paired(.emptyCaption, .hungarian))
                Text("·")
                Text(model.paired(.emptyCaption, .german))
            }
            .font(.system(size: 11.5))
            .foregroundStyle(Theme.inkTertiary(scheme))
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// §6.1 turn card, plus the delta's `F1-cancelled`, `F2`, `F3`/`B06a`, `F6`, `F7`, `F8`, `T02a`
/// and `T02b` renderings.
struct TurnCardView: View {
    let turn: Turn
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var role: Theme.Role { turn.direction.speaker == .a ? .speakerA : .speakerB }
    private var voice: LocalVoice { model.localVoice(for: turn.direction.target) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(accent)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 9) {
                header
                sourceText
                if turn.phase.isTranslating {
                    TranslatingChip(slow: turn.phase == .slowTranslating, model: model)
                }
                if let target = turn.targetText {
                    targetPanel(target)
                }
                statusLine
                sentStateLine
                audioLine
                actions
            }
            .padding(.top, 12)
            .padding(.bottom, 13)
            .padding(.leading, 16)
            .padding(.trailing, 15)
        }
        .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(
                    turn.phase.isCapturing ? Theme.paint(role, scheme).fill : Theme.separator(scheme),
                    lineWidth: turn.phase.isCapturing ? 1.5 : 1
                )
        )
        .accessibilityElement(children: .contain)
        .id(turn.id)
    }

    /// `F8` is neutral: no danger ink, no glyph. Everything else keeps its accent rail.
    private var accent: Color {
        turn.phase == .consentOff ? Theme.separator(scheme) : Theme.paint(role, scheme).fill
    }

    private var header: some View {
        HStack(spacing: 8) {
            LetterDisc(letter: turn.direction.speaker.letter, role: role, size: 26)
            Text(turn.direction.headerLine)
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.55)
                .foregroundStyle(Theme.inkTertiary(scheme))
            Spacer(minLength: 6)
            Text(turn.phase.isCapturing ? "now" : turn.startedAt.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.inkTertiary(scheme))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(turn.direction.accessibilitySentence)
    }

    @ViewBuilder
    private var sourceText: some View {
        if turn.hasSourceText {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                PronouncedText(
                    text: turn.sourceText,
                    language: turn.accessibilityLanguage,
                    fontSize: turn.isProvisional ? 20 : 17,
                    weight: .regular,
                    color: Theme.inkPrimary(scheme)
                )
                if turn.isProvisional {
                    PartialCaret(role: role, reduceMotion: reduceMotion)
                }
            }
        } else if turn.silenceHintVisible {
            Text(model.copy(.cardListeningPrompt))
                .font(.system(size: 17))
                .foregroundStyle(Theme.inkTertiary(scheme))
        } else if turn.phase.isCapturing {
            // §Delta 1: a partial-free ASR stage answers only after Stop, so the text line is
            // empty while the person speaks. Show the listening state instead of a blank card,
            // and say plainly when the transcript arrives. No placeholder words, ever.
            Text(model.listeningHint())
                .font(.system(size: 17))
                .foregroundStyle(Theme.inkTertiary(scheme))
        }
    }

    private func targetPanel(_ target: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(turn.direction.targetLanguageTag)
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.55)
                    .foregroundStyle(Theme.inkTertiary(scheme))
                Spacer()
                playControl
            }
            .frame(height: 38)

            PronouncedText(
                text: target,
                language: turn.targetAccessibilityLanguage,
                fontSize: typeSize.isAccessibilitySize ? 30 : 20,
                weight: .semibold,
                tracking: -0.35,
                color: Theme.inkPrimary(scheme)
            )
        }
        .padding(EdgeInsets(top: 7, leading: 12, bottom: 10, trailing: 12))
        .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(turn.direction.targetPanelAccessibilityLabel)
    }

    /// `T01` when an exact voice exists, `T02b` otherwise (§7.2). There is no cloud control any
    /// more: the local pipeline has no broker TTS, so a missing voice offers text plus local
    /// instructions and never a network round trip (`QCD-105`). The play control keeps its 44 pt
    /// hit rect in every case.
    @ViewBuilder
    private var playControl: some View {
        Button {
            if voice == .exact { model.play(turnID: turn.id) }
        } label: {
            Image(systemName: turn.audio == .playing ? "pause.fill" : (voice == .exact ? "play.fill" : "speaker.slash"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(canPlay ? Theme.paint(role, scheme).fill : Theme.inkSecondary(scheme))
                .frame(width: 38, height: 38)
                .background(Theme.card(scheme), in: Circle())
                .overlay(Circle().strokeBorder(Theme.borderControl(scheme), lineWidth: 1))
                .contentShape(Circle().inset(by: -3))
        }
        .disabled(!canPlay)
        .frame(width: 44, height: 44)
        .accessibilityLabel(voice == .exact
                            ? turn.direction.playAccessibilityLabel
                            : model.copy(.a11yHintSpokenContent))
        .accessibilityValue(accessibilityValue())
        .accessibilityHint(voice == .exact ? "" : model.copy(.a11yHintSpokenContent))
    }

    private var canPlay: Bool {
        voice == .exact && (turn.audio != .unavailable || turn.phase == .done)
    }

    private func accessibilityValue() -> String {
        switch turn.audio {
        case .playing: return "Playing"
        case .preparing: return "Preparing"
        default: break
        }
        if voice == .exact { return "" }
        return "Unavailable"
    }

    /// The one footer line: `F1-failed`, `F1-cancelled`, `F2`, `F3`, `F6`, `F7`, `F8`.
    @ViewBuilder
    private var statusLine: some View {
        if let line = statusText {
            Text(line)
                .font(.system(size: 12.5))
                .foregroundStyle(turn.phase == .failed || turn.phase == .rejected ? Theme.paint(.danger, scheme).fill
                                 : Theme.inkSecondary(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusText: String? {
        switch turn.phase {
        case .failed:
            guard let failure = turn.failure else { return nil }
            if failure == .cancelledByUser { return model.copy(.cardCancelled) }
            let title = model.copy(failure.titleKey)
            let reason = turn.reasonKey.map(model.copy) ?? model.copy(failure.footerKey ?? .errorServiceUnavailable)
            return "\(title) · \(reason)"
        case .rejected:
            // `F7` keeps the card and says nothing was heard; `F6` names the recording.
            if let reason = turn.reasonKey { return model.copy(reason) }
            return model.copy(.cardFailed)
        case .incomplete:
            if let reason = turn.reasonKey { return model.copy(reason) }
            return turn.footer.map(model.copy)
        case .audioUnavailable:
            // §Delta 3: with no broker TTS a missing exact voice is a local, fixable condition —
            // the same complete result, plus the one place a voice can be added.
            if turn.audioUnavailableCause == .noLocalVoice { return model.noVoiceHint(for: turn) }
            return model.copy(.cardAudioUnavailable)
        case .consentOff:
            return model.copy(.errorConsentOff)
        default:
            if turn.stoppedAtCeiling { return model.copy(.cardStoppedAtOneMinute) }
            return turn.footer.map(model.copy)
        }
    }

    /// The one line that says what already left the device (`B06a`/`B06b`). Static text, 12 pt
    /// secondary, never a control.
    @ViewBuilder
    private var sentStateLine: some View {
        if let sent = turn.sentState, turn.phase == .failed || turn.phase == .incomplete {
            Text(model.copy(sent == .textSent ? .cardSentStateTextSent : .cardSentStateSpeechSent))
                .font(.system(size: Theme.size(.cardSecondary, typeSize)))
                .foregroundStyle(Theme.inkSecondary(scheme))
                .lineSpacing(Theme.lineSpacing(typeSize))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// `T02a`'s explanatory audio line. Text only, never a control (`§7.2`).
    @ViewBuilder
    private var audioLine: some View {
        if turn.phase == .done && voice == .missing {
            Text(model.copy(.cardNoVoice).replacingOccurrences(of: "%@", with: turn.direction.target.englishName))
                .font(.system(size: Theme.size(.cardSecondary, typeSize)))
                .foregroundStyle(Theme.inkSecondary(scheme))
                .lineSpacing(Theme.lineSpacing(typeSize))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if turn.phase == .failed || turn.phase == .rejected || turn.phase == .consentOff {
            HStack(spacing: 8) {
                Button(model.copy(.cardRetry)) { model.send(.retryTranslation(turn.id)) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .frame(minHeight: 44)
                    .disabled(!model.state.retryEnabled && turn.phase != .consentOff)
                    .accessibilityValue(model.state.retryEnabled || turn.phase == .consentOff
                                        ? "" : model.talkButtonValue)
                    .accessibilityHint(turn.phase == .consentOff ? model.copy(.a11yHintRetryConsentOff) : "")
                Spacer()
            }
            .font(.system(size: 13, weight: .semibold))
        } else if turn.cancelAffordanceVisible {
            HStack {
                Spacer()
                Button(model.copy(.cardCancel)) { model.send(.cancelTranslation(turn.id)) }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .frame(minHeight: 44)
            }
        }
    }
}

struct LetterDisc: View {
    let letter: String
    let role: Theme.Role
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let paint = Theme.paint(role, scheme)
        Text(letter)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(paint.ink)
            .frame(width: size, height: size)
            .background(paint.fill, in: Circle())
    }
}

struct PartialCaret: View {
    let role: Theme.Role
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var dim = false

    var body: some View {
        Rectangle()
            .fill(Theme.paint(role, scheme).fill)
            .frame(width: 2, height: 20)
            .opacity(reduceMotion ? 1 : (dim ? 0.2 : 1))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6).repeatForever(), value: dim)
            .onAppear { dim = reduceMotion ? false : true }
    }
}

struct TranslatingChip: View {
    let slow: Bool
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(model.copy(slow ? .cardStillTranslating : .cardTranslating))
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .overlay(Capsule().strokeBorder(Theme.separator(scheme), lineWidth: 1))
            .accessibilityElement(children: .combine)

            if slow {
                // base §4.4: no ETA, no percentage — and the copy says so explicitly.
                Text(model.copy(.cardSlowBody))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                    .lineLimit(2)
            }
        }
    }
}
