# PAUSED — Híd broker, home deployment

Stand: **2026-11-26** (korrigiert; die Fassung vom 2026-11-25 nannte als Blocker noch
`sudo tailscale set --operator` — das ist erledigt).

Kanonische Dokumente (englisch, maßgeblich): **[ADR-002](../../docs/adr/0002-home-hosting.md)**
(Hosting-Entscheidung), **[Runbook](../../docs/RUNBOOK-DEPLOYMENT.md)** (Betrieb, Verifikation,
Key-Vorbereitung, Rollback), **[Inventar](../../docs/DEPLOYMENT-INVENTORY.md)** (geprüfter
Ist-Stand mit Kommandos und Ausgaben). Diese Datei ist nur die Kurzfassung für den Menschen.

## Was läuft

| | |
|---|---|
| Host | `your-host` (i5-7200U, 7 GB RAM), Heimnetz 192.0.2.10, Tailnet `your-host.tailnet.ts.net` |
| Service | systemd **user** unit `hid-broker.service`, `enabled` + `Linger=yes` → startet beim Boot, aktiv seit 2026-11-25 07:25 UTC |
| Bindung | **127.0.0.1:8090** — Loopback only, nichts im LAN oder Internet erreichbar |
| Modus | `BROKER_MODE=personal` (ein statischer Bearer-Token, kein App Attest, keine Token-Ausgabe) |
| Code | dieser Commit-Baum (`28bc68f`), Arbeitsverzeichnis sauber → laufender Dienst = Quellstand |
| Provider | **unconfigured** — ohne Azure-Keys antwortet der Broker `503 cloud.not_configured` |
| Kosten im Ruhezustand | 0 €, ~10 MB RAM (Peak 42 MB, `MemoryMax=512M`) |

```bash
systemctl --user status hid-broker          # läuft?
systemctl --user restart hid-broker         # neu starten (zustandslos, gefahrlos)
systemctl --user disable --now hid-broker   # stilllegen, auch kein Autostart
journalctl --user -u hid-broker -n 50       # Log
```

## Was verifiziert ist (2026-11-26, live geprüft)

- Broker-Testsuite: **174 passed / 2 skipped** (die 2 Skips sind cloud-only, `azure-data-tables`)
- `GET /v1/healthz` → `200`, `mode=personal`, `build=home-your-host`, `attest=not_used`
- Ohne Token → `401 auth.unauthorized`; falscher Token → `401 auth.token_invalid`
  (zwei **verschiedene** Codes); echter Token → WSS-Upgrade, `ready`-Frame, danach der ehrliche
  Provider-Gate `503 cloud.not_configured`
- `/v1/session` und `/v1/session/challenge` → `503 auth.attest_unavailable` (dicht, wie gewollt)
- `/openapi.json` → `404` (kein Schema öffentlich)
- `broker/deploy/ws_probe.py` gegen Loopback → **RESULT PASS**
- Token-Datei und Digest stimmen überein (sha256 verglichen, ohne den Token anzuzeigen)

## Was fehlt — in dieser Reihenfolge

### 1. Tailnet veröffentlichen (1 Befehl, `sudo` ist **nicht** mehr nötig)

Der Operator-Grant ist gesetzt (`tailscale debug prefs` → `"OperatorUser": "user"`). Aktueller
Zustand: `tailscale serve status` → `No serve config`, auf `:443` lauscht nichts, der Origin
verweigert Verbindungen (`curl` exit 7). Es fehlt nur:

```bash
broker/deploy/enable-tailnet.sh      # setzt --bg --https=443 auf 127.0.0.1:8090 und probt danach
```

Ergebnis: `https://your-host.tailnet.ts.net` mit Let's-Encrypt-Zertifikat, **nur im Tailnet**.
Kein Funnel (öffentlich) — bewusst nicht.

### 2. Provider-Keys (blockiert: USt-IdNr. für das Azure-Portal — **und** ein Code-Defekt)

Zwei Ressourcen, **beide West Europe** (der Code hat `westeurope` fest verdrahtet — ein Key aus
einer anderen Region ergibt 401):

- *Azure AI Speech* → Tarif F0 → „Schlüssel und Endpunkt" → KEY 1 → `AZURE_SPEECH_KEY`
- *Azure AI Translator* → Tarif F0 → „Schlüssel und Endpunkt" → KEY 1 → `AZURE_TRANSLATOR_KEY`

**Wichtig:** Die Keys würden derzeit **nichts bewirken**. `app/main.py` baut den
`SecretResolver` ohne die Prozessumgebung, deshalb liest der personal-Modus die Keys aus der
Env-Datei nie (am 2026-11-26 mit Dummy-Keys nachgewiesen). Fix + Regressionstest gehört zu
`t_94c39bb7`; Details in Runbook §6.1. Erst danach:

```bash
nano ~/.config/hid-broker/env      # die zwei leeren Zeilen füllen (von Hand, nicht aus dem Chat)
systemctl --user restart hid-broker
curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'    # -> {"asr":"azure","mt":"azure","tts":"azure"}
```

Danach mit `POST /v1/translate` (Translator-Key) und `POST /v1/synthesize` (Speech-Key) prüfen,
ohne dass der Key je sichtbar wird.

## In der App eintragen

```
Origin:  https://your-host.tailnet.ts.net      (erst nach Schritt 1 erreichbar)
Token:   ~/.config/hid-broker/broker-token.txt    (0600, nach dem Eintippen löschen)
```

Token rotieren (= alle Clients auf einmal abmelden):
`broker/deploy/issue-token.sh --rotate` + `systemctl --user restart hid-broker`.

## Alternative, falls Azure weiter blockiert bleibt

Der lokale Pfad braucht **kein** Azure-Konto und keine USt-IdNr.: whisper.cpp (ASR) +
CTranslate2 mit opus-mt hu↔de (MT) + Piper (TTS), alles CPU, ca. 2–3 GB RAM und ~3 GB
Plattenplatz. Der Broker ist dafür vorbereitet — `Providers` in `app/providers/registry.py` ist
die einzige Stelle, an der ein Provider gewählt wird. Das wäre eine **neue Entscheidung** (ADR),
kein stiller Umbau; ADR-002 wählt ihn nicht.
