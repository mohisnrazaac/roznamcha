<?php

namespace Tests\Unit;

use App\Models\BlogPost;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

class BlogPostOgImageUrlTest extends TestCase
{
    public function test_og_image_url_returns_null_when_file_is_missing(): void
    {
        Storage::fake('public');

        $post = new BlogPost([
            'og_image_path' => 'blog/og-images/missing-image.png',
        ]);

        $this->assertNull($post->og_image_url);
    }

    public function test_og_image_url_returns_url_when_file_exists(): void
    {
        Storage::fake('public');
        Storage::disk('public')->put('blog/og-images/existing.png', 'fake-image-content');

        $post = new BlogPost([
            'og_image_path' => 'blog/og-images/existing.png',
        ]);

        $this->assertSame(
            Storage::disk('public')->url('blog/og-images/existing.png'),
            $post->og_image_url
        );
    }
}
