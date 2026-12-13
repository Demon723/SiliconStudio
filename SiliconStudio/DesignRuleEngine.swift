import Foundation

// MARK: - Design Rule Check engine

struct DRCViolation: Identifiable {
    let id = UUID()
    enum Severity { case error, warning, info }
    var severity: Severity
    var category: String      // Placement | Electrical | Fab | PowerTree
    var message: String
    var ref: String?          // component reference or net name to highlight
}

/// JLCPCB standard-tier fabrication limits (1 oz copper, 2/4/6 layers).
/// Sources: jlcpcb.com/capabilities, Cimos/kicad-druid .kicad_dru rules,
/// ayberkozgur/jlcpcb-design-rules-stackups. Conservative subset — advanced
/// (3.5 mil) capabilities are not assumed.
enum FabProfile {
    static let name = "JLCPCB standard"
    static let minTraceMm = 0.127     // 5 mil track width / spacing
    static let minClearanceMm = 0.127
    static let minDrillMm = 0.3       // smallest drilled hole
    static let minViaDrillMm = 0.2     // via hole (4L+)
    static let minViaDiameterMm = 0.45
    static let minBoardDimensionMm = 10.0
    static let copperWeightOz = 1.0
}

/// Stateless checker that validates a HardwareProject against manufacturability
/// and placement rules. Same constraint set the synthesizer is held to.
enum DesignRuleEngine {

    static func check(_ p: HardwareProject) -> [DRCViolation] {
        var v: [DRCViolation] = []
        placement(&v, p)
        electrical(&v, p)
        fab(&v, p)
        powerTree(&v, p)
        layoutHeuristics(&v, p)
        return v.sorted { severityRank($0.severity) > severityRank($1.severity) }
    }

    private static func severityRank(_ s: DRCViolation.Severity) -> Int {
        switch s {
        case .error: return 2
        case .warning: return 1
        case .info: return 0
        }
    }

    // MARK: Placement

    private static func placement(_ v: inout [DRCViolation], _ p: HardwareProject) {
        // BOMItem xMm/yMm = component CENTER in top-left-origin board coords
        // (0…pcbW, 0…pcbH). Convert to center-origin board coords:
        func center(_ c: BOMItem) -> (x: Double, y: Double) {
            (c.xMm - p.pcbWidthMm / 2, c.yMm - p.pcbHeightMm / 2)
        }
        let hx = p.pcbWidthMm / 2, hy = p.pcbHeightMm / 2
        var topRects: [(ref: String, r: (x0: Double, x1: Double, y0: Double, y1: Double))] = []

        for c in p.components {
            let ctr = center(c)
            // Quarter-turns swap the footprint's X/Y extents.
            let swap = Int((c.rotationDeg / 90).rounded()) % 2 == 1
            let ew = swap ? c.heightMm : c.widthMm
            let eh = swap ? c.widthMm : c.heightMm
            let x0 = ctr.x - ew / 2, x1 = ctr.x + ew / 2
            let y0 = ctr.y - eh / 2, y1 = ctr.y + eh / 2

            // Edge margin: 2 mm keepout (edge connectors exempt — they sit on the edge).
            if c.kind != .connector {
                if x0 < -hx + 2 || x1 > hx - 2 || y0 < -hy + 2 || y1 > hy - 2 {
                    v.append(.init(severity: .error, category: "Placement",
                                   message: "\(c.reference) violates 2 mm board-edge keepout",
                                   ref: c.reference))
                }
            }
            // USB-C must sit at bottom edge center (y = -hy + 4).
            if c.kind == .connector && c.widthMm >= 6 {
                if abs(ctr.y - (-hy + 4)) > 2 || abs(ctr.x) > 2 {
                    v.append(.init(severity: .warning, category: "Placement",
                                   message: "\(c.reference) not at bottom-edge USB-C position",
                                   ref: c.reference))
                }
            }
            // Antenna keepout: MCU/radio should be in top RF zone (y > boardH*0.25).
            // PMICs/chargers are exempt — they legitimately sit near the bottom.
            let isPowerIC = c.name.localizedCaseInsensitiveContains("4056") ||
                            c.name.localizedCaseInsensitiveContains("regulator") ||
                            c.name.localizedCaseInsensitiveContains("charger") ||
                            c.name.localizedCaseInsensitiveContains("pmic")
            if c.kind == .ic && !isPowerIC && ctr.y < hy * 0.25 && c.zMm >= 0 {
                v.append(.init(severity: .info, category: "Placement",
                               message: "\(c.reference) outside top-edge RF keepout",
                               ref: c.reference))
            }
            // Overlap check on top-side parts (zMm > 0), 2 mm clearance.
            if c.zMm >= 0 {
                for o in topRects {
                    if x0 < o.r.x1 - 2 && x1 > o.r.x0 + 2 &&
                       y0 < o.r.y1 - 2 && y1 > o.r.y0 + 2 {
                        v.append(.init(severity: .error, category: "Placement",
                                       message: "\(c.reference) overlaps \(o.ref) (<2 mm clearance)",
                                       ref: c.reference))
                    }
                }
                topRects.append((c.reference, (x0, x1, y0, y1)))
            }
        }

        // Battery thermal zone: lower half of board.
        for c in p.components where c.kind == .battery {
            if center(c).y > 0 {
                v.append(.init(severity: .warning, category: "Placement",
                               message: "\(c.reference) sits above mid-board thermal zone",
                               ref: c.reference))
            }
        }
    }

