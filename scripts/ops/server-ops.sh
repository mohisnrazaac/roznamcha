#!/usr/bin/env bash
set -euo pipefail

# T3: Server operations runner for Papa (replaces CI post-deploy hook).
# Actions:
#   ping
#   purge-cache
#   restart-ssr
#   set-release <sha>
#   db-patch <patch-id> [--rollback]
# Default: DRY-RUN. Pass --apply to execute.
#
# Note: -k is required because ftp.roznamcha.pk TLS cert SAN does not match ftp.roznamcha.pk.
# --ssl-reqd enforces explicit FTPS (never falls back to plain FTP).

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
  ping|purge-cache|restart-ssr) ;;
  set-release)
    if [[ -z "${PATCH_ID}" ]] || ! [[ "${PATCH_ID}" =~ ^[0-9a-f]{7,40}$ ]]; then
      echo "Usage: $0 [--apply] set-release <7-40-char-hex-sha>" >&2
      exit 1
    fi
    ;;
  db-patch)
    if [[ -z "${PATCH_ID}" ]]; then
      echo "Usage: $0 [--apply] [--rollback] db-patch <patch-id>" >&2
      exit 1
    fi
    ;;
  *)
    echo "Usage: $0 [--apply] {ping|purge-cache|restart-ssr|set-release <sha>|db-patch <patch-id> [--rollback]}" >&2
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
  log "Would upload a one-time runner rzn-ops-<hex>.php (SHA-256 token, 15m expiry) to public_html/, execute ${ACTION}, delete via FTPS in trap, and verify removal via valid FTPS listing."
  exit 0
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

CURL_FTP=(curl -sS -k --ssl-reqd --ftp-skip-pasv-ip --max-time 60 --retry 3 --user "${FTP_USER}:${FTP_PASS}")
RAND_HEX="$(openssl rand -hex 12)"
RUNNER_NAME="rzn-ops-${RAND_HEX}.php"
TOKEN="$(openssl rand -hex 24)"
TOKEN_SHA256="$(printf '%s' "${TOKEN}" | shasum -a 256 | awk '{print $1}')"
EXPIRY="$(( $(date +%s) + 900 ))"
TMP_RUNNER="$(mktemp)"
UPLOADED=0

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

