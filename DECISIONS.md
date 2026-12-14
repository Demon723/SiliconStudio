# DECISIONS — SiliconStudio

Append-only decision log. Format: context → options → choice → rationale.

---

## D-2025-01 — Spec base for v1.3 (reconstruct, don't patch)

**Context.** The v1.3 prompt assumed a v1.2 spec package
(`SiliconStudio-SPEC.md` v1.2, `CHANGELOG-FEATURES.md`, `DECISIONS.md`,
`TESTPLAN-v1.2.md`). Actual state: repo `SPEC.md` v2.1 (verified against
source), Desktop `SiliconStudio-SPEC.md` v1.1, `WAVE0-*` docs referencing
the missing package.

**Options.** (a) Patch repo `SPEC.md` v2.1 in place; (b) reconstruct a
fresh `SiliconStudio-SPEC.md` v1.3 in repo root treating v1.1+v2.1 as
lineage; (c) write to Desktop.

**Choice.** (b) — user-selected "Reconstruct v1.2 package".

**Rationale.** Keeps `SPEC.md` v2.1 as the verified-source snapshot while
giving v1.3 a clean, self-contained spec that implementing engineers can
read without reconciling three version streams. Changelog explicitly
maps v1.2→v1.3.

## D-2025-02 — Offline synthesizer posture: hybrid per class

**Context.** E3 (analog) and E4 (passive/RF) cannot run research ML
models offline. Prompt forced a choice per class.

**Options.** Template+local-search for all; roadmap-only for all;
hybrid.

**Choice.** Hybrid (user-selected): `analog-block` gets a deterministic
`template-local` backend (5 template families + seeded E-series local
search, ≤200 evals); `passive`/`rf-structure` get contracts + optional
sidecars but **no offline synthesizer** — their outputs cap at
`Generated` because no offline EM oracle exists.

**Rationale.** Analog topology spaces are small and enumerable —
templates cover the common cases honestly. Passive/RF correctness is
EM-dominated; a geometry guess without EM verification would violate
the honesty posture that underlies the whole verification stack. Cap
at `Generated` rather than fake `Verified`.

## D-2025-03 — E5 device-level: flag + roadmap

**Context.** TCAD is heavy, commercial-simulator-dependent, and cannot
be offline-first on Apple Silicon today.

**Choice.** Specification only: `device` class defined, `OracleType.tcad`
reserved, class hidden behind `silli.deviceElements` flag, synthesis
returns roadmap status. Move-in triggers enumerated (§E5): offline TCAD
path + frozen compact-model schema + validated oracle end-to-end.

**Rationale.** Matches ground rule 4 (offline-first) — shipping a
TCAD-dependent class in v1.3 would make the flagship promise
("offline-first") false for that class.

## D-2025-04 — Element taxonomy: string classes, not Swift enums

**Context.** Sidecars may introduce element classes; app releases are
infrequent.

**Choice.** `elementClass: String` with a documented constant set
(`analog-block`, `passive`, `rf-structure`, `device`) rather than a
Swift enum.

**Rationale.** Unknown classes degrade to `Reference`-behavior
(discovery-only, manual acceptance) instead than crashing decode. Same
pattern as v1.2 `CustomPart.kind` free-string (G11).

## D-2025-05 — Trust ladder: monotone status, rejection preserves audit

**Choice.** Status never regresses; `reject` records an
`AcceptanceDecision` but does not lower `status`. Illegal transitions
are typed errors, not silent clamps.

**Rationale.** Auditability — a rejected-then-fixed candidate's history
is evidence; silent demotion would hide failed oracle runs that inform
backend quality.

## D-2025-06 — Auto-accept: opt-in per class, never default

**Choice.** `defaultPolicy: .manual` for every class. Auto-accept
requires explicit per-class user enable, is versioned, and every
auto-decision records `decidedBy: .policy` + policy version.

**Rationale.** Ground rule 2 (proposal-before-commit) — automation may
*propose* acceptance criteria but the acceptance act stays visible.
Silent auto-accept would make the trust ladder decorative.

## D-2025-07 — Sidecar I/O: JSON over stdio, probed at launch

**Choice.** All 5 Sidecar-disposition repos integrate as optional local
processes speaking line-delimited JSON on stdin/stdout; `isAvailable()`
probes binary + weights at launch; unavailability silently selects
`template-local`.

**Rationale.** License boundary (ground rule 5) — sidecars never link
into the binary; absence is a tested first-class state, matching the
ngspice/freerouting/kicad-cli optional-integration pattern already in
the codebase.

