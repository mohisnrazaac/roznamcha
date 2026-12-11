#!/usr/bin/env bash
# verify-live.sh — outside-in check of the AdSense findings. Usage: verify-live.sh [base-url]
BASE="${1:-https://roznamcha.pk}"
UA="Mozilla/5.0 (compatible; roznamcha-verify)"
FAIL=0

get()    { curl -sL -A "$UA" -H 'Cache-Control: no-cache' "$BASE$1?_v=$RANDOM$RANDOM"; }
absent() { if get "$1" | grep -qiE -- "$2"; then echo "FAIL  $3  [$1]"; FAIL=1; else echo "PASS  $3  [$1]"; fi; }
present(){ if get "$1" | grep -qiE -- "$2"; then echo "PASS  $3  [$1]"; else echo "FAIL  $3  [$1]"; FAIL=1; fi; }
count_eq(){ n=$(get "$1" | grep -oiE -- "$2" | wc -l | tr -d ' '); if [ "$n" = "$3" ]; then echo "PASS  $4 ($n)  [$1]"; else echo "FAIL  $4 (got $n, want $3)  [$1]"; FAIL=1; fi; }

echo "== release / cache =="
curl -sI -A "$UA" "$BASE/about" | grep -iE '^(x-app-release|cache-control|age|cf-cache-status|x-.*cache)' || echo "INFO  no cache/release headers found"
curl -sI -A "$UA" "$BASE/about" | grep -qi '^x-app-release' && echo "PASS  release marker present" || { echo "FAIL  no X-App-Release header"; FAIL=1; }
entry_js=$(get / | grep -oE '/build/assets/app-[A-Za-z0-9_.-]+\.js' | head -1)
if [ -n "$entry_js" ]; then
  eh=$(curl -sI -L -A "$UA" "$BASE$entry_js?_v=$RANDOM")
  ec=$(echo "$eh" | grep -i '^HTTP/' | tail -1 | awk '{print $2}' | tr -d '\r')
  et=$(echo "$eh" | grep -i '^content-type:' | tail -1 | cut -d: -f2- | tr -d '\r' | xargs)
  if [ "$ec" = "200" ] && ! echo "$et" | grep -qi 'text/html'; then
    echo "PASS  Entry JS returns 200 and is not HTML ($entry_js)"
  else
    echo "FAIL  Entry JS $entry_js returned HTTP $ec ($et)"; FAIL=1
  fi
else
  echo "FAIL  Entry JS not found in / HTML"; FAIL=1
fi
t1=$(curl -s -A "$UA" "$BASE/about?_v=$RANDOM" | grep -o 'name="csrf-token" content="[^"]*"')
t2=$(curl -s -A "$UA" "$BASE/about?_v=$RANDOM" | grep -o 'name="csrf-token" content="[^"]*"')
if [ "$t1" = "$t2" ] && [ -n "$t1" ]; then echo "FAIL  csrf token identical across fresh visitors (cached HTML)"; FAIL=1; else echo "PASS  csrf token not shared"; fi

echo "== F3 broken trust links =="
for p in /about /contact /tools/electricity-bill-estimator /tools/monthly-household-budget-calculator /blog/ghar-ka-monthly-budget; do
  absent "$p" 'href=["'\''"]?public\.(editorial-policy|methodology)|>public\.(editorial-policy|methodology)<' "no route-name links"
done

echo "== F4 placeholders / empty states =="
absent /tools/electricity-bill-estimator 'Static placeholder|PKR 0|slab_rates table' "electricity placeholders"
absent /tools/monthly-household-budget-calculator 'Savings Rate: %|Rs 0' "budget empty state"
absent /blog/ghar-ka-monthly-budget '#electrity|\*\*Bill\*\*' "stray widget text"

echo "== F6 hidden / duplicate blocks =="
for p in /tools/electricity-bill-estimator /tools/monthly-household-budget-calculator /tools/ration-cost-estimator /features /disclaimer; do
  count_eq "$p" '<h1[ >]' 1 "exactly one H1"
done

