#!/usr/bin/env bash
# Issue (or rotate) the single static bearer token for personal mode.
#
#   ./issue-token.sh            # create, refuse to overwrite
#   ./issue-token.sh --rotate   # replace, invalidating every installed client
#
# Writes:
#   ~/.config/hid-broker/broker-token.txt   0600, the token (type it into the app once)
#   ~/.config/hid-broker/token.sha256       0600, hex sha256 -- this is what the broker reads
#
# The token never reaches the env file, the repo or the logs.
set -euo pipefail

CONF="${HID_CONF_DIR:-$HOME/.config/hid-broker}"
ENV_FILE="$CONF/env"
TOKEN_FILE="$CONF/broker-token.txt"
DIGEST_FILE="$CONF/token.sha256"

mkdir -p "$CONF"
chmod 700 "$CONF"

if [ -s "$TOKEN_FILE" ] && [ "${1:-}" != "--rotate" ]; then
  echo "token already exists at $TOKEN_FILE (use --rotate to replace it)" >&2
  exit 1
fi

umask 077
python3 - "$TOKEN_FILE" "$DIGEST_FILE" <<'PY'
import hashlib, pathlib, secrets, sys
token_path, digest_path = (pathlib.Path(p) for p in sys.argv[1:3])
token = secrets.token_urlsafe(36)          # 48 chars, printable ASCII, ~288 bits
token_path.write_text(token + "\n")
token_path.chmod(0o600)
digest_path.write_text(hashlib.sha256(token.encode("ascii")).hexdigest() + "\n")
digest_path.chmod(0o600)
print(f"token:  {len(token)} chars -> {token_path}")
print(f"digest: {digest_path}")
PY

digest="$(cat "$DIGEST_FILE")"
if [ -f "$ENV_FILE" ]; then
  python3 - "$ENV_FILE" "$digest" <<'PY'
import pathlib, re, sys
path, digest = pathlib.Path(sys.argv[1]), sys.argv[2]
text = path.read_text()
new, n = re.subn(r"^BROKER_STATIC_TOKEN_SHA256=.*$", f"BROKER_STATIC_TOKEN_SHA256={digest}",
                 text, flags=re.M)
if not n:
    new = text.rstrip("\n") + f"\nBROKER_STATIC_TOKEN_SHA256={digest}\n"
path.write_text(new)
path.chmod(0o600)
print(f"updated {path}")
PY
else
  cat > "$ENV_FILE" <<EOF
BROKER_MODE=personal
BROKER_STATIC_TOKEN_SHA256=$digest
BROKER_ALLOW_ENV_SECRETS=1
BROKER_BUILD=home
AZURE_SPEECH_KEY=
AZURE_TRANSLATOR_KEY=
EOF
  chmod 600 "$ENV_FILE"
  echo "created $ENV_FILE"
fi

cat <<EOF

next:
  systemctl --user restart hid-broker
  # then type this into the app's Settings:
  cat $TOKEN_FILE
EOF
