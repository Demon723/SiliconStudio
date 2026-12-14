# SiliconStudio — Program Specification

**Version:** 1.4 — Evidence-Gated Intelligence & Element Engineering
(spec; not yet implemented)
**Base:** v1.3 spec (E1–E8 element discovery/synthesis) + repo `SPEC.md`
v2.1 (verified against source). v1.4 lifts silli from a single-loop
orchestrator (intelligence **Level-2**) to an evidence-gated reasoning
system with typed memory, a supervisor + specialist agents, a component
knowledge graph, a semantic verifier, and a bounded design loop
(intelligence **Level-3** target). Element engineering (Part 3) builds
on the v1.3 E1–E8 contracts — those sections are carried forward and
extended, not replaced.
**Platform:** macOS (native SwiftUI + SceneKit + WebKit)
**AI co-pilot:** silli
**Companion docs:** `RESEARCH-DISPOSITION.md` (Step 0 — required reading
before any external mechanism is adopted), `REPO-DISPOSITION.md` (v1.3
element-backend dispositions), `TESTPLAN-INTELLIGENCE-AND-ELEMENTS.md`,
`CHANGELOG-INTELLIGENCE-AND-ELEMENTS.md`, `DECISIONS.md`.

---

## 0. Terms (defined once)

- **Element** — a first-class, versioned design artifact beyond a placed
  `BOMItem`: an analog topology block, passive/RF structure, or (roadmap)
  device. Elements carry connectivity, models, and provenance.
- **Element class** — taxonomy axis for elements: `analog-block`
  (op-amp/LDO/filter/bias…), `passive` (inductor/transformer/coupler),
  `rf-structure` (matching network, antenna element), `device` (roadmap,
  E5). Classes are extensible via schema-versioned enum strings, not Swift
  enums, so sidecars can introduce classes without app releases.
- **Candidate** — one proposed element inside a `SynthesisRequest`
  result set, at a given trust-ladder status.
- **Oracle** — a versioned verification engine that scores a candidate
  against conditions (SPICE deck, EM/S-parameter sweep, TCAD). An oracle
  run is evidence, not acceptance.
- **Acceptance contract** — the per-class rule set (criteria + thresholds
  + default policy) a candidate must satisfy before it may be accepted.
- **Acceptance** — explicit promotion of a candidate to `Accepted`
  (manual user decision, or declared auto-accept policy — never silent).
- **Trust ladder** — `Discovered → Generated → Simulated → Verified →
  Accepted → Published`. Status is monotone per candidate; each rung has
  an entry condition (§E7).
- **Disposition** — per-repo classification in `REPO-DISPOSITION.md`:
  Reference / Sidecar / Linkable.
- **Synthesis backend** — interchangeable producer of candidates
  (template+local-search offline, or licensed-ML sidecar). Backends are
  identified by `backend` + `backendVersion` strings.
- **Provenance** — lineage record: who/what produced an artifact, from
  which inputs, with which model/oracle versions, seeds, and the
  acceptance decision.
- **Agent** — a bounded reasoning worker with a declared context budget,
  input/output contract, and recovery policy. Agents *propose*; they
  never commit (§A2).
- **Supervisor** — the single orchestrating agent that decomposes a
  request into a plan of agent steps. Workers never call each other
  (light coupling); all coordination flows through the supervisor.
- **Design memory** — the typed, persisted, evidence-gated store of
  facts, preferences, failures, playbooks, and decisions that survives
  across sessions and projects (§A1). Replaces the in-memory timeline
  and the flat `remember`-string preference list.
- **Knowledge graph (KG)** — the versioned store of component facts:
  pin roles, electrical limits, recommended operating conditions,
  reference-circuit motifs, isolation boundaries, package geometry.
  Sole retrieval source for the constraints agent and semantic
  verifier (§A3).
- **Semantic verifier** — the post-DRC checker that validates *meaning*,
  not just geometry/connectivity: is RESET wired to a reset circuit,
  is the isolation boundary respected, does pin-role assignment match
  the datasheet (§A4). Deterministic offline mode is mandatory; LLM
  consensus mode is online-augmenting.
- **Design loop** — the bounded propose → simulate → critique → repair →
  re-verify cycle with iteration, simulation-call, and wall-clock
  budgets (§A5).
- **Evidence chain** — the ordered set of artifacts (datasheet page,
  constraint, simulation run, verifier finding, acceptance decision)
  that justifies an accepted artifact (§T1).
- **Invalidation** — the propagation rule by which a change to upstream
  evidence (datasheet re-ingest, KG version bump, constraint edit,
  oracle version change) marks dependent approvals stale (§T2).
- **Trust calibration** — the per-class auto-accept policy and the
  decision-trace UI that shows assumptions, actions, and
  reproducibility for any accepted artifact (§T3).

---

## 1. Overview

**Intelligence level.** Today silli is **Level-2**: a competent
tool-using assistant with deterministic verification — one orchestrator,
one prompt, one pass, in-memory history. v1.4 targets **Level-3**:
learning (typed memory + KG), evidence-gated (every fact and acceptance
cites its chain), self-correcting (bounded design loop), and capable of
engineering *elements*, not just placing catalog parts.

v1.4 has two thrusts:

1. **Repair the intelligence architecture** (Part 1, §A1–§A6): typed
   evidence-gated memory, supervisor + specialist agents, component
   knowledge graph, semantic verifier, closed-loop design, and
   deterministic-engine hardening.
2. **Evidence, invalidation, and human-in-the-loop trust** (Part 2,
   §T1–§T3): evidence chains on every artifact, invalidation
   propagation, per-class auto-accept with decision traces.

Element discovery/synthesis/engineering (Part 3, §E1–§E8) is carried
from v1.3 unchanged in scope; v1.4 wires it into the new architecture —
synthesis requests are supervisor plans, oracle runs feed the design
loop and memory curation, and accepted elements require evidence chains
(§T1) like every other artifact.

**Hard invariants (v1.4 — extends v1.3, none weakened):**

1. **Proposal-before-commit is law.** No agent output, memory entry,
   KG fact, verifier finding, or synthesized element mutates the design
   without an explicit acceptance step (§E7, §T3).
2. **Evidence-gated everything.** Every memory entry, graph fact,
   verifier finding, and accepted element carries provenance +
   confidence. Ungrounded facts are rejected at write time.
3. **LLM reasons; engines decide.** DRC, SI, mechanical analysis, and
   the simulation oracles are the *only* source of pass/fail. Stated in
   every agent section.
4. **Offline-first.** Every capability defines a local path; only
   generation backends and the LLM-consensus verifier mode may be
   optional sidecars.
5. **Determinism where claimed.** Seeds, model versions, template
   versions, KG versions, and oracle versions are pinned and recorded;
   where determinism is impossible, a reproducibility record is defined.
6. **No silent trust.** No agent auto-accepts. Auto-accept exists only
   as a per-class, explicitly-enabled policy that cites its evidence
   chain (§T3).
7. **License boundary.** Only Sidecar/Linkable-disposition sources are
   depended on, per `RESEARCH-DISPOSITION.md` + `REPO-DISPOSITION.md`.
8. **Backwards compatibility.** Existing plain-language `remember`/
   `forget` commands keep working as deprecated aliases migrating into
   typed memory (§A1).
9. **v1.2/v1.3 settled.** F1–F12, G-register, and E1–E8 contracts are
   not reopened except where v1.4 strictly requires it (logged as
   follow-ups).

---

## 2. Architecture — intelligence flow (v1.4)

```
                        ┌─────────────────────────────────────────┐
                        │            SUPERVISOR (§A2)             │
                        │  plan → route → budget → recover        │
                        └───────┬───────────────────┬─────────────┘
              typed messages   │                   │   typed messages
              (AgentMessage)   ▼                   ▼   (AgentMessage)
   ┌──────────────────────────────────────────────────────────────────┐
   │ SPECIALIST WORKERS (propose only — never commit, never call      │
   │ each other):                                                     │
   │  requirements · constraints(KG) · placement/routing ·            │
   │  verification · datasheet/provenance · synthesis · critic        │
   └───────┬──────────────────────┬──────────────────────┬───────────┘
           │ reads/writes          │ proposes             │ proposes
           ▼                       ▼                      ▼
   ┌───────────────┐      ┌────────────────┐     ┌──────────────────┐
   │ DESIGN MEMORY │      │ KNOWLEDGE GRAPH│     │  DESIGN LOOP     │
   │ (§A1, typed,  │      │ (§A3, versioned│     │ (§A5, bounded    │
   │ evidence-     │      │ pin roles,     │     │ propose→sim→     │
   │ gated, SQLite)│      │ limits, motifs)│     │ critique→repair) │
   └───────┬───────┘      └───────┬────────┘     └────────┬─────────┘
           │ citations             │ sole retrieval src    │ iterations
           ▼                       ▼                       ▼
   ┌──────────────────────────────────────────────────────────────────┐
   │ DETERMINISTIC ENGINES — the ONLY source of pass/fail (§A6):     │
   │ DesignRuleEngine · ElectricalValidator/Repair · FeatureAugmenter │
   │ SignalIntegrity · MechanicalAnalysis · SimulationEngine (C++)   │
   │ OracleRunner (SPICE/S-param/TCAD) · SemanticVerifier (§A4)       │
   └───────────────────────────┬──────────────────────────────────────┘
                               │ findings (proposals, never mutations)
                               ▼
   ┌──────────────────────────────────────────────────────────────────┐
   │ ACCEPTANCE GATE (§E7 + §T3) — proposal-before-commit boundary    │
   │   manual accept/reject · per-class auto-accept (off by default)  │
   └───────────────────────────┬──────────────────────────────────────┘
                               ▼
   ┌──────────────────────────────────────────────────────────────────┐
   │ EVIDENCE CHAIN (§T1) + INVALIDATION (§T2)                        │
   │   every accepted artifact → resolvable chain; upstream change →  │
   │   dependent approvals stale → blocked from export until re-review │
   └───────────────────────────┬──────────────────────────────────────┘
                               ▼
   ┌──────────────────────────────────────────────────────────────────┐
   │ ELEMENT LIBRARY (§E8) — versioned, published elements flow into  │
   │ BOM / DRC / SI / simulation / exports                            │
   └──────────────────────────────────────────────────────────────────┘
```