echo "== F1/F2 duplicates =="
SLUGS="pakistan-cost-of-living-and-grocery-price-index-september-2026-economic-report pakistan-cost-of-living-and-grocery-price-index-week-38-september-2026-report weekly-pakistan-cost-of-living-and-grocery-price-index-march-2026-market-analysis wheat-flour-atta-subsidies-vs-open-market-rates-managing-kitchen-grocery-inflation-2026"
seen=""; dup=0
for s in $SLUGS; do
  out=$(curl -sL -A "$UA" -w '\n__URL__%{url_effective}' "$BASE/blog/$s?_v=$RANDOM")
  final=${out##*__URL__}
  if echo "$out" | grep -q 'early morning mist'; then
    case " $seen " in *" $final "*) ;; *) seen="$seen $final"; dup=$((dup+1));; esac
  fi
done
[ "$dup" -le 1 ] && echo "PASS  wheat essay appears on $dup distinct URL(s)" || { echo "FAIL  wheat essay on $dup distinct URLs"; FAIL=1; }

echo "== F7 injected / off-topic =="
absent /blog/ghar-ka-monthly-budget 'sarkaritayari\.pk' "no promo paragraph"
absent /tools/electricity-bill-estimator 'sarkaritayari\.pk' "no promo box"
absent /blog/pakistan-cost-of-living-and-grocery-price-index-week-38-september-2026-report 'stronger shared baseline' "no boilerplate block"

echo "== F9/F11 policy pages =="
present /privacy-policy 'last updated' "privacy last-updated date"
present /privacy-policy 'policies\.google\.com/technologies/partner-sites' "Google partner-sites link"
present /privacy-policy 'aboutads\.info' "aboutads opt-out link"
get /cookie-policy | grep -oE '<link rel="canonical" href="[^"]*"' | grep -q 'cookie-policy' && echo "PASS  cookie-policy canonical is itself" || { echo "FAIL  cookie-policy canonical wrong"; FAIL=1; }

echo "== F12/F16 sitemap =="
sm=$(get /sitemap.xml)
echo "$sm" | grep -q 'category/news' && { echo "FAIL  empty News category in sitemap"; FAIL=1; } || echo "PASS  no News category"
top=$(echo "$sm" | grep -o '<lastmod>[^<]*' | sort | uniq -c | sort -rn | head -1 | awk '{print $1}')
[ "${top:-99}" -le 5 ] && echo "PASS  lastmod values vary" || { echo "FAIL  $top URLs share one lastmod"; FAIL=1; }

echo "== F13 ads off on non-content pages =="
for p in /features /templates /kharcha-map /ration-brain /survival-report; do absent "$p" '>Advertisement<' "no ad label"; done
absent /blog/ghar-ka-monthly-budget 'content="null"' "no null meta content"
absent / 'content="null"' "no null meta content on home"

echo "== Phase 1 unverifiable claims absent =="
TRUST_PAGES="/ /about /blog/ghar-ka-monthly-budget /blog/best-monthly-budget-50000-salary-pakistan-2026 /blog/pakistan-electricity-tariff-increases-and-household-budgeting-defense-2026 /tools/electricity-bill-estimator /tools/monthly-household-budget-calculator /tools/ration-cost-estimator /tools/school-fees-planner /tools/solar-net-metering-roi-calculator"
for p in $TRUST_PAGES; do
  absent "$p" 'certified financial' "no fake financial certification claim"
  absent "$p" 'Financial & Tariff Experts' "no unverified expert panel claim"
  absent "$p" 'hands-on testing' "no unverified testing claim"
done

echo "== Phase 2 retired, redirect, and sitemap checks =="
sm_count=$(echo "$sm" | grep -c '<loc>')
[ "$sm_count" -eq 27 ] && echo "PASS  sitemap URL count is 27" || { echo "FAIL  sitemap URL count is $sm_count (expected 27)"; FAIL=1; }
echo "$sm" | grep -q 'category/household-budgeting' && { echo "FAIL  thin household-budgeting category in sitemap"; FAIL=1; } || echo "PASS  no household-budgeting category in sitemap"
echo "$sm" | grep -q 'category/technology' && { echo "FAIL  thin technology category in sitemap"; FAIL=1; } || echo "PASS  no technology category in sitemap"

