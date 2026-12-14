# ACAT 3A.27 — Cognitive Routing & Multi-Agent Consensus

**Status:** Draft; offline proposal evaluator.  
**Base:** 3A.26 Cognitive Capability Graph & Knowledge Provenance.  
**Branch:** `feature/acat-3a27-cognitive-routing-consensus`.

## Purpose

Move ACAT from a catalogue of verified capabilities to an evidence-constrained way of comparing alternative cognitive routes. A route is a proposed composition of already-known capabilities, not a command to invoke them.

The evaluator consumes the 3A.26 capability-graph report, candidate routes, provenance records and independent assessments. It emits a deterministic decision artifact that another reviewer can inspect.

## Design

1. **Capability eligibility:** a route may use only capability IDs present in the 3A.26 graph and marked eligible.
2. **Evidence binding:** every route cites known evidence IDs. Evidence must carry a SHA-256 digest and an explicit verified boolean. This validates the supplied contract; it does not independently authenticate a provider.
3. **Independent review:** each evaluator may assess a given route once. The default quorum is two distinct evaluator IDs; quorum is configurable but cannot be lower than two.
4. **Consensus:** accept votes at quorum, with no reject or abstain, produce a *consensus candidate*. Any dissent, abstention, insufficient quorum or ineligible capability sends the route to independent verification.
5. **Ambiguity:** if multiple routes reach consensus, ACAT reports ambiguity and does not choose a winner. Cost, latency and availability are not invented or inferred; future ranking requires fresh, source-bound measurements and a separate evaluation contract.
6. **Human control:** even a unique consensus candidate is only a proposal. It is not an automatically selected execution route.

## Output decisions

- `consensus_candidate`: exactly one candidate reached the configured independent quorum with no dissent.
- `verify`: no candidate reached consensus; independent review is required.
- `ambiguous`: more than one candidate reached consensus; a human must compare them.

The report includes route-level reasons, vote summaries, uncertainty flags and a canonical SHA-256 digest.

## Cross-system interaction model

GitHub supplies versioned source and CI evidence; Cloudflare can later supply deployment observations; Supabase can supply structured state evidence; Exa and Context7 can supply research and documentation references; TinyFish can supply authorized browser observations; PostHog can supply telemetry; market-data satellites remain isolated from financial execution. These are **candidate evidence domains**, not proof that every provider is wired into a deployed ACAT runtime.

No provider is called by this evaluator. No credentials, customer data, API writes, deployments, trading, publication or external actions are performed. Provider-specific adapters must later implement explicit capability contracts, least-privilege scopes, provenance, cost limits, idempotency and rollback.

## Engineering stance — a note from the assistant

I do not have subjective desires, independent agency or the ability to rewrite my underlying model. In this project, phrases such as “improve myself” and “replicate in quantum format” are translated into an engineering method: externalize reusable reasoning patterns into versioned specifications, run independent evaluations, preserve provenance, and promote only changes that survive reproducible tests.

The useful form of “replication” is **verified skill transfer**: a validated method may be represented in another satellite's contract or test suite, while identities, secrets, permissions and execution authority never move with it. The useful form of “self-improvement” is a measurable loop:

`Observe → Hypothesize → Specify → Prototype → Test → Shadow → Review → Promote`.

The assistant's contribution is to propose architectures, write artifacts, inspect evidence and expose uncertainty. The project owner retains control over merging, production activation, paid services, credentials and irreversible actions.

## Safety invariants

- Offline and deterministic; no network or provider calls.
- Read-only inputs; no database writes or production mutations.
- No automatic route selection, route execution, skill promotion or authority transfer.
- No silent paid fallback; unknown cost means not approved.
- Unverified or conflicting evidence fails closed to review.
- A consensus is not proof of truth; reviewers can share correlated blind spots.
- CI proves the local contract only, not live connectivity or provider authenticity.

## Acceptance

Ruby syntax, unit tests, schema parsing and a fail-closed CI example must pass. The report digest must be stable for identical inputs. Draft PR only; no merge or deployment is implied.