## D-2025-08 — S-parameter format: Touchstone 2.0 only

**Choice.** `.s2p`/`.sNp`, 50 Ω reference unless `[Reference]` differs,
port order = `topology.ports` order, grounds implicit.

**Rationale.** Touchstone is the only S-param format with universal
tool support (ngspice, scikit-rf, QUCS). Single-format scope keeps the
parser small and testable; other formats are a v1.4 import concern.

## D-2025-09 — Unverifiable repos default to Reference

**Choice.** hwlib-data, dz_parts/ecadlib, SFgen/SFnet, ARCS,
genRF-circuit-diffuser, Princeton pipeline, AgenticTCAD, PKP, TACS-RF —
all classified **Reference** because identity or license could not be
verified (per ground rule 6).

**Rationale.** Conservative default; open questions logged in
`REPO-DISPOSITION.md` for v1.4 re-verification if any become
load-bearing.

---

# v1.4 decisions — Evidence-Gated Intelligence & Element Engineering

## D-2026-01 — Agent roster: 8 specialists, propose-only, supervisor-routed

**Context.** Single-loop orchestrator has no plan, no per-agent context
budget, no recovery policy. Sources: AnalogAgent (Sidecar), HPE/NC State
flow + Siemens Fuse + Synopsys AgentEngineer (Reference — light coupling,
context saturation), AaLLM (Reference — tri-agent loop).

**Options.** (a) keep single loop + add memory; (b) free-form agent
messaging; (c) supervisor + typed specialists with budgets.

**Choice.** (c) — 8 workers (requirements, constraints, placement,
routing, verification, datasheet, synthesis, critic) emitting
`AgentMessage` only to the supervisor; per-agent token ceilings;
retry→degrade→abort recovery.

**Rationale.** Light coupling (supervisor↔workers only) makes the
routing invariant statically checkable (AC-A2.2) and prevents the
worker-to-worker call graph that makes multi-agent systems unbounded.
Context ceilings + handoff/compaction directly address the
context-saturation failure mode seen in long-horizon agent products.

## D-2026-02 — Memory kinds & decay: 5 kinds, evidence-required writes, quarantine not delete

**Context.** Flat `SilliMemory.facts` has no provenance, no failure
retention, no invalidation. Sources: StateTune (Reference — typed
memory + poisoning tests), Self-Improvement Memory (Reference — retain
failures), icarus-memory-infra (Linkable — schema).

**Options.** (a) vector-store memory; (b) append-only log; (c) typed
entries with evidence gate + decay + quarantine.

**Choice.** (c) — `MemoryEntry` with kind/scope/evidence/confidence/
outcome/decay; writes without provenance rejected; contradictions
quarantined (never deleted).

**Rationale.** Evidence-gated writes make retrieval trustworthy by
construction; quarantine preserves audit trail while preventing
poisoned facts from being silently trusted — the StateTune poisoning
test maps directly to AC-A1.5. Decay prevents stale facts from
out-ranking fresh evidence.

## D-2026-03 — KG schema: append-only facts + graphVersion, PinDatabase as cache

**Context.** Pin data is a flat ~65-family table with no provenance, no
limits/motifs/isolation, no versioning. Sources: PCBSchemaGen/PCBgen/
Open_Forge (Reference — schema + provenance-per-fact + isomorphism).

**Options.** (a) extend PinDatabase columns; (b) separate graph DB;
(c) append-only fact store with tombstones + version counter, PinDatabase
becomes read-through cache.

**Choice.** (c) — `KGFact` with subject/predicate/object/provenance/
confidence/validFrom/validTo + `graphVersion`; PinDatabase API
unchanged for v1.2 callers.

**Rationale.** Append-only + tombstones gives invalidation (§T2) a
substrate without rewriting history; keeping PinDatabase as a cache
preserves backwards compatibility (invariant 8) while making the KG the
sole retrieval source for verifier/constraints (AC-A3.x).

## D-2026-04 — Semantic verifier: deterministic subgraph-match mandatory, LLM consensus augment-only

**Context.** Structural DRC can't catch "RESET pin floating" or "I2C
without pull-up". Sources: DRCY (Reference — pin-by-pin consensus),
PCBSchemaGen (Reference — isomorphism).

**Options.** (a) LLM-only verification; (b) deterministic-only; (c)
deterministic mandatory + LLM augment that can't clear failures.