for redir in \
  "/blog/solar-battery-storage-economics-in-pakistan-lifepo4-vs-tubular-battery-roi-2026:solar-net-metering-regulations-in-pakistan-2026-payback-period-and-roi-breakdown" \
  "/blog/automobile-fuel-efficiency-and-cng-retrofitting-economics-in-pakistan-2026:fuel-price-deregulation-in-pakistan-transport-inflation-and-commuter-survival-guide" \
  "/blog/national-savings-schemes-behbood-vs-regular-income-certificates-real-returns-against-inflation-2026:gold-investment-vs-national-savings-certificates-protecting-wealth-against-pkr-devaluation-2026"; do
  src="${redir%%:*}"
  tgt="${redir##*:}"
  code=$(curl -s -o /dev/null -I -w '%{http_code}' -A "$UA" "$BASE$src?_v=$RANDOM")
  loc=$(curl -s -o /dev/null -I -w '%{redirect_url}' -A "$UA" "$BASE$src?_v=$RANDOM")
  if [ "$code" = "301" ] && echo "$loc" | grep -q "$tgt"; then
    echo "PASS  301 redirect [$src -> $tgt]"
  else
    echo "FAIL  redirect [$src got code $code, loc $loc, want 301 -> $tgt]"; FAIL=1
  fi
done

code_404=$(curl -s -o /dev/null -I -w '%{http_code}' -A "$UA" "$BASE/blog/inverter-ac-vs-non-inverter-power-consumption-practical-testing-for-pakistani-summer-loads?_v=$RANDOM")
[ "$code_404" = "404" ] && echo "PASS  inverter-ac article is 404" || { echo "FAIL  inverter-ac article returned $code_404 (expected 404)"; FAIL=1; }

salaried_404=$(curl -s -o /dev/null -I -w '%{http_code}' -A "$UA" "$BASE/blog/salaried-tax-slabs-fy-2025-26-and-income-tax-optimization-strategies-for-pakistani-professionals?_v=$RANDOM")
[ "$salaried_404" = "404" ] && echo "PASS  salaried tax article is 404" || { echo "FAIL  salaried tax article returned $salaried_404 (expected 404)"; FAIL=1; }

freelancer_404=$(curl -s -o /dev/null -I -w '%{http_code}' -A "$UA" "$BASE/blog/pakistani-freelancer-tax-slabs-pseb-registration-and-foreign-remittance-withholding-guide-2026?_v=$RANDOM")
[ "$freelancer_404" = "404" ] && echo "PASS  freelancer tax article is 404" || { echo "FAIL  freelancer tax article returned $freelancer_404 (expected 404)"; FAIL=1; }

present /blog/how-chatgpt-and-gemini-became-part-of-everyday-life-2026 'meta name="robots" content="noindex,follow"' "chatgpt article is noindex"
absent /blog/how-chatgpt-and-gemini-became-part-of-everyday-life-2026 '>Advertisement<' "chatgpt article has no ads"

for retired in solar-battery-storage automobile-fuel-efficiency inverter-ac national-savings-schemes-behbood salaried-tax-slabs-fy-2025-26 pakistani-freelancer-tax-slabs; do
  absent / "$retired" "homepage does not link to $retired"
  absent /blog "$retired" "blog index does not link to $retired"
done

# Phase 3: Single H1 across sitemap URLs, single footer on articles
echo "Verifying H1 and footer counts across sitemap URLs..."
sitemap_urls=$(curl -s -A "$UA" "$BASE/sitemap.xml" | grep -oE '<loc>[^<]+</loc>' | sed -e 's/<loc>//g' -e 's/<\/loc>//g')
for surl in $sitemap_urls; do
  path="${surl#$BASE}"
  [ -z "$path" ] && path="/"
  html=$(curl -sL -A "$UA" "$BASE$path?_v=$RANDOM")
  h1_count=$(echo "$html" | grep -oiE '<h1[ >]' | wc -l | tr -d ' ')
  if [ "$h1_count" -eq 1 ]; then
    echo "PASS  single H1 [$path]"
  else
    echo "FAIL  H1 count [$path has $h1_count H1s, expected 1]"; FAIL=1
  fi

  if echo "$path" | grep -qE '^/blog/[^/]+$' && [ "$path" != "/blog" ]; then
    footer_count=$(echo "$html" | grep -oiE '<footer[ >]' | wc -l | tr -d ' ')
    if [ "$footer_count" -eq 1 ]; then
      echo "PASS  single footer [$path]"
    else
      echo "FAIL  footer count [$path has $footer_count footers, expected 1]"; FAIL=1
    fi
  fi
