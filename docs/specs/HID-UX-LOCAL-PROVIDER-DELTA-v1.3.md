# Híd — UX copy delta v1.3: the providers are local

**Status:** accepted 2026-11-26 by the owner decision recorded in
[`ADR-003`](../adr/0003-free-self-hosted-local-pipeline.md) §11.1 and §12, and by the release
audit `t_73f156fd` (defect **QCD-105**: an obsolete cloud-TTS affordance was still shipped).

**What this document supersedes.** Exactly two things in
[`HID-UX-BROKER-CONSENT-DELTA-v1.2.md`](HID-UX-BROKER-CONSENT-DELTA-v1.2.md):

1. **Every string that named a third-party processor.** The deployed broker has
   `providers.tts = "none"`, `asr = local:faster-whisper/base-int8`,
   `mt = local:opus-mt/hu-de+de-hu-int8`, `legacy.providerKeysPresent = 0`, `used = false`
   (live `GET /v1/healthz`, ADR-003 §11.1, `LOCAL-STACK-EVIDENCE.md`). Copy that says
   "Microsoft Azure Speech and Translator" therefore describes a service this build cannot
   reach — it is false, not merely stale.
2. **The `T02a` cloud-play control.** `/v1/synthesize` answers `422 tts.voice_unavailable` on
   every call. A control that can only ever fail is dead UI; the owner decision is "no cloud
   TTS", so the strings it rendered are removed from the shipping deck rather than re-worded.

**What this document does not touch.** The consent axis itself (a session-scoped, companion-aware
"off-device processing" consent), its four states `CN0`–`CN4`, the rationale-before-prompt order,
"microphone permission is not consent", `Continue`/`Not now`, the B1–B6/F1–F8 state vocabulary,
and every other §17 row. The words "Cloud translation" are the v1.2 name of that *consent axis*,
not a claim about a provider; renaming that vocabulary is a spec revision for the design lane, not
a copy fix, and is recorded as a residual in §11.5.

---

### 11.1 Rows removed from the shipping deck

These four `CopyKey` rows exist only to render the `T02a` cloud control, which no longer exists in
the app (`Sources/HidCore/Surfaces.swift` has no `cloudPlayEligible`, `Sources/HidCore/Actions.swift`
has no `cloudPlayTapped`/`requestCloudSpeech`). They are **dropped**, not aliased: a key that
resolves to nothing fails a test instead of shipping a blank label.

| Key | Why it cannot ship |
|---|---|
| `card.playCloudVoice` | "Play with Azure voice" — names a provider that is not configured and cannot be reached |
| `a11y.label.playCloud` | same claim in the VoiceOver label |
| `a11y.hint.playCloud` | same claim in the VoiceOver hint |
| `a11y.announce.playingCloud` | same claim in the playback announcement |

A missing exact-locale voice is now `F2` with `CopyDeck.noVoiceInstructions(...)`: the translation
stays on screen and one local Settings path is named. No server, no wrong-language voice.

### 11.2 English chrome — replacements

| Key | String |
|---|---|
| `consent.lead` | Both of you must agree. Until you do, nothing leaves this iPhone. After that, speech and text go through your own server, which recognises and translates on that machine — no external translation service is involved. |
| `privacy.audio.body` | A translation is spoken by a voice installed on this iPhone. If no installed voice matches German or Hungarian, the translation stays on screen as text — this app never asks a server for audio. |
| `privacy.data.body` | While a turn runs, the sound of your speech goes to your own server. That server recognises the speech and translates the text on the same machine. Nothing is sent to an external translation service. |
| `privacy.data.retention` | Partial transcripts are never translated and never stored. Nothing from a turn leaves your own server for another provider. |

### 11.3 Paired HU/DE — replacements

| Key | Hungarian | German |
|---|---|---|
| `consent.sheet.row.processors` | A felvételt a saját szervere dolgozza fel: ott ismeri fel a beszédet és fordítja le a szöveget. Külső fordítási szolgáltatást nem használ. | Ihre Aufnahme wird auf Ihrem eigenen Server verarbeitet: dort wird die Sprache erkannt und der Text übersetzt. Ein externer Übersetzungsdienst wird nicht verwendet. |
| `consent.sheet.row.voice` | Ha nincs a telefonon a megfelelő hang, a fordítás szövegként marad a képernyőn. Hangot a Beállítások → Kisegítő lehetőségek → Felolvasott tartalom → Hangok menüben adhat hozzá. | Fehlt die passende Stimme auf dem iPhone, bleibt die Übersetzung als Text auf dem Bildschirm. Eine Stimme lässt sich unter Einstellungen → Bedienungshilfen → Gesprochene Inhalte → Stimmen hinzufügen. |

### 11.4 Mechanical rules applied by the generator

* §11.2 rows replace the v1.2 and base rows for the same key (later approved clause wins).
* §11.3 rows replace the paired rows for the same key.
* §11.1 keys are dropped from both tables; `tools/generate_copy_deck.py` refuses to emit them and
  `--check` fails if the generated table disagrees with this document.
* No other row changes; character-level typography from v1.2 §10.1 is untouched.

## 11.5 Residual, recorded rather than silently "fixed"

* The consent axis is still **called** "Cloud translation" in `consent.title`,
  `settings.service.consent.label`, `alert.consentOff.title` and the consent announcements. That
  vocabulary predates the self-hosting decision and describes *off-device processing*, which is
  still what the sheet asks about. Renaming it changes the consent surface itself (a design-lane
  revision, `docs/translation-ux-spec.md` §11), not a copy claim, so it stays as issued here and
  is reported to the design lane instead of being re-written in a packaging card.
* `settings.service.broker.detail.cloudDisabled` is the client rendering of the broker's stable
  `cloud.disabled` code, which the local broker can still emit. It is not an Azure claim.