Where each intelligence level lives:

| Concern | Level-2 (today) | Level-3 (v1.4) |
|---|---|---|
| Reasoning | single orchestrator prompt | supervisor plan + specialist workers |
| Memory | in-memory timeline + flat strings | typed, persisted, evidence-gated design memory |
| Component knowledge | flat PinDatabase (~65 families) | versioned KG with provenance per fact |
| Verification | structural (DRC/pins/connectivity) | + semantic verifier (pin-role vs datasheet) |
| Correction | one electrical fixpoint | bounded design loop w/ sim-call budget |
| Trust | none persisted | evidence chain + invalidation + auto-accept policy |
| Scope | board fabrication | + element discovery/synthesis/engineering |

All new types are `Codable` with explicit `schemaVersion` fields and
decode-if-absent defaults, matching the v1.2 archive convention.
Persistence root: `~/Library/Application Support/SiliconStudio/`
(`memory/`, `kg/`, `agents/`, `loops/`, `evidence/`, plus the v1.3
`elements/` tree).

---

## 3. Element classes & offline posture (decided)

| Class | Offline discovery | Offline oracle | Offline synthesizer | Backend(s) |
|---|---|---|---|---|
| `analog-block` | ElementLibrary + PinDatabase + catalog | ngspice transient/AC (installed) or built-in C++ engine | **Template + local search** (E3 §offline) | `template-local` (default), `analoggenie`/`diffckt`/`rlampsyn` (sidecar, optional) |
| `passive` | ElementLibrary + catalog | S-parameter evaluator (rational-fit on measured/analytic model); EM oracle **not** in v1.3 | **Roadmap** — no offline synthesizer; discovery + manual geometry entry only | `pacosyt`/`composer` sidecars (optional, gated on EM oracle) |
| `rf-structure` | ElementLibrary | Same as `passive` | **Roadmap** | `composer` sidecar (optional) |
| `device` | — | — | **Roadmap only** (E5) | — |

Rationale: analog topologies have a tractable offline template+search
space; passives/RF need EM accuracy that only an EM oracle provides, and
no offline EM oracle exists in v1.3 — so E4 specifies the *contracts*
(S-param format, element schema, oracle interface) while synthesis
backends stay optional sidecars. Device-level design requires commercial
TCAD ⇒ roadmap (see E5 trigger conditions).

**Specification order (justified):** §A1 (memory) and §A3 (KG) precede
§A4 (semantic verifier — it is the KG's consumer) and §A5 (design loop —
it schedules verifier/engine calls); §A2 (supervisor) wraps them all;
§A6 hardens the engines everything else calls. Part 2 (§T1–§T3) follows
because evidence chains, invalidation, and auto-accept policies are
defined over the artifacts Parts 1 and 3 produce. Part 3 (E1–E8)
closes because element engineering depends on the oracle (§E6), the
acceptance contract (§E7), and the loop's simulation budget (§A5).

---

# PART 1 — Intelligence architecture repair

## A1 — Typed, evidence-gated design memory

**Purpose.** Replace the in-memory `DesignTimeline` + flat
`SilliMemory.facts: [String]` with a persisted, typed, provenance-carrying
memory that survives sessions, is shared across projects at `class`/
`user` scope, and feeds retrieval for agents and curation.

**Data model.** `MemoryEntry` (§5): `id`, `schemaVersion`, `kind`
(`fact | preference | failure | playbook | decision`), `scope`
(`project | class | user`), `text`, `evidenceRefs: [EvidenceRef]`,
`confidence: Double`, `source` (`user-stated | simulation | verifier |
acceptance | curator`), `recordedOutcome: Outcome?`, `createdAt`,
`lastUsedAt`, `useCount`, `decayHalfLifeDays: Double?`, `supersedes: UUID?`.

**Write rules (enforced at the store boundary, not by convention):**

- Every write requires ≥1 `evidenceRef` (a `SimulationRun.id`,
  `VerifierFinding.id`, `AcceptanceDecision.id`, `OracleRun.id`, or an
  explicit `user-stated` marker with the raw user text). Writes without
  provenance are **rejected** and logged.
- `kind = failure` entries are first-class: they record what was tried,
  the expected vs. actual outcome, and the reason — retrieval surfaces
  them as warnings ("this was tried and failed because X").
- `confidence` decays with `useCount`/`lastUsedAt` per kind; `playbook`
  entries decay slowest, `fact` fastest (defaults in §5).
- **Quarantine:** a memory entry whose claim contradicts a current
  `VerifierFinding` or engine result is moved to `quarantined` state —
  never silently trusted, never deleted (audit trail).

**Curation.** `curate` command (and an automatic post-loop hook) distills
recent `SimulationRun`s, `VerifierFinding`s, and `AcceptanceDecision`s
into `playbook` candidates. A playbook entry must cite ≥1 run or decision;
the curator proposes, the user (or declared policy) accepts — curation
never self-commits.

**Retrieval.** `MemoryIndex.query(terms, scope, kinds, limit)` —
BM25-style scoring over `text` + `kind`/`scope` filters, deterministic
(tie-break by `lastUsedAt` desc, then `id`). Optional local embedding
backend may rerank (roadmap); keyword path is the offline floor.

**Migration.** Existing `SilliMemory.facts` strings migrate on first
launch: each becomes `kind = preference, source = user-stated,
evidenceRefs = [userStated(rawText)]`, `scope = user`. `DesignTimeline`
is unchanged (it is session undo history, not memory) — but timeline
nodes gain an optional `memoryEntryIDs` link so scrubbing can mark
entries stale (§T2).

**Commands.** `memory` (list), `memory add <fact>` (writes with
`user-stated` evidence), `memory forget <id|scope>`, plus deprecated
aliases `remember …` / `forget …` / `prefs` mapping onto the same store.

**Acceptance criteria.**
- AC-A1.1: write without evidence → rejected, count of rejected writes
  logged. (binary)
- AC-A1.2: every `playbook` entry cites ≥1 `SimulationRun` or
  `AcceptanceDecision`. (binary, store invariant)
- AC-A1.3: retrieval precision@5 ≥ 0.8 on the labeled fixture set
  (`Tests/Fixtures/memory-queries.json`, ≥40 queries). (numeric)
- AC-A1.4: deleting an evidence artifact invalidates dependent memory
  entries within one curation cycle (they move to `stale`, not deleted).
  (binary)
- AC-A1.5: contradiction with a verifier finding → entry quarantined
  within one verification pass. (binary)
- AC-A1.6: legacy `remember`/`forget` commands produce typed entries;
  old facts migrate with `source = user-stated`. (binary, migration test)

**Offline behavior.** Fully local (SQLite/JSON store + keyword index).
No network path exists.

**Determinism.** Retrieval is deterministic given store state; curation
proposals carry `curatorVersion` + input run IDs for reproducibility.

**File ownership.** `SiliconStudio/DesignMemory.swift` (store + index),
`SiliconStudio/MemoryCurator.swift`, `SilliBrain.swift` (legacy alias
deprecation), `ContentView.swift` (commands), persistence under
`Application Support/SiliconStudio/memory/`.

**Disposition used.** StateTune (Reference — schema + poisoning tests),
Self-Improvement Memory (Reference — failure-retention pattern),
icarus-memory-infra (Linkable — persistence schema), remnic
(Reference — scope axis), IC-SELECT (Reference — categorized retrieval).

## A2 — Supervisor and specialist agents

**Purpose.** Replace the single-loop orchestrator prompt with a
supervisor that decomposes requests into typed steps executed by
specialist workers, each with a declared context budget and recovery
policy.

**Agent roster (v1.4):**

| Agent | Responsibility | Consumes | Produces |
|---|---|---|---|
| `requirements` | prompt → structured spec + feature checklist | user text, memory | `RequirementSet` proposal |
| `constraints` | spec → KG-derived electrical/DFM constraints | KG, memory | `ConstraintSet` proposal |
| `placement` | constraints → placement plan | project, DRC | `PlacementProposal` |
| `routing` | placement → route plan (or freerouting handoff) | project, router | `RouteProposal` |
| `verification` | run engines, collect findings | engines (§A6) | `FindingSet` |
| `datasheet` | MPN → KG facts, provenance, alternates | KG, catalog, JLC | `PartDossier` proposals |
| `synthesis` | spec → element candidates (§E3/E4) | SynthesisBroker | `CandidateSet` |
| `critic` | evaluate loop iterations, decide repair/reject/accept-for-review | verifier+engines outputs | `CritiqueDecision` |

**Message contract.** `AgentMessage { schemaVersion, runID, stepID,
fromAgent, toAgent (always "supervisor"), kind, payload, evidenceRefs,
contextTokensUsed, producedAt }`. Workers emit messages only to the
supervisor; the supervisor is the sole router. Static check: no
worker→worker message type exists in the schema.

