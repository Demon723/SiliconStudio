import AppKit
import Foundation

// MARK: - Manufacturing file exporters

enum ManufacturingExporter {
    static let stamp = "SiliconStudio (com.siliconstudio.mac)"

    struct ExportResult {
        var written: [String] = []
        var errors: [String] = []
    }

    /// Writes .kicad_pcb, .gtl, .cir, .bom.csv, .cpl.csv, .jlcpcb-bom.csv,
    /// .dsn and the enclosure .stl into `directory`.
    /// `lcsc` maps designator → LCSC part number (from JLCPartsClient).
    static func exportAll(project: HardwareProject, to directory: URL,
                          lcsc: [String: Int] = [:]) -> ExportResult {
        var result = ExportResult()
        let base = directory.appendingPathComponent(sanitized(project.name)).path

        write("\(base).kicad_pcb", kicadPCB(project), to: &result)
        write("\(base).gtl", gerberTopCopper(project), to: &result)
        write("\(base).cir", spiceNetlist(project), to: &result)
        write("\(base).bom.csv", bomCSV(project), to: &result)
        write("\(base).cpl.csv", cplCSV(project), to: &result)
        write("\(base).jlcpcb-bom.csv", jlcpcbBOM(project, lcsc: lcsc), to: &result)
        write("\(base).dsn", specctraDSN(project), to: &result)

        let stlURL = directory.appendingPathComponent("\(sanitized(project.name))-enclosure.stl")
        let rc = stlURL.path.withCString { path in
            ss_export_enclosure_stl(path,
                                    project.enclosure.widthMm,
                                    project.enclosure.heightMm,
                                    project.enclosure.depthMm,
                                    project.enclosure.wallMm,
                                    project.enclosure.bezelMm,
                                    8.4, 2.6) // USB-C cutout
        }
        if rc == 0 {
            result.written.append(stlURL.lastPathComponent)
        } else {
            result.errors.append("STL export failed")
        }
        return result
    }

    private static func write(_ path: String, _ contents: String, to result: inout ExportResult) {
        do {
            try contents.write(toFile: path, atomically: true, encoding: .utf8)
            result.written.append(URL(fileURLWithPath: path).lastPathComponent)
        } catch {
            result.errors.append("\(URL(fileURLWithPath: path).lastPathComponent): \(error.localizedDescription)")
        }
    }

