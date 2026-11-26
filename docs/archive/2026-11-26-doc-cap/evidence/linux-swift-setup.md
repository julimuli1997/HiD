# Linux Swift toolchain used for the `HidCore` runs

`HidCore` has no Apple-framework dependency, so the turn machine, wire codec, VAD policy,
copy deck, diagnostics and the bearer-token rules were test-driven on Linux. This file makes
that run reproducible; it is **not** evidence about the iOS app.

## Toolchain used for the bearer-auth staging digest (`t_5711d156`)

```
Host:    Ubuntu 26.04.1 LTS, x86_64, glibc 2.43
Swift:   6.4.3 (swift-6.4.3-RELEASE), pre-installed at /home/user/.local/swift
         → swift --version: "Swift version 6.4.3 (swift-6.4.3-RELEASE)"
           / "Target: x86_64-unknown-linux-gnu"
Python:  3.14.9 (tools/generate_contracts.py, tools/check_app_static.py)
```

```bash
export PATH=/home/user/.local/swift/usr/bin:$PATH
swift test                                     # 109 tests, 0 failures
python3 tools/generate_contracts.py --check
python3 tools/check_app_static.py
```

**No runtime-shim prefix was needed** for this toolchain: unlike the 6.2 build recorded below,
it links the ICU/libxml2 sonames this host ships, so `swift test` runs with no
`LD_LIBRARY_PATH` overrides.

## Historical: the earlier 6.2 runs (`t_cbc11d7d` … `t_6f2a0767`)

The original TDD cycles were executed with a 6.2 toolchain that needed three extracted `.deb`s
in a local prefix (no root, nothing installed system-wide):

```
Swift:   swift-6.2-RELEASE-ubuntu24.04.tar.gz   (https://download.swift.org)
         sha256 8e3d63a3371caad495e694414b9b9a22c5f68c6473077406c7296472a41bc077
```

| Package | Version | Provides | Needed by |
|---|---|---|---|
| `libicu74` | 74.2-1ubuntu3.1 | `libicuuc.so.74`, `libicui18n.so.74`, `libicudata.so.74` | `swift-frontend`, Foundation |
| `libicu70` | 70.1-2ubuntu1 | `libicuuc.so.70` | `swift-test` binary |
| `libxml2` | 2.9.13+dfsg-1ubuntu0.14 | `libxml2.so.2` | `swift-test` |

Those logs remain in `evidence/tdd/01…06` unchanged; they record the toolchain of their day.

On macOS with Xcode 26.2 (the ADR §10 pin) none of this is needed: `swift test` uses the Xcode
toolchain and the same 109 cases must pass unchanged. **That macOS run has not been done for
this digest** — it is the first thing a reviewer with a Mac should execute.
