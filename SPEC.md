# SiliconStudio — Program Specification

**Version:** 2.1 (verified against source)
**Platform:** macOS (native SwiftUI + SceneKit + WebKit)
**AI co-pilot:** silli — Universal Principal Scientist, Hardware Compiler,
Multi-Agent Systems Architect
**Build/test:** `make build` · `make test` (299 assertions) · `make run`

---

## 1. Overview

SiliconStudio generates complete PCB hardware designs from
natural-language prompts. A description ("a pocket mesh LoRa sensor node
with camera and OLED") produces a component placement, routed copper,
DRC-checked layout, 3D visualization, firmware scaffold, and fabrication
exports — driven by an LLM architect plus deterministic engineering
engines. The co-pilot **silli** answers engineering questions, runs
analyses, edits the design via explicit chat commands, remembers user
preferences, and auto-reviews each generation.

**v2.1 additions:** electrical pin repair/validation (`ElectricalRepair`,
`ElectricalValidator`, `PinDatabase` ~65 families), requested-feature
conformance + auto-augmentation (`FeatureAugmenter`, 14 domains), live
parts intelligence (`JLCPartsClient` → LCSC/stock/price), optional ngspice
simulation (`NgspiceRunner`), optional freerouting autorouter incl. native
CLI (`FreeroutingBridge`), optional kicad-cli fab DRC (`KiCadDrcRunner`),
layout heuristics + rail-current budgets (`PartLimits`), interactive HTML
BOM export, and a Specctra DSN interop path verified against freerouting
2.6.0 end-to-end.

**Mutation boundary:** only explicit deterministic commands (or the
generation pipeline itself) modify the project. Free-form chat text is
answered by the LLM and never mutates state (G41).

**Exactness contract:** every project passing through `postProcess`
gets `snapAndClamp` (0.5 mm grid + keepout + enclosure fit),
`resolvePartNumbers` (real orderable MPNs only), routing, and
`assignImpedanceWidths` (stackup-solved widths for high-speed nets)
before DRC/autoFix. See §5.7.

---

## 2. Architecture

```
ContentView (SwiftUI)
 ├─ ChatPanel / command parser (ordered if-else chain, first match wins)
 ├─ Hardware3DViewport — SceneKit renderer, HDR stack, energy pulses,
 │   camera presets, net/part highlighting, rotated parts
 ├─ DesignViews — schematic/BOM/DRC/timeline/SI panels + Design tab
 │   (parameters, stackup+impedance, BOM table, netlist)
 ├─ GenerationEffectWebView — WebGL generation overlay
 └─ Floating chrome — topBar (score/DRC/SI/health badges), statusBar,
    legend card (camera presets, explode slider, net-highlight chip),
    toolRail, detail card, diff summary card

AI layer
 ├─ AIHardwareOrchestrator — spec synthesis, prompts, part resolution,
 │   postProcess (exactness→route→impedance→DRC→autoFix), autosave/
 │   restore, project context, backendLabel
 ├─ HardwareAgent / ComponentAdvisor / FirmwareGenerator
 ├─ SilliBrain — SilliMemory + DesignScorer
 ├─ DesignVerification — unified 5-domain verification report
 ├─ WebSearch — DuckDuckGo Lite scrape (keyless)
 └─ VoiceController / GazeCommands — voice + gaze input

Engineering engines
 ├─ DesignRuleEngine — DRC check + autoFix (rotation-aware)
 ├─ Core/SimulationEngine.cpp — C++ 45° Manhattan router
 │   (ss_route_trace), analytic transient sim (ss_run_transient),
 │   optional ngspice runner (runNgspiceNetlist)
 ├─ SignalIntegrity — analytic microstrip/ringing estimator +
 │   ImpedanceSolver (Hammerstad–Jensen + bisection)
 ├─ MechanicalAnalysis — drop test + housing features
 ├─ HardwareDiff — component/net diff vs previous version
 ├─ DesignTimeline — branching undo history (in-memory)
 └─ ManufacturingExporter / WebShareExporter — fab + share outputs

Component intelligence
 ├─ RealPartsCatalog — ~330 real MPNs, 3 tables, longest-key-wins
 │   + compact (alnum) matching + passiveMPN generators
 ├─ CustomPartsStore — user parts (UserDefaults)
 ├─ ComponentLibrary — datasheet footprints (~100 parts)
 └─ ComponentAdvisor — second-source risk table (9 rules)

Tests
 └─ Tests/LogicTests + Makefile — headless logic harness (all
    Foundation-level engines + C++ core), 122 assertions
```

**LLM backends** (Settings presets, OpenAI-compatible):
- **Devin SWE** — `devin://` → shells out to `devin -p`, model
  `swe-2-flash-medium` (default endpoint)
- **Ollama** — `http://localhost:11434/v1/chat/completions`,
  `llama3.2:3b`
- **LM Studio** — `http://localhost:1234/v1/chat/completions`
- Custom OpenAI-compatible endpoint + optional API key

On LLM/JSON failure, generation falls back to a deterministic offline
synthesizer (`usedOfflineFallback` flag; status message reports it).

**Persona:** silli's system prompt is the zero-approximation Hardware
Compiler identity — datasheet-exact pinouts/dimensions/ratings, IPC-7351B
courtyards, derating math, PDN/impedance rules, 4-pass internal
specialist committee (Architect → Layout → Firmware → Red-Team), and
the mandated audit order EXACT SPECS → PDN/PINOUT → PCB/SI →
DERATING/BOM → MECHANICAL/DFM → FIRMWARE.

---

## 3. Data Model (actual fields)

### BOMItem (component)
| Field | Meaning |
|---|---|
| `reference` | Designator (U1, C2, BAT1…) |
| `name` | Display/catalog name |
| `partNumber` | Real MPN (catalog > passive-gen > marking > name) |
| `kind` | `ComponentKind` |
| `quantity` | Always 1 in generated designs |
| `xMm`, `yMm` | **Center** position, board top-left origin (0…pcbW, 0…pcbH) |
| `widthMm`, `heightMm` | **Footprint** size (NOT physical height) |
| `value` | Formatted value string |
| `layer` | Int, currently unused (always 0) |
| `zMm` | **Mount-side datum, not a z coordinate**: ≥0 = top, <0 = bottom. DRC treats `zMm >= 0` as top. |
| `rotationDeg` | Board-plane rotation (Double; 0/90/180/270 typical). Custom decoder tolerates pre-rotation archives (→0). Rendered in 3D (body + details rotated about center), PCB/schematic (quarter-turn dims), KiCad export (`at x y rot`), Gerber (rotated pad corners), DRC extents, and diff engine. |

**Not modeled:** physical component height, mass, arbitrary pin-geometry
rotation beyond the assembly transform, package/footprint style.

### ComponentKind
`ic, connector, passive, battery, display, radio, sensor` — 7 cases.
Custom parts store kind as a free-form `String` keyword-inferred at
registration.

### ElectricalNet
| Field | Meaning |
|---|---|
| `name` | Net name (VDD, GND, USB_DP…) |
| `nodes` | Component references on the net (ordered pairs routed) |
| `routePoints` | Waypoints as `"x,y"` mm strings (board coords) |
| `traceWidthMm` | 0.15–0.3 signal, ≥0.5 power; high-speed nets carry the impedance-solved width (may exceed 0.3, DRC-exempt) |
| `isPowerRail` | VBUS/VDD/VBAT-class nets |

Routing output also lands on the project: `routedTraces`
(`[[Double]]` flat x1,y1,x2,y2…) parallel to `routedTraceWidths` and
`routedTraceNetIndices` (net index per trace; custom decoder → [] for
old archives; `postProcess`/`restore`/`open` backfill it).
No layer assignment, no diff-pair/impedance-class fields.

### HardwareProject
`id`, `name` ("SiliconStudio: …"), `summary`, `pcbWidthMm`,
`pcbHeightMm`, `pcbThicknessMm` (default 1.6), `layerCount` (default 2;
DRC accepts only 2/4/6), `components`, `nets`, `enclosure`, `spice`,
`routedTraces`, `routedTraceWidths`, `solderMaskColorHex` (optional hex),
`routedTraceNetIndices`, **`schemaVersion`** (Int, default 1 — archives
without it migrate to v1; bump on shape changes).

### EnclosureSpec
`widthMm`, `heightMm`, `depthMm`, `wallMm`, `bezelMm`, `colorHex`,
`cornerRadiusMm`, `materialOpacity` (0.25–0.45 translucency).

### SpiceSpec
`supplyVoltage` (5.0), `loadResistanceOhm` (50),
`decouplingCapacitanceUF` (10), `simSeconds` (0.01).

### RealPart / CustomPart
- `RealPart { mpn, manufacturer }` — no footprint/kind/dims link.
- `CustomPart { name, mpn, manufacturer, widthMM, heightMM, kind,
  keys[] }` — Codable, persisted at UserDefaults key
  `silli.customParts`. `keys` = full name + words ≥4 chars.

### SilliMemory
`[String]` facts at UserDefaults `silli.learnedFacts`; cap 24 with
FIFO eviction (`removeFirst` overflow); dedupe = case-insensitive
exact match; `forget` removes all facts containing the substring
(case-insensitive).

### DesignTimeline
`TimelineNode { id, project (full deep copy), label, parentID,
createdAt }`. Tree structure (merge can branch); **in-memory only** —
see §8.

### DesignReport / VerificationIssue (DesignVerification.swift)
Aggregated verification output: per-domain issues (DRC/SI/MECH/EXACT),
error/warning counts, DesignScorer score+grade+deduction lines, drop
peak force, grid violations, generic-MPN count, trace→net coverage.
`passed` = zero DRC errors + zero SI violations + zero grid violations
+ zero generic MPNs. `summary()` renders the chat report.

---

## 4. Silli Command Reference (verified semantics)

### Parsing & precedence
`handleChat` is an ordered if-else chain — **first matching branch
wins**; unmatched text goes to the LLM (`askSilli`). Deterministic
branches never reach the LLM; free text never mutates the project.

Notable shadowing: `find `/`search `/`lookup ` hit the **catalog**
branch (earlier); web search requires `google`, `look up` (two words),
`datasheet`, `price`, `buy`, `cost`, or `search the web…` phrasing that
misses the catalog prefixes. `add part …` registers a custom part before
the generic `add ` component branch sees it. `report`/`verification
report` is matched before the `verify` agent-loop branch.

### Coordinate conventions
- **Stored coords** (`xMm`,`yMm`): top-left board origin; x→right,
  y→**bottom→top** (USB edge ≈ yMm 4, top/RF edge ≈ pcbHeightMm).
- **Spec/prompt coords**: center origin, +yMM = top, −yMM = bottom.
  `place <ref> at x,y` takes **center-origin** mm and converts.
- **`move … up`** = +yMm (toward top edge), `down` = −yMm.
- **`zMm`**: ≥0 top face, <0 bottom face (`top face`→1.6,
  `bottom face`→−2.2). `zMm` is a mount-side flag, not height.
- **`rotationDeg`**: board-plane degrees; `rotate <ref>` adds 90° by
  default, `rotate <ref> 45`/`180` sets explicit angles.

### Design
| Command | Verified behavior |
|---|---|
| `iterate` | Regenerates from the same prompt → new project id → auto-review refires |
| `bigger board` / `smaller board` | ×1.12 / ×0.88; clamps W∈[30,200], H∈[40,240] mm; enclosure = board+6 mm; parts clamped inside keepout (`clampPartsToBoard`); re-routes + re-sims |
| `solder mask <color>` | green/red/blue/black/white/purple → fixed hex; else prints options |
| `N layers` / `layer count N` | `contains("layer")` + first int, clamped 2–6. **Quirk:** DRC only accepts 2/4/6, so `3 layers` creates a permanent Fab error |
| `thicker` / `thinner` | enclosure depth ±1.5 mm; thicker clamps ≤20 mm |

### Edit
| Command | Verified behavior |
|---|---|
| `move <ref\|name> left/right/up/down [mm]` | Distance = last number (designator digits scrubbed), default 2 mm; clamps inside 2 mm keepout; re-routes + re-sims + reports DRC count |
| `rotate <ref> [deg]` | `rotationDeg += 90` default or explicit angle; whole assembly (body+details) rotates in 3D/PCB/schematic; KiCad exports `(at x y rot)`; diff engine emits `.rotated` items |
| `place <ref> at x,y` | Center-origin mm → stored top-left coords; clamped; re-routes |
| `add <part>` | Kind inferred by keywords; dims = CustomPartsStore → ComponentLibrary → per-kind defaults; designator auto-assigned by prefix table; 2 mm grid scan from (4,4) for first spot with 2 mm clearance + inside keepout; fails politely if full; zMm = −2.2 for displays else 1.6; no nets initially |
| `remove <ref\|name>` | Deletes component **and every net containing it**, re-routes rest, re-sims |
| `arrange` / `layout` / `make it fit` | `DesignRuleEngine.autoFix` + re-route; reports violations before→after |
| `undo` / `revert` | Loads `parentID` of current timeline node (tree walk); also a toolbar Undo button shares `undoLast()` |

### Analyze
| Command | Verified behavior |
|---|---|
| `report` / `verification report` | `DesignVerification.verify` — 5-domain report: DRC/SI/MECH/EXACT issues + score/grade + drop + exactness counts (§3) |
| `verify` / `optimize` / `ripple` | Async `HardwareAgent` loop: SPICE check → autoFix → autoOptimize, ≤3 iterations, action trace |
| `review` | Deterministic composite: dims/layers/counts + DRC count + advisor risks + SI flags |
| `drc` | Full `DesignRuleEngine.check` report |
| `score` / `health` | DesignScorer (§5.2) |
| `diff` / `changes` | vs node preceding `currentID`; moved = \|dx\|>0.5 or \|dy\|>0.5 mm; `.rotated` kind for rotationDeg changes; nets added/removed by name |
| `drop test` | MechanicalAnalysis.dropTest (§5.4); opens DropReportSheet with per-hotspot list |
| `si` | SignalIntegrity.analyze (§5.3) |
| `alternates` | ComponentAdvisor.analyze (§5.5) |
| `simulate at <volts>` | Sets spice fields, runs C++ `ss_run_transient` analytic RC sim |
| `explain <net>` | Deterministic: net name match → nodes joined "→", trace width, rail/signal; else lists net names |
| `bom` | Lists `reference name` pairs |

### Part queries
`where is <ref>` (pos/footprint/mount/rotation), `nets of <ref>`,
`issues with <ref>` (its DRC violations), `size of <ref>`.
Resolution: word-boundary designator first, then name/kind keyword
scoring (`resolveComponentRef`). Multiple name matches pick the highest
score; ties go to array order — no disambiguation prompt (G28).

### Catalog
| Command | Verified behavior |
|---|---|
| `find`/`search`/`lookup <q>` | `RealPartsCatalog.search` — keyword keys[], MPN, or manufacturer substring; ≤10 shown + total count; custom tagged `★` |
| `new part <name> \| <MPN> \| <mfr> \| <w>x<l>` | Registers CustomPart; dims regex `\d+(\.\d+)? [x×] \d+`; kind keyword-inferred; persists |
| `my parts` / `custom parts` / `parts` | Lists custom parts (note: bare `parts` shadows the BOM contains-branch); also reachable via Library sheet |
| `remove part`/`delete part`/`forget part <q>` | Removes first custom part whose name/MPN/keys contain q |

### Memory
`remember <fact>` (dedupe exact-ci, FIFO cap 24),
`forget <fact>` (substring, removes all), `prefs` (list).
All three also manageable in the Library sheet (facts list, forget,
clear-all).

### File / system
`export gerbers`/`kicad`/`fab` → `~/Desktop/SiliconStudio-export/`
(KiCad PCB with rotation, Gerbers, SPICE netlist, STL enclosure,
`*.bom.csv`); `firmware` → save panel (.ino Arduino / .c ESP-IDF —
target chosen by the toolbar `firmwareTarget` picker);
`undo`/`revert`; `help`.

### UI surfaces (no command equivalent)
- **Design tab** (center picker): parameter sliders (board W/H/thickness,
  2/4/6-layer, solder-mask swatches, enclosure wall/bezel/radius/opacity —
  staged locally, committed on release), layer-stackup diagram,
  impedance-target table (per high-speed net: target Z₀, solved width,
  actual width, OK/Marginal), aggregated BOM table (MPN+name grouped,
  qty summed, refs joined), interactive netlist (tap → highlights member
  parts AND routed copper via `highlightRefs`/`highlightNet`).
- **Library sheet**: CustomPartsStore parts (remove) + SilliMemory facts
  (forget/clear).
- **Toolbar**: score badge, DRC badge, SI badge (tap → SI tab), health,
  Undo button, firmware-target picker, explode slider, camera presets
  (ISO/TOP/FRONT/SIDE — preserved across scene rebuilds).
- **Legend card**: camera presets, explode slider, net-highlight chip
  ("NET: X ×" clears).
- **Diff summary card**: `+a −r ~m ⟳rot` counts + per-item chips + Clear.
- **PCBTopView**: DRC violation courtyard outlines, per-net trace
  highlighting, rotated footprints.
- **Detail card**: shows rotation when non-zero; BOM row tap jumps here.

### Voice / gaze (secondary input)
- `VoiceController`: SFSpeechRecognizer (en-US) STT → same `handleChat`
  pipeline; AVSpeechSynthesizer spoken replies. Requires
  `NSSpeechRecognitionUsageDescription` + `NSMicrophoneUsageDescription`.
- `GazeCommands.resolve`: commands against the component under gaze —
  `what/explain` → its nets; `move/closer` → 15% toward board center;
  `boost/rail/volt` → its power nets' traceWidth → 1.0 mm.

---

## 5. Engineering Engines (verified)

### 5.1 DRC — `DesignRuleEngine.check`
Placement (top-left→center conversion internally; **rotation-aware
extents** — quarter-turns swap w/h):
- **Edge keepout**: non-connectors must keep 2 mm inside board edge → error
- **USB-C position**: connector with widthMm ≥6 must sit within 2 mm of
  (x=0, y=−hy+4) → warning
- **RF keepout**: non-power `.ic` with ctr.y < hy·0.25 (lower quarter)
  on top side → info
- **Overlap**: top-side parts (zMm ≥0) pairwise <2 mm clearance → error
- **Battery zone**: `.battery` above board midline → warning

Electrical (per net):
- Empty `routePoints` → error; power rail <0.5 mm → error;
  signal >0.3 mm → warning (**exempt for `SignalIntegrity.
  isHighSpeedNetName` nets — impedance-solved widths are wider by
  design**); any trace <0.15 mm → Fab error; zero nets → error

Fab: thickness outside 0.4–3.2 mm → warning; layerCount ∉ {2,4,6} →
error; enclosure < board → error; depth < thickness+2 → warning

PowerTree: no connector → error; no PMIC/charger/regulator-named `.ic`
→ warning; no battery → info; no `.passive` (decoupling) → warning

`autoFix` (used by `arrange`, agent loop, postProcess): widen power
traces to 0.5 mm; **clamp trace widths into the fabricable band**
(<0.15→0.15, >0.3→0.3 for non-HS signals, HS preserved); push edge
violators inside keepout (rotation-aware); iteratively push overlapping
top parts +X (≤4 passes); deepen enclosure to thickness+4 mm.
**No guarantee all violations resolve** — reports before→after counts.

### 5.2 DesignScorer (real weights)
Start 100; deductions:
- DRC: `min(40, errors·12 + warnings·4)`
- SI: `min(20, badHighSpeedNets·8)` (high-speed && verdict ≠ OK)
- Fit: −20 if tallest top part +2 mm > enclosure depth
  (height = `ComponentLibrary.spec.heightMM` else `kind.defaultHeightMm`)
- Power: −15 no power-rail nets; else −10 no charger/regulator-named part
- Connectivity: `min(15, unconnected·3)` (no net lists its reference)
- Supply chain: `min(10, highRisk·4)` via ComponentAdvisor

Grades: ≥95 A+, ≥90 A, ≥85 A−, ≥80 B+, ≥75 B, ≥70 B−, ≥65 C+,
≥60 C, ≥50 D, else F. Badge in topBar; `score` prints line items.

### 5.3 Signal Integrity (analytic)
High-speed heuristic shared via `SignalIntegrity.isHighSpeedNetName`:
net name contains `USB|MIPI|SPI|SDIO|DDR|CLOCK|LVDS`;
`isDiffPairNetName` adds `DP` → 90Ω-class diff pairs.
- Z₀ microstrip: `87/√(εr+1.41)·ln(5.98h/(0.8w+t))`, εr=4.4,
  h=0.6·boardThickness, w=traceWidth, t=0.035 mm; clamped 25–120 Ω
- Delay ≈180 ps/mm; length summed from `routePoints` "x,y" pairs
- Ringing = `min(60, |Z₀−50|/50·100·(len>30 ? 1.4 : 1))` %
- Eye = `max(5, 100 − ringing·1.5 − jitter)`, jitter=`min(30, delayPs/2000)`
- Verdict: ringing>35 → Violation; >20 or eye<60 → Marginal; else OK
- Synthetic 80-sample eye trace for sparkline

**ImpedanceSolver** (same file): Hammerstad–Jensen Z₀ forward model +
60-iteration bisection `microstripWidth(forZ0:heightMm:)`.
Sanity-verified: 50Ω on 0.96 mm FR4 → 1.85 mm, solves back to 50.0 Ω.
Design tab shows inner-layer stripline estimate (~0.8× width) for
4/6-layer boards — labeled estimate.

**Not modeled:** true layer stackup dielectric model, odd/even-mode
coupled diff impedance, length matching, termination, via stubs.
h=0.6·thickness is a proxy even for inner layers.

### 5.4 MechanicalAnalysis
- **Drop test**: 1.5 m free-fall, v=√(2·9.81·1.5)=5.42 m/s;
  mass heuristic = (battery? 40 g : 10 g) + 25 g board + 15 g shell
  → 50–75 g; E=½mv²; peakForce = m·v/0.003 (3 mm stop distance)
  ≈ 90–136 N. Hotspots: 4 enclosure corners (stress 92), display glass
  (74), battery joints (68), USB-C (55). Verdict thresholds 400/800 N —
  **currently unreachable, always "ACCEPTABLE"** (see §8).
- `housingFeatures`: ≥1 button (or keyword switch/button/tactile),
  speaker (speaker/audio/mic), camera (camera/lens/photo).

### 5.5 ComponentAdvisor
9-rule substring table (ESP32-S3, ESP32, TP4056, BME280, AMS1117,
SX1262, SSD1351/AMOLED, RP2040, STM32) → risk + pin-adjacent
alternates + note. **All rules are .low/.medium — `.high` never occurs**,
so the scorer's supply-chain deduction is currently unreachable (§8).

### 5.6 HardwareDiff
By designator: added/removed; moved if |ΔxMm|>0.5 or |ΔyMm|>0.5
(stored top-left coords — a board resize makes every part "move");
`.rotated` kind when `rotationDeg` differs; nets added/removed by
name. "Previous version" = node before `currentID` in the timeline
array; requires ≥2 nodes and an in-memory timeline (lost on relaunch —
§8).

### 5.7 postProcess exactness chain (order matters)
1. `snapAndClamp` — component centers → 0.5 mm grid; `clampPartsToBoard`
   pulls non-connectors inside the rotation-aware 2 mm keepout;
   enclosure ≥ board+4 mm all axes, depth ≥ thickness+2.
2. `resolvePartNumbers` — empty/whitespace-containing partNumbers →
   CustomPartsStore.match → RealPartsCatalog.match → passiveMPN.
   Datasheet MPNs untouched.
3. Route every net's consecutive node pairs via C++ `ss_route_trace`
   (0.5 mm grid, ≤16 waypoints) → `routePoints`, `routedTraces`,
   `routedTraceWidths`, `routedTraceNetIndices`.
4. `assignImpedanceWidths` — high-speed nets get
   `ImpedanceSolver.microstripWidth` for 50Ω (45Ω odd-mode diff),
   clamped 0.15–1.0 mm.
5. DRC → autoFix → one recursive `postProcess(skipDRC: true)` if fixes.

`restoreLastProject`/`openProject` re-run `postProcess(skipDRC: true)`
when `routedTraceNetIndices` is empty so old archives regain net
highlighting.

---

## 6. Pipeline

1. **Generate**: prompt → LLM architect JSON (`AIHardwareSpec`) →
   `project(from:)` maps to `HardwareProject`:
   partNumber = CustomPartsStore → RealPartsCatalog → passiveMPN →
   ComponentLibrary marking → name; dims = CustomPart → ComponentLibrary
   (`isCatalogMatch`) → spec values; kindMap + `inferKind` fallback.
2. **postProcess**: exactness chain (§5.7).
3. **Sim**: `runSimulation(spice)` → `ss_run_transient` analytic RC
   transient (240 samples). `runNgspiceNetlist` exists in C++ for
   netlist-based sim but the UI path uses the analytic core.
4. **Auto-review**: on `isGenerating`→false, if `project.id` ≠
   `lastAutoReviewedID`, +4 s `deepReview()` posts an LLM review to chat
   (once per project id; silent skip on failure).
5. **Autosave**: project changes debounce-save to
   `~/Library/Application Support/SiliconStudio/last_project.json`;
   restored on launch (skipped under `-autoGenerate`).

**Concurrency:** commands run on MainActor; generation is async.
Commands issued during generation mutate whichever project is current —
no explicit lock (see §8).

---

## 7. Non-Functional

- **Persistence**: autosave JSON (schemaVersioned); memory/custom parts
  UserDefaults (`silli.learnedFacts`, `silli.customParts`); timeline
  **in-memory only**
- **Offline-first**: catalog/footprints/sim/router fully local; LLM and
  web search degrade gracefully; generation has offline synthesizer
- **Performance**: SceneKit LOD tiers; HDR post stack; energy pulses
  via per-frame node animation; catalog match microseconds
- **Tests**: `make test` compiles all Foundation-level engines + C++
  core into a headless harness — 122 assertions, 0 failures
- **Debug flags**: `-autoGenerate`, `-autoWindowShot`,
  `-autoViewportShot`, `-autoSnapshot`, `-dumpProject`

---

## 8. Known Gaps & Limitations (honest register)

| # | Gap | Impact |
|---|---|---|
| G1 | No physical height/mass/package on BOMItem (rotationDeg now modeled) | Drop test uses heuristics; fit uses ComponentLibrary heightMM where known |
| G3/G4/G49 | No true layer stackup, diff pairs, per-net layer, impedance class | ImpedanceSolver is microstrip-only; stripline row is a ~0.8× estimate; `3 layers` still triggers a DRC error |
| G7 | `zMm` is a mount-side flag (≥0/＜0), not a coordinate; 0 = top | Documented convention; physical z undefined |
| G9 | RealPart has no footprint/kind link | ~330 MPNs vs ~100 footprints; unmatched parts fall back to name/kind defaults |
| G10 | CustomPart has w×h dims but no package style | adequate for placement, not for pin-accurate rendering |
| G11 | 7 ComponentKinds; CustomPart.kind is a free String | coarse taxonomy; custom kinds don't map to render detail tiers |
| G28 | Name-resolution ties pick array order | ambiguous names ("the sensor") resolve silently |
| G31 | No new/open/save/save-as, exact-dimension, DRC-rule, title, or screenshot commands | file ops via autosave + export only |
| G36/G37 | 3D geometry is procedural per kind/name keywords; FR4/env assets generated in code | no real STEP/mesh models |
| G38 | LLM backend = Devin CLI (`devin -p`) or local OpenAI-compatible endpoints; no retry/rate-limit handling beyond try/catch | privacy: prompts leave device on Devin endpoint |
| G39/G40 | Share exporter = self-contained HTML (Three.js via unpkg CDN + optional localhost Ollama); DuckDuckGo Lite scrape has no fallback/ToS handling | share file needs network for CDN; search may break |
| G42/G61 | Timeline in-memory; nodes store full project copies | after relaunch, `diff`/`undo` unavailable; memory grows with edits |
| G44 | No generation/command mutex | commands during generation mutate live project |
| G46 | "High-risk" advisor rule unreachable (.high unused) | supply-chain deduction dead code today |
| G47/G48 | DRC constants hard-coded (2 mm keepout/clearance, 0.5/0.3/0.15 mm traces) | no per-net-class rules; 2 mm is loose for dense 0603 designs |
| G50 | Drop-test mass model fixed; verdict thresholds (400/800 N) unreachable → always ACCEPTABLE | mechanical verdict currently non-informative |
| G51 | No DFM rules (annular ring, drill size, mask expansion, silkscreen clearance) | fab export is layout-geometry only |
| G53 | Diff "moved" uses stored coords → board resize marks all parts moved | cosmetic noise in diffs |
| G55 | "bottom" = −y edge AND z<0 face | resolved by context (edge vs face) but overloaded |
| G57 | Manufacturer not stored on BOMItem — re-derived via catalog at export; `Footprint_mm` = `WxH` of footprint dims | CSV accurate for catalog parts, "Generic" otherwise |
| G59 | Three grids coexist: router/exactness 0.5 mm, `add` scan 2 mm, `move` default 2 mm | `add`/`move` placements get re-snapped to 0.5 mm on next postProcess, but manual edits aren't grid-snapped until then |
| G62 | Net highlight covers whole-net copper, not individual segments; chip lives in legend card (3D tab only) | highlight persists until another net/clear/regeneration |
| G63 | Impedance solver uses h=0.6·thickness proxy for all layers | inner-layer widths are estimates, not field solves |
| G64 | Tests are a compiled script harness, not XCTest | no per-test reporting/CI integration; SwiftUI paths untested |
| G65 | `schemaVersion` is stamped but no migration functions exist yet | v1 is current; future versions need explicit migration steps in the decoder |

---

## 9. File Map

| File | Responsibility |
|---|---|
| `ContentView.swift` | Root layout, chat parser + all commands, chrome, auto-review, autosave, mutate/undo/quick-action helpers |
| `AIHardwareOrchestrator.swift` | Spec synthesis, prompts (architect/chat/auto-review), part resolution, `postProcess` exactness chain (snapAndClamp/clampPartsToBoard/resolvePartNumbers/assignImpedanceWidths), `runSimulation`, autosave/restore, `backendLabel` |
| `Models.swift` | HardwareProject/BOMItem/Net/Enclosure/Spice/AIHardwareSpec + schemaVersion |
| `DesignVerification.swift` | Unified verification report (DRC/SI/MECH/EXACT/ELEC + scorer) |
| `PinDatabase.swift` | Datasheet pinouts for ~65 component families |
| `ElectricalValidator.swift` | Pin existence/class/conflict + rail-voltage checks |
| `ElectricalRepair.swift` | Deterministic pin repair to fixpoint |
| `FeatureAugmenter.swift` | Auto-adds missing prompt features (14 domains) |
| `JLCPartsClient.swift` | jlcsearch API: LCSC #s, stock, prices, cost estimate |
| `NgspiceRunner.swift` | Optional ngspice transient backend |
| `KiCadDrcRunner.swift` | Optional kicad-cli fab-grade DRC on exports |
| `FreeroutingBridge.swift` | Specctra DSN→SES autorouting (jar or native CLI) |
| `RealPartsCatalog.swift` | ~330 MPNs (3 tables), longest-key-wins + compact match, `passiveMPN`, `search`, `CustomPart`/`CustomPartsStore` |
| `ComponentLibrary.swift` | Datasheet-accurate footprints/specs |
| `SilliBrain.swift` | SilliMemory + DesignScorer |
| `DesignRuleEngine.swift` | DRC check + autoFix + powerTree/interface checks + layout heuristics + PartLimits current budgets |
| `SignalIntegrity.swift` | Analytic SI estimator + ImpedanceSolver + net-name classifiers |
| `MechanicalAnalysis.swift` | Drop test + housing features |
| `ComponentAdvisor.swift` | Second-source risk table |
| `HardwareDiff.swift` | Version diffing (added/removed/moved/rotated/nets) |
| `DesignTimeline.swift` | Branching timeline (in-memory) |
| `ManufacturingExporter.swift` | KiCad/Gerber/BOM/CPL/JLCPCB-BOM/HTML-BOM/SPICE/DSN/STL export (9 files) |
| `FirmwareGenerator.swift` | Arduino .ino / ESP-IDF .c scaffold |
| `WebSearch.swift` | DuckDuckGo Lite search |
| `WebShareExporter.swift` | Self-contained HTML BOM/3D viewer |
| `HardwareAgent.swift` | Autonomous verify/optimize tool loop |
| `GazeCommands.swift` | Gaze-targeted command resolution |
| `VoiceController.swift` | STT/TTS voice co-pilot |
| `Glass.swift` | Frosted-glass window styling |
| `LODTiers.swift` | 3D detail scaling |
| `Views/Hardware3DViewport.swift` | SceneKit renderer + HDR post stack, energy pulses, camera presets, highlightNet/highlightRefs, rotated assemblies |
| `Views/DesignViews.swift` | Schematic/BOM/DRC/timeline/SI panels + Design tab + Library/DropReport sheets + PCBTopView |
| `Views/GenerationEffectWebView.swift` | WebGL generation shader + frosted frame |
| `Core/SimulationEngine.cpp/.hpp` | C++ router, transient sim, ngspice hook |
| `Tests/LogicTests/main.swift` | Headless logic-test harness (299 assertions) |
| `Makefile` | build / test / run / clean |
| `SiliconStudioApp.swift` | App entry, glass window, debug flags |