done

# Phase 4: Verified sources and outbound links
echo "Verifying Phase 4 official sources and methodology links..."
absent /tools/electricity-bill-estimator '279(I)' "no unverified S.R.O. 279(I) on electricity estimator"
present /tools/electricity-bill-estimator 'https://nepra.org.pk' "electricity estimator has NEPRA official source link"
present /tools/solar-net-metering-roi-calculator 'https://nepra.org.pk' "solar calculator has NEPRA official source link"
present /tools/ration-cost-estimator 'https://www.pbs.gov.pk' "ration estimator has PBS official source link"
present /tools/monthly-household-budget-calculator 'https://www.pbs.gov.pk' "budget calculator has PBS official source link"
present /tools/school-fees-planner 'https://www.pbs.gov.pk' "school fees planner has PBS official source link"

# Phase B: Manifest & Protected Paths Verification
echo "== Phase B Manifest & Protected Paths =="
manifest_content=$(curl -sL -A "$UA" "$BASE/build/manifest.json?_v=$RANDOM")
manifest_size=${#manifest_content}
if [ "$manifest_size" -ge 1000 ]; then
  echo "PASS  /build/manifest.json is $manifest_size bytes (>= 1000)"
else
  echo "FAIL  /build/manifest.json is $manifest_size bytes (< 1000)"; FAIL=1
fi

node_verify=$(node -e "
  try {
    const m = JSON.parse(process.argv[1]);
    const entry = m['resources/js/app.jsx'];
    if (!entry || !entry.file) { console.log('FAIL:missing_entry'); process.exit(0); }
    const files = [entry.file, ...(entry.css || [])];
    console.log(files.join(','));
  } catch(e) {
    console.log('FAIL:invalid_json');
  }
" "$manifest_content")

if [[ "$node_verify" == FAIL* ]] || [ -z "$node_verify" ]; then
  echo "FAIL  manifest parsing failed: $node_verify"; FAIL=1
else
  IFS=',' read -ra ADDR <<< "$node_verify"
  for f in "${ADDR[@]}"; do
    code=$(curl -s -o /dev/null -I -w '%{http_code}' -A "$UA" "$BASE/build/$f?_v=$RANDOM")
    if [ "$code" = "200" ]; then
      echo "PASS  manifest asset /build/$f returns 200"
    else
      echo "FAIL  manifest asset /build/$f returns $code (expected 200)"; FAIL=1
    fi
  done
fi

for blocked in "/ssr/ssr.js" "/.release" "/build/.vite/manifest.json"; do
  b_code=$(curl -s -o /dev/null -I -w '%{http_code}' -A "$UA" "$BASE$blocked?_v=$RANDOM")
  if [ "$b_code" = "403" ]; then
    echo "PASS  $blocked is 403 Forbidden"
  else
    echo "FAIL  $blocked returned $b_code (expected 403)"; FAIL=1
  fi
done

# Methodology official links count
meth_html=$(curl -sL -A "$UA" "$BASE/methodology?_v=$RANDOM")
meth_official_count=0
for domain in nepra.org.pk pbs.gov.pk fbr.gov.pk sbp.org.pk finance.gov.pk savings.gov.pk ppib.gov.pk; do
  if echo "$meth_html" | grep -q "$domain"; then
    meth_official_count=$((meth_official_count + 1))
  fi
done
if [ "$meth_official_count" -ge 5 ]; then
  echo "PASS  /methodology has $meth_official_count official outbound links (>= 5)"
else
  echo "FAIL  /methodology has $meth_official_count official outbound links (expected >= 5)"; FAIL=1
fi

# SSR check: server HTML of tool page must contain id="calculator"
ssr_tool_html=$(curl -sL -A "$UA" "$BASE/tools/electricity-bill-estimator?_v=$RANDOM")
if echo "$ssr_tool_html" | grep -q 'id="calculator"'; then
  echo "PASS  /tools/electricity-bill-estimator server HTML contains id=\"calculator\""
else
  echo "FAIL  /tools/electricity-bill-estimator server HTML missing id=\"calculator\" (stale SSR?)"; FAIL=1
fi

echo; [ $FAIL -eq 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"; exit $FAIL