    // MARK: Electrical

    private static func electrical(_ v: inout [DRCViolation], _ p: HardwareProject) {
        for net in p.nets {
            if net.routePoints.isEmpty {
                v.append(.init(severity: .error, category: "Electrical",
                               message: "\(net.name) has no routed path",
                               ref: net.name))
            }
            if net.isPowerRail && net.traceWidthMm < 0.5 {
                v.append(.init(severity: .error, category: "Electrical",
                               message: "Power net \(net.name) trace \(net.traceWidthMm)mm < 0.5mm min",
                               ref: net.name))
            }
            if !net.isPowerRail && net.traceWidthMm > 0.3 &&
               !SignalIntegrity.isHighSpeedNetName(net.name) {
                v.append(.init(severity: .warning, category: "Electrical",
                               message: "Signal net \(net.name) trace \(net.traceWidthMm)mm > 0.3mm",
                               ref: net.name))
            }
            if net.traceWidthMm < 0.15 {
                v.append(.init(severity: .error, category: "Fab",
                               message: "\(net.name) trace \(net.traceWidthMm)mm below fab minimum 0.15mm",
                               ref: net.name))
            }
        }
        if p.nets.isEmpty {
            v.append(.init(severity: .error, category: "Electrical",
                           message: "No nets defined", ref: nil))
        }
    }

    // MARK: Fab

    private static func fab(_ v: inout [DRCViolation], _ p: HardwareProject) {
        if p.pcbThicknessMm < 0.4 || p.pcbThicknessMm > 3.2 {
            v.append(.init(severity: .warning, category: "Fab",
                           message: "Board thickness \(p.pcbThicknessMm)mm outside standard 0.4–3.2mm",
                           ref: nil))
        }
        if p.layerCount != 2 && p.layerCount != 4 && p.layerCount != 6 {
            v.append(.init(severity: .error, category: "Fab",
                           message: "Layer count \(p.layerCount) unsupported (2/4/6 only)",
                           ref: nil))
        }
        if p.enclosure.widthMm < p.pcbWidthMm || p.enclosure.heightMm < p.pcbHeightMm {
            v.append(.init(severity: .error, category: "Fab",
                           message: "Enclosure smaller than PCB — parts won't fit",
                           ref: nil))
        }
        if p.enclosure.depthMm < p.pcbThicknessMm + 2 {
            v.append(.init(severity: .warning, category: "Fab",
                           message: "Enclosure depth \(p.enclosure.depthMm)mm too shallow for components",
                           ref: nil))
        }
        // Fab-house capability check (JLCPCB standard tier).
        if min(p.pcbWidthMm, p.pcbHeightMm) < FabProfile.minBoardDimensionMm {
            v.append(.init(severity: .warning, category: "Fab",
                           message: "Board \(Int(p.pcbWidthMm))×\(Int(p.pcbHeightMm))mm below \(Int(FabProfile.minBoardDimensionMm))mm min dimension (\(FabProfile.name))",
                           ref: nil))
        }
    }

