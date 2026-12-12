# SiliconStudio

Native macOS AI hardware generator (SwiftUI + SceneKit + C++), bundle id `com.siliconstudio.mac`.

## Open & build

Requires Xcode 15+ on Apple Silicon. Open `SiliconStudio.xcodeproj` and build the
`SiliconStudio` target (⌘R). No package dependencies — everything is in-tree.

## Architecture

- `SiliconStudio/AIHardwareOrchestrator.swift` — prompt → `HardwareProject`.
  Uses an OpenAI-compatible chat-completions endpoint when an API key is set;
  otherwise falls back to a deterministic keyword synthesizer.
- `SiliconStudio/Views/Hardware3DViewport.swift` — SceneKit stage: emerald FR4
  PCB, gold Manhattan-routed traces, ICs/connectors/battery/display, and a
  translucent glass-blue enclosure with orbit/zoom, visibility toggle, and
  explode view.
- `SiliconStudio/Core/SimulationEngine.{hpp,cpp}` — C++ core exposed to Swift
  via `SiliconStudio-Bridging-Header.h` → `SimulationEngineC.h`:
  `routePCBTrace` (45° Manhattan router), `runNgspiceNetlist` (ngspice batch
  with analytic RC fallback), `exportEnclosureSTL` (watertight binary STL
  with bezel lip + USB-C cutout).
- `SiliconStudio/ManufacturingExporter.swift` — writes `.kicad_pcb`,
  RS-274X `.gtl`, SPICE `.cir`, and `.stl`, all stamped
  `SiliconStudio (com.siliconstudio.mac)`.
- `SiliconStudio/ContentView.swift` — 3-pane `NavigationSplitView`:
  prompt/BOM sidebar, 3D viewport, SPICE inspector with live Charts.

## Verification done on this machine

- `clang++ -std=c++17` compiles `SimulationEngine.cpp` cleanly; router,
  transient solver, and STL export were exercised with a test harness.
- Non-UI Swift files pass `swiftc -typecheck` against the macOS SDK.
- UI files pass `swiftc -parse`; full typecheck requires Xcode (SwiftUI macro
  plugins are not in Command Line Tools).
