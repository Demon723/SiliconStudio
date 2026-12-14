import Foundation

var pass = 0, fail = 0
var failures: [String] = []
func check(_ cond: Bool, _ name: String) {
    if cond { pass += 1; print("  PASS  \(name)") }
    else { fail += 1; failures.append(name); print("  FAIL  \(name)") }
}
func section(_ s: String) { print("\n=== \(s) ===") }

func bom(_ ref: String, _ name: String, _ kind: ComponentKind,
         _ x: Double, _ y: Double, _ w: Double = 4, _ h: Double = 4,
         _ z: Double = 1.6) -> BOMItem {
    BOMItem(reference: ref, name: name, partNumber: "TST-\(ref)", kind: kind,
            quantity: 1, xMm: x, yMm: y, widthMm: w, heightMm: h,
            value: "1", layer: 0, zMm: z)
}

func baseProject() -> HardwareProject {
    HardwareProject(
        name: "Test: widget", summary: "test",
        pcbWidthMm: 60, pcbHeightMm: 80,
        components: [
            bom("J1", "USB-C Receptacle 16-pin", .connector, 30, 77.6, 9, 3.2),
            bom("U1", "ESP32-S3-WROOM-1", .ic, 30, 25, 18, 18),
            bom("U2", "TP4056 LiPo Charger", .ic, 15, 66, 5, 5),
            bom("BAT1", "LiPo 1000mAh 3.7V", .battery, 38, 55, 25, 17, 2.2),
            bom("C1", "100nF capacitor 0603", .passive, 24, 30, 1.6, 0.8),
            bom("C2", "100nF capacitor 0603", .passive, 20, 65, 1.6, 0.8),
            bom("ESD1", "USBLC6-2SC6 ESD Protection", .passive, 33, 74, 2.5, 1.2),
            bom("R1", "10k resistor 0603", .passive, 36, 30, 1.6, 0.8),
            bom("R3", "5.1k resistor 0603", .passive, 10, 70, 1.6, 0.8),
            bom("R4", "5.1k resistor 0603", .passive, 14, 70, 1.6, 0.8),
        ],
        nets: [
            ElectricalNet(name: "VBUS", nodes: ["J1", "U2"], routePoints: ["10,70","30,70","30,60"],
                          traceWidthMm: 0.6, isPowerRail: true),
            ElectricalNet(name: "3V3", nodes: ["U2", "U1", "C2"], routePoints: ["20,60","20,40","30,35"],
                          traceWidthMm: 0.6, isPowerRail: true),
            ElectricalNet(name: "GPIO", nodes: ["U1", "R1"], routePoints: ["38,28","40,28"],
                          traceWidthMm: 0.25, isPowerRail: false),
            ElectricalNet(name: "USB_D+", nodes: ["J1", "U1", "ESD1"], routePoints: ["30,74","30,40","26,30"],
                          traceWidthMm: 0.25, isPowerRail: false),
            // USB-C CC pulldowns — required for the port to enumerate.
            ElectricalNet(name: "CC1", nodes: ["J1", "R3"], routePoints: ["26,74","12,71"],
                          traceWidthMm: 0.2, isPowerRail: false),
            ElectricalNet(name: "CC2", nodes: ["J1", "R4"], routePoints: ["34,74","15,71"],
                          traceWidthMm: 0.2, isPowerRail: false),
        ],
        enclosure: EnclosureSpec(widthMm: 64, heightMm: 84, depthMm: 10,
                                 wallMm: 1.2, bezelMm: 3),
        spice: SpiceSpec(supplyVoltage: 5, loadResistanceOhm: 50,
                         decouplingCapacitanceUF: 10, simSeconds: 0.01))
}

// ---------- Models ----------
section("Models: Codable round-trip")
do {
    let p = baseProject()
    let data = try JSONEncoder().encode(p)
    let back = try JSONDecoder().decode(HardwareProject.self, from: data)
    check(back.components.count == p.components.count && back.nets.count == p.nets.count,
          "HardwareProject round-trips components+nets")
    check(back.pcbWidthMm == 60 && back.enclosure.depthMm == 10, "scalar fields survive")
    check(back.components[0].zMm == 1.6, "zMm survives")
}

// ---------- LOD tiers ----------
section("LODZone boundaries")
do {
    check(LODZone.zone(forDistance: 10) == .dieView, "d=10 → dieView")
    check(LODZone.zone(forDistance: 24.9) == .dieView, "d=24.9 → dieView")
    check(LODZone.zone(forDistance: 25) == .insideCase, "d=25 → insideCase")
    check(LODZone.zone(forDistance: 60) == .casingWire, "d=60 → casingWire")
    check(LODZone.zone(forDistance: 160) == .product, "d=160 → product")
    check(LODZone.insideCase.showVias && LODZone.product.boardTransparency == 1.0 &&
          LODZone.dieView.showDie && !LODZone.product.casingHidden,
          "zone flags consistent")
}

// ---------- SilliMemory ----------
section("SilliMemory")
do {
    SilliMemory.clear()
    check(SilliMemory.remember("always use ESP32-S3"), "remember new fact")
    check(!SilliMemory.remember("Always Use ESP32-S3"), "dedup case-insensitive")
    check(SilliMemory.facts.count == 1, "one fact stored")
    check(SilliMemory.promptBlock.contains("ESP32-S3"), "promptBlock injects fact")
    for i in 0..<30 { SilliMemory.remember("fact number \(i)") }
    check(SilliMemory.facts.count == 24, "cap at 24 facts (FIFO)")
    check(!SilliMemory.facts.contains("always use ESP32-S3"), "oldest evicted")
    let removed = SilliMemory.forget(matching: "fact number")
    check(removed == 24, "forget removes 24 substring matches (got \(removed))")
    SilliMemory.clear()
}

// ---------- DesignScorer ----------
section("DesignScorer")
do {
    let good = baseProject()
    for v in DesignRuleEngine.check(good) { print("    DRC[\(v.severity)] \(v.category): \(v.message)") }
    let r1 = DesignScorer.evaluate(good)
    print("    score=\(r1.score) grade=\(r1.grade) lines=\(r1.lines)")
    check(r1.score >= 50 && r1.score <= 100, "score in range")
    var bad = baseProject()
    bad.components.append(bom("X1", "mystery", .ic, 1, 1, 50, 50))   // overlaps + edge violation
    bad.nets[0].routePoints = []                                    // unrouted
    bad.nets[0].traceWidthMm = 0.2                                  // thin power
    bad.layerCount = 3
    let r2 = DesignScorer.evaluate(bad)
    print("    bad score=\(r2.score) grade=\(r2.grade)")
    check(r2.score < r1.score, "broken design scores lower")
    check(r2.lines.count > 1, "deduction lines reported")
}

// ---------- DesignRuleEngine ----------
section("DesignRuleEngine.check / autoFix")
do {
    var bad = baseProject()
    bad.components.append(bom("X1", "Overlap Test IC", .ic, 30, 25, 10, 10)) // overlaps U1
    bad.components.append(bom("X2", "Edge Violator", .ic, 1, 1, 10, 10))    // edge keepout
    bad.nets[2].routePoints = []                                              // unrouted
    bad.nets[0].traceWidthMm = 0.2                                             // thin power
    bad.layerCount = 3
    let v = DesignRuleEngine.check(bad)
    let errs = v.filter { $0.severity == .error }
    print("    violations=\(v.count) errors=\(errs.count)")
    check(errs.count >= 4, "detects overlap+edge+unrouted+layer errors")
    check(v.contains { $0.message.contains("keepout") }, "edge keepout flagged")
    check(v.contains { $0.message.contains("no routed path") }, "unrouted net flagged")
    check(v.contains { $0.message.contains("Layer count") }, "bad layer count flagged")

    let (fixed, fixes) = DesignRuleEngine.autoFix(bad)
    print("    fixes: \(fixes)")
    check(!fixes.isEmpty, "autoFix produces fixes")
    check(fixed.nets[0].traceWidthMm == 0.5, "power trace widened to 0.5")
    check(fixed.enclosure.depthMm >= bad.pcbThicknessMm + 4 ||
          fixed.enclosure.depthMm == bad.enclosure.depthMm, "enclosure depth sane")
    let vAfter = DesignRuleEngine.check(fixed)
    check(vAfter.filter { $0.severity == .error }.count < errs.count,
          "error count reduced after autoFix (\(errs.count)→\(vAfter.filter { $0.severity == .error }.count))")
}

// ---------- SignalIntegrity ----------
section("SignalIntegrity.analyze")
do {
    let p = baseProject()
    let reports = SignalIntegrity.analyze(p)
    let usb = reports.first { $0.netName == "USB_D+" }!
    let gpio = reports.first { $0.netName == "GPIO" }!
    check(usb.isHighSpeed, "USB_D+ flagged high-speed")
    check(["OK", "Marginal", "Violation"].contains(usb.verdict), "USB verdict valid: \(usb.verdict)")
    check(usb.impedanceOhm > 20 && usb.impedanceOhm < 120, "Z0 estimate plausible: \(String(format: "%.0f", usb.impedanceOhm))Ω")
    check(usb.eyeSamples.count == 80, "eye diagram has 80 samples")
    check(!gpio.isHighSpeed && gpio.verdict == "—", "GPIO skipped as low-speed")
    // Malformed routePoints must not crash (pre-fix: a[1] out-of-bounds).
    var malformed = p
    malformed.nets[0].routePoints = ["10,70", "bad", "30,70", "30,60"]
    let rep2 = SignalIntegrity.analyze(malformed)
    check(rep2.count == reports.count, "malformed routePoints handled without crash")
}

// ---------- MechanicalAnalysis ----------
section("MechanicalAnalysis")
do {
    let p = baseProject()
    let d = MechanicalAnalysis.dropTest(p)
    print("    v=\(String(format: "%.1f", d.impactVelocity))m/s F=\(String(format: "%.0f", d.peakForce))N verdict=\(d.verdict)")
    check(abs(d.impactVelocity - 5.42) < 0.1, "impact velocity ≈ √(2·9.81·1.5)")
    check(d.hotspots.count >= 4, "4 corner hotspots + extras (\(d.hotspots.count))")
    check(d.peakForce > 0 && d.impactEnergy > 0, "energy/force positive")
    let f = MechanicalAnalysis.housingFeatures(p)
    check(f.buttons >= 1, "always ≥1 side button")
    check(!f.speaker && !f.camera, "no speaker/camera detected in base project")
}