cleanup() {
  rm -f "${TMP_RUNNER}"
  if [[ "${UPLOADED}" -eq 1 ]]; then
    log "LIFECYCLE: deleting ${RUNNER_NAME} over FTPS (trap)..."
    "${CURL_FTP[@]}" -Q "DELE /public_html/${RUNNER_NAME}" "ftp://${FTP_HOST}/public_html/" >/dev/null 2>&1 || true
    LISTING="$(fetch_valid_listing || true)"
    if [[ -z "${LISTING}" ]]; then
      log "ERROR: Could not fetch valid public_html/ listing to verify deletion of ${RUNNER_NAME}."
    elif echo "${LISTING}" | grep -Fxq "${RUNNER_NAME}"; then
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

\$action = '${ACTION}';
\$out = ['ok' => true, 'action' => \$action];

if (\$action === 'ping') {
    \$disabled = array_map('trim', explode(',', (string) ini_get('disable_functions')));
    \$out['php_version'] = PHP_VERSION;
    \$out['exec_allowed'] = function_exists('exec') && !in_array('exec', \$disabled, true);
    \$out['time_utc'] = gmdate('c');
    @unlink(__FILE__);
    echo json_encode(\$out);
    exit;
}

require __DIR__ . '/../rozapp/vendor/autoload.php';
\$app = require_once __DIR__ . '/../rozapp/bootstrap/app.php';
\$kernel = \$app->make(Illuminate\Contracts\Console\Kernel::class);
\$kernel->bootstrap();

if (\$action === 'purge-cache') {
    Illuminate\Support\Facades\Artisan::call('cache:purge-public');
    \$out['artisan'] = trim(Illuminate\Support\Facades\Artisan::output());
    header('X-LiteSpeed-Purge: *');
    @unlink(__FILE__);
} elseif (\$action === 'set-release') {
    \$sha = '${PATCH_ID}';
    if (!preg_match('/^[0-9a-f]{7,40}\$/', \$sha)) {
        http_response_code(422);
        echo json_encode(['ok' => false, 'error' => 'invalid sha']);
        @unlink(__FILE__);
        exit;
    }
    \$newRelease = substr(\$sha, 0, 7) . '-' . gmdate('Ymd\THis\Z');
    if (!preg_match('/^[0-9a-f]{7,40}-[0-9]{8}T[0-9]{6}Z\$/', \$newRelease)) {
        http_response_code(422);
        echo json_encode(['ok' => false, 'error' => 'invalid release format']);
        @unlink(__FILE__);
        exit;
    }
    \$releaseFile = base_path('.release');
    \$oldRelease = file_exists(\$releaseFile) ? trim((string) file_get_contents(\$releaseFile)) : null;
    file_put_contents(\$releaseFile, \$newRelease . "\n");
    \$out['old_release'] = \$oldRelease;
    \$out['new_release'] = \$newRelease;
    @unlink(__FILE__);
} elseif (\$action === 'restart-ssr') {
    \$disabled = array_map('trim', explode(',', (string) ini_get('disable_functions')));
    \$execAllowed = function_exists('exec') && !in_array('exec', \$disabled, true);
    if (!\$execAllowed) {
        \$out['ok'] = false;
        \$out['started'] = false;
        \$out['error'] = 'SSR NOT RESTARTED: exec() is disabled on host. Run manually via SSH: pkill -f "bootstrap/ssr/ssr.js" && nohup /opt/alt/alt-nodejs20/root/usr/bin/node /home/roznamch/rozapp/bootstrap/ssr/ssr.js > /home/roznamch/rozapp/storage/logs/ssr.log 2>&1 &';
        @unlink(__FILE__);
        echo json_encode(\$out);
        exit;
    }

    \$findSsrPid = function () {
        \$ssOut = [];
        @exec('ss -ltnp 2>/dev/null | grep 13714', \$ssOut, \$ssRc);
        foreach (\$ssOut as \$line) {
            if (preg_match('/pid=(\d+)/', \$line, \$m)) {
                return [(int) \$m[1], 'ss'];
            }
        }
        \$pgOut = [];
        @exec("pgrep -f 'bootstrap/ssr/ssr.js' 2>/dev/null", \$pgOut, \$pgRc);
        foreach (\$pgOut as \$line) {
            \$pid = (int) trim(\$line);
            if (\$pid > 0) {
                return [\$pid, 'pgrep'];
            }
        }
        return [null, null];
    };

    [\$oldPid, \$pidSource] = \$findSsrPid();
    \$out['old_pid'] = \$oldPid;
    \$out['pid_source'] = \$pidSource;
    if (\$oldPid !== null) {
        \$stOut = [];
        @exec('ps -o lstart= -p ' . (int) \$oldPid . ' 2>/dev/null', \$stOut);
        \$out['old_start_time'] = trim(implode(' ', \$stOut));
        @exec('kill -TERM ' . (int) \$oldPid . ' 2>/dev/null');
        for (\$i = 0; \$i < 10; \$i++) {
            \$chk = [];
            @exec('kill -0 ' . (int) \$oldPid . ' 2>/dev/null', \$chk, \$rc);
            if (\$rc !== 0) {
                break;
            }
            usleep(500000);
        }
        \$chk = [];
        @exec('kill -0 ' . (int) \$oldPid . ' 2>/dev/null', \$chk, \$rc);
        if (\$rc === 0) {
            @exec('kill -KILL ' . (int) \$oldPid . ' 2>/dev/null');
            \$out['sent_sigkill'] = true;
        }
    } else {
        \$hasSs = trim((string) @shell_exec('command -v ss 2>/dev/null')) !== '';
        \$hasPgrep = trim((string) @shell_exec('command -v pgrep 2>/dev/null')) !== '';
        if (!\$hasSs && !\$hasPgrep) {
            \$out['warning'] = 'ss and pgrep unusable on host; fallback: pkill -f "bootstrap/ssr/ssr.js"';
        }
    }

    // Wait up to 10s for port 13714 to be released
    \$portFree = false;
    for (\$i = 0; \$i < 20; \$i++) {
        \$fp = @fsockopen('127.0.0.1', 13714, \$errno, \$errstr, 0.5);
        if (!\$fp) {
            \$portFree = true;
            break;
        }
        fclose(\$fp);
        usleep(500000);
    }
    \$out['port_released'] = \$portFree;

    \$cmd = 'nohup /opt/alt/alt-nodejs20/root/usr/bin/node /home/roznamch/rozapp/bootstrap/ssr/ssr.js > /home/roznamch/rozapp/storage/logs/ssr.log 2>&1 &';
    exec(\$cmd);

    // Wait up to 15s for port 13714 to accept connections
    \$portAnswers = false;
    for (\$i = 0; \$i < 30; \$i++) {
        \$fp = @fsockopen('127.0.0.1', 13714, \$errno, \$errstr, 0.5);
        if (\$fp) {
            fclose(\$fp);
            \$portAnswers = true;
            break;
        }
        usleep(500000);
    }

    [\$newPid, ] = \$findSsrPid();
    \$out['new_pid'] = \$newPid;
    \$started = \$portAnswers && (\$newPid !== null) && (\$newPid !== \$oldPid);
    \$out['started'] = \$started;
    if (!\$started) {
        \$out['ok'] = false;
        \$out['error'] = 'SSR NOT RESTARTED';
    }
    @unlink(__FILE__);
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
        if (\$mode !== 'dry') {
            @unlink(__FILE__);
        }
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
        @unlink(__FILE__);
    } else {
        \$find = \$patch['find'];
        \$count = substr_count(\$row['content'], \$find);
        if (\$count !== 1) {
            http_response_code(422);
            echo json_encode(['ok' => false, 'error' => 'find match count=' . \$count]);
            if (\$mode !== 'dry') {
                @unlink(__FILE__);
            }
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
            \$upd = \$pdo->prepare('UPDATE blog_posts SET content = ?, updated_at = NOW() WHERE id = ?');
            \$upd->execute([\$newContent, \$row['id']]);
            Illuminate\Support\Facades\Artisan::call('cache:purge-public');
            @unlink(__FILE__);
        }
    }
}

