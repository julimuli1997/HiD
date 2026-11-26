import Foundation

/// The closed set of copy keys the machine and the views use.
///
/// Naming is the deck's own: every `rawValue` is the key as written in
/// `docs/translation-ux-spec.md` §17 (v1.1.1) or in
/// `docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md` §10 (v1.2). The strings themselves live in
/// `CopyDeckTable.swift`, which `tools/generate_copy_deck.py` derives from those two documents —
/// so a key whose text drifted from its clause cannot silently pass.
///
/// Paired (Hungarian/German) surfaces are **not** keys here: they are two elements per row and
/// are addressed through `PairedSet`, because a bilingual block is a layout object, not a string.
public enum CopyKey: String, Sendable, CaseIterable, Hashable {
    // MARK: §17.1 navigation, empty state and dock
    case navBack = "nav.back"
    case navSettings = "nav.settings"
    case navClear = "nav.clear"
    case navLanguages = "nav.languages"
    case pairChip = "pair.chip"
    case emptyTitle = "empty.title"
    case dockSpeakerA = "dock.speakerA"
    case dockSpeakerB = "dock.speakerB"
    case dockStop = "dock.stop"
    case dockListening = "dock.listening"
    case dockPlaying = "dock.playing"
    case dockMicOffDuringPlayback = "dock.micOffDuringPlayback"
    /// Retained and suppressed: `L01` means the typed fallback is not built (§10.1).
    case dockTypeInstead = "dock.typeInstead"
    case dockCaptionMicOff = "dock.caption.micOff"
    case dockCaptionMicRestricted = "dock.caption.micRestricted"
    case dockCaptionOffline = "dock.caption.offline"
    case dockCaptionPair = "dock.caption.pair"
    case dockCaptionSeparator = "dock.caption.separator"

    // MARK: §17.2 cards and status
    case cardTranslating = "card.translating"
    case cardStillTranslating = "card.stillTranslating"
    case cardSlowBody = "card.slowBody"
    case cardCancel = "card.cancel"
    case cardRetry = "card.retry"
    case cardRetryAudio = "card.retryAudio"
    case cardFailed = "card.failed"
    case cardAsrFailed = "card.asrFailed"
    case cardNotTranslated = "card.notTranslated"
    case cardCancelled = "card.cancelled"
    case cardNothingHeard = "card.nothingHeard"
    case cardAudioUnavailable = "card.audioUnavailable"
    case cardNoVoice = "card.noVoice"
    case cardVoiceSettings = "card.voiceSettings"
    case cardTurnEndedLeft = "card.turnEndedLeft"
    case cardTurnEndedInterruption = "card.turnEndedInterruption"
    case cardStoppedAtOneMinute = "card.stoppedAtOneMinute"
    case cardListeningPrompt = "card.listeningPrompt"
    /// Retained and suppressed under `L01` (§10.1).
    case cardTypedOnDevice = "card.typedOnDevice"
    case cardUnavailableSuffix = "card.unavailableSuffix"
    case cardStatusLine = "card.statusLine"
    case errorNoConnection = "error.noConnection"
    case errorServiceUnavailable = "error.serviceUnavailable"
    case errorTimeout = "error.timeout"
    case errorAsrTimeout = "error.asrTimeout"
    case errorCouldNotProcess = "error.couldNotProcess"

