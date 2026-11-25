#!/usr/bin/env bash
# Expose the loopback-bound broker on the tailnet with a real certificate.
#
# Prerequisite, once per host (needs sudo, cannot be done by the broker user):
#     sudo tailscale set --operator=$USER
#
# Then this script publishes https://<host>.<tailnet>.ts.net -> 127.0.0.1:8090
# and probes the result. Nothing is exposed to the LAN or the public internet:
# tailscale serve only answers inside your tailnet.
set -euo pipefail

PORT="${1:-8090}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! tailscale status >/dev/null 2>&1; then
  echo "tailscaled not reachable" >&2
  exit 1
fi

if ! tailscale serve --bg --https=443 "http://127.0.0.1:${PORT}"; then
  cat >&2 <<'EOF' >&2
tailscale refused the serve config. Usually that means the one-time operator grant
is missing:

    sudo tailscale set --operator=$USER

Or HTTPS certificates are disabled for the tailnet:
    https://login.tailscale.com/admin/dns  ->  "HTTPS Certificates" -> Enable
EOF
  exit 1
fi

tailscale serve status

ORIGIN="https://$(tailscale status --json \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')"
echo
echo "origin for the app's Settings: ${ORIGIN}"
echo
exec python3 "${HERE}/ws_probe.py" --origin "${ORIGIN}"
