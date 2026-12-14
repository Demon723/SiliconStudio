# CHANGELOG-ELEMENTS — SiliconStudio v1.2 → v1.3

Scope: Element Discovery & Synthesis (E1–E8). Spec: `SiliconStudio-SPEC.md`
v1.3. Dispositions: `REPO-DISPOSITION.md`. Decisions: `DECISIONS.md`.
Tests: `TESTPLAN-v1.3.md`.

v1.2 (F1–F12, G-register, fabricator features through `4cb7bfa`) is treated
as **settled baseline** — nothing below reopens it.

## New sections

| Section | Content |
|---|---|
| §0 Terms | element, candidate, oracle, acceptance contract, trust ladder, disposition, synthesis backend, provenance — each defined once |
| §2 Architecture | `ElementService` + 6 supporting types; `elements/` persistence dir |
| §3 Class table | per-class offline posture decision (the hybrid outcome) |
| §E1–§E8 | full feature specs with AC-E*.x acceptance criteria |
| §4 Commands | 10 new commands + `use element` + fall-through rules |
| §5 Data model | 9 new Codable types, all `schemaVersion = 1` |
| §8 Roadmap | v1.4+ items with dependencies |

## New commands (v1.3)

`discover`, `synthesize`, `candidates`, `simulate candidate`,
`accept`, `reject`, `publish`, `elements`, `ingest`, `element-status`,
`use element` — all "new in v1.3" in the manifest; parity test added.

## Data-model deltas

- **New types:** `SynthesisRequest`, `ElementCandidate`, `OracleRun`,
  `AcceptanceContract`, `AcceptanceDecision`, `Element`, `ElementHit`,
  `SynthesisLineage`, `TopologyGraph`, `ElementGeometry`, `SParamRef`,
  `SpecRow`, `LibraryPayload`, `ExportRef`.
- **Extended:** `Provenance` += `synthesisLineage`, `sourceImage`,
  `sourceMPN`.
- **Persistence:** new directory
  `~/Library/Application Support/SiliconStudio/elements/` — no migration
  needed (greenfield); schema-version decode rule documented.
- **No changes** to `HardwareProject`, `BOMItem`, `ElectricalNet`, or any
  v1.2 persisted type — elements reference projects, never mutate their
  schema.

## New files (planned)

`ElementModels`, `ElementService`, `ElementLibrary`, `DiscoveryIndex`,
`SynthesisBroker`, `TemplateBackend`, `SidecarBackends`,
`ElementIngestor`, `OracleRunner`, `AcceptanceEngine`, `Touchstone` —
plus edits to `ContentView`, `ManufacturingExporter`, `Makefile`,
`project.pbxproj`, `Tests/LogicTests/main.swift`.

## Dependencies added

- **Runtime:** none mandatory. All synthesis/oracle backends optional.
- **Sidecar (optional, local processes only):** AnalogGenie (MIT),
  DiffCkt (MIT), RL-AmpSyn (MIT), PACOSYT (MIT), COmPOSER (BSD-3) —
  probed at launch, JSON-over-stdio, never linked.
- **Reference only:** 13 repos per `REPO-DISPOSITION.md` — concepts, no
  code/data.

## v1.2 follow-ups (logged, not fixed in v1.3)

- F1–F12 unchanged. One interaction noted: `add <part>` (v1.2 command)
  and `use element <name>` (v1.3) share placement machinery — if
  placement heuristics change, both inherit it (accepted coupling).
- `SignalIntegrity` does not yet consume S-parameter files; E4 stores
  them, v1.4 consumes them (roadmap §8).
- Temperature PVT corners deferred from E6 to v1.4 (ngspice deck supports
  it; condition scheduling doesn't yet).

## Risks carried into implementation

- `template-local` analog backend quality is the biggest unknown —
  template coverage (5 families) may feel narrow; mitigated by honest
  `specTable` margins and oracle gating.
- Sidecar model-weight availability unverified for all 5 Sidecar repos —
  adapters must treat "repo present, weights absent" as unavailable.
- Vision backend for E2 image ingestion has no chosen provider —
  contract defined, provider selection deferred to implementation wave.
