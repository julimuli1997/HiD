#!/usr/bin/env bash
# Run the speech broker locally in fixture mode (no credentials, deterministic providers).
#
#   ./scripts/run_local.sh [port]
#
# Fixture mode is for UI development and contract checks. It never talks to Azure and it
# labels every translation event with engine=fixture so a demo cannot be mistaken for
# provider output.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BROKER_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUNDLE_DIR="$(cd "${BROKER_DIR}/../.." && pwd)"
PORT="${1:-8080}"

export BROKER_MODE=fixture
export BROKER_FIXTURES_DIR="${BROKER_FIXTURES_DIR:-${BUNDLE_DIR}/tests/fixtures}"
export BROKER_BUILD="${BROKER_BUILD:-local-fixture}"

if [ ! -f "${BROKER_FIXTURES_DIR}/manifest.json" ]; then
  echo "fixtures not found at ${BROKER_FIXTURES_DIR}" >&2
  echo "generate them with: python3 ${BUNDLE_DIR}/tests/fixtures/generate_audio.py" >&2
  exit 1
fi

echo "speech-broker fixture mode on http://127.0.0.1:${PORT} (fixtures: ${BROKER_FIXTURES_DIR})"
exec python3 -m uvicorn app.main:create_app \
  --factory \
  --app-dir "${BROKER_DIR}" \
  --host 127.0.0.1 \
  --port "${PORT}" \
  --no-access-log
