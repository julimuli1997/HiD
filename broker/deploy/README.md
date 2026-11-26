# Home deployment — Híd broker on your own host

The broker runs **inside the home network**, binds to loopback only, and is reached by
the iPhone through the tailnet (`tailscale serve` terminates TLS with a real
Let's Encrypt certificate for `*.ts.net`). No port forwarding, no public IP, no
inbound firewall rule, no audio leaves the tailnet except to the speech provider
you configure.

```
iPhone  ──WSS 443──▶  tailscaled (TLS, tailnet-only)  ──http──▶  127.0.0.1:8090  ──▶ local ASR + MT
         (Bearer)        same Wi-Fi or anywhere          broker      (in-process, no cloud)
```

## Why the tailnet and not a LAN IP

The app refuses anything that is not `https://` with a bare origin
(`BrokerOriginRules`, ATS `NSAllowsArbitraryLoads=false`). A home LAN address has
no certificate an iPhone will trust, so `https://192.0.2.10:8090` cannot work
without installing a private CA profile on the phone. `tailscale serve` gives you
a publicly trusted certificate for a name that only exists inside your tailnet —
and keeps the socket out of the LAN entirely.

## Files

| Path | What |
|---|---|
| `~/.config/hid-broker/env` (0600) | `BROKER_MODE=personal`, the token **digest**, provider keys |
| `~/.config/hid-broker/broker-token.txt` (0600) | the token itself — type it into the app once, then delete |
| `~/.config/systemd/user/hid-broker.service` | the service (bound to 127.0.0.1:8090) |
| `tailscale serve --bg --https=443 http://127.0.0.1:8090` | TLS + tailnet exposure |
| `ws_probe.py` | one conversation + both bad credentials against an origin; `RESULT PASS` = transport/auth/turn machine |
| `acceptance_probe.py` | the same matrix as a table, plus the closed minting endpoints, `/openapi.json` and the 404s |
| `probe_provider_keys.py` | writes **dummy** provider keys (or clears them) to prove the env→provider wiring; prints names and lengths only |
| `local_stack_probe.py` | the local-stack acceptance probe: health readiness, the three credential stages, one real HU→DE and one real DE→HU turn over WSS, no partials, TTS closed. Exit 0 = all rows passed |
| `issue-token.sh` / `enable-tailnet.sh` | token issuance/rotation and tailnet publication |

## Local engines (free, self-hosted)

The broker runs both engines **in-process** — no second service, no extra port, nothing new to
authenticate. ADR-003 is the decision, `docs/RUNBOOK-LOCAL-STACK.md` the install procedure and
`docs/LOCAL-STACK-EVIDENCE.md` the record of what the deployed host produced.

| Variable (unit, not the env file) | Meaning |
|---|---|
| `HID_ASR_MODEL` | Whisper directory: `model.bin` + `config.json` + `tokenizer.json` + `vocabulary.txt` |
| `HID_MT_DIR` | MT root containing `hu-de/` and `de-hu/` (CT2 int8 + spm + shared vocabulary) |
| `HID_ASR_THREADS` / `HID_MT_THREADS` | worker threads, 1–4, default **2** (4 is measurably slower on 2 physical cores) |
| `HID_ASR_DEADLINE_MS` | end-of-turn ASR deadline, default **3000**; the same number is advertised in `ready` and in `/v1/healthz` |
| `HF_HUB_OFFLINE` / `TRANSFORMERS_OFFLINE` | `1` — the cache is complete and nothing may be fetched at runtime |

Rules the code enforces, so an operator does not have to remember them:

- **Both paths or neither.** One without the other refuses to boot; the local stack is a
  *personal-mode* feature, so setting it in `cloud`/`fixture` mode is a boot error too.
- **A missing or half-copied model is a closed provider**, not a degraded one:
  `/v1/healthz` → `local.<engine>.ready: false` with a `detail`, and every turn fails with
  `asr.provider_unavailable` / `mt.provider_unavailable`. There is no fallback engine and no
  network fetch.
- **One turn at a time.** A second `start` gets the retryable `429`/`4429 limit.concurrency`.
- **No synthesis.** `providers.tts = "none"`; `POST /v1/synthesize` answers
  `422 tts.voice_unavailable` and the device speaks with its own Apple voice.
- **Legacy cloud keys are inert.** `AZURE_SPEECH_KEY`/`AZURE_TRANSLATOR_KEY` are counted and
  reported (`healthz.legacy`), never read. Delete them whenever you like — nothing depends on them.

Operator restart (the unit is `Restart=always`, so a graceful stop comes straight back):

```bash
kill -TERM "$(systemctl --user show hid-broker -p MainPID --value)"
# or, with an approval-capable shell:
systemctl --user restart hid-broker
```

## One-time setup on the host

```bash
# 1. Let your user drive tailscaled (needed once, requires sudo)
sudo tailscale set --operator=$USER

# 2. Issue a token; only its SHA-256 ends up in the env file
./issue-token.sh

# 3. Start the broker and expose it on the tailnet
systemctl --user daemon-reload && systemctl --user enable --now hid-broker
tailscale serve --bg --https=443 http://127.0.0.1:8090
```

## In the app (Settings)

```
Broker origin:  https://<host>.<tailnet>.ts.net      (no trailing slash, no path)
Broker token:   the value from broker-token.txt
```

The app keeps the token in the device-only Keychain
(`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) and sends it as
`Authorization: Bearer …` on the WSS upgrade and both protected POSTs.

## Rotating the token

```bash
./issue-token.sh --rotate
systemctl --user restart hid-broker
```

Rotation invalidates every installed client at once: the env file only ever holds
one digest.

## Verification, in the order that actually proves something

```bash
curl -s http://127.0.0.1:8090/v1/healthz | jq
#   mode=personal, auth.attest=not_used, providers as configured

curl -s -o /dev/null -w '%{http_code}\n' https://<host>.<tailnet>.ts.net/v1/healthz
#   200 means TLS + tailnet + broker are all in the path

# wrong token must be 401, right token must upgrade, then the provider gate is reported
python3 deploy/ws_probe.py --origin https://<host>.<tailnet>.ts.net
```

## What "working" still means

`mode=personal` proves the transport, the credential and the turn machine. It does
**not** prove translation: without provider keys the broker answers
`503 cloud.not_configured` on the first turn. That gate is deliberate — a
misconfigured host must never look like a working translator.
