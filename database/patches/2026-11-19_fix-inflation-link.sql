-- 2026-11-19  Fix malformed internal link in ONE article (human-run on production).
-- Bad:  https://roznamcha.pk/features/features/features/monthly-expense-tracker-pakistan  (404)
-- Good: https://roznamcha.pk/features/monthly-expense-tracker-pakistan
-- Source of the bug: database/patches/2026-11-18_article-sources.sql (inflation article block).
-- Rollback: 2026-11-19_fix-inflation-link_ROLLBACK.sql (restores from the backup table created below).
-- updated_at is deliberately left unchanged so no "Updated" date is bumped by a link fix.

START TRANSACTION;

DROP TABLE IF EXISTS blog_posts_bak_20261119;
CREATE TABLE blog_posts_bak_20261119 AS
  SELECT id, slug, content FROM blog_posts
  WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

-- BEFORE: expect bad_link_count = 1 (or more) and exactly 1 row
SELECT id, slug,
  (LENGTH(content) - LENGTH(REPLACE(content, 'https://roznamcha.pk/features/features/features/monthly-expense-tracker-pakistan', '')))
    / LENGTH('https://roznamcha.pk/features/features/features/monthly-expense-tracker-pakistan') AS bad_link_count
FROM blog_posts WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

UPDATE blog_posts
SET content = REPLACE(content,
      'https://roznamcha.pk/features/features/features/monthly-expense-tracker-pakistan',
      'https://roznamcha.pk/features/monthly-expense-tracker-pakistan'),
    updated_at = updated_at
WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';
-- expect: 1 row affected

-- AFTER: expect bad_link_count = 0
SELECT id, slug,
  (LENGTH(content) - LENGTH(REPLACE(content, 'features/features/', ''))) / LENGTH('features/features/') AS bad_link_count
FROM blog_posts WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

-- If both checks are as expected: COMMIT;  otherwise: ROLLBACK;
COMMIT;

-- OPTIONAL (separate step, only after running the SELECT and noting the old value):
-- The 50k-salary article points at a missing image file. Null the path so no broken image/og:image is emitted:
--   SELECT id, slug, og_image_path FROM blog_posts WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026';
--   UPDATE blog_posts SET og_image_path = NULL, updated_at = updated_at
--     WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026' AND og_image_path LIKE '%5x1ji3eDcXRFRykvKQkdndzoBiuLqhFHs8YwRtqL.png';
--   (restore later with the value you noted, or upload the PNG to storage/app/public/blog/og-images/)
