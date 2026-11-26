import HidCore
import SwiftUI

/// Where an `Open Settings` action lands (`§5.2`, `R3`): the Translation service section, or — for
/// `B05c` — the `Private broker` row, read-only.
enum SettingsEntry: Hashable {
    case service
    case broker
}

/// `SET-1`: nine rows in the approved order (delta §2.1), each one read-only status or a push.
struct SettingsView: View {
    @Bindable var model: AppModel
    let focus: SettingsEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showPrivacy = false
    @State private var showClearConfirmation = false
    @State private var showBrokerSetup = false
    @State private var showLanguages = false
    @State private var showMicRationale = false
    @State private var showRestrictedExplanation = false
    @State private var showConsentOffAlert = false
    @State private var didFocus = false

    private var state: AppState { model.state }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    // A destination, so it carries the one trailing value style and a chevron
                    // (design §Settings): `Languages · Magyar ⇄ Deutsch ›`.
                    Button {
                        showLanguages = true
                    } label: {
                        row(model.copy(.settingsLanguagesLabel)) {
                            HStack(spacing: 6) {
                                Text(model.copy(.pairChip))
                                    .font(.system(size: 15.5))
                                    .foregroundStyle(Theme.inkTertiary(scheme))
                                    .lineLimit(1)
                                chevron()
                            }
                        } subline: {
                            Text(model.copy(.settingsLanguagesSubline))
                        }
                    }
                    .buttonStyle(.plain)
                } header: {
                    sectionHeader(model.copy(.settingsSectionConversation))
                }

                Section {
                    row(model.copy(.settingsAutoplayLabel)) {
                        Toggle("", isOn: Binding(
                            get: { state.autoplay },
                            set: { model.send(.setAutoplay($0)) }
                        ))
                        .labelsHidden()
                        // A stable handle for the relaunch UI test; it does not change the label.
                        .accessibilityIdentifier("settings.autoplay")
                    } subline: {
                        Text(model.copy(.settingsAutoplaySubline))
                    }
                } header: {
                    sectionHeader(model.copy(.settingsSectionAudio))
                }

                Section {
                    micAccessRow
                } header: {
                    sectionHeader(model.copy(.settingsSectionMicrophone))
                }

                Section {
                    // Row 4 — `Private broker`. Two lines when `broker ≠ unknown`, and the pill
                    // never changes with it (§2.5).
                    Button {
                        showBrokerSetup = true
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.copy(.settingsServiceBrokerLabel))
                                        .font(.system(size: 15.5))
                                    Text(brokerSubline)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(state.brokerConfig == .rejected
                                                         ? Theme.paint(.danger, scheme).fill
                                                         : Theme.inkSecondary(scheme))
                                    if let detail = brokerDetail {
                                        Text(detail)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Theme.inkSecondary(scheme))
                                    }
                                }
                                Spacer()
                                pill(state.brokerConfig.showsSetUpPill
                                     ? model.copy(.settingsServiceBrokerPillSetUp)
                                     : model.copy(.settingsServiceBrokerPillNotSetUp),
                                     ok: state.brokerConfig.showsSetUpPill)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.inkTertiary(scheme))
                            }
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .id(SettingsEntry.broker)
                    .accessibilityElement(children: .combine)

                    // Row 5 — `Cloud translation`: two-state pill, four states on Privacy.
                    Button {
                        showPrivacy = true
                    } label: {
                        row(model.copy(.settingsServiceConsentLabel)) {
                            HStack(spacing: 6) {
                                pill(state.consent.showsOnPill
                                     ? model.copy(.settingsServiceConsentPillOn)
                                     : model.copy(.settingsServiceConsentPillOff),
                                     ok: state.consent.showsOnPill)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.inkTertiary(scheme))
                            }
                        } subline: {
                            Text(state.consent == .granted
                                 ? model.copy(.settingsServiceConsentSublineOn)
                                 : model.copy(.settingsServiceConsentSublineOff))
                        }
                    }
                    .buttonStyle(.plain)
                    .id(SettingsEntry.service)
                } header: {
                    sectionHeader(model.copy(.settingsSectionService))
                }

                Section {
                    // `L01`: a status row, never a control. One element, no button trait.
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(model.copy(.settingsPacksLabel)).font(.system(size: 15.5))
                            Spacer()
                            Text(model.copy(.settingsOfflinePillNotAvailable))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.inkSecondary(scheme))
                        }
                        Text(model.copy(.settingsOfflineSublineNotAvailable))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.inkSecondary(scheme))
                    }
                    .frame(minHeight: 52)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(model.copy(.settingsPacksLabel)), "
                                        + "\(model.copy(.settingsOfflinePillNotAvailable)), "
                                        + "\(model.copy(.settingsOfflineSublineNotAvailable))")
                } header: {
                    sectionHeader(model.copy(.settingsSectionOffline))
                }

                Section {
                    Button {
                        showPrivacy = true
                    } label: {
                        row(model.copy(.settingsPrivacyLabel)) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.inkTertiary(scheme))
                        } subline: { Text("") }
                    }
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        showClearConfirmation = true
                    } label: {
                        row(model.copy(.settingsClearLabel)) {
                            Text(model.copy(.settingsClearAction))
                                .font(.system(size: 13, weight: .semibold))
                        } subline: {
                            Text(model.copy(.settingsClearSubline))
                        }
                    }
                    .buttonStyle(.plain)
                } header: {
                    sectionHeader(model.copy(.settingsSectionPrivacy))
                } footer: {
                    // Design §Settings: the safety sentence and the version are centred in the
                    // footer, outside any card. The version is read back from the bundle so this
                    // line can never drift from `project.yml`.
                    VStack(spacing: 10) {
                        Text(model.copy(.settingsFooter))
                        Text(Self.versionLine)
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.inkTertiary(scheme))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                }
            }
            .navigationTitle(model.copy(.settingsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showPrivacy) { PrivacyView(model: model) }
            .navigationDestination(isPresented: $showBrokerSetup) { BrokerSetupView(model: model) }
            .sheet(isPresented: $showLanguages) { LanguageSheetView(model: model) }
            // `P1` is presented from here as well as from the dock. On a fresh install the dock is
            // disabled by `B01` (rank 3), so this row is the only surface that can reach the
            // microphone prompt at all.
            .sheet(isPresented: $showMicRationale) { RationaleSheet(model: model) }
            .sheet(isPresented: $showRestrictedExplanation) {
                restrictedExplanation
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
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
            .onAppear {
                guard !didFocus else { return }
                didFocus = true
                proxy.scrollTo(focus == .broker ? SettingsEntry.broker : SettingsEntry.service, anchor: .center)
            }
        }
    }

    /// `C0` / `C1` / `C2` / `C3` — one line, and the word carries the state (§2.5).
    private var brokerSubline: String {
        switch state.brokerConfig {
        case .notSetUp: return model.copy(.settingsServiceBrokerSublineNotSetUp)
        case .saved: return model.copy(.settingsServiceBrokerSublineSaved)
        case .verified(let at):
            return String(format: model.copy(.settingsServiceBrokerSublineVerified),
                          at.formatted(date: .omitted, time: .shortened))
        case .rejected: return model.copy(.settingsServiceBrokerSublineRejected)
        }
    }

    /// The second line, present only when `broker ≠ unknown` (§2.5).
    private var brokerDetail: String? {
        switch state.broker {
        case .unknown, .reachable: return nil
        case .unreachable: return model.copy(.settingsServiceBrokerSublineNotReachable)
        case .serviceNotEnabled: return model.copy(.settingsServiceBrokerDetailCloudDisabled)
        case .providerAuthFailed: return model.copy(.settingsServiceBrokerDetailProviderAuth)
        }
    }

    private func openIOSSettings() {
        model.openIOSSettings()
    }

    // MARK: microphone row (base §10, delta §4)

    /// The one `Microphone access` row, routed by `MicrophoneRowPolicy`.
    ///
    /// The shipped 1.1 (3) row called `openIOSSettings()` for **every** non-`granted` state. For
    /// `.undetermined` — a permission the app has never asked for — iOS lists no Microphone entry
    /// on the app's Settings page, so the tap led nowhere and the microphone could not be turned
    /// on. `undetermined` is not "Off"; it is "never asked", and only the app can ask.
    ///
    /// A grant that arrives from here starts nothing: the row presents `P1` **without** setting
    /// `pendingSpeaker`, so `Allow` updates the `mic` axis and re-enters no chain step — no
    /// capture, no socket, no consent (delta §3.8, §4.2).
    @ViewBuilder
    private var micAccessRow: some View {
        switch MicrophoneRowPolicy.action(for: state.mic) {
        case .statusOnly:
            // A status, not a control: nothing is wrong and nothing is asked.
            micRowLabel
        case .requestPermission:
            Button { presentMicrophoneRationale() } label: { micRowLabel }
                .buttonStyle(.plain)
                .accessibilityHint(model.copy(.micRationaleTitle))
        case .openSystemSettings:
            Button { openIOSSettings() } label: { micRowLabel }
                .buttonStyle(.plain)
        case .explainRestriction:
            Button { presentRestrictedExplanation() } label: { micRowLabel }
                .buttonStyle(.plain)
        }
    }

    private var micRowLabel: some View {
        row(model.copy(.settingsMicLabel)) {
            pill(state.mic == .granted
                 ? model.copy(.settingsMicPillAllowed)
                 : model.copy(.settingsMicPillOff),
                 ok: state.mic == .granted)
        } subline: {
            Text(state.mic == .granted
                 ? model.copy(.settingsMicSublineAllowed)
                 : model.copy(.settingsMicSublineOff))
        }
    }

    /// `P1`, with no `pendingSpeaker`: the sheet's `Continue` raises the prompt, and the grant it
    /// produces is an axis update only (see `microphoneRowChecks` and `MicrophoneFirstRunTests`).
    private func presentMicrophoneRationale() {
        showMicRationale = true
    }

    private func presentRestrictedExplanation() {
        showRestrictedExplanation = true
    }

    /// `restricted` has no action row anywhere (base §7.3): a device policy cannot be granted in
    /// iOS Settings and iOS will not prompt. The explanation reuses the approved `E1` rows — no
    /// new copy, no prompt, no Settings hop — and offers only a dismissal.
    private var restrictedExplanation: some View {
        VStack(spacing: 16) {
            Image(systemName: "mic.slash")
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 52, height: 52)
                .background(Theme.panel(scheme), in: Circle())
                .padding(.top, 24)

            Text(model.copy(.bannerMicRestrictedTitle))
                .font(.system(size: 23, weight: .bold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Text(model.copy(.bannerMicRestrictedBody))
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.inkSecondary(scheme))

            PairedBlock(model: model, set: .micRestricted)

            Spacer(minLength: 0)

            Button(model.copy(.sheetPairDone)) {
                showRestrictedExplanation = false
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .buttonStyle(.borderedProminent)
            .font(.system(size: 16, weight: .semibold))
        }
        .padding(.horizontal, Theme.pageMargin)
        .padding(.bottom, 24)
    }

    /// ADR §10 pins the version in `project.yml`; read it back from the bundle so the row cannot
    /// drift from the product.
    private static var versionLine: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Híd \(short) (\(build)) · iPhone"
    }

    /// One chevron, one inset: every destination row ends in the same glyph at the same place,
    /// which is what stops the right edge from going ragged (design §Settings).
    private func chevron() -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.inkTertiary(scheme))
    }

    /// The group label above each card: 11 pt / 700 / +0.55, tertiary (design
    /// §Settings). The casing stays the deck's own — the design pins typography, not case — and
    /// the inset is the list's own, which already aligns the label with the card's inner edge.
    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(0.55)
            .foregroundStyle(Theme.inkTertiary(scheme))
            .accessibilityAddTraits(.isHeader)
    }

    private func pill(_ text: String, ok: Bool) -> some View {
        Text(text)
            .font(.system(size: Theme.size(.pill, typeSize), weight: .semibold))
            .foregroundStyle(ok ? Theme.paint(.ok, scheme).fill : Theme.inkSecondary(scheme))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(Theme.borderControl(scheme), lineWidth: 1))
    }

    private func row<Content: View, Subline: View>(
        _ label: String,
        @ViewBuilder content: () -> Content,
        @ViewBuilder subline: () -> Subline
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 15.5))
                subline()
                    .font(.system(size: Theme.size(.settingsSubline, typeSize)))
                    .lineSpacing(Theme.lineSpacing(typeSize))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            }
            Spacer()
            content()
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// `C-ENTRY`: the pushed screen that holds the one atomic item (`§2.2`–§2.7).
///
/// Write-only by construction: the token field starts empty every time, is cleared on submit and on
/// leaving the screen, and is never re-populated. The **address** is shown again — it is not a secret.
struct BrokerSetupView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var address: String = ""
    @State private var token: String = ""
    @State private var addressError: CopyKey?
    @State private var tokenError: CopyKey?
    @State private var storageError = false
    @State private var showClearAlert = false
    @State private var showCover = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case address, token }

    private var state: AppState { model.state }
    private var hasStoredItem: Bool { model.hasStoredBrokerItem }
    private var canClear: Bool {
        switch state.brokerConfig {
        case .saved, .verified, .rejected: true
        case .notSetUp: false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(model.copy(.brokerSetupTitle))
                    .font(.system(size: Theme.size(.screenTitle, typeSize), weight: .bold))
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 6) {
                    Text(model.copy(.brokerSetupFieldAddress))
                        .font(.system(size: Theme.size(.settingsSubline, typeSize), weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                    TextField("https://", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .address)
                        .font(.system(size: Theme.size(.field, typeSize)))
                        .frame(minHeight: 44)
                        .padding(.horizontal, 10)
                        .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.borderControl(scheme), lineWidth: 1))
                    if let error = addressError {
                        Text(model.copy(error))
                            .font(.system(size: Theme.size(.inlineError, typeSize)))
                            .foregroundStyle(Theme.paint(.danger, scheme).fill)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(model.copy(.brokerSetupFieldToken))
                        .font(.system(size: Theme.size(.settingsSubline, typeSize), weight: .semibold))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                    // Single line, no reveal control, no counter, no `textContentType`.
                    SecureField(hasStoredItem
                                ? model.copy(.brokerSetupTokenPlaceholderSaved)
                                : model.copy(.brokerSetupTokenPlaceholderEmpty),
                                text: $token)
                        .focused($focus, equals: .token)
                        .font(.system(size: Theme.size(.field, typeSize)))
                        .frame(minHeight: 44)
                        .padding(.horizontal, 10)
                        .background(Theme.panel(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Theme.borderControl(scheme), lineWidth: 1))
                        .privacySensitive()
                        .accessibilityLabel(model.copy(.a11yTokenLabel))
                        .accessibilityValue(token.isEmpty
                                            ? model.copy(.a11yTokenValueEmpty)
                                            : model.copy(.a11yTokenValueEntered))
                    if let error = tokenError {
                        Text(model.copy(error))
                            .font(.system(size: Theme.size(.inlineError, typeSize)))
                            .foregroundStyle(Theme.paint(.danger, scheme).fill)
                    }
                    if storageError {
                        Text(model.copy(.brokerSetupErrorStorage))
                            .font(.system(size: Theme.size(.inlineError, typeSize)))
                            .foregroundStyle(Theme.paint(.danger, scheme).fill)
                    }
                }

                Text(model.copy(.brokerSetupFooter))
                    .font(.system(size: Theme.size(.settingsSubline, typeSize)))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                    .lineSpacing(Theme.lineSpacing(typeSize))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 10) {
                    Button {
                        save()
                    } label: {
                        Text(primaryLabel)
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if canClear {
                        Button(role: .destructive) {
                            showClearAlert = true
                        } label: {
                            Text(model.copy(.brokerSetupClear))
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: 358)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(model.copy(.brokerSetupTitle))
        .navigationBarTitleDisplayMode(.inline)
        // The whole screen is privacy-sensitive, and an opaque cover attaches whenever the scene is
        // not active — screenshotting and the app switcher show the cover, never the field (§2.7).
        .privacySensitive()
        .overlay {
            if showCover {
                Rectangle()
                    .fill(Theme.appBackground(scheme))
                    .ignoresSafeArea()
                    .overlay(Text("Híd").font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.inkTertiary(scheme)))
            }
        }
        .onAppear {
            address = model.storedAddress
            focus = .address
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                // `T46`: the token draft is gone from memory, the keyboard closes, the cover shows.
                token = ""
                showCover = true
                focus = nil
            } else {
                showCover = false
            }
        }
        .alert(model.copy(.alertBrokerClearTitle), isPresented: $showClearAlert) {
            Button(model.copy(.alertBrokerClearCancel), role: .cancel) {}
            Button(model.copy(.alertBrokerClearConfirm), role: .destructive) {
                model.clearBroker()
                address = ""
                token = ""
            }
        } message: {
            Text(model.copy(.alertBrokerClearBody))
        }
    }

    /// `Save` until a character is typed with a token stored; then `Replace token` (`T42`).
    private var primaryLabel: String {
        hasStoredItem && !token.isEmpty
            ? model.copy(.brokerSetupReplace)
            : model.copy(.brokerSetupSave)
    }

    private func save() {
        addressError = nil
        tokenError = nil
        storageError = false
        let outcome = model.saveBroker(address: address, token: token)
        switch outcome {
        case .saved:
            // The draft is cleared the instant it is written; nothing re-displays it.
            token = ""
            address = model.storedAddress
        case .rejectedAddress:
            addressError = .brokerSetupErrorAddress
            focus = .address
        case .rejectedToken:
            tokenError = .brokerSetupErrorTokenEmpty
            focus = .token
        case .storageFailed:
            storageError = true
        }
    }
}

