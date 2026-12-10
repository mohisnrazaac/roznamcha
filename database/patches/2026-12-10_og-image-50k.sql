-- Patch: Clear missing OG image path for 50k salary budget article
-- Target: best-monthly-budget-50000-salary-pakistan-2026
-- Date: 2026-12-10

START TRANSACTION;

CREATE TABLE IF NOT EXISTS `_backup_20261210_og_image_50k` AS
SELECT id, slug, og_image_path, updated_at
FROM blog_posts
WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026';

SELECT id, slug, og_image_path, updated_at
FROM blog_posts
WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026';

UPDATE blog_posts
SET og_image_path = NULL,
    updated_at = updated_at
WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026';

SELECT id, slug, og_image_path, updated_at
FROM blog_posts
WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026';

COMMIT;
