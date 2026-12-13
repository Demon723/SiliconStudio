# SiliconStudio

Native macOS AI hardware generator (SwiftUI + SceneKit + C++), bundle id `com.siliconstudio.mac`.
Prompt → verified PCB: placement, pin-accurate netlists, autorouting, DRC,
SPICE simulation, and fabrication exports.

## Open & build

Requires Xcode 15+ on Apple Silicon. Open `SiliconStudio.xcodeproj` and build the
`SiliconStudio` target (⌘R). No package dependencies — everything is in-tree.

```sh
make test   # compile + run the 317-check logic suite (no Xcode needed)
xcodebuild -project SiliconStudio.xcodeproj -scheme SiliconStudio build
```

## Pipeline

Every generation passes through `AIHardwareOrchestrator.postProcess`:

1. **Exactness** — 0.5 mm grid snap, keepout clamp, enclosure fit, real MPNs
2. **Electrical repair** — `ElectricalRepair` fixes phantom/wrong-class/
   conflicting pins to a fixpoint; `ElectricalValidator` verifies against
   `PinDatabase` datasheet pinouts (~65 part families)
3. **Feature conformance** — `featureGaps` checks the design contains what the
   prompt asked for; `FeatureAugmenter` auto-adds missing features (display,
   sensor, GPS, LoRa, camera, audio, battery, ethernet, motor, SD, WiFi/BT/AI)
   with correct buses, pull-ups, decoupling, and GPIO allocation
4. **Routing** — C++ Manhattan router, or `freerouting`/`kicad-cli` when
   installed; impedance-sized trace widths for high-speed nets
5. **Verification** — `DesignRuleEngine` DRC (placement, fab, power tree,
   interface completeness, layout heuristics, rail-current budgets),
   `DesignVerification` composite grade; `passed=true` only when all domains
   are clean

## Integrations (all optional, graceful fallback)

| Tool | Detects | Provides |
|---|---|---|
| ngspice | `KICAD`-style PATH/`/opt/homebrew` | real SPICE transient on the power rail |
| freerouting | `FREEROUTING_CLI`/`FREEROUTING_JAR`, `~/freerouting/` | Specctra autorouting, SES import |
| kicad-cli | `KICAD_CLI`, `/Applications/KiCad.app` | fab-grade DRC on exported boards |
| jlcsearch API | network | live LCSC numbers, stock, prices, BOM cost |

## Exports (11 files per board)

`.kicad_pcb`, `.gtl` Gerber, `.cir` SPICE, `.bom.csv`, `.cpl.csv` pick-and-place,
`.jlcpcb-bom.csv` (LCSC column filled when resolvable), `.bom.html` interactive
BOM (sortable/filterable, priced), `.dsn` Specctra, `.preflight.txt` consistency
report, `.quote.txt` JLCPCB cost estimate, `enclosure.stl`.

## Chat commands

Natural-language board edits plus `autoroute`/`reroute` (freerouting),
`verify`, `score`, `diff`, and export commands.

## Honest limits

- Pin database covers ~65 common families; unknown parts report "unverified",
  not validated
- DSN pin geometry is approximated on component edges — autorouting study,
  not fabrication sign-off
- Ratings in `PartLimits` are datasheet-typical heuristics, warnings only
