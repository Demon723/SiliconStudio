# CHANGELOG — Intelligence & Elements (v1.3 → v1.4)

Spec-level changelog for `SiliconStudio-SPEC.md` v1.4. No code shipped —
this records what the specification adds, changes, and migrates.

## New sections

| Section | Capability | Spec ref |
|---|---|---|
| A1 | Typed, evidence-gated design memory (replaces flat prefs + extends timeline linkage) | §A1 |
| A2 | Supervisor + specialist agents (replaces single orchestrator loop) | §A2 |
| A3 | Component knowledge graph (promotes PinDatabase to versioned KG) | §A3 |
| A4 | Semantic verifier (post-DRC meaning checks; deterministic + LLM-consensus modes) | §A4 |
| A5 | Closed-loop design (propose→simulate→critique→repair→re-verify, bounded) | §A5 |
| A6 | Deterministic engine hardening (fixpoint bound, repair trace, augmentation reasons, engine versions) | §A6 |
| T1 | Evidence chain on every accepted artifact; export gate | §T1 |
| T2 | Invalidation propagation; staleness blocks export | §T2 |
| T3 | Human-in-the-loop trust: decision traces + per-class auto-accept | §T3 |

## Sections changed

- **Header/terms** — version 1.3→1.4; 10 new terms defined once
  (agent, supervisor, design memory, knowledge graph, semantic
  verifier, design loop, evidence chain, invalidation, trust
  calibration, + element terms carried).
- **§1 Overview** — rewritten: Level-2 → Level-3 statement, two thrusts,
  9 hard invariants (was 5).
- **§2 Architecture** — replaced "ElementService additions" diagram with
  the full intelligence-flow diagram (supervisor → workers → memory/KG →
  verifier → loop → engines → acceptance gate → evidence → library) +
  Level-2/Level-3 comparison table.
- **§3** — element-class offline-posture table kept; added
  specification-order justification (memory+KG → verifier+loop →
  supervisor wraps → Part 2 → Part 3 last).
- **§4 Commands** — +15 new commands (†-marked), `remember`/`forget`/
  `prefs` marked deprecated aliases; export gate noted.
- **§5 Data model** — +18 new schema-versioned types; migration notes
  added.
- **§6 Cross-cutting** — 8 → 12 requirements (evidence-gating, LLM/engine
  boundary, invalidation, context budgets, backwards compat).
- **§7 File map** — +22 new files (Agents/, memory, KG, verifier, loop,
  evidence, policies, fixtures).
- **§8 Roadmap** — retitled v1.5+; +3 items (learned reranker,
  LLM-consensus default, S-param SI consumption retained).
- **§9 DoD** — updated checklist for v1.4 deliverables.

## Data-model deltas

New persisted types (all `Codable`, `schemaVersion`, under
`Application Support/SiliconStudio/`): `MemoryEntry`, `AgentMessage`,
`SupervisorPlan`, `PlanStep`/`PlanBudgets`, `KGFact`/`KGProvenance`/
`KGResult`, `VerifierFinding`, `Motif`, `DesignLoop`/`LoopIteration`,
`SimulationRun`, `RepairTrace`/`AugmentationReason`, `EvidenceChain`/
`EvidenceLink`/`EvidenceDep`, `StalenessRecord`, `AutoAcceptPolicy`,
`DecisionTrace`, `SchematicGraph`/`SchematicEdge`.

Extended types: `Provenance`/`SynthesisLineage` (v1.3) now also carry
`agentRef`, `kgVersion`, `verifierFindingIDs`, `simRunIDs`;
`AcceptanceDecision` gains `decidedBy: "policy:<class>"` +
`evidenceChainID`; `Element`/`ElementCandidate` gain optional
`evidenceChainID`, `autoAcceptPolicyVersion`.

## New commands (15)

`memory`, `memory add`, `memory forget`, `curate`, `agents`, `kg`,
`verify semantic`, `loop`, `loop status`, `ingest schematic`,
`evidence`, `stale`, `trust <class> auto-accept`, `remember`/`forget`/
`prefs` (deprecated aliases). Manifest + help + palette parity test
extended (TESTPLAN §commands).

## Migrations

1. **Old flat preferences → typed memory.** `SilliMemory.facts: [String]`
   → `MemoryEntry(kind: preference, scope: user, source: user-stated,
   evidenceRefs: [userStated(raw)])` on first launch. Commands keep
   working; storage upgraded.
2. **PinDatabase → KG.** ~65 families' pin facts ingested as
   `pin-role`/`package-geometry` facts with `graphVersion`; PinDatabase
   becomes a read-through cache — public API unchanged.
3. **DesignTimeline** — unchanged (session undo); gains optional
   `memoryEntryIDs` links for staleness marking. Not migrated to memory.
4. **v1.3 elements/ tree** — unchanged; new optional fields decode with
   defaults.

## v1.2/v1.3 follow-ups logged

- F-series: none reopened.
- E-series: E4 synthesis remains contract-only until an EM oracle exists
  (unchanged); E5 device-level remains roadmap (unchanged).
- New: `PinDatabase` becomes cache-only in v1.4 — any code writing
  pinouts directly must write through KGIngestor instead (migration
  task, not a spec change).
