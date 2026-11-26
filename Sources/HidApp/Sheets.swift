import HidCore
import SwiftUI

/// The microphone rationale (`P1`). Microphone use only: no processing claim, not a consent
/// surface, and `Not now` changes nothing at all (§4.1, §4.4).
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

            Text(model.copy(.micRationaleTitle))
                .font(.system(size: 23, weight: .bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            PairedBlock(model: model, set: .micRationale)

            HStack(spacing: 6) {
                Image(systemName: "lock").font(.system(size: 11))
                Text(model.copy(.micRationaleFine))
                    .font(.system(size: 11.5))
            }
            .foregroundStyle(Theme.inkTertiary(scheme))

            Spacer(minLength: 0)

            // §4.4: `Not now` dismisses and changes nothing — no prompt, no capture, no consent
            // state, no banner. The next tap re-opens this sheet.
            HStack(spacing: 10) {
                Button(model.copy(.actionNotNow)) {
                    dismiss()
                    model.send(.rationaleDismissed)
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .buttonStyle(.bordered)

                Button(model.copy(.actionContinue)) {
                    dismiss()
                    model.requestSystemPermissionNow()
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .buttonStyle(.borderedProminent)
            }
            .font(.system(size: 16, weight: .semibold))
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.bottom, 24)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

/// The cloud-consent sheet (`B03`, `CN1`). A decision, not a preference: no switch, no checkbox, no
/// preselected value, no default, and the two actions are always visible (§3.2).
struct ConsentSheet: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var focus: FocusTarget?

    private enum FocusTarget: Hashable { case title }

    var body: some View {
        VStack(spacing: 14) {
            Text(model.copy(.consentTitle))
                .font(.system(size: Theme.size(.consentTitle, typeSize), weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.top, 22)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($focus, equals: .title)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(model.copy(.consentLead))
                        .font(.system(size: Theme.size(.paired, typeSize)))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                        .lineSpacing(Theme.lineSpacing(typeSize))
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(Array(model.consentSheetRows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 6) {
                            PairedLine(language: .hungarian, text: row.hu)
                            PairedLine(language: .german, text: row.de)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 340)

            // Affirm and decline are the same size and neither is preselected or auto-focused.
            VStack(spacing: 10) {
                Button {
                    model.grantConsent()
                } label: {
                    Text(model.copy(.consentAgree))
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityHint(model.copy(.a11yHintConsentAgree))

                Button {
                    model.declineConsent()
                } label: {
                    Text(model.copy(.actionNotNow))
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.bordered)
                .accessibilityHint(model.copy(.a11yHintConsentNotNow))
            }
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.bottom, 20)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        // A scrim tap, a drag and escape are all `Not now` — never `agree` (§9.5).
        .interactiveDismissDisabled(false)
        .onDisappear {
            if model.state.consent == .sheetOpen { model.declineConsent() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { focus = .title }
    }
}

/// §5.4 language sheet. The pair is fixed; the endonyms never translate (D9).
struct LanguageSheetView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private var state: AppState { model.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.copy(.sheetPairTitle))
                .font(.system(size: 19, weight: .bold))
                .padding(.top, 22)
                .accessibilityAddTraits(.isHeader)

            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(Theme.inkSecondary(scheme))

            VStack(spacing: 0) {
                row(for: .a)
                Divider()
                row(for: .b)
            }
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text(model.copy(.sheetPairFooter))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.inkTertiary(scheme))

            Spacer(minLength: 0)

            Button(model.copy(.sheetPairDone)) { dismiss() }
                .frame(maxWidth: .infinity, minHeight: 50)
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, Theme.pageMargin)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    /// While a start-blocker is true the sheet says so instead of offering a tap that cannot start
    /// (`sheet.pair.blocked`, `sheet.pair.unavailableRow`).
    private var subtitle: String {
        if state.dockDisabled { return model.copy(.sheetPairBlocked) }
        if let active = state.activeTurn {
            return model.copy(.sheetPairRunningSubtitle) + " " + active.direction.speaker.letter
        }
        return model.copy(.sheetPairSubtitle)
    }

    private func row(for speaker: Speaker) -> some View {
        let language = speaker.language
        let role: Theme.Role = speaker == .a ? .speakerA : .speakerB

        return Button {
            dismiss()
            model.send(.tapTalk(speaker))
        } label: {
            HStack(spacing: 12) {
                LetterDisc(letter: speaker.letter, role: role, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.endonym)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary(scheme))
                    Text("→ \(language.other.endonym)")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                }
                Spacer()
                if state.dockDisabled {
                    Text(model.copy(.sheetPairUnavailableRow))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.dockDisabled)
    }
}

/// One element of a paired block: its own label column and its own speech language (§10.3).
struct PairedLine: View {
    let language: Language
    let text: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(language.endonym)
                .font(.system(size: Theme.size(.settingsSubline, typeSize), weight: .semibold))
                .frame(width: 64, alignment: .leading)
                .foregroundStyle(Theme.inkSecondary(scheme))
            PronouncedText(
                text: text,
                language: language.locale,
                fontSize: Theme.size(.paired, typeSize),
                weight: .regular,
                color: Theme.inkPrimary(scheme)
            )
        }
    }
}

/// A whole paired surface: Hungarian first, then German, as two separate elements.
struct PairedBlock: View {
    let model: AppModel
    let set: PairedSet
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PairedLine(language: .hungarian, text: model.paired(set, .hungarian))
            PairedLine(language: .german, text: model.paired(set, .german))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
