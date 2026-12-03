-- 2026-12-02  Rollback for 2026-12-02_inflation-headline.sql

START TRANSACTION;

UPDATE blog_posts bp
JOIN blog_posts_bak_20261202 bak ON bp.id = bak.id
SET bp.title = bak.title,
    bp.updated_at = bp.updated_at;

SELECT id, slug, title
FROM blog_posts
WHERE slug = 'pakistan-inflation-9-2-percent-july-2026-household-budget';

COMMIT;
