import HidCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The banner slot: **one** banner, the highest-ranked true condition, replace-never-stack
/// (delta §1.5). Its copy, action and hint all come from the deck; nothing here invents a string.
struct BannerView: View {
    let banner: ConversationBanner
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Rectangle()
                .fill(paint.fill)
                .frame(width: 4)

            VStack(alignment: .leading, spacing: 7) {
                Text(model.copy(banner.titleKey))
                    .font(.system(size: Theme.size(.bannerTitle, typeSize), weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)

                if let bodyKey = banner.bodyKey {
                    Text(model.copy(bodyKey))
                        .font(.system(size: Theme.size(.bannerBody, typeSize)))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                        .lineSpacing(Theme.lineSpacing(typeSize))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let set = banner.pairedSet {
                    VStack(alignment: .leading, spacing: 6) {
                        PairedLine(language: .hungarian, text: model.paired(set, .hungarian))
                        PairedLine(language: .german, text: model.paired(set, .german))
                    }
                    .padding(.top, 2)
                }

                HStack(spacing: 10) {
                    if let actionKey = banner.actionKey {
                        Button(model.copy(actionKey)) { perform(actionKey) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.regular)
                            .frame(minHeight: 34)
                            .accessibilityHint(banner.actionHintKey.map(model.copy) ?? "")
                    }
                    if let secondary = banner.secondaryActionKey {
                        Button(model.copy(secondary)) { perform(secondary) }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .frame(minHeight: 34)
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 12, leading: 10, bottom: 12, trailing: 12))
        .background(paint.tint, in: RoundedRectangle(cornerRadius: Theme.bannerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    /// Every action is a navigation or a read-only re-check. None of them starts a turn, sends
    /// content, or claims a connection (`§5.5`).
    ///
    /// This used to be a `switch` over `CopyKey` with a silent `default: break`, which is how
    /// `B01`'s `action.openAppSettings` came to do nothing at all on the owner's phone. The
    /// mapping now lives in `HidCore.BannerActionDispatch` (tested over every banner and every
    /// action key), and this switch is exhaustive over its result, so there is no default left to
    /// fall into.
    private func perform(_ key: CopyKey) {
        execute(BannerActionDispatch.intent(forBanner: banner, actionKey: key))
    }

    private func execute(_ intent: BannerIntent) {
        switch intent {
        case .openAppSettings:
            model.openAppSettings()
        case .openIOSSettings:
            model.openIOSSettings()
        case .checkPairAgain:
            model.refreshPairSignal()
        case .retryTransport:
            model.tryTransportAgain()
        case .recheckReachability:
            model.recheckReachability()
        case .reviewConsent:
            model.openConsentSheet()
        case .dismissRationale:
            model.send(.rationaleDismissed)
        case .none:
            break
        }
    }

    private var paint: Theme.Paint {
        switch banner {
        case .pairUnavailable, .micDenied, .micRestricted, .credentialRejected:
            Theme.paint(.danger, scheme)
        case .configMissing, .consentDeclined, .consentRevoked, .offline, .brokerUnreachable, .serviceUnavailable:
            Theme.paint(.warn, scheme)
        case .micGranted:
            Theme.paint(.ok, scheme)
        }
    }
}

/// §6.3 dock: idle / capturing / playing / disabled, plus the caption that names **every** true
/// blocker while it is disabled (delta §1.6).
struct DockView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showRationale = false

    private var state: AppState { model.state }

    var body: some View {
        VStack(spacing: 8) {
            switch state.dockMode {
            case .capturing(let id):
                if let turn = state.turn(id) { CaptureCard(turn: turn, model: model) }
            case .playing(let id):
                if let turn = state.turn(id) { PlaybackCard(turn: turn, model: model) }
            case .disabled:
                talkRow(disabled: true)
                caption
            case .idle:
                talkRow(disabled: false)
            }
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.top, 8)
        .padding(.bottom, 30)
        // The dock sits on the thread now (design §Scope: "apart from the surface swap they had
        // to follow"), so it takes `Theme.thread`, not the grouped page.
        .background(Theme.thread(scheme))
        .animation(Theme.dockMorphAnimation(reduceMotion: reduceMotion), value: state.dockMode)
        .sheet(isPresented: $showRationale) { RationaleSheet(model: model) }
    }

    /// The caption is part of the dock's accessibility summary, never a separate focus stop and
    /// never a live region (§1.6).
    @ViewBuilder
    private var caption: some View {
        let caption = state.dockCaption(sizeClass: sizeClass)
        if !caption.isEmpty {
            Text(caption.text)
                .font(.system(size: captionSize, weight: .regular))
                .foregroundStyle(Theme.inkSecondary(scheme))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(caption.summary)
                .accessibilityHidden(false)
        }
    }

    private var sizeClass: CaptionSizeClass {
        switch typeSize {
        case .accessibility1, .accessibility2: .ax1Ax2
        case .accessibility3, .accessibility4: .ax3Ax4
        case .accessibility5: .ax5
        default: .base
        }
    }

    /// The caption never shrinks its type; it grows lines and then counts the overflow. The size is
    /// the size class's own `captionPointSize`, which is also the size the line budget is measured
    /// at — one table, not two.
    private var captionSize: CGFloat { CGFloat(sizeClass.captionPointSize) }

    private func talkRow(disabled: Bool) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    TalkButton(speaker: .a, model: model, fullWidth: true, disabled: disabled, showRationale: $showRationale)
                    TalkButton(speaker: .b, model: model, fullWidth: true, disabled: disabled, showRationale: $showRationale)
                }
            } else {
                HStack(spacing: 10) {
                    TalkButton(speaker: .a, model: model, fullWidth: false, disabled: disabled, showRationale: $showRationale)
                    TalkButton(speaker: .b, model: model, fullWidth: false, disabled: disabled, showRationale: $showRationale)
                }
            }
        }
    }
}

