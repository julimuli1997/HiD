import Foundation
import HidCore
import SwiftUI

/// §10 Settings — one line per setting, one vertical line for every value.
///
/// The broker form moved to `BrokerSettingsView`: an address field, a token field and two
/// Save/Remove button pairs inside a list is what made this screen read as scattered.
/// Everything that is a *destination* now looks like one, and prose lives where it
/// belongs (the destination screen), not under every label.
struct SettingsView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var showPrivacy = false
    @State private var showClearConfirmation = false
    @State private var showLanguages = false
    @State private var showBroker = false
    @State private var showAppLanguage = false

    private var state: AppState { model.state }

    private var pairTitle: String { "\(Language.hungarian.endonym) ⇄ \(Language.german.endonym)" }

    private var appLanguageName: String {
        switch state.uiLanguage {
        case .english: "English"
        case .hungarian: "Magyar"
        case .german: "Deutsch"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                group("CONVERSATION") {
                    Button { showLanguages = true } label: {
                        SettingsRow(label: "Languages", first: true) {
                            value(pairTitle, chevron: true)
                        }
                    }
                    .buttonStyle(.plain)
                    Button { showAppLanguage = true } label: {
                        SettingsRow(label: "App language") {
                            value(appLanguageName, chevron: true)
                        }
                    }
                    .buttonStyle(.plain)
                }

                group("AUDIO & MICROPHONE") {
                    SettingsRow(label: "Play translations automatically", first: true) {
                        Toggle("", isOn: Binding(
                            get: { state.autoplay },
                            set: { model.send(.setAutoplay($0)) }
                        ))
                        .labelsHidden()
                        .accessibilityLabel("Play translations automatically")
                    }
                    Button { openMicrophoneSettings() } label: {
                        SettingsRow(label: "Microphone access") {
                            value(state.mic == .granted ? "Allowed" : "Off", chevron: true)
                        }
                    }
                    .buttonStyle(.plain)
                    SettingsRow(label: "On-device Hungarian ↔ German") {
                        value(state.offlinePairAvailable ? "Installed" : "Not installed", chevron: false)
                    }
                }

                group("PRIVACY") {
                    Button { showPrivacy = true } label: {
                        SettingsRow(label: "What happens to your audio and text", first: true) {
                            chevron()
                        }
                    }
                    .buttonStyle(.plain)
                    Button { showClearConfirmation = true } label: {
                        SettingsRow(label: "Clear conversation", destructive: true) {
                            EmptyView()
                        }
                    }
                    .buttonStyle(.plain)
                }

                group("CLOUD") {
                    Button { showBroker = true } label: {
                        SettingsRow(label: "Broker", first: true) {
                            value(model.brokerOrigin == nil ? "Not set" : "Set", chevron: true)
                        }
                    }
                    .buttonStyle(.plain)
                }

                footer
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.bottom, 40)
        }
        .background(Theme.appBackground(scheme).ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showPrivacy) { PrivacyView(model: model) }
        .navigationDestination(isPresented: $showBroker) { BrokerSettingsView(model: model) }
        .sheet(isPresented: $showLanguages) { LanguageSheetView(model: model) }
        .confirmationDialog("App language", isPresented: $showAppLanguage, titleVisibility: .visible) {
            // §10: chrome only. Never what you speak or hear.
            Button("English") { model.send(.setUILanguage(.english)) }
            Button("Magyar") { model.send(.setUILanguage(.hungarian)) }
            Button("Deutsch") { model.send(.setUILanguage(.german)) }
            Button(model.copy(.cardCancel), role: .cancel) {}
        }
        .alert("Clear this conversation?", isPresented: $showClearConfirmation) {
            Button(model.copy(.cardCancel), role: .cancel) {}
            Button("Clear", role: .destructive) { model.send(.clearConfirmed) }
        } message: {
            Text(model.copy(.clearConfirmationBody))
        }
    }

    // MARK: pieces

    @ViewBuilder
    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .tracking(0.55)
                .foregroundStyle(Theme.inkTertiary(scheme))
                .padding(.leading, 16)
            VStack(spacing: 0) { content() }
                .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.top, 20)
    }

    /// Every value is the same size, weight and colour, and every chevron sits on the same
    /// 16 pt trailing inset — that is what stops the right edge from going ragged.
    private func value(_ text: String, chevron: Bool) -> some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.system(size: 15.5))
                .foregroundStyle(Theme.inkTertiary(scheme))
                .lineLimit(1)
            if chevron { self.chevron() }
        }
    }

    private func chevron() -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.inkTertiary(scheme))
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Text("For everyday conversation. Not for medical, legal or emergency use.")
            Text("Híd \(Self.versionLine) · iPhone")
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.inkTertiary(scheme))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .padding(.top, 22)
    }

    /// §10: the status row opens iOS Settings — the app can never grant the permission
    /// itself, so the row must lead somewhere useful.
    private func openMicrophoneSettings() {
        guard state.mic != .granted,
              let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// ADR §10 pins the version in `project.yml`; read it back from the built bundle so this
    /// line can never drift from the product again.
    static var versionLine: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }
}

