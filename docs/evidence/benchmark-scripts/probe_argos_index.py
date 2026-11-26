"""Inspect the Argos package index for available HU/DE pairs, sizes and licences."""
import json
import urllib.request

INDEX = "https://raw.githubusercontent.com/argosopentech/argospm-index/main/index.json"

with urllib.request.urlopen(INDEX, timeout=30) as r:
    index = json.load(r)

print("total packages in index:", len(index))
codes = {p["from_code"] for p in index} | {p["to_code"] for p in index}
print("languages:", " ".join(sorted(codes)))

interesting = []
for p in index:
    pair = (p["from_code"], p["to_code"])
    if "hu" in pair or "de" in pair:
        interesting.append(p)

print(f"\n{len(interesting)} packages touching hu or de:")
for p in sorted(interesting, key=lambda x: (x["from_code"], x["to_code"])):
    link = p["links"][0] if p.get("links") else "-"
    print(f"  {p['from_code']:>3} -> {p['to_code']:<3} v{p.get('package_version')} "
          f"type={p.get('type')} -> {link}")

print("\nDIRECT hu<->de package present:",
      any({p["from_code"], p["to_code"]} == {"hu", "de"} for p in index))

print("\nsample raw record:")
print(json.dumps(interesting[0], indent=2)[:800])
