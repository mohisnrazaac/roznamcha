#!/usr/bin/env bash
set -euo pipefail

# T4: Read-only post-deploy verification script.
# Wraps verify-assets.sh and verify-live.sh and checks all D3-4 / D4 acceptance items.

BASE_URL="${1:-https://roznamcha.pk}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATE_TAG="$(date -u +%Y-%m-%dT%H%M%SZ)"
OUT_FILE="${ROOT_DIR}/ops-logs/D4_2026-12-12/evidence/post-deploy-check-${DATE_TAG}.txt"
mkdir -p "$(dirname "${OUT_FILE}")"

FAIL=0
log() {
  echo "$*" | tee -a "${OUT_FILE}"
}

check() {
  local label="$1"
  local cond="$2"
  if eval "${cond}"; then
    log "PASS  ${label}"
  else
    log "FAIL  ${label}"
    FAIL=1
  fi
}

log "=== post-deploy-check.sh (${BASE_URL}) at ${DATE_TAG} ==="

REL="$(curl -sI "${BASE_URL}/" | awk -F': ' 'tolower($1)=="x-app-release"{print $2}' | tr -d '\r\n')"
EXPECTED_SHA="$(git -C "${ROOT_DIR}" rev-parse --short HEAD)"
log "X-App-Release: ${REL:-NONE} (expected prefix: ${EXPECTED_SHA}-)"
check "X-App-Release present" "[[ -n '${REL}' ]]"
check "X-App-Release matches HEAD (${EXPECTED_SHA})" "[[ '${REL}' == ${EXPECTED_SHA}-* ]]"

log "--- Running verify-assets.sh ---"
if bash "${ROOT_DIR}/scripts/verify-assets.sh" "${BASE_URL}" >> "${OUT_FILE}" 2>&1; then
  log "PASS  verify-assets.sh"
else
  log "FAIL  verify-assets.sh"
  FAIL=1
fi

log "--- Running verify-live.sh ---"
if bash "${ROOT_DIR}/scripts/verify-live.sh" "${BASE_URL}" >> "${OUT_FILE}" 2>&1; then
  log "PASS  verify-live.sh"
else
  log "FAIL  verify-live.sh"
  FAIL=1
fi

# 5 tool pages contain id="calculator"
for p in \
  "/tools/monthly-household-budget-calculator" \
  "/tools/electricity-bill-estimator" \
  "/tools/school-fees-planner" \
  "/tools/ration-cost-estimator" \
  "/tools/solar-roi-calculator"; do
  check "SSR id=calculator on ${p}" "curl -sS '${BASE_URL}${p}' | grep -q 'id=\"calculator\"'"
done

# Urdu article dir="rtl"
check "Urdu article dir=rtl" "curl -sS '${BASE_URL}/blog/ghar-ka-monthly-budget' | grep -q 'dir=\"rtl\"'"

# Inflation article has 0 "Hits 9.2"
check "Inflation article has 0 Hits 9.2" "! curl -sS '${BASE_URL}/blog/pakistan-inflation-9-2-percent-july-2026-household-budget' | grep -q 'Hits 9.2'"

# /templates/50k-salary-survival-guide title <= 60
TITLE_LEN="$(curl -sS "${BASE_URL}/templates/50k-salary-survival-guide" | python3 -c 'import sys,re; m=re.search(r"<title>(.*?)</title>", sys.stdin.read(), re.S); print(len(m.group(1).strip()) if m else 999)')"
check "/templates/50k-salary-survival-guide title <= 60 (len=${TITLE_LEN})" "[[ '${TITLE_LEN}' -le 60 ]]"

# Exposure paths 403
for ep in \
  "/ssr/ssr.js" \
  "/.release" \
  "/build/.vite/manifest.json" \
  "/.env" \
  "/.git/config" \
  "/storage/logs/laravel.log" \
  "/build/.ftp-deploy-sync-state.json"; do
  CODE="$(curl -s -o /dev/null -w '%{http_code}' "${BASE_URL}${ep}")"
  check "Exposure ${ep} -> 403 (got ${CODE})" "[[ '${CODE}' == '403' ]]"
done

# Static stray files 404
for sf in \
  "/.DS_Store" \
  "/spider.py" \
  "/spider_report.txt" \
  "/local_long_posts.json" \
  "/ftp_test.txt" \
  "/test.txt" \
  "/index.html" \
  "/error_log" \
  "/deploy_step2.zip"; do
  CODE="$(curl -s -o /dev/null -w '%{http_code}' "${BASE_URL}${sf}")"
  check "Stray static ${sf} -> 404 (got ${CODE})" "[[ '${CODE}' == '404' ]]"
done

# Check that noindex/utility pages do not include adsbygoogle.js
for path in /features /templates /templates/50k-salary-survival-guide /about /contact /privacy-policy /terms-of-service /disclaimer /blog; do
    if curl -sL --max-time 10 "${BASE_URL}${path}" | grep -q "adsbygoogle.js"; then
        log "FAIL: ${path} contains adsbygoogle.js"
        FAIL=1
    else
        log "PASS: ${path} has no adsbygoogle.js"
    fi
done

# Check that no non-allowlisted .php files exist in public_html/ (via local/FTP/SSH listing, not HTTP)
if [[ -z "${PUBLIC_HTML_DIR:-}" || ! -d "${PUBLIC_HTML_DIR}" ]]; then
    log "FAIL: PUBLIC_HTML_DIR is unset or not a directory; cannot verify stray PHP files"
    FAIL=1
else
    STRAY_PHP="$(find "${PUBLIC_HTML_DIR}" -maxdepth 1 -name '*.php' ! -name 'index.php' -print)"
    if [[ -n "${STRAY_PHP}" ]]; then
        log "FAIL: Non-allowlisted PHP files in ${PUBLIC_HTML_DIR}: ${STRAY_PHP}"
        FAIL=1
    else
        log "PASS: Only index.php present in ${PUBLIC_HTML_DIR}"
    fi
fi

log "=== post-deploy-check.sh finished (FAIL=${FAIL}) ==="
exit "${FAIL}"
