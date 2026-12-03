-- 2026-12-02  Fix wrong-direction inflation headline (human-run on production).
-- Rollback: 2026-12-02_inflation-headline_ROLLBACK.sql (restores from blog_posts_bak_20261202).
-- updated_at is deliberately left unchanged.

START TRANSACTION;

DROP TABLE IF EXISTS blog_posts_bak_20261202;
CREATE TABLE blog_posts_bak_20261202 AS
  SELECT id, slug, title FROM blog_posts
  WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

-- BEFORE: expect exactly 1 row
SELECT id, slug, title
FROM blog_posts
WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

UPDATE blog_posts
SET title = 'Pakistan’s Inflation Eases to 9.2% in July 2026 – What It Means for Your Household Budget',
    updated_at = updated_at
WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';
-- expect: 1 row affected

-- AFTER: verify new title
SELECT id, slug, title
FROM blog_posts
WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

-- If both checks are as expected: COMMIT;  otherwise: ROLLBACK;
COMMIT;