// ---------- RealPartsCatalog ----------
section("RealPartsCatalog")
do {
    check(RealPartsCatalog.match("ESP32-S3-WROOM-1") != nil, "matches ESP32-S3")
    check(RealPartsCatalog.match("esp32s3 dev board") != nil, "compact match esp32s3")
    check(RealPartsCatalog.match("MAX98357A audio amp")?.mpn.contains("MAX98357") == true,
          "longest-key-wins beats generic 'amplifier'")
    check(RealPartsCatalog.match("definitely not a part xyzzy") == nil, "no match → nil")
    if let mpn = RealPartsCatalog.passiveMPN(name: "10k resistor 0603") {
        check(mpn.contains("RC0603") && mpn.contains("10K"), "Yageo R code: \(mpn)")
    } else { check(false, "passiveMPN resistor nil") }
    if let mpn = RealPartsCatalog.passiveMPN(name: "100nF capacitor 0402") {
        check(mpn.contains("GRM155") && mpn.contains("104"), "Murata C code: \(mpn)")
    } else { check(false, "passiveMPN cap nil") }
    check(RealPartsCatalog.passiveMPN(name: "TP4056 charger") == nil, "non-passive → nil")
    let hits = RealPartsCatalog.search("esp32")
    check(hits.count >= 3, "search 'esp32' returns \(hits.count) hits")
    check(RealPartsCatalog.search("zzzznomatch").isEmpty, "search miss → empty")
}

// ---------- CustomPartsStore ----------
section("CustomPartsStore")
do {
    let store = CustomPartsStore.shared
    _ = store.remove(matching: "TESTPART")   // clean slate
    let cp = CustomPart(name: "TESTPART flux sensor", mpn: "TEST-001",
                        manufacturer: "Acme", widthMM: 3.2, heightMM: 3.2,
                        kind: "sensor", keys: CustomPartsStore.keys(for: "TESTPART flux sensor"))
    store.add(cp)
    check(store.match("testpart module")?.mpn == "TEST-001", "custom part matches")
    check(RealPartsCatalog.match("TESTPART flux sensor")?.mpn == "TEST-001",
          "custom wins over built-in catalog")
    check(RealPartsCatalog.search("testpart").contains { $0.custom }, "search finds custom")
    check(store.remove(matching: "TEST-001") != nil, "remove by MPN")
    check(store.match("testpart") == nil, "gone after remove")
}

// ---------- ComponentLibrary ----------
section("ComponentLibrary.spec")
do {
    let esp = ComponentLibrary.spec(for: "ESP32-S3-WROOM-1")
    check(esp.isCatalogMatch && esp.totalPins > 0, "ESP32-S3 has pin spec (\(esp.totalPins) pins)")
    let r = ComponentLibrary.spec(for: "10k resistor 0603")
    check(r.marking == "0603", "0603 package detected")
    let unk = ComponentLibrary.spec(for: "zzz unknown widget")
    check(!unk.isCatalogMatch, "unknown → generic fallback")
}

// ---------- ComponentAdvisor ----------
section("ComponentAdvisor.analyze")
do {
    let p = baseProject()   // has TP4056
    let adv = ComponentAdvisor.analyze(p)
    check(adv.contains { $0.partName.contains("TP4056") && $0.risk == .low },
          "TP4056 gets substitution advice")
    let tp = adv.first { $0.partName.contains("TP4056") }
    check(tp?.suggestions.contains { $0.contains("MCP73831") } == true,
          "TP4056 suggests MCP73831 alternate")
    var clean = baseProject()
    clean.components.removeAll { $0.name.contains("TP4056") || $0.name.contains("ESP32") }
    check(ComponentAdvisor.analyze(clean).isEmpty, "no advice for unknown parts")
}

// ---------- HardwareDiffEngine ----------
section("HardwareDiffEngine.diff")
do {
    let old = baseProject()
    var new = baseProject()
    new.components[1].xMm += 5                       // U1 moved
    new.components.append(bom("U9", "New Sensor", .sensor, 30, 45))  // added
    new.components.remove(at: 4)                    // C1 removed
    new.nets.append(ElectricalNet(name: "I2C_SDA", nodes: ["U1", "U9"]))
    let d = HardwareDiffEngine.diff(old: old, new: new)
    print("    +\(d.addedCount) -\(d.removedCount) ~\(d.movedCount)")
    check(d.addedCount >= 2, "added component + net detected")
    check(d.items.contains { $0.kind == .removed && $0.ref == "C1" }, "C1 marked removed")
    check(d.movedCount == 1, "one moved part")
    check(d.items.contains { $0.kind == .moved && $0.ref == "U1" }, "U1 marked moved")
}

// ---------- DesignTimeline ----------
section("DesignTimeline")
do {
    var t = DesignTimeline()
    let p1 = baseProject()
    t.commit(p1, label: "v1")
    var p2 = baseProject(); p2.components.append(bom("U9", "Extra", .sensor, 30, 45))
    t.commit(p2, label: "v2")
    check(t.nodes.count == 2 && t.currentID == t.nodes[1].id, "commit chain")
    check(t.node(t.nodes[0].id)?.partCount == p1.components.count, "node stats")
    let merged = DesignTimeline.merge(p1, p2, name: "test")
    check(merged.components.count == p2.components.count, "merge keeps union")
    check(merged.name.contains("merged"), "merge labels result")
}

// ---------- FirmwareGenerator ----------
section("FirmwareGenerator")
do {
    let p = baseProject()
    let ino = FirmwareGenerator.arduinoSketch(p)
    check(ino.contains("#define PIN_SPI_SCK"), "sketch has pin defines")
    check(ino.contains("app_main") == false && ino.contains("void setup()"), "ino has setup()")
    check(ino.contains("TP4056") == false, "no raw part names leak (nets only)")
    let c = FirmwareGenerator.espIdfMain(p)
    check(c.contains("app_main") && c.contains("spi_bus_initialize"), "IDF main has app_main + SPI init")
    check(FirmwareGenerator.pinMap(for: p).spiSCK == 12, "pin map deterministic")
}

// ---------- GazeCommands ----------
section("GazeCommands.resolve")
do {
    var p = baseProject()
    let comp = p.components[1]   // U1
    let before = comp.xMm
    let r1 = GazeCommands.resolve("what is this", comp: comp, project: &p)
    check(r1.contains("U1") && r1.contains("ESP32"), "explain returns ref+name+kind")
    _ = GazeCommands.resolve("move this", comp: comp, project: &p)
    check(p.components[1].yMm != 25, "move shifts component toward center")
    let r3 = GazeCommands.resolve("boost this rail", comp: p.components[0], project: &p)
    check(r3.contains("1.0mm") || r3.contains("No power"), "boost responds: \(r3.prefix(40))")
}

// ---------- ManufacturingExporter ----------
section("ManufacturingExporter")
do {
    let out = URL(fileURLWithPath: "/tmp/sstest_export")
    try? FileManager.default.removeItem(at: out)
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let res = ManufacturingExporter.exportAll(project: baseProject(), to: out)
    print("    written=\(res.written) errors=\(res.errors)")
    check(res.errors.isEmpty, "export has no errors")
    check(res.written.contains { $0.hasSuffix(".kicad_pcb") }, "kicad_pcb written")
    check(res.written.contains { $0.hasSuffix(".gtl") }, "gerber written")
    check(res.written.contains { $0.hasSuffix(".stl") }, "STL written")
    check(res.written.contains { $0.hasSuffix(".csv") }, "BOM CSV written")
    let kicad = try? String(contentsOf: out.appendingPathComponent(res.written.first { $0.hasSuffix(".kicad_pcb") }!), encoding: .utf8)
    check(kicad?.contains("footprint") == true || kicad?.contains("kicad_pcb") == true, "kicad file has content")
    let gbr = try? String(contentsOf: out.appendingPathComponent(res.written.first { $0.hasSuffix(".gtl") }!), encoding: .utf8)
    check(gbr?.contains("%") == true, "gerber has RS-274X header")
}

// ---------- WebShareExporter ----------
section("WebShareExporter")
do {
    let html = WebShareExporter.html(project: baseProject(), password: "pw123")
    check(html.contains("Test: widget") || html.contains("widget"), "html embeds project")
    check(html.contains("PW_HASH"), "password stored as hash, not plaintext")
    check(html.contains("<") && html.count > 5000, "substantial html (\(html.count) bytes)")
}

// ---------- C++ simulation core ----------
section("C++ SimulationEngine")
do {
    var xs = [Double](repeating: 0, count: 16), ys = [Double](repeating: 0, count: 16)
    let n = xs.withUnsafeMutableBufferPointer { xb in
        ys.withUnsafeMutableBufferPointer { yb in
            Int(ss_route_trace(10, 10, 50, 30, 0.5, 16, xb.baseAddress, yb.baseAddress))
        }
    }
    check(n >= 2, "router returns ≥2 points (n=\(n))")
    if n >= 2 {
        // 45°-Manhattan by design: every waypoint must snap to the 0.5mm grid.
        var onGrid = true
        for i in 0..<n {
            if abs(xs[i] * 2 - (xs[i] * 2).rounded()) > 0.001 ||
               abs(ys[i] * 2 - (ys[i] * 2).rounded()) > 0.001 { onGrid = false }
        }
        check(onGrid, "all waypoints snap to 0.5mm grid")
        check(abs(xs[n-1] - 50) < 0.01 && abs(ys[n-1] - 30) < 0.01, "route ends at target")
    }
    var t = [Double](repeating: 0, count: 200), v = [Double](repeating: 0, count: 200), ma = [Double](repeating: 0, count: 200)
    let rc = t.withUnsafeMutableBufferPointer { tb in
        v.withUnsafeMutableBufferPointer { vb in
            ma.withUnsafeMutableBufferPointer { mb in
                ss_run_transient(5.0, 50, 10, 0.01, 200, 200,
                                 tb.baseAddress, vb.baseAddress, mb.baseAddress)
            }
        }
    }
    check(rc == 0, "transient sim returns 0")
    check(v.contains { $0 > 4.0 }, "rail charges toward 5V (max=\(String(format: "%.2f", v.max() ?? 0)))")
    let stlPath = "/tmp/sstest_export/test_enclosure.stl"
    let src = ss_export_enclosure_stl(stlPath, 60, 80, 10, 1.2, 3, 9, 3)
    check(src == 0, "STL export returns 0")
    if let data = try? Data(contentsOf: URL(fileURLWithPath: stlPath)), data.count > 100 {
        let tris = data.withUnsafeBytes { $0.load(fromByteOffset: 80, as: UInt32.self) }
        let expected = 84 + 50 * Int(tris)
        check(tris > 100 && data.count == expected,
              "binary STL valid: \(tris) triangles, \(data.count) bytes (expected \(expected))")
    } else { check(false, "STL file readable") }
}

