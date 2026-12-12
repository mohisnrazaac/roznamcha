#!/usr/bin/env bash
set -euo pipefail

# T2: Server cleanup script for public_html/ top level.
# Default: DRY-RUN (lists what it would do and exits).
# Pass --apply to back up, delete allowlisted files, verify via fresh FTP listing, and check HTTP 200.
#
# Note: -k is required because ftp.roznamcha.pk TLS cert SAN does not match ftp.roznamcha.pk.
# --ssl-reqd enforces explicit FTPS (never falls back to plain FTP).
# --ftp-skip-pasv-ip is required because the server returns an internal IP in PASV replies.

APPLY=false
if [[ "${1:-}" == "--apply" ]]; then
  APPLY=true
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--apply]" >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOWLIST_FILE="${ROOT_DIR}/scripts/ops/cleanup-allowlist.txt"
LOG_DIR="${ROOT_DIR}/ops-logs/D4_2026-12-12"
BACKUP_DIR="${HOME}/roznamcha-server-backup-20261212/public_html"
mkdir -p "${LOG_DIR}"
LOG_FILE="${LOG_DIR}/server-cleanup.log"

log() {
  local msg="[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*"
  echo "$msg" | tee -a "${LOG_FILE}"
}

if [[ ! -f "${ALLOWLIST_FILE}" ]]; then
  echo "ERROR: Allowlist file not found: ${ALLOWLIST_FILE}" >&2
  exit 1
fi

if [[ ! -f "${ROOT_DIR}/.env" ]]; then
  echo "ERROR: .env not found in ${ROOT_DIR}" >&2
  exit 1
fi

# Load FTP credentials from .env safely with shlex.quote
eval "$(python3 -c '
import shlex
for line in open("'"${ROOT_DIR}/.env"'"):
    line = line.strip()
    if line and not line.startswith("#") and "=" in line:
        k, v = line.split("=", 1)
        k = k.strip()
        if k in ("FTP_HOST", "FTP_USER", "FTP_PASS"):
            v = v.strip().strip("\"\x27")
            print(f"export {k}={shlex.quote(v)}")
')"

if [[ -z "${FTP_HOST:-}" || -z "${FTP_USER:-}" || -z "${FTP_PASS:-}" ]]; then
  echo "ERROR: FTP_HOST, FTP_USER, or FTP_PASS missing in .env" >&2
  exit 1
fi

CURL_FTP=(curl -sS -k --ssl-reqd --ftp-skip-pasv-ip --max-time 180 --retry 3 --retry-delay 5 --user "${FTP_USER}:${FTP_PASS}")

# Parse allowlist sections
DELETE_ITEMS=()
DELETE_IF_PLACEHOLDER=()
REPORT_ONLY=()
KEEP_ITEMS=()

CURRENT_SECTION=""
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line//$'\r'/}"
  [[ -z "$line" || "$line" == \#* ]] && continue
  if [[ "$line" == \[*\] ]]; then
    CURRENT_SECTION="$line"
    continue
  fi
  case "$CURRENT_SECTION" in
    "[DELETE]") DELETE_ITEMS+=("$line") ;;
    "[DELETE_IF_PLACEHOLDER]") DELETE_IF_PLACEHOLDER+=("$line") ;;
    "[REPORT_ONLY]") REPORT_ONLY+=("$line") ;;
    "[KEEP]") KEEP_ITEMS+=("$line") ;;
  esac
done < "${ALLOWLIST_FILE}"

