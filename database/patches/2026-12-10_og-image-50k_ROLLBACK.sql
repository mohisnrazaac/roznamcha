-- Rollback: Restore OG image path for 50k salary budget article
-- Date: 2026-12-10

START TRANSACTION;

UPDATE blog_posts p
JOIN _backup_20261210_og_image_50k b ON b.id = p.id
SET p.og_image_path = b.og_image_path,
    p.updated_at = b.updated_at;

SELECT id, slug, og_image_path, updated_at
FROM blog_posts
WHERE slug = 'best-monthly-budget-50000-salary-pakistan-2026';

COMMIT;