// ---------- Offline synthesize → project → postProcess pipeline ----------
section("AIHardwareOrchestrator offline pipeline")
await MainActor.run {
    let spec = AIHardwareOrchestrator.synthesize(
        prompt: "esp32 pocket communicator with lora radio, oled display, battery, usb charging and temp sensor")
    check(!spec.components.isEmpty, "synthesize produced \(spec.components.count) components")
    check(spec.components.contains { $0.category == "Display" }, "display detected")
    check(spec.components.contains { $0.category == "Radio" }, "radio detected")
    check(spec.components.contains { $0.category == "Battery" }, "battery detected")
    let proj = AIHardwareOrchestrator.project(from: spec)
    check(proj.components.count == spec.components.count, "project() maps all components")
    check(proj.components.allSatisfy { !$0.partNumber.isEmpty }, "every part has MPN/marking")
    let routed = AIHardwareOrchestrator.postProcess(proj)
    check(!routed.routedTraces.isEmpty, "postProcess routed \(routed.routedTraces.count) traces")
    check(routed.nets.allSatisfy { !$0.routePoints.isEmpty } ||
          routed.nets.filter { $0.nodes.count >= 2 }.allSatisfy { !$0.routePoints.isEmpty },
          "all 2+ node nets have route points")
    let wave = AIHardwareOrchestrator.runSimulation(routed.spice)
    check(!wave.isEmpty && wave.volts.count > 10, "simulation waveform produced (\(wave.volts.count) pts)")
    let drc = DesignRuleEngine.check(routed)
    print("    DRC violations=\(drc.count) (errors=\(drc.filter { $0.severity == .error }.count))")
    let score = DesignScorer.evaluate(routed)
    print("    DesignScorer: \(score.score)/100 (\(score.grade))")
    check(score.score >= 0, "scorer runs on generated project")
}

// ---------- HardwareAgent verify loop ----------
section("HardwareAgent (MainActor)")
do {
    let result = HardwareAgent.run(baseProject(), maxIterations: 2)
    print("    passed=\(result.passed) actions=\(result.actions.count) spice ripple=\(String(format: "%.2f", result.spice.ripplePct))%")
    check(!result.waveform.isEmpty, "agent produced waveform")
    check(result.spice.inrushPeakMA >= 0, "spice report sane")
}

// ---------- Exactness pass (snapAndClamp / MPN / impedance widths) ----------
section("AIHardwareOrchestrator exactness pass")
do {
    var p = baseProject()
    // Off-grid position, stranded near-edge part, generic MPN.
    p.components[1].xMm = 30.37; p.components[1].yMm = 24.83
    p.components[5].partNumber = "generic capacitor"
    p.components.append(bom("C9", "100nF capacitor 0402", .passive, 59.5, 39.5, 1.0, 0.5))
    AIHardwareOrchestrator.snapAndClamp(&p)
    let onGrid = p.components.allSatisfy { c in
        abs(c.xMm * 2 - (c.xMm * 2).rounded()) < 0.001 &&
        abs(c.yMm * 2 - (c.yMm * 2).rounded()) < 0.001
    }
    check(onGrid, "all component centers snapped to 0.5mm grid")
    // Board 60x80 → hx=30, hy=40; keepout margin 2mm; C9 w=1,h=0.5 → mx=26.25? ew=1 → mx=30-2-0.5=27.5
    let c9 = p.components.first { $0.reference == "C9" }!
    check(abs(c9.xMm - 30) <= 27.5 + 0.001, "stranded part clamped inside keepout (x=\(c9.xMm))")
    check(p.enclosure.widthMm >= p.pcbWidthMm + 4, "enclosure clears board +4mm")

    AIHardwareOrchestrator.resolvePartNumbers(&p)
    check(!p.components[5].partNumber.contains(" ") && !p.components[5].partNumber.isEmpty,
          "generic MPN resolved to real part: \(p.components[5].partNumber)")
    check(p.components[5].partNumber.hasPrefix("RC") || p.components[5].partNumber.hasPrefix("GRM") ||
          p.components[5].partNumber.hasPrefix("CL"),
          "passive resolves to real vendor code")
    // Datasheet MPNs are never overwritten.
    check(p.components[1].partNumber == "TST-U1", "real MPN untouched")

    var q = baseProject()
    AIHardwareOrchestrator.assignImpedanceWidths(&q)
    let usbW = q.nets.first { $0.name == "USB_D+" }!.traceWidthMm
    let gpioW = q.nets.first { $0.name == "GPIO" }!.traceWidthMm
    check(usbW != 0.25 && usbW >= 0.15 && usbW <= 1.0,
          "USB_D+ impedance-sized width \(usbW)mm")
    check(gpioW == 0.25, "non-HS net width untouched")

    // DRC: HS nets exempt from 0.3mm signal cap; others still warned.
    var r = baseProject()
    r.nets[3].traceWidthMm = 0.5  // USB_D+ high-speed
    r.nets[2].traceWidthMm = 0.5  // GPIO low-speed
    let v = DesignRuleEngine.check(r)
    check(!v.contains { $0.message.contains("USB_D+") && $0.message.contains("0.3") },
          "impedance-driven HS width exempt from warning")
    check(v.contains { $0.message.contains("GPIO") && $0.message.contains("0.3") },
          "non-HS signal >0.3mm still warns")

    // autoFix clamps sub-fab-minimum signals but preserves HS widths.
    var s = baseProject()
    s.nets[2].traceWidthMm = 0.05
    s.nets[3].traceWidthMm = 0.8   // HS net
    let (fx, _) = DesignRuleEngine.autoFix(s)
    check(fx.nets[2].traceWidthMm == 0.15, "autoFix clamps GPIO to 0.15mm fab min")
    check(fx.nets[3].traceWidthMm == 0.8, "autoFix preserves HS impedance width")
}

// ---------- DesignVerification (unified report) ----------
section("DesignVerification.verify")
do {
    let r = DesignVerification.verify(baseProject())
    print("    report: \(r.grade) \(r.score)/100 passed=\(r.passed) issues=\(r.issues.count)")
    check(r.score >= 0 && r.score <= 100, "score in range")
    check(r.drcErrors >= 0 && r.traceNetCoverage >= 0 && r.traceNetCoverage <= 1,
          "domain counts sane")
    check(!DesignVerification.summary(r).isEmpty, "summary renders")
    // A project with a DRC error must fail the report.
    var bad = baseProject()
    bad.layerCount = 3
    check(!DesignVerification.verify(bad).passed, "bad layer count fails report")
    // Off-grid component is caught by exactness domain.
    var offGrid = baseProject()
    offGrid.components[1].xMm = 30.37
    check(DesignVerification.verify(offGrid).gridViolations >= 1,
          "off-grid placement flagged")
}

// ---------- Schema versioning ----------
section("HardwareProject schema version")
do {
    // Old archive without schemaVersion must decode as v1.
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(baseProject())) as! [String: Any]
    json.removeValue(forKey: "schemaVersion")
    let data = try JSONSerialization.data(withJSONObject: json)
    let old = try JSONDecoder().decode(HardwareProject.self, from: data)
    check(old.schemaVersion == 1, "pre-version archive migrates to v1")
    check(old.components.count == baseProject().components.count, "migration preserves data")
    // New archives carry the version.
    let back = try JSONDecoder().decode(HardwareProject.self,
        from: JSONEncoder().encode(baseProject()))
    check(back.schemaVersion == 1, "current archive stamped v1")
}

// ---------- Rotation (BOMItem.rotationDeg) ----------
section("Rotation model + export + diff + DRC")
do {
    // Round-trip + legacy decode (archive without rotationDeg → 0).
    var p = baseProject()
    p.components[1].rotationDeg = 90
    let back = try JSONDecoder().decode(HardwareProject.self,
        from: JSONEncoder().encode(p))
    check(back.components[1].rotationDeg == 90, "rotationDeg round-trips")
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
    var comps = json["components"] as! [[String: Any]]
    comps[1].removeValue(forKey: "rotationDeg")
    json["components"] = comps
    let legacy = try JSONDecoder().decode(HardwareProject.self,
        from: JSONSerialization.data(withJSONObject: json))
    check(legacy.components[1].rotationDeg == 0, "pre-rotation archive → 0°")

    // KiCad export carries rotation: `(at x y rot)` on the footprint line.
    let out = URL(fileURLWithPath: "/tmp/sstest_rot")
    try? FileManager.default.removeItem(at: out)
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    var rp = baseProject()
    rp.components[1].rotationDeg = 90
    let res = ManufacturingExporter.exportAll(project: rp, to: out)
    if let kf = res.written.first(where: { $0.hasSuffix(".kicad_pcb") }),
       let txt = try? String(contentsOf: out.appendingPathComponent(kf), encoding: .utf8) {
        check(txt.range(of: "at [0-9.\\-]+ [0-9.\\-]+ 90", options: .regularExpression) != nil,
              "kicad_pcb emits (at x y 90)")
    } else { check(false, "kicad_pcb readable for rotation check") }

    // Diff engine reports rotation as .rotated.
    var old = baseProject(), new = baseProject()
    new.components[1].rotationDeg = 90
    let d = HardwareDiffEngine.diff(old: old, new: new)
    check(d.items.contains { $0.kind == .rotated && $0.ref == "U1" },
          "diff flags U1 as rotated")

    // DRC sees rotated extents: w=3,h=20 part at center-origin cx=26.
    // Unrotated: x1=27.5 ≤ 28 keepout → passes. Rotated 90°: effective
    // width 20 → x1=36 > 28 → violates edge keepout.
    var drcP = baseProject()
    var edge = bom("W1", "Wide Regulator", .ic, 56, 40, 3, 20)
    edge.rotationDeg = 90
    drcP.components.append(edge)
    // Decoupling cap near W1 so the Layout proximity heuristic stays quiet
    // and the test isolates the rotation violation.
    drcP.components.append(bom("C9", "100nF capacitor 0402", .passive, 52, 36, 1, 0.5))
    let vRot = DesignRuleEngine.check(drcP)
    check(vRot.contains { $0.ref == "W1" && $0.message.contains("keepout") },
          "rotated wide part flagged near edge")
    var edge0 = edge; edge0.rotationDeg = 0
    var drcP0 = baseProject(); drcP0.components.append(edge0)
    drcP0.components.append(bom("C9", "100nF capacitor 0402", .passive, 52, 36, 1, 0.5))
    let vUnrot = DesignRuleEngine.check(drcP0)
    check(!vUnrot.contains { $0.ref == "W1" },
          "same part unrotated produces no violations")
    _ = old; _ = new
}

// ---------- Net-index mapping (routedTraceNetIndices) ----------
section("routedTraceNetIndices")
do {
    // Legacy archive without the field decodes to empty.
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(baseProject())) as! [String: Any]
    json.removeValue(forKey: "routedTraceNetIndices")
    let legacy = try JSONDecoder().decode(HardwareProject.self,
        from: JSONSerialization.data(withJSONObject: json))
    check(legacy.routedTraceNetIndices.isEmpty, "legacy → empty net indices")

    // postProcess populates parallel arrays.
    let routed = AIHardwareOrchestrator.postProcess(baseProject())
    if routed.routedTraces.isEmpty {
        check(true, "no traces to check (empty route set)")
    } else {
        check(routed.routedTraceNetIndices.count == routed.routedTraces.count,
              "net indices parallel to traces (\(routed.routedTraceNetIndices.count)/\(routed.routedTraces.count))")
        check(routed.routedTraceNetIndices.allSatisfy { $0 >= 0 && $0 < routed.nets.count },
              "net indices in range")
    }
}

