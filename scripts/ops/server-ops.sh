#!/usr/bin/env bash
set -euo pipefail

# T3: Server operations runner for Papa (replaces CI post-deploy hook).
# Actions:
#   purge-cache
#   restart-ssr
#   db-patch <patch-id> [--rollback]
# Default: DRY-RUN. Pass --apply to execute.

APPLY=false
ROLLBACK=false
ARGS=()
for arg in "$@"; do
  case "$arg" in
    --apply) APPLY=true ;;
    --rollback) ROLLBACK=true ;;
    *) ARGS+=("$arg") ;;
  esac
done

ACTION="${ARGS[0]:-}"
PATCH_ID="${ARGS[1]:-}"

case "${ACTION}" in
  purge-cache|restart-ssr) ;;
  db-patch)
    if [[ -z "${PATCH_ID}" ]]; then
      echo "Usage: $0 [--apply] [--rollback] db-patch <patch-id>" >&2
      exit 1
    fi
    ;;
  *)
    echo "Usage: $0 [--apply] {purge-cache|restart-ssr|db-patch <patch-id> [--rollback]}" >&2
    exit 1
    ;;
esac

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LOG_DIR="${ROOT_DIR}/ops-logs/D4_2026-12-12"
mkdir -p "${LOG_DIR}"
LOG_FILE="${LOG_DIR}/server-ops.log"

log() {
  local msg="[$(date -u +%Y-%m-%dT%H:%M:%SZ)] $*"
  echo "$msg" | tee -a "${LOG_FILE}"
}

if [[ "${ACTION}" == "db-patch" ]]; then
  PATCH_FILE="${ROOT_DIR}/scripts/ops/patches/${PATCH_ID}.json"
  if [[ ! -f "${PATCH_FILE}" ]]; then
    echo "ERROR: Patch file not found in allowlist: ${PATCH_FILE}" >&2
    exit 1
  fi
fi

if ! $APPLY; then
  log "=== DRY-RUN server-ops.sh action=${ACTION} patch_id=${PATCH_ID:-none} rollback=${ROLLBACK} ==="
  log "Would upload a one-time runner rzn-ops-<hex>.php (SHA-256 token, 15m expiry) to public_html/, execute ${ACTION}, delete via FTP in trap, and verify removal via FTP listing."
  exit 0
fi

# Load FTP credentials from .env without printing them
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

CURL_FTP=(curl -sS -k --max-time 25 --ftp-ssl --ftp-skip-pasv-ip --user "${FTP_USER}:${FTP_PASS}")
RAND_HEX="$(openssl rand -hex 12)"
RUNNER_NAME="rzn-ops-${RAND_HEX}.php"
TOKEN="$(openssl rand -hex 24)"
TOKEN_SHA256="$(printf '%s' "${TOKEN}" | shasum -a 256 | awk '{print $1}')"
EXPIRY="$(( $(date +%s) + 900 ))"
TMP_RUNNER="$(mktemp)"

cleanup() {
  rm -f "${TMP_RUNNER}"
  if [[ -n "${UPLOADED:-}" ]]; then
    log "LIFECYCLE: deleting ${RUNNER_NAME} over FTPS (trap)..."
    "${CURL_FTP[@]}" -Q "DELE /public_html/${RUNNER_NAME}" "ftp://${FTP_HOST}/public_html/" >/dev/null 2>&1 || true
    LISTING="$("${CURL_FTP[@]}" "ftp://${FTP_HOST}/public_html/" -l 2>/dev/null || true)"
    if echo "${LISTING}" | grep -Fxq "${RUNNER_NAME}"; then
      log "ERROR: ${RUNNER_NAME} STILL PRESENT in public_html/ listing!"
    else
      log "LIFECYCLE: verified ${RUNNER_NAME} absent from public_html/ listing."
    fi
  fi
}
trap cleanup EXIT

PATCH_B64=""
if [[ "${ACTION}" == "db-patch" ]]; then
  PATCH_B64="$(base64 < "${PATCH_FILE}" | tr -d '\n')"
fi

cat > "${TMP_RUNNER}" <<PHP
<?php
header('Content-Type: application/json');
header('Cache-Control: no-store');

if (time() > ${EXPIRY}) {
    http_response_code(404);
    @unlink(__FILE__);
    echo json_encode(['ok' => false, 'error' => 'expired']);
    exit;
}

\$hdr = \$_SERVER['HTTP_X_RUNNER_TOKEN'] ?? '';
if (!hash_equals('${TOKEN_SHA256}', hash('sha256', \$hdr))) {
    http_response_code(403);
    echo json_encode(['ok' => false, 'error' => 'forbidden']);
    exit;
}

require __DIR__ . '/../rozapp/vendor/autoload.php';
\$app = require_once __DIR__ . '/../rozapp/bootstrap/app.php';
\$kernel = \$app->make(Illuminate\Contracts\Console\Kernel::class);
\$kernel->bootstrap();

\$action = '${ACTION}';
\$out = ['ok' => true, 'action' => \$action];