    // MARK: §17.4 banners, actions and toasts
    case bannerMicDeniedTitle = "banner.micDenied.title"
    case bannerMicDeniedBody = "banner.micDenied.body"
    case bannerMicRestrictedTitle = "banner.micRestricted.title"
    case bannerMicRestrictedBody = "banner.micRestricted.body"
    case bannerMicReadyTitle = "banner.micReady.title"
    case bannerOfflineTitle = "banner.offline.title"
    case bannerOfflineBody = "banner.offline.body"
    /// Retained and unreachable under `L01` (§7.4).
    case bannerOfflineTypedTitle = "banner.offlineTyped.title"
    case bannerOfflineTypedBody = "banner.offlineTyped.body"
    case bannerPairTitle = "banner.pair.title"
    case bannerPairBody = "banner.pair.body"
    case actionOpenSettings = "action.openSettings"
    case actionNotNow = "action.notNow"
    case actionContinue = "action.continue"
    case actionTryAgain = "action.tryAgain"
    case actionCheckAgain = "action.checkAgain"
    case actionSettings = "action.settings"
    case actionOpenAppSettings = "action.openAppSettings"
    case actionReviewConsent = "action.reviewConsent"
    case toastMicOn = "toast.micOn"
    case toastCleared = "toast.cleared"
    case toastStale = "toast.stale"
    case toastConsentOn = "toast.consentOn"

    // MARK: §17.5 sheets, settings, privacy, clear
    case sheetPairTitle = "sheet.pair.title"
    case sheetPairSubtitle = "sheet.pair.subtitle"
    case sheetPairFooter = "sheet.pair.footer"
    case sheetPairDone = "sheet.pair.done"
    case sheetPairClose = "sheet.pair.close"
    case sheetPairRunningSubtitle = "sheet.pair.runningSubtitle"
    case sheetPairSpeakingNow = "sheet.pair.speakingNow"
    case sheetPairWaitingFor = "sheet.pair.waitingFor"
    case sheetPairBlocked = "sheet.pair.blocked"
    case sheetPairUnavailableRow = "sheet.pair.unavailableRow"
    case micRationaleTitle = "mic.rationale.title"
    case micRationaleFine = "mic.rationale.fine"
    case infoPlistMicUsage = "infoPlist.micUsage"
    case settingsTitle = "settings.title"
    case settingsSectionConversation = "settings.section.conversation"
    case settingsSectionAudio = "settings.section.audio"
    case settingsSectionMicrophone = "settings.section.microphone"
    case settingsSectionService = "settings.section.service"
    case settingsSectionOffline = "settings.section.offline"
    case settingsSectionPrivacy = "settings.section.privacy"
    case settingsSectionAbout = "settings.section.about"
    case settingsLanguagesLabel = "settings.languages.label"
    case settingsLanguagesSubline = "settings.languages.subline"
    case settingsAutoplayLabel = "settings.autoplay.label"
    case settingsAutoplaySubline = "settings.autoplay.subline"
    case settingsMicLabel = "settings.mic.label"
    case settingsMicSublineAllowed = "settings.mic.subline.allowed"
    case settingsMicSublineOff = "settings.mic.subline.off"
    case settingsMicPillAllowed = "settings.mic.pill.allowed"
    case settingsMicPillOff = "settings.mic.pill.off"
    case settingsPacksLabel = "settings.packs.label"
    case settingsPacksSubline = "settings.packs.subline"
    case settingsPacksPillInstalled = "settings.packs.pill.installed"
    case settingsPacksPillNotInstalled = "settings.packs.pill.notInstalled"
    case settingsPrivacyLabel = "settings.privacy.label"
    case settingsClearLabel = "settings.clear.label"
    case settingsClearSubline = "settings.clear.subline"
    case settingsClearAction = "settings.clear.action"
    case settingsVersionLabel = "settings.version.label"
    case settingsFooter = "settings.footer"
    case privacyTitle = "privacy.title"
    case privacyMicTitle = "privacy.mic.title"
    case privacyMicBody = "privacy.mic.body"
    case privacyDataTitle = "privacy.data.title"
    case privacyDataBody = "privacy.data.body"
    case privacyDataRetention = "privacy.data.retention"
    case privacyProviderFallback = "privacy.providerFallback"
    case privacyDataBodyFallback = "privacy.data.bodyFallback"
    case privacyStorageTitle = "privacy.storage.title"
    case privacyStorageTurns = "privacy.storage.turns"
    case privacyStorageToken = "privacy.storage.token"
    case privacyAudioTitle = "privacy.audio.title"
    case privacyAudioBody = "privacy.audio.body"
    case privacyEmergencyTitle = "privacy.emergency.title"
    case privacyEmergencyBody = "privacy.emergency.body"
    case alertClearTitle = "alert.clear.title"
    case alertClearCancel = "alert.clear.cancel"
    case alertClearConfirm = "alert.clear.confirm"

