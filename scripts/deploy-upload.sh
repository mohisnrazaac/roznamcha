#!/usr/bin/env bash
set -euo pipefail

# Reusable deployment upload helper.
# Usage: ./scripts/deploy-upload.sh <local_path> [<local_path>...] <remote_dir> [--delete]

DELETE_FLAG=false
ARGS=()
for arg in "$@"; do
  if [[ "$arg" == "--delete" ]]; then
    DELETE_FLAG=true
  else
    ARGS+=("$arg")
  fi
done

if [[ ${#ARGS[@]} -lt 2 ]]; then
  echo "Usage: $0 <local_path> [<local_path>...] <remote_dir> [--delete]" >&2
  exit 1
fi

LAST_IDX=$(( ${#ARGS[@]} - 1 ))
REMOTE_DIR="${ARGS[$LAST_IDX]%/}"
LOCAL_PATHS=("${ARGS[@]:0:$LAST_IDX}")

# Load .env safely without bash syntax issues on special characters
if [[ -f .env ]]; then
  while IFS= read -r -d '' line; do
    key="${line%%=*}"
    val="${line#*=}"
    export "$key=$val"
  done < <(node -e "
    const fs = require('fs');
    const dotenv = require('dotenv');
    const parsed = dotenv.parse(fs.readFileSync('.env'));
    for (const [k, v] of Object.entries(parsed)) {
      process.stdout.write(k + '=' + v + '\0');
    }
  ")
fi

HOST="${SSH_HOST:-${FTP_HOST:-${DEPLOY_FTP_HOST:-}}}"
USER="${SSH_USER:-${FTP_USER:-${DEPLOY_FTP_USER:-}}}"
PASS="${SSH_PASS:-${FTP_PASS:-${DEPLOY_FTP_PASS:-}}}"
CPANEL_HOST="${CPANEL_HOST:-s1296.sgp1.mysecurecloudhost.com:2083}"

if [[ -z "$HOST" || -z "$USER" ]]; then
  echo "Error: Missing deployment host/user in .env (FTP_HOST/FTP_USER or SSH_HOST/SSH_USER)." >&2
  exit 1
fi

upload_via_rsync_ssh() {
  local ssh_cmd="ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10"
  local rsync_opts=(-avz --relative)
  if [[ "$DELETE_FLAG" == true ]]; then
    rsync_opts+=(--delete)
  fi
  rsync "${rsync_opts[@]}" -e "$ssh_cmd" "${LOCAL_PATHS[@]}" "${USER}@${HOST}:${REMOTE_DIR}/"
}

upload_via_ftps() {
  local curl_common=(-sS -k --ssl-reqd --ftp-skip-pasv-ip --ftp-create-dirs --connect-timeout 15 --max-time 90 --retry 3 --retry-delay 2 --user "${USER}:${PASS}")
  for path in "${LOCAL_PATHS[@]}"; do
    if [[ -d "$path" ]]; then
      while IFS= read -r -d '' file; do
        local rel="${file#./}"
        curl "${curl_common[@]}" -T "$file" "ftp://${HOST}/${REMOTE_DIR}/${rel}"
      done < <(find "$path" -type f -print0)
    elif [[ -f "$path" ]]; then
      local rel="${path#./}"
      curl "${curl_common[@]}" -T "$path" "ftp://${HOST}/${REMOTE_DIR}/${rel}"
    else
      echo "Error: Local path not found: $path" >&2
      exit 1
    fi
  done
}

upload_via_cpanel_uapi() {
  if [[ -z "${CPANEL_API_TOKEN:-}" ]]; then
    echo "Error: CPANEL_API_TOKEN is not set in .env." >&2
    return 1
  fi
  for path in "${LOCAL_PATHS[@]}"; do
    if [[ -d "$path" ]]; then
      while IFS= read -r -d '' file; do
        local rel_dir
        rel_dir="$(dirname "${file#./}")"
        local target_dir="${REMOTE_DIR}/${rel_dir}"
        curl -sS -k -H "Authorization: cpanel ${USER}:${CPANEL_API_TOKEN}" \
          -F "dir=${target_dir}" \
          -F "file-1=@${file}" \
          "https://${CPANEL_HOST}/execute/Fileman/upload_files" >/dev/null
      done < <(find "$path" -type f -print0)
    elif [[ -f "$path" ]]; then
      local rel_dir
      rel_dir="$(dirname "${path#./}")"
      local target_dir="${REMOTE_DIR}/${rel_dir}"
      curl -sS -k -H "Authorization: cpanel ${USER}:${CPANEL_API_TOKEN}" \
        -F "dir=${target_dir}" \
        -F "file-1=@${path}" \
        "https://${CPANEL_HOST}/execute/Fileman/upload_files" >/dev/null
    fi
  done
}

# Transport fallback order:
# 1. rsync over SSH (if port 22 is reachable and batch-mode SSH auth works)
if nc -z -w 3 "$HOST" 22 2>/dev/null && ssh -o BatchMode=yes -o ConnectTimeout=5 "${USER}@${HOST}" "true" 2>/dev/null; then
  echo "Using transport: rsync over SSH (${HOST}:22)"
  upload_via_rsync_ssh
# 2. cPanel UAPI over HTTPS (if CPANEL_API_TOKEN is configured)
elif [[ -n "${CPANEL_API_TOKEN:-}" ]]; then
  echo "Using transport: cPanel UAPI (${CPANEL_HOST})"
  upload_via_cpanel_uapi
# 3. FTPS with --ftp-skip-pasv-ip
else
  echo "Using transport: FTPS --ftp-skip-pasv-ip (${HOST}:21)"
  upload_via_ftps
fi
