# Benchmark — free self-hosted local ASR + MT on `your-host`

**Run:** 2026-11-26 13:17–14:05 UTC · **Host:** `your-host` · **Decision it supports:**
[ADR-003](adr/0003-free-self-hosted-local-pipeline.md) · **Machine-readable copy:**
[`evidence/local-benchmark.json`](evidence/local-benchmark.json)

> Every number and every transcript below was produced by a script in this document's
> `§8 Reproduce` section, from the artefacts pinned in `§7`. Nothing is estimated and no
> output is paraphrased: transcripts are copied verbatim from the run that produced them.

## 1. Environment actually measured

| | |
|---|---|
| CPU | Intel Core i5-7200U @2.50GHz, 2C/4T, AVX2 |
| RAM / swap | 7183 MiB / 4095 MiB (1 930 MiB of swap **already in use** before any run) |
| GPU | none — CTranslate2 reports no CUDA device; `int8`, `int8_float32`, `int16`, `float32` supported |
| Python | 3.12.16 (isolated venv, never the broker's) |
| Concurrency | 1 turn at a time |
| Threads | 2 per engine |
| Other load | Hermes gateway + kanban worker resident (~1.6-2.0 GiB) |

Host load average during the runs: ≈1.0. This matters — a 4-thread run is *slower* than a
2-thread run here (see §3), because the box has 2 physical cores and is not idle.

## 2. Fixtures

`10` authorised **synthetic** utterances, generated locally with
Piper 1.8.0 neural voices (`hu_HU-anna-medium`, `de_DE-thorsten-medium`), 22 050 Hz
synthesised → FFT-resampled to the broker's wire format (16 kHz mono PCM16 LE).
No owner audio was captured, requested or used.

| id | lang | seconds | reference (what was spoken) | tags |
|---|---|---|---|---|
| `hu_01_greeting` | hu | 4.11 | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | greeting, question |
| `hu_02_numbers` | hu | 3.808 | A vonat tizenöt óra harminckor indul a harmadik vágányról. | numbers, time |
| `hu_03_negation` | hu | 2.043 | Nem kérek kávét, köszönöm. | negation |
| `hu_04_name` | hu | 2.496 | Kovács úr holnap Budapesten lesz. | name, place |
| `hu_05_price` | hu | 2.554 | A jegy négyezer-ötszáz forintba kerül. | numbers, price |
| `de_01_greeting` | de | 2.612 | Guten Tag! Wie komme ich zum Hauptbahnhof? | greeting, question |
| `de_02_numbers` | de | 3.39 | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | numbers, time |
| `de_03_negation` | de | 1.974 | Ich möchte keinen Kaffee, danke. | negation |
| `de_04_name` | de | 2.415 | Herr Kovács wird morgen in Budapest sein. | name, place |
| `de_05_price` | de | 3.03 | Die Fahrkarte kostet viertausendfünfhundert Forint. | numbers, price |

Manifest SHA-256: `0d27fd0088ef0aaf9e0932287d5dd820ef39d2297777af60cac8bbfb8c3a8da7`

## 3. ASR — faster-whisper on CPU

WER after lower-casing and punctuation stripping, **diacritics preserved**; a digit for a
spelled-out number counts as one substitution (see ADR-003 §9.3).

| configuration | WER all | WER hu | WER de | p50 | p95 | max | peak RSS |
|---|---|---|---|---|---|---|---|
| base float32  (t2, b5) | 44.8 % | 62.5 % | 28.6 % | 2594.5 ms | 5180.5 ms | 5180.5 ms | — |
| base float32 +prompt (t2, b5) | 34.3 % | 46.9 % | 22.9 % | 2000.4 ms | 3035.1 ms | 3035.1 ms | — |
| base int8 +prompt (t2, b5) | 37.3 % | 50.0 % | 25.7 % | 1740.3 ms | 2248.3 ms | 2248.3 ms | — |
| base int8 (t2, b1) | 49.3 % | 71.9 % | 28.6 % | 1443.0 ms | 2047.5 ms | 2047.5 ms | 442.2 MiB |
| base int8 (t2, b5) | 43.3 % | 59.4 % | 28.6 % | 1485.2 ms | 1951.2 ms | 1951.2 ms | 422.1 MiB |
| base int8 (t4, b5) | 43.3 % | 59.4 % | 28.6 % | 2321.2 ms | 5923.4 ms | 5923.4 ms | 342.1 MiB |
| small int8 (t2, b1) | 29.9 % | 43.8 % | 17.1 % | 5505.2 ms | 8296.9 ms | 8296.9 ms | 810.0 MiB |
| small int8 (t2, b5) | 26.9 % | 34.4 % | 20.0 % | 5208.9 ms | 13509.3 ms | 13509.3 ms | 1032.9 MiB |
| tiny int8 (t2, b5) | 46.3 % | 68.8 % | 25.7 % | 692.8 ms | 900.6 ms | 900.6 ms | 305.9 MiB |
| tiny int8 (t4, b1) | 55.2 % | 71.9 % | 40.0 % | 714.8 ms | 1054.0 ms | 1054.0 ms | 266.5 MiB |

### 3.1 Long turns — the 20 s cap the contract allows

| model | audio | decode | note |
|---|---|---|---|
| `tiny` | 16.41 s (HU) | 1532.0 ms | — |
| `tiny` | 14.82 s (DE) | 1140.6 ms | — |
| `base` | 16.41 s (HU) | 3389.4 ms | — |
| `base` | 14.82 s (DE) | 2591.9 ms | — |

A near-cap turn therefore costs **3.4 s (`base`)** or **1.5 s (`tiny`)** of decode alone, on top
of whatever the client already waited.

### 3.2 Transcripts — where the errors are

**tiny int8 (t2, b5)** — WER all 46.3 % (hu 68.8 %, de 25.7 %)

| id | reference | hypothesis |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Jó napot kívánok, hogy a jutok el a főpájó doelre. |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | A van nattiszenet úra hármitskar indú a hármadik vágányról. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Nem kérre kávet köszönöm. |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Kovácsurban a Budapestálesz. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | A jednédjezer a cászforin bakarú. |
| `de_01_greeting` | Guten Tag! Wie komme ich zum Hauptbahnhof? | Guten Tag! Wie komme ich zum Hauptbahnhof? |
| `de_02_numbers` | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | Der Zug fährt um 15 Uhr 30 von Leist 3 ab. |
| `de_03_negation` | Ich möchte keinen Kaffee, danke. | Ich möchte kein Kaffee, danke. |
| `de_04_name` | Herr Kovács wird morgen in Budapest sein. | Herr Kovaks wird morgen in Budapest sein. |
| `de_05_price` | Die Fahrkarte kostet viertausendfünfhundert Forint. | Die Fahrkarte kostet 4.500 v. |

**base int8 (t2, b5)** — WER all 43.3 % (hu 59.4 %, de 28.6 %)

| id | reference | hypothesis |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Jó napot kívánok, hogy a jutok el a főpályó dolar. |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | A van nattiszen át óra harmitszkor indul a harmadik vágányról. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Nám kéra kávet köszönöm. |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Kovácsúrholyan a Budapesten lesz. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | A jednényezer a cászforinbakarú. |
| `de_01_greeting` | Guten Tag! Wie komme ich zum Hauptbahnhof? | Guten Tag, wie komme ich zum Hauptbahnhof? |
| `de_02_numbers` | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | Der Zug fährt um 15 Uhr 30 von Leis 3 ab. |
| `de_03_negation` | Ich möchte keinen Kaffee, danke. | Ich möchte kein Kaffee, danke. |
| `de_04_name` | Herr Kovács wird morgen in Budapest sein. | Herko wachs mit morgen in Budapest sein. |
| `de_05_price` | Die Fahrkarte kostet viertausendfünfhundert Forint. | Die Fahrkarte kostet 4500 Wohrend. |

**base int8 +prompt (t2, b5)** — WER all 37.3 % (hu 50.0 %, de 25.7 %)

| id | reference | hypothesis |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Jó napot kívánok, hogyan jutok el a főpályaudvar. |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | Avonat, tizenet, óra harmitskor indó a harmadik vágányról. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Nám két akávet köszönöm. |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Kovács úrhoan a Budapesten lesz. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | A jednégyezer a cászforint bakáról. |
| `de_01_greeting` | Guten Tag! Wie komme ich zum Hauptbahnhof? | Guten Tag, wie komme ich zum Hauptbahnhof? |
| `de_02_numbers` | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | Der Zug fährt um 15 Uhr 30 von Leis 3 ab. |
| `de_03_negation` | Ich möchte keinen Kaffee, danke. | Ich möchte kein Kaffee, danke. |
| `de_04_name` | Herr Kovács wird morgen in Budapest sein. | Herr Kovács, mit morgen in Budapest sein. |
| `de_05_price` | Die Fahrkarte kostet viertausendfünfhundert Forint. | Die Fahrkarte kostet 4.500 Wohrend. |

**small int8 (t2, b5)** — WER all 26.9 % (hu 34.4 %, de 20.0 %)

| id | reference | hypothesis |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Jó napot kívánok. Hogyan jutok el a főpályódvára? |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | A vannat 15 óra 30 kb. indul a 3. vágányról. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Namkér a kávét, köszönöm! |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Kovács úr holnap Budapesten lesz. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | a 14.500 forintba kerül. |
| `de_01_greeting` | Guten Tag! Wie komme ich zum Hauptbahnhof? | Guten Tag, wie komme ich zum Hauptbahnhof? |
| `de_02_numbers` | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | Der Zug fährt um 15.30 Uhr von Gleis 3 ab. |
| `de_03_negation` | Ich möchte keinen Kaffee, danke. | Ich möchte keinen Kaffee. Danke. |
| `de_04_name` | Herr Kovács wird morgen in Budapest sein. | Herr Kowax wird morgen in Budapest sein. |
| `de_05_price` | Die Fahrkarte kostet viertausendfünfhundert Forint. | Die Fahrkarte kostet 4500 vorhand. |

## 4. MT — Argos Translate, the named target

**There is no direct HU↔DE Argos package.** The package index (100 packages) has exactly
`hu→en`, `en→hu`, `de→en`, `en→de` — so every HU↔DE translation is two hops through English.

| direction | stanza | import | RSS after import | peak RSS | first call | warm p50 | warm max |
|---|---|---|---|---|---|---|---|
| de-hu | 1 | 4.51 s | 610.4 MiB | 1143.8 MiB | 4803.7 ms | 337.3 ms | 367.3 ms |
| hu-de | 0 | 3.53 s | 610.6 MiB | 1172.5 MiB | 5170.3 ms | 440.8 ms | 448.5 ms |
| hu-de | 1 | 7.74 s | 602.8 MiB | 1165.9 MiB | 11537.9 ms | 445.9 ms | 698.7 ms |

Cost of the dependency itself: `argostranslate` imports `stanza` → `torch` unconditionally, so
**610 MiB RSS is paid before the first translation**, and the venv is **4.6 GiB** of which
**3.0 GiB is `nvidia/*` CUDA libraries** on a host with no GPU.

### 4.1 hu→de transcripts (stanza=0)

| id | source | Argos pivot output |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Guten Tag. Wie komme ich zum Hauptbahnhof? |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | Der Zug verlässt die dritte Spur um 15: 30. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Kein Kaffee, danke. |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Herr Kovács wird morgen in Budapest sein. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | Das Ticket kostet viertausend bis fünfhundert. |

### 4.1 hu→de transcripts (stanza=1)

| id | source | Argos pivot output |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Guten Tag. Wie komme ich zum Hauptbahnhof? |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | Der Zug verlässt die dritte Spur um 15: 30. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Kein Kaffee, danke. |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Herr Kovács wird morgen in Budapest sein. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | Das Ticket kostet viertausend bis fünfhundert. |

## 5. MT — direct OPUS-MT pair (adopted)

| direction | load | peak RSS | p50 | p95 | max |
|---|---|---|---|---|---|
| hu-de | 0.29 s | 151.1 MiB | 99.5 ms | 136.5 ms | 136.5 ms |
| de-hu | 0.23 s | 151.2 MiB | 99.0 ms | 108.7 ms | 108.7 ms |

### 5.1 hu-de transcripts — direct, one hop

| id | source | output |
|---|---|---|
| `hu_01_greeting` | Jó napot kívánok! Hogyan jutok el a főpályaudvarra? | Wie komme ich zum Hauptbahnhof? |
| `hu_02_numbers` | A vonat tizenöt óra harminckor indul a harmadik vágányról. | Der Zug fährt um 15.30 Uhr vom dritten Gleis ab. |
| `hu_03_negation` | Nem kérek kávét, köszönöm. | Ich will keinen Kaffee, danke. |
| `hu_04_name` | Kovács úr holnap Budapesten lesz. | Herr Kovács wird morgen in Budapest sein. |
| `hu_05_price` | A jegy négyezer-ötszáz forintba kerül. | Das Ticket kostet 4000 bis 500 Euro. |

### 5.1 de-hu transcripts — direct, one hop

| id | source | output |
|---|---|---|
| `de_01_greeting` | Guten Tag! Wie komme ich zum Hauptbahnhof? | Hogy jutok el a főpályaudvarra? |
| `de_02_numbers` | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | A vonat 15:30-kor indul a hármas vágányról. |
| `de_03_negation` | Ich möchte keinen Kaffee, danke. | Nem kérek kávét, köszönöm. |
| `de_04_name` | Herr Kovács wird morgen in Budapest sein. | Kovács úr holnap Budapesten lesz. |
| `de_05_price` | Die Fahrkarte kostet viertausendfünfhundert Forint. | A jegy négyezerötszáz forintba kerül. |

### 5.2 The conversion defect, kept as a negative control

Without the source-side `</s>` terminator the same model produces loop-degenerate output at
`int8`, `int8_float32` **and** `float32` — so it is a caller defect, not quantisation. The
reference `transformers` run on the same fp32 weights is clean, which is how the cause was
isolated. Sample of the broken output for the record:

| id | source | degenerate output |
|---|---|---|
| `de_01_greeting` | Guten Tag! Wie komme ich zum Hauptbahnhof? | Hogy jutok el a pályaudvarra? hogyan jutok el a pályaudvarra? |
| `de_02_numbers` | Der Zug fährt um fünfzehn Uhr dreißig von Gleis drei ab. | A vonat 15:30-30-kor indul a 3-as vágánytól a 3-as vágánytól. A vonat a 3-as vágánytól a 3-as vágánytól indul 15:15:30-30-kor. |
| `de_03_negation` | Ich möchte keinen Kaffee, danke. | Nem kérek kávét, köszönöm... köszönöm szépen köszönöm, köszönöm szépen köszönöm, nem kérek kávét, nem kérek kávét. |

## 6. Combined service cost

Both engines resident in one process, one turn at a time; "turn" = all audio received →
translated text ready (the interval `asrFinal` + `mt` deadlines cover).

| stack | boot | RSS after boot | peak RSS | turn p50 | turn p95 | worst |
|---|---|---|---|---|---|---|
| `base` + Argos pivot | 3.96 s | 906.4 MiB | 1666.5 MiB | 2085.1 ms | 5039.1 ms | 5039.1 ms |
| `tiny` + Argos pivot | 4.73 s | 813.8 MiB | 1610.5 MiB | 1407.8 ms | 3743.6 ms | 3743.6 ms |
| `tiny` + **direct** MT | 1.32 s | 360.6 MiB | **469.0 MiB** | 1043.6 ms | 1241.0 ms | 1241.0 ms |
| `base` + **direct** MT | 1.34 s | 402.5 MiB | **532.7 MiB** | 1689.9 ms | 2163.0 ms | 2163.0 ms |

### 6.1 Recommended stack, turn by turn

**base + direct** (boot 1.34 s, peak RSS 532.7 MiB)

| id | audio | ASR | MT | turn | transcript → translation |
|---|---|---|---|---|---|
| `hu_01_greeting` | 4.11 s | 1800.7 ms | 127.1 ms | 1927.8 ms | Jó napot kívánok, hogyan jutok el a főpályaudvar. → Guten Tag, wie komme ich zum Hauptbahnhof? |
| `hu_02_numbers` | 3.808 s | 1920.0 ms | 243.0 ms | 2163.0 ms | Avonat, tizenet, óra harmitskor indó a harmadik vágányról. → Der Zug, sechzehn, die Uhren, die von Gleis drei schwingen. |
| `hu_03_negation` | 2.043 s | 1741.5 ms | 126.5 ms | 1868.0 ms | Nám két akávet köszönöm. → Vielen Dank für zwei Akaké. |
| `hu_04_name` | 2.496 s | 1573.6 ms | 116.3 ms | 1689.9 ms | Kovács úrhoan a Budapesten lesz. → Herr Kovácshoan wird in Budapest sein. |
| `hu_05_price` | 2.554 s | 1573.2 ms | 125.7 ms | 1699.0 ms | A jednégyezer a cászforint bakáról. → Die Jed viertausend vom Cassirin-Bock. |
| `de_01_greeting` | 2.612 s | 1355.4 ms | 140.4 ms | 1495.8 ms | Guten Tag, wie komme ich zum Hauptbahnhof? → Jó napot, hogy jutok el a pályaudvarra? |
| `de_02_numbers` | 3.39 s | 1353.1 ms | 99.2 ms | 1452.3 ms | Der Zug fährt um 15 Uhr 30 von Leis 3 ab. → A vonat 3:30-kor indul. |
| `de_03_negation` | 1.974 s | 1356.0 ms | 69.9 ms | 1425.8 ms | Ich möchte kein Kaffee, danke. → Nem kérek kávét, köszönöm. |
| `de_04_name` | 2.415 s | 1365.0 ms | 114.5 ms | 1479.5 ms | Herr Kovács, mit morgen in Budapest sein. → Kovács úr, holnap Budapesten lesz. |
| `de_05_price` | 3.03 s | 1537.9 ms | 89.3 ms | 1627.2 ms | Die Fahrkarte kostet 4.500 Wohrend. → A jegy 4500 wow-ba kerül. |

**tiny + direct** (boot 1.32 s, peak RSS 469.0 MiB)

| id | audio | ASR | MT | turn | transcript → translation |
|---|---|---|---|---|---|
| `hu_01_greeting` | 4.11 s | 1033.1 ms | 151.4 ms | 1184.4 ms | Jól napot kívánok. Odgyan jutok el a főpályaudvar. → Ich wünsche Ihnen einen schönen Tag. |
| `hu_02_numbers` | 3.808 s | 1069.9 ms | 171.1 ms | 1241.0 ms | A vanatt is ennöt, úra harminzkor, indú, a harmadik vágányról. → Der Vanatt ist um 30 Uhr, aus dem dritten Gleis. |
| `hu_03_negation` | 2.043 s | 683.4 ms | 98.3 ms | 781.6 ms | Nem kira kávet köszönöm. → Ich danke Ihnen nicht für Kira. |
| `hu_04_name` | 2.496 s | 842.5 ms | 122.3 ms | 964.8 ms | Kovács úr, hollam, Budapestán lesz. → Mr. Kovács, Hollam wird in Budapest sein. |
| `hu_05_price` | 2.554 s | 888.1 ms | 190.9 ms | 1079.0 ms | A jednégy ez erötzás forint bakarul. → Der Jed4 ist eine Erotik-Fortschlägerei. |
| `de_01_greeting` | 2.612 s | 819.6 ms | 131.4 ms | 950.9 ms | Guten Tag! Wie komme ich zum Hauptbahnhof? → Hogy jutok el a főpályaudvarra? |
| `de_02_numbers` | 3.39 s | 930.3 ms | 174.7 ms | 1105.0 ms | Der Zug fährt um 15 Uhr 30 von Leist 3 ab. → A vonat 3:30-kor indul. |
| `de_03_negation` | 1.974 s | 910.3 ms | 90.3 ms | 1000.6 ms | Ich möchte kein Kaffee, danke. → Nem kérek kávét, köszönöm. |
| `de_04_name` | 2.415 s | 920.5 ms | 123.1 ms | 1043.6 ms | Herr Kovács wird morgen in Budapest sein. → Kovács úr holnap Budapesten lesz. |
| `de_05_price` | 3.03 s | 861.5 ms | 87.5 ms | 949.0 ms | Die Fahrkarte kostet 4.500 vorhin. → A jegy 4500 dollárba kerül. |

## 7. Pinned artefacts measured

| kind | name | files | size | largest file SHA-256 |
|---|---|---|---|---|
| whisper | `models--Systran--faster-whisper-tiny` | 10 | 149.2 MiB | `dcb76c6586fc06cbdac6dd21f14cfd129cc4cdd9dce19bf4ffa62e59cbe6e6d1` (blobs/dcb76c6586fc06cbdac6dd21f14cfd129cc4cdd9dce19bf4ffa62e59cbe6e6d1) |
| whisper | `models--Systran--faster-whisper-base` | 10 | 282.1 MiB | `d01c3014881c9c6f3133c182f3d2887eb6ca1c789a7538c5c007196857a0a6a9` (blobs/d01c3014881c9c6f3133c182f3d2887eb6ca1c789a7538c5c007196857a0a6a9) |
| whisper | `models--Systran--faster-whisper-small` | 10 | 927.4 MiB | `3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671` (blobs/3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671) |
| mt-direct | `hu-de-fixed` | 5 | 75.4 MiB | `7f491b29d3ef56543faf427027a53048cf6db440f53c7cb97a8410a81a6e1288` (model.bin) |
| mt-direct | `de-hu-fixed` | 5 | 75.4 MiB | `de15005196708a215e7a816ac7dd9265753b2f3e7210c91f9f3d8947b0882482` (model.bin) |
| mt-argos | `argos` | 5 | 420.3 MiB | `becc2b0011f8249fcb89be9ecb75ba0d876b1fab93c28ee6ff0420936897d637` (translate-de_en-1_3.argosmodel) |
| tts-fixtures | `piper` | 4 | 120.6 MiB | `fd270eb3d1ebf91d763f8a0f949b1b1bebdfefaea18c3aaf8577dd34536e064f` (de_DE-thorsten-medium.onnx) |

## 8. Reproduce

The benchmark lives outside the repository (it must not be committed with model weights):

```bash
# isolated interpreter — never the broker's venv
uv venv --python 3.12 /tmp/hid-bench/.venv
uv pip install --python /tmp/hid-bench/.venv/bin/python \
    faster-whisper==1.2.1 argostranslate==1.11.0 ctranslate2==4.9.1 \
    sentencepiece piper-tts==1.8.0

# fixtures (synthetic, local TTS — no cloud, no owner audio)
python make_fixtures.py            # -> fixtures/audio/*.16k.wav + fixtures/manifest.json

# ASR matrix: model x threads x beam, one fresh process per cell
python asr_worker.py --model base --threads 2 --beam 5 --out results/asr_base_t2_b5.json
python score_asr.py               # WER per config, diacritics preserved

# MT: Argos pivot vs direct opus-mt
python mt_worker.py --direction hu-de --stanza 0 --out results/mt_hu_de_s0.json
python direct_mt_worker.py --direction hu-de --beam 4 --out results/corrected_hu_de.json

# combined service
python pipeline_direct_worker.py --asr-model base --prompt 1 --out results/pipe_direct_base.json

# long turns against the 20 s cap
python long_turn_test.py

# aggregate into evidence/local-benchmark.json
python aggregate_evidence.py
```

Scripts are reproduced verbatim in `docs/evidence/benchmark-scripts/` so the run can be
re-executed without guessing what was measured.

## 9. What these numbers do not cover

- **Human speech.** Fixtures are Piper-synthesised. Whisper's WER against a real human on this
  host is unknown and is not claimed. The numbers compare configurations, not products.
- **Concurrency.** One turn at a time. Two parallel decodes were not measured; ADR-003 §8.4
  requires concurrency 1 precisely to avoid this.
- **Sustained load / thermals / throttling.** No soak test. The box is a laptop-class CPU.
- **Other hardware.** Every number is this host's. Nothing transfers by assumption.
- **The device.** No iPhone was reachable (`your-phone` offline); no client-side timing exists.

