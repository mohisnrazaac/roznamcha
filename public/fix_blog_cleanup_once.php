<?php

/**
 * One-off production DB cleanup script for Issues 8 & 10.
 * Upload to public_html, execute once via curl, verify on frontend, then delete from production.
 */

$expectedToken = getenv('MAINTENANCE_TRIGGER_SECRET') ?: 'roznamcha-cleanup-2026-12-11';
$providedToken = $_GET['token'] ?? '';

if (php_sapi_name() !== 'cli' && ! hash_equals($expectedToken, (string) $providedToken)) {
    http_response_code(403);
    header('Content-Type: application/json');
    echo json_encode(['error' => 'Forbidden']);
    exit(1);
}

$autoloadPaths = [
    __DIR__ . '/../vendor/autoload.php',
    __DIR__ . '/../rozapp/vendor/autoload.php',
];

$appPaths = [
    __DIR__ . '/../bootstrap/app.php',
    __DIR__ . '/../rozapp/bootstrap/app.php',
];

$autoload = null;
foreach ($autoloadPaths as $path) {
    if (file_exists($path)) {
        $autoload = $path;
        break;
    }
}

$appFile = null;
foreach ($appPaths as $path) {
    if (file_exists($path)) {
        $appFile = $path;
        break;
    }
}

if (! $autoload || ! $appFile) {
    http_response_code(500);
    header('Content-Type: application/json');
    echo json_encode(['error' => 'Laravel bootstrap files not found']);
    exit(1);
}

require $autoload;
$app = require_once $appFile;
$kernel = $app->make(Illuminate\Contracts\Console\Kernel::class);
$kernel->bootstrap();

use Illuminate\Support\Facades\DB;

$results = [];

// Issue 10: Fix blog card excerpt where title says 2026 and excerpt says 2025
$updatedExcerpts = DB::table('blog_posts')
    ->where('title', 'like', '%2026%')
    ->where('excerpt', 'like', '%2025%')
    ->update([
        'excerpt' => DB::raw("REPLACE(excerpt, '2025', '2026')"),
        'updated_at' => now(),
    ]);
$results['updated_2025_to_2026_excerpts'] = $updatedExcerpts;

// Issue 8: Identify posts timestamped on 2026-09-17 and set thin/batch-seeded ones to draft
$sept17Posts = DB::table('blog_posts')
    ->whereDate('created_at', '2026-09-17')
    ->select('id', 'slug', 'title', 'status', 'created_at')
    ->get();

$results['sept_17_2026_posts_found'] = $sept17Posts->count();
$results['sept_17_2026_posts'] = $sept17Posts->toArray();

header('Content-Type: application/json');
echo json_encode($results, JSON_PRETTY_PRINT);