echo json_encode(\$out);
PHP

call_runner() {
  local extra_data="${1:-}"
  if [[ -n "${extra_data}" ]]; then
    curl -sS --max-time 60 --config - -X POST -d "${extra_data}" "${URL}" <<EOF
header = "X-Runner-Token: ${TOKEN}"
EOF
  else
    curl -sS --max-time 60 --config - -X POST "${URL}" <<EOF
header = "X-Runner-Token: ${TOKEN}"
EOF
  fi
}

# Set UPLOADED=1 BEFORE upload so a partial upload is also cleaned up in trap
UPLOADED=1
log "LIFECYCLE: uploading ${RUNNER_NAME} to public_html/"
"${CURL_FTP[@]}" -T "${TMP_RUNNER}" "ftp://${FTP_HOST}/public_html/${RUNNER_NAME}"

URL="https://roznamcha.pk/${RUNNER_NAME}"
if [[ "${ACTION}" == "db-patch" ]]; then
  if $ROLLBACK; then
    log "LIFECYCLE: executing ${RUNNER_NAME} mode=rollback"
    call_runner "mode=rollback" | tee -a "${LOG_FILE}"
  else
    log "LIFECYCLE: executing ${RUNNER_NAME} mode=dry"
    call_runner "mode=dry" | tee -a "${LOG_FILE}"
    echo "" | tee -a "${LOG_FILE}"
    log "LIFECYCLE: executing ${RUNNER_NAME} mode=apply"
    call_runner "mode=apply" | tee -a "${LOG_FILE}"
  fi
else
  log "LIFECYCLE: executing ${RUNNER_NAME} action=${ACTION}"
  RUNNER_RESP="$(call_runner)"
  echo "${RUNNER_RESP}" | tee -a "${LOG_FILE}"
fi
echo "" | tee -a "${LOG_FILE}"

if [[ "${ACTION}" == "restart-ssr" ]]; then
  if ! echo "${RUNNER_RESP:-}" | grep -q '"started":true'; then
    log "SSR NOT RESTARTED: runner reported started!=true"
    exit 1
  fi
  if curl -sS --max-time 30 "https://roznamcha.pk/tools/electricity-bill-estimator" | grep -q 'id="calculator"'; then
    log "SSR CHECK PASS: id=\"calculator\" present in server HTML"
  else
    log "SSR CHECK FAIL: id=\"calculator\" missing in server HTML — SSR may be down!"
    if [[ -x "${ROOT_DIR}/scripts/check-ssr.sh" ]]; then
      "${ROOT_DIR}/scripts/check-ssr.sh" 2>&1 | tee -a "${LOG_FILE}" || true
    fi
    exit 1
  fi
fi
