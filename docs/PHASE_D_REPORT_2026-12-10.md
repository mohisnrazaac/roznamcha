# Phase D Report — 10 Dec 2026

## D0 — Inventory & Root Cause (Read-Only)

### 1. GitHub Actions (`deploy.yml`) Recent Runs

| Run ID | Commit | Conclusion | Key Step Results |
|---|---|---|---|
| `45975481267` | `730ee63` | failure | `FTP deploy` -> success; `Call post-deploy hook` -> skipped; `Verify live deployment` -> failure |
| `45982429296` | `1850593` | failure | `FTP deploy` -> success; `Call post-deploy hook` -> skipped; `Verify live deployment` -> failure |
| `47042178044` | `b66cc50` | failure | `FTP deploy` -> success; **`Verify live assets` -> failure**; `Call post-deploy hook` -> skipped; `Verify live deployment` -> skipped |

Note: Job log downloads via GitHub REST API returned HTTP 403 (`Must have admin rights to Repository`), and `gh` CLI failed TLS verification in this environment.

### 2. Server Directory & Manifest Inventory

- **FTP root (`.`)**: `public_html/` (dir), `rozapp/` (dir), `www -> public_html` (symlink).
- **`public_html/build`**: **Directory** (`drwxr-xr-x`, Nov 15 11:41), NOT a symlink to `rozapp/public/build`.
- **`rozapp/`**: Contains `.ftp-deploy-sync-state.json` (`1,810,364` bytes, Dec 3 05:27) and `.release` (`25` bytes, Dec 3 05:25), confirming CI deploys to `rozapp/`.
- **`rozapp/public/build/manifest.json`**: `35,499` bytes; entry `resources/js/app.jsx` -> `assets/app-DZmGmK6B.js`, CSS -> `assets/app-DHGs88QJ.css`.
- **`public_html/.release`**: `25` bytes (Nov 18 15:15).
- **`public_html/ssr/`**: Directory (Nov 14 05:25).

### 3. Root Cause (Case B)

**`public_html/build` is a separate directory not fed by CI.**
- **PHP** boots from `rozapp/` and reads `rozapp/public/build/manifest.json` (updated by CI on Dec 3, referencing `assets/app-DZmGmK6B.js`).
- **Apache** serves `/build/` from `public_html/build/` (last updated Nov 15/18, which does not contain `app-DZmGmK6B.js`), causing `404 (text/html)` on every page's entry JS.
- Additionally, `Verify live assets` ran *before* `Call post-deploy hook` in `.github/workflows/deploy.yml`, so its failure skipped the post-deploy hook.
