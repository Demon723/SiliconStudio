# SiliconStudio — Program Specification

**Version:** 1.3 — Element Discovery & Synthesis (spec; not yet implemented)
**Base:** repo `SPEC.md` v2.1 (verified against source, 333 assertions) +
Desktop `SiliconStudio-SPEC.md` v1.1 lineage. v1.2 features (F1–F12) and gap
register (G-series) are treated as settled; see `CHANGELOG-ELEMENTS.md` for
the v1.2→v1.3 delta and `DECISIONS.md` for rationale.
**Platform:** macOS (native SwiftUI + SceneKit + WebKit)
**AI co-pilot:** silli
**Companion docs:** `REPO-DISPOSITION.md` (Step 0 — required reading before
E1–E8), `TESTPLAN-v1.3.md`, `CHANGELOG-ELEMENTS.md`, `DECISIONS.md`.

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

---

## 1. Overview

v1.3 extends SiliconStudio from *"generate a board from a prompt"* to
*"discover, synthesize, and accept new types of elements."* Elements are
inventoried, generated, oracle-scored, explicitly accepted, and published
into a versioned element library that flows into BOM, DRC, SI, and
simulation like catalog parts.

**Hard invariants (v1.3):**

1. **Proposal-before-commit is law.** No candidate mutates the project,
   BOM, library, or exports without an `AcceptanceDecision` (§E7).
2. **Offline-first.** Discovery, acceptance, and oracle have offline
   paths for every in-scope class; only *generation backends* may be
   optional sidecars (§E3, §E4).
3. **Determinism.** `SynthesisRequest` + pinned `seed`, `backendVersion`,
   `oracleVersion` ⇒ identical candidate set.
4. **License boundary.** Only Sidecar-disposition repos are invoked, and
   only as optional local processes; Reference repos contribute concepts
   only. See `REPO-DISPOSITION.md`.
5. **v1.2 settled.** No changes to F1–F12 or the G-register unless an
   element feature strictly requires it; such changes are logged as
   v1.2 follow-ups in `CHANGELOG-ELEMENTS.md`.

---

## 2. Architecture additions

```
ElementService (new, @MainActor singleton like orchestrator)
 ├─ DiscoveryIndex      — unified query over ElementLibrary + RealPartsCatalog
 │                        + CustomPartsStore (+ optional online reference)
 ├─ SynthesisBroker     — backend registry; offline template backend always
 │                        present, sidecar backends probed at launch
 ├─ OracleRunner        — SPICE (ngspice bridge reuse), S-param evaluator,
 │                        (TCAD — roadmap)
 ├─ AcceptanceEngine    — contract evaluation, decision recording,
 │                        auto-accept policy (opt-in per class)
 └─ ElementLibrary      — versioned store, JSON on disk, provenance-linked

Persistence
 └─ ~/Library/Application Support/SiliconStudio/elements/
     library.json (schema v1), requests/, candidates/, oracle-runs/
```

All new types are `Codable` with explicit `schemaVersion` fields and
decode-if-absent defaults, matching the v1.2 archive convention.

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

---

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

## 4. Command surface (new in v1.3)

All commands are chat-parsed in `handleChat`'s ordered chain **before**
the generic fallthrough, and registered in the command manifest +
`help` output + palette. Manifest parity is enforced by the F9 parity
test pattern (extended — see TESTPLAN-v1.3 §commands).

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

**Fall-through.** Unknown element commands fall through to the existing
generic chat/LLM path unchanged. `discover`/`synthesize` with missing
args print usage strings, never mutate state.

**Existing-command interactions.**
- `add <part>` unchanged — it places catalog parts; element placement
  uses `use element <name>` (v1.3 addition, same placement machinery).
- `verify`/`score`/`review` gain a per-element trust-status section
  (E7 AC-E7.5).
- `export` bundle gains `elements/` artifact dir when project uses
  published elements (E8).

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
| `AcceptanceDecision` | §E7 | `decisions/<id>.json` |
| `Element` | §E8 | `library.json` (array, versioned doc) |
| `ElementHit` | §E1 | transient (not persisted) |
| `SynthesisLineage` | §E7 | embedded in `Provenance` |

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

## 6. Cross-cutting requirements