// ---------- clampPartsToBoard rotation awareness ----------
section("clampPartsToBoard")
do {
    var p = baseProject()
    // Stranded rotated part near right edge.
    var c = bom("R9", "Rotated Strip", .passive, 59, 40, 2, 18)
    c.rotationDeg = 90   // effective 18 wide × 2 tall → needs |cx| ≤ 30-2-9 = 19
    p.components.append(c)
    AIHardwareOrchestrator.clampPartsToBoard(&p)
    let rc = p.components.first { $0.reference == "R9" }!
    check(abs(rc.xMm - 30) <= 19.001, "rotated extent clamped (x=\(rc.xMm))")
    // Connector exempt.
    var p2 = baseProject()
    p2.components[0].xMm = 59.9  // J1 connector
    AIHardwareOrchestrator.clampPartsToBoard(&p2)
    check(abs(p2.components[0].xMm - 59.9) < 0.001, "connector exempt from clamp")
}

// ---------- AI-core prompt end-to-end (offline synthesizer) ----------
section("AI-core prompt → exact design")
await MainActor.run {
    let spec = AIHardwareOrchestrator.synthesize(
        prompt: "design an ai core accelerator for edge neural inference")
    let proj = AIHardwareOrchestrator.project(from: spec)
    let routed = AIHardwareOrchestrator.postProcess(proj)
    print("    comps=\(routed.components.map(\.reference).joined(separator: ","))")
    print("    nets=\(routed.nets.map(\.name).joined(separator: ","))")
    // Every net node must resolve to a real component.
    let refs = Set(routed.components.map(\.reference))
    let dangling = routed.nets.flatMap(\.nodes).filter { !refs.contains($0) }
    check(dangling.isEmpty, "no net references missing components \(dangling)")
    // Power input connector always present.
    check(routed.components.contains { $0.kind == .connector }, "power connector present")
    check(routed.nets.allSatisfy { !$0.routePoints.isEmpty } ||
          routed.nets.filter { $0.nodes.count >= 2 }.allSatisfy { !$0.routePoints.isEmpty },
          "all routable nets have paths")
    let rep = DesignVerification.verify(routed)
    print("    report: \(rep.grade) \(rep.score)/100 passed=\(rep.passed) errs=\(rep.drcErrors)")
    for c in routed.components {
        let pn = c.partNumber.trimmingCharacters(in: .whitespaces)
        if pn.isEmpty || pn.contains(" ") {
            print("    GENERIC MPN: \(c.reference) '\(c.name)' → '\(c.partNumber)'")
        }
    }
    check(rep.drcErrors == 0, "AI-core design has zero DRC errors")
    check(rep.genericMPNs == 0, "all parts have real MPNs")
    check(rep.gridViolations == 0, "all parts on 0.5mm grid")
}

// ---------- Interface completeness: CC pulldowns + I2C pull-ups ----------
section("Interface completeness (CC pulldowns, I2C pull-ups)")
await MainActor.run {
    let spec = AIHardwareOrchestrator.synthesize(
        prompt: "design an ai core accelerator for edge neural inference")
    let routed = AIHardwareOrchestrator.postProcess(
        AIHardwareOrchestrator.project(from: spec))
    // USB-C CC pulldowns: mandatory 5.1k Rd on both CC lines.
    check(routed.nets.contains { $0.name == "CC1" && $0.nodes.contains("R3") },
          "CC1 net reaches R3 5.1k pulldown")
    check(routed.nets.contains { $0.name == "CC2" && $0.nodes.contains("R4") },
          "CC2 net reaches R4 5.1k pulldown")
    let r3 = routed.components.first { $0.reference == "R3" }
    check(r3 != nil && r3!.name.lowercased().contains("cc1") &&
          r3!.value.contains("5.1"), "R3 is a 5.1k CC1 pulldown")
    // Synthesized designs must not trip the new interface warnings.
    let warns = DesignRuleEngine.check(routed).filter {
        $0.message.contains("CC1") || $0.message.contains("CC2") ||
        $0.message.contains("pull-up")
    }
    check(warns.isEmpty, "no missing-pulldown warnings on synthesized design \(warns.map(\.message))")

    // I2C pull-ups: sensor prompt must produce 4.7k pull-up resistors.
    let spec2 = AIHardwareOrchestrator.synthesize(
        prompt: "temperature sensor board with i2c")
    let routed2 = AIHardwareOrchestrator.postProcess(
        AIHardwareOrchestrator.project(from: spec2))
    let i2cPullups = routed2.components.filter {
        $0.kind == .passive && $0.name.lowercased().contains("pull")
    }
    check(i2cPullups.count >= 2, "I2C design has ≥2 pull-up resistors (got \(i2cPullups.count))")

    // Negative: strip CC nets from a USB-C design → DRC must warn.
    var stripped = routed
    stripped.nets.removeAll { $0.name == "CC1" || $0.name == "CC2" }
    let ccWarn = DesignRuleEngine.check(stripped).contains {
        $0.category == "PowerTree" && $0.message.contains("CC")
    }
    check(ccWarn, "missing CC nets produce PowerTree warning")
}

// ---------- featureGaps: anti-hallucination conformance ----------
section("featureGaps (requested-feature conformance)")
await MainActor.run {
    // Synthesized AI-core design satisfies its own prompt.
    let spec = AIHardwareOrchestrator.synthesize(
        prompt: "design an ai core accelerator for edge neural inference")
    let proj = AIHardwareOrchestrator.project(from: spec)
    let gaps = AIHardwareOrchestrator.featureGaps(
        prompt: "design an ai core accelerator for edge neural inference",
        project: proj)
    check(gaps.isEmpty, "AI-core design covers its prompt (gaps=\(gaps))")

    // A LoRa+display design satisfies its prompt, then stripping the radio
    // must be flagged — proves the check tracks actual components.
    let loraSpec = AIHardwareOrchestrator.synthesize(
        prompt: "lora mesh sensor node with display")
    var loraProj = AIHardwareOrchestrator.project(from: loraSpec)
    let gLora = AIHardwareOrchestrator.featureGaps(
        prompt: "lora mesh sensor node with display", project: loraProj)
    check(!gLora.contains("lora radio") && !gLora.contains("display"),
          "LoRa+display design covers its prompt (gaps=\(gLora))")
    loraProj.components.removeAll {
        let n = $0.name.lowercased()
        return n.contains("sx126") || n.contains("lora") || n.contains("rfm95")
    }
    let g2 = AIHardwareOrchestrator.featureGaps(
        prompt: "lora mesh sensor node with display", project: loraProj)
    check(g2.contains("lora radio"), "missing LoRa flagged")

    // Prompt features absent from a minimal project are all flagged.
    let mini = baseProject()
    let g3 = AIHardwareOrchestrator.featureGaps(
        prompt: "camera drone with gps and audio", project: mini)
    check(g3.contains("camera") && g3.contains("gps") && g3.contains("audio"),
          "camera/gps/audio gaps detected \(g3)")

    // Unrelated prompts don't produce false gaps.
    let g4 = AIHardwareOrchestrator.featureGaps(
        prompt: "simple blinky led board", project: mini)
    check(g4.isEmpty, "no false gaps for unrelated prompt \(g4)")
}

// ---------- PinDatabase: datasheet pinouts ----------
section("PinDatabase")
do {
    let esp = PinDatabase.pinout(forName: "ESP32-S3-WROOM-1")!
    check(esp.pin(named: "3V3")?.cls == .power, "ESP32-S3 3V3 is power")
    check(esp.pin(named: "IO8")?.cls == .signal, "ESP32-S3 IO8 is signal")
    check(esp.pin(named: "GND")?.cls == .ground, "ESP32-S3 GND is ground")
    check(PinDatabase.pinout(forName: "BME280 Environmental Sensor")?
        .pin(named: "SDA")?.cls == .signal, "BME280 SDA exists")
    check(PinDatabase.pinout(forName: "AMS1117-3.3 Voltage Regulator")?
        .pin(named: "VOUT")?.cls == .power, "AMS1117 VOUT is power")
    check(PinDatabase.pinout(forName: "SSD1351 128x128 RGB OLED")?
        .pin(named: "RES") != nil, "SSD1351 RES pin exists")
    check(PinDatabase.pinout(forName: "SX1262 LoRa Transceiver")?
        .pin(named: "NSS") != nil, "SX1262 NSS pin exists")
    check(PinDatabase.pinout(forName: "TP4056 LiPo Charger + Protection")?
        .pin(named: "BAT")?.cls == .power, "TP4056 BAT is power")
    check(PinDatabase.pinout(forName: "USB-C Receptacle 16-pin")?
        .pin(named: "CC1") != nil, "USB-C CC1 pin exists")
    check(PinDatabase.pinout(forName: "10µF Decoupling Capacitor 0603")?
        .pin(named: "1") != nil, "passive pin 1 exists")
    check(PinDatabase.pinout(forName: "W25Q128JV Flash")?
        .pin(named: "CLK") != nil, "W25Q128 CLK pin exists")
    check(PinDatabase.pinout(forName: "Some Unknown Widget XYZ") == nil,
          "unknown part → nil pinout (unverified, not wrong)")
    // "#" suffix normalization: CS# must match CS.
    check(PartPinout.norm("CS#") == "cs", "CS# normalizes to cs")
}

// ---------- Synthesizer MCU variety: prompt → correct MCU + real pins ----------
section("Synthesizer MCU variety")
await MainActor.run {
    let cases: [(prompt: String, mcu: String)] = [
        ("esp32 classic dev board", "ESP32-WROOM-32E"),
        ("esp32-s3 ai camera gadget", "ESP32-S3-WROOM-1"),
        ("esp32-c3 wifi sensor node", "ESP32-C3-MINI-1U"),
        ("arduino uno weather logger", "ATMEGA328P-AU"),
        ("rp2350 microcontroller project", "RP2350"),
        ("rp2040 pico sensor board", "RP2040"),
        ("nrf52832 bluetooth beacon", "nRF52832-QFAA"),
        ("stm32 sensor board", "STM32F411CEU6"),
        ("esp8266 nodemcu weather sensor", "ESP-12F"),
    ]
    for (prompt, mcu) in cases {
        let spec = AIHardwareOrchestrator.synthesize(prompt: prompt)
        let proj = AIHardwareOrchestrator.postProcess(
            AIHardwareOrchestrator.project(from: spec))
        let u1 = proj.components.first { $0.reference == "U1" }
        check(u1?.name == mcu,
              "\"\(prompt)\" → MCU \(u1?.name ?? "none") (expected \(mcu))")
        guard let u1, let pinout = PinDatabase.pinout(forName: u1.name) else {
            check(false, "\(mcu): no pinout — cannot verify pins")
            continue
        }
        var phantom: [String] = []
        for net in proj.nets {
            if net.nodes.first == "U1", let fp = net.fromPin,
               pinout.pin(named: fp) == nil {
                phantom.append("\(net.name).from=\(fp)")
            }
            if net.nodes.count > 1, net.nodes[1] == "U1", let tp = net.toPin,
               pinout.pin(named: tp) == nil {
                phantom.append("\(net.name).to=\(tp)")
            }
        }
        check(phantom.isEmpty, "\(mcu) phantom U1 pins: \(phantom)")
    }
}

