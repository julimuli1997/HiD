# Resolved versions (reproduction record)

Interpreter: **CPython 3.12.16** from python-build-standalone release `20261124`
(`cpython-3.12.16+20261124-x86_64-unknown-linux-gnu-install_only.tar.gz`), host
`Linux-7.0.0-34-generic-x86_64-with-glibc2.43`.

The service pins are in `services/speech-broker/requirements.txt` (runtime),
`requirements-cloud.txt` (Azure adapters) and `requirements-dev.txt` (tests/smoke). The
lists below are the *resolved* closures actually installed for the recorded run, so a
reviewer can diff two environments instead of two opinions.

## Lean fixture environment (`requirements-dev.txt`)

```
annotated-doc==0.0.7
annotated-types==0.8.0
anyio==4.16.0
attrs==26.1.0
cbor2==5.7.1
certifi==2026.11.20
cffi==2.1.1
click==8.5.1
cryptography==50.0.2
fastapi==0.133.1
h11==0.16.0
httpcore==1.0.9
httptools==0.9.0
httpx==0.28.1
idna==3.20
iniconfig==2.3.1
jsonschema==4.26.0
jsonschema-specifications==2025.9.1
packaging==26.4
pluggy==1.7.0
pycparser==3.12
pydantic==2.14.1
pydantic_core==2.50.1
Pygments==2.21.0
pytest==8.4.2
python-dotenv==1.2.4
PyYAML==6.0.2
referencing==0.37.0
rpds-py==2026.9.1
starlette==1.10.0
typing-inspection==0.4.5
typing_extensions==4.16.0
uvicorn==0.54.0
uvloop==0.23.0
watchfiles==1.3.0
websockets==15.0.1
```

## Additional packages in the cloud-extras environment (`requirements-cloud.txt`)

```
azure-cognitiveservices-speech==1.53.1
azure-core==1.41.0
azure-data-tables==12.7.0
azure-identity==1.27.0
azure-keyvault-secrets==4.12.0
charset-normalizer==3.5.3
isodate==0.7.2
msal==1.39.0
msal-extensions==1.3.1
multidict==7.2.1
propcache==0.5.4
requests==2.34.2
yarl==1.25.1
```

`starlette==1.10.0` is the transitive resolution of `fastapi==0.133.1`; it is recorded
here rather than pinned, because FastAPI's own constraint is authoritative. The test client
emits a `StarletteDeprecationWarning` about `httpx`→`httpx2`; it does not affect behaviour
and is left visible rather than filtered.

## Fixture identity

| Item | Value |
|---|---|
| Audio fixtures | 14 files, `tests/fixtures/audio/*.pcm` |
| `sha256` over all fixture bytes (manifest order) | `726984117fd19115dba562fdcd616b00d4653afde64d17fc997839f669465a61` |
| `sha256` of the manifest (sorted keys) | `1030bd47dec2e0238ea13088dac11b88a48712f89f60e0e9a2b05ab7d6fd00ff` |
| Regeneration check | `python3 tests/fixtures/generate_audio.py --check` → `fixtures match the generator` |

## Toolchain not exercised here

Xcode 26.2 / Swift 6 / iOS 17 (`IPHONEOS_DEPLOYMENT_TARGET=17.0`), `GoogleMLKit/Translate
8.0.0`, whisper.cpp artifacts and the iPhone 13 test device are app-lane pins from ADR-001
§10. This bundle contains no Swift, no Podfile and no Xcode project, and it makes no claim
about building or running them.
