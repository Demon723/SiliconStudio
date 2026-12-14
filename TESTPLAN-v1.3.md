# TESTPLAN-v1.3 — Element Discovery & Synthesis

Suite: `Tests/LogicTests/main.swift` via `make test` (headless, offline).
App-target UI surfaces verified by `xcodebuild` + manual checklist.
Every AC-E*.x maps to ≥1 test below. Determinism tests run each case
twice and assert identical output.

## Commands & manifest parity

- `help` output lists all 11 new commands; each parses without error.
- Palette/command-manifest parity: every manifest entry has a `help`
  line and a chat handler (extend the F9 parity test pattern).
- Fall-through: `discover`/`synthesize` with no args print usage, do
  not mutate `orchestrator.project` (binary: project id unchanged).
- Unknown element-ish text ("flibbertigibbet") reaches generic path
  unchanged (binary).

## E1 — Discovery

| Test | AC |
|---|---|
| `discover passive inductor` returns hits when library has one | AC-E1.1 |
| 0-hit path returns exact `No elements match` string | AC-E1.1 |
| Same query twice → identical ordered refID list | AC-E1.2 |
| Library+catalog duplicate → single hit, higher trust wins | AC-E1.3 |
| `status:published` filter → only Published | AC-E1.4 |
| `discover all` caps at 20, sorted by trust | AC-E1.1 |

## E2 — Ingestion

| Test | AC |
|---|---|
| `ingest ESP32-S3-WROOM-1` → Discovered candidate, pinout == PinDatabase | AC-E2.1 |
| `ingest /nonexistent.png` offline → exact vision-required message, no candidate | AC-E2.2 |
| Candidate `confidence` values ∈ [0,1]; provenance has sourceMPN/sourceImage | AC-E2.3 |
| Symbol-only accept → footprint remains unaccepted | AC-E2.4 |
| Conflicting pinout vs catalog → `conflictsWith` set, auto-accept cannot resolve | AC-E2.3 |

## E3 — Analog synthesis

| Test | AC |
|---|---|
| `synthesize analog-block for "opamp gbw 1MHz supply 3.3v"` → ≥1 candidate, non-empty netlist+topology | AC-E3.1 |
| Same request+seed twice → byte-identical candidate JSON | AC-E3.2 |
| `specTable` covers every `targetSpecs` key | AC-E3.3 |
| Sidecar dir empty/missing → `backend == "template-local"`, still succeeds | AC-E3.4 |
| `budget.maxCandidates = 3` → exactly 3 candidates | AC-E3.5 |
| Template op-amp netlist parses as valid SPICE `.subckt` | AC-E3.1 |
| Local-search determinism: seed variation changes candidate set but same seed reproduces | AC-E3.2 |

## E4 — Passive/RF contracts

| Test | AC |
|---|---|
| Touchstone fixtures: valid `.s2p` parses; 3 malformed files → typed errors | AC-E4.1 |
| `Generated` passive + no `em-sparams` OracleRun → `simulate candidate` refuses transition | AC-E4.2 |
| Accepted passive → BOM line + `.s2p` in exports | AC-E4.3 |
| `ElementGeometry` Codable round-trip | AC-E4.4 |
| Sidecar-produced passive stalls at `Generated` (no EM oracle offline) | AC-E4.2 |

## E5 — Device flag

| Test | AC |
|---|---|
| Flag off: `device` absent from discover; `synthesize device …` → roadmap message | AC-E5.1 |
| Flag on: returns roadmap-status candidate, never `Generated` | AC-E5.2 |

## E6 — Oracle

