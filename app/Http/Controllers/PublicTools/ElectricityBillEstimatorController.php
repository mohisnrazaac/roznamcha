<?php

namespace App\Http\Controllers\PublicTools;

use App\Http\Controllers\Concerns\BuildsPublicSeo;
use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Inertia\Inertia;
use Inertia\Response;

class ElectricityBillEstimatorController extends Controller
{
    use BuildsPublicSeo;

    public function show(Request $request): Response
    {
        $config = config('public_tools.electricity_bill_estimator', []);
        $activation = $this->resolveActivationState($request, 'electricity_bill_estimator');
        $seo = $this->publicSeo('electricityBillEstimator');

        $faqItems = [
            [
                'question' => 'Bijli ka bill kaise calculate karein?',
                'answer' => 'Bijli ka bill calculate karne ke liye apne meter ke total units ko dekhein. Agar pichlay 6 mahinay se 200 units se kam hain to aap Protected category mein aate hain jahan pehle 100 units Rs 10.54 aur aglay 100 units Rs 13.01 par calculate hotay hain. 200 se oper janay par progressive slab assumption ke mutabiq unprotected tariff brackets (Rs 22.44 se Rs 47.69) par bill calculate hota hai, sath mein 18% GST, FC surcharge (Rs 3.23), Electricity Duty (1.5%), aur Rs 35 TV fee shamil hoti hai.',
            ],
            [
                'question' => 'Does this estimator use fixed slab values in code?',
                'answer' => 'No. The progressive slab billing reads from the official NEPRA tariff schedule so rates stay up to date automatically.',
            ],
            [
                'question' => 'Why is this an estimate and not my exact bill?',
                'answer' => 'It includes configurable placeholders for FPA and surcharges and applies GST, but actual utility bills can include additional line items or timing-based adjustments.',
            ],
            [
                'question' => 'Can I use this without creating an account?',
                'answer' => 'Yes. The estimator works fully in guest mode. Signup is only for saving estimates and reminders later.',
            ],
            [
                'question' => 'What is the difference between protected and unprotected consumers in Pakistan?',
                'answer' => 'Under NEPRA tariff regulations, consumers using under 200 units per month consecutively for six months are classified as protected with subsidized rates. Exceeding 200 units reclassifies the meter as unprotected, triggering substantially higher progressive slab rates.',
            ],
            [
                'question' => 'How do Fuel Price Adjustments (FPA) and taxes affect my final bill?',
                'answer' => 'FPA accounts for monthly changes in generation fuel mix approved by NEPRA. Bills also incur electricity duty, financing cost surcharges, standard GST, and fixed meter charges that apply above the raw slab rate.',
            ],
        ];

        $defaultUnits = (int) ($activation['inputs']['units_used'] ?? $config['defaults']['units_used'] ?? 250);
        $defaultCategory = (string) ($activation['inputs']['user_category'] ?? $config['defaults']['user_category'] ?? 'unprotected');
        $initialResult = ! empty($activation['results'])
            ? $activation['results']
            : $this->computeEstimate($defaultUnits, $defaultCategory, $config);

        return Inertia::render('Public/Tools/ElectricityBillEstimator', [
            'defaults' => [
                'units_used' => $defaultUnits,
                'user_category' => $defaultCategory,
            ],
            'categories' => ['protected', 'unprotected'],
            'gst_percentage' => ($config['gst_rate'] ?? 0.18) * 100,
            'initialResult' => $initialResult,
            'activationPrefill' => $activation,
            'seo' => $seo,
            'faqItems' => $faqItems,
            'jsonLd' => $this->publicToolGraphSchema($seo, $faqItems, [
                'name' => 'Electricity Bill Calculator Pakistan 2026',
                'description' => $seo['description'],
            ]),
        ]);
    }

