# PAUSED — Híd broker, home deployment

Stand: 2026-11-25. Alles hier ist gebaut und getestet; es fehlen genau zwei
menschliche Handgriffe, die ohne Zugangsdaten nicht gehen.

## Was läuft

| | |
|---|---|
| Host | `your-host` (i5-7200U, 7 GB RAM), Heimnetz 192.0.2.10, Tailnet `your-host.tailnet.ts.net` |
| Service | systemd **user** unit `hid-broker.service`, `enabled` + `Linger=yes` → startet beim Boot |
| Bindung | **127.0.0.1:8090** — Loopback only, nichts im LAN oder Internet erreichbar |
| Modus | `BROKER_MODE=personal` (ein statischer Bearer-Token, kein App Attest) |
| Provider | **unconfigured** — ohne Azure-Keys antwortet der Broker `503 cloud.not_configured` |
| Kosten im Ruhezustand | 0 €, ~60 MB RAM (`MemoryMax=512M`) |

```bash
systemctl --user status hid-broker     # läuft?
systemctl --user stop hid-broker       # stilllegen
systemctl --user disable --now hid-broker   # auch kein Autostart mehr
```

## Was verifiziert ist

- Broker-Testsuite: **174 passed / 2 skipped** (150 alte + 24 neue für `personal`)
- Live gegen den laufenden Dienst: `healthz` 200 / `mode=personal` / `attest=not_used`
- Ohne Token → `401 auth.unauthorized`, falscher Token → `401 auth.token_invalid`
- Echter Token → WSS-Upgrade, `ready`-Frame der Turn-Maschine, danach der ehrliche
  Provider-Gate `cloud.not_configured`

## Was fehlt — in dieser Reihenfolge

### 1. Tailnet veröffentlichen (blockiert: braucht `sudo`)

```bash
sudo tailscale set --operator=$USER     # einmalig, danach darf der User serve/cert
broker/deploy/enable-tailnet.sh         # publiziert + probt über TLS
```

Ergebnis wäre `https://your-host.tailnet.ts.net` mit echtem Let's-Encrypt-Zertifikat.

### 2. Provider-Keys (blockiert: USt-IdNr. für das Azure-Portal)

Zwei Ressourcen, **beide Region West Europe** (der Code hat `westeurope` fest
verdrahtet — ein Key aus einer anderen Region ergibt 401):

- *Azure AI Speech* → Tarif F0 → „Schlüssel und Endpunkt" → KEY 1 → `AZURE_SPEECH_KEY`
- *Azure AI Translator* → Tarif F0 → „Schlüssel und Endpunkt" → KEY 1 → `AZURE_TRANSLATOR_KEY`

```bash
nano ~/.config/hid-broker/env     # die zwei leeren Zeilen füllen
systemctl --user restart hid-broker
.venv/bin/python broker/deploy/ws_probe.py --origin http://127.0.0.1:8090
```

Danach prüfen wir mit `POST /v1/translate` (Translator-Key) und
`POST /v1/synthesize` (Speech-Key), ohne dass der Key je sichtbar wird.

## In der App eintragen

```
Origin:  https://your-host.tailnet.ts.net
Token:   ~/.config/hid-broker/broker-token.txt   (0600)
```

Token rotieren: `broker/deploy/issue-token.sh --rotate` + `systemctl --user restart hid-broker`.

## Alternative, falls Azure weiter blockiert bleibt

Der lokale Pfad braucht **kein** Azure-Konto und keine USt-IdNr.: whisper.cpp
(ASR) + CTranslate2 mit opus-mt hu↔de (MT) + Piper (TTS), alles CPU, ca. 2–3 GB
RAM und ~3 GB Plattenplatz. Der Broker ist dafür vorbereitet — `Providers` in
`app/providers/registry.py` ist die einzige Stelle, an der ein Provider gewählt
wird.
