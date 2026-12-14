# TESTPLAN — Intelligence & Elements (v1.4)

Maps every v1.4 acceptance criterion to concrete tests. Test files live
in `Tests/LogicTests/main.swift` (deterministic, `make test`) plus
`Tests/Fixtures/` for labeled data. UI-only behaviors are verified by
build + code review (same convention as prior plans).

Conventions: `check(cond, "name")` assertions; fixtures are JSON;
every test that claims determinism runs twice and diffs outputs.

---

## A1 — Design memory

| AC | Test | Type |
|---|---|---|
| AC-A1.1 | `memoryWrite(noEvidence)` → rejected + logged | unit |
| AC-A1.2 | store invariant scan: every `playbook` cites ≥1 run/decision | unit |
| AC-A1.3 | `MemoryIndex.query` vs `memory-queries.json` (≥40 labeled queries) → precision@5 ≥ 0.8 | fixture |
| AC-A1.4 | delete a `SimulationRun` → dependent entries `stale` within one curation cycle | integration |
| AC-A1.5 | inject contradicting `VerifierFinding` → entry quarantined next pass | integration |
| AC-A1.6 | migrate legacy `SilliMemory.facts` → typed `preference`/`user-stated` entries; `remember`/`forget` aliases still work | migration |

**E2E:** `remember always use ESP32-S3` → quit → relaunch → `memory`
shows typed entry with `source: user-stated` → `curate` after a sim run
produces playbook proposal citing that run.

## A2 — Supervisor + agents

| AC | Test | Type |
|---|---|---|
| AC-A2.1 | fixture request → `SupervisorPlan`; trace shows exactly one worker per step | integration |
| AC-A2.2 | static: schema has no worker→worker `toAgent`; emitted messages all `toAgent == "supervisor"` | static |
| AC-A2.3 | inject worker failure fixture → retry→degrade→abort within budget; outcome recorded | fault-injection |
| AC-A2.4 | instrumented run: `contextTokensUsed ≤ ceiling` ∀ agents | instrumentation |
| AC-A2.5 | saturation fixture → handoff/compaction; prompt never exceeds ceiling | fault-injection |
| AC-A2.6 | `agents/runs/<id>/` contains plan + messages.jsonl with schema versions | persistence |

**E2E:** `loop "esp32 weather station"` → `agents` shows roster + last
plan with per-step status; kill a worker mid-plan → recovery logged.

## A3 — Knowledge graph

| AC | Test | Type |
|---|---|---|
| AC-A3.1 | store invariant: every fact has non-empty provenance | unit |
| AC-A3.2 | `kg "ESP32-S3 GPIO0 role"` → fact + datasheet citation (fixture) | fixture |
| AC-A3.3 | every `KGResult.graphVersion` populated | unit |
| AC-A3.4 | `kg-queries.json` precision@5 ≥ 0.8 | fixture |
| AC-A3.5 | mutation → `graphVersion` increments; old-version reads detectable | unit |
| AC-A3.6 | PinDatabase migration → facts for all families, `source = "pin database"` | migration |

**E2E:** `kg "STM32F411 reset pin"` prints fact + citation + graph
version; `PinDatabase.pinout(for:)` returns identical data via cache.

## A4 — Semantic verifier

| AC | Test | Type |
|---|---|---|
| AC-A4.1 | `semantic-errors.json` (≥20 seeded errors) → ≥85% detected offline | fixture |
| AC-A4.2 | clean fixture set → ≤10% false positives | fixture |
| AC-A4.3 | every finding has ≥1 KG fact + provenance | invariant |
| AC-A4.4 | project hash identical pre/post verifier run | hash |
| AC-A4.5 | LLM-consensus cannot clear deterministic finding (policy test) | unit |

Fixture cases: RESET floating, I2C no pull-up, 3V3-on-5V-rail, isolation
violation, wrong pin role, USB-C missing CC, missing decoupling.

**E2E:** build project → `verify semantic` → findings cite KG facts;
`verify semantic U1` scopes to one ref; findings appear in `review`.

## A5 — Design loop