**Choice.** (c) — mode 1 (offline, motif subgraph matching) is the
pass/fail source; mode 2 (online, N≥3 LLM consensus) can only add
findings or downgrade confidence.

**Rationale.** "LLM reasons; engines decide" (invariant 3) — an LLM
verifier that can clear deterministic failures would violate the
boundary. Offline floor is mandatory per ground rules; augment-only
LLM mode gets consensus benefits without trust risk.

## D-2026-05 — Loop budgets: 4 iterations / 12 sim calls / 120s defaults

**Context.** AaLLM pattern needs a simulation-call budget; oracles are
expensive (ngspice runs, SPICE sims). Source: AaLLM (Reference).

**Options.** (a) fixed iteration count; (b) time-only; (c) triple
budget (iterations + sim calls + wall-clock) in versioned policy.

**Choice.** (c) — `loop-policy.json` versioned defaults; oracle calls
count against sim budget shared with element synthesis.

**Rationale.** Sim calls are the scarcest resource (each may spawn
ngspice); bounding them prevents cost runaway while iteration+wall-clock
bounds guarantee termination (AC-A5.1). Versioned policy makes budget
changes auditable.

## D-2026-06 — Auto-accept: off by default, per-class, confirmation-recorded, evidence-citing, invalidation-revoked

**Context.** "No silent trust" requires auto-accept to be explicit,
bounded, and revocable. Sources: StateTune (Reference), Synopsys
AgentEngineer (Reference).

**Options.** (a) no auto-accept ever; (b) global toggle; (c) per-class
policy with confirmation + chain citation + invalidation revocation.

**Choice.** (c) — `AutoAcceptPolicy` per element class, off by default,
enable requires recorded confirmation, decisions cite `decidedBy:
"policy:<class>"` + evidence chain, §T2 invalidation reverts to review.

**Rationale.** Per-class granularity matches real risk differences
(template-synthesized analog blocks vs. EM-unverified passives);
invalidation revocation prevents auto-accept from outliving its
evidence — the core of "no silent trust."

## D-2026-07 — Invalidation: dependency-graph propagation, one-cycle staleness, export-blocked

**Context.** Upstream evidence changes (datasheet re-ingest, KG bump,
constraint edit, oracle version change) must stale dependent approvals.
Source: Werkon (Reference — invalidation propagation).

**Options.** (a) manual re-review only; (b) timestamp-based expiry;
(c) explicit `EvidenceDep` graph + trigger walk + staleness records.

**Choice.** (c) — deps recorded at acceptance; triggers walk the graph;
stale approvals blocked from export; re-review clears with new chain.

**Rationale.** Timestamp expiry can't distinguish "evidence changed"
from "time passed"; the dep graph pinpoints exactly which approvals a
specific change affects — minimal re-review scope, auditable
`staleReason`/`staleSince`.

## D-2026-08 — Element taxonomy & acceptance contracts: carried from v1.3 unchanged

**Choice.** `analog-block` / `passive` / `rf-structure` / `device`
classes, trust ladder, per-class contracts — unchanged from v1.3 §E7.
v1.4 adds evidence-chain + auto-accept-policy requirements on top.

**Rationale.** v1.3 contracts are settled; v1.4 integrates them into the
new architecture rather than reopening (invariant 9).

## D-2026-09 — Synthesis backend abstraction: unchanged; sidecar list extended

**Choice.** `SynthesisBroker` backend registry pattern kept; v1.4 adds
EEschematic (schematic ingestion) and AnalogAgent (analog worker) as
optional sidecars — both MIT-verified. Template-local remains the
offline floor for `analog-block`; `passive`/`rf-structure` remain
contract-only until an EM oracle exists.

**Rationale.** Disposition table governs; permissive licenses verified
via GitHub API; absence degrades gracefully (tested first-class state).

## D-2026-10 — Specification order: memory+KG → verifier+loop → supervisor → Part 2 → Part 3

**Choice.** §A1/§A3 specified before §A4/§A5; §A2 wraps all; §T1–T3
after Part 1; E1–E8 last.

**Rationale.** The verifier consumes KG facts; the loop schedules
verifier+engine calls; the supervisor routes to workers that need
memory+KG contracts defined; evidence/invalidation/policy are defined
over the artifacts all prior parts produce; element engineering depends
on the oracle + acceptance contract + loop budget. Specifying generators
before their acceptance path would produce candidates with no legal
route to `Accepted` — same argument as v1.3's E7-first ordering.
