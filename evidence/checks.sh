#!/bin/bash
# Acceptance checks for candidate 1.1 (6) on the Linux worker. Prints KEY=VALUE lines so the
# summary is greppable, and writes the same text to evidence/linux-checks.log.
set -u
cd "$(dirname "$0")/.." || exit 1
OUT=evidence/linux-checks.log
export PATH=/home/user/.local/swift/usr/bin:$PATH

{
  echo "== environment"
  echo "host=$(uname -srm)"
  echo "python3=$(python3 --version 2>&1)"
  echo "swift=$(swift --version 2>&1 | head -2 | tr '\n' ' ')"
  echo
  echo "== 1. contract generator"
  python3 tools/generate_contracts.py --check; echo "contracts_check_exit=$?"
  echo
  echo "== 2. copy-deck generator"
  python3 tools/generate_copy_deck.py --check; echo "copy_deck_check_exit=$?"
  echo
  echo "== 3. app-layer static check"
  python3 tools/check_app_static.py; echo "static_check_exit=$?"
  echo
  echo "== 4. swift test"
  swift test 2>&1 | grep -E "Executed .* tests|error:" | tail -3
  echo "swift_test_pipe_status=${PIPESTATUS[0]}"
  echo
  echo "== 5. upstream pins"
  sha256sum -c docs/upstream/SHA256SUMS.txt; echo "upstream_check_exit=$?"
  echo
  echo "== 6. manifest"
  if [ -f MANIFEST.sha256 ]; then
    sha256sum -c MANIFEST.sha256 > /tmp/manifest.out 2>&1
    echo "manifest_check_exit=$?"
    echo "manifest_rows=$(grep -c '  ' MANIFEST.sha256)"
    echo "manifest_ok=$(grep -c ': OK$' /tmp/manifest.out)"
    echo "manifest_not_ok=$(grep -vc ': OK$' /tmp/manifest.out || true)"
    grep -v ': OK$' /tmp/manifest.out | head -5
    if grep -q 'MANIFEST.sha256' MANIFEST.sha256; then
      echo "SELF_ENTRY=present"
    else
      echo "SELF_ENTRY=absent"
    fi
    echo "tree_files=$(find . -type f \
      -not -path './.build/*' -not -path './.git/*' -not -path './Hid.xcodeproj/*' \
      -not -name 'MANIFEST.sha256' -not -name '.DS_Store' | wc -l)"
  fi
  echo
  echo "== 7. the strings that must not ship, and the one that must"
  echo "attest_client_hits=$(grep -rn 'attestKey\|DCAppAttestService\|appattest-environment' Sources | wc -l)"
  echo "session_endpoint_code_hits=$(grep -rn '/v1/session' Sources | grep -v '//' | wc -l)"
  echo "userdefaults_code_hits=$(grep -rn 'UserDefaults' Sources --include='*.swift' | grep -v '//' | wc -l)"
  echo "mic_plist_exact=$(grep -c 'Híd uses the microphone only while you hold a turn.</string>' Sources/HidApp/Info.plist)"
  echo "mic_deck_row_exact=$(grep -c '"infoPlist.micUsage": "Híd uses the microphone only while you hold a turn."' Sources/HidCore/CopyDeckTable.swift)"
  echo "storage_body_in_deck=$(grep -c '"privacy.storage.body"' Sources/HidCore/CopyDeckTable.swift)"
  echo "combined_caption_in_deck=$(grep -c '"dock.caption.combined"' Sources/HidCore/CopyDeckTable.swift)"
  echo "tsnet_literals=$(grep -rn 'ts.net' Sources project.yml | wc -l)"
  echo "ats_arbitrary_loads_key=$(grep -c '<key>NSAllowsArbitraryLoads</key>' Sources/HidApp/Info.plist)"
  echo "entitlement_keys=$(sed -n '/<dict>/,/<\/dict>/p' Sources/HidApp/Hid.entitlements | grep -c '<key>')"
  echo "version_pin=$(grep -E 'MARKETING_VERSION|CURRENT_PROJECT_VERSION' project.yml | tr -s ' ' | tr '\n' ' ')"
  echo
  echo "== 8. the two device-bug fixes are still structural, not prose"
  echo "banner_dispatch_table=$(grep -c 'BannerActionDispatch.intent(forBanner:' Sources/HidApp/DockView.swift)"
  echo "banner_dispatch_defaults=$(sed -n '/private func execute(_ intent: BannerIntent)/,/^    }/p' Sources/HidApp/DockView.swift | grep -c 'default:')"
  echo "banner_intent_cases=$(sed -n '/public enum BannerIntent/,/^}/p' Sources/HidCore/BannerDispatch.swift | grep -c '^    case ')"
  echo "durable_settings_allowed_keys=$(grep -o 'allowedKeys: Set<String> = \[.*\]' Sources/HidCore/Preferences.swift)"
  echo "launch_restores_settings=$(grep -c 'restoreDurableSettings()' Sources/HidApp/AppModel.swift)"
  echo "broker_read_state=$(grep -c 'case unreadable' Sources/HidCore/BrokerSetup.swift)"
  echo "ui_test_target=$(grep -c 'bundle.ui-testing' project.yml)"
  echo "ui_test_cases=$(grep -c 'func test' UITests/HidUITests.swift)"
  echo
  echo "== 9. the local-provider decision: no cloud TTS, no third-party name, honest nothing-heard"
  echo "playback_synthesize_hits=$(grep -c '\.synthesize(' Sources/HidApp/Playback.swift)"
  echo "broker_synthesize_hits=$(grep -c 'func synthesize\|synthesizeURL {' Sources/HidApp/BrokerSession.swift)"
  echo "cloud_play_hits=$(grep -rn 'cloudPlayTapped\|requestCloudSpeech\|cloudPlayEligible\|cloudFailure\|cloudPlaybackTurnID' Sources | wc -l)"
  echo "deck_provider_hits=$(grep -c 'Azure\|Microsoft' Sources/HidCore/CopyDeckTable.swift)"
  echo "captured_voiced_wiring=$(grep -c 'captureVoiced(frames:' Sources/HidApp/AppModel.swift)"
  echo "stop_discard_uses_time_only=$(sed -n '/private func stopTapped/,/^    }/p' Sources/HidCore/ConversationMachine.swift | grep -c 'elapsedMS < env.timings.minTurnMS')"
  echo "nothing_heard_action=$(grep -c 'case nothingHeard' Sources/HidCore/Actions.swift)"
  echo "pcm_empty_is_no_speech=$(grep -c 'case .pcmEmpty, .asrNoSpeech:' Sources/HidCore/Wire.swift)"
  echo "pcm_empty_is_nothing_heard=$(grep -c 'case .asrNoSpeech, .pcmEmpty:' Sources/HidCore/BrokerSetup.swift)"
  # The tree digest is computed *after* this log is complete (a digest that hashed a log containing
  # itself could never verify). Recipe: `python3 tools/tree_digest.py .` — see the handoff.
} 2>&1 | tee "$OUT"
