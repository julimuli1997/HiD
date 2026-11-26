import HidCore
import SwiftUI

/// §5.4 language sheet. The one intentionally bilingual chrome label (§17).
struct LanguageSheetView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private var state: AppState { model.state }
    private var activeTurn: Turn? { state.activeTurn }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Nyelvek · Sprachen")
                .font(.system(size: 19, weight: .bold))
                .padding(.top, 22)

            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(Theme.inkSecondary(scheme))

            VStack(spacing: 0) {
                row(for: .a)
                Divider()
                row(for: .b)
            }
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text("The pair is fixed. Changing the app's language never changes what you speak "
                 + "or what the phone answers.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.inkTertiary(scheme))

            Spacer(minLength: 0)

            Button(activeTurn == nil ? "Done" : "Close") { dismiss() }
                .frame(maxWidth: .infinity, minHeight: 50)
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, Theme.pageMargin)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private var subtitle: String {
        if let activeTurn {
            return "A turn is running. Finish it before switching. "
                + "\(activeTurn.direction.speaker.letter) · \(activeTurn.direction.source.endonym)"
        }
        return "Only Hungarian and German are supported in this version. Tap your language to start speaking."
    }

    private func row(for speaker: Speaker) -> some View {
        let direction = Direction(speaker: speaker)
        let isActive = activeTurn?.direction.speaker == speaker
        let isOther = activeTurn != nil && !isActive
        let role: Theme.Role = speaker == .a ? .speakerA : .speakerB

        return Button {
            dismiss()
            model.send(.tapTalk(speaker))
        } label: {
            HStack(spacing: 12) {
                LetterDisc(letter: speaker.letter, role: role, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(speaker.language.endonym)
                        .font(.system(size: 17, weight: .semibold))
                    Text(subline(for: speaker, active: isActive, other: isOther, direction: direction))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                }
                Spacer()
                if isActive {
                    // N4: the subline names the *active* speaker, never a hard-coded "A".
                    Text(model.copy(.dockStop))
                        .font(.system(size: 13, weight: .semibold))
                } else {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.inkTertiary(scheme))
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 62)
            .background(
                isActive
                    ? Theme.paint(role, scheme).tint
                    : Color.clear
            )
        }
        .disabled(isOther)
        .opacity(isOther ? 0.55 : 1)
    }

    private func subline(for speaker: Speaker, active: Bool, other: Bool, direction: Direction) -> String {
        if active { return "Speaking now · \(elapsedText())" }
        if other { return "Waiting for \(activeTurn?.direction.speaker.letter ?? "")" }
        return "→ \(direction.target.endonym)"
    }

    private func elapsedText() -> String {
        guard let started = activeTurn?.startedAt else { return "0:00" }
        let seconds = max(0, Int(Date().timeIntervalSince(started)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// §7.1 first-use rationale. Rationale first, system prompt second — never the reverse.
struct RationaleSheet: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "mic.fill")
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(Theme.panel(scheme), in: Circle())
                .padding(.top, 24)

            Text("Speak to translate")
                .font(.system(size: 23, weight: .bold))

            VStack(alignment: .leading, spacing: 10) {
                PairedRow(
                    language: .hungarian,
                    text: "A mikrofon csak akkor kapcsol be, amikor megérinti a saját nyelvét. "
                        + "A felvételt a saját szervere dolgozza fel — külső fordítási "
                        + "szolgáltatást nem használ."
                )
                PairedRow(
                    language: .german,
                    text: "Das Mikrofon wird nur aktiv, wenn Sie Ihre Sprache antippen. "
                        + "Die Aufnahme wird auf Ihrem eigenen Server verarbeitet — ein externer "
                        + "Übersetzungsdienst wird nicht verwendet."
                )
                Text("Your recording is processed on your own server — no external translation "
                     + "service is involved.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                    .padding(.top, 2)
            }
            .padding(14)
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack(spacing: 6) {
                Image(systemName: "lock").font(.system(size: 11))
                Text("You can turn this off any time in iOS Settings.")
                    .font(.system(size: 11.5))
            }
            .foregroundStyle(Theme.inkTertiary(scheme))

            Spacer(minLength: 0)

            // ADR §8 wants a "Don't send" (Local mode) choice here. The spec defines only
            // Continue / Not now, so no invented third action ships — see SPEC-GAPS g1.
            Button("Continue") {
                model.send(.setConsent(.granted))
                model.requestSystemPermissionNow()
                dismiss()
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .buttonStyle(.borderedProminent)

            Button("Not now") {
                model.send(.rationaleDismissed)
                dismiss()
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.bottom, 22)
        .presentationDetents([.medium])
    }
}

/// §8.3 typed fallback sheet (only reachable when `offlinePairAvailable`).
struct TypedFallbackView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var direction: Speaker = .a
    @State private var result: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.copy(.dockTypeInstead))
                .font(.system(size: 19, weight: .bold))
                .padding(.top, 22)

            Text(result == nil
                 ? "On-device Hungarian ↔ German · works offline"
                 : "Translated on this device")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.inkSecondary(scheme))

            Picker("Direction", selection: $direction) {
                Text("A · Magyar → Deutsch").tag(Speaker.a)
                Text("B · Deutsch → Magyar").tag(Speaker.b)
            }
            .pickerStyle(.segmented)

            TextEditor(text: $model.typedDraft)
                .font(.system(size: 16))
                .frame(minHeight: 86)
                .padding(8)
                .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
                .accessibilityLabel("Text to translate")

            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Direction(speaker: direction).targetLanguageTag)
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.55)
                        .foregroundStyle(Theme.inkTertiary(scheme))
                    PronouncedText(
                        text: result,
                        language: Direction(speaker: direction).targetLocale,
                        fontSize: 20,
                        weight: .semibold,
                        color: Theme.inkPrimary(scheme)
                    )
                }
                .padding(12)
                .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
            }

            Spacer(minLength: 0)

            Button("Translate") {
                model.translateTyped(text: model.typedDraft, speaker: direction) { result = $0 }
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .buttonStyle(.borderedProminent)
            .disabled(model.typedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.bottom, 22)
        .presentationDetents([.medium, .large])
    }
}