if (\$action === 'purge-cache') {
    Illuminate\Support\Facades\Artisan::call('cache:purge-public');
    \$out['artisan'] = trim(Illuminate\Support\Facades\Artisan::output());
    header('X-LiteSpeed-Purge: *');
} elseif (\$action === 'restart-ssr') {
    Illuminate\Support\Facades\Artisan::call('inertia:stop-ssr');
    \$out['stop'] = trim(Illuminate\Support\Facades\Artisan::output());
    \$cmd = 'nohup /opt/alt/alt-nodejs20/root/usr/bin/node /home/roznamch/rozapp/bootstrap/ssr/ssr.js > /home/roznamch/rozapp/storage/logs/ssr.log 2>&1 &';
    exec(\$cmd);
    sleep(2);
    \$out['started'] = true;
} elseif (\$action === 'db-patch') {
    \$patch = json_decode(base64_decode('${PATCH_B64}'), true);
    \$mode = \$_POST['mode'] ?? 'dry';
    \$pdo = Illuminate\Support\Facades\DB::connection()->getPdo();
    \$pdo->exec('CREATE TABLE IF NOT EXISTS blog_posts_backup_20261212 LIKE blog_posts');
    \$slug = \$patch['slug'];
    \$stmt = \$pdo->prepare('SELECT id, content FROM blog_posts WHERE slug = ?');
    \$stmt->execute([\$slug]);
    \$rows = \$stmt->fetchAll(PDO::FETCH_ASSOC);
    if (count(\$rows) !== 1) {
        http_response_code(422);
        echo json_encode(['ok' => false, 'error' => 'expected 1 row, got ' . count(\$rows)]);
        @unlink(__FILE__);
        exit;
    }
    \$row = \$rows[0];
    if (\$mode === 'rollback') {
        \$b = \$pdo->prepare('SELECT content FROM blog_posts_backup_20261212 WHERE id = ? ORDER BY id DESC LIMIT 1');
        \$b->execute([\$row['id']]);
        \$brow = \$b->fetch(PDO::FETCH_ASSOC);
        if (!\$brow) {
            http_response_code(404);
            echo json_encode(['ok' => false, 'error' => 'no backup row']);
            @unlink(__FILE__);
            exit;
        }
        \$upd = \$pdo->prepare('UPDATE blog_posts SET content = ? WHERE id = ?');
        \$upd->execute([\$brow['content'], \$row['id']]);
        \$out['mode'] = 'rollback';
    } else {
        \$find = \$patch['find'];
        \$count = substr_count(\$row['content'], \$find);
        if (\$count !== 1) {
            http_response_code(422);
            echo json_encode(['ok' => false, 'error' => 'find match count=' . \$count]);
            @unlink(__FILE__);
            exit;
        }
        \$out['mode'] = \$mode;
        \$out['match_count'] = \$count;
        if (\$mode === 'apply') {
            \$ins = \$pdo->prepare('INSERT IGNORE INTO blog_posts_backup_20261212 SELECT * FROM blog_posts WHERE id = ?');
            \$ins->execute([\$row['id']]);
            if (!empty(\$patch['replace'])) {
                \$newContent = str_replace(\$find, \$patch['replace'], \$row['content']);
            } else {
                \$newContent = str_replace(\$find, \$find . \$patch['append_html'], \$row['content']);
            }
            \$upd = \$pdo->prepare('UPDATE blog_posts SET content = ? WHERE id = ?');
            \$upd->execute([\$newContent, \$row['id']]);
            Illuminate\Support\Facades\Artisan::call('cache:purge-public');
        }
    }
}

@unlink(__FILE__);
echo json_encode(\$out);
PHP

log "LIFECYCLE: uploading ${RUNNER_NAME} to public_html/"
"${CURL_FTP[@]}" -T "${TMP_RUNNER}" "ftp://${FTP_HOST}/public_html/${RUNNER_NAME}"
UPLOADED=1

URL="https://roznamcha.pk/${RUNNER_NAME}"
if [[ "${ACTION}" == "db-patch" ]]; then
  if $ROLLBACK; then
    log "LIFECYCLE: executing ${RUNNER_NAME} mode=rollback"
    curl -sS -X POST -H "X-Runner-Token: ${TOKEN}" -d "mode=rollback" "${URL}" | tee -a "${LOG_FILE}"
  else
    log "LIFECYCLE: executing ${RUNNER_NAME} mode=dry"
    curl -sS -X POST -H "X-Runner-Token: ${TOKEN}" -d "mode=dry" "${URL}" | tee -a "${LOG_FILE}"
    echo "" | tee -a "${LOG_FILE}"
    log "LIFECYCLE: executing ${RUNNER_NAME} mode=apply"
    curl -sS -X POST -H "X-Runner-Token: ${TOKEN}" -d "mode=apply" "${URL}" | tee -a "${LOG_FILE}"
  fi
else
  log "LIFECYCLE: executing ${RUNNER_NAME} action=${ACTION}"
  curl -sS -X POST -H "X-Runner-Token: ${TOKEN}" "${URL}" | tee -a "${LOG_FILE}"
fi
echo "" | tee -a "${LOG_FILE}"

if [[ "${ACTION}" == "restart-ssr" ]]; then
  if curl -sS "https://roznamcha.pk/tools/electricity-bill-estimator" | grep -q 'id="calculator"'; then
    log "SSR CHECK PASS: id=\"calculator\" present in server HTML"
  else
    log "SSR CHECK FAIL: id=\"calculator\" missing in server HTML"
    exit 1
  fi
fi
