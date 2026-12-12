import AppKit
import Foundation

// MARK: - Manufacturing file exporters

enum ManufacturingExporter {
    static let stamp = "SiliconStudio (com.siliconstudio.mac)"

    struct ExportResult {
        var written: [String] = []
        var errors: [String] = []
    }

    /// Writes .kicad_pcb, .gtl, .cir and .stl into `directory`.
    static func exportAll(project: HardwareProject, to directory: URL) -> ExportResult {
        var result = ExportResult()
        let base = directory.appendingPathComponent(sanitized(project.name)).path

        write("\(base).kicad_pcb", kicadPCB(project), to: &result)
        write("\(base).gtl", gerberTopCopper(project), to: &result)
        write("\(base).cir", spiceNetlist(project), to: &result)
        write("\(base).bom.csv", bomCSV(project), to: &result)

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
