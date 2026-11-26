import HidCore
import SwiftUI

/// §5.1–§5.3 Conversation screen, read as a chat: a white thread, one bubble per turn, the
/// translation first, and a dock that owns every control.
///
/// Design intent: `docs/DESIGN-CHAT-WINDOW.md` (owner decision 2026-11-26, mock
/// `docs/design/chat-window/mock.html`, picked shape `frames/chat-stacked.png`). The pair
/// identity moved from a leading chip to the nav title, so the screen has one centred identity
/// instead of a left-weighted header. The bubble *is* the surface now, so the page background is
/// `Theme.thread`, not the grouped grey.
struct ConversationView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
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

                thread

                DockView(model: model)
            }
            .background(Theme.thread(scheme).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The pair chip moved from the leading slot to the title (design §Scope): one
                // centred identity, and the two trailing actions keep their 44 pt boxes.
                ToolbarItem(placement: .principal) {
                    Button {
                        showLanguages = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(model.copy(.pairChip))
                                .font(.system(size: 17, weight: .semibold))
                                .tracking(-0.25)
                                .foregroundStyle(Theme.inkPrimary(scheme))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.inkSecondary(scheme))
                        }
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

    // MARK: - the thread

    @ViewBuilder
    private var thread: some View {
        if state.turns.isEmpty {
            EmptyConversationView(model: model)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(state.turns.indices, id: \.self) { index in
                            turnRow(at: index)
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

    /// One bubble: the optional time separator, then the turn itself. Spacing is carried by the
    /// bubble (`2 pt` inside a speaker's run, `10 pt` between speakers), never by the stack.
    private func turnRow(at index: Int) -> some View {
        let turn = state.turns[index]
        return VStack(alignment: .leading, spacing: 0) {
            if showsTimeSeparator(at: index) {
                TimeSeparatorLabel(text: separatorText(turn.startedAt),
                                   topPadding: index == 0 ? 6 : 14)
            }
            TurnCardView(turn: turn,
                         model: model,
                         tail: isLastOfRun(at: index),
                         gapBefore: gapBefore(index))
                .id(turn.id)
        }
    }

    /// A chat shows a time separator when the thread resumes after a pause; the first turn always
    /// gets one so the thread carries a date.
    private func showsTimeSeparator(at index: Int) -> Bool {
        guard index > 0 else { return true }
        return state.turns[index].startedAt
            .timeIntervalSince(state.turns[index - 1].startedAt) > Theme.separatorGap
    }

    /// Only the last bubble of a speaker's run carries the tail, as in Messages.
    private func isLastOfRun(at index: Int) -> Bool {
        guard index + 1 < state.turns.count else { return true }
        return state.turns[index + 1].direction.speaker != state.turns[index].direction.speaker
    }

    private func gapBefore(_ index: Int) -> CGFloat {
        guard index > 0 else { return Theme.bubbleGap }
        return state.turns[index].direction.speaker == state.turns[index - 1].direction.speaker
            ? Theme.bubbleRunGap
            : Theme.bubbleGap
    }

    private func separatorText(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Today \(time)" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - bubble outline

/// A rounded bubble with the tail Messages draws: three 20 pt corners, the tail corner squared to
/// 6 pt, and an 8 × 16 pt flare that leaves the body.
///
/// The path is built from sampled arc points rather than `addArc`: SwiftUI's arc direction flips
/// with the flipped y-axis, and a corner drawn the wrong way round is a visible notch. The numbers
/// were rasterised at 3× into `docs/design/chat-window/frames/` before they went into Swift.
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
                // Out of the vertical edge, not across the corner: a control point on the bottom
                // line leaves a step where the side meets the flare.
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

/// 11 pt / 500 tertiary, centred, no pill and no rule: "Today 12:04" before the first turn and
/// after any pause longer than `Theme.separatorGap`.
struct TimeSeparatorLabel: View {
    let text: String
    let topPadding: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.inkTertiary(scheme))
            .frame(maxWidth: .infinity)
            .padding(.top, topPadding)
            .padding(.bottom, 2)
            .accessibilityHidden(true)
    }
}

// MARK: - one turn, as a bubble

/// §6.1 turn, drawn as one chat bubble: translation 18 pt, hairline, original 14 pt, replay disc.
///
/// This is the lane's `TurnCardView` re-cut on the bubble surface: the state machine, the copy
/// keys, the retry gating and the accessibility strings are the ones the shipped 1.1 (6) lane
/// uses — only the surface changed from a card on a grouped page to a bubble on the thread.
struct TurnCardView: View {
    let turn: Turn
    @Bindable var model: AppModel
    /// Only the last bubble of a speaker's run carries the tail (Messages convention).
    var tail: Bool = true
    /// 2 pt inside a run of the same speaker, 10 pt between speakers.
    var gapBefore: CGFloat = Theme.bubbleGap
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var role: Theme.Role { turn.direction.speaker == .a ? .speakerA : .speakerB }
    private var isOut: Bool { turn.direction.speaker == .b }
    private var voice: LocalVoice { model.localVoice(for: turn.direction.target) }
    /// 300 pt bubble − 2 × 14 pt insets.
    private var measure: CGFloat { Theme.bubbleMaxWidth - 28 }
    /// Room kept free on the original line for the 30 pt replay disc.
    private let replayRoom: CGFloat = 36
    private var hasTarget: Bool { !(turn.targetText ?? "").isEmpty }
    private var replayVisible: Bool {
        turn.phase == .done || turn.phase == .audioUnavailable || turn.phase == .incomplete
    }

    var body: some View {
        VStack(alignment: isOut ? .trailing : .leading, spacing: 4) {
            directionTag
            bubble
            caption
        }
        .frame(maxWidth: .infinity, alignment: isOut ? .trailing : .leading)
        .padding(.top, gapBefore)
        .accessibilityElement(children: .contain)
    }

    /// The tag reads the **direction**, not the speaker (`MAGYAR → DEUTSCH`): the bubble leads with
    /// the translation, so a tag naming only the source language would contradict its own content.
    private var directionTag: some View {
        Text(turn.direction.headerLine)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.55)
            .foregroundStyle(Theme.inkTertiary(scheme))
            .padding(.horizontal, 12)
            .accessibilityElement()
            .accessibilityLabel(turn.direction.accessibilitySentence)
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
            mutedBubble(text: turn.hasSourceText ? turn.sourceText : model.copy(.cardNotTranslated),
                        language: turn.hasSourceText ? turn.direction.sourceLocale : nil,
                        bang: true)
        case .consentOff:
            // `F8` is neutral: no danger ink, no glyph. It only holds the utterance if there is one.
            if turn.hasSourceText {
                mutedBubble(text: turn.sourceText,
                            language: turn.direction.sourceLocale,
                            bang: false)
            }
        default:
            contentBubble
        }
    }

    /// Both languages in one bubble. The translation leads because that is the line the other
    /// person reads; the original stays full size below it, never clamped.
    @ViewBuilder
    private var contentBubble: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasTarget {
                PronouncedText(
                    text: turn.targetText ?? "",
                    language: turn.direction.targetLocale,
                    fontSize: typeSize.isAccessibilitySize ? 22 : 18,
                    weight: .semibold,
                    tracking: -0.32,
                    color: Theme.bubbleInk(role, scheme)
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: measure, alignment: .leading)
                // The rule spans the translation — the primary line, and in practice the longest.
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) {
                    // Only a rule between two lines: with no original there is nothing to divide.
                    if turn.hasSourceText {
                        Rectangle()
                            .fill(Theme.bubbleHairline(role, scheme))
                            .frame(height: 1)
                            .accessibilityHidden(true)
                    }
                }
            }

            if turn.hasSourceText {
                sourceRow(original: hasTarget)
                    .padding(.top, hasTarget ? 7 : 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 11)
        .background {
            BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleFill(role, scheme))
        }
        .overlay(alignment: isOut ? .bottomTrailing : .bottomLeading) {
            if replayVisible {
                ReplayDisc(turn: turn, model: model, role: role)
                    .padding(.horizontal, 5)
                    .padding(.bottom, -5)
            }
        }
    }

    /// The original utterance, with the caret while it is still provisional. The row keeps the
    /// disc's height so the disc sits inside the bubble instead of over the hairline.
    private func sourceRow(original: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            PronouncedText(
                text: turn.sourceText,
                language: turn.direction.sourceLocale,
                fontSize: original ? (typeSize.isAccessibilitySize ? 17 : 14) : 17,
                weight: .regular,
                // The design pins the original line at 14 / 400 / −0.1 tracking.
                tracking: original ? -0.1 : 0,
                color: original ? Theme.bubbleOriginalInk(role, scheme) : Theme.bubbleInk(role, scheme)
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: measure - (replayVisible ? replayRoom : 0), alignment: .leading)

            if turn.isProvisional {
                PartialCaret(role: role, reduceMotion: reduceMotion).padding(.bottom, 1)
            }
        }
        .frame(minHeight: replayVisible ? 30 : 0, alignment: .bottom)
    }

    /// Nothing said yet: a dashed, tinted ghost so an empty turn is never a solid bubble. A
    /// placeholder is the one bubble that keeps the full measure — it stands in for the message
    /// that is about to arrive.
    @ViewBuilder
    private var listeningBubble: some View {
        if turn.hasSourceText {
            HStack(alignment: .bottom, spacing: 3) {
                PronouncedText(
                    text: turn.sourceText,
                    language: turn.direction.sourceLocale,
                    fontSize: typeSize.isAccessibilitySize ? 20 : 17,
                    weight: .regular,
                    color: Theme.bubbleInk(role, scheme)
                )
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: measure, alignment: .leading)

                PartialCaret(role: role, reduceMotion: reduceMotion).padding(.bottom, 1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleFill(role, scheme))
            }
        } else {
            Text(turn.silenceHintVisible ? model.copy(.cardListeningPrompt) : model.listeningHint())
                .font(.system(size: typeSize.isAccessibilitySize ? 17 : 15))
                .foregroundStyle(Theme.inkSecondary(scheme))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: measure, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background {
                    BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleGhostFill(scheme))
                }
                .overlay {
                    BubbleShape(isOut: isOut, tail: tail)
                        .stroke(Theme.bubbleGhostBorder(scheme),
                                style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
        }
    }

    /// The words are frozen; the translation slot holds the typing indicator until it lands.
    private var translatingBubble: some View {
        VStack(alignment: .leading, spacing: 0) {
            PronouncedText(
                text: turn.sourceText,
                language: turn.direction.sourceLocale,
                fontSize: typeSize.isAccessibilitySize ? 20 : 17,
                weight: .regular,
                color: Theme.bubbleInk(role, scheme)
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: measure, alignment: .leading)

            Rectangle()
                .fill(Theme.bubbleHairline(role, scheme))
                .frame(height: 1)
                .padding(.vertical, 7)
                .accessibilityHidden(true)

            TypingDots(reduceMotion: reduceMotion, ink: Theme.bubbleOriginalInk(role, scheme))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 11)
        .background {
            BubbleShape(isOut: isOut, tail: tail).fill(Theme.bubbleFill(role, scheme))
        }
    }

    /// `F1`/`F6`/`F8`: the utterance is kept, but nobody claims it was translated. Neutral surface,
    /// secondary ink, and — for a failure — one red bang on the outer top corner.
    private func mutedBubble(text: String, language: String?, bang: Bool) -> some View {
        Group {
            if let language {
                PronouncedText(text: text, language: language,
                               fontSize: typeSize.isAccessibilitySize ? 17 : 15,
                               weight: .regular,
                               color: Theme.inkSecondary(scheme))
            } else {
                Text(text)
                    .font(.system(size: typeSize.isAccessibilitySize ? 17 : 15))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: measure, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            BubbleShape(isOut: isOut, tail: tail).fill(Theme.panel(scheme))
        }
        .overlay(alignment: isOut ? .topTrailing : .topLeading) {
            if bang {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.paint(.danger, scheme).fill)
                    .offset(x: isOut ? 6 : -6, y: -6)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: footer line

    @ViewBuilder
    private var caption: some View {
        if hasCaption {
            VStack(alignment: isOut ? .trailing : .leading, spacing: 3) {
                switch turn.phase {
                case .translating, .slowTranslating:
                    translatingCaption
                case .failed, .rejected:
                    failureCaption(ink: Theme.paint(.danger, scheme).fill)
                case .consentOff:
                    failureCaption(ink: Theme.inkSecondary(scheme))
                default:
                    if let line = footerText {
                        captionText(line, ink: Theme.inkSecondary(scheme))
                    }
                }
                if let sent = sentStateText {
                    captionText(sent, ink: Theme.inkSecondary(scheme))
                }
            }
            .padding(.horizontal, 12)
            // The footer sits inside the bubble's own column, never wider than it: a long
            // failure line wraps at 300 instead of stretching the whole card.
            .frame(maxWidth: Theme.bubbleMaxWidth, alignment: isOut ? .trailing : .leading)
        }
    }

    private var hasCaption: Bool {
        switch turn.phase {
        case .translating, .slowTranslating, .failed, .rejected, .consentOff:
            return true
        default:
            return footerText != nil || sentStateText != nil
        }
    }

    private func captionText(_ text: String, ink: Color) -> some View {
        Text(text)
            .font(.system(size: Theme.size(.cardSecondary, typeSize)))
            .lineSpacing(Theme.lineSpacing(typeSize))
            .foregroundStyle(ink)
            .multilineTextAlignment(isOut ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var translatingCaption: some View {
        // base §4.4: no ETA, no percentage — and the slow body says so explicitly.
        if turn.phase == .slowTranslating {
            captionText(model.copy(.cardSlowBody), ink: Theme.inkSecondary(scheme))
        }
        HStack(spacing: 8) {
            Text(model.copy(turn.phase == .slowTranslating ? .cardStillTranslating : .cardTranslating))
                .font(.system(size: Theme.size(.cardSecondary, typeSize)))
                .foregroundStyle(Theme.inkSecondary(scheme))
            if turn.cancelAffordanceVisible {
                Button(model.copy(.cardCancel)) { model.send(.cancelTranslation(turn.id)) }
                    .font(.system(size: Theme.size(.cardSecondary, typeSize), weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.inkPrimary(scheme))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
    }

    /// The one footer line for a dead turn: `F1-failed`, `F1-cancelled`, `F2`, `F7`, `F8`. The
    /// text is the lane's tested `statusText`; only the surface moved.
    private func failureCaption(ink: Color) -> some View {
        HStack(spacing: 8) {
            captionText(statusText ?? model.copy(.cardFailed), ink: ink)
            if turn.failure != .cancelledByUser {
                Button(model.copy(.cardRetry)) { model.send(.retryTranslation(turn.id)) }
                    .font(.system(size: Theme.size(.cardSecondary, typeSize), weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.inkPrimary(scheme))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .disabled(!model.state.retryEnabled && turn.phase != .consentOff)
                    .accessibilityValue(model.state.retryEnabled || turn.phase == .consentOff
                                        ? "" : model.talkButtonValue)
                    .accessibilityHint(turn.phase == .consentOff
                                       ? model.copy(.a11yHintRetryConsentOff) : "")
            }
        }
    }

    /// `T02a`'s explanatory line when a complete result has no exact installed voice; otherwise
    /// the lane's `statusText`.
    private var footerText: String? {
        if turn.phase == .done && voice == .missing {
            return model.copy(.cardNoVoice)
                .replacingOccurrences(of: "%@", with: turn.direction.target.englishName)
        }
        return statusText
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

    /// The one line that says what already left the device (`B06a`/`B06b`). Static text, never a
    /// control.
    private var sentStateText: String? {
        guard let sent = turn.sentState,
              turn.phase == .failed || turn.phase == .incomplete else { return nil }
        return model.copy(sent == .textSent ? .cardSentStateTextSent : .cardSentStateSpeechSent)
    }
}

/// §6.4 replay control, sized for a bubble corner: a 30 pt disc inside a 44 pt target, 5 pt in
/// from the bubble's trailing edge and bottom-flush — the extra 7 pt each way is the target's
/// slack. Nothing is faded to signal disabled: the slashed speaker plus the footer carry it.
struct ReplayDisc: View {
    let turn: Turn
    @Bindable var model: AppModel
    let role: Theme.Role
    @Environment(\.colorScheme) private var scheme

    private var voice: LocalVoice { model.localVoice(for: turn.direction.target) }
    private var isPlaying: Bool { turn.audio == .playing }
    private var canPlay: Bool {
        voice == .exact && (turn.audio != .unavailable || turn.phase == .done)
    }

    var body: some View {
        Button {
            if isPlaying { model.pausePlayback() } else { model.play(turnID: turn.id) }
        } label: {
            Image(systemName: glyph)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(turn.audio == .unavailable
                                 ? Theme.bubbleOriginalInk(role, scheme)
                                 : Theme.bubbleInk(role, scheme))
                .frame(width: 30, height: 30)
                .background(Theme.bubbleControl(role, scheme), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .disabled(!canPlay)
        .accessibilityLabel(voice == .exact
                            ? turn.direction.playAccessibilityLabel
                            : model.copy(.a11yHintSpokenContent))
        .accessibilityValue(accessibilityValue())
        .accessibilityHint(voice == .exact ? "" : model.copy(.a11yHintSpokenContent))
    }

    private var glyph: String {
        if voice != .exact { return "speaker.slash.fill" }
        switch turn.audio {
        case .playing: return "pause.fill"
        case .preparing: return "ellipsis"
        case .unavailable: return "speaker.slash.fill"
        case .ready, .none: return "play.fill"
        }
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
}

/// The three-dot "translation is being typed" indicator, drawn in the bubble's own ink.
struct TypingDots: View {
    let reduceMotion: Bool
    let ink: Color
    @State private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(ink)
                    .frame(width: 7, height: 7)
                    .opacity(animating ? 1 : 0.35)
                    .animation(
                        reduceMotion ? nil
                            : .easeInOut(duration: 0.6)
                                .repeatForever(autoreverses: true)
                                .delay(Double(index) * 0.18),
                        value: animating
                    )
            }
        }
        .frame(height: 12)
        .onAppear { animating = true }
        .accessibilityHidden(true)
    }
}

// MARK: - empty state

/// §5.1 empty state: the two instructions both speakers can read, no Start button. Unchanged from
/// the lane except the instruction card, which moved from `Theme.card` to `Theme.panel`: a white
/// card on a white thread is invisible (design §Scope).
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
            .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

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

/// The provisional caret that follows a live transcript, in the bubble's own ink.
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