    // MARK: delta §10.2 — new and changed English chrome
    case bannerConfigTitle = "banner.config.title"
    case bannerConfigBody = "banner.config.body"
    case bannerTokenTitle = "banner.token.title"
    case bannerTokenBody = "banner.token.body"
    case bannerConsentOffTitle = "banner.consentOff.title"
    case bannerConsentOffBody = "banner.consentOff.body"
    case bannerConsentRevokedTitle = "banner.consentRevoked.title"
    case bannerConsentRevokedBody = "banner.consentRevoked.body"
    case bannerUnreachableTitle = "banner.unreachable.title"
    case bannerUnreachableBody = "banner.unreachable.body"
    case bannerServiceUnavailableTitle = "banner.serviceUnavailable.title"
    case bannerServiceUnavailableBody = "banner.serviceUnavailable.body"
    case alertConsentOffTitle = "alert.consentOff.title"
    case alertConsentOffBody = "alert.consentOff.body"
    case alertConsentOffCancel = "alert.consentOff.cancel"
    case alertConsentOffConfirm = "alert.consentOff.confirm"
    case alertBrokerClearTitle = "alert.brokerClear.title"
    case alertBrokerClearBody = "alert.brokerClear.body"
    case alertBrokerClearCancel = "alert.brokerClear.cancel"
    case alertBrokerClearConfirm = "alert.brokerClear.confirm"
    case dockCaptionBrokerMissing = "dock.caption.brokerMissing"
    case dockCaptionTokenRejected = "dock.caption.tokenRejected"
    case dockCaptionConsentOff = "dock.caption.consentOff"
    case dockCaptionBrokerUnreachable = "dock.caption.brokerUnreachable"
    case dockCaptionServiceUnavailable = "dock.caption.serviceUnavailable"
    case dockCaptionOverflow = "dock.caption.overflow"
    case consentTitle = "consent.title"
    case consentLead = "consent.lead"
    case consentAgree = "consent.agree"
    case settingsServiceBrokerLabel = "settings.service.broker.label"
    case settingsServiceBrokerPillSetUp = "settings.service.broker.pill.setUp"
    case settingsServiceBrokerPillNotSetUp = "settings.service.broker.pill.notSetUp"
    case settingsServiceBrokerSublineNotSetUp = "settings.service.broker.subline.notSetUp"
    case settingsServiceBrokerSublineSaved = "settings.service.broker.subline.saved"
    case settingsServiceBrokerSublineVerified = "settings.service.broker.subline.verified"
    case settingsServiceBrokerSublineRejected = "settings.service.broker.subline.rejected"
    case settingsServiceBrokerSublineNotReachable = "settings.service.broker.subline.notReachable"
    case settingsServiceBrokerDetailCloudDisabled = "settings.service.broker.detail.cloudDisabled"
    case settingsServiceBrokerDetailProviderAuth = "settings.service.broker.detail.providerAuth"
    case settingsServiceBrokerDetailLastError = "settings.service.broker.detail.lastError"
    case settingsServiceConsentLabel = "settings.service.consent.label"
    case settingsServiceConsentPillOn = "settings.service.consent.pill.on"
    case settingsServiceConsentPillOff = "settings.service.consent.pill.off"
    case settingsServiceConsentSublineOn = "settings.service.consent.subline.on"
    case settingsServiceConsentSublineOff = "settings.service.consent.subline.off"
    case settingsOfflinePillNotAvailable = "settings.offline.pill.notAvailable"
    case settingsOfflineSublineNotAvailable = "settings.offline.subline.notAvailable"
    case brokerSetupTitle = "broker.setup.title"
    case brokerSetupFieldAddress = "broker.setup.field.address"
    case brokerSetupFieldToken = "broker.setup.field.token"
    case brokerSetupTokenPlaceholderEmpty = "broker.setup.token.placeholder.empty"
    case brokerSetupTokenPlaceholderSaved = "broker.setup.token.placeholder.saved"
    case brokerSetupFooter = "broker.setup.footer"
    case brokerSetupSave = "broker.setup.save"
    case brokerSetupReplace = "broker.setup.replace"
    case brokerSetupClear = "broker.setup.clear"
    case brokerSetupErrorAddress = "broker.setup.error.address"
    case brokerSetupErrorTokenEmpty = "broker.setup.error.tokenEmpty"
    case brokerSetupErrorStorage = "broker.setup.error.storage"
    case privacyConsentStatusOn = "privacy.consent.status.on"
    case privacyConsentStatusDeclined = "privacy.consent.status.declined"
    case privacyConsentStatusRevoked = "privacy.consent.status.revoked"
    case privacyConsentStatusNotAsked = "privacy.consent.status.notAsked"
    case privacyConsentTurnOn = "privacy.consent.turnOn"
    case privacyConsentTurnOff = "privacy.consent.turnOff"
    case cardReasonConnectionLostWhileListening = "card.reason.connectionLostWhileListening"
    case cardReasonServiceAccessDenied = "card.reason.serviceAccessDenied"
    case errorConsentOff = "error.consentOff"
    case cardSentStateSpeechSent = "card.sentState.speechSent"
    case cardSentStateTextSent = "card.sentState.textSent"

