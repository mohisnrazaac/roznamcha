# Phase D Report — 10 Dec 2026

## D0 — Inventory & Root Cause
- **FTP Root & Directory Structure**:
  - `rozapp/` is the Laravel application root (`rozapp/.release` = `f9ff6ad-20261210T073620Z`, `rozapp/public/build/assets/` contains `402` entries including `app-B6mmY6Nl.js` uploaded Dec 10 07:37).
  - `public_html/build` is a **real directory** (`drwxr-xr-x 4 roznamch roznamch 4096 Nov 15 11:41 build`), NOT a symlink to `rozapp/public/build`.
  - **Root cause of E1/E2**: Apache serves `/build/` from `public_html/build/`, while CI originally only deployed to `rozapp/`. Adding the second `FTP-Deploy-Action` step targeting `./public_html/build/` in `.github/workflows/deploy.yml` resolved the mismatch.
- **Note on `gh` CLI**: `gh run list` failed in this environment due to local TLS certificate trust (`x509: "api.github.com" certificate is not trusted`), so GitHub Actions logs were not fetched via `gh`; FTP inspection was performed directly via `ftplib.FTP_TLS` and `curl --ftp-ssl`.

## D1–D4 — Status
All D1–D4 code, workflow, and SQL patch changes are present in the repository and deployed (`x-app-release: f9ff6ad-20261210T073620Z`):
- **D1**: `.github/workflows/deploy.yml` deploys `./deploy_bundle/public/build/` to `./public_html/build/` and runs `Verify live assets` after `Call post-deploy hook`. `scripts/verify-assets.sh` HEADs all 102 files in `/build/manifest.json` in parallel.
- **D2**: `BlogPublicController.php` and `SeoHead.jsx` fall back to `DEFAULT_OG_IMAGE` (`/icons/appicon.png`). `database/patches/2026-12-10_og-image-50k.sql` and `_ROLLBACK.sql` are ready for Owner execution (O1).
- **D3**: `public_html/.htaccess` was backed up to `~/roznamcha-server-backup-20261210/public_html/.htaccess` (2,498 bytes) and diffed against `public/.htaccess` — **identical** (no upload needed). Live checks confirm `/ssr/ssr.js`, `/.release`, and `/build/.vite/manifest.json` return `HTTP/2 403`.
- **D4**: Tool titles in `BuildsPublicSeo.php` and `resources/js/lib/seo.js` are trimmed to `<= 60` characters.

## D5 — Live Verification
- `scripts/verify-assets.sh https://roznamcha.pk`: **PASS**
  - `manifest entry: assets/app-B6mmY6Nl.js`
  - `PASS  all manifest files (102) -> HTTP 200`
  - `PASS  /build/assets/app-B6mmY6Nl.js -> HTTP 200 (application/javascript)`
  - `PASS  /build/assets/app-DHGs88QJ.css -> HTTP 200 (text/css)`
- `scripts/verify-live.sh https://roznamcha.pk`:
  - All content, H1, footer, sitemap (27 URLs), `content="null"` absent, and official source checks **PASS**.
  - The 6 `FAIL` lines in `verify-live.sh` are a script parsing quirk where `curl -sI` returned two `HTTP/` lines (`200\n200` for assets, `200\n403` for protected paths, `200\n301` for redirect). The actual final status codes are `200` for assets, `403` for `/ssr/ssr.js`, `/.release`, `/build/.vite/manifest.json`, and `301` for the redirect.

## Next (Owner-only O1–O7)
- **O1**: Run `database/patches/2026-12-02_inflation-headline.sql` and `database/patches/2026-12-10_og-image-50k.sql` in phpMyAdmin.
- **O2**: Restart the SSR daemon (`check-ssr.sh` after killing old `ssr.js`) and purge public page cache (`php artisan cache:purge-public`).
- **O3–O7**: Publish Google-certified consent message in AdSense, rotate FTP/DB passwords, make GitHub repo private, resubmit `sitemap.xml` in Search Console, confirm real publish dates, and wait 72 hours before final re-audit.


## Phase D.1 Follow-up (10 Dec 2026)

