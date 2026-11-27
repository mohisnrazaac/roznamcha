-- Rollback for 2026-11-19_fix-inflation-link.sql. Requires blog_posts_bak_20261119 from the patch.
START TRANSACTION;
UPDATE blog_posts p
JOIN blog_posts_bak_20261119 b ON b.id = p.id
SET p.content = b.content, p.updated_at = p.updated_at;
-- expect: 1 row affected
COMMIT;
-- When satisfied (e.g. after a week): DROP TABLE blog_posts_bak_20261119;
