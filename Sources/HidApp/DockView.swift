import HidCore
import SwiftUI

/// §6.3 Dock modes: idle / capturing / playing / disabled.
struct DockView: View {
    @Bindable var model: AppModel
    @Binding var showTyped: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showRationale = false

    private var state: AppState { model.state }

    var body: some View {
        VStack(spacing: 8) {
            switch state.dock {
            case .capturing(let id):
                if let turn = state.turn(id) {
                    CaptureCard(turn: turn, model: model)
                }
            case .playing(let id):
                if let turn = state.turn(id) {
                    PlaybackCard(turn: turn, model: model)
                }
            case .disabled(let reason):
                disabledDock(reason)
            case .idle:
                idleDock
            }
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.top, 8)
        .padding(.bottom, 34)
        .background(Theme.thread(scheme))
        .animation(Theme.dockMorphAnimation(reduceMotion: reduceMotion), value: state.dock)
        .sheet(isPresented: showRationaleBinding) {
            RationaleSheet(model: model)
        }
    }

    private var showRationaleBinding: Binding<Bool> {
        Binding(
            get: { model.state.pendingSpeaker != nil },
            set: { if !$0 { model.send(.rationaleDismissed) } }
        )
    }

    private var idleDock: some View {
        VStack(spacing: 8) {
            if typeSize.isAccessibilitySize {
                // §12.4: at AX3+ the two talk buttons stack full width.
                VStack(spacing: 10) {
                    TalkButton(speaker: .a, model: model, fullWidth: true)
                    TalkButton(speaker: .b, model: model, fullWidth: true)
                }
            } else {
                HStack(spacing: 10) {
                    TalkButton(speaker: .a, model: model, fullWidth: false)
                    TalkButton(speaker: .b, model: model, fullWidth: false)
                }
            }

            if state.typedEntryAvailable {
                // §8.2: the typed affordance appears only when offline *and* both packs exist.
                Button {
                    showTyped = true
                } label: {
                    Text(model.copy(.dockTypeInstead))
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func disabledDock(_ reason: DockDisabledReason) -> some View {
        HStack(spacing: 10) {
            TalkButton(speaker: .a, model: model, fullWidth: false, disabled: true)
            TalkButton(speaker: .b, model: model, fullWidth: false, disabled: true)
        }
    }
}

/// §6.2 talk button: 173 × 64, disc + endonym + direction subline.
struct TalkButton: View {
    let speaker: Speaker
    @Bindable var model: AppModel
    let fullWidth: Bool
    var disabled: Bool = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var role: Theme.Role { speaker == .a ? .speakerA : .speakerB }
    private var enabled: Bool { !disabled && model.state.talkButtonsEnabled }

    var body: some View {
        Button {
            model.send(.tapTalk(speaker))
        } label: {
            HStack(spacing: 9) {
                LetterDisc(letter: speaker.letter, role: role, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(speaker.language.endonym)
                        .font(.system(size: typeSize.isAccessibilitySize ? 22 : 16.5, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary(scheme))
                    if !fullWidth || !typeSize.isAccessibilitySize {
                        // §12.4: ViewThatFits drops the subline before anything wraps.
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
                enabled ? Theme.panel(scheme) : Color.clear,
                in: RoundedRectangle(cornerRadius: Theme.talkButtonRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.talkButtonRadius, style: .continuous)
                    .strokeBorder(
                        enabled ? Color.clear : Theme.borderControl(scheme),
                        lineWidth: 1
                    )
            )
        }
        .disabled(!enabled)
        .accessibilityLabel("\(speaker.language.endonym), speak \(speaker.language.englishName)")
    }
}

/// §6.3 capture card: disc · name · Listening · elapsed, level meter, Stop 104 × 48.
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
                .accessibilityLabel("Stop")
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            Button(model.copy(.dockStop)) { model.send(.pauseTapped) }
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
        .accessibilityHidden(true)   // §12.2: the meter is never announced
    }

    private func height(_ index: Int) -> CGFloat {
        guard !reduceMotion else { return 6 }
        let wave = sin(Double(index) * 0.7 + Double(phase))
        return 6 + CGFloat(max(0, wave)) * 14
    }

    private func opacity(_ index: Int) -> Double { reduceMotion ? 0.5 : 0.9 }
}

/// §6.6 banner — one at a time, never modal, never covering the turns it explains.
struct BannerView: View {
    let banner: Banner
    @Bindable var model: AppModel
    let retry: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Rectangle()
                .fill(tint)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: glyph).font(.system(size: 15))
                    Text(title(model.state.uiLanguage))
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(pairedBody)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                if showsAction {
                    HStack(spacing: 10) {
                        Button(actionLabel) { handleAction() }
                            .buttonStyle(.borderedProminent)
                        if !isRestricted {
                            Button(model.copy(.cardCancel)) {}
                                .buttonStyle(.bordered)
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 12, leading: 10, bottom: 12, trailing: 12))
        .background(fill, in: RoundedRectangle(cornerRadius: Theme.bannerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var isRestricted: Bool { banner == .micRestricted }

    private var showsAction: Bool {
        switch banner {
        case .micDenied, .micRestricted, .offlineNoPacks, .offlineTyped, .pairUnavailable: true
        case .micReady: false
        }
    }

    private var actionLabel: String {
        switch banner {
        case .micDenied: "Open iOS Settings"
        case .micRestricted: ""
        case .offlineNoPacks: "Try again"
        case .offlineTyped: model.copy(.dockTypeInstead)
        case .pairUnavailable: "Check again"
        case .micReady: ""
        }
    }

    private func handleAction() {
        switch banner {
        case .micDenied:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .micRestricted:
            break
        case .offlineNoPacks, .offlineTyped, .pairUnavailable:
            retry()
        case .micReady:
            break
        }
    }

    private func title(_ language: UILanguage) -> String {
        switch banner {
        case .micDenied: "Microphone access is off"
        case .micRestricted: "Microphone access is restricted"
        case .offlineNoPacks: "You're offline"
        case .offlineTyped: "You're offline — typed translation still works"
        case .pairUnavailable: "Hungarian ↔ German isn't available right now"
        case .micReady: "Microphone is ready"
        }
    }

    /// §17.3: action-required surfaces print Hungarian then German (D10).
    private var pairedBody: String {
        switch banner {
        case .micDenied:
            "A mikrofonhasználat ki van kapcsolva. Kapcsolja be a Beállításokban.\n"
                + "Der Mikrofonzugriff ist aus. Aktivieren Sie ihn in den Einstellungen."
        case .micRestricted:
            "A mikrofonhasználat korlátozva van ezen az eszközön.\n"
                + "Der Mikrofonzugriff ist auf diesem Gerät eingeschränkt."
        case .offlineNoPacks:
            "Nincs internetkapcsolat. A fordításhoz kapcsolat kell.\n"
                + "Keine Internetverbindung. Zum Übersetzen wird eine Verbindung benötigt."
        case .offlineTyped:
            "Hungarian ↔ German runs on this device. Speech does not: it needs a connection."
        case .pairUnavailable:
            "A magyar–német fordítás most nem érhető el. Próbálja újra később.\n"
                + "Ungarisch–Deutsch ist gerade nicht verfügbar. Versuchen Sie es später erneut."
        case .micReady:
            ""
        }
    }

    private var glyph: String {
        switch banner {
        case .micDenied, .micRestricted: "mic.slash"
        case .offlineNoPacks, .offlineTyped: "wifi.slash"
        case .pairUnavailable: "exclamationmark.triangle"
        case .micReady: "checkmark.circle"
        }
    }

    private var tint: Color {
        switch banner {
        case .micDenied, .micRestricted, .pairUnavailable: Theme.paint(.danger, scheme).fill
        case .offlineNoPacks, .offlineTyped: Theme.paint(.warn, scheme).fill
        case .micReady: Theme.paint(.ok, scheme).fill
        }
    }

    private var fill: Color {
        switch banner {
        case .micDenied, .micRestricted, .pairUnavailable: Theme.paint(.danger, scheme).tint
        case .offlineNoPacks, .offlineTyped: Theme.paint(.warn, scheme).tint
        case .micReady: Theme.paint(.ok, scheme).tint
        }
    }
}
