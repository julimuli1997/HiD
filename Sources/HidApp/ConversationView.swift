import HidCore
import SwiftUI

/// §5.1–§5.3 Conversation screen, read as a chat: a white thread, bubbles that hug their
/// text, one bubble per turn, and a dock that owns every control.
///
/// The pair identity moved from a leading chip to the nav title, so the screen has one
/// centred identity instead of a left-weighted header.
struct ConversationView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLanguages = false
    @State private var showSettings = false
    @State private var showClearConfirmation = false
    @State private var showTyped = false

    private var state: AppState { model.state }
    private var pairTitle: String { "\(Language.hungarian.endonym) ⇄ \(Language.german.endonym)" }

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

                thread

                DockView(model: model, showTyped: $showTyped)
            }
            .background(Theme.thread(scheme).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button {
                        showLanguages = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(pairTitle).font(.system(size: 17, weight: .semibold))
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                        }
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
    private var thread: some View {
        if state.turns.isEmpty {
            EmptyConversationView(model: model)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(state.turns.enumerated()), id: \.element.id) { index, turn in
                            if showsSeparator(at: index) {
                                Text(separatorText(turn.startedAt))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Theme.inkTertiary(scheme))
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, index == 0 ? 6 : 14)
                                    .padding(.bottom, 2)
                                    .accessibilityHidden(true)
                            }
                            TurnBubbleView(turn: turn, model: model, tail: isLastInRun(index))
                                .id(turn.id)
                        }
                    }
                    .padding(.horizontal, Theme.pageMargin)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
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

    /// A chat shows a time separator when the thread resumes after a pause; the first turn
    /// always gets one so the thread carries a date.
    private func showsSeparator(at index: Int) -> Bool {
        guard index > 0 else { return true }
        return state.turns[index].startedAt
            .timeIntervalSince(state.turns[index - 1].startedAt) > Theme.separatorGap
    }

    /// Only the last bubble of a speaker's run carries the tail, as in Messages.
    private func isLastInRun(_ index: Int) -> Bool {
        guard index + 1 < state.turns.count else { return true }
        return state.turns[index + 1].direction.speaker != state.turns[index].direction.speaker
    }

    private func separatorText(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Today \(time)" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - bubble outline

/// A rounded bubble with the tail Messages draws: three 20 pt corners, the tail corner
/// squared to 6 pt, and an 8 × 16 pt flare that leaves the body.
///
/// The path is built from sampled arc points rather than `addArc`: SwiftUI's arc direction
/// flips with the flipped y-axis, and a corner drawn the wrong way round is a visible notch.
struct BubbleShape: Shape {
    let isOut: Bool
    var tail: Bool = true

    func path(in rect: CGRect) -> Path {
        let r = Theme.bubbleRadius
        let tr = tail ? Theme.bubbleTailRadius : r
        let tw = tail ? Theme.bubbleTailWidth : 0
        let th = Theme.bubbleTailHeight
        let x0 = rect.minX, x1 = rect.maxX, y0 = rect.minY, y1 = rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: x0 + r, y: y0))
        p.addLine(to: CGPoint(x: x1 - r, y: y0))
        arc(&p, center: CGPoint(x: x1 - r, y: y0 + r), r: r, from: .pi * 1.5, to: .pi * 2)

        if isOut {
            p.addLine(to: CGPoint(x: x1, y: y1 - tr))
            if tail {
                // Out of the vertical edge, not across the corner: a control point on the
                // bottom line leaves a step where the side meets the flare.
                p.addCurve(to: CGPoint(x: x1 + tw, y: y1),
                           control1: CGPoint(x: x1, y: y1 - 6),
                           control2: CGPoint(x: x1 + tw - 2, y: y1 - 2))
                p.addCurve(to: CGPoint(x: x1 - 6, y: y1),
                           control1: CGPoint(x: x1 + tw - 2, y: y1),
                           control2: CGPoint(x: x1 - 2, y: y1))
            } else {
                arc(&p, center: CGPoint(x: x1 - r, y: y1 - r), r: r, from: 0, to: .pi * 0.5)
            }
            p.addLine(to: CGPoint(x: x0 + r, y: y1))
            arc(&p, center: CGPoint(x: x0 + r, y: y1 - r), r: r, from: .pi * 0.5, to: .pi)
        } else {
            p.addLine(to: CGPoint(x: x1, y: y1 - r))
            arc(&p, center: CGPoint(x: x1 - r, y: y1 - r), r: r, from: 0, to: .pi * 0.5)
            if tail {
                p.addLine(to: CGPoint(x: x0 + 6, y: y1))
                p.addCurve(to: CGPoint(x: x0 - tw, y: y1),
                           control1: CGPoint(x: x0 + 2, y: y1),
                           control2: CGPoint(x: x0 - tw + 2, y: y1))
                p.addCurve(to: CGPoint(x: x0, y: y1 - th),
                           control1: CGPoint(x: x0 - tw + 2, y: y1 - 2),
                           control2: CGPoint(x: x0, y: y1 - 6))
            } else {
                p.addLine(to: CGPoint(x: x0 + r, y: y1))
                arc(&p, center: CGPoint(x: x0 + r, y: y1 - r), r: r, from: .pi * 0.5, to: .pi)
            }
        }

        p.addLine(to: CGPoint(x: x0, y: y0 + r))
        arc(&p, center: CGPoint(x: x0 + r, y: y0 + r), r: r, from: .pi, to: .pi * 1.5)
        p.closeSubpath()
        return p
    }

    private func arc(_ p: inout Path, center c: CGPoint, r: CGFloat,
                     from a0: CGFloat, to a1: CGFloat) {
        let steps = 8
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let a = a0 + (a1 - a0) * t
            p.addLine(to: CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
        }
    }
}