    // MARK: Power tree completeness

    private static func powerTree(_ v: inout [DRCViolation], _ p: HardwareProject) {
        func has(_ k: ComponentKind) -> Bool { p.components.contains { $0.kind == k } }
        func hasRef(_ prefix: String) -> Bool {
            p.components.contains { $0.reference.hasPrefix(prefix) }
        }
        if !has(.connector) {
            v.append(.init(severity: .error, category: "PowerTree",
                           message: "No power input connector", ref: nil))
        }
        if !p.components.contains(where: { $0.kind == .ic && $0.name.localizedCaseInsensitiveContains("4056") ||
                                              $0.name.localizedCaseInsensitiveContains("regulator") ||
                                              $0.name.localizedCaseInsensitiveContains("PMIC") }) {
            // PMIC may be categorized .ic — check name loosely
            v.append(.init(severity: .warning, category: "PowerTree",
                           message: "No PMIC/charger IC identified", ref: nil))
        }
        if !has(.battery) {
            v.append(.init(severity: .info, category: "PowerTree",
                           message: "No battery — confirm mains-powered design", ref: nil))
        }
        if !has(.passive) {
            v.append(.init(severity: .warning, category: "PowerTree",
                           message: "No decoupling capacitors", ref: nil))
        } else {
            // ICs without ANY capacitive element on the BOM have no
            // decoupling — a real board needs ~100nF per rail per IC.
            let hasIC = p.components.contains { $0.kind == .ic || $0.kind == .radio }
            let hasCap = p.components.contains {
                $0.kind == .passive &&
                ($0.name.lowercased().contains("capacitor") ||
                 $0.name.lowercased().contains("decoupl") ||
                 $0.value.contains("100n") || $0.value.contains("0.1"))
            }
            if hasIC && !hasCap {
                v.append(.init(severity: .warning, category: "PowerTree",
                               message: "ICs present but no decoupling capacitors", ref: nil))
            }
        }
        _ = hasRef

        // Interface integrity: a USB-C receptacle without 5.1kΩ CC1/CC2
        // pulldowns will not enumerate; an I2C bus without pull-ups has
        // undefined logic levels. Both are real-world non-starters.
        let hasUSBC = p.components.contains {
            let n = $0.name.lowercased()
            return n.contains("usb-c") || n.contains("usb type-c") || n.contains("type-c")
        }
        if hasUSBC {
            for cc in ["CC1", "CC2"] where !p.nets.contains(where: {
                $0.name.localizedCaseInsensitiveContains(cc)
            }) {
                v.append(.init(severity: .warning, category: "PowerTree",
                               message: "USB-C present but no \(cc) net/pulldown", ref: nil))
            }
            // Exposed D+/D- lines without ESD protection — the classic
            // USB port killer (agni/better_erc style check).
            let hasESD = p.components.contains {
                let n = $0.name.lowercased()
                return n.contains("esd") || n.contains("tvs") ||
                       n.contains("usb emc") || n.contains("usb-lc") ||
                       n.contains("usb lc") || n.contains("prtr")
            }
            if !hasESD {
                v.append(.init(severity: .warning, category: "PowerTree",
                               message: "USB D+/D- exposed without ESD protection", ref: nil))
            }
        }
        let hasI2C = p.nets.contains {
            $0.name.localizedCaseInsensitiveContains("I2C")
        }
        if hasI2C {
            // Pull-up = passive ~4.7k whose ref sits on an I2C net.
            let i2cRefs = Set(p.nets.filter {
                $0.name.localizedCaseInsensitiveContains("I2C")
            }.flatMap(\.nodes))
            let hasPullup = p.components.contains {
                $0.kind == .passive && i2cRefs.contains($0.reference) &&
                ($0.value.contains("4.7") || $0.name.lowercased().contains("pull"))
            }
            if !hasPullup {
                v.append(.init(severity: .warning, category: "PowerTree",
                               message: "I2C bus has no pull-up resistors", ref: nil))
            }
        }

        // Current budget (agni/better_erc style): when a rail is fed by a
        // regulator/charger with a known datasheet rating, sum the typical
        // draws of the other parts on that net and warn past ~80% of rating.
        // Segment-split rails undercount — heuristic, warnings only.
        for net in p.nets where net.isPowerRail && net.nodes.count >= 2 {
            let members = net.nodes.compactMap { ref in
                p.components.first { $0.reference == ref }
            }
            guard let rating = members.compactMap({
                PartLimits.supplyRatingMA(for: $0.name)
            }).max() else { continue }
            let draw = members.filter {
                PartLimits.supplyRatingMA(for: $0.name) == nil
            }.compactMap { PartLimits.estimatedDrawMA(for: $0.name) }
                .reduce(0, +)
            if draw > Int(Double(rating) * 0.8) {
                v.append(.init(severity: .warning, category: "PowerTree",
                    message: "Rail \(net.name): ~\(draw)mA estimated load vs " +
                             "\(rating)mA supply rating",
                    ref: nil))
            }
        }
    }