// ---------- Element intent + offline discovery ----------
section("Element intent + discovery")
do {
    // isElementPrompt: element requests vs board/device requests.
    check(AIHardwareOrchestrator.isElementPrompt("generate a temperature sensor"),
          "element prompt detected")
    check(AIHardwareOrchestrator.isElementPrompt("make me a gps module"),
          "gps module is element")
    check(!AIHardwareOrchestrator.isElementPrompt(
        "esp32 weather station with display and lora"),
          "device prompt not element (station+display)")
    check(!AIHardwareOrchestrator.isElementPrompt(
        "design a sensor board with i2c"),
          "board word vetoes element")
    check(!AIHardwareOrchestrator.isElementPrompt(
        "pocket mesh lora sensor node"),
          "node vetoes element")
    check(AIHardwareOrchestrator.isElementPrompt("add a 100nF capacitor"),
          "capacitor is element")

    // discover(): multi-term ranked search over the catalog.
    let esp = RealPartsCatalog.discover("esp32 camera")
    check(!esp.isEmpty, "discover esp32 camera → hits")
    check(esp.allSatisfy { $0.score >= 1 }, "all hits scored")
    // Higher score ranks first.
    check(esp.first!.score >= esp.last!.score, "ranked by score desc")
    // Determinism.
    check(RealPartsCatalog.discover("esp32 camera").map(\.part.mpn) ==
          esp.map(\.part.mpn), "discover deterministic")
    // Single term behaves like search.
    check(!RealPartsCatalog.discover("esp32").isEmpty, "discover esp32 hits")
    // No-match query → empty (caller prints no-result string).
    check(RealPartsCatalog.discover("zzzzqqq").isEmpty,
          "discover no-match → empty")
    // Empty/short terms filtered.
    check(RealPartsCatalog.discover("a").isEmpty,
          "single-char term filtered")
    // Custom parts participate and win ties.
    CustomPartsStore.shared.add(CustomPart(
        name: "test element", mpn: "TEST-EL-1", manufacturer: "TestCo",
        widthMM: 5, heightMM: 5, kind: "sensor",
        keys: ["test element", "testel"]))
    let customHits = RealPartsCatalog.discover("test element")
    check(customHits.first?.custom == true && customHits.first?.part.mpn == "TEST-EL-1",
          "custom part discovered first")
    CustomPartsStore.shared.remove(matching: "TEST-EL-1")
}

// ---------- ElectricalValidator: pin-level checks ----------
section("ElectricalValidator")
do {
    var p = baseProject()
    // Clean pinned design: GND net on real ground pins, 3V3 on power pins.
    var n1 = ElectricalNet(name: "GND", nodes: ["J1", "U2"], isPowerRail: true,
                           fromPin: "GND", toPin: "GND")
    var n2 = ElectricalNet(name: "VDD_3V3", nodes: ["U2", "U1"], isPowerRail: true,
                           fromPin: "OUT", toPin: "3V3")
    p.nets = [n1, n2]
    // Give parts recognizable names so pinouts resolve.
    p.components[0].name = "USB-C Receptacle"          // J1
    p.components[1].name = "ESP32-S3-WROOM-1"          // U1
    p.components[2].name = "TP4056 LiPo Charger"       // U2
    let clean = ElectricalValidator.validate(p)
    check(!clean.contains { $0.level == .error },
          "clean pinned design has no electrical errors \(clean.map(\.message))")

    // Power pin on a ground net → dead short error.
    var bad = p
    bad.nets = [ElectricalNet(name: "GND", nodes: ["U2", "U1"], isPowerRail: true,
                              fromPin: "OUT", toPin: "3V3")]
    let errs = ElectricalValidator.validate(bad).filter { $0.level == .error }
    check(errs.contains { $0.message.contains("short") || $0.message.contains("POWER") },
          "power pin on GND net flagged: \(errs.map(\.message))")

    // Phantom pin → error.
    var bad2 = p
    bad2.nets = [ElectricalNet(name: "I2C_SDA", nodes: ["U1", "U2"],
                               fromPin: "IO999", toPin: "SDA")]
    check(ElectricalValidator.validate(bad2).contains {
        $0.level == .error && $0.message.contains("no pin") },
          "phantom pin flagged")

    // Same pin on two different net names → short.
    var bad3 = p
    bad3.nets = [
        ElectricalNet(name: "I2C_SDA", nodes: ["U1", "U2"], fromPin: "IO8", toPin: "SDA"),
        ElectricalNet(name: "SPI_SCK", nodes: ["U1", "U2"], fromPin: "IO8", toPin: "SCK"),
    ]
    check(ElectricalValidator.validate(bad3).contains {
        $0.level == .error && $0.message.contains("different nets") },
          "pin on two nets flagged as short")

    // Same pin on same-named rail segments → OK (power rail pairs).
    var ok = p
    ok.nets = [
        ElectricalNet(name: "VDD_3V3", nodes: ["U2", "U1"], isPowerRail: true,
                      fromPin: "OUT", toPin: "3V3"),
        ElectricalNet(name: "VDD_3V3", nodes: ["U2", "J1"], isPowerRail: true,
                      fromPin: "OUT", toPin: "VBUS"),
    ]
    check(!ElectricalValidator.validate(ok).contains { $0.level == .error },
          "same rail name across segments is not a conflict")

    // Unpinned nets are skipped entirely (legacy projects stay green).
    var legacy = p
    legacy.nets = [ElectricalNet(name: "GND", nodes: ["U2", "U1"], isPowerRail: true)]
    check(!ElectricalValidator.validate(legacy).contains { $0.level == .error },
          "unpinned nets skipped")
}

// ---------- Synthesizer: pin-accurate netlist ----------
section("synthesizer pin accuracy")
await MainActor.run {
    let spec = AIHardwareOrchestrator.synthesize(
        prompt: "design an ai core accelerator for edge neural inference")
    let proj = AIHardwareOrchestrator.project(from: spec)
    // Every declared pin must exist in the part's datasheet pinout.
    var phantom = 0, unpinned = 0
    for net in proj.nets {
        for (idx, pin) in [net.fromPin, net.toPin].enumerated() {
            guard let pin else { unpinned += 1; continue }
            let ref = idx == 0 ? net.nodes[0] : (net.nodes.count > 1 ? net.nodes[1] : "")
            guard let comp = proj.components.first(where: { $0.reference == ref }) else { continue }
            if PinDatabase.pinout(forName: comp.name, mpn: comp.partNumber)?
                .pin(named: pin) == nil { phantom += 1 }
        }
    }
    check(phantom == 0, "all declared pins exist in datasheet pinouts (phantoms=\(phantom))")
    check(unpinned == 0, "every net endpoint is pin-specified (unpinned=\(unpinned))")
    // No pin may appear on two different net names.
    var pinNets: [String: Set<String>] = [:]
    for net in proj.nets {
        for (idx, pin) in [net.fromPin, net.toPin].enumerated() {
            guard let pin else { continue }
            let ref = idx == 0 ? net.nodes[0] : net.nodes[1]
            pinNets["\(ref).\(pin)", default: []].insert(net.name)
        }
    }
    let conflicts = pinNets.filter { $0.value.count > 1 }
    check(conflicts.isEmpty, "no pin on conflicting nets \(conflicts.keys)")
    // Real power tree: LDO present, GND nets exist, buses split.
    check(proj.components.contains { $0.name.contains("AMS1117") },
          "3.3V LDO present in power tree")
    check(proj.nets.contains { $0.name == "GND" }, "GND net present")
    let routed = AIHardwareOrchestrator.postProcess(proj)
    let rep = DesignVerification.verify(routed)
    check(rep.electricalErrors == 0,
          "synthesized design has zero electrical errors (got \(rep.electricalErrors))")
    print("    nets: \(proj.nets.map(\.name).joined(separator: ","))")
}

// ---------- AIHardwareSpec decode: pin/MPN fields ----------
section("spec decode")
do {
    // New fields parse.
    let json = """
    {"deviceName":"t","summary":"s",
     "board":{"widthMM":50,"heightMM":50,"thicknessMM":1.6,"layers":2,"solderMaskColorHex":"#0B5332"},
     "enclosure":{"widthMM":56,"heightMM":56,"depthMM":6,"cornerRadiusMM":4,"materialOpacity":0.32,"hasScreenCutout":false,"usbCPortBottom":true},
     "components":[{"id":"c1","designator":"U1","name":"ESP32-S3","category":"MCU",
       "partNumber":"ESP32-S3-WROOM-1-N16R8","manufacturer":"Espressif",
       "xMM":0,"yMM":0,"zMM":1.6,"widthMM":18,"lengthMM":25.5,"heightMM":3,
       "rotationDeg":90,"valueOhmsOrFarads":0}],
     "nets":[{"id":"n1","netName":"VDD_3V3","fromComponentID":"c1","toComponentID":"c1",
       "traceWidthMM":0.6,"isPowerRail":true,"fromPin":"3V3","toPin":"3V3"}],
     "simulationConfig":{"supplyVoltage":5,"loadResistanceOhms":50,"decouplingCapacitanceUF":10,"durationMS":5}}
    """
    let spec = try? JSONDecoder().decode(AIHardwareSpec.self, from: Data(json.utf8))
    check(spec?.components.first?.partNumber == "ESP32-S3-WROOM-1-N16R8",
          "spec partNumber parsed")
    check(spec?.components.first?.rotationDeg == 90, "spec rotationDeg parsed")
    check(spec?.nets.first?.fromPin == "3V3", "spec fromPin parsed")
    // Fields absent → nil (backward compatible with old LLM outputs).
    let old = """
    {"deviceName":"t","summary":"s",
     "board":{"widthMM":50,"heightMM":50,"thicknessMM":1.6,"layers":2,"solderMaskColorHex":"#0B5332"},
     "enclosure":{"widthMM":56,"heightMM":56,"depthMM":6,"cornerRadiusMM":4,"materialOpacity":0.32,"hasScreenCutout":false,"usbCPortBottom":true},
     "components":[{"id":"c1","designator":"U1","name":"X","category":"MCU",
       "xMM":0,"yMM":0,"zMM":1.6,"widthMM":10,"lengthMM":10,"heightMM":2,"valueOhmsOrFarads":0}],
     "nets":[{"id":"n1","netName":"GND","fromComponentID":"c1","toComponentID":"c1",
       "traceWidthMM":0.3,"isPowerRail":true}],
     "simulationConfig":{"supplyVoltage":5,"loadResistanceOhms":50,"decouplingCapacitanceUF":10,"durationMS":5}}
    """
    let oldSpec = try? JSONDecoder().decode(AIHardwareSpec.self, from: Data(old.utf8))
    check(oldSpec?.components.first?.partNumber == nil &&
          oldSpec?.nets.first?.fromPin == nil, "absent pin/MPN fields decode as nil")
    // LLM MPN flows into BOMItem when catalog can't resolve.
    await MainActor.run {
        let proj2 = AIHardwareOrchestrator.project(from: spec!)
        check(proj2.components.first?.partNumber == "ESP32-S3-WROOM-1-N16R8" ||
              proj2.components.first?.rotationDeg == 90,
              "LLM MPN/rotation reach project (pn=\(proj2.components.first?.partNumber ?? "?"))")
    }
}