    // MARK: delta §10.4 — accessibility deck
    case a11yTokenLabel = "a11y.token.label"
    case a11yTokenValueEmpty = "a11y.token.value.empty"
    case a11yTokenValueEntered = "a11y.token.value.entered"
    case a11yDockSummaryDisabled = "a11y.dock.summary.disabled"
    case a11yValueUnavailableReason = "a11y.value.unavailable.reason"
    case a11yHintOpenAppSettingsConfig = "a11y.hint.openAppSettings.config"
    case a11yHintOpenAppSettingsToken = "a11y.hint.openAppSettings.token"
    case a11yHintOpenAppSettingsServiceUnavailable = "a11y.hint.openAppSettings.serviceUnavailable"
    case a11yHintReviewConsent = "a11y.hint.reviewConsent"
    case a11yHintTryAgainB05a = "a11y.hint.tryAgain.b05a"
    case a11yHintTryAgainB05b = "a11y.hint.tryAgain.b05b"
    case a11yHintRetryConsentOff = "a11y.hint.retry.consentOff"
    case a11yHintConsentAgree = "a11y.hint.consentAgree"
    case a11yHintConsentNotNow = "a11y.hint.consentNotNow"
    case a11yHintSpokenContent = "a11y.hint.spokenContent"
    case a11yAnnounceB01 = "a11y.announce.b01"
    case a11yAnnounceB02 = "a11y.announce.b02"
    case a11yAnnounceB02MidTurn = "a11y.announce.b02.midTurn"
    case a11yAnnounceB04a = "a11y.announce.b04a"
    /// Issued by the deck; **not rendered** in this tree (§10 R1a — the `.consentRevoked` pair
    /// is the one announcement for the revocation frame).
    case a11yAnnounceB04b = "a11y.announce.b04b"
    case a11yAnnounceB05a = "a11y.announce.b05a"
    case a11yAnnounceB05b = "a11y.announce.b05b"
    case a11yAnnounceB05c = "a11y.announce.b05c"
    case a11yAnnounceB06r = "a11y.announce.b06r"
    case a11yAnnounceB06t = "a11y.announce.b06t"
    case a11yAnnounceB07 = "a11y.announce.b07"
    case a11yAnnounceConsentGranted = "a11y.announce.consentGranted"
    case a11yAnnounceConsentDeclined = "a11y.announce.consentDeclined"
    case a11yAnnounceConsentRevoked = "a11y.announce.consentRevoked"
    case a11yAnnounceConsentRevokedMidTurn = "a11y.announce.consentRevoked.midTurn"
    case a11yAnnounceBrokerSaved = "a11y.announce.brokerSaved"
    /// Issued by the deck; **not rendered** in this tree (§10 R1b — it is absent from `B02`'s
    /// copy set, so `a11y.announce.b02` is the announcement).
    case a11yAnnounceBrokerRejected = "a11y.announce.brokerRejected"
    case a11yAnnounceMicRationaleDismissed = "a11y.announce.micRationaleDismissed"
    /// The two listening announcements are issued in the speaker's language (§10.4).
    case a11yAnnounceListeningHu = "a11y.announce.listening.hu"
    case a11yAnnounceListeningDe = "a11y.announce.listening.de"
}

