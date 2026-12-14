# ACAT 3A.13 — Offline Adaptive Orchestrator & Q-Branch Execution Lab

**Дата:** 2026-12-14  
**Режим:** offline deterministic planning + synthetic event replay.  
**Runtime network access:** none.  
**Credential access:** none.  
**Production mutation:** none.  
**Status:** prototype committed; exact-HEAD CI validation pending.

## 1. Result

3A.13 turns the 3A.12 orchestration design into an executable, stdlib-only Ruby prototype. It accepts a declarative task graph and a caller-supplied provider capability snapshot, then produces a deterministic route plan. It does not call GitHub, Cloudflare, Supabase or any other provider. The authorized control plane remains responsible for gathering metadata; the prototype only evaluates supplied evidence.

Files:
- `scripts/acat-adaptive-orchestrator.rb` — DAG validation, deterministic topological ordering, policy filtering, provider scoring, plan digest and synthetic event idempotency ledger.
- `tests/acat-adaptive-orchestrator-test.rb` — Minitest suite covering routing, dependency order, stale evidence, scopes, forbidden production/write operations, graph errors, replay conflicts and redaction.
- `docs/schemas/acat-adaptive-plan.schema.json` — strict output contract.
- `.github/workflows/acat-registry-validation.yml` — CI path triggers and validation steps.

## 2. Contract

Input contains:
- request_id and fixed planning_at timestamp;
- environment restricted to offline/test/preview;
- nodes with unique id, allowlisted read capability and depends_on;
- provider candidates with id, provider, capability list, status, scopes, cost class, read_only flag, contract version and evidence timestamp.

Planner rejects unknown dependencies, duplicate node IDs, cycles, non-allowlisted capabilities, missing scopes, non-read-only providers, unsupported status/cost classes and stale/future evidence. A candidate is eligible only when evidence is fresh and the provider is already declared connected or tested.

## 3. Deterministic provider scoring

Eligible candidates are sorted by:
1. free quota before existing-quota usage;
2. freshest evidence;
3. stable provider ID as tie-breaker.

No implicit paid fallback exists. No provider is selected if it lacks a required capability or scope. Routing is a plan only: each step is marked `not_executed`.

## 4. DAG and synthetic events

The planner uses stable topological ordering and rejects cycles. The in-memory EventLedger accepts the first synthetic event, treats an identical replay as duplicate, and rejects the same source/idempotency key with a different canonical payload digest.

The ledger is process-local test infrastructure, not durable production storage and not a substitute for transactional idempotency in Supabase.

## 5. Safety boundary

The prototype:
- performs no network requests;
- reads no environment variables, credentials or local secrets;
- accepts only offline/test/preview planning;
- only routes allowlisted read-only capabilities;
- never executes a provider step;
- sets network_access=false, credential_access=false and production_mutations=false in output;
- redacts bearer/API key/token/secret patterns in diagnostics.

It is not a runtime scheduler, webhook relay, API gateway, queue consumer or production orchestrator. It must not be deployed as one.

## 6. Q-Branch comparison protocol

Three future candidates can be evaluated against identical synthetic fixtures:

| Variant | Optimization target | Must preserve |
|---|---|---|
| A — Lean | minimum adapter surface and resource use | deterministic route, least privilege |
| B — Resilient | recovery, replay and observability | bounded retry, no unsafe replay |
| C — Scale | larger DAGs and multiple provider candidates | tenant isolation, stable results |

Promotion requires same fixtures, same policy gates, exact commit SHA CI, security review and explicit owner approval. No credentials, customer payloads, production state or permissions are replicated.

## 7. Running locally

Requires Ruby with standard library and Minitest. Example input:

```json
{
  "request_id": "req_demo_001",
  "planning_at": "2026-12-14T06:45:00Z",
  "environment": "preview",
  "nodes": [
    {"id": "repo", "capability": "source_control", "depends_on": []},
    {"id": "checks", "capability": "workflow_evidence", "depends_on": ["repo"]}
  ],
  "providers": [
    {
      "id": "github-readonly",
      "provider": "github",
      "capabilities": ["source_control", "workflow_evidence"],
      "status": "connected",
      "scopes": ["source_control", "workflow_evidence"],
      "cost_class": "free",
      "read_only": true,
      "contract_version": "1",
      "evidence_observed_at": "2026-12-14T06:00:00Z"
    }
  ]
}
```

Run:
```sh
ruby scripts/acat-adaptive-orchestrator.rb < plan.json
ruby tests/acat-adaptive-orchestrator-test.rb
```

The timestamp is explicit so identical inputs produce identical decisions. The output plan digest can be used by downstream review tooling to bind approvals to the exact plan.

## 8. Next stage

3A.14 should add evidence snapshot history and drift comparison as another offline module first. Only after those contracts are stable should a read-only provider collector be designed, with explicit provider scopes and data minimization. No production adapter activation is implied by this prototype.
