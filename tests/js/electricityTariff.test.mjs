import test from 'node:test';
import assert from 'node:assert/strict';
import { calculatePakistanElectricityBill, TARIFF_METADATA, TOP_SLAB_RATE } from '../../resources/js/lib/electricityTariff.js';

/**
 * Hand-computed expected values for NEPRA Tariff A-1 (FY 2026-27):
 *
 * Protected:
 * - 100 units:
 *   base = 100 * 10.54 = 1054
 *   fcSurcharge = 100 * 1.25 = 125
 *   fpa = 100 * 2.00 = 200
 *   fixedCharges = 200
 *   duty = 1054 * 0.015 = 15.81
 *   tvFee = 35
 *   total = Math.round(1054 + 125 + 200 + 200 + 15.81 + 35) = 1630
 *
 * - 200 units:
 *   base = 100 * 10.54 + 100 * 13.01 = 1054 + 1301 = 2355
 *   fcSurcharge = 200 * 1.25 = 250
 *   fpa = 200 * 2.00 = 400
 *   fixedCharges = 200
 *   duty = 2355 * 0.015 = 35.325
 *   tvFee = 35
 *   total = Math.round(2355 + 250 + 400 + 200 + 35.325 + 35) = 3275
 *
 * Unprotected:
 * - 100 units (unprotected):
 *   base = 100 * 22.44 = 2244
 *   fc = 323, fpa = 300, fixed = 275, duty = 33.66, tv = 35
 *   subtotal = 2244 + 323 + 300 + 275 + 33.66 + 35 = 3210.66
 *   gst = 3210.66 * 0.18 = 577.9188
 *   total = Math.round(3210.66 + 577.9188) = 3789
 *
 * - 200 units (unprotected):
 *   base = 100 * 22.44 + 100 * 28.91 = 2244 + 2891 = 5135
 *   fc = 646, fpa = 600, fixed = 275, duty = 77.025, tv = 35
 *   subtotal = 5135 + 646 + 600 + 275 + 77.025 + 35 = 6768.025
 *   gst = 6768.025 * 0.18 = 1218.2445
 *   total = Math.round(6768.025 + 1218.2445) = 7986
 *
 * - 201 units (unprotected):
 *   base = 5135 + 1 * 33.10 = 5168.10 -> Math.round = 5168
 *   fc = 201 * 3.23 = 649.23, fpa = 603, fixed = 400, duty = 5168.10 * 0.015 = 77.5215, tv = 35
 *   subtotal = 5168.10 + 649.23 + 603 + 400 + 77.5215 + 35 = 6932.8515
 *   gst = 6932.8515 * 0.18 = 1247.91327
 *   total = Math.round(6932.8515 + 1247.91327) = 8181
 *
 * - 300 units (unprotected):
 *   base = 5135 + 100 * 33.10 = 8445
 *   fc = 969, fpa = 900, fixed = 400, duty = 126.675, tv = 35
 *   subtotal = 8445 + 969 + 900 + 400 + 126.675 + 35 = 10875.675
 *   gst = 10875.675 * 0.18 = 1957.6215
 *   total = Math.round(10875.675 + 1957.6215) = 12833
 *
 * - 500 units (unprotected):
 *   base = 8445 + 100 * 37.99 + 100 * 40.22 = 8445 + 3799 + 4022 = 16266
 *   fc = 1615, fpa = 1500, fixed = 675, duty = 243.99, tv = 35
 *   subtotal = 16266 + 1615 + 1500 + 675 + 243.99 + 35 = 20334.99
 *   gst = 20334.99 * 0.18 = 3660.2982
 *   total = Math.round(20334.99 + 3660.2982) = 23995
 *
 * - 700 units (unprotected):
 *   base = 16266 + 100 * 41.62 + 100 * 42.76 = 16266 + 4162 + 4276 = 24704
 *   fc = 2261, fpa = 2100, fixed = 675, duty = 370.56, tv = 35
 *   subtotal = 24704 + 2261 + 2100 + 675 + 370.56 + 35 = 30145.56
 *   gst = 30145.56 * 0.18 = 5426.2008
 *   preAdv = 35571.7608 (> 25000 -> +7.5% = 2667.88206)
 *   total = Math.round(35571.7608 + 2667.88206) = 38240
 *
 * - 701 units (unprotected):
 *   base = 24704 + 1 * 47.69 = 24751.69 -> Math.round = 24752
 *   fc = 2264.23, fpa = 2103, fixed = 675, duty = 24751.69 * 0.015 = 371.27535, tv = 35
 *   subtotal = 24751.69 + 2264.23 + 2103 + 675 + 371.27535 + 35 = 30200.19535
 *   gst = 30200.19535 * 0.18 = 5436.035163
 *   preAdv = 35636.230513 (> 25000 -> +7.5% = 2672.717288)
 *   total = Math.round(35636.230513 + 2672.717288) = 38309
 */
test('electricityTariff matches hand-computed NEPRA Tariff A-1 fixtures', () => {
    const fixtures = [
        { units: 100, category: 'protected', expectedBase: 1054, expectedTotal: 1630 },
        { units: 200, category: 'protected', expectedBase: 2355, expectedTotal: 3275 },
        { units: 100, category: 'unprotected', expectedBase: 2244, expectedTotal: 3789 },
        { units: 200, category: 'unprotected', expectedBase: 5135, expectedTotal: 7986 },
        { units: 201, category: 'unprotected', expectedBase: 5168, expectedTotal: 8181 },
        { units: 300, category: 'unprotected', expectedBase: 8445, expectedTotal: 12833 },
        { units: 500, category: 'unprotected', expectedBase: 16266, expectedTotal: 23995 },
        { units: 700, category: 'unprotected', expectedBase: 24704, expectedTotal: 38240 },
        { units: 701, category: 'unprotected', expectedBase: 24752, expectedTotal: 38309 },
    ];

    for (const f of fixtures) {
        const res = calculatePakistanElectricityBill(f.units, 'lesco', f.category);
        assert.equal(res.baseEnergyCost, f.expectedBase, `Base energy mismatch for ${f.units} (${f.category})`);
        assert.equal(res.totalBill, f.expectedTotal, `Total bill mismatch for ${f.units} (${f.category})`);
    }
});
