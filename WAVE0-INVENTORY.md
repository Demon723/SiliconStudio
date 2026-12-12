# WAVE 0 — INVENTORY (SiliconStudio v1.2 pre-flight)

Date: baseline = current working tree (uncommitted; no git history).
Spec on hand: `SPEC.md` **v1.1** — the referenced v1.2 spec,
`CHANGELOG-FEATURES.md`, `DECISIONS.md`, `TESTPLAN-v1.2.md` **do not
exist**. F1–F12 acceptance criteria cannot be confirmed; Wave 0 Step 1
is blocked on those documents.

## 1. File-map reconciliation (spec §7 vs tree)

Spec §7 lists 24 files. Tree contains all of them plus:

| File in tree, not in §7 | Note |
|---|---|
| `README.md` | docs |
| `SPEC.md` | this spec (v1.1) |
| `project.pbxproj` | Xcode project (expected) |
| `Assets.xcassets/` | app icon |
| `Core/SimulationEngineC.h` | C bridging header (listed indirectly) |
| `Info.plist`-equivalent settings | inside pbxproj |

No spec-listed file is missing.

## 2. Data-model baseline check (Wave 0 Step 3) — RESULT: FAIL

Fields the v1.2 prompt assumes exist in "v1.1". Verified against
`Models.swift` + `project_dump.json` (19 components, 25 nets):

| Assumed field | Status |
|---|---|
| `rotation` | ❌ absent (rotate = widthMm↔heightMm swap only) |
| `heightZ` / physical height | ❌ absent (only footprint heightMm + kind.defaultHeightMm) |
| `mass` | ❌ absent (drop test uses fixed 50/75 g heuristic) |
| `package` / footprint style | ❌ absent |
| layer stackup (signal/ground/power layers) | ❌ absent (`layerCount` Int only; DRC allows 2/4/6) |
| board outline shape / cutouts | ❌ rectangular only |
| solder-mask keepout / silkscreen / fiducials fields | ❌ render-time decorations, not data |
| mounting holes | ❌ absent |
| project id/title/version | ⚠️ `id`+`name` exist; no `version`, no separate title |
| persisted timeline | ❌ in-memory only (`DesignTimeline` @State) |
| command manifest | ❌ commands are an ordered if-else chain in `handleChat` |
| DRC override model | ❌ constants hard-coded in `DesignRuleEngine` |
| SI diff-pair model | ❌ name-regex high-speed detection only |
| mechanical model (mass/material/orientation/datum) | ❌ heuristic only |
| `schemaVersion` on persisted models | ❌ absent — Codable has no versioning |
| `Provenance` type | ❌ absent |
| price table | ❌ absent |
| pin map | ❌ absent (`FirmwareGenerator` has pin hints only) |
| `DesignRequirements` / `DesignConstraint` / `DFMPreset` | ❌ absent (these are F2/F3/F7 — expected) |

**Per Wave 0 rules: STOP. The model baseline is missing.** The §8 gap
register in SPEC.md v1.1 already documented these; they were never
implemented. Model fields must land (with schema versioning + migration)
before any F1–F12 feature work.

## 3. Baseline test evidence

- `xcodebuild … build` → **BUILD SUCCEEDED** (this session, post-v1.1)
- `-autoGenerate -dumpProject` → project generated, dump written to
  `~/Desktop/project_dump.json` (components+nets only; 19 parts/25 nets)
- `-autoWindowShot` / `-autoViewportShot` / `-autoSnapshot` → exercised
  throughout session, all produce output
- **No unit-test target exists** — project has no XCTest bundle;
  "existing test suite" = the debug-flag harness only
- **No git repository** — nothing committed; conventional-commit and
  tag requirements (Wave 7 `v1.2.0`) need `git init` + baseline commit first

## 4. Existing types Wave 1+ will touch

- `BOMItem` — needs rotation, heightZ, mass, package (+ migration)
- `HardwareProject` — needs schemaVersion, board outline/keepouts,
  silkscreen/fiducial data, persisted timeline ref, requirements,
  constraints, active DFMPreset, pin assignments
- `ElectricalNet` — needs layer, diff-pair/impedance class (F5/F12)
- `DesignRuleEngine` — needs preset-driven rules + constraint citations
- `ContentView.handleChat` — needs manifest-driven parsing (F9)
- `FirmwareGenerator` — needs pin-map-driven HAL skeletons (F6)
- `ManufacturingExporter` — needs STEP + assembly PDF + PnP validation
- `RealPartsCatalog`/`CustomPartsStore` — needs provenance + current/power fields (F1/F4)

## 5. Blocking items requiring user decision

1. **v1.2 spec package missing** — provide `SiliconStudio-SPEC.md` v1.2,
   `CHANGELOG-FEATURES.md`, `DECISIONS.md`, `TESTPLAN-v1.2.md`, or confirm
   I should author them from the F1–F12 descriptions in the prompt.
2. **Model baseline** — approve a "Wave 0.5 — data model" pass that adds
   rotation/heightZ/mass/package/stackup/outline/persisted-timeline/
   schemaVersion/Provenance *before* Wave 1 (the prompt forbids patching
   inline; this is the documented alternative).
3. **No git repo** — initialize + baseline commit so wave commits/PRs and
   the v1.2.0 tag are possible.
4. **No test target** — approve adding an XCTest bundle (or swift-testing)
   as part of Wave 1 infrastructure.
