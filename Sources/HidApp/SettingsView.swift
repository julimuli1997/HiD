import Foundation
import HidCore
import SwiftUI

/// §10 Settings. Pushed screen; returning preserves the conversation.
struct SettingsView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var showPrivacy = false
    @State private var showClearConfirmation = false
    @State private var showLanguages = false
    /// Write-only: the token draft is cleared the moment it is saved and never re-populated
    /// from the Keychain.
    @State private var tokenDraft = ""
    /// The origin is not a secret, so it is pre-filled for editing.
    @State private var originDraft = ""

    private var state: AppState { model.state }

    var body: some View {
        List {
            Section {
                row("Languages") {
                    Text("Magyar ⇄ Deutsch").font(.system(size: 13, weight: .semibold))
                } subline: {
                    Text("Fixed pair in this version — no other languages.")
                }
                .onTapGesture { showLanguages = true }

                row("App language") {
                    Picker("", selection: Binding(
                        get: { state.uiLanguage },
                        set: { model.send(.setUILanguage($0)) }
                    )) {
                        Text("English").tag(UILanguage.english)
                        Text("Magyar").tag(UILanguage.hungarian)
                        Text("Deutsch").tag(UILanguage.german)
                    }
                    .labelsHidden()
                } subline: {
                    // B3: §17 only localises part of the chrome; the rest falls back to
                    // English. Documented in SPEC-GAPS rather than invented.
                    Text("Changes menus only. Never what you speak or hear.")
                }
            } header: {
                Text("Conversation")
            }

            Section {
                row("Play translations automatically") {
                    Toggle("", isOn: Binding(
                        get: { state.autoplay },
                        set: { model.send(.setAutoplay($0)) }
                    ))
                    .labelsHidden()
                } subline: {
                    Text("Off by default. When off, tap ▶ on any turn.")
                }
            } header: {
                Text("Audio")
            }

            Section {
                row("Microphone access") {
                    Text(state.mic == .granted ? "Allowed" : "Off")
                        .font(.system(size: 13, weight: .semibold))
                } subline: {
                    Text(state.mic == .granted
                         ? "Only while you hold a turn."
                         : "Off — speech is unavailable.")
                }
            } header: {
                Text("Microphone")
            }

            Section {
                row("On-device Hungarian ↔ German") {
                    Text(state.offlinePairAvailable ? "Installed" : "Not installed")
                        .font(.system(size: 13, weight: .semibold))
                } subline: {
                    Text("Typed translation only. Speech always needs a connection.")
                }
            } header: {
                Text("Offline")
            }

            Section {
                Button {
                    showPrivacy = true
                } label: {
                    HStack {
                        Text("What happens to your audio and text")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.inkTertiary(scheme))
                    }
                }

                Button(role: .destructive) {
                    showClearConfirmation = true
                } label: {
                    HStack {
                        Text("Clear conversation")
                        Spacer()
                        Text("Clear").font(.system(size: 13, weight: .semibold))
                    }
                }
            } header: {
                Text("Privacy")
            } footer: {
                Text("For everyday conversation. Not for medical, legal or emergency use.")
            }

            Section {
                row("Broker address") {
                    Text(model.brokerOrigin == nil ? "Not set" : "Set")
                        .font(.system(size: 13, weight: .semibold))
                } subline: {
                    Text(model.brokerOrigin ?? "Cloud translation is off until an https address is saved.")
                }

                TextField("https://…", text: $originDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 15))
                    .accessibilityLabel("Broker address")
                    .onSubmit { saveOrigin() }

                HStack {
                    Button("Save address") { saveOrigin() }
                        .disabled(originDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    if model.brokerOrigin != nil {
                        Button("Remove", role: .destructive) {
                            model.clearBrokerOrigin()
                            originDraft = ""
                        }
                    }
                }

                row("Broker token") {
                    Text(model.brokerTokenProvisioned ? "Saved" : "Not set")
                        .font(.system(size: 13, weight: .semibold))
                } subline: {
                    Text(model.brokerTokenProvisioned
                         ? "Stored in this iPhone's Keychain. It is never shown again."
                         : "Cloud translation stays off until a token is saved.")
                }

                SecureField("Paste token", text: $tokenDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 15))
                    .accessibilityLabel("Broker token")
                    .onSubmit { save() }

                HStack {
                    Button("Save") { save() }
                        .disabled(tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer()
                    if model.brokerTokenProvisioned {
                        Button("Remove", role: .destructive) {
                            model.clearBrokerToken()
                            tokenDraft = ""
                        }
                    }
                }

                if let message = model.brokerConfigurationMessage {
                    Text(message)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.inkSecondary(scheme))
                }
            } header: {
                Text("Cloud")
            } footer: {
                Text("Personal build: the address and the token are entered here, on this iPhone. The token is the only credential the app has; it lives in the iOS Keychain and is never written to the repository, the app bundle or any log.")
            }

            Section {
                row("Version") {
                    Text("Híd \(Self.versionLine) · iPhone").font(.system(size: 13))
                } subline: {
                    Text("")
                }
            } header: {
                Text("About")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showPrivacy) { PrivacyView(model: model) }
        .sheet(isPresented: $showLanguages) { LanguageSheetView(model: model) }
        .alert("Clear this conversation?", isPresented: $showClearConfirmation) {
            Button(model.copy(.cardCancel), role: .cancel) {}
            Button("Clear", role: .destructive) { model.send(.clearConfirmed) }
        } message: {
            Text(model.copy(.clearConfirmationBody))
        }
        .onAppear {
            if originDraft.isEmpty { originDraft = model.brokerOrigin ?? "" }
        }
    }

    /// The draft is handed over and cleared immediately: the value never stays in view state,
    /// and a rejected token has to be pasted again rather than kept around on screen.
    private func save() {
        let candidate = tokenDraft
        tokenDraft = ""
        model.saveBrokerToken(candidate)
    }

    /// The origin is not a secret, so it stays in the field for editing.
    private func saveOrigin() {
        model.saveBrokerOrigin(originDraft)
    }

    /// ADR §10 pins the version in `project.yml`; read it back from the built bundle so this
    /// row can never drift from the product again.
    private static var versionLine: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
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
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.inkSecondary(scheme))
            }
            Spacer()
            content()
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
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
        List {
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
        .padding(.vertical, 6)
    }
}
