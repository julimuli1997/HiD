# Híd-Broker, Heim-Deployment — **läuft** (nicht mehr pausiert)

*(Der Dateiname ist historisch; Links auf `PAUSED.md` bleiben gültig.)*

Stand: **2026-11-26 11:18 UTC**. Die Fassung vom 2026-11-25 hieß „PAUSED" und nannte als Blocker
noch `sudo tailscale set --operator`; die Fassung von 11:10 UTC nannte einen Code-Defekt bei den
Provider-Keys. Beides ist erledigt.

Kanonische Dokumente (englisch, maßgeblich): **[ADR-002](../../docs/adr/0002-home-hosting.md)**
(Hosting-Entscheidung), **[Runbook](../../docs/RUNBOOK-DEPLOYMENT.md)** (Betrieb, Verifikation,
Key-Vorbereitung, Rollback), **[Inventar](../../docs/DEPLOYMENT-INVENTORY.md)** (geprüfter
Ist-Stand mit Kommandos und Ausgaben). Diese Datei ist nur die Kurzfassung für den Menschen.

## Was läuft

| | |
|---|---|
| Host | `your-host` (i5-7200U, 7 GB RAM), Heimnetz 192.0.2.10, Tailnet `your-host.tailnet.ts.net` |
| Service | systemd **user** unit `hid-broker.service`, `enabled` + `Linger=yes` → startet beim Boot, aktiv seit 2026-11-26 11:17:35 UTC |
| Bindung | **127.0.0.1:8090** — Loopback only; `:443` macht `tailscaled`, nur auf der Tailnet-Schnittstelle |
| Origin | **`https://your-host.tailnet.ts.net`** — veröffentlicht per `tailscale serve`, Let's-Encrypt-Zertifikat, **nur im Tailnet** (kein Funnel, kein LAN, kein Internet) |
| Modus | `BROKER_MODE=personal` (ein statischer Bearer-Token, kein App Attest, keine Token-Ausgabe) |
| Code | dieser Commit-Baum (`e278667`), Arbeitsverzeichnis sauber → laufender Dienst = Quellstand |
| Provider | **unconfigured** — ohne Azure-Keys antwortet der Broker `503 cloud.not_configured` |
| Kosten im Ruhezustand | 0 €, ~10 MB RAM (Peak 42 MB, `MemoryMax=512M`) |

```bash
systemctl --user status hid-broker          # läuft?
systemctl --user restart hid-broker         # neu starten (zustandslos, gefahrlos)
systemctl --user disable --now hid-broker   # stilllegen, auch kein Autostart
tailscale serve status                      # ist der Origin veröffentlicht?
journalctl --user -u hid-broker -n 50       # Log
```

## Was verifiziert ist (2026-11-26, live geprüft)

- Broker-Testsuite: **183 passed / 2 skipped** (die 2 Skips sind cloud-only, `azure-data-tables`)
- `GET /v1/healthz` → `200`, `mode=personal`, `build=home-your-host`, `attest=not_used`
- Ohne Token → `401 auth.unauthorized`; falscher Token → `401 auth.token_invalid`
  (zwei **verschiedene** Codes); echter Token → WSS-Upgrade, `ready`-Frame, danach der ehrliche
  Provider-Gate `503 cloud.not_configured`
- `/v1/session` und `/v1/session/challenge` → `503 auth.attest_unavailable` (dicht, wie gewollt)
- `/openapi.json` → `404` (kein Schema öffentlich); Pfade mit Schrägstrich am Ende → `404`
  (keine Weiterleitung, die hinter dem TLS-Abschluss auf `http://…` zeigen würde)
- `broker/deploy/ws_probe.py` gegen **https://your-host.tailnet.ts.net** → **RESULT PASS**
- Endpunkt-Matrix über denselben Origin: 200 / 401 / 401 / 503 / 503 / 503 / 404 / 404 / 404 → PASS
- Provider-Keys aus der Env-Datei kommen an: mit Dummy-Keys meldet `/v1/healthz`
  `{"asr":"azure","mt":"azure","tts":"azure"}`, nach dem Entfernen wieder `unconfigured`
  (Dummy-Werte, kein echter Key, kein Provider-Aufruf). Der Fehler aus dem Audit ist in `e278667` behoben.
- Token-Datei und Digest stimmen überein (sha256 verglichen, ohne den Token anzuzeigen)

## Was fehlt — nur noch Owner-Schritte

### Provider-Keys (blockiert: USt-IdNr. für das Azure-Portal)

Zwei Ressourcen, **beide West Europe** (der Code hat `westeurope` fest verdrahtet — ein Key aus
einer anderen Region ergibt 401):

- *Azure AI Speech* → Tarif F0 → „Schlüssel und Endpunkt" → KEY 1 → `AZURE_SPEECH_KEY`
- *Azure AI Translator* → Tarif F0 → „Schlüssel und Endpunkt" → KEY 1 → `AZURE_TRANSLATOR_KEY`

```bash
nano ~/.config/hid-broker/env      # die zwei leeren Zeilen füllen (von Hand, nicht aus dem Chat)
stat -c '%a' ~/.config/hid-broker/env                        # -> 600
systemctl --user restart hid-broker
curl -s http://127.0.0.1:8090/v1/healthz | jq '.providers'    # -> {"asr":"azure","mt":"azure","tts":"azure"}
```

Danach mit `POST /v1/translate` (Translator-Key) und `POST /v1/synthesize` (Speech-Key) prüfen,
ohne dass der Key je sichtbar wird. Ein grüner Health-Endpunkt beweist **keine** echte Übersetzung.

### In der App eintragen

```
Origin:  https://your-host.tailnet.ts.net      (veröffentlicht und erreichbar)
Token:   ~/.config/hid-broker/broker-token.txt    (0600, nach dem Eintippen löschen)
```

Token rotieren (= alle Clients auf einmal abmelden):
`broker/deploy/issue-token.sh --rotate` + `systemctl --user restart hid-broker`.

### Geräteseite

`your-phone` war zuletzt 4 Tage offline. Ein erfolgreicher Aufruf vom Host selbst beweist nur
TLS + serve + Broker **auf dem Host**, nicht die Erreichbarkeit vom Telefon. Diese Evidence fehlt
weiterhin und ist kein Release-Urteil.

## Alternative, falls Azure weiter blockiert bleibt

Der lokale Pfad braucht **kein** Azure-Konto und keine USt-IdNr.: whisper.cpp (ASR) +
CTranslate2 mit opus-mt hu↔de (MT) + Piper (TTS), alles CPU, ca. 2–3 GB RAM und ~3 GB
Plattenplatz. Der Broker ist dafür vorbereitet — `Providers` in `app/providers/registry.py` ist
die einzige Stelle, an der ein Provider gewählt wird. Das wäre eine **neue Entscheidung** (ADR),
kein stiller Umbau; ADR-002 wählt ihn nicht.