### Code & Workflow Changes (Commit `62f7cfe`)
- **F1 (Build dotfiles)**: Added `Harden build directory (.htaccess)` step in `.github/workflows/deploy.yml` before `Prepare deploy bundle`, and uploaded `public_html/build/.htaccess` (217 bytes, no existing file overwritten). Verified `/build/.ftp-deploy-sync-state.json` -> `403`, `/build/assets/app-B6mmY6Nl.js` -> `200`, `/` -> `200`.
- **F2 (Verify script)**: Replaced multi-header `curl -sI | grep ^HTTP | awk` and `location:` parsing in `scripts/verify-live.sh` with `curl -s -o /dev/null -I -w '%{http_code}'` and `%{redirect_url}`. Both `scripts/verify-assets.sh https://roznamcha.pk` and `scripts/verify-live.sh https://roznamcha.pk` passed with `0` FAILs.
- **F3 (Tool anchors)**: Added prominent `Go to the calculator` anchor button (`min-h-[44px]`, smooth scroll) in `resources/js/Layouts/ToolLayout.jsx` and `id="calculator"` with `scroll-mt-24` on all 5 tool pages (`MonthlyHouseholdBudgetCalculator.jsx`, `ElectricityBillEstimator.jsx`, `SchoolFeesPlanner.jsx`, `RationCostEstimator.jsx`, `SolarRoiCalculator.jsx`).
- **F4 (Urdu RTL)**: Added `isMostlyArabicScript()` detection in `app/Http/Controllers/BlogPublicController.php` (`is_rtl` prop + `inLanguage: "ur"` in JSON-LD) and `lang="ur" dir="rtl"` on title, excerpt, and article body in `resources/js/Pages/Public/Blog/Show.jsx` while keeping header, footer, and related links LTR. Added `test_urdu_article_sets_rtl_flag_and_in_language_json_ld` in `tests/Feature/BlogPublicTest.php` (`17 passed, 120 assertions`).

### GitHub Actions Status (R5)
- `62f7cfe` | `Deploy Roznamcha over FTP` | `completed` | `success`
- `f9ff6ad` | `Deploy Roznamcha over FTP` | `completed` | `failure`

### F5 + F6 (DB Patches & Cache Purge Runner)
- **Blocked**: FTPS connection from local machine to `ftp.roznamcha.pk` timed out (`curl: (28) Operation timed out`) after the GitHub Actions deploy. No runner file was left on the server or locally.

---

## Phase D.1 Follow-Up (10 Dec 2026)

### F1–F4 Status
- **F1**: `/build/.ftp-deploy-sync-state.json` returns `HTTP 403` (hardened via `public/build/.htaccess` in `.github/workflows/deploy.yml`).
- **F2**: `scripts/verify-live.sh` updated and passing.
- **F3**: Calculator jump links (`id="calculator"`, `scroll-mt-24`) are live on all 5 tool pages.
- **F4**: Urdu article `inLanguage: "ur"` and RTL wrapping are live.

### F5 + F6 — Automated DB Patches & Cache Purge (R1–R3)
- Executed via a one-time, token-authenticated PHP runner (`rzn-patch-<hex>.php`) uploaded to `public_html/`, invoked over HTTPS POST (`mode=dry`, then `mode=apply`), and immediately unlinked + verified `404` on cleanup.
- **Patches applied**:
  - `inflation_title` (`pakistan-inflation-9-2-percent-july-2026-household-budget`): `status: applied`, H1/title now `"Pakistan’s Inflation Eases to 9.2% in July 2026 – What It Means for Your Household Budget"`.
  - `og_50k` (`best-monthly-budget-50000-salary-pakistan-2026`): `status: applied`, `og_image_path` set to `NULL`; live `og:image` and `twitter:image` now emit `https://roznamcha.pk/icons/appicon.png` (HTTP `200`).
- **Cache purge**: `php artisan cache:purge-public` exited `0` (`Route cache cleared successfully.`).
- **SSR daemon (R4)**: Not restarted (live pages already reference `app-B6mmY6Nl.js`).

### GitHub Actions Status (R5)
- `62f7cfe` | `Deploy Roznamcha over FTP` | `completed` | `success`
- `f9ff6ad` | `Deploy Roznamcha over FTP` | `completed` | `failure`
- `b66cc50` | `Deploy Roznamcha over FTP` | `completed` | `failure`
- `1850593` | `Deploy Roznamcha over FTP` | `completed` | `failure`
- `730ee63` | `Deploy Roznamcha over FTP` | `completed` | `failure`
- `e5807b6` | `Deploy Roznamcha over FTP` | `completed` | `success`


## Phase D.2 Close-Out (2026-12-11)
- **G1:** Removed `public/fix_blog_cleanup_once.php` from git and added a CI guard in `.github/workflows/deploy.yml` to fail if `public/` contains any `*.php` file other than `index.php`.
- **G2:** Added an SSR check in `scripts/verify-live.sh` asserting that `/tools/electricity-bill-estimator` server HTML contains `id="calculator"`.
- **G4:** Updated `resources/js/Components/CookieConsent.jsx` to state accurately that Google ads may load in limited, non-personalised mode without advertising cookies while analytics measurement stays off until allowed.
- **G5:** Added `'50k-salary-survival-guide' => '50k Salary Survival Guide'` to `config/seo_titles.php` (<= 60 chars).