    private static func sanitized(_ name: String) -> String {
        var out = ""
        var lastWasSep = true
        for scalar in name.lowercased().unicodeScalars {
            let isAlnum = CharacterSet.alphanumerics.contains(scalar)
            if isAlnum {
                out.unicodeScalars.append(scalar)
                lastWasSep = false
            } else if !lastWasSep {
                out.append("-")
                lastWasSep = true
            }
        }
        return String(out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))).prefix(60).description
    }

    // MARK: KiCad board file (S-expression)

    static func kicadPCB(_ p: HardwareProject) -> String {
        var s = """
        (kicad_pcb
        \t(version 20240108)
        \t(generator "siliconstudio")
        \t(generator_version "1.0")
        \t(general
        \t\t(thickness \(fmt(p.pcbThicknessMm)))
        \t\t(legacy_teardrops no))
        \t(paper "A4")
        \t(layers
        \t\t(0 "F.Cu" signal)
        \t\t(31 "B.Cu" signal)
        \t\t(36 "B.SilkS" user "B.Silkscreen")
        \t\t(37 "F.SilkS" user "F.Silkscreen")
        \t\t(38 "B.Mask" user)
        \t\t(39 "F.Mask" user)
        \t\t(44 "Edge.Cuts" user)
        \t\t(45 "Margin" user)
        \t\t(46 "B.CrtYd" user "B.Courtyard")
        \t\t(47 "F.CrtYd" user "F.Courtyard")
        \t\t(48 "B.Fab" user)
        \t\t(49 "F.Fab" user))
        \t(setup
        \t\t(pad_to_mask_clearance 0)
        \t\t(allow_soldermask_bridges_in_footprints no)
        \t\t(tenting front back))

        """
        s += "\t(net 0 \"\")\n"
        var netNo = 1
        for net in p.nets {
            s += "\t(net \(netNo) \"\(net.name)\")\n"
            netNo += 1
        }
        // Board outline on Edge.Cuts.
        s += """
        \t(gr_line
        \t\t(start 0 0) (end \(fmt(p.pcbWidthMm)) 0)
        \t\t(stroke (width 0.1) (type solid)) (layer "Edge.Cuts") (uuid "00000000-0000-0000-0000-000000000001"))
        \t(gr_line
        \t\t(start \(fmt(p.pcbWidthMm)) 0) (end \(fmt(p.pcbWidthMm)) \(fmt(p.pcbHeightMm)))
        \t\t(stroke (width 0.1) (type solid)) (layer "Edge.Cuts") (uuid "00000000-0000-0000-0000-000000000002"))
        \t(gr_line
        \t\t(start \(fmt(p.pcbWidthMm)) \(fmt(p.pcbHeightMm))) (end 0 \(fmt(p.pcbHeightMm)))
        \t\t(stroke (width 0.1) (type solid)) (layer "Edge.Cuts") (uuid "00000000-0000-0000-0000-000000000003"))
        \t(gr_line
        \t\t(start 0 \(fmt(p.pcbHeightMm))) (end 0 0)
        \t\t(stroke (width 0.1) (type solid)) (layer "Edge.Cuts") (uuid "00000000-0000-0000-0000-000000000004"))

        """
        for comp in p.components {
            let fpName = comp.kind == .ic ? "Package_SO" : comp.kind == .connector ? "Connector_USB" : "Resistor_SMD"
            s += """
            \t(footprint "\(fpName)" (layer "F.Cu")
            \t\t(at \(fmt(comp.xMm)) \(fmt(comp.yMm)) \(fmt(comp.rotationDeg)))
            \t\t(property "Reference" "\(comp.reference)" (at 0 -2 0) (layer "F.SilkS")
            \t\t\t(uuid "00000000-0000-0000-0000-0000000000\(String(format: "%02d", abs(comp.reference.hashValue) % 90 + 10))")
            \t\t\t(effects (font (size 1 1) (thickness 0.15))))
            \t\t(property "Value" "\(comp.value)" (at 0 2 0) (layer "F.Fab")
            \t\t\t(effects (font (size 1 1) (thickness 0.15))))
            \t\t(property "MPN" "\(comp.partNumber)" (at 0 3.5 0) (layer "F.Fab")
            \t\t\t(effects (font (size 1 1) (thickness 0.15))))
            \t\t(fp_line
            \t\t\t(start \(fmt(-comp.widthMm / 2)) \(fmt(-comp.heightMm / 2)))
            \t\t\t(end \(fmt(comp.widthMm / 2)) \(fmt(-comp.heightMm / 2)))
            \t\t\t(stroke (width 0.12) (type solid)) (layer "F.SilkS"))
            \t\t(pad "1" smd rect (at 0 0) (size \(fmt(comp.widthMm)) \(fmt(comp.heightMm)))
            \t\t\t(layers "F.Cu" "F.Paste" "F.Mask")
            \t\t\t(uuid "00000000-0000-0000-0000-0000000000\(String(format: "%02d", abs(comp.reference.hashValue) % 90 + 11))"))
            \t)

            """
        }
        // Routed traces as segments on F.Cu.
        for trace in p.routedTraces {
            guard trace.count >= 4 else { continue }
            for i in stride(from: 0, to: trace.count - 2, by: 2) {
                s += """
                \t(segment
                \t\t(start \(fmt(trace[i])) \(fmt(trace[i + 1])))
                \t\t(end \(fmt(trace[i + 2])) \(fmt(trace[i + 3])))
                \t\t(width 0.25) (layer "F.Cu") (net 1)
                \t\t(uuid "00000000-0000-0000-0000-0000000000\(String(format: "%02d", i))"))

                """
            }
        }
        s += ")\n"
        return "* \(stamp)\n" + s
    }

    // MARK: RS-274X Gerber top copper (.gtl)

    static func gerberTopCopper(_ p: HardwareProject) -> String {
        var s = """
        ; \(stamp)
        ; Top copper layer for \(p.name)
        G04 SiliconStudio top copper*
        %FSLAX46Y46*%
        %MOMM*%
        %LPD*%
        %ADD10C,0.6*%
        %ADD11C,1.0*%
        %ADD12C,0.3*%
        D10*

        """
        // Flashes at component pads.
        for comp in p.components {
            let dCode = comp.widthMm > 3 ? 11 : 10
            s += "X\(fmt(comp.xMm))Y\(fmt(-comp.yMm))D\(dCode)*\n"
        }
        // Routed trace segments as aperture draws.
        for trace in p.routedTraces {
            guard trace.count >= 4 else { continue }
            for i in stride(from: 0, to: trace.count - 2, by: 2) {
                s += "X\(fmt(trace[i]))Y\(fmt(-trace[i + 1]))D02*\n"
                s += "X\(fmt(trace[i + 2]))Y\(fmt(-trace[i + 3]))D01*\n"
                s += "X\(fmt(trace[i + 2]))Y\(fmt(-trace[i + 3]))D02*\n"
            }
        }
        // Board outline.
        s += """
        G36*
        X0Y0D02*
        X\(fmt(p.pcbWidthMm))Y0D01*
        X\(fmt(p.pcbWidthMm))Y\(fmt(-p.pcbHeightMm))D01*
        X0Y\(fmt(-p.pcbHeightMm))D01*
        X0Y0D01*
        G37*
        M02*
        """
        return s
    }

    // MARK: SPICE netlist (.cir)

    static func spiceNetlist(_ p: HardwareProject) -> String {
        let sp = p.spice
        let s = """
        * \(stamp)
        * \(p.name) — power rail transient
        V1 VCC 0 DC \(fmt(sp.supplyVoltage))
        R1 VCC 0 \(fmt(sp.loadResistanceOhm))
        C1 VCC 0 \(fmt(sp.decouplingCapacitanceUF))U
        .tran \(String(format: "%.6g", sp.simSeconds / 240)) \(fmt(sp.simSeconds)) 0 10u
        .end
        """
        return s
    }

    // MARK: - Centroid pick-and-place (.cpl.csv)

    /// JLCPCB/centroid CPL: Designator, Mid X, Mid Y, Rotation, Layer.
    /// Coordinates converted to bottom-left origin, mm (y flipped).
    static func cplCSV(_ p: HardwareProject) -> String {
        var s = "Designator,Mid X,Mid Y,Rotation,Layer\n"
        for c in p.components {
            let layer = c.zMm >= 0 ? "top" : "bottom"
            // Board coords are top-down; CPL expects bottom-left origin.
            let y = p.pcbHeightMm - c.yMm
            let rot = Int(c.rotationDeg.truncatingRemainder(dividingBy: 360))
            s += "\(c.reference),\(fmt(c.xMm)),\(fmt(y)),\(rot),\(layer)\n"
        }
        return s
    }

    // MARK: - JLCPCB BOM (.jlcpcb-bom.csv)

    /// JLCPCB basic BOM layout: Designator,Comment,Footprint,LCSC Part #,Qty.
    /// `lcsc` maps designator → LCSC number when JLCPartsClient resolved it.
    static func jlcpcbBOM(_ p: HardwareProject, lcsc: [String: Int] = [:]) -> String {
        var s = "Designator,Comment,Footprint,LCSC Part #,Quantity\n"
        for c in p.components {
            func q(_ v: String) -> String {
                v.contains(",") || v.contains("\"")
                    ? "\"\(v.replacingOccurrences(of: "\"", with: "\"\""))\"" : v
            }
            let lcscNum = lcsc[c.reference].map(String.init) ?? ""
            s += "\(q(c.reference)),\(q(c.name)),\(q(c.partNumber)),\(lcscNum)," +
                 "\(c.widthMm)x\(c.heightMm)mm,\(c.quantity)\n"
        }
        return s
    }

    // MARK: - Specctra DSN (.dsn)

    /// Specctra Design File for KiCad/freerouting interop. Pin positions are
    /// approximated on component edges (the model stores connectivity, not
    /// pad geometry) — sufficient for autorouting studies, not fabrication.
    static func specctraDSN(_ p: HardwareProject) -> String {
        let um: (Double) -> Int = { Int(($0 * 1000).rounded()) }
        func q(_ v: String) -> String {
            let safe = v.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }
            return safe ? v : "\"\(v.replacingOccurrences(of: "\"", with: "\\\""))\""
        }
        // Pin names actually used by nets per component ref.
        var pinsByRef: [String: [String]] = [:]
        for net in p.nets {
            if let f = net.fromPin, let r = net.nodes.first {
                pinsByRef[r, default: []].append(f)
            }
            if let t = net.toPin, net.nodes.count > 1 {
                pinsByRef[net.nodes[1], default: []].append(t)
            }
        }
        // Components sharing footprint size share one library image.
        var imageBySize: [String: String] = [:]
        var padstackBySize: [String: String] = [:]

        var s = """
        (pcb \(q(p.name))
        \t(parser (string_quote ") (space_in_quoted_tokens on) (host_cad "siliconstudio"))
        \t(resolution um 1)
        \t(unit um)

        """
        // Structure: signal layers, boundary, via, rules.
        s += "\t(structure\n"
        s += "\t\t(layer F.Cu (type signal) (property (index 0)))\n"
        if p.layerCount >= 4 {
            s += "\t\t(layer In1.Cu (type signal) (property (index 1)))\n"
            s += "\t\t(layer In2.Cu (type signal) (property (index 2)))\n"
        }
        if p.layerCount >= 6 {
            s += "\t\t(layer In3.Cu (type signal) (property (index 3)))\n"
            s += "\t\t(layer In4.Cu (type signal) (property (index 4)))\n"
        }
        s += "\t\t(layer B.Cu (type signal) (property (index 31)))\n"
        let w = um(p.pcbWidthMm), h = um(p.pcbHeightMm)
        s += """
        \t\t(boundary (path pcb 0 0 \(w) 0 \(w) \(h) 0 \(h) 0 0))
        \t\t(via via_700_400)
        \t\t(rule (width 250) (clearance 200))
        \t\t(control (via_at_smd off))
        \t)

        """
        // Placement: group by unique image.
        var placed: [String: [BOMItem]] = [:]
        for c in p.components {
            let key = "\(Int(c.widthMm * 100))x\(Int(c.heightMm * 100))"
            placed[key, default: []].append(c)
        }
        s += "\t(placement\n"
        for (key, comps) in placed.sorted(by: { $0.key < $1.key }) {
            let img = "IMG_\(key.replacingOccurrences(of: "x", with: "_"))"
            imageBySize[key] = img
            s += "\t\t(component \(img)\n"
            for c in comps {
                // DSN origin is bottom-left, y up; ours is top-down.
                let dx = um(c.xMm)
                let dy = um(p.pcbHeightMm - c.yMm)
                let side = c.zMm >= 0 ? "front" : "back"
                let rot = Int(c.rotationDeg.truncatingRemainder(dividingBy: 360))
                s += "\t\t\t(place \(q(c.reference)) \(dx) \(dy) \(side) \(rot) (PN \(q(c.partNumber)))\n"
            }
            s += "\t\t)\n"
        }
        s += "\t)\n"
        // Library: one image per footprint size, pins on left/right edges.
        s += "\t(library\n"
        for (key, comps) in placed.sorted(by: { $0.key < $1.key }) {
            guard let c0 = comps.first else { continue }
            let img = imageBySize[key]!
            let ps = "PS_\(key.replacingOccurrences(of: "x", with: "_"))"
            padstackBySize[key] = ps
            let hw = um(c0.widthMm) / 2, hh = um(c0.heightMm) / 2
            s += "\t\t(image \(img)\n"
            s += "\t\t\t(outline (path signal 0 \(-hw) \(-hh) \(hw) \(-hh) \(hw) \(hh) \(-hw) \(hh) \(-hw) \(-hh)))\n"
            // Collect every pin name used on ANY component of this size.
            var names = Set<String>()
            for c in comps {
                for n in pinsByRef[c.reference] ?? [] where !n.isEmpty {
                    names.insert(n)
                }
            }
            if names.isEmpty { names = ["1", "2"] }
            let sorted = names.sorted()
            // Spread pins on the two long edges; y centered on placement.
            let leftCount = (sorted.count + 1) / 2
            let rightCount = sorted.count / 2
            for (i, name) in sorted.enumerated() {
                let left = i < leftCount
                let idx = left ? i : i - leftCount
                let count = left ? leftCount : rightCount
                let span = max(1, count - 1)
                let fy = count <= 1 ? 0 : -hh + (2 * hh * idx) / span
                let fx = left ? -hw + 120 : hw - 120   // 120µm pad inset
                s += "\t\t\t(pin \(ps) \(q(name)) \(fx) \(fy))\n"
            }
            s += "\t\t)\n"
        }
        for (key, ps) in padstackBySize.sorted(by: { $0.key < $1.key }) {
            guard let c0 = placed[key]?.first else { continue }
            let hw = um(c0.widthMm) / 2, hh = um(c0.heightMm) / 2
            s += """
            \t\t(padstack \(ps)
            \t\t\t(shape (rect F.Cu \(-hw) \(-hh) \(hw) \(hh)))
            \t\t\t(attach off))

            """
        }
        s += """
        \t\t(padstack via_700_400
        \t\t\t(shape (circle F.Cu 700))
        \t\t\t(shape (circle B.Cu 700))
        \t\t\t(attach off))
        \t)

        """
        // Network: pin refs are "REF-PINNAME" (quoted — '-' requires it).
        var classMembers: [String: [String]] = ["Default": [], "Power": []]
        s += "\t(network\n"
        for net in p.nets {
            var pins: [String] = []
            if let f = net.fromPin, let r = net.nodes.first {
                pins.append("\"\(r)-\(f)\"")
            }
            if let t = net.toPin, net.nodes.count > 1 {
                pins.append("\"\(net.nodes[1])-\(t)\"")
            }
            let cls = net.isPowerRail ? "Power" : "Default"
            classMembers[cls]?.append(net.name)
            if pins.isEmpty {
                s += "\t\t(net \(q(net.name)))\n"
            } else {
                s += "\t\t(net \(q(net.name)) (pins \(pins.joined(separator: " "))))\n"
            }
        }
        let via = "via_700_400"
        for (cls, members) in classMembers.sorted(by: { $0.key < $1.key }) {
            guard !members.isEmpty else { continue }
            let width = cls == "Power" ? 500 : 250
            let clear = cls == "Power" ? 250 : 200
            s += """
            \t\t(class \(cls) \(members.map(q).joined(separator: " "))
            \t\t\t(circuit (use_via "\(via)"))
            \t\t\t(rule (width \(width)) (clearance \(clear))))

            """
        }
        s += "\t)\n\t(wiring)\n)\n"
        return "* \(stamp)\n" + s
    }

    /// CSV bill of materials — Ref, name, real MPN, manufacturer, footprint.
    static func bomCSV(_ p: HardwareProject) -> String {
        var s = "Ref,Name,PartNumber,Manufacturer,Footprint_mm,Qty,Value\n"
        for c in p.components {
            let catalog = RealPartsCatalog.match(c.name)
            let mfr: String
            if let cat = catalog {
                mfr = cat.manufacturer
            } else if c.partNumber.hasPrefix("RC0") {
                mfr = "Yageo"
            } else if c.partNumber.hasPrefix("GRM") {
                mfr = "Murata"
            } else {
                mfr = ""
            }
            func q(_ v: String) -> String {
                v.contains(",") || v.contains("\"") ? "\"\(v.replacingOccurrences(of: "\"", with: "\"\""))\"" : v
            }
            s += "\(q(c.reference)),\(q(c.name)),\(q(c.partNumber)),\(q(mfr))," +
                 "\(c.widthMm)x\(c.heightMm),\(c.quantity),\(q(c.value))\n"
        }
        return s
    }

    private static func fmt(_ v: Double) -> String {
        String(format: "%.4f", v)
    }
}
