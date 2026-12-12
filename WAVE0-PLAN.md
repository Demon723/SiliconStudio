# WAVE 0 — PLAN (pending user confirmation)

## Proposed order (revised for actual baseline)

The prompt's Wave 0 Step 3 fails: the assumed v1.1 model fields do not
exist. Rather than stall, propose this amended sequence — each step is a
checkpoint, nothing half-lands.

### Step A — Foundation (blocks everything)
1. `git init` + baseline commit of current tree (unblocks commits, PRs,
   v1.2.0 tag, diffs).
2. Author missing spec package OR receive it from user:
   `SiliconStudio-SPEC.md` v1.2, `CHANGELOG-FEATURES.md`, `DECISIONS.md`,
   `TESTPLAN-v1.2.md`. Until then F1–F12 acceptance criteria are
   unverifiable — I will NOT invent them silently.
3. Add XCTest target + golden-file harness (`tests/golden/v1.1/`):
   `-autoGenerate`, `-dumpProject`, `-autoWindowShot` outputs committed.

### Step B — Data-model wave ("v1.1.5 model pass")
One commit per model, all Codable + `schemaVersion` + lossless migration:
- `BOMItem`: `rotationDeg` (0/90/180/270), `heightZMm` (physical height),
  `massG`, `packageStyle` enum, keep `zMm` as mount-side (deprecate→migrate)
- `HardwareProject`: `schemaVersion`, `version`, `title`, board
  `outline`/`cutouts`/`mountingHoles`, `silkscreen`/`fiducial` data,
  `solderMaskColorHex` (exists), `keepoutRegions[]`
- `ElectricalNet`: `layer`, `diffPairID`, `impedanceTargetOhm`
- New: `Provenance`, `DesignRequirements`, `DesignConstraint`,
  `DFMPreset`, `PinAssignment`, `PowerBudget` storage, persisted
  `DesignTimeline` (bounded depth)
- DRC constants → `DRCConfig` with override model

### Wave 1 — Shared infrastructure (as specced)
Command manifest → help/palette/parser; model schemas + migrations;
price-table loader; pin-map loader; test harness. Checkpoint: round-trip
+ migration-lossless tests green.

### Waves 2–7 — as specced (F4/F5/F8 → F2/F3 → F1/F6 → F7/F11/F12 →
F9/F10/flags-on → close-out), each gated on the previous checkpoint.

## Per-wave file/test plan (condensed)

| Wave | Files added/changed | Tests |
|---|---|---|
| 0 | WAVE0-INVENTORY.md, WAVE0-PLAN.md, git init, XCTest target | golden harness |
| B | Models.swift, new ModelMigrations.swift, ContentView decode path | schema round-trip, v1.1→v1.2 migration fixtures |
| 1 | CommandManifest.swift, DesignRequirements.swift, DesignConstraint.swift, DFMPreset.swift, PriceTable.swift, PinMap.swift | manifest↔help parity, persistence round-trips |
| 2 | PowerBudget.swift, PinConflictChecker.swift, BOMConsolidator.swift, DesignScorer.swift | determinism ×100, golden deltas |
| 3 | RequirementsSheet UI, ConstraintParser.swift, DRC citations | parser table, arrange-respects-hard |
| 4 | DatasheetIngest.swift, ExtractedFacts.swift, HAL templates ×4 | PDF fixtures, provenance, HAL snapshots |
| 5 | DRC presets, STEPExporter.swift, AssemblyPDF.swift, PnPValidator.swift | per-preset goldens, STEP validity, PnP cases |
| 6 | CommandPalette.swift, TemplateGallery, feature flags | palette parity, template CI, flag matrix |
| 7 | docs only + tag | TESTPLAN green |

## Risks

- **Spec absence** is the dominant risk: F1–F12 details (grammar forms,
  preset contents, acceptance thresholds) live only in documents I don't
  have. Mitigation: author them explicitly with user review before Wave 1.
- Model migration touches every persisted path (autosave JSON,
  UserDefaults) — needs fixtures of real v1.1 projects.
- `handleChat` is a ~800-line if-else chain; manifest refactor (F9) is
  the highest regression-risk change — gate behind flag until parity tests pass.
- No CI exists; "green CI" deliverable requires setting up at least a
  local test script (`make test` / `xcodebuild test`).

## Decision needed before Wave 1

Confirm: (a) author the v1.2 spec package myself from your F1–F12 brief,
or (b) you'll supply the four documents. Also confirm git init + XCTest
target approval. On confirmation I'll start Step A.