/// §6.2 talk button. Its value while disabled is the full, uncollapsed fragment list.
struct TalkButton: View {
    let speaker: Speaker
    @Bindable var model: AppModel
    let fullWidth: Bool
    var disabled: Bool
    @Binding var showRationale: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var role: Theme.Role { speaker == .a ? .speakerA : .speakerB }
    private var enabled: Bool { !disabled && model.state.talkButtonsEnabled }

    var body: some View {
        Button {
            // The rationale is presented from state (`pendingSpeaker`), not from this tap.
            model.send(.tapTalk(speaker))
            if model.state.pendingSpeaker != nil { showRationale = true }
        } label: {
            HStack(spacing: 9) {
                LetterDisc(letter: speaker.letter, role: role, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(speaker.language.endonym)
                        .font(.system(size: typeSize.isAccessibilitySize ? 22 : 16.5, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary(scheme))
                    if !fullWidth || !typeSize.isAccessibilitySize {
                        ViewThatFits(in: .horizontal) {
                            Text("→ \(speaker.language.other.endonym)")
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.inkSecondary(scheme))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            EmptyView()
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: fullWidth ? 76 : 64)
            .background(
                // On the white thread a white card is invisible: the talk buttons take the panel
                // fill (as `frames/chat-stacked.png` draws them), and only a disabled button keeps
                // an outline so the blocked dock still reads as a surface.
                enabled ? Theme.panel(scheme) : Color.clear,
                in: RoundedRectangle(cornerRadius: Theme.talkButtonRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.talkButtonRadius, style: .continuous)
                    .strokeBorder(enabled ? Color.clear : Theme.borderControl(scheme), lineWidth: 1)
            )
        }
        .disabled(!enabled)
        .accessibilityLabel("\(speaker.language.endonym), speak \(speaker.language.englishName)")
        // Disabled keeps its 44 pt hit rect and reads every true blocker, uncollapsed.
        .accessibilityValue(enabled ? "" : model.talkButtonValue)
    }
}

/// §6.3 capture card: disc · name · Listening · Stop.
struct CaptureCard: View {
    let turn: Turn
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var role: Theme.Role { turn.direction.speaker == .a ? .speakerA : .speakerB }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                LetterDisc(letter: turn.direction.speaker.letter, role: role, size: 26)
                Text(turn.direction.source.endonym)
                    .font(.system(size: 16.5, weight: .semibold))
                Spacer()
                Text(model.copy(.dockListening))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            }

            HStack(spacing: 12) {
                LevelMeter(role: role)
                Button {
                    model.send(.stopTapped)
                } label: {
                    Label(model.copy(.dockStop), systemImage: "stop.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 104, height: 48)
                        .background(Theme.paint(role, scheme).fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(Theme.paint(role, scheme).ink)
                }
                .accessibilityLabel(model.copy(.dockStop))
            }
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 12, trailing: 12))
        .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.paint(role, scheme).fill, lineWidth: 1.5)
        )
    }
}

/// §6.3 playback card. The mic-off note is the visible half-duplex promise (D6).
struct PlaybackCard: View {
    let turn: Turn
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var role: Theme.Role { turn.direction.speaker == .a ? .speakerB : .speakerA }

    var body: some View {
        HStack(spacing: 10) {
            LetterDisc(letter: turn.direction.target.endonym.first.map(String.init) ?? "•", role: role, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(turn.direction.target.endonym)
                    .font(.system(size: 16.5, weight: .semibold))
                HStack(spacing: 4) {
                    Image(systemName: "mic.slash").font(.system(size: 11))
                    Text(model.copy(.dockMicOffDuringPlayback)).font(.system(size: 11.5))
                }
                .foregroundStyle(Theme.inkSecondary(scheme))
            }
            Spacer()
            Button(model.copy(.dockStop)) { model.pausePlayback() }
                .frame(width: 96, height: 44)
                .buttonStyle(.bordered)
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 12, trailing: 12))
        .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.separator(scheme), lineWidth: 1.5)
        )
        .accessibilityElement(children: .contain)
    }
}

/// §4.2 26-bar level meter; 5 static pips under Reduce Motion.
struct LevelMeter: View {
    let role: Theme.Role
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<(reduceMotion ? 5 : 26), id: \.self) { index in
                Capsule()
                    .fill(Theme.paint(role, scheme).fill.opacity(opacity(index)))
                    .frame(width: 2, height: height(index))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func height(_ index: Int) -> CGFloat {
        guard !reduceMotion else { return 6 }
        let wave = sin(Double(index) * 0.7 + Double(phase))
        return 6 + CGFloat(max(0, wave)) * 14
    }

    private func opacity(_ index: Int) -> Double { reduceMotion ? 0.5 : 0.9 }
}