// ---------- ElectricalRepair: auto-fix to zero errors ----------
section("ElectricalRepair")
do {
    var p = baseProject()
    p.components[1].name = "ESP32-S3-WROOM-1"     // U1
    p.components[2].name = "TP4056 LiPo Charger"  // U2
    // Deliberately broken pin declarations.
    p.nets = [
        // Phantom pin on U1 + power pin on a signal net.
        ElectricalNet(name: "I2C_SDA", nodes: ["U1", "U2"],
                      fromPin: "IO999", toPin: "SDA"),
        // Same physical pin claimed by two different nets.
        ElectricalNet(name: "SPI_SCK", nodes: ["U1", "U2"],
                      fromPin: "IO8", toPin: "SCK"),
        ElectricalNet(name: "SPI_MOSI", nodes: ["U1", "U2"],
                      fromPin: "IO8", toPin: "MOSI"),
        // Rail pin on signal net.
        ElectricalNet(name: "GPIO_BLINK", nodes: ["U1", "R1"],
                      fromPin: "3V3", toPin: "1"),
    ]
    let before = ElectricalValidator.validate(p).filter { $0.level == .error }.count
    check(before > 0, "broken pins produce errors before repair (\(before))")
    let fixes = ElectricalRepair.repair(&p)
    check(!fixes.isEmpty, "repair reports fixes: \(fixes)")
    let after = ElectricalValidator.validate(p).filter { $0.level == .error }
    check(after.isEmpty, "zero electrical errors after repair \(after.map(\.message))")
    // Repaired pins must still be real pins (no nil-ing when a valid one exists).
    let i2c = p.nets.first { $0.name == "I2C_SDA" }!
    check(i2c.fromPin != nil && i2c.fromPin != "IO999",
          "phantom pin replaced with real pin (\(i2c.fromPin ?? "nil"))")
    // Conflicting pin got reassigned on the second net.
    let sck = p.nets.first { $0.name == "SPI_SCK" }!.fromPin
    let mosi = p.nets.first { $0.name == "SPI_MOSI" }!.fromPin
    check(sck != mosi, "conflicting pins separated (SCK=\(sck ?? "?"), MOSI=\(mosi ?? "?"))")
    // postProcess runs repair automatically.
    var p2 = baseProject()
    p2.components[1].name = "ESP32-S3-WROOM-1"
    p2.components[2].name = "TP4056 LiPo Charger"
    p2.nets = [ElectricalNet(name: "BAD", nodes: ["U1", "U2"],
                             fromPin: "NOPE", toPin: "SDA")]
    let fixed = AIHardwareOrchestrator.postProcess(p2)
    check(ElectricalValidator.validate(fixed).filter { $0.level == .error }.isEmpty,
          "postProcess auto-repairs pin errors")
}

// ---------- Manufacturing exporters: CPL, JLCPCB BOM, DSN ----------
section("Fab exports (CPL, JLCPCB BOM, DSN)")
do {
    let p = baseProject()
    let cpl = ManufacturingExporter.cplCSV(p)
    check(cpl.hasPrefix("Designator,Mid X,Mid Y,Rotation,Layer"), "CPL header")
    check(cpl.contains("J1,") && cpl.contains(",top"), "CPL has top-layer row")
    // y flipped: J1 yMm=77.6 on 80mm board → CPL y = 2.4
    check(cpl.contains("30.0000,2.4000") || cpl.contains("30.0000,2.400"),
          "CPL y flipped to bottom-left origin")

    let bom = ManufacturingExporter.jlcpcbBOM(p)
    check(bom.hasPrefix("Designator,Comment,Footprint,LCSC Part #"), "JLCPCB BOM header")
    check(bom.contains("J1") && bom.contains("ESP32-S3"), "JLCPCB BOM rows")

    let html = ManufacturingExporter.bomHTML(p, lcsc: ["J1": 294]
    )
    check(html.contains("<!DOCTYPE html>") && !html.contains("http"),
          "HTML BOM is self-contained")
    check(html.contains("function filt()") && html.contains("onclick"),
          "HTML BOM has sortable/filter script")
    check(html.contains("<td>J1</td>") && html.contains("294"),
          "HTML BOM rows + LCSC")
    var evil = p
    evil.components[0].name = "Bad <script> & \"part\""
    check(ManufacturingExporter.bomHTML(evil).contains("&lt;script&gt;"),
          "HTML BOM escapes markup")

    let dsn = ManufacturingExporter.specctraDSN(p)
    check(dsn.contains("(pcb "), "DSN pcb scope")
    check(dsn.contains("(layer F.Cu") && dsn.contains("(layer B.Cu"), "DSN layers")
    check(dsn.contains("(boundary (rect pcb"), "DSN boundary")
    check(dsn.contains("(place J1 ") && dsn.contains("(place U1 "), "DSN placements")
    check(dsn.contains("(image "), "DSN library images")
    check(dsn.contains("(net \"CC1\"") || dsn.contains("(net CC1"), "DSN net present")
    check(dsn.contains("(class Default") && dsn.contains("(class Power"), "DSN classes")
    check(dsn.contains("(wiring)"), "DSN wiring scope")
    // Pin refs are bare REF-PIN tokens (freerouting drops quoted refs).
    // baseProject nets are unpinned, so pin a copy first.
    var pinned = p
    pinned.nets[0].fromPin = "VBUS"
    pinned.nets[0].toPin = "VCC"
    let dsnPinned = ManufacturingExporter.specctraDSN(pinned)
    check(dsnPinned.contains("J1-VBUS") && dsnPinned.contains("U2-VCC") &&
          !dsnPinned.contains("\"J1-VBUS\""),
          "DSN pin refs unquoted")
    // And the pin must appear in that component's library image.
    check(dsnPinned.contains("(pin PS_") , "DSN image pins emitted")

    // CSV escaping: commas/quotes in refs and LCSC fields must not break columns.
    var csvEvil = p
    csvEvil.components[0].reference = "J1,\"X\""
    let cplEvil = ManufacturingExporter.cplCSV(csvEvil)
    check(cplEvil.contains("\"J1,\"\"X\"\"\""), "CPL escapes commas/quotes in ref")
    let bomEvil = ManufacturingExporter.jlcpcbBOM(csvEvil, lcsc: ["J1,\"X\"": 123])
    check(bomEvil.contains("\"J1,\"\"X\"\"\",") && bomEvil.contains(",123,"),
          "JLCPCB BOM escapes ref + LCSC")
}

// ---------- Fab quote + pre-flight (JLCPCB model) ----------
section("Fab quote + pre-flight")
do {
    let p = baseProject()
    // Small 2-layer board, qty 5 → promo price $2.
    var small = p
    small.pcbWidthMm = 90; small.pcbHeightMm = 90; small.layerCount = 2
    let q = ManufacturingExporter.fabQuote(small, boards: 5, lcsc: [:])
    check(abs(q.pcbCost - 2.0) < 0.001, "2L promo quote $2 (got \(q.pcbCost))")
    check(q.assemblyCost > 0 && q.solderJoints > 0,
          "assembly + joints estimated (joints=\(q.solderJoints))")
    check(q.partsCost == nil, "no prices cached → parts unpriced")
    check(q.summary.contains("est."), "quote summary renders")
    check(ManufacturingExporter.quoteText(q).contains("ESTIMATED TOTAL") == false,
          "no total without parts pricing")

    // Larger 4-layer board → area-rate path above the $7.5 minimum.
    var big = p
    big.pcbWidthMm = 200; big.pcbHeightMm = 200; big.layerCount = 4
    let q2 = ManufacturingExporter.fabQuote(big, boards: 10)
    check(q2.pcbCost > 7.5, "4L 200×200 qty10 above minimum (got \(q2.pcbCost))")

    // Parts priced → grand total appears.
    JLCPartsClient.priceCache["J1"] = 3.5
    JLCPartsClient.priceCache["U1"] = 4.0
    let q3 = ManufacturingExporter.fabQuote(small, boards: 5)
    check(q3.partsCost != nil && q3.grandTotal != nil,
          "priced parts → grand total")
    JLCPartsClient.priceCache.removeAll()

    // Pre-flight: clean base project reports only expected classes.
    let issues = ManufacturingExporter.preflight(small)
    check(!issues.contains { $0.contains("Duplicate reference") },
          "no duplicate refs in base project")
    check(!issues.contains { $0.contains("beyond board outline") },
          "all parts inside outline")
    check(ManufacturingExporter.preflightText([]).contains("clean"),
          "empty preflight → clean text")
    check(ManufacturingExporter.preflightText(["a","b"]).contains("- a"),
          "preflight text lists issues")

    // Broken project: dupe ref, off-board part, dangling net.
    var bad = small
    bad.components.append(bad.components[0])           // dup ref
    bad.components[1].xMm = 500                        // off-board
    bad.nets.append(ElectricalNet(name: "LONELY", nodes: ["J1"]))
    let badIssues = ManufacturingExporter.preflight(bad)
    check(badIssues.contains { $0.contains("Duplicate reference") },
          "dupe ref flagged")
    check(badIssues.contains { $0.contains("beyond board outline") },
          "off-board part flagged")
    check(badIssues.contains { $0.contains("fewer than 2 nodes") },
          "dangling net flagged")
    check(badIssues.contains { $0.contains("DRC error") },
          "DRC errors surfaced in pre-flight")

    // Missing MPN flagged.
    var noMPN = small
    noMPN.components[0].partNumber = "generic widget"
    check(ManufacturingExporter.preflight(noMPN).contains {
        $0.contains("no real MPN") }, "generic MPN flagged")
}

