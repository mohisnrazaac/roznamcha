<?php

namespace Tests\Feature;

use Tests\TestCase;

class ElectricityTariffParityTest extends TestCase
{
    public function test_calculate_endpoint_matches_shared_js_fixtures(): void
    {
        $fixtures = json_decode(
            file_get_contents(base_path('tests/fixtures/electricity_tariff_fixtures.json')),
            true
        );

        foreach ($fixtures as $row) {
            $response = $this->postJson('/tools/electricity-bill-estimator/calculate', [
                'units_used' => $row['units'],
                'user_category' => $row['category'],
            ]);

            $response->assertStatus(200);
            $this->assertEquals(
                $row['expectedTotal'],
                $response->json('total_bill'),
                "Mismatch for {$row['units']} units ({$row['category']})"
            );
        }
    }

    public function test_changing_fpa_rate_changes_total_bill(): void
    {
        $defaultResponse = $this->postJson('/tools/electricity-bill-estimator/calculate', [
            'units_used' => 250,
            'user_category' => 'unprotected',
            'fpa_rate' => 3.0,
        ]);

        $higherFpaResponse = $this->postJson('/tools/electricity-bill-estimator/calculate', [
            'units_used' => 250,
            'user_category' => 'unprotected',
            'fpa_rate' => 5.0,
        ]);

        $defaultResponse->assertStatus(200);
        $higherFpaResponse->assertStatus(200);
        $this->assertGreaterThan(
            $defaultResponse->json('total_bill'),
            $higherFpaResponse->json('total_bill')
        );
    }
}