fetch_valid_listing() {
  local out=""
  local attempt
  for attempt in 1 2 3; do
    out="$("${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/" -l 2>/dev/null | tr -d '\r' || true)"
    if [[ -n "${out}" ]] \
      && echo "${out}" | grep -Fxq "index.php" \
      && echo "${out}" | grep -Fxq ".htaccess" \
      && echo "${out}" | grep -Fxq "build"; then
      echo "${out}"
      return 0
    fi
    sleep 2
  done
  return 1
}

log "=== server-cleanup.sh started (mode: $( $APPLY && echo APPLY || echo DRY-RUN )) ==="

LISTING_BEFORE="$(fetch_valid_listing || true)"
if [[ -z "${LISTING_BEFORE}" ]]; then
  log "ERROR: Failed to fetch a valid public_html/ listing over FTPS (must be non-empty and contain index.php, .htaccess, build)."
  exit 1
fi

in_listing() {
  local target="$1"
  echo "${LISTING_BEFORE}" | grep -Fxq "${target}"
}

TARGETS_TO_DELETE=()
for f in "${DELETE_ITEMS[@]}"; do
  if in_listing "$f"; then
    TARGETS_TO_DELETE+=("$f")
    log "PLAN DELETE: public_html/${f}"
  else
    log "ALREADY ABSENT: public_html/${f}"
  fi
done

# Check DELETE_IF_PLACEHOLDER items (e.g. index.html)
for f in "${DELETE_IF_PLACEHOLDER[@]}"; do
  if in_listing "$f"; then
    TMP_FILE="$(mktemp)"
    if "${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/${f}" -o "${TMP_FILE}"; then
      SZ=$(wc -c < "${TMP_FILE}" | tr -d ' ')
      if [[ "${SZ}" -le 200 ]] && ! grep -qiE "roznamcha|<div id=\"app\"" "${TMP_FILE}"; then
        TARGETS_TO_DELETE+=("$f")
        log "PLAN DELETE: public_html/${f} (placeholder, ${SZ} bytes)"
      else
        log "KEEP: public_html/${f} (${SZ} bytes, has content)"
      fi
    else
      log "SKIP: public_html/${f} (failed to download for inspection)"
    fi
    rm -f "${TMP_FILE}"
  else
    log "ALREADY ABSENT: public_html/${f}"
  fi
done

# Fetch long listing for REPORT_ONLY metadata (size, last-modified) and file count
t_meta=$SECONDS
LONG_LISTING="$("${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/" 2>/dev/null | tr -d '\r' || true)"
log "TIMING: long_listing took $((SECONDS - t_meta))s"
for item in "${REPORT_ONLY[@]}"; do
  if in_listing "$item"; then
    t_item=$SECONDS
    META_LINE="$(echo "${LONG_LISTING}" | awk -v name="${item}" '$NF == name {print $0; exit}')"
    ITEM_SIZE="$(echo "${META_LINE}" | awk '{print $5}')"
    ITEM_DATE="$(echo "${META_LINE}" | awk '{print $6, $7, $8}')"
    if [[ "${META_LINE}" == d* ]]; then
      FILE_COUNT="$("${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/${item}/" -l 2>/dev/null | tr -d '\r' | grep -c . || echo "?")"
      log "REPORT ONLY (dir, not deleted): public_html/${item}/ | size=${ITEM_SIZE:-?} | files=${FILE_COUNT} | modified=${ITEM_DATE:-?} | elapsed=$((SECONDS - t_item))s"
    else
      log "REPORT ONLY (file, not deleted): public_html/${item} | size=${ITEM_SIZE:-?} | files=1 | modified=${ITEM_DATE:-?} | elapsed=$((SECONDS - t_item))s"
    fi
  fi
done

if ! $APPLY; then
  log "=== DRY-RUN complete. ${#TARGETS_TO_DELETE[@]} file(s) would be backed up and deleted. Re-run with --apply to execute. ==="
  exit 0
fi

mkdir -p "${BACKUP_DIR}"
for f in "${TARGETS_TO_DELETE[@]}"; do
  BACKUP_PATH="${BACKUP_DIR}/${f}"
  log "Backing up public_html/${f} -> ${BACKUP_PATH}"
  if ! "${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/${f}" -o "${BACKUP_PATH}"; then
    log "ERROR: Backup failed for ${f}. Refusing to delete."
    exit 1
  fi
  SZ=$(wc -c < "${BACKUP_PATH}" | tr -d ' ')
  SHA=$(shasum -a 256 "${BACKUP_PATH}" | awk '{print $1}')
  log "Backup OK: ${f} (${SZ} bytes, sha256=${SHA})"

  log "Deleting public_html/${f}..."
  if ! "${CURL_FTP[@]}" -Q "DELE /public_html/${f}" "ftp://${FTP_HOST}/public_html/" >/dev/null; then
    log "ERROR: DELE failed for ${f}"
    exit 1
  fi
done

# Fresh listing proof
LISTING_AFTER="$(fetch_valid_listing || true)"
if [[ -z "${LISTING_AFTER}" ]]; then
  log "ERROR: Failed to fetch a valid public_html/ listing after deletion. Cannot verify."
  exit 1
fi

FAILED=0
for f in "${TARGETS_TO_DELETE[@]}"; do
  if echo "${LISTING_AFTER}" | grep -Fxq "$f"; then
    log "FAIL: ${f} still present in public_html/ listing!"
    FAILED=1
  else
    log "VERIFIED GONE (listing): public_html/${f}"
  fi
done

# HTTP 200 checks on normal pages
for url in \
  "https://roznamcha.pk/" \
  "https://roznamcha.pk/sitemap.xml" \
  "https://roznamcha.pk/tools/electricity-bill-estimator" \
  "https://roznamcha.pk/blog/pakistan-inflation-9-2-percent-july-2026-household-budget"; do
  CODE=$(curl -s -o /dev/null -w "%{http_code}" "${url}")
  log "HTTP CHECK ${url} -> ${CODE}"
  if [[ "${CODE}" != "200" ]]; then
    FAILED=1
  fi
done

log "=== server-cleanup.sh finished (exit=${FAILED}) ==="
exit "${FAILED}"
