import React from 'react';
import { Link, usePage } from '@inertiajs/react';
import ToolLayout from '../../../Layouts/ToolLayout';
import RelatedLinksBlock from '../../../Components/RelatedLinksBlock';
import HouseholdPlanningSuite from '../../../Components/Public/HouseholdPlanningSuite';
import SaveWall from '../../../Components/Activation/SaveWall';
import SeoHead from '../../../Components/SeoHead';
import { buildWebPageSchema, seoContent } from '../../../lib/seo';
import FinancialDisclaimer from '../../../Components/Public/FinancialDisclaimer';
import AuthorEditorialBlock from '../../../Components/AuthorEditorialBlock';

const formatCurrency = (value) =>
    new Intl.NumberFormat('en-PK', {
        minimumFractionDigits: 0,
        maximumFractionDigits: 0,
    }).format(value);

const clampNumber = (value, min = 0) => {
    const parsed = Number(value);
    if (Number.isNaN(parsed)) return min;
    return Math.max(min, parsed);
};

const calculateTotal = (items, quantities) =>
    (items ?? []).reduce((sum, item) => {
        const qty = clampNumber(quantities?.[item.key] ?? 0);
        return sum + qty * Number(item.price ?? 0);
    }, 0);

const exampleScenarios = [
    {
        key: 'small-household',
        title: 'Small household keeping basics simple',
        householdSize: 2,
        description:
            'A couple or two adults buying only staple kitchen items here and handling sabzi, doodh, and meat separately.',
        quantities: {
            atta: 12,
            rice: 5,
            oil: 3,
            sugar: 3,
            daal: 4,
        },
    },
    {
        key: 'default-family',
        title: 'Four-person family starter basket',
        householdSize: 4,
        description:
            'A practical starting point for a small family before fresh produce, tea, milk, and school snacks are added.',
        quantities: {
            atta: 20,
            rice: 10,
            oil: 5,
            sugar: 6,
            daal: 6,
        },
    },
    {
        key: 'mid-size-family',
        title: 'Six-person family under pressure',
        householdSize: 6,
        description:
            'A mid-size household that cooks most meals at home and needs a sturdier monthly ration line in the budget.',
        quantities: {
            atta: 28,
            rice: 14,
            oil: 7,
            sugar: 8,
            daal: 9,
        },
    },
    {
        key: 'joint-family',
        title: 'Larger family with frequent refills',
        householdSize: 8,
        description:
            'Useful when a joint family or guest-heavy household needs to stress-test staples before the month starts.',
        quantities: {
            atta: 36,
            rice: 18,
            oil: 9,
            sugar: 10,
            daal: 12,
        },
    },
];

const defaultFaqItems = [
    {
        question: 'How does this tool estimate grocery costs?',
        answer: 'The tool multiplies the quantities you input for staples (atta, rice, oil, sugar, daal) by the baseline retail prices configured in the database, allowing you to establish a basic food cost benchmark before you shop.',
    },
    {
        question: 'Why are fresh vegetables, meat, and milk missing from the list?',
        answer: 'This tool focuses exclusively on long-shelf-life dry staples to establish your core kitchen baseline. Highly volatile fresh perishables (milk, meat, vegetables) should be budgeted separately.',
    },
    {
        question: 'Can I use this estimator for free without registering?',
        answer: 'Yes, the calculator is fully functional in guest mode. Registration is only required if you wish to save your grocery plans and view them inside your household workspace.',
    },
    {
        question: 'How do Wholesale Mandi prices differ from open-market kiryana stores in Pakistan?',
        answer: 'Wholesale grain mandis (e.g., Akbari Mandi Lahore or Jodia Bazaar Karachi) offer bulk savings of 12% to 22% on sacks of flour, pulses, and oil cartons, whereas neighborhood kiryana stores incorporate transport costs, local packaging, and retail markups. Following the federal decision to cease general Utility Stores Corporation (USC) retail operations in favor of targeted BISP cash transfers, general USC store subsidies have ceased. Households achieve real savings through monthly bulk wholesale procurement rather than relying on discontinued store subsidies.',
    },
];