// MARK: - one turn, as a bubble

/// §6.1 turn, drawn as one chat bubble: translation 18 pt, hairline, original 14 pt.
struct TurnBubbleView: View {
    let turn: Turn
    @Bindable var model: AppModel
    let tail: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var role: Theme.Role { turn.direction.speaker == .a ? .speakerA : .speakerB }
    private var isOut: Bool { turn.direction.speaker == .b }

    /// 300 pt bubble − 2 × 14 pt padding.
    private var measure: CGFloat { Theme.bubbleMaxWidth - 28 }

    var body: some View {
        VStack(alignment: isOut ? .trailing : .leading, spacing: 4) {
            Text(turn.direction.headerLine)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.55)
                .foregroundStyle(Theme.inkTertiary(scheme))
                .padding(.horizontal, 12)
                .accessibilityElement()
                .accessibilityLabel(turn.direction.accessibilitySentence)

            bubble

            caption
        }
        .frame(maxWidth: .infinity, alignment: isOut ? .trailing : .leading)
        .padding(.top, Theme.bubbleGap)
        .accessibilityElement(children: .contain)
    }

    // MARK: bubble body

    @ViewBuilder
    private var bubble: some View {
        switch turn.phase {
        case .listening:
            listeningBubble
        case .translating, .slowTranslating:
            translatingBubble
        case .failed, .rejected:
            failedBubble
        default:
            contentBubble
        }
    }

    /// Both languages in one bubble. The translation leads because that is the line the
    /// other person reads; the original stays full size below it, never clamped.
    private var contentBubble: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let target = turn.targetText, !target.isEmpty {
                PronouncedText(
                    text: target,
                    language: turn.direction.targetLocale,
                    fontSize: typeSize.isAccessibilitySize ? 22 : 18,
                    weight: .semibold,
                    tracking: -0.32,
                    color: Theme.bubbleInk(role, scheme)
                )
                .frame(maxWidth: measure, alignment: .leading)

                if turn.hasSourceText {
                    Rectangle()
                        .fill(Theme.bubbleHairline(role, scheme))
                        .frame(height: 1)
                        .padding(.vertical, 7)
                }
            }

            if turn.hasSourceText {
                HStack(alignment: .bottom, spacing: 3) {
                    PronouncedText(
                        text: turn.sourceText,
                        language: turn.direction.sourceLocale,
                        fontSize: typeSize.isAccessibilitySize ? 17 : 14,
                        weight: .regular,
                        color: Theme.bubbleOriginalInk(role, scheme)
                    )
                    .frame(maxWidth: measure - (replayAvailable ? 36 : 0), alignment: .leading)

                    if turn.isProvisional {
                        PartialCaret(role: role, reduceMotion: reduceMotion)
                            .padding(.bottom, 1)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 11)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleFill(role, scheme))
        }
        .overlay(alignment: .bottomTrailing) {
            if replayAvailable {
                ReplayControl(turn: turn, model: model, role: role)
                    .padding(.trailing, 5)
                    .padding(.bottom, -5)
            }
        }
    }

    /// Nothing said yet: a dashed, tinted ghost so an empty turn is never a solid bubble.
    /// A placeholder is the one bubble that keeps the full measure — it stands in for the
    /// message that is about to arrive.
    @ViewBuilder
    private var listeningBubble: some View {
        if turn.hasSourceText {
            HStack(alignment: .bottom, spacing: 3) {
                PronouncedText(
                    text: turn.sourceText,
                    language: turn.direction.sourceLocale,
                    fontSize: 17,
                    weight: .regular,
                    color: Theme.bubbleInk(role, scheme)
                )
                .frame(maxWidth: measure, alignment: .leading)

                PartialCaret(role: role, reduceMotion: reduceMotion)
                    .padding(.bottom, 1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .fixedSize(horizontal: true, vertical: false)
            .background {
                BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleFill(role, scheme))
            }
        } else {
            Text(turn.silenceHintVisible ? model.copy(.cardListeningPrompt) : model.listeningHint())
                .font(.system(size: 14))
                .foregroundStyle(Theme.inkSecondary(scheme))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: measure, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background {
                    BubbleShape(isOut: isOut, tail: tail)
                        .fill(Theme.bubbleGhostFill(scheme))
                }
                .overlay {
                    BubbleShape(isOut: isOut, tail: tail)
                        .stroke(
                            Theme.bubbleGhostBorder(scheme),
                            style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                        )
                }
        }
    }

    /// The words are frozen; the translation slot holds the typing indicator until it lands.
    private var translatingBubble: some View {
        VStack(alignment: .leading, spacing: 0) {
            PronouncedText(
                text: turn.sourceText,
                language: turn.direction.sourceLocale,
                fontSize: 17,
                weight: .regular,
                color: Theme.bubbleInk(role, scheme)
            )
            .frame(maxWidth: measure, alignment: .leading)

            Rectangle()
                .fill(Theme.bubbleHairline(role, scheme))
                .frame(height: 1)
                .padding(.vertical, 7)

            TypingDots(reduceMotion: reduceMotion, ink: Theme.bubbleOriginalInk(role, scheme))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 11)
        .fixedSize(horizontal: true, vertical: false)
        .background {
            BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleFill(role, scheme))
        }
    }

    /// F1 / F6: the utterance is kept, but nobody claims it was translated.
    private var failedBubble: some View {
        Text(turn.hasSourceText ? turn.sourceText : model.copy(.cardNotTranslated))
            .font(.system(size: 15))
            .foregroundStyle(Theme.inkSecondary(scheme))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: measure, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                BubbleShape(isOut: isOut, tail: tail).fill(Theme.panel(scheme))
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.paint(.danger, scheme).fill)
                    .offset(x: 6, y: -6)
                    .accessibilityHidden(true)
            }
    }

    // MARK: footer line

    @ViewBuilder
    private var caption: some View {
        switch turn.phase {
        case .translating, .slowTranslating:
            HStack(spacing: 8) {
                Text(model.copy(turn.phase == .slowTranslating ? .cardStillTranslating : .cardTranslating))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                if turn.cancelAffordanceVisible {
                    Button(model.copy(.cardCancel)) { model.send(.cancelTranslation(turn.id)) }
                        .font(.system(size: 11, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.inkPrimary(scheme))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 12)

        case .failed, .rejected:
            HStack(spacing: 8) {
                Text(failureLine)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.paint(.danger, scheme).fill)
                    .fixedSize(horizontal: false, vertical: true)
                if turn.failure != .cancelledByUser {
                    Button(model.copy(.cardRetry)) { model.send(.retryTranslation(turn.id)) }
                        .font(.system(size: 11, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.inkPrimary(scheme))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 12)

        default:
            if let line = footerLine {
                Text(line)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
        }
    }

    private var replayAvailable: Bool {
        turn.phase == .done || turn.phase == .audioUnavailable || turn.phase == .incomplete
    }

    private var failureLine: String {
        guard let failure = turn.failure else { return model.copy(.cardNotTranslated) }
        if failure == .cancelledByUser { return model.copyEntry(.cardCancelledByUser).text }
        let reason = failure.footerKey.map { model.copy($0) } ?? model.copy(.errorServiceUnavailable)
        return model.copy(failure.titleKey) + " · " + reason
    }

    private var footerLine: String? {
        switch turn.phase {
        case .audioUnavailable:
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
}

/// §6.4 replay control, sized for a bubble corner: 30 pt disc, 44 pt target.
struct ReplayControl: View {
    let turn: Turn
    @Bindable var model: AppModel
    let role: Theme.Role
    @Environment(\.colorScheme) private var scheme

    private var isPlaying: Bool { turn.audio == .playing }

    var body: some View {
        Button {
            isPlaying ? model.send(.pauseTapped) : model.send(.playTapped(turn.id))
        } label: {
            Image(systemName: glyph)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(turn.audio == .unavailable
                                 ? Theme.bubbleOriginalInk(role, scheme)
                                 : Theme.bubbleInk(role, scheme))
                .frame(width: 30, height: 30)
                .background(Theme.bubbleControl(role, scheme), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(turn.audio == .unavailable)
        .accessibilityLabel(turn.direction.playAccessibilityLabel)
        .accessibilityValue(isPlaying ? "Playing" : "")
    }

    private var glyph: String {
        switch turn.audio {
        case .playing: "pause.fill"
        case .preparing: "ellipsis"
        case .unavailable: "speaker.slash.fill"
        case .ready, .none: "play.fill"
        }
    }
}

/// The three-dot "translation is being typed" indicator, drawn in the bubble's own ink.
struct TypingDots: View {
    let reduceMotion: Bool
    let ink: Color
    @State private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(ink)
                    .frame(width: 7, height: 7)
                    .opacity(animating ? 1 : 0.35)
                    .animation(
                        reduceMotion ? nil
                            : .easeInOut(duration: 0.6).repeatForever(autoreverses: true).delay(Double(i) * 0.18),
                        value: animating
                    )
            }
        }
        .frame(height: 12)
        .onAppear { animating = true }
        .accessibilityHidden(true)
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
            Text("\(Language.hungarian.endonym) ⇄ \(Language.german.endonym)")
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
            // The thread is white now, so the instruction card borrows the panel fill.
            .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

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
            .fill(Theme.bubbleInk(role, scheme))
            .frame(width: 2, height: 16)
            .opacity(reduceMotion ? 1 : (dim ? 0.2 : 1))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6).repeatForever(), value: dim)
            .onAppear { dim = reduceMotion ? false : true }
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
