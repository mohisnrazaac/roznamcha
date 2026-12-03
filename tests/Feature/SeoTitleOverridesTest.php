<?php

namespace Tests\Feature;

use App\Http\Controllers\BlogPublicController;
use App\Models\BlogPost;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class SeoTitleOverridesTest extends TestCase
{
    use RefreshDatabase;

    public function test_seo_title_overrides_are_short_and_have_no_dangling_connectors(): void
    {
        $overrides = config('seo_titles.overrides', []);
        $this->assertNotEmpty($overrides);

        $danglingConnectors = ['on', 'in', '&', 'and', 'to', 'of', 'for', 'the', 'vs', 'how', 'with'];

        foreach ($overrides as $prefix => $title) {
            $this->assertLessThanOrEqual(48, Str::length($title), "Override for [{$prefix}] exceeds 48 chars: {$title}");
            $this->assertDoesNotMatchRegularExpression('/[:\-,]$/u', trim($title), "Override for [{$prefix}] ends with punctuation: {$title}");

            $words = preg_split('/\s+/u', trim($title));
            $lastWord = Str::lower((string) end($words));
            $this->assertNotContains($lastWord, $danglingConnectors, "Override for [{$prefix}] ends with connector [{$lastWord}]: {$title}");
        }
    }

    public function test_each_override_prefix_matches_exactly_one_post_and_resolves_cleanly(): void
    {
        $overrides = config('seo_titles.overrides', []);
        $slugs = [
            'pakistan-inflation-9-2-percent-july-2026-household-budget',
            'solar-net-metering-regulations-in-pakistan-2026-payback-period-and-roi-breakdown',
            'pakistan-electricity-tariff-increases-and-household-budgeting-defense-2026',
            'best-monthly-budget-50000-salary-pakistan-2026',
            'how-to-use-digital-roznamcha-for-business-and-personal-finance-2025',
            'pakistani-family-monthly-expense-control-guide-2026',
            'ghar-ka-monthly-budget',
        ];

        $posts = collect($slugs)->map(fn (string $slug) => BlogPost::factory()->published()->create([
            'slug' => $slug,
            'title' => 'Longer Original Title That Would Otherwise Truncate Badly In Search Results',
        ]));

        $controller = new class (app(\App\Seo\SeoPageUrlGenerator::class)) extends BlogPublicController {
            public function resolveForTest(BlogPost $post, string $headline): string
            {
                return $this->resolvedSeoTitle($post, $headline);
            }
        };

        foreach ($overrides as $prefix => $expected) {
            $matches = $posts->filter(fn (BlogPost $p) => Str::startsWith($p->slug, $prefix));
            $this->assertCount(1, $matches, "Prefix [{$prefix}] must match exactly 1 post, matched {$matches->count()}");

            $post = $matches->first();
            $this->assertSame($expected, $controller->resolveForTest($post, $post->title));
        }
    }

    public function test_electricity_estimator_page_title_is_shortened(): void
    {
        $response = $this->get('/tools/electricity-bill-estimator');
        $response->assertOk();
        $response->assertSee('Electricity Bill Calculator Pakistan 2026 | Roznamcha', false);
    }
}
