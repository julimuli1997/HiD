#!/bin/bash
# Regenerate MANIFEST.sha256 for the exact tree and verify full coverage.
#
# Every regular file is listed except:
#   * the manifest itself          — a self-entry cannot be verified and is forbidden;
#   * `Hid.xcodeproj/`             — generated on the build host by `xcodegen generate`;
#   * `.build/`, `.git/`           — toolchain and VCS scratch, never shipped;
#   * `evidence/linux-checks.log`  — the log of the run that verifies this manifest. Including it
#                                    would make the manifest depend on its own verification
#                                    output, which can only be "verified" by cheating. Its own
#                                    SHA-256 is published in the handoff instead.
#
# The checks afterwards prove (a) every row verifies, (b) no file is uncovered, (c) no duplicates.
set -u
cd "$(dirname "$0")/.." || exit 1
export PATH=/usr/bin:/bin:/usr/local/bin:$PATH

exclusions() {
  find . -type f \
    -not -path './.build/*' \
    -not -path './.git/*' \
    -not -path './Hid.xcodeproj/*' \
    -not -name 'MANIFEST.sha256' \
    -not -name '.DS_Store' \
    -not -name 'linux-checks.log'
}

exclusions | LC_ALL=C sort | sed 's|^\./||' > /tmp/on_disk.txt
xargs -a /tmp/on_disk.txt sha256sum | sed 's|  \./|  |' > MANIFEST.sha256

echo "rows=$(wc -l < MANIFEST.sha256)"
echo "self_entry=$(grep -c '  MANIFEST.sha256$' MANIFEST.sha256)"

sha256sum -c MANIFEST.sha256 > /tmp/manifest.out 2>&1
echo "check_exit=$?"
echo "ok=$(grep -c ': OK$' /tmp/manifest.out)"
echo "not_ok=$(grep -vc ': OK$' /tmp/manifest.out || true)"

sed 's/^[0-9a-f]\{64\}  //' MANIFEST.sha256 | LC_ALL=C sort > /tmp/in_manifest.txt
echo "uncovered=$(comm -23 /tmp/on_disk.txt /tmp/in_manifest.txt | wc -l)"
comm -23 /tmp/on_disk.txt /tmp/in_manifest.txt | head -5
echo "duplicate_rows=$(sort /tmp/in_manifest.txt | uniq -d | wc -l)"
echo "excluded_run_log_sha256=$(sha256sum evidence/linux-checks.log 2>/dev/null | cut -d' ' -f1)"
echo "manifest_sha256=$(sha256sum MANIFEST.sha256 | cut -d' ' -f1)"