1. **Provenance & lineage** on every element and exported artifact —
   exports embed `X-SiliconStudio-Provenance:` headers/comments where
   the format allows (kicad_sym comments, s2p `!` comments).
2. **Proposal-before-commit** enforced in E2/E3/E4/E5 — state machine +
   `AcceptanceDecision` is the only path into `Accepted`/`Published`.
3. **Offline-first** per §3 table; sidecar absence is a first-class,
   tested condition — never an error.
4. **Determinism** — seed + backendVersion + oracleVersion +
   conditionsHash recorded; reproduction test is mandatory per backend.
5. **License boundary** — `REPO-DISPOSITION.md` is normative; CI grep
   test asserts no sidecar repo names appear in bundled resources or
   linked code.
6. **Trust ladder visible** — `elements`, `candidates`, `score`,
   `review`, and the detail card all render status.
7. **Reproducibility records first-class** — `element-status <id>`
   prints the full lineage block.
8. **No silent acceptance** — `.manual` default; policy auto-accept is
   per-class opt-in, versioned, and recorded.

---

## 7. File map (v1.3 additions)

| File | Responsibility |
|---|---|
| `SiliconStudio/ElementModels.swift` | All §5 Codable types + state machine |
| `SiliconStudio/ElementService.swift` | Facade: discover/synthesize/candidates/accept/reject/publish/elements |
| `SiliconStudio/ElementLibrary.swift` | Versioned JSON store, supersede/deprecation |
| `SiliconStudio/DiscoveryIndex.swift` | E1 unified query/ranking/dedup |
| `SiliconStudio/SynthesisBroker.swift` | Backend registry + probing |
| `SiliconStudio/TemplateBackend.swift` | Offline analog template + local search |
| `SiliconStudio/SidecarBackends.swift` | JSON-over-stdio adapters (AnalogGenie/DiffCkt/RL-AmpSyn/PACOSYT/COmPOSER) |
| `SiliconStudio/ElementIngestor.swift` | E2 MPN fast-path + vision-backend contract |
| `SiliconStudio/OracleRunner.swift` | E6 oracle dispatch, versioning, conditions |
| `SiliconStudio/AcceptanceEngine.swift` | E7 contracts, decisions, auto-accept policy |
| `SiliconStudio/Touchstone.swift` | E4 `.s2p` parse/validate/write |
| `SiliconStudio/ContentView.swift` | Chat commands (§4) + status UI surfaces |
| `SiliconStudio/ManufacturingExporter.swift` | `elements/` artifact emission |
| `Tests/LogicTests/main.swift` | All §TESTPLAN-v1.3 tests |
| `Makefile` | TEST_SOURCES += new files |
| `SiliconStudio.xcodeproj/project.pbxproj` | File registration |

---

## 8. Roadmap (v1.4+)

- **Photonic element design** (C-PIC pattern) — depends on E4 geometry
  contracts + an EM/photonic oracle; all photonic repos are
  Reference/Sidecar per disposition.
- **Device-level design default-on** (E5) — depends on offline TCAD
  path + compact-model schema freeze (triggers in §E5).
- **Commercial EDA driving** (TACS-RF pattern) — depends on a pluggable
  oracle driver interface (E6 `OracleType` extension point) and
  user-supplied tool licenses; no commercial dependency is bundled.
- **Cross-class composition** (analog + RF + passive in one candidate) —
  depends on E3, E4, E8.
- **Element marketplace / community library** — depends on E8
  versioning + provenance; export/import format spec needed first.
- **S-parameter consumption in SignalIntegrity** — depends on E4
  contracts + E8 library.
- **EM oracle (openEMS/qucsator-class sidecar)** — unlocks E4
  `Simulated`/`Verified` rungs for passives/RF.

---

## 9. Definition of done (spec-level)

- `REPO-DISPOSITION.md` complete — ✅ (Step 0, all 18 repos classified).
- E1–E8 specified per checklist — ✅ (§E1–§E8).
- Commands in §4 + manifest parity test defined — ✅ (TESTPLAN §commands).
- Data model schema-versioned with migration notes — ✅ (§5).
- `CHANGELOG-ELEMENTS.md`, `DECISIONS.md`, `TESTPLAN-v1.3.md` — ✅.
- Roadmap appendix — ✅ (§8). No unresolved TBDs.
