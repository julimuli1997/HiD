# Home deployment — Híd broker on your own host

The broker runs **inside the home network**, binds to loopback only, and is reached by
the iPhone through the tailnet (`tailscale serve` terminates TLS with a real
Let's Encrypt certificate for `*.ts.net`). No port forwarding, no public IP, no
inbound firewall rule, no audio leaves the tailnet except to the speech provider
you configure.

```
iPhone  ──WSS 443──▶  tailscaled (TLS, tailnet-only)  ──http──▶  127.0.0.1:8090  ──▶ provider
         (Bearer)        same Wi-Fi or anywhere          broker      (Azure or local)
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
| `issue-token.sh` / `enable-tailnet.sh` | token issuance/rotation and tailnet publication |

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
