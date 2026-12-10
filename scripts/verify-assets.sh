#!/usr/bin/env bash
# verify-assets.sh — verify live HTML asset references and manifest entry.
# Usage: verify-assets.sh <base-url>
set -u

BASE="${1:-https://roznamcha.pk}"
BASE="${BASE%/}"
UA="Mozilla/5.0 (compatible; roznamcha-verify-assets)"
PAGES=("/" "/tools/electricity-bill-estimator" "/blog/ghar-ka-monthly-budget")

check_once() {
  local failed=0
  local offending=()

  # Fetch /build/manifest.json and extract resources/js/app.jsx entry.file
  local manifest_json
  manifest_json=$(curl -sL -A "$UA" -H 'Cache-Control: no-cache' "$BASE/build/manifest.json?_v=$RANDOM$RANDOM")
  local manifest_entry
  manifest_entry=$(echo "$manifest_json" | node -e "
    let d = '';
    process.stdin.on('data', c => d += c);
    process.stdin.on('end', () => {
      try {
        const m = JSON.parse(d);
        const e = m['resources/js/app.jsx'];
        console.log(e && e.file ? e.file : '');
      } catch {
        console.log('');
      }
    });
  ")

  if [ -z "$manifest_entry" ]; then
    echo "FAIL  /build/manifest.json missing resources/js/app.jsx entry"
    return 1
  fi
  echo "INFO  manifest entry: $manifest_entry"

  # HEAD every file listed in /build/manifest.json (parallel 10)
  local manifest_files
  manifest_files=$(echo "$manifest_json" | node -e "
    let d = '';
    process.stdin.on('data', c => d += c);
    process.stdin.on('end', () => {
      try {
        const m = JSON.parse(d);
        const s = new Set();
        for (const v of Object.values(m)) {
          if (v && v.file) s.add(v.file);
          if (v && Array.isArray(v.css)) v.css.forEach(c => s.add(c));
        }
        for (const f of s) console.log('/build/' + f);
      } catch {}
    });
  ")

  if [ -n "$manifest_files" ]; then
    local mf_fail=0
    local mf_results
    mf_results=$(echo "$manifest_files" | xargs -P 10 -I {} bash -c '
      BASE="$1"; UA="$2"; asset="$3"
      headers=$(curl -sI -L -A "$UA" -H "Cache-Control: no-cache" "$BASE$asset?_v=$RANDOM$RANDOM")
      code=$(echo "$headers" | grep -i "^HTTP/" | tail -1 | awk "{print \$2}" | tr -d "\r")
      ctype=$(echo "$headers" | grep -i "^content-type:" | tail -1 | cut -d: -f2- | tr -d "\r" | xargs)
      if [ "$code" != "200" ] || echo "$ctype" | grep -qi "text/html"; then
        echo "FAIL  $asset -> HTTP $code ($ctype) [manifest]"
      fi
    ' _ "$BASE" "$UA" "{}")
    if [ -n "$mf_results" ]; then
      echo "$mf_results"
      offending+=("manifest files failed (see above)")
      failed=1
    else
      echo "PASS  all manifest files ($(echo "$manifest_files" | wc -l | xargs)) -> HTTP 200"
    fi
  fi

  for p in "${PAGES[@]}"; do
    local html
    html=$(curl -sL -A "$UA" -H 'Cache-Control: no-cache' "$BASE$p?_v=$RANDOM$RANDOM")

    # Extract /build/assets/*.js and *.css from link/script tags
    local assets
    assets=$(echo "$html" | grep -oE '/build/assets/[A-Za-z0-9_.-]+\.(js|css)' | sort -u)

    if [ -z "$assets" ]; then
      echo "FAIL  no /build/assets/*.js|css found in $p"
      offending+=("$BASE$p (no assets)")
      failed=1
      continue
    fi

    # Check that entry JS in HTML equals manifest_entry
    local expected_entry="/build/$manifest_entry"
    if ! echo "$assets" | grep -qxF "$expected_entry"; then
      echo "FAIL  $p does not reference manifest entry $expected_entry"
      offending+=("$BASE$p (missing $expected_entry)")
      failed=1
    fi

    while IFS= read -r asset; do
      [ -z "$asset" ] && continue
      local headers code ctype
      headers=$(curl -sI -L -A "$UA" -H 'Cache-Control: no-cache' "$BASE$asset?_v=$RANDOM$RANDOM")
      code=$(echo "$headers" | grep -i '^HTTP/' | tail -1 | awk '{print $2}' | tr -d '\r')
      ctype=$(echo "$headers" | grep -i '^content-type:' | tail -1 | cut -d: -f2- | tr -d '\r' | xargs)

      if [ "$code" != "200" ] || echo "$ctype" | grep -qi 'text/html'; then
        echo "FAIL  $asset -> HTTP $code ($ctype) [referenced on $p]"
        offending+=("$BASE$asset (HTTP $code, $ctype)")
        failed=1
      else
        echo "PASS  $asset -> HTTP $code ($ctype)"
      fi
    done <<< "$assets"
  done

  if [ $failed -ne 0 ]; then
    echo "Offending URLs:"
    printf '  - %s\n' "${offending[@]}"
    return 1
  fi
  return 0
}

for attempt in 1 2 3; do
  echo "== verify-assets attempt $attempt/3 =="
  if check_once; then
    echo "PASS  all live assets verified"
    exit 0
  fi
  if [ "$attempt" -lt 3 ]; then
    echo "Retrying in 10s..."
    sleep 10
  fi
done

echo "FAIL  asset verification failed after 3 attempts"
exit 1