| Test | AC |
|---|---|
| SPICE oracle run → OracleRun with results + version | AC-E6.1 |
| Same candidate+version+conditionsHash → same pass outcome (twice) | AC-E6.2 |
| State machine: `Simulated` unreachable without OracleRun | AC-E6.3 |
| ngspice absent (PATH stripped in test env) → `version == "cpp-sim-1.0"` | AC-E6.4 |
| `conditionsHash` stable across runs; changes when supply voltage changes | AC-E6.2 |
| AC sweep (`spice-ac`) produces gain-margin rows for an op-amp candidate | AC-E6.1 |
| Failed oracle run attaches `lastOracleRun`, status stays `Generated` | AC-E6.3 |
| Repair loop: feedback constraints injected once, second failure → reject path | AC-E6.3 |

## E7 — Acceptance

| Test | AC |
|---|---|
| All 15 illegal ladder transitions → typed error | AC-E7.1 |
| `accept` failing candidate → rejected; user override records `override: true` | AC-E7.2 |
| Auto-accept default off; enabling requires explicit flag | AC-E7.3 |
| AcceptanceDecision Codable round-trip incl. lineage | AC-E7.4 |
| `review`/`score` output contains element trust status | AC-E7.5 |
| Rejection preserves status + records reason verbatim | AC-E7.1 |
| Contract criteria per class match §E7 table (data test) | AC-E7.2 |

## E8 — Library & export

| Test | AC |
|---|---|
| `publish` on `Generated` (not Accepted) → typed error | AC-E8.1 |
| Published element in `discover` + `elements` at `Published` | AC-E8.2 |
| Project using element → BOM line + `elements/<name>.kicad_sym` artifact | AC-E8.3 |
| Supersede: v2 publish → v1 `deprecatedBy` set, both readable | AC-E8.4 |
| Corrupt `library.json` → typed load error, empty library, no crash | AC-E8.5 |
| `library-edit` candidate re-passes oracle+acceptance before superseding | AC-E8.4 |

## Integration (end-to-end per class)

1. **analog-block:** `synthesize` → `candidates` → `simulate candidate`
   → `accept` → `publish` → `use element <name>` in prompt → project has
   element footprint + BOM line + nets → `export` emits
   `elements/*.kicad_sym`. Assert: 0 DRC errors introduced, trust status
   `Published` visible in `review`.
2. **passive:** `ingest 100nH inductor` (MPN path) → candidate →
   geometry entry → `accept` → `publish` → BOM + `.s2p` artifact.
   Assert: status capped at `Generated` until EM oracle exists.
3. **device:** flag on → `synthesize device` → roadmap status →
   `accept` refused (no contract) → flag off → class invisible.

## Offline tests

- Full E1–E3 + E7 + E8 suite runs with network disabled and no
  sidecar binaries present (PATH scrubbed to system dirs).
- `SidecarBackends.isAvailable()` false for all 5 adapters → synthesis
  still succeeds via `template-local`.
- ngspice absent → C++ fallback version string.

## License-boundary tests

- Grep test: no Sidecar/Reference repo names or cloned paths appear in
  `SiliconStudio/` sources or bundled resources.
- Sidecar adapters invoke only executables found on PATH or
  `~/SiliconStudio/backends/` — no network fetch of weights/code in
  v1.3.
- `REPO-DISPOSITION.md` dispositions referenced by adapter registry:
  only Sidecar rows have adapters; Reference rows have none (data test
  parsing the markdown table).

## Determinism & reproducibility

- `SynthesisRequest` reproduction: serialize request → synthesize →
  hash candidate JSON → repeat → identical hash (per backend).
- `OracleRun` reproduction: same candidate + pinned versions +
  conditionsHash → identical `pass` + identical `results` metrics.
- `AcceptanceDecision` embeds complete `synthesisLineage`; re-derivation
  test: publish → reload library → lineage fields intact.

## Manual/UI checklist (app target)

- [ ] `elements` panel shows trust-ladder badges per element.
- [ ] `candidates <id>` shows spec-vs-achieved table.
- [ ] `accept`/`reject` produce visible chat confirmations + decision id.
- [ ] Publish flow shows resulting `Element.version`.
- [ ] Export with published element includes `elements/` artifacts.
- [ ] `help` lists all new commands; palette parity holds.
