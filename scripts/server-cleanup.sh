#!/usr/bin/env bash
set -euo pipefail

# T2: Server cleanup script for public_html/ top level.
# Default: DRY-RUN (lists what it would do and exits).
# Pass --apply to back up, delete allowlisted files, verify via fresh FTP listing, and check HTTP 200.

APPLY=false
if [[ "${1:-}" == "--apply" ]]; then
  APPLY=true
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--apply]" >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="${ROOT_DIR}/ops-logs/D4_2026-12-12"
BACKUP_DIR="${HOME}/roznamcha-server-backup-20261212/public_html"
mkdir -p "${LOG_DIR}"
LOG_FILE="${LOG_DIR}/server-cleanup.log"

log() {
  local msg="[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*"
  echo "$msg" | tee -a "${LOG_FILE}"
}

# Load FTP credentials from .env without printing them
if [[ ! -f "${ROOT_DIR}/.env" ]]; then
  echo "ERROR: .env not found in ${ROOT_DIR}" >&2
  exit 1
fi

eval "$(python3 -c '
for line in open("'"${ROOT_DIR}/.env"'"):
    line = line.strip()
    if line and not line.startswith("#") and "=" in line:
        k, v = line.split("=", 1)
        k = k.strip()
        if k in ("FTP_HOST", "FTP_USER", "FTP_PASS"):
            v = v.strip().strip("\"\x27")
            print(f"export {k}={repr(v)}")
')"

if [[ -z "${FTP_HOST:-}" || -z "${FTP_USER:-}" || -z "${FTP_PASS:-}" ]]; then
  echo "ERROR: FTP_HOST, FTP_USER, or FTP_PASS missing in .env" >&2
  exit 1
fi

# Note: -k is required because ftp.roznamcha.pk TLS cert SAN does not match ftp.roznamcha.pk.
# --ftp-skip-pasv-ip is required because the server returns an internal IP in PASV replies.
CURL_FTP=(curl -sS -k --max-time 20 --ftp-ssl --ftp-skip-pasv-ip --user "${FTP_USER}:${FTP_PASS}")

DELETE_PHP=(
  "find_deploy.php"
  "patch_build.php"
  "check_slugs.php"
  "check_solar_post.php"
  "patch_db_link_219828339300.php"
  "read_full_post.php"
  "check_paths.php"
  "temp_ini.php"
  "zip_check.php"
  "rzn-patch-3d1944f49d1ca6d096ef52358b3d66f4.php"
  "rzn-patch-102d0062733d5fb7aaa4629da46050c.php"
  "check_posts.php"
  "check_process.php"
  "check_errors.php"
)

DELETE_OTHER=(
  "error_log"
  "deploy_step2.zip"
  "spider.py"
  "spider_report.txt"
  "local_long_posts.json"
  "ftp_test.txt"
  "test.txt"
  ".DS_Store"
)

REPORT_ONLY=(
  "ssr"
  ".release"
  "public"
  "media"
  "18augbuild"
  "19augbuild"
  "20augbuild"
  "202augbuild"
)

log "=== server-cleanup.sh started (mode: $( $APPLY && echo APPLY || echo DRY-RUN )) ==="

# Fetch current top-level listing
LISTING_BEFORE="$("${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/" -l || true)"
if [[ -z "${LISTING_BEFORE}" ]]; then
  log "ERROR: Failed to fetch public_html/ listing over FTPS."
  exit 1
fi

in_listing() {
  local target="$1"
  echo "${LISTING_BEFORE}" | grep -Fxq "${target}"
}

TARGETS_TO_DELETE=()
for f in "${DELETE_PHP[@]}" "${DELETE_OTHER[@]}"; do
  if in_listing "$f"; then
    TARGETS_TO_DELETE+=("$f")
    log "PLAN DELETE: public_html/${f}"
  else
    log "ALREADY ABSENT: public_html/${f}"
  fi
done

# Check index.html conditionally
if in_listing "index.html"; then
  TMP_INDEX="$(mktemp)"
  if "${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/index.html" -o "${TMP_INDEX}"; then
    SZ=$(wc -c < "${TMP_INDEX}" | tr -d ' ')
    if [[ "${SZ}" -le 200 ]] && ! grep -qiE "roznamcha|<div id=\"app\"" "${TMP_INDEX}"; then
      TARGETS_TO_DELETE+=("index.html")
      log "PLAN DELETE: public_html/index.html (placeholder, ${SZ} bytes)"
    else
      log "KEEP: public_html/index.html (${SZ} bytes, has content)"
    fi
  else
    log "SKIP: public_html/index.html (failed to download for inspection)"
  fi
  rm -f "${TMP_INDEX}"
fi

for item in "${REPORT_ONLY[@]}"; do
  if in_listing "$item"; then
    log "REPORT ONLY (not deleted): public_html/${item}"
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
LISTING_AFTER="$("${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/" -l || true)"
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