/// A paired (Hungarian then German) surface: two elements, each in its own language.
public enum PairedSet: String, Sendable, CaseIterable, Hashable {
    case bannerPaused = "banner.paused.paired"
    case bannerConsentDeclined = "banner.consentDeclined.paired"
    case bannerConsentRevoked = "banner.consentRevoked.paired"
    case bannerUnreachable = "banner.unreachable.paired"
    case consentRowLeaves = "consent.sheet.row.leaves"
    case consentRowProcessors = "consent.sheet.row.processors"
    case consentRowRetention = "consent.sheet.row.retention"
    case consentRowVoice = "consent.sheet.row.voice"
    case micRationale = "mic.rationale.body"
    case micDenied = "paired.micDenied"
    case micRestricted = "paired.micRestricted"
    case offline = "paired.offline"
    case offlineTyped = "paired.offlineTyped"
    case pairUnavailable = "paired.pairUnavailable"
    case clearConfirmation = "paired.clearConfirmation"
    case emptyRow = "paired.empty.row"
    case emptyCaption = "paired.empty.caption"
}

/// The reason line printed under a failure. `F1-failed` carries a service reason only; a
/// consent withdrawal is `F8` and a user `Cancel` is `F1-cancelled` (delta §6.4).
extension TranslationFailure {
    public var copyKey: CopyKey? {
        switch self {
        case .noConnection: .errorNoConnection
        case .serviceUnavailable: .errorServiceUnavailable
        case .timeout: .errorTimeout
        case .asrTimeout: .errorAsrTimeout
        case .couldNotProcess: .errorCouldNotProcess
        case .cancelledByUser: nil
        case .serviceAccessDenied: .cardReasonServiceAccessDenied
        }
    }

    /// True when the card must not say "Translation failed".
    public var isServiceFailure: Bool {
        switch self {
        case .noConnection, .serviceUnavailable, .timeout, .asrTimeout, .couldNotProcess, .serviceAccessDenied: true
        case .cancelledByUser: false
        }
    }

    /// The title key of the card in `F1`.
    public var titleKey: CopyKey {
        switch self {
        case .asrTimeout: .cardAsrFailed
        case .cancelledByUser: .cardNotTranslated
        default: .cardFailed
        }
    }

    public var footerKey: CopyKey? { copyKey }
}

/// UI language. Chrome is English (base §17, delta §10); the two other cases exist because the
/// **paired** surfaces are rendered per language, never as a chrome localisation (D9/D10).
public enum UILanguage: String, Sendable, Codable, CaseIterable, Hashable {
    case english = "en"
    case hungarian = "hu"
    case german = "de"

    public var locale: String {
        switch self {
        case .english: "en"
        case .hungarian: "hu-HU"
        case .german: "de-DE"
        }
    }
}