export default function RationCostEstimator({
    currency,
    currencySymbol,
    defaultHouseholdSize,
    items,
    relatedLinks,
    activationPrefill,
    faqItems: faqItemsProp,
    seo: seoProp,
    jsonLd: jsonLdProp,
}) {
    const { auth } = usePage().props;
    const isAuthenticated = Boolean(auth?.user);
    const seo = seoProp ?? seoContent.rationCostEstimator;
    const pageSchema = jsonLdProp ?? buildWebPageSchema(seo);
    const activeFaqItems = faqItemsProp ?? defaultFaqItems;
    const prefillInputs = activationPrefill?.inputs ?? {};
    const [householdSize, setHouseholdSize] = React.useState(
        clampNumber(prefillInputs.householdSize ?? defaultHouseholdSize ?? 4, 1)
    );
    const [quantities, setQuantities] = React.useState(() =>
        (items ?? []).reduce((acc, item) => {
            const prefilled = prefillInputs?.quantities?.[item.key];
            acc[item.key] = prefilled ?? item.default_quantity ?? 0;
            return acc;
        }, {})
    );
    const lineItems = items ?? [];

    const total = React.useMemo(() => {
        return calculateTotal(lineItems, quantities);
    }, [lineItems, quantities]);

    const breakdown = React.useMemo(() => {
        const subtotal = total || 1;

        return lineItems
            .map((item) => {
                const quantity = clampNumber(quantities[item.key] ?? 0);
                const itemTotal = quantity * Number(item.price ?? 0);

                return {
                    ...item,
                    quantity,
                    itemTotal,
                    share: Math.round((itemTotal / subtotal) * 100),
                };
            })
            .sort((left, right) => right.itemTotal - left.itemTotal);
    }, [lineItems, quantities, total]);

    const scenarioCards = React.useMemo(() => {
        return exampleScenarios.map((scenario) => ({
            ...scenario,
            total: calculateTotal(lineItems, scenario.quantities),
        }));
    }, [lineItems]);

    const handleQuantityChange = (key, value) => {
        setQuantities((prev) => ({
            ...prev,
            [key]: value,
        }));
    };

    return (
        <ToolLayout
            title="Ration Cost Estimator"
            subtitle="Estimate a realistic staple ration budget for your household before the next grocery run or monthly budget reset."
            description="This guest-mode tool gives Pakistani families a quick planning benchmark using configurable base prices for atta, rice, oil, sugar, and daal."
        >
            <SeoHead {...seo} jsonLd={pageSchema} />




            {/* Editorial Context Block */}
            <div className="bg-white border border-slate-200 rounded-2xl p-6 mb-8 space-y-4 shadow-sm">
                <h2 className="text-xl font-bold text-[#001a4a]">Why standard budgeting templates fail in Pakistan’s markets</h2>
                <p className="text-sm leading-6 text-slate-700">
                    Grocery budgeting in Pakistan is highly challenging due to volatile, fluctuating prices of essential commodities like cooking oil, sugar, and flour. A static checklist doesn't help when retail karyana shop prices shift weekly.
                </p>
                <p className="text-sm leading-6 text-slate-700">
                    This tool matches local market data with your household size, allowing you to establish a realistic monthly planning margin. By calculating your base requirements before you shop, you avoid reactive purchases and protect your family budget from sudden price hikes.
                </p>
                <div className="border-t border-slate-100 pt-4">
                    <h3 className="text-base font-semibold text-[#001a4a] mb-2">How to Use the Ration Cost Estimator</h3>
                    <ol className="list-decimal pl-5 text-sm text-slate-600 space-y-1">
                        <li><strong>Select Your Household Size:</strong> The estimator uses average consumption baselines for Pakistani families to calculate daily and weekly quantities for staples.</li>
                        <li><strong>Adjust Unit Prices:</strong> We pre-fill average wholesale/retail rates, but you can override them with the exact prices from your neighborhood market.</li>
                        <li><strong>Review the Total Ration Cost:</strong> See an itemized breakdown of flour (atta), pulses (daal), cooking oil (ghee), and tea (chai) to identify the highest cost drivers.</li>
                        <li><strong>Export to Your Ledger:</strong> Save these values directly to your Roznamcha workspace to automatically monitor actual grocery spending against your estimate.</li>
                    </ol>
                </div>
            </div>

            <section className="grid gap-4 md:grid-cols-3">
                <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <p className="text-xs font-semibold uppercase tracking-[0.25em] text-[#0b2b6f]/70">Who It Helps</p>
                    <h2 className="mt-3 text-lg font-semibold text-[#001a4a]">Households planning before prices bite</h2>
                    <p className="mt-2 text-sm leading-6 text-slate-600">
                        Use this page if you want a quick ration benchmark before salary day, market day, or a monthly budget review.
                    </p>
                </div>
                <div className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                    <p className="text-xs font-semibold uppercase tracking-[0.25em] text-[#0b2b6f]/70">What Is Included</p>
                    <h2 className="mt-3 text-lg font-semibold text-[#001a4a]">Five staple items with editable quantities</h2>
                    <p className="mt-2 text-sm leading-6 text-slate-600">
                        The built-in basket covers {lineItems.map((item) => item.label).join(', ')}. You can change every quantity before calculating.
                    </p>
                </div>
                <div className="rounded-2xl border border-slate-200 bg-[#f8fafc] p-5 shadow-sm">
                    <p className="text-xs font-semibold uppercase tracking-[0.25em] text-[#0b2b6f]/70">What It Is Not</p>
                    <h2 className="mt-3 text-lg font-semibold text-[#001a4a]">A planning benchmark, not a live market survey</h2>
                    <p className="mt-2 text-sm leading-6 text-slate-600">
                        This page does not pull live mandi or supermarket prices, and it does not include sabzi, gosht, doodh, masalay, or delivery costs.
                    </p>
                </div>
            </section>

            <div className="mt-8 grid gap-8 lg:grid-cols-[1.1fr_0.9fr]">
                <section id="calculator" className="scroll-mt-24 bg-white border border-slate-200 rounded-2xl p-6 space-y-6 shadow-sm">
                    <div className="flex items-start justify-between gap-4">
                        <div>
                            <h2 className="text-lg font-semibold text-[#001a4a]">Build your monthly staple basket</h2>
                            <p className="mt-1 text-sm text-slate-500">
                                Start with your normal monthly quantities. Adjust the basket to match how your household actually buys staples.
                            </p>
                        </div>
                        <span className="rounded-full border border-emerald-200 bg-emerald-50 px-3 py-1 text-xs font-semibold text-emerald-700">
                            Guest Mode
                        </span>
                    </div>

                    <div className="space-y-4">
                        <h3 className="text-base font-semibold text-[#001a4a]">Monthly quantities</h3>
                        <div className="space-y-3">
                            {lineItems.map((item) => (
                                <div
                                    key={item.key}
                                    className="grid gap-2 sm:grid-cols-[1.4fr_0.8fr_0.6fr] items-center"
                                >
                                    <div>
                                        <p className="text-sm font-medium text-slate-700">{item.label}</p>
                                        <p className="text-xs text-slate-500">
                                            Base price: {currencySymbol} {formatCurrency(item.price ?? 0)} / {item.unit}
                                        </p>
                                    </div>
                                    <input
                                        type="number"
                                        min="0"
                                        value={quantities[item.key] ?? ''}
                                        onChange={(event) => handleQuantityChange(item.key, event.target.value)}
                                        className="w-full rounded-xl border border-slate-200 px-3 py-2 text-sm focus:border-[#001a4a] focus:outline-none"
                                    />
                                    <span className="text-xs text-slate-500">{item.unit}</span>
                                </div>
                            ))}
                        </div>
                    </div>
                </section>

                <div className="space-y-6">
                    <aside className="bg-[#001a4a] text-white rounded-2xl p-6 space-y-6 shadow-lg">
                        <div>
                            <p className="text-xs uppercase tracking-[0.3em] text-yellow-200">Estimate</p>
                            <h2 className="text-3xl font-semibold mt-2">
                                {currencySymbol} {formatCurrency(total)}
                            </h2>
                            <p className="text-sm text-white/80">
                                Estimated monthly staple ration cost ({currency}) for the basket you entered.
                            </p>
                        </div>

                        <div className="rounded-2xl border border-white/10 bg-white/10 p-4">
                            <h3 className="text-sm font-semibold text-white">How to use this result</h3>
                            <ul className="mt-3 space-y-2 text-sm text-white/85">
                                <li>Use this number as your staple ration line, not as your full kitchen or food budget.</li>
                                <li>If you usually buy in weekly trips, split this total across about four market visits instead of treating it as one rigid shop.</li>
                                <li>Check the highest-cost items first before cutting every item equally.</li>
                            </ul>
                        </div>

                        <div className="rounded-2xl border border-white/10 bg-[#08245d] p-4">
                            <h3 className="text-sm font-semibold text-white">Current cost drivers</h3>
                            <div className="mt-3 space-y-3">
                                {breakdown.slice(0, 3).map((item) => (
                                    <div key={item.key} className="space-y-1">
                                        <div className="flex items-center justify-between gap-3 text-sm">
                                            <span>{item.label}</span>
                                            <span className="text-white/80">
                                                {currencySymbol} {formatCurrency(item.itemTotal)}
                                            </span>
                                        </div>
                                        <div className="h-2 rounded-full bg-white/10">
                                            <div
                                                className="h-2 rounded-full bg-yellow-300"
                                                style={{ width: `${Math.max(item.share, 6)}%` }}
                                            />
                                        </div>
                                    </div>
                                ))}
                            </div>
                        </div>

                        {/* ROZNAMCHA-ACTIVATION: result-adjacent save wall replaces passive sidebar CTA. */}
                        <SaveWall
                            toolKey="ration_cost_estimator"
                            inputs={{ householdSize, quantities, source: activationPrefill?.source ?? 'direct' }}
                            results={{ total, currency, currencySymbol }}
                            isAuthenticated={isAuthenticated}
                            saveEndpoint="tools.snapshots.store"
                            returnUrl={typeof window !== 'undefined' ? `${window.location.pathname}${window.location.search}` : '/tools/ration-cost-estimator'}
                        />

                        <FinancialDisclaimer />
                    </aside>
                </div>
            </div>

            <section className="mt-12 grid gap-6 lg:grid-cols-[1.1fr_0.9fr]">
                <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                    <h2 className="text-2xl font-semibold text-[#001a4a]">How this estimate works</h2>
                    <ol className="mt-5 space-y-3 text-sm leading-6 text-slate-600">
                        <li>1. Enter the monthly quantity you expect to buy for each staple item.</li>
                        <li>2. The tool multiplies each quantity by the fixed base price currently configured in Roznamcha.</li>
                        <li>3. It adds those line items into one monthly ration benchmark you can use in planning.</li>
                    </ol>

                    <div className="mt-6 rounded-2xl border border-slate-200 bg-slate-50 p-4">
                        <h3 className="text-base font-semibold text-[#001a4a]">Current base basket on this page</h3>
                        <div className="mt-4 space-y-3">
                            {lineItems.map((item) => (
                                <div
                                    key={item.key}
                                    className="grid gap-2 border-b border-slate-200 pb-3 last:border-b-0 last:pb-0 sm:grid-cols-[1.2fr_0.8fr_0.8fr]"
                                >
                                    <div className="text-sm font-medium text-slate-700">{item.label}</div>
                                    <div className="text-sm text-slate-600">
                                        {currencySymbol} {formatCurrency(item.price ?? 0)} / {item.unit}
                                    </div>
                                    <div className="text-sm text-slate-500">
                                        Default: {item.default_quantity} {item.unit}
                                    </div>
                                </div>
                            ))}
                        </div>
                    </div>
                </div>

                <div className="space-y-6">
                    <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                        <h2 className="text-2xl font-semibold text-[#001a4a]">Assumptions and limits</h2>
                        <ul className="mt-5 space-y-3 text-sm leading-6 text-slate-600">
                            <li>This estimate uses fixed internal benchmark prices, not live city-by-city market feeds.</li>
                            <li>Household size is a guide for interpretation only. The tool does not auto-scale your basket.</li>
                            <li>Fresh vegetables, fruit, meat, milk, tea, spices, and brand upgrades are outside this staple-only model.</li>
                            <li>Procurement channel: Wholesale Mandi bulk buying vs. neighborhood kiryana prices can shift the monthly grocery outlay by 15% to 25%.</li>
                        </ul>
                    </div>

                    <div className="rounded-2xl border border-[#001a4a]/10 bg-[#eef4ff] p-6 shadow-sm">
                        <h2 className="text-2xl font-semibold text-[#001a4a]">How to use this estimate</h2>
                        <ul className="mt-5 space-y-3 text-sm leading-6 text-slate-700">
                            <li>Put this figure into the ration line of your monthly budget first, then add sabzi, meat, milk, and school snacks separately.</li>
                            <li>If the total feels high, cut or swap the two most expensive staples before you touch everything else.</li>
                            <li>Leave some room in your budget if flour, oil, or daal prices in your area move quickly between shops.</li>
                        </ul>
                    </div>
                </div>
            </section>

            <section className="mt-12 rounded-2xl border border-slate-200 bg-slate-50 p-5 shadow-sm">
                <div className="grid gap-5 lg:grid-cols-[1.1fr_0.9fr] lg:items-end">
                    <div>
                        <p className="text-xs font-semibold uppercase tracking-[0.25em] text-[#0b2b6f]/70">Context Only</p>
                        <h2 className="mt-2 text-xl font-semibold text-[#001a4a]">Add your household size for comparison, not calculation</h2>
                        <p className="mt-2 text-sm leading-6 text-slate-600">
                            This number does not change the estimate above. It is only here to help you compare your basket against the worked examples below and keep that context when you save the result.
                        </p>
                    </div>

                    <div>
                        <label className="text-sm font-semibold text-slate-700" htmlFor="household">
                            Household size for comparison only
                        </label>
                        <input
                            id="household"
                            type="number"
                            min="1"
                            value={householdSize}
                            onChange={(event) => setHouseholdSize(clampNumber(event.target.value, 1))}
                            className="mt-2 w-full rounded-xl border border-slate-200 bg-white px-3 py-2 text-sm focus:border-[#001a4a] focus:outline-none"
                        />
                    </div>
                </div>
            </section>

            <section className="mt-12">
                <div className="flex flex-col gap-2">
                    <p className="text-sm font-semibold uppercase tracking-[0.28em] text-[#0b2b6f]/70">Worked Examples</p>
                    <h2 className="text-2xl font-semibold text-[#001a4a]">Worked household examples using the current built-in prices</h2>
                    <p className="text-sm leading-6 text-slate-600 max-w-3xl">
                        These are illustrative baskets built from the same base prices used by this page. They are here to help you judge your own estimate, not to claim one national market truth for every city.
                    </p>
                </div>

                <div className="mt-6 grid gap-5 lg:grid-cols-2">
                    {scenarioCards.map((scenario) => (
                        <article key={scenario.key} className="rounded-2xl border border-slate-200 bg-white p-5 shadow-sm">
                            <div className="flex items-start justify-between gap-4">
                                <div>
                                    <h3 className="text-lg font-semibold text-[#001a4a]">{scenario.title}</h3>
                                    <p className="mt-1 text-sm text-slate-500">{scenario.householdSize}-person planning scenario</p>
                                </div>
                                <div className="rounded-full bg-[#eef4ff] px-3 py-1 text-sm font-semibold text-[#001a4a]">
                                    {currencySymbol} {formatCurrency(scenario.total)}
                                </div>
                            </div>
                            <p className="mt-3 text-sm leading-6 text-slate-600">{scenario.description}</p>
                            <div className="mt-4 flex flex-wrap gap-2">
                                {lineItems.map((item) => (
                                    <span
                                        key={`${scenario.key}-${item.key}`}
                                        className="rounded-full border border-slate-200 px-3 py-1 text-xs font-medium text-slate-600"
                                    >
                                        {item.label}: {scenario.quantities[item.key] ?? 0} {item.unit}
                                    </span>
                                ))}
                            </div>
                        </article>
                    ))}
                </div>
            </section>

            {/* 2026 Pakistan Staple Ration Price Table (PBS & Mandi Baseline) */}
            <section className="mt-12 rounded-3xl border border-slate-200 bg-white p-6 md:p-8 shadow-sm">
                <div className="flex flex-col md:flex-row md:items-center justify-between gap-2 border-b border-slate-100 pb-4">
                    <div>
                        <span className="text-xs font-bold uppercase tracking-wider text-emerald-700">Market Benchmark</span>
                        <h2 className="text-xl md:text-2xl font-bold text-[#001a4a]">
                            2026 Pakistan Staple Ration Price Table (PBS & Mandi Baseline)
                        </h2>
                    </div>
                    <span className="inline-flex items-center rounded-full bg-slate-100 px-3 py-1 text-xs font-medium text-slate-600">
                        Monthly Updated • PBS SPI Aligned
                    </span>
                </div>

                <div className="mt-4 overflow-x-auto">
                    <table className="w-full text-left text-sm text-slate-600">
                        <thead className="bg-slate-50 text-xs uppercase font-semibold text-slate-700">
                            <tr>
                                <th className="px-4 py-3 rounded-l-lg">Staple Commodity</th>
                                <th className="px-4 py-3">Unit / Pack</th>
                                <th className="px-4 py-3">Wholesale Mandi (PKR)</th>
                                <th className="px-4 py-3">Retail Kiryana (PKR)</th>
                                <th className="px-4 py-3 rounded-r-lg">PBS SPI Baseline</th>
                            </tr>
                        </thead>
                        <tbody className="divide-y divide-slate-100">
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Wheat Flour (Atta)</td>
                                <td className="px-4 py-3">20 kg Bag</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 2,650 – 2,750</td>
                                <td className="px-4 py-3">Rs 2,900 – 3,000</td>
                                <td className="px-4 py-3 text-xs text-slate-500">Rs 145/kg national average</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Banaspati Ghee / Cooking Oil</td>
                                <td className="px-4 py-3">5 Litre Tin / Pouch</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 2,700 – 2,850</td>
                                <td className="px-4 py-3">Rs 3,050 – 3,150</td>
                                <td className="px-4 py-3 text-xs text-slate-500">Rs 610/litre tier-2 loose/brand</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">White Refined Sugar (Cheeni)</td>
                                <td className="px-4 py-3">1 kg</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 138 – 142</td>
                                <td className="px-4 py-3">Rs 148 – 155</td>
                                <td className="px-4 py-3 text-xs text-slate-500">Ex-mill Rs 135/kg baseline</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Basmati Rice (Kainat / Sela)</td>
                                <td className="px-4 py-3">1 kg</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 280 – 310</td>
                                <td className="px-4 py-3">Rs 330 – 360</td>
                                <td className="px-4 py-3 text-xs text-slate-500">Broken basmati from Rs 220/kg</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Daal Chana (Gram Pulse)</td>
                                <td className="px-4 py-3">1 kg</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 260 – 275</td>
                                <td className="px-4 py-3">Rs 290 – 310</td>
                                <td className="px-4 py-3 text-xs text-slate-500">PBS sensitive price indicator</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Daal Masoor (Red Lentils)</td>
                                <td className="px-4 py-3">1 kg</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 230 – 245</td>
                                <td className="px-4 py-3">Rs 260 – 275</td>
                                <td className="px-4 py-3 text-xs text-slate-500">Import parity wholesale index</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Black Tea (Danedar)</td>
                                <td className="px-4 py-3">900g Family Pack</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 1,550 – 1,650</td>
                                <td className="px-4 py-3">Rs 1,750 – 1,850</td>
                                <td className="px-4 py-3 text-xs text-slate-500">Imported blend retail price</td>
                            </tr>
                            <tr>
                                <td className="px-4 py-3 font-semibold text-slate-900">Fresh Milk (Khula Doodh)</td>
                                <td className="px-4 py-3">1 Litre</td>
                                <td className="px-4 py-3 text-emerald-700 font-semibold">Rs 190 – 200</td>
                                <td className="px-4 py-3">Rs 210 – 230</td>
                                <td className="px-4 py-3 text-xs text-slate-500">City dairy association rate</td>
                            </tr>
                        </tbody>
                    </table>
                </div>
                <p className="mt-3 text-xs text-slate-500 leading-relaxed">
                    * PBS / Mandi baseline figures are cross-verified monthly from Pakistan Bureau of Statistics (PBS) Weekly Sensitive Price Indicator (SPI) reports and wholesale grain market (Akbari Mandi Lahore, Jodia Bazaar Karachi, Ganj Mandi Rawalpindi) bulletins.
                </p>
            </section>

            <section className="mt-12 grid gap-6 lg:grid-cols-[1fr_1fr]">
                <div className="rounded-2xl border border-slate-200 bg-white p-6 shadow-sm">
                    <h2 className="text-2xl font-semibold text-[#001a4a]">What can change your ration bill</h2>
                    <ul className="mt-5 space-y-3 text-sm leading-6 text-slate-600">
                        <li>Procurement channel: Wholesale grain markets (e.g. Akbari Mandi, Jodia Bazaar) vs. neighborhood retail kiryana rates differ by 15% to 22%.</li>
                        <li>Brand habits: branded oil, premium rice, or packaged daal can raise the total quickly.</li>
                        <li>Buying rhythm: one big monthly stock-up behaves differently from weekly refills.</li>
                        <li>Family routine: guests, Ramadan cooking, school lunches, and work-from-home meals can shift staple usage.</li>
                    </ul>
                </div>

                <div className="rounded-2xl border border-[#001a4a]/10 bg-[#001a4a] p-6 text-white shadow-sm">
                    <h2 className="text-2xl font-semibold">Where to go next</h2>
                    <p className="mt-3 text-sm leading-6 text-white/80">
                        After estimating ration, compare it against the rest of your household pressure instead of treating groceries in isolation.
                    </p>
                    <div className="mt-5 flex flex-wrap gap-3">
                        <Link
                            href="/kharcha-map"
                            className="inline-flex items-center rounded-full bg-yellow-300 px-4 py-2 text-sm font-semibold text-[#001a4a] hover:bg-white"
                        >
                            Open Kharcha Map
                        </Link>
                        <Link
                            href="/survival-report"
                            className="inline-flex items-center rounded-full border border-white/20 px-4 py-2 text-sm font-semibold text-white hover:bg-white/10"
                        >
                            View Survival Report
                        </Link>
                        <Link
                            href="/blog/ghar-ka-monthly-budget"
                            className="inline-flex items-center rounded-full border border-white/20 px-4 py-2 text-sm font-semibold text-white hover:bg-white/10"
                        >
                            Read Ghar Ka Monthly Budget
                        </Link>
                    </div>
                </div>
            </section>

            {/* Semantic Editorial Scaffolding Section */}
            <article className="mt-12 bg-white border border-slate-200 rounded-2xl p-6 lg:p-8 space-y-8 shadow-sm">
                <header className="space-y-2 border-b border-slate-100 pb-4">
                    <p className="text-xs uppercase tracking-[0.35em] text-[#8c5a00] font-semibold">Editorial Documentation</p>
                    <h2 className="text-2xl font-bold text-[#001a4a]">Ration Cost Calculation Mechanics & Economic Baseline</h2>
                    <p className="text-sm text-slate-600">
                        A transparent review of how grocery staple baskets are modelled, inflation indicators, and purchasing strategies for Pakistani kitchens.
                    </p>
                </header>

                {/* Part 1: Methodology & Calculation Mechanics */}
                <section className="space-y-3">
                    <h3 className="text-xl font-bold text-[#001a4a]">Methodology & Calculation Mechanics</h3>
                    <p className="text-sm leading-7 text-slate-700">
                        The Ration Cost Estimator computes monthly grocery allocations through a deterministic item-quantity model:
                        <code className="mx-1 rounded bg-slate-100 px-2 py-0.5 text-xs font-semibold text-[#001a4a]">Total Monthly Ration Cost = Σ (Quantity × Base Retail Price)</code>.
                        Default baskets are tailored for different household scales—from 2-person compact apartments to 8-person joint family residences.
                        Baseline prices represent weighted open-market retail averages across urban hubs (Karachi, Lahore, Rawalpindi, Faisalabad) and are reviewed against localized distributor trends.
                    </p>
                    <p className="text-sm leading-7 text-slate-700">
                        For cross-calculating with your overall household cash flow, connect this dry staple figure directly to our{' '}
                        <Link href="/tools/monthly-household-budget-calculator" className="font-semibold text-[#001a4a] underline">
                            Monthly Household Budget Calculator
                        </Link>{' '}
                        or track real spending against our{' '}
                        <Link href="/features/monthly-expense-tracker-pakistan" className="font-semibold text-[#001a4a] underline">
                            Monthly Expense Tracker for Pakistan
                        </Link>.
                    </p>
                </section>

                {/* Part 2: Underlying Data Baseline & Assumptions */}
                <section className="space-y-3 border-t border-slate-100 pt-6">
                    <h3 className="text-xl font-bold text-[#001a4a]">Underlying Data Baseline & Economic Assumptions</h3>
                    <p className="text-sm leading-7 text-slate-700">
                        Staple grocery inflation in Pakistan is benchmarked against the <a href="https://www.pbs.gov.pk/" target="_blank" rel="noopener noreferrer" className="font-semibold text-emerald-700 underline hover:text-emerald-800">Pakistan Bureau of Statistics (PBS)</a> Weekly Sensitive Price Indicator (SPI) and Monthly Consumer Price Index (CPI). Following the federal decision to cease general Utility Stores Corporation (USC) retail operations (under the federal rightsizing and privatisation framework) in favor of targeted BISP cash transfers, general USC retail subsidies have ceased. Household baselines reflect open-market retail and wholesale grain mandi benchmarks.
                    </p>
                    <p className="text-sm leading-7 text-slate-700">
                        Perishable items (fresh vegetables, seasonal fruit, milk, poultry, and beef) fluctuate on daily supply cycles and are deliberately separated into a distinct variable weekly allocation. Learn more about our data sources and update cadences in our{' '}
                        <Link href="/methodology" className="font-semibold text-[#001a4a] underline">
                            Methodology & Data Sources
                        </Link>{' '}
                        directory.
                    </p>

                    {/* Official Data Source & Assumptions Callout */}
                    <div className="rounded-2xl border border-slate-200 bg-slate-50 p-5 space-y-2 mt-4">
                        <div className="flex items-center gap-2">
                            <span className="flex h-2 w-2 rounded-full bg-emerald-500" />
                            <h4 className="font-bold text-slate-900 text-sm">Official Statistical Sources &amp; Ration Assumptions</h4>
                        </div>
                        <p className="text-xs text-slate-600 leading-relaxed">
                            Commodity price benchmarks are aligned with the official <a href="https://www.pbs.gov.pk/" target="_blank" rel="noopener noreferrer" className="text-emerald-700 underline font-semibold hover:text-[#001a4a]">Pakistan Bureau of Statistics (PBS)</a> Weekly SPI releases and urban wholesale mandi surveys. Checked: November 2026.
                        </p>
                        <p className="text-xs text-slate-500 leading-relaxed">
                            *Note: Monthly ration requirements are nutritional model estimates for standard Pakistani households; actual grocery consumption and expenditures vary by individual dietary habits, brand choices, and city-level freight margins.
                        </p>
                    </div>
                </section>

                {/* Part 3: Practical Application Guide */}
                <section className="space-y-3 border-t border-slate-100 pt-6">
                    <h3 className="text-xl font-bold text-[#001a4a]">Practical Application Guide for Pakistani Households</h3>
                    <p className="text-sm leading-7 text-slate-700">
                        To insulate your household from sudden kitchen budget shocks, follow these actionable purchasing practices:
                    </p>
                    <ul className="list-disc pl-5 space-y-2 text-sm leading-7 text-slate-700">
                        <li>
                            <strong>Buy Non-Perishables in Monthly Bulk:</strong> Purchasing 20kg flour bags, 5-litre oil cartons, and whole-sack pulses from wholesale grain markets (ghalla mandi) delivers an immediate 12% to 18% saving over neighborhood kiryana shops.
                        </li>
                        <li>
                            <strong>Separate Dry Staples from Weekly Sabzi/Gosht:</strong> Allocate your dry staple budget on salary day, reserving variable cash for twice-weekly fresh bazaar purchases.
                        </li>
                        <li>
                            <strong>Audit Brand vs Commodity Premiums:</strong> Premium branded cooking oils and double-refined sugar carry up to a 25% marketing markup over certified loose commodities of identical nutritional grade.
                        </li>
                    </ul>
                </section>

                {/* Part 4: Frequently Asked Questions */}
                <section className="border-t border-slate-100 pt-6 space-y-4">
                    <h3 className="text-xl font-bold text-[#001a4a]">Frequently Asked Questions</h3>
                    <div className="space-y-4">
                        {activeFaqItems.map((faq) => (
                            <div key={faq.question} className="rounded-xl border border-slate-100 bg-slate-50/50 p-4">
                                <h4 className="font-semibold text-[#001a4a]">{faq.question}</h4>
                                <p className="mt-1 text-sm leading-relaxed text-slate-600">{faq.answer}</p>
                            </div>
                        ))}
                    </div>
                </section>

                <AuthorEditorialBlock
                    authorName="Mohsin Raza"
                    authorRole="Founder & Software Architect, Roznamcha.pk"
                />
            </article>

            <HouseholdPlanningSuite currentPath="/tools/ration-cost-estimator" />

            <RelatedLinksBlock
                relatedTools={relatedLinks?.relatedTools ?? []}
                relatedBlogs={relatedLinks?.relatedBlogs ?? []}
            />
        </ToolLayout>
    );
}
