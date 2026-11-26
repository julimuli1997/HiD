"""Is there a DIRECT hu<->de neural MT model? Query the HF hub API (metadata only)."""
import json
import urllib.parse
import urllib.request

CANDIDATES = [
    "Helsinki-NLP/opus-mt-hu-de",
    "Helsinki-NLP/opus-mt-de-hu",
    "Helsinki-NLP/opus-mt-tc-big-hu-de",
    "Helsinki-NLP/opus-mt-tc-big-de-hu",
    "facebook/nllb-200-distilled-600M",
]

for repo in CANDIDATES:
    url = f"https://huggingface.co/api/models/{repo}"
    req = urllib.request.Request(url, headers={"User-Agent": "hid-bench"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            d = json.load(r)
        files = [s["rfilename"] for s in d.get("siblings", [])]
        size = sum(f.get("size", 0) for f in d.get("siblings", []) if "size" in f)
        print(f"FOUND {repo}")
        print(f"   license={d.get('cardData', {}).get('license')} downloads={d.get('downloads')}")
        print(f"   files={[f for f in files if f.endswith(('.bin', '.onnx', '.safetensors', '.spm', '.model'))][:8]}")
    except Exception as exc:  # noqa: BLE001
        print(f"MISS  {repo}: {exc}")

print("\n--- search: opus-mt hu de ---")
q = urllib.parse.quote("opus-mt hu-de")
req = urllib.request.Request(f"https://huggingface.co/api/models?search={q}&limit=20",
                             headers={"User-Agent": "hid-bench"})
with urllib.request.urlopen(req, timeout=30) as r:
    for m in json.load(r):
        print("  ", m["modelId"])