/// One row of a settings card: label on the left, one trailing control, hairline above
/// (inset to the label, as iOS does) except for the first row of a group.
struct SettingsRow<Trailing: View>: View {
    let label: String
    var first: Bool = false
    var destructive: Bool = false
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 15.5))
                .foregroundStyle(destructive ? Theme.paint(.danger, scheme).fill : Theme.inkPrimary(scheme))
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .frame(minHeight: 52)
        .padding(.horizontal, 16)
        .overlay(alignment: .top) {
            if !first {
                Rectangle()
                    .fill(Theme.separator(scheme))
                    .frame(height: 0.5)
                    .padding(.leading, 16)
            }
        }
        .contentShape(Rectangle())
    }
}

/// The broker's address and token, on their own pushed screen. Same behaviour as the old
/// inline block: the token draft is cleared the moment it is saved and never re-populated
/// from the Keychain; the origin is not a secret, so it stays in the field for editing.
struct BrokerSettingsView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var tokenDraft = ""
    @State private var originDraft = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Address")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.55)
                            .foregroundStyle(Theme.inkTertiary(scheme))
                        TextField("https://…", text: $originDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.system(size: 15))
                            .accessibilityLabel("Broker address")
                            .onSubmit { saveOrigin() }
                        HStack(spacing: 16) {
                            Button("Save address") { saveOrigin() }
                                .disabled(originDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if model.brokerOrigin != nil {
                                Button("Remove", role: .destructive) {
                                    model.clearBrokerOrigin()
                                    originDraft = ""
                                }
                            }
                            Spacer()
                        }
                        .font(.system(size: 13, weight: .semibold))
                    }
                }

                card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Token")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.55)
                            .foregroundStyle(Theme.inkTertiary(scheme))
                        Text(model.brokerTokenProvisioned
                             ? "Saved in this iPhone's Keychain. It is never shown again."
                             : "Cloud translation stays off until a token is saved.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.inkSecondary(scheme))
                        SecureField("Paste token", text: $tokenDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 15))
                            .accessibilityLabel("Broker token")
                            .onSubmit { save() }
                        HStack(spacing: 16) {
                            Button("Save") { save() }
                                .disabled(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            if model.brokerTokenProvisioned {
                                Button("Remove", role: .destructive) {
                                    model.clearBrokerToken()
                                    tokenDraft = ""
                                }
                            }
                            Spacer()
                        }
                        .font(.system(size: 13, weight: .semibold))

                        if let message = model.brokerConfigurationMessage {
                            Text(message)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.inkSecondary(scheme))
                        }
                    }
                }

                Text("Personal build: the address and the token are entered here, on this iPhone. "
                     + "The token is the only credential the app has; it lives in the iOS Keychain "
                     + "and is never written to the repository, the app bundle or any log.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.inkTertiary(scheme))
                    .padding(.horizontal, 16)
            }
            .padding(.horizontal, Theme.pageMargin)
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        .background(Theme.appBackground(scheme).ignoresSafeArea())
        .navigationTitle("Broker")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if originDraft.isEmpty { originDraft = model.brokerOrigin ?? "" }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.card(scheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// The draft is handed over and cleared immediately: the value never stays in view state,
    /// and a rejected token has to be pasted again rather than kept around on screen.
    private func save() {
        let candidate = tokenDraft
        tokenDraft = ""
        model.saveBrokerToken(candidate)
    }

    private func saveOrigin() {
        model.saveBrokerOrigin(originDraft)
    }
}

/// §11.1 Privacy. Four short blocks; §11.2 the data-handling sentence is generated.
struct PrivacyView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme

    /// §11.2 rule 2: no claim the contract cannot prove. Until the processing contract is
    /// confirmed the shorter sentence ships, never a vaguer-but-stronger one.
    private let dataHandling = "Your speech is processed to translate it."

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                block("Microphone",
                      "Híd asks for the microphone the first time you tap a language, and records only "
                      + "while one turn is running. There is no always-listening mode and no wake word.")
                block("Audio and text", dataHandling)
                block("Storage",
                      "Turns live in memory while the app is open. Nothing is written to storage, backed "
                      + "up or added to a history. Closing the app or tapping Clear removes them.")
                block("Not for emergencies",
                      "Machine translation can be wrong. Do not use Híd for medical, legal or emergency "
                      + "conversations.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(Theme.appBackground(scheme).ignoresSafeArea())
        .navigationTitle("What happens to your audio and text")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func block(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 15.5, weight: .semibold))
            Text(body)
                .font(.system(size: 13))
                .foregroundStyle(Theme.inkSecondary(scheme))
        }
    }
}
