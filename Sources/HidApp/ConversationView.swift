import HidCore
import SwiftUI

/// §5.1–§5.3 Conversation screen: pair chip, trash, gear, turn list, dock.
struct ConversationView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLanguages = false
    @State private var showSettings = false
    @State private var showClearConfirmation = false
    @State private var showTyped = false

    private var state: AppState { model.state }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let banner = state.bannerSelection(model.machinePolicy).banner {
                    BannerView(banner: banner, model: model) {
                        model.send(.reachabilityChanged(.online))
                    }
                    .padding(.horizontal, Theme.pageMargin)
                    .padding(.top, 8)
                }

                turnList

                DockView(model: model, showTyped: $showTyped)
            }
            .background(Theme.appBackground(scheme).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showLanguages = true
                    } label: {
                        HStack(spacing: 4) {
                            Text("Magyar ⇄ Deutsch").font(.system(size: 14, weight: .semibold))
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Theme.card(scheme), in: Capsule())
                    }
                    .accessibilityLabel("Languages, Hungarian and German, button")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !state.turns.isEmpty {
                        Button {
                            showClearConfirmation = true
                        } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Clear conversation")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showLanguages) {
                LanguageSheetView(model: model)
            }
            .sheet(isPresented: $showTyped) {
                TypedFallbackView(model: model)
            }
            .navigationDestination(isPresented: $showSettings) {
                SettingsView(model: model)
            }
            .alert("Clear this conversation?", isPresented: $showClearConfirmation) {
                Button(model.copy(.cardCancel), role: .cancel) {}
                Button("Clear", role: .destructive) { model.send(.clearConfirmed) }
            } message: {
                Text(model.copy(.clearConfirmationBody))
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

/// §5.1 empty state. No Start button, no permission prompt, no sample conversation.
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
            Text("Magyar ⇄ Deutsch")
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.8)
                .foregroundStyle(Theme.inkPrimary(scheme))

            VStack(alignment: .leading, spacing: 12) {
                PairedRow(
                    language: .hungarian,
                    text: "Érintse meg a saját nyelvét, beszéljen, majd érintse meg a Stop gombot."
                )
                PairedRow(
                    language: .german,
                    text: "Tippen Sie auf Ihre Sprache, sprechen Sie, dann auf Stop."
                )
            }
            .padding(14)
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            Text("A beszélgetés nem kerül mentésre · Das Gespräch wird nicht gespeichert")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.inkTertiary(scheme))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// §6.1 turn card.
struct TurnCardView: View {
    let turn: Turn
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var role: Theme.Role {
        turn.direction.speaker == .a ? .speakerA : .speakerB
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(Theme.paint(role, scheme).fill)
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
                if let footer = footerText {
                    Text(footer)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                }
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
        } else if turn.phase.isCapturing {
            // §Delta 1: a partial-free ASR stage answers only after Stop, so the text line is
            // empty while the person speaks. Show the listening state instead of a blank card,
            // and say plainly when the transcript arrives. No placeholder words, ever.
            Text(turn.silenceHintVisible ? model.copy(.cardListeningPrompt) : model.listeningHint())
                .font(.system(size: 17))
                .foregroundStyle(Theme.inkTertiary(scheme))
        } else if turn.silenceHintVisible {
            Text(model.copy(.cardListeningPrompt))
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
                ReplayControl(turn: turn, model: model)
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

    private var footerText: String? {
        switch turn.phase {
        case .failed:
            guard let failure = turn.failure else { return nil }
            if failure == .cancelledByUser {
                return model.copyEntry(.cardCancelledByUser).text
            }
            return model.copy(failure.titleKey) + " · " + model.copy(failure.footerKey ?? .errorServiceUnavailable)
        case .audioUnavailable:
            // §Delta 3: with no broker TTS a missing exact voice is a local, fixable condition —
            // the same complete result, plus the one place a voice can be added.
            if turn.audioUnavailableCause == .noLocalVoice {
                return model.noVoiceHint(for: turn)
            }
            return model.copy(.cardAudioUnavailable)
        case .incomplete:
            return turn.footer.map(model.copy)
        default:
            if turn.stoppedAtCeiling { return model.copy(.cardStoppedAtOneMinute) }
            return turn.footer.map(model.copy)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if turn.phase == .failed || turn.phase == .rejected {
            HStack(spacing: 8) {
                Button(model.copy(.cardRetry)) { model.send(.retryTranslation(turn.id)) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                Button(model.copy(.cardCancel)) {}
                    .buttonStyle(.bordered)
                Spacer()
            }
            .font(.system(size: 13, weight: .semibold))
        } else if turn.cancelAffordanceVisible {
            HStack {
                Spacer()
                Button(model.copy(.cardCancel)) { model.send(.cancelTranslation(turn.id)) }
                    .buttonStyle(.bordered)
                    // §12.7: 34 pt visual + ≥10 pt slop keeps the target ≥44 pt (gap N3/P6).
                    .controlSize(.regular)
                    .contentShape(Rectangle())
            }
        }
    }
}

/// §6.4 replay control.
struct ReplayControl: View {
    let turn: Turn
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var isPlaying: Bool { turn.audio == .playing }

    var body: some View {
        Button {
            isPlaying ? model.send(.pauseTapped) : model.send(.playTapped(turn.id))
        } label: {
            Image(systemName: glyph)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(turn.audio == .unavailable
                                 ? Theme.inkSecondary(scheme)
                                 : Theme.paint(turn.direction.speaker == .a ? .speakerA : .speakerB, scheme).fill)
                .frame(width: 38, height: 38)
                .background(Theme.card(scheme), in: Circle())
                .overlay(Circle().strokeBorder(Theme.borderControl(scheme), lineWidth: 1))
                // 38 pt visual + 3 pt slop = 44 pt hit area (§6.4).
                .contentShape(Circle().inset(by: -3))
        }
        .disabled(turn.audio == .unavailable)
        .frame(width: 44, height: 44)
        .accessibilityLabel(turn.direction.playAccessibilityLabel)
        .accessibilityValue(isPlaying ? "Playing" : "")
    }

    private var glyph: String {
        switch turn.audio {
        case .playing: "pause.fill"
        case .preparing: "ellipsis"
        case .unavailable: "speaker.slash"
        case .ready, .none: "play.fill"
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
            .overlay(
                Capsule().strokeBorder(Theme.separator(scheme), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)

            if slow {
                // §4.4: no ETA, no percentage — and the copy says so explicitly.
                Text(model.copy(.cardSlowBody))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                    .lineLimit(2)
            }
        }
    }
}

struct PairedRow: View {
    let language: Language
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(language.endonym)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 64, alignment: .leading)
                .foregroundStyle(Theme.inkSecondary(scheme))
            PronouncedText(
                text: text,
                language: language.locale,
                fontSize: 14,
                weight: .regular,
                color: Theme.inkPrimary(scheme)
            )
        }
    }
}

extension AppModel {
    /// The gap policy the machine was built with (B1–B6 provisional answers).
    var machinePolicy: SpecGapPolicy { policy }
}