/// `PRIV-1`: the consent block, the disclosure, retention and the two storage sentences.
struct PrivacyView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var showConsentOffAlert = false

    private var state: AppState { model.state }

    var body: some View {
        List {
            Section {
                // Status line → the same rows the sheet shows → exactly one action (§3.5).
                Text(statusLine)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary(scheme))
                    .accessibilityIdentifier("privacy.consent.status")

                ForEach(Array(model.consentSheetRows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 6) {
                        PairedLine(language: .hungarian, text: row.hu)
                        PairedLine(language: .german, text: row.de)
                    }
                    .padding(.vertical, 2)
                }

                if state.consent == .granted {
                    Button(role: .destructive) {
                        showConsentOffAlert = true
                    } label: {
                        Text(model.copy(.privacyConsentTurnOff))
                            .font(.system(size: 15.5, weight: .semibold))
                            .frame(minHeight: 44)
                    }
                } else {
                    Button {
                        model.openConsentSheet()
                    } label: {
                        Text(model.copy(.privacyConsentTurnOn))
                            .font(.system(size: 15.5, weight: .semibold))
                            .frame(minHeight: 44)
                    }
                }
            } header: {
                Text(model.copy(.settingsServiceConsentLabel))
            }

            Section {
                Text(model.copy(.privacyMicBody))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            } header: {
                Text(model.copy(.privacyMicTitle))
            }

            Section {
                Text(model.copy(.privacyDataBody))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                Text(model.copy(.privacyDataRetention))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            } header: {
                Text(model.copy(.privacyDataTitle))
            }

            Section {
                Text(model.copy(.privacyStorageTurns))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
                Text(model.copy(.privacyStorageToken))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            } header: {
                Text(model.copy(.privacyStorageTitle))
            }

            Section {
                Text(model.copy(.privacyAudioBody))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            } header: {
                Text(model.copy(.privacyAudioTitle))
            }

            Section {
                Text(model.copy(.privacyEmergencyBody))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            } header: {
                Text(model.copy(.privacyEmergencyTitle))
            }
        }
        .navigationTitle(model.copy(.privacyTitle))
        .navigationBarTitleDisplayMode(.inline)
        // Revocation: system alert, destructive action last, and the app **stays here** (§3.6).
        .alert(model.copy(.alertConsentOffTitle), isPresented: $showConsentOffAlert) {
            Button(model.copy(.alertConsentOffCancel), role: .cancel) {}
            Button(model.copy(.alertConsentOffConfirm), role: .destructive) { model.revokeConsent() }
        } message: {
            Text(model.copy(.alertConsentOffBody))
        }
    }

    private var statusLine: String {
        switch state.consent {
        case .notAsked, .sheetOpen: model.copy(.privacyConsentStatusNotAsked)
        case .granted: model.copy(.privacyConsentStatusOn)
        case .declined: model.copy(.privacyConsentStatusDeclined)
        case .revoked: model.copy(.privacyConsentStatusRevoked)
        }
    }
}