| AC | Test | Type |
|---|---|---|
| AC-A5.1 | ≥15 fixtures (satisfiable/borderline/unsatisfiable) → all terminate in budget | fixture |
| AC-A5.2 | sim-call counter ≤ `maxSimCalls` ∀ runs | instrumentation |
| AC-A5.3 | every `LoopIteration` fully populated | invariant |
| AC-A5.4 | unsatisfiable fixture → `status = rejected` + reason | fixture |
| AC-A5.5 | same inputs + pinned versions → identical decision sequence (run twice, diff) | determinism |

**E2E:** `loop "add lora + fix drc"` → `loop status` shows iterations,
sim calls used, final decision; `evidence` on result shows chain.

## A6 — Engine hardening

| AC | Test | Type |
|---|---|---|
| AC-A6.1 | repair run with fixes → non-empty `RepairTrace`, each with reason | unit |
| AC-A6.2 | pathological fixture → iterations ≤ `maxIterations` | bound |
| AC-A6.3 | every augmented block has `augmentationReason` | invariant |
| AC-A6.4 | every engine result has `engineVersion`; grade lists versions | unit |

## T1 — Evidence chain

| AC | Test | Type |
|---|---|---|
| AC-T1.1 | store invariant: accepted artifacts have `complete` chains | invariant |
| AC-T1.2 | strip a link → export blocked with named reason | integration |
| AC-T1.3 | `evidence` output resolves all links on fixture set | fixture |

## T2 — Invalidation

| AC | Test | Type |
|---|---|---|
| AC-T2.1 | bump KG version → dependent approvals stale ≤1 cycle | integration |
| AC-T2.2 | re-review w/ same evidence → staleness cleared + new chain | integration |
| AC-T2.3 | stale approval → export blocked w/ `staleReason` | integration |
| AC-T2.4 | auto-accepted artifact invalidated → `pending-review` | integration |

## T3 — Trust calibration

| AC | Test | Type |
|---|---|---|
| AC-T3.1 | fresh-install fixture → all policies `enabled = false` | fixture |
| AC-T3.2 | enable without confirmation → rejected; with → recorded | unit |
| AC-T3.3 | every accepted artifact exposes `DecisionTrace` fields | invariant |
| AC-T3.4 | auto-accept decision has `decidedBy: policy:<class>` + complete chain | unit |
| AC-T3.5 | invalidation → auto-accept reverts (§T2.4) | integration |

## E1–E8 (carried from TESTPLAN-v1.3 — deltas only)

- E2E element scenario per class now runs **through** the loop: request
  → supervisor plan → synthesis worker → oracle (counts vs sim budget)
  → critic → acceptance gate → evidence chain → library → export.
- New assertions: element acceptance requires complete evidence chain
  (§T1); published element queryable from `discover` (E8 round-trip).
- `analog-block` full scenario: `synthesize analog-block for "5V→3.3V
  LDO 500mA"` → template backend candidates → `simulate candidate` →
  accept → `publish` → `elements` lists it → export includes it.
- `passive`/`rf-structure`: contract-level only (no offline synthesizer)
  — verify candidates cap at `Generated` status, never `Verified`
  without EM oracle.
- `device`: roadmap — `synthesize device …` returns roadmap status +
  trigger list, never candidates.

## Cross-cutting suites

- **Offline suite:** run full pipeline with all sidecars + LLM disabled
  → every in-scope capability degrades per spec, zero errors.
- **License-boundary suite:** CI grep — no Reference-repo identifiers in
  bundled resources/code; sidecar adapters absent → `isAvailable()`
  false, template path used.
- **Migration suite:** legacy prefs → typed memory; PinDatabase → KG;
  v1.3 elements decode with new optional fields.
- **Determinism suite:** synthesis request, loop run, KG query, memory
  retrieval — each run twice with pinned versions → identical outputs.
- **Command parity:** manifest == `help` == palette for all §4 commands
  (F9 pattern extended to † commands).
- **Hash tests:** verifier run, curator run, ingestion — project bytes
  identical before/after (proposal-before-commit proof).
