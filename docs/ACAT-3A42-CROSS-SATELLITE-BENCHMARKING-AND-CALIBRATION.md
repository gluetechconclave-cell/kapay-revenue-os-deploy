# ACAT 3A.42 — Cross-Satellite Benchmarking & Calibration

**Status:** Draft offline evaluator; synthetic benchmark only.  
**Base:** 3A.41 Semantic Evidence Graph & Contradiction Resolution.

## Purpose

ACAT needs comparable measurements before it can claim that one cognitive satellite, model configuration or Q-Branch is better than another. 3A.42 defines a pinned benchmark contract with reviewed gold labels, prediction labels, conflict probability, provenance and source lineage.

## Metrics

- Accuracy across the four classes: `supported`, `refuted`, `conflict`, `insufficient`.
- Conflict precision, recall and F1: exposes both false alarms and missed contradictions.
- Binary conflict Brier score: evaluates the supplied conflict probability against the gold conflict label.
- Expected calibration error (ECE): fixed-width conflict probability bins comparing mean conflict probability with observed conflict frequency.
- Mean pairwise source Jaccard overlap: flags shared evidence lineage that may correlate satellite outputs.

Undefined denominators return `null`, never a fabricated zero. The benchmark manifest pins dataset digest, policy version, evaluation timestamp, label provenance, independent review and minimum sample size.

## Interpretation

Metrics are descriptive for this sample only. A high score does not establish future accuracy, general intelligence, source independence or factual truth. Source overlap is a warning signal, not proof of dependence; no overlap is not proof of independence. Conflict probability calibration is meaningful only when labels are representative and review quality is adequate.

## Q-Branch comparative protocol

All branches must use the same immutable dataset digest, policy version, evaluation time, label set and metric implementation. Compare accuracy, conflict recall/precision, Brier/ECE, source overlap, latency and cost only when latency/cost are measured and source-bound. Do not tune on the held-out evaluation set. Record experiment ID, candidate artifact digest, environment and rollback reference. A separate review approves any artifact transfer.

## Federation map

- GitHub: versioned benchmark specifications, labels provenance, CI evidence.
- Cloudflare: later runtime latency/build telemetry; Pages and Workers remain separate deployment surfaces.
- Supabase: existing application state and access controls; no benchmark tables or migrations introduced.
- Exa/Context7/TinyFish: source-attributed research and documentation observations, subject to licensing and retrieval freshness.
- PostHog: minimized aggregate operational telemetry only.
- OpenSEO: attributed market observations, not factual ground truth.
- Binance/CoinGecko: public read-only market data; no trading or wallet authority.

These are target adapter roles; this stage does not claim live runtime integration.

## Decisions and safety

- `benchmark_valid_for_review`: pinned and sufficiently labeled benchmark can be reviewed.
- `hold`: missing provenance, review or minimum sample requirements.
- `quarantine`: malformed IDs, duplicate cases, unknown labels or invalid conflict probability values.

No automatic model update, trust change, route selection, skill promotion or authority transfer. Offline only: no provider calls, network, credentials, DB writes, dispatch, deployments, paid actions or production mutations. Human review remains mandatory.