// ---------- FreeroutingBridge SES parsing ----------
section("FreeroutingBridge SES import")
do {
    // Real freerouting v2 SES shape: (net NAME (wire (path LAYER WIDTH x y …)))
    // nested under (network_out …); path carries a width token in µm.
    let ses = """
    (session "test" (base_design "board.dsn")
      (network_out
        (net "VBUS"
          (wire (path F.Cu 500 1000 2000 3000 4000 5000 6000))
          (wire (path F.Cu 500 0 0 100 100)))
        (net 3V3
          (wire (path B.Cu 500 1000 9000 3000 9000)))
        (net "UNUSED"
          (wire (path F.Cu 500 0 0 10 10)))
      )
    )
    """
    let nets = FreeroutingBridge.netBlocks(in: ses)
    check(nets.count == 3, "netBlocks finds 3 nets (got \(nets.count))")
    check(FreeroutingBridge.netName(in: nets[0]) == "VBUS", "netName quoted")
    check(FreeroutingBridge.netName(in: nets[1]) == "3V3", "netName bare")
    let wires = FreeroutingBridge.wireBlocks(in: nets[0])
    check(wires.count == 2, "wireBlocks inside net (got \(wires.count))")
    let coords = FreeroutingBridge.pathCoords(in: wires[0])
    check(coords?.count == 6, "pathCoords parses 3 points (got \(coords?.count ?? -1))")

    // importSES: coords µm y-up → mm y-down, net indices resolved.
    let p = baseProject()
    let imp = FreeroutingBridge.importSES(ses, into: p)
    let traces = imp.traces, widths = imp.widths, idx = imp.netIdx
    // VBUS (2 wires) + 3V3 match nets; UNUSED has no matching net → skipped.
    check(traces.count == 3, "importSES imports 3 matching wires (got \(traces.count))")
    check(idx.allSatisfy { $0 >= 0 && $0 < p.nets.count },
          "trace/net indices valid")
    check(!widths.isEmpty, "widths populated")
    // bestWire keeps the longest VBUS path (6 coords beats 4).
    check(imp.bestWire["VBUS"]?.count == 6, "bestWire keeps longest path per net")
    // First wire: (1000,2000)µm → (1.0, H-2.0)mm on an 80mm board.
    check(abs(traces[0][0] - 1.0) < 0.001 && abs(traces[0][1] - 78.0) < 0.001,
          "µm→mm + y-flip correct (got \(traces[0][0]),\(traces[0][1]))")
}

// ---------- FeatureAugmenter ----------
section("FeatureAugmenter")
do {
    // Design lacks lora/gps/camera/sensor — prompt demands them.
    var p = baseProject()
    let prompt = "esp32 board with lora radio, gps, camera and temp sensor"
    let preGaps = AIHardwareOrchestrator.featureGaps(prompt: prompt, project: p)
    check(preGaps.contains("lora radio") && preGaps.contains("gps") &&
          preGaps.contains("camera"), "gaps detected pre-augment: \(preGaps)")
    let added = FeatureAugmenter.augment(&p, prompt: prompt)
    check(added.contains("lora radio"), "lora added")
    check(added.contains("gps"), "gps added")
    check(added.contains("camera"), "camera added")
    check(added.contains("environmental sensor"), "sensor added")
    check(p.components.contains { $0.name.contains("SX1262") }, "SX1262 present")
    check(p.components.contains { $0.name.contains("Neo-6M") }, "Neo-6M present")
    check(p.components.contains { $0.name.contains("OV2640") }, "OV2640 present")
    check(p.components.contains { $0.name.contains("BME280") }, "BME280 present")
    // I2C pull-ups auto-added for the new sensors.
    check(p.components.contains {
        $0.name.lowercased().contains("pull-up")
    }, "I2C pull-ups added")
    // Post-processed result must be electrically clean.
    let q = AIHardwareOrchestrator.postProcess(p, skipDRC: true)
    let errs = ElectricalValidator.validate(q).filter { $0.level == .error }
    check(errs.isEmpty, "augmented design has zero electrical errors \(errs.map(\.message))")
    let postGaps = AIHardwareOrchestrator.featureGaps(prompt: prompt, project: q)
    check(postGaps.isEmpty, "no feature gaps remain after augment+postProcess \(postGaps)")
    // New parts got real routes.
    check(q.routedTraces.count > p.routedTraces.count, "new nets routed")

    // WiFi gap on a non-wireless MCU → ESP32-S3 swap.
    var p2 = baseProject()
    if let i = p2.components.firstIndex(where: { $0.reference == "U1" }) {
        p2.components[i].name = "STM32F411CEU6 MCU"
        p2.components[i].partNumber = "STM32F411CEU6"
    }
    let added2 = FeatureAugmenter.augment(&p2, prompt: "wifi weather station")
    check(added2.contains("wifi"), "wifi gap auto-fixed via MCU swap")
    check(p2.components.contains { $0.name.contains("ESP32-S3") }, "MCU swapped to ESP32-S3")
    let q2 = AIHardwareOrchestrator.postProcess(p2, skipDRC: true)
    check(AIHardwareOrchestrator.featureGaps(prompt: "wifi weather station",
                                           project: q2).isEmpty,
          "wifi gap closed after swap+repair")
    check(ElectricalValidator.validate(q2).filter { $0.level == .error }.isEmpty,
          "swapped MCU design electrically clean")

    // Prompt already satisfied → no-op.
    var p3 = baseProject()
    let before = p3.components.count
    _ = FeatureAugmenter.augment(&p3, prompt: "simple led blinky board")
    check(p3.components.count == before, "no-op when no gaps")
}

// ---------- Rail-voltage consistency + ESD ----------
section("Rail-voltage + ESD checks")
do {
    // 3V3 pin deliberately on the 5V rail → warning.
    var p = baseProject()
    p.nets.append(ElectricalNet(name: "VBUS_5V", nodes: ["U1", "U2"],
                                routePoints: [], traceWidthMm: 0.4,
                                isPowerRail: true, fromPin: "3V3", toPin: "VCC"))
    let issues = ElectricalValidator.validate(p)
    check(issues.contains {
        $0.level == .warning && $0.message.contains("3.3V pin on a 5V rail")
    }, "3V3 pin on 5V rail flagged")
    // Same pin on matching rail → no warning.
    var p2 = baseProject()
    p2.nets.append(ElectricalNet(name: "VDD_3V3", nodes: ["U1", "U2"],
                                 routePoints: [], traceWidthMm: 0.4,
                                 isPowerRail: true, fromPin: "3V3", toPin: "VCC"))
    check(!ElectricalValidator.validate(p2).contains {
        $0.message.contains("pin on a")
    }, "matching rail voltage → no warning")
    // voltageHint parsing
    check(ElectricalValidator.voltageHint("VDD_3V3") == 3.3, "3V3→3.3")
    check(ElectricalValidator.voltageHint("VBUS_5V") == 5, "5V→5")
    check(ElectricalValidator.voltageHint("VBAT_3V7") == 3.7, "3V7→3.7")
    check(ElectricalValidator.voltageHint("GND") == nil, "GND→nil")
    // USB without ESD → PowerTree warning; with ESD part → none.
    // (baseProject ships ESD1, so strip it for the negative case.)
    var pNoESD = baseProject()
    pNoESD.components.removeAll { $0.reference == "ESD1" }
    let usbWarn = DesignRuleEngine.check(pNoESD).contains {
        $0.category == "PowerTree" && $0.message.contains("ESD")
    }
    check(usbWarn, "USB-C without ESD protection warns")
    check(!DesignRuleEngine.check(baseProject()).contains {
        $0.category == "PowerTree" && $0.message.contains("ESD")
    }, "ESD part silences warning")
}

// ---------- Rail current budget (PartLimits) ----------
section("Rail current budget")
do {
    func railProject(_ extra: [BOMItem], _ extraNodes: [String]) -> HardwareProject {
        var p = baseProject()
        p.components.append(contentsOf: extra)
        if let i = p.nets.firstIndex(where: { $0.name == "3V3" }) {
            p.nets[i].nodes.append(contentsOf: extraNodes)
        }
        return p
    }
    // AMS1117 (800mA) feeding ESP32-S3 (400) + DRV8833 (300) + DC motor (800)
    // → ~1500mA vs 640mA threshold → warn.
    let overloaded = railProject(
        [bom("U9", "AMS1117-3.3 LDO", .ic, 40, 40, 3, 3),
         bom("U10", "DRV8833 Motor Driver", .ic, 42, 42, 4, 4),
         bom("M1", "DC Motor 6V", .ic, 44, 44, 10, 10)],
        ["U9", "U10", "M1"])
    check(DesignRuleEngine.check(overloaded).contains {
        $0.category == "PowerTree" && $0.message.contains("estimated load")
    }, "overloaded rail flagged")
    // Light load: ESP32-S3 (400mA) alone vs TP4056's 1000mA rating → fine.
    let light = baseProject()
    check(!DesignRuleEngine.check(light).contains {
        $0.category == "PowerTree" && $0.message.contains("estimated load")
    }, "light rail within budget")
    check(PartLimits.supplyRatingMA(for: "AMS1117-3.3 LDO") == 800, "AMS1117 rating")
    check(PartLimits.estimatedDrawMA(for: "ESP32-S3-WROOM-1") == 400, "ESP32-S3 draw")
    check(PartLimits.estimatedDrawMA(for: "100nF capacitor") == nil, "passive skipped")
}

// ---------- New feature domains (ethernet/motor/sd) ----------
section("FeatureAugmenter round 2")
do {
    var p = baseProject()
    let prompt = "esp32 weather station with ethernet, motor and sd card"
    let added = FeatureAugmenter.augment(&p, prompt: prompt)
    check(added.contains("ethernet"), "ethernet added")
    check(added.contains("motor/servo"), "motor added")
    check(added.contains("sd card"), "sd card added")
    check(p.components.contains { $0.name.contains("W5500") }, "W5500 present")
    check(p.components.contains { $0.name.contains("DRV8833") }, "DRV8833 present")
    check(p.components.contains { $0.name.contains("SD Card") }, "SD module present")
    let q = AIHardwareOrchestrator.postProcess(p, skipDRC: true)
    check(ElectricalValidator.validate(q).filter { $0.level == .error }.isEmpty,
          "round-2 augmented design electrically clean")
    check(AIHardwareOrchestrator.featureGaps(prompt: prompt, project: q).isEmpty,
          "round-2 gaps all closed")
    // Servo prompt picks SG90, not the motor driver.
    var p2 = baseProject()
    _ = FeatureAugmenter.augment(&p2, prompt: "robot arm with servo")
    check(p2.components.contains { $0.name.contains("SG90") }, "servo → SG90")
    check(!p2.components.contains { $0.name.contains("DRV8833") }, "no motor driver for servo")
}