**Supervisor plan.** `SupervisorPlan { id, requestText, steps:
[PlanStep], budgets: PlanBudgets, status, recoveryLog }` where
`PlanStep { id, agent, inputRefs, expectedOutput, status,
attempts, contextBudgetTokens }` and `PlanBudgets { maxSteps,
maxSimCalls, maxWallClockSeconds, maxContextTokensPerAgent }`.

**Context budgets.** Per-agent ceilings declared in a versioned roster
table (`agent-roster.json`): e.g. `datasheet` 8k tokens, `critic` 12k,
`requirements` 6k. Exceeding the ceiling triggers **compaction**
(drop oldest evidence refs, keep citations) or **handoff** (split step
into sub-steps); the supervisor never resolves saturation by growing the
prompt.

**Recovery policy.** Per step: `retry` (≤2, with degraded input —
e.g. retry without optional memory context) → `degrade` (mark step
`degraded`, continue with warnings surfaced) → `abort` (plan terminates
with `rejected, reason`). Budget exhaustion at plan level aborts with a
defined outcome, never a hang.

**LLM boundary.** Agents reason and phrase proposals; every pass/fail
decision cites an engine (§A6) or oracle (§E6) result. An agent that
cannot ground a claim in evidence emits `confidence: low` +
`evidenceRefs: []` — the acceptance gate treats ungrounded proposals as
non-committable.

**Acceptance criteria.**
- AC-A2.1: trace test — every request produces a `SupervisorPlan`; each
  executed step routes to exactly one worker. (binary)
- AC-A2.2: static check — no `toAgent` value other than `"supervisor"`
  appears in worker-emitted messages (schema + test). (binary)
- AC-A2.3: injected worker failure (fixture) → defined recovery
  (retry/degrade/abort) within plan budget; outcome recorded. (binary)
- AC-A2.4: per-agent context ≤ declared ceiling in all fixture runs.
  (binary, instrumentation test)
- AC-A2.5: context-saturation fixture → recovery via handoff/compaction,
  prompt size never exceeds ceiling. (binary)
- AC-A2.6: plan + every message persisted under `agents/runs/<runID>/`
  with schema versions. (binary)

**Offline behavior.** The supervisor and deterministic workers (placement
heuristics, engine wrappers) run fully offline. LLM-backed reasoning
steps degrade to rule-based templates when no model is configured —
same pattern as today's synthesizer fallback.

**Determinism.** Plan structure is deterministic given request + roster
version + memory/KG versions (recorded in `PlanBudgets`/run record).
LLM phrasing is non-deterministic → reproducibility record captures
model version + prompt-template version + seed where the backend
supports it.

**File ownership.** `SiliconStudio/Agents/AgentModels.swift`,
`Supervisor.swift`, `AgentRoster.swift` (workers: one file per agent or
grouped `Workers.swift`), `SiliconStudio/AgentRuntime.swift` (message
bus = in-process actor queue; no worker↔worker channel exists).

**Disposition used.** AnalogAgent (Sidecar — optional analog worker
backend), HPE/NC State flow (Reference — light-coupling), Siemens Fuse
(Reference — context-saturation mitigation), Synopsys AgentEngineer
(Reference — shared-memory pattern), AaLLM (Reference — critic/evaluator
loop shape), circuitron (Sidecar — pipeline reference).

## A3 — Component knowledge graph

**Purpose.** Promote the flat `PinDatabase` (~65 families) into a
versioned, provenance-carrying graph of component facts — the sole
retrieval source for the `constraints` agent and the semantic verifier.

**Schema.** `KGFact { id, schemaVersion, subject (MPN|family|pin-ref),
predicate, object, unit?, provenance: KGProvenance, confidence,
validFrom, validTo?, graphVersion }` where `KGProvenance { source
(datasheet|vendor|user|inference), sourceRef (URL|doc page|file),
extractedBy (parser|human|agent), extractorVersion }`. Fact categories:
`pin-role`, `electrical-limit` (V/I/temperature), `operating-condition`,
`reference-motif` (e.g. "RESET → RC pull-up + switch to GND"),
`isolation-boundary`, `package-geometry`.

**Versioning.** `graphVersion` increments on any fact insert/update/
invalidate. Every retrieval result records the `graphVersion` it was
read at. Ingestion is append-only with `validTo` tombstones — history is
never rewritten (supports §T2 invalidation).

**Ingestion path.** (a) `PinDatabase` entries migrate into `pin-role` +
`package-geometry` facts with `provenance.source = "pin database v<N>"`;
(b) datasheet PDFs/pages via the `datasheet` agent → structured facts
with page citations; (c) user corrections via `kg correct <fact>`.
Every fact carries provenance at write time — unprovenanced writes are
rejected (same rule as §A1).

**Query interface.** `KGQuery { subject?, predicates[], asOfVersion? }`
→ `KGResult { facts, citations, graphVersion, confidence }`. Deterministic
ordering (predicate, subject, id). Retrieval precision measured against
the same labeled fixture set as memory (AC-A1.3 threshold applies).

**Acceptance criteria.**
- AC-A3.1: every fact carries non-empty provenance. (store invariant,
  binary)
- AC-A3.2: fixture query "ESP32-S3 GPIO0 role" returns fact + datasheet
  citation. (binary)
- AC-A3.3: every `KGResult` records `graphVersion`. (binary)
- AC-A3.4: retrieval precision@5 ≥ 0.8 on labeled fixture set. (numeric)
- AC-A3.5: `graphVersion` bump on any mutation; stale-version reads are
  detectable by callers. (binary)
- AC-A3.6: PinDatabase migration produces facts for all ~65 families
  with `source = "pin database"`. (binary, migration test)

**Offline behavior.** Fully local (SQLite + JSON export). Datasheet
re-ingestion works offline for already-downloaded PDFs; fetching new
datasheets is online-optional.

**Determinism.** Query results deterministic given graph version;
version pinning makes every downstream artifact reproducible.

**File ownership.** `SiliconStudio/KnowledgeGraph.swift` (store+query),
`SiliconStudio/KGIngestor.swift` (PinDatabase migration + datasheet
parser), `PinDatabase.swift` (becomes a read-through cache over KG facts
— public API unchanged for v1.2 callers).

**Disposition used.** PCBSchemaGen (Reference — graph schema +
isomorphism pattern), PCBgen/Open_Forge (Reference — unified IR +
provenance-per-fact), IC-SELECT (Reference — categorized retrieval),
Datasheets as data (user-supplied, not a repo).

## A4 — Semantic verifier

**Purpose.** After structural DRC passes, verify *semantic* correctness:
is RESET wired to a reset circuit, is the isolation boundary respected,
does each pin's role match the datasheet?