    // MARK: - Layout heuristics (pcb-inspector / kicad-mcp-pro style)

    /// Engineering heuristics beyond geometric DRC: decoupling-cap
    /// proximity to ICs (PLR-001/DC-001 class) and power-rail trace width
    /// (HEUR-PWR-001 class). Warnings only — heuristics, not rule errors.
    private static func layoutHeuristics(_ v: inout [DRCViolation], _ p: HardwareProject) {
        // PLR-001: every IC/radio should have a decoupling capacitor within
        // ~6 mm. Module-style parts (WROOM/dongle/breakout) integrate their
        // own decoupling and are exempt.
        let decaps = p.components.filter {
            $0.kind == .passive &&
            ($0.name.lowercased().contains("capacitor") ||
             $0.name.lowercased().contains("decoupl"))
        }
        if !decaps.isEmpty {
            for ic in p.components where ic.kind == .ic || ic.kind == .radio {
                let n = ic.name.lowercased()
                guard !n.contains("module") && !n.contains("wroom") &&
                      !n.contains("dongle") && !n.contains("breakout") else { continue }
                let nearest = decaps.map {
                    hypot($0.xMm - ic.xMm, $0.yMm - ic.yMm)
                }.min() ?? .infinity
                if nearest > 6.0 {
                    v.append(.init(severity: .warning, category: "Layout",
                        message: "\(ic.reference) nearest decoupling cap is \(Int(nearest))mm away (>6mm)",
                        ref: ic.reference))
                }
            }
        }
        // HEUR-PWR-001: main power rails (VBUS/VDD/VBAT — not GND returns)
        // below 0.4 mm are undersized for their current.
        for net in p.nets where net.isPowerRail && net.nodes.count >= 2 {
            let n = net.name.uppercased()
            guard !n.contains("GND"),
                  n.contains("VBUS") || n.contains("VDD") || n.contains("VBAT") ||
                  n.contains("5V") || n.contains("3V3") || n.contains("VIN") else { continue }
            if net.traceWidthMm < 0.4 {
                v.append(.init(severity: .warning, category: "Layout",
                    message: "Power rail \(net.name) routed at \(net.traceWidthMm)mm (<0.4mm)",
                    ref: nil))
            }
        }
    }

    // MARK: - Auto-fix (natural-language "fix my DRC" path)

