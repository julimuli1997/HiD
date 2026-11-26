# Runbook — Híd broker on `your-host`

Operational procedures for the deployment decided in
[`adr/0002-home-hosting.md`](adr/0002-home-hosting.md). Every command here was executed on
`your-host` on 2026-11-26 unless it is marked **owner action**. Expected outputs are quoted
from that run.

**Two independent readiness questions, never conflated:**

| | Question | Answered by |
|---|---|---|
| **Host readiness** | Is the service up, bound to loopback, authenticating the device, and reachable over the tailnet? | §3, §7 |
| **Provider readiness** | Do Azure AI Speech and Translator accept our keys, so a turn produces a translation? | §6 |

A green `/v1/healthz` answers the first. Only a real turn answers the second.

---

## 1. Identity at a glance

| | |
|---|---|
| Host | `your-host` (owner's Linux box) |
| Tailnet name | `your-host.tailnet.ts.net` — DNS resolves to `100.64.0.10` |
| Broker origin for the app | `https://your-host.tailnet.ts.net` (no trailing slash, no path) |
| Bind | `127.0.0.1:8090` — loopback only |
| Unit | `hid-broker.service` (systemd **user** unit, `enabled`, `Linger=yes`) |
| Code | `~/Documents/GitHub/HiD`, branch `main`, deployed revision pinned to `28bc68f` at audit time |
| Interpreter | `~/Documents/GitHub/HiD/broker/.venv/bin/python` (3.12.16) |
| Mode | `BROKER_MODE=personal` |
| Config | `~/.config/hid-broker/env` (0600) — token **digest**, provider keys |
| Token | `~/.config/hid-broker/broker-token.txt` (0600) — for the owner to type into the app, then delete |
| Journal | `journalctl --user -u hid-broker` |

Nothing here is secret except the two files under `~/.config/hid-broker/`. Never paste their
contents into chat, a commit, a task comment or a shell that echoes it.

## 2. Preconditions

- The user running these commands owns `~/Documents/GitHub/HiD` and
  `~/.config/hid-broker/` (here: `user`).
- `tailscaled` is up and this node is in the tailnet: `tailscale status` lists `your-host`.
- The iPhone is **in the same tailnet** and online: `tailscale status | grep iphone`.
  Observed during the audit: `your-phone` was **offline, last seen 4 days ago** — device-side
  checks could not be performed, and none are claimed.
- If `~/.config/hid-broker/env` is missing, create it: `broker/deploy/issue-token.sh` (see §5).

## 3. Verify a running deployment

Run these in order; each one narrows where a fault is.

```bash
# 1. The process is the unit, on loopback only.
systemctl --user is-enabled hid-broker        # -> enabled
systemctl --user is-active  hid-broker        # -> active
ss -lntp | grep 8090                          # -> LISTEN 127.0.0.1:8090   (NOT 0.0.0.0)

# 2. It answers and reports its honest state.
curl -s http://127.0.0.1:8090/v1/healthz | jq
```

Expected (`jq` output trimmed to the decisive fields):

```json
{
  "status": "ok",
  "mode": "personal",
  "region": "westeurope",
  "build": "home-your-host",
  "auth": { "store": "memory", "attest": "not_used" },
  "providers": { "asr": "unconfigured", "mt": "unconfigured", "tts": "unconfigured" }
}
```

`mode=personal` proves **which** contract is running. `attest=not_used` proves the App Attest
gate is not being reported as an open gate it will never pass. `providers=unconfigured` is the
provider axis, not a fault in the host (§6).

```bash
# 3. The credential gate distinguishes its three outcomes (token read, never echoed).
TOK=$(cat ~/.config/hid-broker/broker-token.txt)

curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8090/v1/translate \
  -H 'Content-Type: application/json' \
  -d '{"sourceLocale":"hu-HU","targetLocale":"de-DE","text":"szia"}'
# -> 401   (code auth.unauthorized)

curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8090/v1/translate \
  -H 'Content-Type: application/json' -H 'Authorization: Bearer wrong-token-000' \
  -d '{"sourceLocale":"hu-HU","targetLocale":"de-DE","text":"szia"}'
# -> 401   (code auth.token_invalid — different body code, same status)

curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8090/v1/translate \
  -H 'Content-Type: application/json' -H "Authorization: Bearer $TOK" \
  -d '{"sourceLocale":"hu-HU","targetLocale":"de-DE","text":"szia"}'
# -> 503   (code cloud.not_configured) while provider keys are empty
# -> 200   (JSON translation) once §6 is done
unset TOK
```

The third call is the important one: **401/401 alone proves nothing** — it would also be the
result of a broker that rejects everything. Reaching `503 cloud.not_configured` (or `200`)
proves the credential was accepted and the request moved past auth into the provider stage.

```bash
# 4. The closed minting endpoints stay closed.
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8090/v1/session/challenge \
  -H 'Content-Type: application/json' \
  -d '{"installId":"inst-0000000001","appVersion":"1.0","bundleId":"com.hid.translator.Hid"}'
# -> 503   (code auth.attest_unavailable, detail personal_bearer_only)

# 5. No schema surface is published.
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8090/openapi.json   # -> 404

# 6. End-to-end: TLS-less loopback variant of the app's real sequence.
~/Documents/GitHub/HiD/broker/.venv/bin/python \
  ~/Documents/GitHub/HiD/broker/deploy/ws_probe.py \
  --origin http://127.0.0.1:8090 \
  --token-file ~/.config/hid-broker/broker-token.txt
```

Expected tail of the probe:

```
healthz            200 mode=personal attest=not_used providers={'asr': 'unconfigured', ...}
upgrade/no token     401 auth.unauthorized
upgrade/wrong token  401 auth.token_invalid
turn machine       first frame type=ready
provider gate      type=error code=cloud.not_configured
RESULT PASS
```

`RESULT PASS` here means: transport, credential and turn machine work. It does **not** mean
translation works.

## 4. Lifecycle

```bash
systemctl --user restart hid-broker     # safe; conversation state is per-socket and stateless
systemctl --user stop hid-broker
systemctl --user start hid-broker
systemctl --user disable --now hid-broker   # no autostart either
journalctl --user -u hid-broker -n 100 --no-pager
journalctl --user -u hid-broker -f          # live
```

After **any** restart, re-run §3 steps 1–2. A unit that is `active` but not answering is the
one failure mode `systemctl` will not tell you about.

Boot-time behaviour depends on lingering, not on a login:

```bash
loginctl show-user "$USER" -p Linger    # -> Linger=yes
```

`Linger=no` means the service stops at logout even though it is `enabled`.

## 5. Token issuance and rotation

```bash
cd ~/Documents/GitHub/HiD/broker/deploy

./issue-token.sh              # first token; refuses to overwrite an existing one
./issue-token.sh --rotate     # new token, invalidates every installed client at once
systemctl --user restart hid-broker
```

What the script writes and what each file is for:

| File | Mode | Content | Purpose |
|---|---|---|---|
| `~/.config/hid-broker/broker-token.txt` | 0600 | the token (48 chars, + newline) | type into the app once, then delete |
| `~/.config/hid-broker/token.sha256` | 0600 | hex sha256 (64 chars) | audit reference |
| `~/.config/hid-broker/env` | 0600 | `BROKER_STATIC_TOKEN_SHA256=<digest>` | what the broker actually reads |

The token never enters the env file, the repository or the logs. Verify agreement of digest
and token without printing either:

```bash
cd ~/.config/hid-broker
[ "$(printf '%s' "$(cat broker-token.txt)" | sha256sum | cut -d' ' -f1)" \
  = "$(awk -F= '/^BROKER_STATIC_TOKEN_SHA256=/{print $2}' env | tr -d '\r')" ] \
  && echo "digest matches token"
```

On the device: **Settings → Cloud → Broker token**, paste, Save. It goes into the Keychain item
`service=com.hid.translator.Hid.broker-token`, `account=broker`,
`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, and is never readable again through the UI.
Then `rm ~/.config/hid-broker/broker-token.txt` when you no longer need to re-enter it.

Rotation is also the **revocation** mechanism: the env file holds exactly one digest, so
rotating disconnects every existing client on its next request.

## 6. Provider credentials — **owner action required, currently blocked by one code defect**

Current state: `AZURE_SPEECH_KEY` and `AZURE_TRANSLATOR_KEY` are present in the env file and
**empty**. The host is ready; translation is not.

### 6.1 Known defect: `personal` mode never reads provider keys from the environment

**Verified 2026-11-26** with a dummy-key probe (no real credential involved):

| Probe | Result |
|---|---|
| `SecretResolver(settings)` — how `create_app()` builds it | `speech=None translator=None` |
| `SecretResolver(settings, env=os.environ)` | `speech=set translator=set` |
| `create_app()` then `GET /v1/healthz` with both dummy keys set | `providers={'asr': 'unconfigured', 'mt': 'unconfigured', 'tts': 'unconfigured'}` |

Cause: `app/main.py:64` calls `SecretResolver(settings)` and `app/secrets.py:42` defaults
`self._env` to `{}`, so `_get()` never consults the process environment. In `personal` mode
`key_vault_uri` is forced to `None` (config refuses otherwise), so there is no other source.
**Consequence: filling in the keys below and restarting would leave the broker reporting
`unconfigured` and every turn failing with `503 cloud.not_configured`.**

Fix (owned by the implementation lane `t_94c39bb7`, to be written test-first): pass the
environment through — `SecretResolver(settings, env=dict(os.environ))` — with a regression test
that sets a dummy `AZURE_TRANSLATOR_KEY` and asserts `/v1/healthz` reports `mt="azure"`, plus a
negative test that an unset key still reports `unconfigured`. Do **not** work around it by
hard-coding keys, by re-enabling `AZURE_KEY_VAULT_URI` in `personal` mode, or by accepting a
fixture provider.

Verify the fix before provisioning real keys:

```bash
# after the fix + restart, with dummy keys still in place:
curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'
#   -> {"asr":"azure","mt":"azure","tts":"azure"}   then remove the dummy keys
```

### 6.2 Provisioning the real keys — **owner action**

**Do not send keys through chat, a task comment, an issue or a commit.** The owner writes them
into the file directly on `your-host`.

**Region constraint:** the code pins `westeurope` and
`https://api-eur.cognitive.microsofttranslator.com`. A key from any other region fails with
`401` at the provider, which surfaces as a failed turn — not as a configuration error.

```bash
# 1. Create both resources in West Europe: Azure AI Speech (F0) and Azure AI Translator (F0).
#    Each portal page -> "Keys and endpoint" -> KEY 1.
# 2. Put them into the protected file (owner's own typing, not a paste from a transcript):
nano ~/.config/hid-broker/env
#    AZURE_SPEECH_KEY=<key 1 of the Speech resource>
#    AZURE_TRANSLATOR_KEY=<key 1 of the Translator resource>
#    Keep BROKER_ALLOW_ENV_SECRETS=1 (personal mode reads provider keys only behind it).
# 3. Confirm the file is still 0600 and contains no stray marker:
stat -c '%a %n' ~/.config/hid-broker/env     # -> 600
grep -c '\*\*\*' ~/.config/hid-broker/env    # -> 0   (redaction never rewrote a value)
# 4. Restart and re-read the honest state:
systemctl --user restart hid-broker
curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'
#   -> {"asr":"azure","mt":"azure","tts":"azure"}   (names, not "unconfigured")
```

Then prove it with a real request instead of trusting the health line:

```bash
TOK=$(cat ~/.config/hid-broker/broker-token.txt)
curl -s -X POST http://127.0.0.1:8090/v1/translate \
  -H 'Content-Type: application/json' -H "Authorization: Bearer $TOK" \
  -d '{"sourceLocale":"hu-HU","targetLocale":"de-DE","text":"Jó napot kívánok"}' | jq
#   -> 200 with "text" containing a German translation, "engine" naming the provider
unset TOK
```

Use only non-personal test phrases. Nothing conversational is persisted by the broker
(ADR-001 §8), but the provider side is a third party.

## 7. Tailnet publication — **owner action (one command), not yet done**

Observed state 2026-11-26: `tailscale serve status` → `No serve config`, nothing listening on
`:443`, and `https://your-host.tailnet.ts.net/v1/healthz` refuses connections
(`curl` exit 7). The documented origin is therefore **not currently reachable**.

The usual blocker is already cleared:

```bash
tailscale debug prefs | grep -i operator     # -> "OperatorUser": "user"
```

If that line is absent, the one-time grant needs `sudo`:

```bash
sudo tailscale set --operator=$USER
```

Then publish and probe:

```bash
~/Documents/GitHub/HiD/broker/deploy/enable-tailnet.sh
```

The script runs `tailscale serve --bg --https=443 http://127.0.0.1:8090`, prints the origin for
the app's Settings, and then runs `ws_probe.py` against it. Confirm the publication took effect
rather than trusting its shape:

```bash
tailscale serve status        # must now be non-empty and name the ts.net origin
curl -s -o /dev/null -w '%{http_code}\n' https://your-host.tailnet.ts.net/v1/healthz
#   -> 200      (before publication this call refuses: curl exit 7)
```

Two usual refusals: the operator grant above, or HTTPS certificates disabled for the tailnet
(`login.tailscale.com/admin/dns` → *HTTPS Certificates* → enable). The first request after
enabling can hang while the certificate is issued; retry once, then it answers in milliseconds.

**Do not** use `tailscale funnel` — public exposure is explicitly excluded by ADR-002.

That `200` proves TLS + serve + broker **on this host**; it does not prove the iPhone can reach
it, because the request never left the machine. Device reachability is decided in §8. When it
fails, run `tailscale ping <peer>` first: if the peer's packets never arrive, the fault is
upstream of this service and reworking the broker will not help.

## 8. End-to-end acceptance (device)

On the iPhone, in Settings:

| Field | Value |
|---|---|
| Broker address | `https://your-host.tailnet.ts.net` — https, no path, no query, no trailing slash |
| Broker token | the value from `broker-token.txt` |

The app refuses anything else: `BrokerOriginRules` accepts only `https`, rejects user-info, a
path, a query, a fragment and the `*.invalid` placeholder; ATS keeps
`NSAllowsArbitraryLoads=false`. There is no plaintext fallback and no anonymous path.

Then: hold one turn per direction. Expected outcomes by state:

- Host ready, providers ready → translated text (and playback where configured).
- Host ready, providers **not** ready → the app's F1 service-failure card carrying
  `cloud.not_configured`; the source text is kept so the turn can be retried.
- Wrong/rotated token → `auth.token_invalid` card; re-enter the token in Settings.
- App cannot connect at all → §7 first (`serve` not published), then tailnet reachability.

## 9. Rollback

The service is stateless and the deployment is one unit plus one config file:

```bash
systemctl --user disable --now hid-broker     # stop and stop autostarting
tailscale serve reset                          # remove the tailnet publication (if published)
```

Nothing else is left behind: no database, no container, no cloud resource. The config and token
files under `~/.config/hid-broker/` can stay (they are what makes re-enabling one command) or be
removed to revoke everything.

To roll the **code** back, check out the previous commit in `~/Documents/GitHub/HiD` and restart;
the venv does not need rebuilding unless `requirements.txt` changed.

## 10. Troubleshooting

| Symptom | Meaning | Action |
|---|---|---|
| `curl` to the origin exits **7** (connection refused) | Nothing listening on 443 — serve not published | §7 |
| `tailscale serve status` → `No serve config` | Same as above | §7 |
| `serve` refuses: "must be operator" | Operator grant missing | `sudo tailscale set --operator=$USER` |
| `serve` refuses: certificates | HTTPS certs disabled for the tailnet | enable in the admin console, retry |
| First request after enabling hangs, then works | Certificate still being issued | retry once |
| `401 auth.unauthorized` | Header missing or unparseable | send `Authorization: Bearer <token>` |
| `401 auth.token_invalid` | Token does not match the stored digest | re-enter the token, or `issue-token.sh --rotate` and re-provision |
| `503 auth.attest_unavailable` | Caller used a minting endpoint; `personal` has none | use the static token; do not re-enable App Attest |
| `503 cloud.not_configured` | Host fine, provider keys absent/empty | §6 |
| `502`/provider error codes on a turn | Provider rejected the request (region, quota, key) | check the resource region is West Europe and the key is KEY 1 |
| Unit is `active` but `curl` fails | Boot failed after `active`, or wrong port | `journalctl --user -u hid-broker -n 60` |
| Unit exits immediately, journal shows `PYTHONDONTWRITEBYTECODE`/permission errors | `ProtectHome=read-only` and bytecode writing | keep `PYTHONDONTWRITEBYTECODE=1` in the unit (already set) |
| Journal shows `ASGI callable returned without completing handshake` next to a `401` | A rejected WebSocket upgrade — expected for a bad credential | not a fault; it is the denial path |
| Service gone after logout/reboot | Lingering off | `loginctl enable-linger $USER` |

## 11. Change control

After changing **anything** in `broker/services/speech-broker/app/`, the unit, or the env file:

1. `~/Documents/GitHub/HiD/broker/.venv/bin/python -m pytest -q` in `broker/` — the suite is
   the contract guard (174 passed / 2 skipped at `28bc68f`).
2. Restart the unit and repeat §3 steps 1–2 and 6.
3. If providers are configured, repeat the §6 `POST /v1/translate` proof.
4. Update the pin in [`DEPLOYMENT-INVENTORY.md`](DEPLOYMENT-INVENTORY.md) and record the new
   commit; `docs/adr/0002-home-hosting.md` §3 must keep matching reality.

Anything that would add a public listener, a key vault, a managed identity, a token-minting
path, content logging or a relaxed ATS rule is a **new decision** — amend ADR-002, do not patch
around it.