// ---------- Layout heuristics (decoupling distance, rail width) ----------
section("Layout heuristics")
do {
    var p = baseProject()
    // Bare IC far from every cap → proximity warn.
    p.components.append(bom("U9", "LD1117 Voltage Regulator", .ic, 50, 70, 5, 5))
    let prox = DesignRuleEngine.check(p).contains {
        $0.category == "Layout" && $0.message.contains("decoupling cap")
    }
    check(prox, "far decoupling cap flagged")
    // Cap next to U9 → warning clears for it.
    p.components.append(bom("C8", "100nF capacitor 0402", .passive, 51, 68, 1, 0.5))
    check(!DesignRuleEngine.check(p).contains {
        $0.category == "Layout" && $0.message.contains("U9")
    }, "nearby cap clears proximity warning")
    // Undersized power rail → warning.
    var p2 = baseProject()
    p2.nets.append(ElectricalNet(name: "VBUS_5V", nodes: ["J1", "U2"],
                                 routePoints: [], traceWidthMm: 0.2,
                                 isPowerRail: true))
    check(DesignRuleEngine.check(p2).contains {
        $0.category == "Layout" && $0.message.contains("VBUS_5V")
    }, "0.2mm power rail flagged")
    // Module-type parts are exempt from the proximity rule.
    var p3 = baseProject()
    check(!DesignRuleEngine.check(p3).contains {
        $0.category == "Layout" && $0.message.contains("U1")
    }, "module IC exempt from decoupling distance")
}

// ---------- PinDatabase expansion ----------
section("PinDatabase expansion")
do {
    check(PinDatabase.pinout(forName: "DHT22 Temperature Sensor")?
        .pin(named: "DATA") != nil, "DHT22 DATA pin (1-wire, not I2C)")
    check(PinDatabase.pinout(forName: "HC-SR04 Ultrasonic")?
        .pin(named: "TRIG") != nil, "HC-SR04 TRIG pin")
    check(PinDatabase.pinout(forName: "Neo-6M GPS Module")?
        .pin(named: "TX") != nil, "Neo-6M TX pin")
    check(PinDatabase.pinout(forName: "MCP73831 Charger")?
        .pin(named: "STAT") != nil, "MCP73831 STAT pin")
    check(PinDatabase.pinout(forName: "W5500 Ethernet")?
        .pin(named: "MOSI") != nil, "W5500 MOSI pin")
    check(PinDatabase.pinout(forName: "MPU9250 IMU")?
        .pin(named: "SDA") != nil, "MPU9250 beats generic 'imu' fallback")
    // Round-2 families
    check(PinDatabase.pinout(forName: "ESP8266 WiFi Module")?
        .pin(named: "GPIO0") != nil, "ESP8266 GPIO0")
    check(PinDatabase.pinout(forName: "NRF24L01 Radio")?
        .pin(named: "CSN") != nil, "NRF24L01 CSN")
    check(PinDatabase.pinout(forName: "HC-05 Bluetooth")?
        .pin(named: "TXD") != nil, "HC-05 TXD")
    check(PinDatabase.pinout(forName: "A4988 Stepper Driver")?
        .pin(named: "STEP") != nil, "A4988 STEP")
    check(PinDatabase.pinout(forName: "SG90 Servo")?
        .pin(named: "SIG") != nil, "SG90 SIG")
    check(PinDatabase.pinout(forName: "VL53L1X ToF")?
        .pin(named: "XSHUT") != nil, "VL53L1X beats generic 'vl53' fallback")
    check(PinDatabase.pinout(forName: "TCS34725 Color Sensor")?
        .pin(named: "SDA") != nil, "TCS34725 beats generic 'sensor' fallback")
    check(PinDatabase.pinout(forName: "5V Relay")?
        .pin(named: "COM") != nil, "relay COM")
    check(PinDatabase.pinout(forName: "LM2596 Buck Converter")?
        .pin(named: "FB") != nil, "LM2596 FB")
    check(PinDatabase.pinout(forName: "ADS1115 ADC")?
        .pin(named: "ALERT") != nil, "ADS1115 ALERT")
    check(PinDatabase.pinout(forName: "MCP3008 ADC")?
        .pin(named: "DOUT") != nil, "MCP3008 DOUT (SPI, not I2C)")
}

// ---------- JLCPartsClient parsing ----------
section("JLCPartsClient")
do {
    // decodeParts: wrapper key varies; first array value wins.
    let json = """
    {"resistors":[{"lcsc":835,"mfr":"YAGEO RC0603FR-0710KL","package":"0603","description":"10k Res 1% 0603","stock":120000,"price1":0.0008,"in_stock":true},{"lcsc":836,"mfr":"FOO","stock":0,"in_stock":false}]}
    """.data(using: .utf8)!
    let parts = JLCPartsClient.decodeParts(json)
    check(parts.count == 2, "decodeParts parses list (got \(parts.count))")
    check(parts[0].lcsc == 835 && parts[0].inStock == true, "fields decoded")
    check(parts[0].summary.contains("0603"), "summary includes package")
    // resistanceParam / capacitanceParam
    check(JLCPartsClient.resistanceParam("10kΩ Resistor 0603") == "resistance=10k",
          "resistance param (got \(JLCPartsClient.resistanceParam("10kΩ Resistor 0603")))")
    check(JLCPartsClient.capacitanceParam("10µF Decoupling Capacitor 0603") == "capacitance=10u",
          "capacitance param µ→u (got \(JLCPartsClient.capacitanceParam("10µF Decoupling Capacitor 0603")))")
    // Category guessing
    check(JLCPartsClient.Category.guess("ESP32-S3-WROOM-1") == .microcontrollers, "esp32 → MCU cat")
    check(JLCPartsClient.Category.guess("10kΩ Resistor 0603") == .resistors, "resistor cat")
    check(JLCPartsClient.Category.guess("USB-C Connector") == .usbC, "usb-c cat")
    check(JLCPartsClient.Category.guess("random thing") == nil, "unknown → nil")
    // jlcpcbBOM fills LCSC column when map provided
    var p = baseProject()
    let bom = ManufacturingExporter.jlcpcbBOM(p, lcsc: [p.components[0].reference: 12345])
    check(bom.contains("LCSC Part #"), "jlcpcb BOM header")
    check(bom.contains(",12345,"), "lcsc number in row")
    p.components.removeAll()
    _ = p
}

// ---------- NgspiceRunner ----------
section("NgspiceRunner")
do {
    let wrdata = """
    # time                   v(vcc)
    0.000000000000000e+00  5.000000000000000e+00
    1.000000000000000e-03  4.800000000000000e+00
    2.000000000000000e-03  4.200000000000000e+00
    """
    let w = NgspiceRunner.parseWrdata(wrdata, sampleCount: 3)!
    check(w.times.count == 3 && w.volts.count == 3, "wrdata parsed")
    check(abs(w.volts[0] - 5.0) < 0.001, "first voltage 5V")
    check(abs(w.volts[2] - 4.2) < 0.001, "decay to 4.2V")
    // Resample path
    let w2 = NgspiceRunner.parseWrdata(wrdata, sampleCount: 5)!
    check(w2.times.count == 5, "resampled to 5")
    // Garbage → nil
    check(NgspiceRunner.parseWrdata("no data here", sampleCount: 4) == nil,
          "bad wrdata → nil")
}

// ---------- KiCadDrcRunner ----------
section("KiCadDrcRunner")
do {
    // Realistic kicad-cli pcb drc --format json shape (KiCad 8/9).
    let json = """
    {
      "coordinate_units": "mm",
      "kicad_version": "8.0.0",
      "source": "test.kicad_pcb",
      "unconnected_items": [{"description": "a"}, {"description": "b"}],
      "violations": [
        {"description": "Clearance violation", "severity": "error",
         "type": "clearance", "items": []},
        {"description": "Track has unconnected items", "severity": "warning",
         "type": "unconnected_items", "items": []}
      ]
    }
    """
    let r = KiCadDrcRunner.parseReport(Data(json.utf8))!
    check(r.violations.count == 2, "drc violations parsed")
    check(r.errorCount == 1 && r.warningCount == 1, "severity counts")
    check(r.unconnectedCount == 2, "unconnected items counted")
    check(r.violations[0].type == "clearance", "violation type parsed")
    check(KiCadDrcRunner.parseReport(Data("not json".utf8)) == nil,
          "bad JSON → nil")
    check(KiCadDrcRunner.parseReport(Data("{}".utf8))?.violations.isEmpty == true,
          "empty report parses clean")
}

// ---------- MLX backend ----------
section("MLXBackend")
do {
    check(MLXBackend.chatCompletionsURL(port: 8080)?.absoluteString ==
          "http://127.0.0.1:8080/v1/chat/completions", "chat URL on default port")
    check(MLXBackend.chatCompletionsURL(port: 8083)?.absoluteString ==
          "http://127.0.0.1:8083/v1/chat/completions", "chat URL honors port")
    check(MLXBackend.portCandidates == Array(8080...8085), "port range 8080-8085")
    check(MLXBackend.locateBinary() != nil, "mlx_lm.server found on this machine")
    check(MLXBackend.binaryCandidates().contains("/opt/homebrew/bin/mlx_lm.server"),
          "binary candidates include homebrew path")
    // mlx:// parses as a URL but is not http(s) — it must go through
    // MLXBackend.ensureServer, never URLSession directly.
    check(URL(string: "mlx://")?.scheme == "mlx" &&
          URL(string: "mlx://")?.scheme != "http" &&
          URL(string: "mlx://")?.scheme != "https",
          "mlx:// is a non-http scheme — needs the MLX resolver")
}

// ---------- Silli training data ----------
section("SilliTrainingData")
do {
    let c1 = SilliTrainingData.corpus()
    let c2 = SilliTrainingData.corpus()
    check(c1 == c2, "corpus deterministic")
    check(c1.count > 1000, "corpus covers >1000 prompts (got \(c1.count))")
    check(Set(c1).count == c1.count, "corpus deduplicated")
    check(c1.allSatisfy { $0.contains("with") || $0.contains("based") },
          "corpus prompts are well-formed")
    // Export smoke test: 3 examples round-trip as chat JSONL.
    let tmp = FileManager.default.temporaryDirectory
        .appendingPathComponent("silli-train-test.jsonl")
    let n = try? await SilliTrainingData.exportJSONL(to: tmp, limit: 3)
    check(n == 3, "export wrote 3 examples")
    let text = (try? String(contentsOf: tmp, encoding: .utf8)) ?? ""
    let lines = text.split(separator: "\n")
    check(lines.count == 3, "JSONL has 3 lines")
    if let first = lines.first,
       let data = first.data(using: .utf8),
       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let msgs = obj["messages"] as? [[String: Any]] {
        check(msgs.count == 3, "each line has system+user+assistant")
        check((msgs[0]["role"] as? String) == "system" &&
              (msgs[2]["role"] as? String) == "assistant", "message roles ordered")
        // Assistant content must decode as a valid AIHardwareSpec.
        if let content = msgs[2]["content"] as? String,
           let specData = content.data(using: .utf8) {
            check((try? JSONDecoder().decode(AIHardwareSpec.self,
                                              from: specData)) != nil,
                  "assistant content is valid AIHardwareSpec JSON")
        } else { check(false, "assistant content missing") }
    } else { check(false, "JSONL line unparseable") }
    try? FileManager.default.removeItem(at: tmp)
}

// ---------- Summary ----------
print("\n========================================")
print("RESULT: \(pass) passed, \(fail) failed")
if !failures.isEmpty { print("FAILURES: \(failures.joined(separator: " | "))") }
exit(fail == 0 ? 0 : 1)