    /// Attempts safe mechanical fixes for violations. Returns the modified
    /// project plus human-readable descriptions of what was changed.
    /// Caller must re-run postProcess() afterwards to re-route changed nets.
    static func autoFix(_ p: HardwareProject) -> (project: HardwareProject, fixes: [String]) {
        var project = p
        var fixes: [String] = []
        let hx = project.pcbWidthMm / 2, hy = project.pcbHeightMm / 2

        func center(_ c: BOMItem) -> (x: Double, y: Double) {
            (c.xMm - project.pcbWidthMm / 2, c.yMm - project.pcbHeightMm / 2)
        }

        // Fix 1: widen undersized power traces to 0.5 mm.
        for i in project.nets.indices where project.nets[i].isPowerRail &&
                                          project.nets[i].traceWidthMm < 0.5 {
            let old = project.nets[i].traceWidthMm
            project.nets[i].traceWidthMm = 0.5
            fixes.append("Widened power net \(project.nets[i].name) \(String(format: "%.2f", old))→0.50 mm")
        }

        // Fix 1b: clamp trace widths into the fabricable band. High-speed
        // nets keep their impedance-solved width (exempt from the 0.3mm cap).
        for i in project.nets.indices {
            let n = project.nets[i]
            if n.isPowerRail { continue }
            if n.traceWidthMm < 0.15 {
                project.nets[i].traceWidthMm = 0.15
                fixes.append("Widened \(n.name) to fab minimum 0.15 mm")
            } else if n.traceWidthMm > 0.3 &&
                      !SignalIntegrity.isHighSpeedNetName(n.name) {
                project.nets[i].traceWidthMm = 0.3
                fixes.append("Narrowed \(n.name) to 0.30 mm signal max")
            }
        }

        // Fix 2: push edge-violating components back inside the 2 mm keepout.
        for i in project.components.indices where project.components[i].kind != .connector {
            let c = project.components[i]
            let ctr = center(c)
            let swap = Int((c.rotationDeg / 90).rounded()) % 2 == 1
            let ew = swap ? c.heightMm : c.widthMm
            let eh = swap ? c.widthMm : c.heightMm
            let x0 = ctr.x - ew / 2, x1 = ctr.x + ew / 2
            let y0 = ctr.y - eh / 2, y1 = ctr.y + eh / 2
            var nx = ctr.x, ny = ctr.y
            var moved = false
            if x0 < -hx + 2 { nx += (-hx + 2) - x0; moved = true }
            if x1 >  hx - 2 { nx -= x1 - (hx - 2); moved = true }
            if y0 < -hy + 2 { ny += (-hy + 2) - y0; moved = true }
            if y1 >  hy - 2 { ny -= y1 - (hy - 2); moved = true }
            if moved {
                project.components[i].xMm = nx + project.pcbWidthMm / 2
                project.components[i].yMm = ny + project.pcbHeightMm / 2
                fixes.append("Moved \(c.reference) inside board keepout")
            }
        }

        // Fix 3: separate overlapping top-side components by pushing the
        // later one +X until clear (bounded iterations).
        var topIdx = project.components.indices.filter {
            project.components[$0].zMm >= 0 && project.components[$0].kind != .connector
        }
        for _ in 0..<4 {
            var resolved = true
            for a in 0..<topIdx.count {
                for b in (a+1)..<topIdx.count {
                    let ia = topIdx[a], ib = topIdx[b]
                    let ca = center(project.components[ia])
                    let cb = center(project.components[ib])
                    let ra = project.components[ia], rb = project.components[ib]
                    let sa = Int((ra.rotationDeg / 90).rounded()) % 2 == 1
                    let sb = Int((rb.rotationDeg / 90).rounded()) % 2 == 1
                    let hax = (sa ? ra.heightMm : ra.widthMm) / 2
                    let hay = (sa ? ra.widthMm : ra.heightMm) / 2
                    let hbx = (sb ? rb.heightMm : rb.widthMm) / 2
                    let hby = (sb ? rb.widthMm : rb.heightMm) / 2
                    let ox = min(ca.x + hax, cb.x + hbx) - max(ca.x - hax, cb.x - hbx)
                    let oy = min(ca.y + hay, cb.y + hby) - max(ca.y - hay, cb.y - hby)
                    if ox > -2 && oy > -2 {   // overlap or <2mm clearance
                        resolved = false
                        // push ib right by the penetration + 2 mm
                        let push = max(ox, 0) + 2
                        project.components[ib].xMm += push
                        fixes.append("Shifted \(rb.reference) +\(String(format: "%.1f", push)) mm to clear \(ra.reference)")
                    }
                }
            }
            if resolved { break }
        }
        _ = topIdx

        // Fix 4: deepen too-shallow enclosure.
        let minDepth = project.pcbThicknessMm + 4
        if project.enclosure.depthMm < minDepth {
            project.enclosure.depthMm = minDepth
            fixes.append("Deepened enclosure to \(String(format: "%.1f", minDepth)) mm")
        }

        if !fixes.isEmpty { project.id = UUID() }   // force viewport rebuild
        return (project, fixes)
    }
}

