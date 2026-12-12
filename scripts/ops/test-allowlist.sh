#!/usr/bin/env bash
set -euo pipefail

# Validates that every [DELETE] entry in scripts/ops/cleanup-allowlist.txt
# exists in ops-logs/D3E1_2026-12-12/evidence/ftp_public_html.txt.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ALLOWLIST="${ROOT_DIR}/scripts/ops/cleanup-allowlist.txt"
LISTING="${ROOT_DIR}/ops-logs/D3E1_2026-12-12/evidence/ftp_public_html.txt"

if [[ ! -f "${ALLOWLIST}" ]]; then
  echo "ERROR: Allowlist not found: ${ALLOWLIST}" >&2
  exit 1
fi
if [[ ! -f "${LISTING}" ]]; then
  echo "ERROR: Listing not found: ${LISTING}" >&2
  exit 1
fi

# Extract [DELETE] section
IN_DELETE=0
FAILED=0
COUNT=0

while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line//$'\r'/}"
  [[ -z "$line" || "$line" == \#* ]] && continue
  if [[ "$line" == \[*\] ]]; then
    if [[ "$line" == "[DELETE]" ]]; then
      IN_DELETE=1
    else
      IN_DELETE=0
    fi
    continue
  fi
  if [[ "$IN_DELETE" -eq 1 ]]; then
    COUNT=$((COUNT + 1))
    if ! grep -Fxq "$line" "$LISTING"; then
      echo "FAIL: '$line' in [DELETE] not found in $LISTING" >&2
      FAILED=$((FAILED + 1))
    fi
  fi
done < "$ALLOWLIST"

if [[ "$COUNT" -eq 0 ]]; then
  echo "ERROR: No [DELETE] entries found in $ALLOWLIST" >&2
  exit 1
fi

if [[ "$FAILED" -gt 0 ]]; then
  echo "FAILED: $FAILED of $COUNT [DELETE] entries missing from listing." >&2
  exit 1
fi

echo "PASS: All $COUNT [DELETE] entries matched $LISTING."