**Inputs.** Pin map (`ElectricalNet`s + `fromPin`/`toPin`), KG facts
(§A3), `ConstraintSet` (from `constraints` agent), `MotifLibrary`
(reference-circuit patterns, e.g. "I2C SDA needs pull-up", "USB-C CC
needs 5.1kΩ to GND", "RESET needs RC + button").

**Two modes:**

1. **Deterministic (offline, mandatory).** Graph subgraph matching:
   required motifs are compiled to small graph patterns; the design's
   connectivity+KG-annotated graph is matched. Findings cite the KG fact
   + motif ID + datasheet page. This is the pass/fail source.
2. **LLM consensus (online, augmenting).** Pin-by-pin checklist review
   by an LLM, N≥3 runs, majority-vote per pin; disagreements →
   `confidence: low` findings for human review. Never the sole pass/fail
   source — it can only *add* findings the deterministic mode missed or
   downgrade confidence, never clear a deterministic failure.

**Findings.** `VerifierFinding { id, schemaVersion, kind
(pin-role|motif|isolation|operating-condition), subjectRef, claim,
evidenceRefs (KG fact ids + datasheet citations), confidence,
suggestedFix?, mode (deterministic|llm-consensus), verifierVersion,
producedAt }`. **Findings are proposals — they never mutate the
project.**

**Acceptance criteria.**
- AC-A4.1: offline mode detects ≥85% of seeded semantic errors on the
  fixture set (`Tests/Fixtures/semantic-errors.json`, ≥20 cases:
  RESET floating, I2C without pull-up, 3V3 pin on 5V rail, isolation
  violation, wrong pin role). (numeric)
- AC-A4.2: false-positive rate ≤10% on the clean fixture set. (numeric)
- AC-A4.3: every finding cites ≥1 KG fact + ≥1 provenance source.
  (binary, store invariant)
- AC-A4.4: project hash identical before/after a verifier run.
  (binary, hash test)
- AC-A4.5: LLM-consensus mode (when enabled) cannot clear a
  deterministic finding — only add or downgrade. (binary, policy test)

**Offline behavior.** Mode 1 is fully offline and mandatory. Mode 2 is
skipped with a logged notice when no model is configured.

**Determinism.** Deterministic mode is fully deterministic given KG
version + motif-library version (both recorded per finding). LLM mode
records model version + run count + per-run verdicts in the finding.

**File ownership.** `SiliconStudio/SemanticVerifier.swift`,
`SiliconStudio/MotifLibrary.swift` (seeded reference-circuit patterns),
`SiliconStudio/SemanticFixtures.swift` is test-side only.

**Disposition used.** DRCY (Reference — pin-by-pin consensus pattern),
PCBSchemaGen (Reference — subgraph isomorphism), AnalogAgent
(Sidecar — optional worker backend for LLM mode).

## A5 — Closed-loop design loop

**Purpose.** Replace run-once-and-grade with a bounded
propose → simulate → critique → repair → re-verify loop.

**Loop.** `DesignLoop { id, request, plan (SupervisorPlan §A2),
iterations: [LoopIteration], budgets, status, outcome }` where
`LoopIteration { id, proposalRef, simRuns: [OracleRun/SimulationRun],
criticFindings: [VerifierFinding + engine violations], decision
(repair|reject|accept-for-review), reason, producedAt }`.

**Critic** = semantic verifier (§A4) + DRC + signal integrity +
mechanical analysis. **Evaluator** (the `critic` agent) decides per
iteration: `repair` (bounded fix proposal → next iteration), `reject`
(unsatisfiable → defined outcome), or `accept-for-review` (within
tolerance → present to user; never auto-commits).

**Budgets (defaults, versioned in `loop-policy.json`):**
`maxIterations = 4`, `maxSimCalls = 12`, `maxWallClockSeconds = 120`,
`maxContextTokensPerAgent` per §A2. Oracle calls count against
`maxSimCalls` — element synthesis loops share the same budget pool.

**Recording.** Every iteration persists proposal, sim runs, findings,
decision, reason. The full loop is replayable for audit.

**Acceptance criteria.**
- AC-A5.1: loop terminates within budget on 100% of fixture runs
  (≥15 fixtures incl. satisfiable, borderline, unsatisfiable). (binary)
- AC-A5.2: sim calls ≤ `maxSimCalls` in every run. (binary,
  instrumentation)
- AC-A5.3: every iteration fully recorded. (binary)
- AC-A5.4: unsatisfiable request → `status = rejected` + reason, within
  budget. (binary)
- AC-A5.5: same inputs + same versions (prompt-template, KG, oracle,
  roster) → identical decision sequence. (binary, replay test)

**Offline behavior.** Fully offline — loop scheduling, budgets, and the
deterministic critic are local; LLM proposal steps degrade to templates.

**Determinism.** Decision sequence deterministic given pinned versions;
reproducibility record = {request, plan, versions, iteration log}.

**File ownership.** `SiliconStudio/DesignLoop.swift`,
`SiliconStudio/LoopPolicy.swift`, orchestrator integration in
`AIHardwareOrchestrator.swift` (the existing pipeline becomes the
loop's first iteration — backwards compatible).

**Disposition used.** AaLLM (Reference — tri-agent loop + sim budget),
AnalogAgent (Sidecar — optional proposal backend), knowledge-augmented
PVT sizing (Reference — "retrieval proposes, simulator decides").

## A6 — Deterministic engine hardening

**Purpose.** Close the gaps the source inspection surfaced: engines
must be versioned, bounded, and traceable.

**Changes.**

1. **PinDatabase → KG ingestion path.** All ~65 families' pin facts are
   ingested into the KG (§A3.6) with provenance; `PinDatabase` becomes a
   read-through cache. Every pin fact gains `graphVersion` + provenance.
2. **Electrical repair fixpoint bound + trace.** `ElectricalRepair`
   gains `maxIterations` (default 8, was unbounded-in-principle) and a
   `RepairTrace { action, target, reason, before, after }[]` recorded per
   run — every repair action has a recorded reason (links to the net/
   pin/conflict that motivated it).
3. **Feature augmentation provenance.** `FeatureAugmenter` records
   `augmentationReason` per added block: the prompt clause, requirement,
   or constraint that triggered it — the evidence chain needs a source.
4. **Engine version stamps.** Every engine result carries
   `engineVersion` (semver per engine, bumped on behavior change);
   `DesignVerification` grade embeds all contributing versions.

**Acceptance criteria.**
- AC-A6.1: repair trace non-empty for any run with fixes; each entry has
  a reason string. (binary)
- AC-A6.2: fixpoint bound enforced — a pathological fixture cannot
  exceed `maxIterations`. (binary)
- AC-A6.3: every augmented block cites a prompt clause / requirement /
  constraint ID. (binary, store invariant)
- AC-A6.4: every engine result carries `engineVersion`; grade report
  lists contributing versions. (binary)

**Offline behavior.** Fully offline — all changes are local logic.

**Determinism.** Version stamps make engine behavior auditable;
replay of a repair run reproduces the trace given same input +
`repairVersion`.

**File ownership.** `ElectricalRepair.swift`, `ElectricalValidator.swift`,
`FeatureAugmenter.swift`, `DesignRuleEngine.swift`,
`DesignVerification.swift`, `PinDatabase.swift` (cache layer).

**Disposition used.** None external — internal hardening. KG ingestion
uses §A3.

---

# PART 2 — Evidence, invalidation, and human-in-the-loop trust

## T1 — Evidence chain

**Purpose.** Every accepted design decision, element, memory entry, and
exported artifact carries a resolvable chain back to its justification.

**Model.** `EvidenceChain { id, schemaVersion, subjectRef (artifact id +
kind), links: [EvidenceLink], complete: Bool }` where
`EvidenceLink { kind (datasheet|constraint|simulation|verifier|
acceptance|memory|user-statement), refID, summary, producedAt }`.
Chains are built at acceptance time and stored alongside the artifact;
they are immutable once the artifact is accepted (amendments create a
new chain version, never edit).

**Rules.**
- An artifact without a complete chain (`complete = false`) **cannot be
  exported** — the exporter checks chain completeness per artifact.
- Chain links must resolve: a `simulation` link points to a persisted
  `SimulationRun`/`OracleRun`; a `verifier` link to a persisted
  `VerifierFinding`; an `acceptance` link to an `AcceptanceDecision`.
  Dangling links mark the chain incomplete.
- `evidence <artifact>` command prints the chain as an indented tree
  with each link's provenance summary.

**Acceptance criteria.**
- AC-T1.1: every accepted artifact has `complete = true` chain.
  (store invariant)
- AC-T1.2: artifact with incomplete/dangling chain → export blocked
  with named reason. (binary)
- AC-T1.3: `evidence` output resolves every link (no dead refs on
  fixture set). (binary)

**Offline behavior.** Fully local.

**Determinism.** Chains are append-only records; reproducibility comes
from the linked runs' version pins.

**File ownership.** `SiliconStudio/EvidenceChain.swift`,
`ManufacturingExporter.swift` (export gate), `ContentView.swift`
(`evidence` command).

**Disposition used.** Werkon (Reference — contract/stage lineage),
icarus-memory-infra (Linkable — provenance schema).

## T2 — Invalidation propagation

**Purpose.** When upstream evidence changes, dependent approvals become
stale and must be re-reviewed — silently trusting outdated evidence is
forbidden.

**Dependency graph.** `EvidenceDep { fromRef (evidence artifact id),
toRef (dependent approval/artifact id), kind }` recorded whenever an
acceptance decision consumes evidence (acceptance → links → deps).

**Triggers.** Invalidation fires on: datasheet re-ingest (new
`graphVersion` for affected facts), KG version bump affecting consumed
facts, constraint edit, oracle/engine version change affecting consumed
runs, memory entry quarantine (§A1).

**Propagation.** On trigger: walk `EvidenceDep` from the changed
evidence → mark each dependent approval `stale` with
`staleReason` + `staleSince`. Staleness surfaces in `score`, `review`,
the `stale` command list, and a UI badge. **Stale approvals are blocked
from export** (same gate as §T1 incomplete chains).

**Re-review.** `review <artifact>` on a stale artifact re-runs the
relevant oracle/verifier, produces a new chain version, and clears
staleness only if the new evidence still supports the acceptance.
Auto-accepted artifacts (§T3) are forced back to review on invalidation
— auto-accept never survives an evidence change.

**Acceptance criteria.**
- AC-T2.1: KG version bump → dependent approvals stale within one
  cycle. (binary, fixture)
- AC-T2.2: re-review with unchanged supporting evidence clears staleness
  and records new chain. (binary)
- AC-T2.3: stale approval → export blocked with `staleReason`. (binary)
- AC-T2.4: auto-accepted artifact invalidated → status reverts to
  `pending-review`. (binary)

**Offline behavior.** Fully local — dependency graph is a local index.

**Determinism.** Propagation is deterministic graph traversal;
`staleSince`/reasons recorded for audit.

**File ownership.** `SiliconStudio/Invalidation.swift`,
`EvidenceChain.swift` (dep recording), `ManufacturingExporter.swift`
(export gate extension), `ContentView.swift` (`stale` command + badges).

**Disposition used.** Werkon (Reference — invalidation propagation),
StateTune (Reference — evidence-gated memory lifecycle).

## T3 — Human-in-the-loop trust calibration

**Purpose.** Make trust inspectable and auto-accept explicit, bounded,
and revocable.

**Decision trace.** Every accepted artifact exposes
`DecisionTrace { assumptionsRetained, actionsTaken, reproducibilityRecord,
evidenceChainID, decidedBy, decidedAt }` — the `evidence` command renders
it; the detail card shows a trust badge.

**Auto-accept policy.** `AutoAcceptPolicy { elementClass, enabled,
confirmedBy, confirmedAt, contractVersion, evidenceRequirement }`.
- **Off by default for every class.** Enabling requires an explicit
  confirmation prompt (`trust <class> auto-accept on` → confirm dialog);
  the enablement is recorded with timestamp + contract version.
- When enabled, auto-accept fires only if the candidate's evidence chain
  is complete AND meets the class contract (§E7) — it cites the chain in
  the `AcceptanceDecision.decidedBy = "policy:<class>"`.
- Invalidation (§T2) reverts auto-accepted artifacts to review.

**Acceptance criteria.**
- AC-T3.1: auto-accept off by default for all classes (fresh install
  fixture). (binary)
- AC-T3.2: enabling requires recorded confirmation. (binary)
- AC-T3.3: every accepted artifact exposes a decision trace with
  assumptions + actions + reproducibility record. (binary)
- AC-T3.4: auto-accept decision cites a complete evidence chain.
  (binary)
- AC-T3.5: invalidation reverts auto-accept → review. (binary, §T2.4)

**Offline behavior.** Fully local — policies are local config.

**Determinism.** Policy + contract versions pinned per decision;
reproducibility record per §E7.

**File ownership.** `SiliconStudio/AutoAcceptPolicy.swift`,
`AcceptanceEngine.swift` (§E7 extension), `ContentView.swift`
(`trust` command + confirmation UI + trace view).

**Disposition used.** StateTune (Reference — memory-poisoning/quarantine
tests inform policy-review tests), Synopsys AgentEngineer (Reference —
shared-memory audit pattern).

---

# PART 3 — Element discovery, synthesis, and engineering

*Sections E1–E8 below are carried from v1.3 unchanged in scope. v1.4
adds: (a) synthesis requests execute as supervisor plans (§A2); (b)
oracle runs feed the design loop's sim budget (§A5) and memory curation
(§A1); (c) accepted elements require evidence chains (§T1) and are
subject to invalidation (§T2) and auto-accept policy (§T3); (d) the
semantic verifier (§A4) may add element-level findings. Command and
data-model deltas are in §4/§5 below.*

## E1 — Element Discovery

**Purpose.** Unified search across all element sources, returning ranked
`ElementCandidate`-shaped records (trust status `Discovered`).

**Data model.** Read-only; produces `ElementHit`:

```swift
struct ElementHit: Codable {
    var schemaVersion: Int = 1
    var source: Source            // .library | .catalog | .custom | .reference
    var refID: String             // element UUID / catalog MPN / custom key
    var name: String
    var elementClass: String      // §0 class string
    var trustStatus: String       // "Discovered" | higher
    var score: Double             // ranking score 0…1
    var summary: String
}
```

**Query grammar** (chat + programmatic):

```
discover <class> <terms…>
discover op-amp low-power 3.3v
discover passive inductor 100nH
```

- `<class>` optional; if absent, all classes searched.
- `<terms>` are free text AND-ed as substring boosts; class keywords
  (`opamp`, `ldo`, `filter`, `inductor`, `transformer`, `matching`) map
  to classes.
- Filters (chat flags): `status:<ladder-rung>`, `class:<class>`,
  `verified` (= status ≥ Verified).

**Ranking.** Deterministic score = 0.5·name-match + 0.3·class-match +
0.2·trust-bonus (`Accepted`/`Published` +0.2, `Verified` +0.1), ties
broken by `refID` lexicographic. No ML ranking in v1.3.

**Dedup.** Hits deduplicated by normalized `(name, elementClass)`;
prefer higher trust status, then library over catalog over custom.

**"No result"** returns the literal string `No elements match "<query>".
Try: discover all`, and `discover all` lists top-20 by trust status.
Online reference sources are **not** queried in v1.3 (offline-first);
the `source == .reference` case exists in the schema for v1.4.

**Offline behavior.** Fully offline — all sources are local.

**Acceptance criteria.**
- AC-E1.1: `discover passive inductor` returns ≥0 hits from library or
  catalog when an inductor element exists; 0-hit path returns exact
  no-result string (binary).
- AC-E1.2: ranking is deterministic — same query twice ⇒ identical
  ordered `refID` list (binary, unit test).
- AC-E1.3: dedup — inserting the same element into library and catalog
  yields exactly one hit (binary).
- AC-E1.4: `status:published` filter returns only Published elements
  (binary).

**File ownership.** `ElementService.swift` (new), `ElementLibrary.swift`
(new), tests in `Tests/LogicTests/main.swift`.

---

## E2 — Element Ingestion (image / datasheet → symbol + footprint)

**Purpose.** Given an image, datasheet page, or MPN, produce *candidate*
symbol+footprint pairs — always proposals, never committed.

**Accepted inputs.**
- `ingest <mpn>` — catalog lookup first; if `RealPartsCatalog` /
  `PinDatabase` has the part, ingestion is a no-op that returns the
  existing pinout as a `Discovered` candidate (fast path, offline).
- `ingest <path>` — local image/PDF file (datasheet page or pin diagram).
  Requires an MLLM backend ⇒ **online/sidecar only**; offline returns
  `Ingestion requires a vision backend — try "ingest <MPN>" instead.`

**Pipeline (SFgen pattern, Reference disposition).**
1. Extract pin tables / pad geometry descriptions (vision backend).
2. Retrieve nearest template from `PinDatabase`/`ComponentLibrary`
   (in-context learning analog).
3. Generate symbol pin list + footprint pad list as separate candidates.
4. Per-field confidence ∈ [0,1] recorded in provenance.

**Proposal-before-commit.** Output is an `ElementCandidate` at status
`Discovered` (or `Generated` if backend-produced). `accept <id>` is
required before the symbol/footprint may join a project netlist or the
library. Symbol and footprint are **separate acceptance units** — a
candidate may accept the symbol and reject the footprint.

**Catalog disagreement.** If ingestion conflicts with an existing
catalog pinout (pin count/names differ), both are preserved; the
candidate's provenance records `conflictsWith: <catalogRef>` and the
review UI shows the diff. Acceptance of a conflicting element requires
explicit user decision — auto-accept policy cannot resolve conflicts.

**Acceptance criteria.**
- AC-E2.1: `ingest <known MPN>` returns a `Discovered` candidate with
  pinout equal to `PinDatabase.pinout(forName:)` (binary).
- AC-E2.2: `ingest <missing file>` offline returns the exact
  vision-backend-required message; no candidate created (binary).
- AC-E2.3: every ingested candidate has `provenance.sourceImage` or
  `provenance.mpn` populated and `confidence` per field ∈ [0,1]
  (numeric range check).
- AC-E2.4: symbol-only acceptance does not publish footprint (binary).

**Offline behavior.** MPN path fully offline; image path requires
vision backend (declared non-offline, allowed by ground rule 4 —
generation backends may be sidecars).

**File ownership.** `ElementIngestor.swift` (new), `ElementService.swift`.

---

## E3 — Analog Topology Synthesis

**Purpose.** `SynthesisRequest` → ordered candidate set for
`analog-block` class (op-amp, LDO, filter, bias, oscillator…).

**Request schema.**

```swift
struct SynthesisRequest: Codable {
    var schemaVersion: Int = 1
    var id: UUID
    var elementClass: String          // "analog-block"
    var targetSpecs: [String: Double] // e.g. ["gbw_hz": 1e6, "supply_v": 3.3]
    var constraints: [String: String] // e.g. ["topology_family": "opamp_5t"]
    var budget: SynthesisBudget?      // maxCandidates, maxOracleRuns
    var preferredBackend: String?     // nil → default offline backend
    var seed: UInt64                  // default: seeded from id
    var createdAt: Date
}
```

**Candidate content.** Each `ElementCandidate` carries:
`topology` (graph: devices + nets as adjacency), `netlist` (SPICE
subcircuit `.subckt`), `values` (component value assignments if the
backend produced them), `specTable` ([spec, target, achieved, margin]),
`seed`, `backend`, `backendVersion`.

**Backend abstraction.**

```swift
protocol SynthesisBackend {
    var name: String { get }          // "template-local", "analoggenie", …
    var version: String { get }
    func isAvailable() -> Bool
    func synthesize(_ req: SynthesisRequest) -> [ElementCandidate]
}
```

Registry probes sidecars at launch (PATH + `~/SiliconStudio/backends/`).
**Minimum viable offline backend — `template-local`:** a deterministic
template library (5-transistor op-amp, NMOS/PMOS LDO, Sallen-Key/
MFB filters, BJT bias) + seeded local search over component values
(E-series ladder, log-uniform perturbation, ≤200 evals/request). This
satisfies ground rule 4: discovery, acceptance, oracle, and a working
synthesizer all function with zero installs.

**ML sidecars (optional).** AnalogGenie (MIT), DiffCkt (MIT), RL-AmpSyn
(MIT) may register as backends producing the same `ElementCandidate`
schema; sidecar I/O is JSON over stdin/stdout. Unavailability never
blocks `template-local`.

**Ranking.** Candidates sorted by oracle-predicted score when oracle
results exist, else by backend-reported `specTable` margin; ties by
`seed`-stable candidate id.

**Acceptance criteria.**
- AC-E3.1: `synthesize analog-block for "opamp gbw 1MHz supply 3.3v"`
  offline returns ≥1 candidate with non-empty `netlist` and `topology`
  (binary).
- AC-E3.2: same `SynthesisRequest` (same seed/backendVersion) ⇒
  byte-identical candidate JSON (determinism, binary).
- AC-E3.3: candidate `specTable` has ≥1 row per `targetSpecs` key
  (numeric completeness).
- AC-E3.4: sidecar backend absent ⇒ synthesis still succeeds via
  `template-local` and `backend == "template-local"` recorded
  (binary, offline test).
- AC-E3.5: `budget.maxCandidates` respected exactly (numeric).

**Offline behavior.** Fully functional offline via `template-local`.

**File ownership.** `SynthesisBroker.swift`, `TemplateBackend.swift`,
`SidecarBackends.swift`, `ElementModels.swift` (new shared models).

---

## E4 — Passive & RF Synthesis

**Purpose.** Define the *contracts* for synthesized passives/RF
structures now; backends are optional sidecars gated on the EM oracle.

**S-parameter conventions.**
- Touchstone 2.0 `.s2p`/`.sNp` files; frequencies in Hz; impedance
  reference 50 Ω unless `R` matrix specifies otherwise.
- Port order = candidate `topology.ports` order; port 1..N names
  (`IN`, `OUT`, `GND`-adjacent signal ports only — grounds are implicit
  return, not ports).
- Stored per candidate as `sparams: { format: "touchstone2", ports: N,
  file: <artifact-id> }`; artifacts live under
  `elements/artifacts/<candidateID>/`.

**Geometry export.** Candidate `geometry` is a JSON description
({primitive: "spiral"|"rect"|"cpw"|…, params: {…}, units: "mm"});
STEP/GDS export is **not** in v1.3 (depends on E8 promotion formats for
mechanical parts only).

**Synthesizer status.** PACOSYT/COmPOSER sidecars may be registered;
because no offline EM oracle exists in v1.3, their outputs enter at
status `Generated` and **cannot** reach `Simulated`/`Verified` (the EM
oracle rung is unsatisfiable offline ⇒ they stall at `Generated` until
an EM oracle ships). This is intentional: unverified EM claims are
worse than none.

**Participation in design flow.** An accepted `passive`/`rf-structure`
element contributes: BOM line (kind `.passive`/`.radio`), placement
footprint from `geometry.boundingBox`, DRC participation via its
pads/keepout, SI via its S-parameter file (v1.4 SignalIntegrity hook —
in v1.3 the S-param file is stored and referenced, not yet consumed by
the SI engine).

**Acceptance criteria.**
- AC-E4.1: Touchstone parser validates header (`!` comments, `[Number
  of Ports]`, `[Reference]`) and rejects malformed files with a typed
  error (binary + numeric: ≥3 fixture files).
- AC-E4.2: a `Generated` passive candidate cannot transition to
  `Simulated` without an `OracleRun` of type `em-sparams` (binary).
- AC-E4.3: accepted passive appears in BOM with quantity and a
  `.s2p` reference in its exports list (binary).
- AC-E4.4: geometry JSON round-trips through Codable unchanged
  (binary).

**Offline behavior.** Contracts + discovery + acceptance fully
offline; synthesis sidecars optional; EM oracle absent ⇒ status capped
at `Generated` (documented, tested).

**File ownership.** `ElementModels.swift`, `Touchstone.swift` (new),
`ElementLibrary.swift`.

---

## E5 — Device-Level Design (flagged, roadmap-leaning)

**"Device element" definition (v1.3).** A `device`-class element models
semiconductor device behavior (compact model card: I–V/C–V tables or
BSIM-style parameters + extraction provenance). It is **not** a
SPICE subcircuit black box — it carries physical model data so
corners/scaling can be re-evaluated.

**Oracle.** TCAD (Sentaurus-class) or compact-model extraction —
neither is offline-available. The `OracleType` enum reserves
`.tcad`; no implementation ships in v1.3.

**Flag.** `device` class is hidden unless
`UserDefaults["silli.deviceElements"] == true`. Even then, synthesis
returns `roadmap` status with message: `Device elements require a TCAD
oracle — see Roadmap (v1.4+).`

**Roadmap trigger.** E5 moves into scope when **all** hold: (a) an
open TCAD-compatible simulator path exists (e.g., DEVSIM-class) that
runs offline on Apple Silicon, (b) a compact-model schema is frozen in
`ElementModels`, (c) ≥1 Reference-disposition dataset (e.g.,
llm4tcad_flow MIT baselines) validates the oracle end-to-end. Until
then: specification only.

**Acceptance criteria.**
- AC-E5.1: `device` class absent from `discover` results and rejected
  by `synthesize` with the roadmap message when flag is off
  (binary).
- AC-E5.2: flag on ⇒ `synthesize device …` returns roadmap-status
  candidate, never `Generated` (binary).

**File ownership.** `ElementModels.swift` (enum case only),
`ElementService.swift` (flag gate). No simulator code.

---

## E6 — Simulation Oracle

**Purpose.** Unified, versioned verification producing `OracleRun`
evidence required for the `Simulated`/`Verified` rungs.

**Oracle types.**

```swift
enum OracleType: String, Codable {
    case spiceTransient = "spice-transient"   // ngspice or C++ fallback
    case spiceAC = "spice-ac"                  // ngspice .ac (v1.3 new)
    case emSParameters = "em-sparams"          // Touchstone compare — v1.4
    case tcad                                 // reserved, unimplemented
}
```

**Version pinning.** `OracleRun` records `oracleType`, `version`
(e.g., `"ngspice-47"`, `"cpp-sim-1.0"`, `"sparam-eval-1.0"`),
`conditions` (see below), `results`, `pass`, `artifacts[]`, `ranAt`.
Version strings come from tool detection (`NgspiceRunner` already
reports binary presence; extend to capture `--version`).

**Condition sets.**
- SPICE: `corners: ["typ","min","max"]` → supply voltage ±10%,
  temperature 27 °C nominal only in v1.3 (PVT temperature corners are
  v1.4 — ngspice deck supports it, scheduling doesn't).
- EM: `sweep: {startHz, stopHz, points}` — defined, unimplemented until
  an EM oracle ships.
- Each condition set is hashed (SHA-256 of canonical JSON) into
  `OracleRun.conditionsHash` for reproducibility.

**Pass/fail.** Oracle returns `OracleResult { metric, target, achieved,
margin, pass }` per spec row; candidate passes iff all rows pass.
Failures are recorded, not fatal — they feed the acceptance contract
(§E7) and may trigger one bounded repair loop (§below).

**Artifact storage.** Netlists, wrdata/plots, and S-param comparisons
stored under `elements/artifacts/<oracleRunID>/`; referenced by id,
never inlined.

**Feedback.** SPICE failure on a `Generated` candidate ⇒ status stays
`Generated` with `lastOracleRun` attached; the synthesizer may be
re-invoked with `constraints.feedback = <failed metrics>` once
(max 1 repair loop per request, recorded). Hard reject only on
malformed netlist (oracle error, not fail).

**Acceptance criteria.**
- AC-E6.1: oracle run on a candidate SPICE deck produces `OracleRun`
  with non-empty `results` and `version` populated (binary).
- AC-E6.2: identical candidate + identical oracle version + identical
  `conditionsHash` ⇒ identical `pass` outcome (determinism, binary).
- AC-E6.3: candidate cannot reach `Simulated` without ≥1 passing
  `OracleRun` of an applicable type (state-machine enforced, binary).
- AC-E6.4: offline with no ngspice ⇒ `spice-transient` falls back to
  built-in C++ engine and `version == "cpp-sim-1.0"` (binary).

**Offline behavior.** SPICE oracle fully offline (ngspice optional,
C++ fallback guaranteed).

**File ownership.** `OracleRunner.swift`, `ElementModels.swift`;
reuse `NgspiceRunner`, C++ `SimulationEngine`.

---

## E7 — Acceptance Contract & Provenance (specified early — it gates E1–E6)

**Purpose.** The trust ladder's enforcement layer. Specified before
E1–E6 implementation because every other module emits candidates that
must pass through it; ordering justification: contracts define the
status-transition rules the state machine in `ElementCandidate.status`
requires.

**Trust ladder transitions.**

| From → To | Entry condition |
|---|---|
| — → `Discovered` | Hit from E1/E2 ingestion |
| `Discovered` → `Generated` | Backend produced netlist/geometry (E3/E4) |
| `Generated` → `Simulated` | ≥1 `OracleRun` recorded (pass or fail — run exists) |
| `Simulated` → `Verified` | All contract criteria pass (below) |
| `Verified` → `Accepted` | `AcceptanceDecision` = accept (manual or policy) |
| `Accepted` → `Published` | `publish <id>` — writes to `ElementLibrary` |

Regression is forbidden: status never decreases; rejection sets
`decision = reject` but retains achieved status for audit.

**AcceptanceContract (per class, versioned).**

```swift
struct AcceptanceContract: Codable {
    var schemaVersion: Int = 1
    var elementClass: String
    var contractVersion: Int           // bump on criterion change
    var criteria: [Criterion]          // e.g. .oraclePassAll, .specMargin(0.1)
    var thresholds: [String: Double]   // criterion → threshold
    var defaultPolicy: Policy          // .manual | .autoAcceptIfVerified
}
```

**Default contracts (v1.3).**

| Class | Criteria (all must hold) | Thresholds | Default policy |
|---|---|---|---|
| `analog-block` | oraclePassAll; specMargin ≥ 10% on every target; netlist parses; no pin-class violations vs PinDatabase | margin 0.10 | `.manual` |
| `passive` | geometry valid; sParam file present IF status ≥ Simulated; DRC-clean footprint | — | `.manual` |
| `rf-structure` | same as passive + port count matches topology | — | `.manual` |
| `device` | (roadmap) | — | `.manual` |

Auto-accept exists but is **off by default**; enabling it is per-class,
per-user, recorded in `AcceptanceDecision.decidedBy = .policy` with the
policy version. No silent acceptance, ever.

**Rejection.** `reject <id> [reason]` records `AcceptanceDecision`
with optional free-text reason (≤280 chars, stored verbatim).
Rejection does not delete the candidate — audit trail preserved.

**Reproducibility record.** Every `AcceptanceDecision` embeds
`synthesisLineage { requestID, backend, backendVersion, seed,
oracleVersions[] }` plus `conditionsHash`es of all oracle runs — an
accepted element can be re-derived exactly.

**Provenance extension.**

```swift
struct SynthesisLineage: Codable {
    var requestID: UUID?
    var backend: String?
    var backendVersion: String?
    var seed: UInt64?
    var oracleVersions: [String]
    var conditionsHashes: [String]
}
// Provenance gains: var synthesisLineage: SynthesisLineage?
```

**Acceptance criteria.**
- AC-E7.1: state machine rejects illegal transitions (e.g.,
  `Discovered → Verified`) with typed error (binary, exhaustive over
  the 6-rung ladder).
- AC-E7.2: `accept` on a candidate failing contract criteria is
  rejected unless `decidedBy == .user` AND user confirms override —
  override is allowed but recorded as `override: true` (binary).
- AC-E7.3: auto-accept policy disabled by default; enabling requires
  explicit per-class flag (binary).
- AC-E7.4: every `AcceptanceDecision` round-trips all lineage fields
  (binary Codable test).
- AC-E7.5: `score`/`review` surfaces each element's trust status
  (binary — status string appears in review output).

**Offline behavior.** Fully offline — contracts are data, decisions
are local.

**File ownership.** `AcceptanceEngine.swift`, `ElementModels.swift`,
`ElementService.swift`.

---

## E8 — Element Library & Export

**Purpose.** Accepted elements become versioned first-class library
entries usable by the rest of the app.

**Library schema.**

```swift
struct Element: Codable {
    var schemaVersion: Int = 1
    var id: UUID
    var candidateID: UUID
    var version: Int                  // monotone per element lineage
    var name: String
    var elementClass: String
    var libraryEntry: LibraryPayload  // symbol pins | geometry | subckt
    var exports: [ExportRef]          // kicad-symbol, kicad-footprint,
                                      // spice-model, sparams, step?
    var status: String                // "Published" (+ "Deprecated")
    var supersedes: UUID?
    var deprecatedBy: UUID?
    var acceptanceID: UUID            // → AcceptanceDecision
    var publishedAt: Date
}
```

**Versioning/deprecation.** Re-accepting a modified candidate creates
`version+1` with `supersedes` pointing at the prior `Element.id`;
`publish` of a superseding element marks the old `deprecatedBy`. Old
versions remain readable (audit) but resolve to latest by default.

**Promotion.** `publish <id>` requires status `Accepted`; writes
`Element` to `ElementLibrary`, emits export artifacts, and — only then —
the element may be referenced by name in prompts/netlists/BOM.

**Flow into design.** Published elements appear in:
- `discover` results at trust `Published` (top-ranked);
- component placement as a multi-pin `BOMItem`-like footprint when a
  prompt references the element name (v1.3: placement + BOM + DRC
  participation; schematic-symbol rendering reuses existing pin
  renderer);
- simulation via the element's SPICE subckt / S-param file;
- exports: KiCad `.kicad_sym`/`.kicad_mod` snippets appended to the
  export bundle as `elements/<name>.kicad_sym` etc. when the element is
  used in the project.

**User edits.** Editing a published element's values creates a new
candidate (`source: .library-edit`) that must re-pass oracle +
acceptance before superseding — no in-place mutation of published
artifacts.

**Acceptance criteria.**
- AC-E8.1: `publish` on non-Accepted candidate fails with typed error
  (binary).
- AC-E8.2: published element appears in `discover` and `elements`
  listings with status `Published` (binary).
- AC-E8.3: element used in a project produces a BOM line and a
  `.kicad_sym` export artifact (binary).
- AC-E8.4: supersede chain preserves all versions; `elements <name>`
  shows version history (binary).
- AC-E8.5: library file round-trips; corrupt JSON → typed load error,
  never crash (binary).

**Offline behavior.** Fully offline — library is local JSON.

**File ownership.** `ElementLibrary.swift`, `ElementService.swift`,
`ManufacturingExporter.swift` (artifact emission).

---

## 4. Command surface (v1.3 + v1.4)

All commands are chat-parsed in `handleChat`'s ordered chain **before**
the generic fallthrough, and registered in the command manifest +
`help` output + palette. Manifest parity is enforced by the F9 parity
test pattern (extended — see TESTPLAN §commands). New-in-v1.4 commands
are marked †.

| Command | Form | Behavior | Offline? |
|---|---|---|---|
| `discover` | `discover [class] <terms>` | E1 search; prints ranked hits | ✅ |
| `synthesize` | `synthesize <class> for <spec>` | E3/E4 request → candidate set; prints ids + statuses | ✅ (template backend) |
| `candidates` | `candidates` / `candidates <requestID>` | list recent requests / inspect set | ✅ |
| `simulate` | `simulate candidate <id>` | run applicable oracle(s); prints OracleRun summary | ✅ (spice) |
| `accept` | `accept <id>` | E7 decision; enforces contract | ✅ |
| `reject` | `reject <id> [reason]` | E7 rejection with reason | ✅ |
| `publish` | `publish <id>` | E8 promotion to library | ✅ |
| `elements` | `elements` / `elements <class>` | list library by class/status | ✅ |
| `ingest` | `ingest <mpn\|path>` | E2 ingestion → candidate | MPN ✅ / image needs vision backend |
| `element-status` | `element-status <id>` | print trust-ladder position + lineage | ✅ |
| `memory` † | `memory` / `memory add <fact>` / `memory forget <id\|scope>` | typed, evidence-gated, scope-aware (§A1) | ✅ |
| `curate` † | `curate` | distill recent runs/decisions → playbook proposals (§A1) | ✅ |
| `agents` † | `agents` | show agent roster + supervisor's last plan (§A2) | ✅ |
| `kg` † | `kg <query>` | query knowledge graph with citations (§A3) | ✅ |
| `verify semantic` † | `verify semantic [<ref>]` | run semantic verifier (§A4) | ✅ (deterministic mode) |
| `loop` † | `loop <request>` / `loop status` | start / inspect bounded design loop (§A5) | ✅ |
| `ingest schematic` † | `ingest schematic <file>` | schematic → netlist graph (§A4 inputs) | heuristic offline; VLM online-optional |
| `evidence` † | `evidence <artifact>` | show evidence chain + decision trace (§T1/T3) | ✅ |
| `stale` † | `stale` | list approvals invalidated by upstream changes (§T2) | ✅ |
| `trust` † | `trust <class> auto-accept on\|off` | per-class auto-accept policy, off by default (§T3) | ✅ |
| `remember`/`forget`/`prefs` † | (existing forms) | **deprecated aliases** → typed memory (§A1 migration) | ✅ |

**Fall-through.** Unknown element/agent commands fall through to the
existing generic chat/LLM path unchanged. Commands with missing args
print usage strings, never mutate state.

**Existing-command interactions.**
- `add <part>` unchanged — it places catalog parts; element placement
  uses `use element <name>`.
- `verify`/`score`/`review` gain a per-element trust-status section
  (E7) **and** a staleness section (§T2) and decision-trace link (§T3).
- `export` bundle gains `elements/` artifact dir when project uses
  published elements (E8); export is **gated** on evidence-chain
  completeness (§T1) and staleness (§T2).
- `remember`/`forget`/`prefs` continue to work, now writing typed
  `MemoryEntry`s (§A1) — behavior-compatible, storage upgraded.

---

## 5. Data-model additions (schema-versioned)

All types `Codable`, `schemaVersion: Int = 1`, persisted under
`~/Library/Application Support/SiliconStudio/elements/`. Migration rule:
unknown `schemaVersion` → load best-effort with defaults + log warning;
never crash (matches v1.2 archive convention).

| Type | Fields (minimum) | Persistence |
|---|---|---|
| `SynthesisRequest` | §E3 | `requests/<id>.json` |
| `ElementCandidate` | §below | `candidates/<id>.json` |
| `OracleRun` | §E6 | `oracle-runs/<id>.json` |
| `AcceptanceContract` | §E7 | `contracts/<class>.json` (seeded defaults) |
| `AcceptanceDecision` | §E7 + decidedBy policy ref (§T3) | `decisions/<id>.json` |
| `Element` | §E8 | `library.json` (array, versioned doc) |
| `ElementHit` | §E1 | transient (not persisted) |
| `SynthesisLineage` | §E7 | embedded in `Provenance` |
| `MemoryEntry` †v1.4 | §A1 | `memory/entries/<id>.json` + `memory/index.sqlite` |
| `AgentMessage` † | §A2 | `agents/runs/<runID>/messages.jsonl` |
| `SupervisorPlan` † | §A2 | `agents/plans/<id>.json` |
| `PlanStep`/`PlanBudgets` † | §A2 | embedded in `SupervisorPlan` |
| `KGFact`/`KGProvenance`/`KGResult` † | §A3 | `kg/facts.sqlite` + `kg/versions.json` |
| `VerifierFinding` † | §A4 | `verifier/findings/<id>.json` |
| `Motif` † | §A4 | `verifier/motifs.json` (seeded, versioned) |
| `DesignLoop`/`LoopIteration` † | §A5 | `loops/<id>.json` |
| `SimulationRun` † | §A5/A6 | `runs/sim/<id>.json` (engines' persisted results) |
| `RepairTrace`/`AugmentationReason` † | §A6 | embedded in engine results |
| `EvidenceChain`/`EvidenceLink`/`EvidenceDep` † | §T1/T2 | `evidence/chains/<id>.json` + `evidence/deps.json` |
| `StalenessRecord` † | §T2 | embedded in approval + `evidence/stale.json` |
| `AutoAcceptPolicy` † | §T3 | `policies/auto-accept.json` |
| `DecisionTrace` † | §T3 | embedded in `AcceptanceDecision` |
| `SchematicGraph`/`SchematicEdge` † | §4 ingest | `schematics/<id>.json` |

All types `Codable`, `schemaVersion: Int`, unknown-version → best-effort
defaults + warning (v1.2 convention). Migrations: (a) `SilliMemory.facts`
→ `MemoryEntry(kind: preference, source: user-stated)` on first launch;
(b) `PinDatabase` → KG `pin-role`/`package-geometry` facts (§A3.6);
(c) `DesignTimeline` unchanged (session undo, not memory) + optional
`memoryEntryIDs` links; (d) v1.3 `elements/` tree unchanged — element
records gain optional `evidenceChainID`/`autoAcceptPolicyVersion` fields
with decode-if-absent defaults.

```swift
struct ElementCandidate: Codable {
    var schemaVersion: Int = 1
    var id: UUID
    var requestID: UUID?
    var source: String              // "discovered"|"generated"|"ingested"|"library-edit"
    var elementClass: String
    var name: String
    var topology: TopologyGraph?    // devices + nets adjacency
    var netlist: String?            // .subckt text
    var geometry: ElementGeometry?
    var sParams: SParamRef?
    var values: [String: Double]?
    var specTable: [SpecRow]
    var confidence: [String: Double]// per-field, E2
    var provenance: Provenance      // extended (§E7)
    var status: String              // trust ladder rung
    var oracleRuns: [UUID]
    var lastOracleRun: UUID?
    var backend: String?
    var backendVersion: String?
    var seed: UInt64?
    var conflictsWith: String?      // E2 catalog-disagreement ref
    var createdAt: Date
}
```

`Provenance` (v1.2 type) gains `synthesisLineage: SynthesisLineage?`
and `sourceImage: String?` / `sourceMPN: String?` for E2.

---

## 6. Cross-cutting requirements (v1.4)

1. **Provenance & lineage** on every element and exported artifact —
   exports embed `X-SiliconStudio-Provenance:` headers/comments where
   the format allows (kicad_sym comments, s2p `!` comments).
2. **Proposal-before-commit** enforced in A2/A4/A5/E2/E3/E4/E5 — the
   acceptance gate (§E7 + §T3) is the only path into
   `Accepted`/`Published`; agents and verifiers only propose.
3. **Evidence-gated everything** — memory entries, KG facts, verifier
   findings, loop iterations, and accepted elements all carry provenance
   + confidence; ungrounded writes rejected at the store boundary (§A1,
   §A3).
4. **LLM reasons; engines decide** — stated in every agent section;
   pass/fail cites §A6 engines or §E6 oracles only.
5. **Offline-first** per §3 table + per-section offline notes; sidecar
   absence is a first-class, tested condition — never an error.
6. **Determinism & reproducibility** — seed + backendVersion +
   oracleVersion + KG version + engine versions + prompt-template
   version recorded; reproduction test mandatory per backend/loop.
7. **License boundary** — `RESEARCH-DISPOSITION.md` +
   `REPO-DISPOSITION.md` are normative; CI grep test asserts no
   Reference-repo code/data is vendored and no copyleft is linked.
8. **Trust ladder & staleness visible** — `elements`, `candidates`,
   `score`, `review`, `stale`, and detail cards render status +
   staleness + decision traces.
9. **Reproducibility records first-class** — `element-status <id>` and
   `evidence <artifact>` print full lineage blocks.
10. **No silent acceptance / no silent trust** — `.manual` default;
    policy auto-accept is per-class opt-in with recorded confirmation,
    cites its evidence chain, and is revoked by invalidation (§T2/T3).
11. **Context-budget discipline** — every agent has a declared ceiling;
    saturation recovered via handoff/compaction, never prompt growth
    (§A2).
12. **Backwards compatibility** — `remember`/`forget`/`prefs` work as
    deprecated aliases; `PinDatabase` API unchanged (KG read-through);
    `DesignTimeline` unchanged; v1.3 element commands unchanged.

---

## 7. File map (v1.3 + v1.4 additions)

| File | Responsibility |
|---|---|
| `SiliconStudio/DesignMemory.swift` † | A1 store, evidence-gated writes, quarantine, index |
| `SiliconStudio/MemoryCurator.swift` † | A1 curation → playbook proposals |
| `SiliconStudio/Agents/AgentModels.swift` † | A2 `AgentMessage`, `SupervisorPlan`, `PlanStep` |
| `SiliconStudio/Agents/Supervisor.swift` † | A2 plan decomposition, routing, recovery |
| `SiliconStudio/Agents/AgentRoster.swift` † | A2 worker registry + context ceilings |
| `SiliconStudio/Agents/Workers.swift` † | A2 specialist workers (propose-only) |
| `SiliconStudio/AgentRuntime.swift` † | A2 in-process message bus (supervisor↔workers only) |
| `SiliconStudio/KnowledgeGraph.swift` † | A3 fact store, versioning, query |
| `SiliconStudio/KGIngestor.swift` † | A3 PinDatabase migration + datasheet parser |
| `SiliconStudio/SemanticVerifier.swift` † | A4 deterministic subgraph-match verifier |
| `SiliconStudio/MotifLibrary.swift` † | A4 seeded reference-circuit patterns |
| `SiliconStudio/DesignLoop.swift` † | A5 bounded loop + iteration records |
| `SiliconStudio/LoopPolicy.swift` † | A5 budgets (iterations/sim-calls/wall-clock) |
| `SiliconStudio/EvidenceChain.swift` † | T1 chains + links + dep graph |
| `SiliconStudio/Invalidation.swift` † | T2 propagation + staleness |
| `SiliconStudio/AutoAcceptPolicy.swift` † | T3 per-class policy + confirmation |
| `SiliconStudio/SchematicGraph.swift` † | `ingest schematic` graph model |
| `SiliconStudio/ElementModels.swift` | All §5 Codable types + state machine (v1.3, extended v1.4) |
| `SiliconStudio/ElementService.swift` | Facade: discover/synthesize/candidates/accept/reject/publish/elements |
| `SiliconStudio/ElementLibrary.swift` | Versioned JSON store, supersede/deprecation |
| `SiliconStudio/DiscoveryIndex.swift` | E1 unified query/ranking/dedup |
| `SiliconStudio/SynthesisBroker.swift` | Backend registry + probing |
| `SiliconStudio/TemplateBackend.swift` | Offline analog template + local search |
| `SiliconStudio/SidecarBackends.swift` | JSON-over-stdio adapters (AnalogGenie/DiffCkt/RL-AmpSyn/PACOSYT/COmPOSER/EEschematic/AnalogAgent) |
| `SiliconStudio/ElementIngestor.swift` | E2 MPN fast-path + vision-backend contract |
| `SiliconStudio/OracleRunner.swift` | E6 oracle dispatch, versioning, conditions |
| `SiliconStudio/AcceptanceEngine.swift` | E7 contracts, decisions, auto-accept policy (§T3) |
| `SiliconStudio/Touchstone.swift` | E4 `.s2p` parse/validate/write |
| `SiliconStudio/PinDatabase.swift` | v1.2 API preserved; becomes KG read-through cache (§A3/A6) |
| `SiliconStudio/ElectricalRepair.swift` | A6 fixpoint bound + `RepairTrace` |
| `SiliconStudio/FeatureAugmenter.swift` | A6 `augmentationReason` per block |
| `SiliconStudio/DesignVerification.swift` | A6 engine-version stamps in grade |
| `SiliconStudio/ContentView.swift` | Chat commands (§4) + status/trust/stale UI surfaces |
| `SiliconStudio/ManufacturingExporter.swift` | `elements/` artifacts + §T1/T2 export gate |
| `SiliconStudio/SilliBrain.swift` | A1 legacy `remember`/`forget` alias deprecation |
| `Tests/LogicTests/main.swift` | All TESTPLAN-INTELLIGENCE-AND-ELEMENTS tests |
| `Tests/Fixtures/` | memory-queries, semantic-errors, loop fixtures, schematic samples |
| `Makefile` | TEST_SOURCES += new files |
| `SiliconStudio.xcodeproj/project.pbxproj` | File registration |

---

## 8. Roadmap (v1.5+)

- **Learned reranker** over memory + KG retrieval — depends on §A1/A3
  usage telemetry.
- **Cross-project memory sharing for teams** — depends on §A1 scope
  model + sync protocol.
- **Commercial EDA driver as additional oracle** — depends on §E6
  `OracleType` extension + user-supplied licenses.
- **Photonic element synthesis** — depends on E4 geometry contracts +
  EM/photonic oracle.
- **Device-level TCAD default-on** — depends on offline TCAD path +
  compact-model schema freeze (E5 triggers).
- **Autonomous multi-design campaigns** — depends on §A5 loop +
  §A2 supervisor at campaign scale.
- **S-parameter consumption in SignalIntegrity** — depends on E4
  contracts + E8 library.
- **EM oracle (openEMS/qucsator-class sidecar)** — unlocks E4
  `Simulated`/`Verified` rungs for passives/RF.
- **LLM-consensus semantic verifier as default** — depends on §A4 mode-2
  validation + cost model.
- **Element marketplace / community library** — depends on E8 versioning
  + provenance + evidence chains (§T1).

---

## 9. Definition of done (spec-level)

- `RESEARCH-DISPOSITION.md` complete — ✅ (Step 0, all sources classified).
- Part 1 §A1–§A6 specified per checklist — ✅.
- Part 2 §T1–§T3 specified per checklist — ✅.
- Part 3 E1–E8 carried + v1.4 integration notes — ✅.
- Commands in §4 + manifest parity test defined — ✅ (TESTPLAN §commands).
- Data model schema-versioned with migration notes — ✅ (§5).
- Architecture section shows agent topology, KG, memory, verifier, loop,
  oracle, acceptance gate, evidence chain, element library — ✅ (§2).
- `CHANGELOG-INTELLIGENCE-AND-ELEMENTS.md`, `DECISIONS.md` append,
  `TESTPLAN-INTELLIGENCE-AND-ELEMENTS.md` — ✅ (deliverables).
- Roadmap appendix — ✅ (§8). No unresolved TBDs.