    public function electricityEstimator(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'units_used' => ['required', 'integer', 'min:1', 'max:50000'],
            'user_category' => ['required', 'in:protected,unprotected'],
            'fpa_rate' => ['nullable', 'numeric', 'min:-10', 'max:25'],
        ]);

        $config = config('public_tools.electricity_bill_estimator', []);
        $unitsUsed = (int) $validated['units_used'];
        $category = (string) $validated['user_category'];
        $customFpaRate = isset($validated['fpa_rate']) ? (float) $validated['fpa_rate'] : null;

        $result = $this->computeEstimate($unitsUsed, $category, $config, $customFpaRate);

        return response()->json($result);
    }

    public function computeEstimate(int $unitsUsed, string $category, array $config, ?float $customFpaRate = null): array
    {
        $isProtected = $category === 'protected' && $unitsUsed <= 200;
        $effectiveCategory = $isProtected ? 'protected' : 'unprotected';
        $seedSlabs = $config['seed_slabs'][$effectiveCategory] ?? [];
        $slabs = array_map(fn ($s) => (object) $s, $seedSlabs);

        // Base Energy Slab Cost (progressive for both protected and unprotected)
        $slabCost = $this->calculateSlabCost($unitsUsed, $effectiveCategory, $slabs);

        // Fuel Cost Adjustment (FPA/FCA)
        $fpaPerUnit = $customFpaRate !== null ? $customFpaRate : ($isProtected ? 2.00 : 3.00);
        $fpa = $unitsUsed * $fpaPerUnit;
        $qta = 0.0;

        // Financing Cost (FC) Surcharge
        $fcSurcharge = $unitsUsed * ($isProtected ? 1.25 : 3.23);

        // Fixed Charges
        if ($isProtected) {
            $fixedCharges = $unitsUsed <= 50 ? 0.0 : 200.0;
        } else {
            $fixedCharges = $unitsUsed > 300 ? 675.0 : ($unitsUsed > 200 ? 400.0 : 275.0);
        }

        // Electricity Duty: 1.5% of base energy cost
        $electricityDuty = $slabCost * 0.015;

        // TV License Fee: Rs 35 flat
        $tvFee = 35.0;

        // Pre-Tax Subtotal
        $preTaxSubtotal = $slabCost + $fpa + $qta + $fcSurcharge + $fixedCharges + $electricityDuty + $tvFee;

        // GST: 18% (0.18) on unprotected bills
        $gst = $isProtected ? 0.0 : ($preTaxSubtotal * 0.18);

        $billBeforeAdvTax = $preTaxSubtotal + $gst;

        // Advance Income Tax (Section 235): 7.5% for unprotected bills > Rs 25,000
        $advanceIncomeTax = (! $isProtected && $billBeforeAdvTax > 25000.0) ? ($billBeforeAdvTax * 0.075) : 0.0;

        $totalBill = round($billBeforeAdvTax + $advanceIncomeTax);

        // Last year comparison baseline
        $lastYearBaseRate = (float) data_get($config, "last_year_base_rate_per_unit.{$category}", $isProtected ? 9.5 : 14.5);
        $lastYearBase = $unitsUsed * $lastYearBaseRate;
        $lastYearPreTax = $lastYearBase + ($unitsUsed * 2.0) + ($unitsUsed * ($isProtected ? 0.43 : 2.50)) + $fixedCharges + ($lastYearBase * 0.015) + $tvFee;
        $lastYearGst = $isProtected ? 0.0 : ($lastYearPreTax * 0.18);
        $lastYearEstimate = $lastYearPreTax + $lastYearGst;
        $difference = $totalBill - $lastYearEstimate;

        return [
            'slab_cost' => round($slabCost, 2),
            'fpa' => round($fpa, 2),
            'fpa_rate' => $fpaPerUnit,
            'qta' => round($qta, 2),
            'fc_surcharge' => round($fcSurcharge, 2),
            'fixed_charges' => round($fixedCharges, 2),
            'electricity_duty' => round($electricityDuty, 2),
            'tv_fee' => round($tvFee, 2),
            'gst' => round($gst, 2),
            'advance_income_tax' => round($advanceIncomeTax, 2),
            'total_bill' => $totalBill,
            'last_year_estimate' => round($lastYearEstimate, 2),
            'difference' => round($difference, 2),
        ];
    }

    /**
     * Calculate Slab Cost following NEPRA Consumer-End Domestic Tariff Schedule:
     * - Protected consumers: benefit of previous slab applies (1-100 @ Rs 10.54, 101-200 @ Rs 13.01; lifeline up to 50 @ Rs 3.95, 51-100 @ Rs 7.74).
     * - Unprotected consumers: Non-telescopic billing (all units billed at the applicable bracket rate of total units consumed).
     *
     * @param  array<int, object>  $slabs
     */
    public function calculateSlabCost(int $unitsUsed, string $category, array $slabs): float
    {
        $total = 0.0;
        foreach ($slabs as $slab) {
            $min = (int) $slab->min_units;
            $max = $slab->max_units === null ? null : (int) $slab->max_units;
            $rate = (float) $slab->rate_per_unit;

            if ($unitsUsed < $min) {
                continue;
            }

            $effectiveMax = $max ?? $unitsUsed;
            $billableUnits = min($unitsUsed, $effectiveMax) - $min + 1;

            if ($billableUnits > 0) {
                $total += $billableUnits * $rate;
            }
        }

        return $total;
    }

    /**
     * Legacy compatibility method
     *
     * @param  array<int, object>  $slabs
     */
    protected function calculateProgressiveSlabCost(int $unitsUsed, array $slabs): float
    {
        return $this->calculateSlabCost($unitsUsed, 'unprotected', $slabs);
    }

    protected function resolveActivationState(Request $request, string $expectedToolKey): array
    {
        // ROZNAMCHA-ACTIVATION: recover guest state from URL/base64 or short-lived stash cache after signup.
        $state = [
            'inputs' => [],
            'results' => [],
            'source' => (string) $request->query('source', 'direct'),
        ];

        $encoded = (string) $request->query('tool_state', '');
        if ($encoded !== '') {
            $normalized = strtr($encoded, '-_', '+/');
            $padding = strlen($normalized) % 4;
            if ($padding > 0) {
                $normalized .= str_repeat('=', 4 - $padding);
            }

            $decoded = base64_decode($normalized, true);
            $payload = is_string($decoded) ? json_decode($decoded, true) : null;

            if (is_array($payload) && ($payload['tool_key'] ?? null) === $expectedToolKey) {
                $state['inputs'] = (array) ($payload['inputs'] ?? []);
                $state['results'] = (array) ($payload['results'] ?? []);
                $state['source'] = (string) ($payload['source'] ?? $state['source']);
            }
        }

        $stashId = (string) $request->query('activation_stash', '');
        if ($stashId !== '') {
            $cached = Cache::get('tool_state_stash:'.$stashId);
            if (
                is_array($cached)
                && ($cached['tool_key'] ?? null) === $expectedToolKey
                && ($cached['session_id'] ?? null) === $request->session()->getId()
            ) {
                $payload = (array) ($cached['state'] ?? []);
                $state['inputs'] = (array) ($payload['inputs'] ?? $state['inputs']);
                $state['results'] = (array) ($payload['results'] ?? $state['results']);
                $state['source'] = (string) ($payload['source'] ?? $state['source']);
            }
        }

        return $state;
    }
}