// MARK: - Datasheet current limits
//
// Conservative typical ratings used by the rail-current budget check.
// Values are datasheet-typical maxima, not guaranteed — warnings only.
enum PartLimits {

    /// Max continuous output/charge current (mA) for regulators and
    /// chargers. nil = not a known supply part.
    static func supplyRatingMA(for name: String) -> Int? {
        let n = name.lowercased()
        if n.contains("ams1117") { return 800 }
        if n.contains("tp4056") || n.contains("tp4065") { return 1000 }
        if n.contains("mcp73831") { return 500 }
        if n.contains("ip5306") { return 2000 }
        if n.contains("lm2596") || n.contains("xl4015") || n.contains("mp1584") ||
           n.contains("mini-360") || n.contains("mini360") || n.contains("buck") { return 3000 }
        if n.contains("ap2112") || n.contains("me6211") || n.contains("xc6206") ||
           n.contains("ldo") || n.contains("regulator") { return 500 }
        return nil
    }

    /// Conservative typical active draw (mA) for loads. nil = unknown
    /// (passives, connectors, anything unrecognized is skipped).
    static func estimatedDrawMA(for name: String) -> Int? {
        let n = name.lowercased()
        if n.contains("esp32-s3") || n.contains("esp32") { return 400 }
        if n.contains("esp8266") { return 300 }
        if n.contains("nrf52") || n.contains("nrf52840") { return 100 }
        if n.contains("stm32") { return 100 }
        if n.contains("sim800") || n.contains("sim7600") { return 1000 }
        if n.contains("sg90") { return 500 }
        if n.contains("drv8833") || n.contains("drv8835") { return 300 }
        if n.contains("a4988") || n.contains("drv8825") || n.contains("tmc2209") { return 300 }
        if n.contains("uln2003") { return 500 }
        if n.contains("motor") || n.contains("servo") { return 800 }
        if n.contains("w5500") || n.contains("enc28j60") { return 150 }
        if n.contains("ov2640") || n.contains("camera") { return 100 }
        if n.contains("max98357") || n.contains("pam8403") || n.contains("audio amp") { return 200 }
        if n.contains("speaker") { return 100 }
        if n.contains("sx1262") || n.contains("rfm95") || n.contains("nrf24") { return 120 }
        if n.contains("gps") { return 45 }
        if n.contains("sd card") || n.contains("microsd") { return 100 }
        if n.contains("ssd1306") || n.contains("oled") { return 25 }
        if n.contains("tft") || n.contains("ili9341") { return 100 }
        if n.contains("hc-05") || n.contains("hc-06") { return 50 }
        if n.contains("bme280") || n.contains("sensor") || n.contains("imu") ||
           n.contains("dht") || n.contains("hc-sr04") || n.contains("vl53") ||
           n.contains("mpu") || n.contains("bno") { return 15 }
        if n.contains("pca9685") { return 100 }
        if n.contains("relay") { return 70 }
        if n.contains("led") { return 20 }
        if n.contains("mcp23017") || n.contains("pcf8574") { return 1 }
        return nil
    }
}
