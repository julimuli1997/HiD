# iOS build evidence — this exact digest, on the signing host

Everything below was run on the packaged tarball, extracted to a throwaway directory
(`/tmp/hidq-5711d156/hid-translator`), never on an edited tree.

| | |
|---|---|
| Host | `your-host.local`, macOS **27.2.0** (Darwin 27.2.0), arm64 (T8132) |
| Xcode | **27.2 (27B52)**, iOS SDK 27.2 |
| Swift (macOS) | **6.4.2** (swiftlang-6.4.2.1.9), target `arm64-apple-macosx27.2.0` |
| XcodeGen | 2.46.0 |
| Artifact | `/tmp/hid-translator-t_5711d156.tar.gz`, sha256 `34313cd5…4856aa`, **183 382 B** |
| Tree check | `sha256sum -c MANIFEST.sha256` → **73 OK** before, and again after every build below |
| Signing host caveat | the login keychain is not available to this SSH session, so `codesign` fails for any binary (`errSecInternalComponent`) — a host fact, not a project fact |

## 1. Project generation

```
xcodegen --version            → Version: 2.46.0
xcodegen generate             → Created project at …/Hid.xcodeproj
sha256sum -c MANIFEST.sha256  → 73 OK   (generation did not rewrite the tree)
```

## 2. Unsigned simulator build — PASS

```
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build
→ ** BUILD SUCCEEDED **   exit 0   ·  0 `error:` lines  ·  0 compiler warnings
```
The single `warning:` line in the log is the AppIntents metadata processor
(`Metadata extraction skipped, no AppIntents.framework dependency found`), not a compiler
diagnostic. Log: `sim.log` (191 899 B, sha256 `376bada6…449d9a`).

## 3. Unsigned device build (`generic/platform=iOS`) — PASS

```
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination "generic/platform=iOS" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
→ ** BUILD SUCCEEDED **   exit 0   ·  0 `error:` lines  ·  0 non-AppIntents warnings
```
Log: `device-unsigned.log` (91 957 B, sha256 `fa71729b…383c62`).

## 4. Signed device build with the personal team — **compiles and links, signing blocked**

```
xcodebuild -project Hid.xcodeproj -scheme Hid \
  -destination "id=00000000-0000000000000000" \
  DEVELOPMENT_TEAM=MGUHXFAC67 CODE_SIGN_STYLE=Automatic -allowProvisioningUpdates build
→ exit 65, ** BUILD FAILED **, 0 `error:` lines
   Provisioning Profile: "iOS Team Provisioning Profile: com.hid.translator.Hid"   ← provisioning OK
   …/Hid.app/Hid.debug.dylib: errSecInternalComponent                              ← signing, host keychain
```

The product of that run is a complete, **unsigned** device bundle — proof that the target
compiled and linked for the phone:

```
Hid.app/Info.plist  CFBundleIdentifier            com.hid.translator.Hid
                    CFBundleShortVersionString    1.1
                    CFBundleVersion               2
                    BrokerBaseURL                 https://speech-broker.not-provisioned.invalid
                    MinimumOSVersion              17.0
                    UIDeviceFamily                [1]
Hid.app/Hid         Mach-O 64-bit executable arm64
codesign -d --entitlements - Hid.app  →  "code object is not signed at all"   (nothing claimed)
```

So: **compile + link for the device: PASS. Signing: BLOCKED on the host keychain** — exactly
the blocker QC recorded, reproduced independently on this digest. Do not read this as an
install or a launch.

Log: `device-signed.log` (19 915 B, sha256 `73e450b9…8e7046`).

## 5. Cross-toolchain tests on macOS — PASS

```
swift test                    → Executed 109 tests, with 0 failures
python3 tools/generate_contracts.py --check → generated contract sources are up to date
python3 tools/check_app_static.py           → 0 problems
sha256sum -c MANIFEST.sha256                → 73 OK (build steps left the tree untouched)
```
Log: `mac-swifttest.log` (26 129 B, sha256 `aec93fbe…21cc00`).

## 6. What this does **not** show

- A signed build, an install, a launch, a turned-on microphone, a broker request, or any
  accuracy/latency/recovery/egress number. All of that still requires the keychain, a token,
  a reachable origin and the device — QC owns it.
- The Xcode 26.2 pin of ADR §10: only 27.2 is installed. The tree compiles with 27.2; the pin
  remains an unverified intent.
