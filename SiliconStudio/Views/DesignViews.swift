import SwiftUI
import Charts
import SceneKit

// MARK: - Center viewport tabs (3D / Schematic / PCB / Simulation)

enum CenterTab: String, CaseIterable {
    case threeD = "3D"
    case schematic = "Schematic"
    case pcb = "PCB"
    case design = "Design"
    case simulation = "Simulation"
    case si = "SI"
}

// MARK: - Schematic sheet view

struct SchematicView: View {
    let project: HardwareProject

    /// Normalized component center in sheet space (0…1).
    private func pos(_ c: BOMItem) -> CGPoint {
        CGPoint(x: c.xMm / project.pcbWidthMm,
                y: c.yMm / project.pcbHeightMm)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Sheet background
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(hex: 0xF4F1E8))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xB9B4A4)))

                // Net wiring (behind boxes)
                Canvas { ctx, size in
                    let s = min(size.width / project.pcbWidthMm,
                                size.height / project.pcbHeightMm)
                    let ox = (size.width - project.pcbWidthMm * s) / 2
                    let oy = (size.height - project.pcbHeightMm * s) / 2
                    for net in project.nets {
                        guard net.nodes.count >= 2,
                              let a = project.components.first(where: { $0.reference == net.nodes[0] }),
                              let b = project.components.first(where: { $0.reference == net.nodes[1] })
                        else { continue }
                        var p = Path()
                        p.move(to: sheetPoint(a, s: s, ox: ox, oy: oy))
                        p.addLine(to: sheetPoint(b, s: s, ox: ox, oy: oy))
                        ctx.stroke(p, with: .color(netColor(net)),
                                   style: StrokeStyle(lineWidth: net.isPowerRail ? 2.2 : 1.2,
                                                      dash: net.isPowerRail ? [] : [5, 3]))
                    }
                }

                // Component symbols
                ForEach(project.components) { comp in
                    compBox(comp)
                        .position(x: geo.size.width * pos(comp).x,
                                  y: geo.size.height * pos(comp).y)
                }

                // Title block footer
                VStack {
                    Spacer()
                    HStack {
                        Text("\(project.name.replacingOccurrences(of: "SiliconStudio: ", with: ""))")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Text("Sheet 1 / 1 · Rev A · \(project.components.count) parts · \(project.nets.count) nets")
                            .font(.system(size: 11))
                        Spacer()
                        Text("SILICONSTUDIO · REV A")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(Color(hex: 0x3A382F))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(hex: 0xE4DFCE))
                }
            }
            .padding(16)
        }
    }

    private func sheetPoint(_ c: BOMItem, s: CGFloat, ox: CGFloat, oy: CGFloat) -> CGPoint {
        CGPoint(x: ox + c.xMm * s, y: oy + c.yMm * s)
    }

    private func netColor(_ n: ElectricalNet) -> Color {
        if n.isPowerRail { return Color(hex: 0xC0392B) }
        return Color(hex: 0x2C5F8A)
    }

    private func compBox(_ c: BOMItem) -> some View {
        let quarter = Int((c.rotationDeg / 90).rounded()) % 2 == 1
        return VStack(spacing: 1) {
            Text(c.reference)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
            Text(shortName(c.name))
                .font(.system(size: 8))
                .lineLimit(1)
        }
        .frame(width: quarter ? 40 : 74, height: quarter ? 74 : 40)
        .foregroundStyle(Color(hex: 0x2B2B28))
        .background(Color.white)
        .overlay(Rectangle().stroke(Color(hex: 0x8A8574), lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }

    private func shortName(_ n: String) -> String {
        n.replacingOccurrences(of: "ESP32-S3-WROOM-1", with: "ESP32-S3")
         .replacingOccurrences(of: "TP4056 LiPo Charger + Protection", with: "TP4056")
         .prefix(18).description
    }
}

// MARK: - PCB top view

struct PCBTopView: View {
    let project: HardwareProject
    var highlightNet: String? = nil
    @State private var layerTab = "TOP"

    private let layerTabs = ["TOP", "F.Cu", "In1.Cu", "In2.Cu", "B.Cu", "Edge.Cuts", "Nets"]

    var body: some View {
        VStack(spacing: 0) {
            // Layer tabs
            HStack(spacing: 6) {
                ForEach(layerTabs, id: \.self) { tab in
                    Button { layerTab = tab } label: {
                        Text(tab)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(layerTab == tab ? UI.accent.opacity(0.85) : UI.field,
                                        in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 14)

            // Board canvas
            GeometryReader { geo in
                Canvas { ctx, size in
                    let s = min(size.width / project.pcbWidthMm,
                                size.height / project.pcbHeightMm) * 0.92
                    let ox = (size.width - project.pcbWidthMm * s) / 2
                    let oy = (size.height - project.pcbHeightMm * s) / 2
                    func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                        CGPoint(x: ox + x * s, y: oy + y * s)
                    }
                    func R(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                        CGRect(x: ox + x * s, y: oy + y * s, width: w * s, height: h * s)
                    }
                    let boardRect = R(0, 0, project.pcbWidthMm, project.pcbHeightMm)
                    let isInner = layerTab == "In1.Cu" || layerTab == "In2.Cu"
                    let copperOnly = layerTab == "F.Cu"
                    let showParts = layerTab == "TOP" || layerTab == "Nets" || layerTab == "B.Cu"
                    let showTraces = !isInner && layerTab != "Edge.Cuts"

                    // Board substrate
                    if layerTab != "Edge.Cuts" {
                        ctx.fill(Path(boardRect),
                                 with: .color(isInner ? Color(hex: 0x0A2417) : UI.pcb))
                    }
                    // 5 mm grid dots
                    if !isInner {
                        var gx: CGFloat = 5
                        while gx < project.pcbWidthMm {
                            var gy: CGFloat = 5
                            while gy < project.pcbHeightMm {
                                let p = P(gx, gy)
                                ctx.fill(Path(CGRect(x: p.x - 0.6, y: p.y - 0.6,
                                                     width: 1.2, height: 1.2)),
                                         with: .color(.white.opacity(0.06)))
                                gy += 5
                            }
                            gx += 5
                        }
                    }
                    ctx.stroke(Path(boardRect),
                               with: .color(layerTab == "Edge.Cuts" ? .white : .white.opacity(0.25)),
                               style: StrokeStyle(lineWidth: layerTab == "Edge.Cuts" ? 2 : 1))

                    // Routed copper traces
                    if showTraces {
                        let palette: [Color] = [UI.accent, Color(hex: 0x4A78FF),
                                                Color(hex: 0x2ED47A), Color(hex: 0xFFD60A),
                                                Color(hex: 0xFF9F0A)]
                        for (ti, tr) in project.routedTraces.enumerated() {
                            guard tr.count >= 4 else { continue }
                            var path = Path()
                            path.move(to: P(tr[0], tr[1]))
                            for i in stride(from: 2, to: tr.count - 1, by: 2) {
                                path.addLine(to: P(tr[i], tr[i + 1]))
                            }
                            let netIdx = ti < project.routedTraceNetIndices.count
                                ? project.routedTraceNetIndices[ti] : -1
                            let isHi = highlightNet != nil && netIdx >= 0
                                && netIdx < project.nets.count
                                && project.nets[netIdx].name == highlightNet
                            let w = max(0.6, (ti < project.routedTraceWidths.count
                                              ? project.routedTraceWidths[ti] : 0.25) * s)
                            let col = isHi ? Color.white
                                      : copperOnly ? Color(hex: 0xE8B64C)
                                      : layerTab == "Nets" ? palette[ti % palette.count]
                                      : UI.accent
                            ctx.stroke(path, with: .color(col),
                                       style: StrokeStyle(lineWidth: w * (isHi ? 1.6 : 1),
                                                          lineCap: .round,
                                                          lineJoin: .round))
                        }
                    }

                    // Via dots at every route vertex (F.Cu + inner layers)
                    if copperOnly || isInner {
                        for tr in project.routedTraces {
                            guard tr.count >= 4 else { continue }
                            for i in stride(from: 0, to: tr.count, by: 2) {
                                let p = P(tr[i], tr[i + 1])
                                ctx.fill(Path(CGRect(x: p.x - 1.6, y: p.y - 1.6,
                                                     width: 3.2, height: 3.2)),
                                         with: .color(Color(hex: 0xE8B64C)))
                                ctx.stroke(Path(CGRect(x: p.x - 1.6, y: p.y - 1.6,
                                                       width: 3.2, height: 3.2)),
                                           with: .color(.black.opacity(0.4)), lineWidth: 0.5)
                            }
                        }
                    }

                    // Component footprints with real pad arrays
                    if showParts {
                        for comp in project.components
                        where (layerTab == "B.Cu") == (comp.zMm <= 0) {
                            let q = Int((comp.rotationDeg / 90).rounded()) & 3
                            if q == 0 {
                                drawFootprint(ctx, comp, s: s, ox: ox, oy: oy)
                            } else {
                                // Rotate the whole footprint about its center —
                                // pads, courtyard and body turn as one piece.
                                let cx = ox + comp.xMm * s
                                let cy = oy + comp.yMm * s
                                let a = Double(q) * 90
                                ctx.translateBy(x: cx, y: cy)
                                ctx.rotate(by: .degrees(a))
                                ctx.translateBy(x: -cx, y: -cy)
                                drawFootprint(ctx, comp, s: s, ox: ox, oy: oy)
                                ctx.translateBy(x: cx, y: cy)
                                ctx.rotate(by: .degrees(-a))
                                ctx.translateBy(x: -cx, y: -cy)
                            }
                        }
                    }

                    // DRC violation outlines — red dashed courtyard breach marks
                    if !isInner && layerTab != "Edge.Cuts" {
                        let badRefs = Set(DesignRuleEngine.check(project).compactMap(\.ref))
                        for comp in project.components where badRefs.contains(comp.reference) {
                            let r = R(comp.xMm - comp.widthMm / 2 - 1.5,
                                      comp.yMm - comp.heightMm / 2 - 1.5,
                                      comp.widthMm + 3, comp.heightMm + 3)
                            ctx.stroke(Path(roundedRect: r, cornerRadius: 2),
                                       with: .color(Color(hex: 0xFF453A)),
                                       style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        }
                    }

                    // Edge.Cuts: mounting holes + dimensions
                    if layerTab == "Edge.Cuts" {
                        for sx in [-1.0, 1.0] as [CGFloat] {
                            for sy in [-1.0, 1.0] as [CGFloat] {
                                let c = P(sx * (project.pcbWidthMm / 2 - 3.5),
                                          sy * (project.pcbHeightMm / 2 - 3.5))
                                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 1.6 * s,
                                                                  y: c.y - 1.6 * s,
                                                                  width: 3.2 * s,
                                                                  height: 3.2 * s)),
                                           with: .color(.white), lineWidth: 1.2)
                            }
                        }
                        ctx.draw(Text("\(project.pcbWidthMm, specifier: "%.1f") × \(project.pcbHeightMm, specifier: "%.1f") mm × \(project.pcbThicknessMm, specifier: "%.1f") mm · \(project.layerCount)L")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white),
                                 at: CGPoint(x: boardRect.midX, y: boardRect.minY - 8),
                                 anchor: .bottom)
                    }
                    if isInner {
                        ctx.draw(Text("\(layerTab) — inner copper plane")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.6)),
                                 at: CGPoint(x: boardRect.midX, y: boardRect.midY))
                    }
                }
            }
            .frame(maxHeight: .infinity)

            // Net list
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(project.nets) { net in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(net.name)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(UI.text)
                            Text("\(net.nodes.joined(separator: " → ")) · \(net.traceWidthMm, specifier: "%.1f") mm · \(net.isPowerRail ? "power" : "signal")")
                                .font(.system(size: 9))
                                .foregroundStyle(UI.textDim)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .frame(height: 52)
        }
    }

    /// KiCad-style footprint: courtyard, pad array per package type, body
    /// outline, and reference designator.
    private func drawFootprint(_ ctx: GraphicsContext, _ comp: BOMItem,
                               s: CGFloat, ox: CGFloat, oy: CGFloat) {
        let x0 = ox + (comp.xMm - comp.widthMm / 2) * s
        let y0 = oy + (comp.yMm - comp.heightMm / 2) * s
        let w = comp.widthMm * s
        let h = comp.heightMm * s
        let padColor = Color(hex: 0xE8B64C)

        func pad(_ cx: CGFloat, _ cy: CGFloat, _ pw: CGFloat, _ ph: CGFloat) {
            ctx.fill(Path(CGRect(x: cx - pw / 2, y: cy - ph / 2,
                                 width: pw, height: ph)), with: .color(padColor))
            ctx.stroke(Path(CGRect(x: cx - pw / 2, y: cy - ph / 2,
                                   width: pw, height: ph)),
                       with: .color(.black.opacity(0.35)), lineWidth: 0.4)
        }

        // Courtyard (dashed keepout)
        ctx.stroke(Path(CGRect(x: x0 - 3 * s, y: y0 - 3 * s,
                               width: w + 6 * s, height: h + 6 * s)),
                   with: .color(.white.opacity(0.16)),
                   style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))

        // Pad array: datasheet pin counts + pitch from ComponentLibrary,
        // falling back to package-type defaults.
        let pkg = ComponentLibrary.spec(for: comp.name)
        if pkg.hasEdgePins {
            // Horizontal edges (top/bottom): pads vary along X.
            for (count, edgeY) in [(pkg.topPins, y0 - 0.4 * s),
                                   (pkg.bottomPins, y0 + h + 0.4 * s)] where count > 0 {
                let span = w - 3 * s
                let pitch = min(pkg.pitchMm * s, span / CGFloat(max(1, count - 1)))
                for i in 0..<count {
                    let px = x0 + w / 2 + (CGFloat(i) - CGFloat(count - 1) / 2) * pitch
                    pad(px, edgeY, 0.9 * s, 1.1 * s)
                }
            }
            // Vertical edges (left/right): pads vary along Y.
            for (count, edgeX) in [(pkg.leftPins, x0 - 0.4 * s),
                                   (pkg.rightPins, x0 + w + 0.4 * s)] where count > 0 {
                let span = h - 3 * s
                let pitch = min(pkg.pitchMm * s, span / CGFloat(max(1, count - 1)))
                for i in 0..<count {
                    let py = y0 + h / 2 + (CGFloat(i) - CGFloat(count - 1) / 2) * pitch
                    pad(edgeX, py, 1.1 * s, 0.9 * s)
                }
            }
        } else {
            switch comp.kind {
            case .passive:
                pad(x0 + 0.8 * s, y0 + h / 2, 1.2 * s, h * 0.7)
                pad(x0 + w - 0.8 * s, y0 + h / 2, 1.2 * s, h * 0.7)
            case .connector:
                let n = max(4, Int(w / (2.5 * s)))
                for i in 0..<n {
                    pad(x0 + 1.5 * s + CGFloat(i) * (w - 3 * s) / CGFloat(n - 1),
                        y0 - 0.4 * s, 0.7 * s, 1.0 * s)
                }
            case .battery, .display:
                for sx in [x0 + 1.5 * s, x0 + w - 1.5 * s] {
                    for sy in [y0 + 1.5 * s, y0 + h - 1.5 * s] {
                        pad(sx, sy, 1.6 * s, 1.6 * s)
                    }
                }
            default:
                pad(x0 + w / 2, y0 - 0.4 * s, 0.8 * s, 1.0 * s)
                pad(x0 + w / 2, y0 + h + 0.4 * s, 0.8 * s, 1.0 * s)
            }
        }

        // Package body
        ctx.fill(Path(CGRect(x: x0, y: y0, width: w, height: h)),
                 with: .color(Color(hex: comp.kind.defaultColorHex)))
        ctx.stroke(Path(CGRect(x: x0, y: y0, width: w, height: h)),
                   with: .color(.white.opacity(0.5)), lineWidth: 0.8)

        // Reference designator
        ctx.draw(Text(comp.reference)
                    .font(.system(size: max(6, min(10, s * 2.2)), weight: .bold))
                    .foregroundStyle(.white),
                 at: CGPoint(x: x0 + w / 2, y: y0 + h / 2), anchor: .center)
    }
}

// MARK: - Simulation analysis view

struct SimulationView: View {
    let project: HardwareProject
    let waveform: TransientWaveform
    var onRerun: () -> Void = {}

    private var spice: SpiceSpec { project.spice }
    private var loadMAmps: Double { spice.supplyVoltage / spice.loadResistanceOhm * 1000 }
    private var tauUS: Double { spice.loadResistanceOhm * spice.decouplingCapacitanceUF }
    private var settleMS: Double { tauUS * 4 / 1000 }

    var body: some View {
        VStack(spacing: 12) {
            // Metric cards
            HStack(spacing: 10) {
                metric("Supply", String(format: "%.1f V", spice.supplyVoltage), UI.accent)
                metric("Load current", String(format: "%.0f mA", loadMAmps), UI.green)
                metric("τ = R×C", String(format: "%.0f µs", tauUS), UI.yellow)
                metric("Settling ≈ 4τ", String(format: "%.1f ms", settleMS), UI.accent)
                metric("Window", String(format: "%.1f ms", spice.simSeconds * 1000), UI.textDim)
            }
            .padding(.horizontal, 16).padding(.top, 14)

            // Charts
            HStack(spacing: 10) {
                simChart(title: "Transient Rail Voltage (V)", unit: "V",
                         values: waveform.volts, color: UI.accent)
                simChart(title: "Inrush & Load Current (mA)", unit: "mA",
                         values: waveform.currentMA, color: UI.green)
            }
            .padding(.horizontal, 16)

            HStack(spacing: 10) {
                // Netlist preview
                VStack(alignment: .leading, spacing: 4) {
                    Text("Generated netlist · .cir")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UI.text)
                    ScrollView {
                        Text(ManufacturingExporter.spiceNetlist(project))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 120)
                    .padding(8)
                    .background(Color(hex: 0x0D0D0F), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(UI.border))
                }
                .frame(maxWidth: .infinity)

                // Engine info
                VStack(alignment: .leading, spacing: 8) {
                    Text("Engine")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UI.text)
                    Label("libngspice · transient", systemImage: "bolt.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(UI.green)
                    Text("Falls back to the analytical RC solver if ngspice is unavailable.")
                        .font(.system(size: 10))
                        .foregroundStyle(UI.textDim)
                    Button("Run transient sweep") { onRerun() }
                        .buttonStyle(.borderedProminent)
                        .tint(UI.accent)
                    Text("Latency target < 50 ms per sweep (150–200 time steps)")
                        .font(.system(size: 10))
                        .foregroundStyle(UI.textDim)
                    Spacer()
                }
                .padding(12)
                .frame(width: 240)
                .background(UI.card, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
    }

    private func metric(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(UI.textDim)
            Text(value).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(UI.card, in: RoundedRectangle(cornerRadius: 10))
    }

    private func simChart(title: String, unit: String,
                          values: [Double], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(UI.text)
            Chart {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    LineMark(x: .value("t", waveform.times[i] * 1000),
                             y: .value(unit, v))
                        .foregroundStyle(color)
                        .interpolationMethod(.catmullRom)
                }
            }
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))) }
            }
            .frame(height: 140)
            HStack {
                Text("0 ms"); Spacer(); Text(unit); Spacer()
                Text("\(spice.simSeconds * 1000, specifier: "%.0f") ms")
            }
            .font(.system(size: 10)).foregroundStyle(UI.textDim)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(UI.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Signal integrity tab

struct SIView: View {
    let project: HardwareProject

    var body: some View {
        let reports = SignalIntegrity.analyze(project)
        let hs = reports.filter(\.isHighSpeed)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Signal Integrity — high-speed nets")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(UI.text)
                    .padding(.top, 14)
                    .padding(.horizontal, 16)

                if hs.isEmpty {
                    Text("No USB/MIPI/SPI/clock nets detected — SI analysis applies to high-speed buses only.")
                        .font(.system(size: 12))
                        .foregroundStyle(UI.textDim)
                        .padding(.horizontal, 16)
                }
                ForEach(hs) { r in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.netName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(UI.text)
                            Text("Z₀ \(r.impedanceOhm, specifier: "%.0f")Ω · \(r.delayPs, specifier: "%.0f") ps · ring \(r.ringingPct, specifier: "%.0f")% · eye \(r.eyeOpenPct, specifier: "%.0f")%")
                                .font(.system(size: 10))
                                .foregroundStyle(UI.textDim)
                        }
                        .frame(width: 300, alignment: .leading)
                        // Eye diagram
                        Canvas { ctx, size in
                            let pts = r.eyeSamples
                            guard pts.count > 1 else { return }
                            var path = Path()
                            for (i, v) in pts.enumerated() {
                                let x = size.width * CGFloat(i) / CGFloat(pts.count - 1)
                                let y = size.height * (1 - CGFloat(v))
                                i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
                            }
                            ctx.stroke(path, with: .color(verdictColor(r.verdict)),
                                       style: StrokeStyle(lineWidth: 1.5))
                        }
                        .frame(height: 44)
                        .frame(maxWidth: .infinity)
                        .background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                        Text(r.verdict)
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(verdictColor(r.verdict).opacity(0.2), in: Capsule())
                            .foregroundStyle(verdictColor(r.verdict))
                    }
                    .padding(10)
                    .background(UI.card, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 16)
                }
                Text("Analytic estimate (microstrip Z₀ + LC ringing). For sign-off, export .cir and run ngspice transient/AC analysis.")
                    .font(.system(size: 10))
                    .foregroundStyle(UI.textDim)
                    .padding(.horizontal, 16).padding(.bottom, 16)
            }
        }
    }

    private func verdictColor(_ v: String) -> Color {
        switch v {
        case "OK": return UI.green
        case "Marginal": return UI.yellow
        case "Violation": return Color(hex: 0xFF453A)
        default: return UI.textDim
        }
    }
}

// MARK: - AI chat panel + mini bar

struct ChatMessage: Identifiable {
    let id = UUID()
    let role: String   // "user" | "assistant"
    let text: String
}

struct ChatPanel: View {
    @Binding var messages: [ChatMessage]
    @Binding var input: String
    var statusText: String = "Offline synthesizer · ready"
    var quickActions: [String] = ["Review my design", "Make board bigger",
                                 "What nets does the battery use?", "Solder mask red"]
    var onSubmit: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Circle().fill(UI.green).frame(width: 8, height: 8)
                Text("silli")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(UI.text)
                Text(statusText)
                    .font(.system(size: 10))
                    .foregroundStyle(UI.textDim)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(messages) { m in
                        Text(m.text)
                            .font(.system(size: 12))
                            .foregroundStyle(m.role == "user" ? .black : UI.textSoft)
                            .textSelection(.enabled)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(m.role == "user" ? UI.accent : UI.field,
                                        in: RoundedRectangle(cornerRadius: 10))
                            .frame(maxWidth: .infinity, alignment: m.role == "user" ? .trailing : .leading)
                    }
                }
                .padding(10)
            }

            // Quick actions
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickActions, id: \.self) { q in
                        Button { onSubmit(q) } label: {
                            Text(q).font(.system(size: 11))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(UI.field, in: Capsule())
                                .foregroundStyle(UI.textSoft)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
            }
            .padding(.bottom, 6)

            HStack(spacing: 8) {
                TextField("Ask about this design…", text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(UI.field, in: RoundedRectangle(cornerRadius: 10))
                Button {
                    let t = input.trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty else { return }
                    input = ""
                    onSubmit(t)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(UI.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(10)
        }
        .frame(width: 300)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(UI.border.opacity(0.6)))
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
    }
}

// MARK: - DRC violations sheet

struct DRCSheet: View {
    let violations: [DRCViolation]
    var onSelect: (String?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Design Rule Check")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                let errors = violations.filter { $0.severity == .error }.count
                Text("\(errors) errors · \(violations.count - errors) warnings/info")
                    .font(.system(size: 11))
                    .foregroundStyle(errors > 0 ? Color(hex: 0xFF453A) : UI.green)
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UI.textDim)
                }
                .buttonStyle(.plain)
            }

            if violations.isEmpty {
                Label("All checks passed — design is manufacturable.",
                      systemImage: "checkmark.shield.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(UI.green)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(violations) { v in
                            Button { onSelect(v.ref); dismiss() } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Circle()
                                        .fill(severityColor(v.severity))
                                        .frame(width: 8, height: 8)
                                        .padding(.top, 4)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(v.message)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(UI.text)
                                            .multilineTextAlignment(.leading)
                                        Text("\(v.category)\(v.ref.map { " · \($0)" } ?? "")")
                                            .font(.system(size: 10))
                                            .foregroundStyle(UI.textDim)
                                    }
                                    Spacer()
                                    if v.ref != nil {
                                        Image(systemName: "scope")
                                            .font(.system(size: 10))
                                            .foregroundStyle(UI.textDim)
                                    }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 380)
            }

            HStack {
                Text("Click a violation to locate it in the 3D view.")
                    .font(.system(size: 10))
                    .foregroundStyle(UI.textDim)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.bordered).tint(UI.accent)
            }
        }
        .padding(18)
        .frame(width: 480)
        .background(UI.panel)
    }

    private func severityColor(_ s: DRCViolation.Severity) -> Color {
        switch s {
        case .error: return Color(hex: 0xFF453A)
        case .warning: return UI.yellow
        case .info: return UI.textDim
        }
    }
}

// MARK: - BOM substitution advisor sheet

struct AdvisorSheet: View {
    let advices: [SubstitutionAdvice]
    var project: HardwareProject? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var jlcAdvices: [SubstitutionAdvice] = []
    @State private var jlcLoading = false

    private var allAdvices: [SubstitutionAdvice] { advices + jlcAdvices }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("BOM Substitution Advisor")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                if project != nil {
                    Button(jlcLoading ? "Checking JLCPCB…" : "Check JLCPCB stock") {
                        jlcLoading = true
                        Task {
                            if let p = project {
                                jlcAdvices = await ComponentAdvisor.jlcSuggestions(p)
                            }
                            jlcLoading = false
                        }
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .disabled(jlcLoading)
                }
                Text("Heuristic — verify stock & pricing at distributor")
                    .font(.system(size: 10))
                    .foregroundStyle(UI.textDim)
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UI.textDim)
                }
                .buttonStyle(.plain)
            }

            if allAdvices.isEmpty {
                Text("No known parts flagged — all components are commodity or current-gen.")
                    .font(.system(size: 12))
                    .foregroundStyle(UI.textDim)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(allAdvices) { a in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("\(a.designator) · \(a.partName)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(UI.text)
                                    Spacer()
                                    Text(a.risk == .high ? "HIGH RISK" : a.risk == .medium ? "MEDIUM" : "LOW")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(riskColor(a.risk).opacity(0.2), in: Capsule())
                                        .foregroundStyle(riskColor(a.risk))
                                }
                                ForEach(a.suggestions, id: \.self) { s in
                                    Label(s, systemImage: "arrow.triangle.branch")
                                        .font(.system(size: 11))
                                        .foregroundStyle(UI.textSoft)
                                }
                                Text(a.note)
                                    .font(.system(size: 10))
                                    .foregroundStyle(UI.textDim)
                            }
                            .padding(10)
                            .background(UI.field, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .frame(maxHeight: 400)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.bordered).tint(UI.accent)
            }
        }
        .padding(18)
        .frame(width: 480)
        .background(UI.panel)
    }

    private func riskColor(_ r: SubstitutionAdvice.Risk) -> Color {
        switch r {
        case .high: return Color(hex: 0xFF453A)
        case .medium: return UI.yellow
        case .low: return UI.green
        }
    }
}

// MARK: - Export destination sheet (Usage artboard)

struct ExportSheet: View {
    let projectName: String
    var onChoose: () -> Void
    var onCancel: () -> Void

    private let files: [(name: String, format: String, desc: String)] = [
        (".kicad_pcb", "KiCad 8 S-Expression", "Schematic/PCB editing, footprint inspection, DRC"),
        ("_F_Cu.gtl", "RS-274X Gerber (mm)", "Direct fab upload: JLCPCB, PCBWay, OSH Park"),
        ("_Enclosure.stl", "Binary STL", "3D printing, CNC, mechanical fit checks"),
        (".cir", "Berkeley SPICE3f5 / ngspice", "Power-rail transient simulation"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Export manufacturing files")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                Button { onCancel() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UI.textDim)
                }
                .buttonStyle(.plain)
            }
            Text("Choose a destination folder. All four files are written together.")
                .font(.system(size: 12))
                .foregroundStyle(UI.textDim)

            ForEach(files, id: \.name) { f in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "doc.badge.gearshape")
                        .foregroundStyle(UI.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(projectName)\(f.name)")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(UI.text)
                        Text(f.format)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(UI.yellow)
                        Text(f.desc)
                            .font(.system(size: 10))
                            .foregroundStyle(UI.textDim)
                    }
                }
            }

            HStack {
                Text("Destination folder").font(.system(size: 11)).foregroundStyle(UI.textDim)
                Spacer()
                Button("Choose…") { onChoose() }
                    .buttonStyle(.borderedProminent).tint(UI.accent)
                Button("Cancel", action: onCancel)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(UI.panel)
    }
}

// MARK: - Design tab (parameters, stackup, BOM, netlist)

struct DesignView: View {
    let project: HardwareProject
    var onMutate: (HardwareProject) -> Void
    var onSelectRef: (String) -> Void
    var onSelectNet: (ElectricalNet) -> Void

    /// In-progress slider edit — committed to the project on drag end so the
    /// viewport/timeline don't rebuild per-tick.
    @State private var draft: HardwareProject? = nil

    private var current: HardwareProject { draft ?? project }

    private func bind<V>(_ keyPath: WritableKeyPath<HardwareProject, V>) -> Binding<V> {
        Binding(get: { current[keyPath: keyPath] },
                set: { var p = current; p[keyPath: keyPath] = $0; draft = p })
    }

    private func commitDraft() {
        guard var p = draft else { return }
        p.id = UUID()
        draft = nil
        onMutate(p)
    }

    private func mutate(_ body: (inout HardwareProject) -> Void) {
        var p = current
        body(&p)
        p.id = UUID()
        draft = nil
        onMutate(p)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                paramsCard
                stackupCard
                bomCard
                netlistCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    // MARK: Parameter controls

    private var paramsCard: some View {
        card {
            sectionTitle("PARAMETERS")
            paramSlider("Board width", value: bind(\.pcbWidthMm),
                        range: 30...200, unit: "mm")
            paramSlider("Board height", value: bind(\.pcbHeightMm),
                        range: 40...240, unit: "mm")
            paramSlider("PCB thickness", value: bind(\.pcbThicknessMm),
                        range: 0.6...3.2, unit: "mm")
            HStack {
                Text("Copper layers")
                    .font(.system(size: 12)).foregroundStyle(UI.textDim)
                Spacer()
                Picker("", selection: bind(\.layerCount)) {
                    ForEach([2, 4, 6], id: \.self) { Text("\($0)L").tag($0) }
                }
                .pickerStyle(.segmented).frame(width: 150)
                .onChange(of: current.layerCount) { commitDraft() }
            }
            sectionTitle("SOLDER MASK")
            HStack(spacing: 8) {
                ForEach([("Green", "#0B5332"), ("Red", "#B02A2A"), ("Blue", "#1F4FA3"),
                         ("Black", "#1A1A1C"), ("White", "#E8E8EC"), ("Purple", "#5B2A86")],
                        id: \.1) { name, hex in
                    let active = current.solderMaskColorHex == hex
                    Button { mutate { $0.solderMaskColorHex = hex } } label: {
                        Circle()
                            .fill(Self.hexColor(hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().stroke(active ? UI.accent : UI.border,
                                                     lineWidth: active ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .help(name)
                }
            }
            sectionTitle("ENCLOSURE")
            paramSlider("Wall thickness", value: bind(\.enclosure.wallMm),
                        range: 1...4, unit: "mm")
            paramSlider("Bezel lip", value: bind(\.enclosure.bezelMm),
                        range: 0...8, unit: "mm")
            paramSlider("Corner radius", value: bind(\.enclosure.cornerRadiusMm),
                        range: 0...12, unit: "mm")
            paramSlider("Material opacity", value: bind(\.enclosure.materialOpacity),
                        range: 0.15...0.6, unit: "")
        }
    }

    private func paramSlider(_ title: String, value: Binding<Double>,
                             range: ClosedRange<Double>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 12)).foregroundStyle(UI.textDim)
                Spacer()
                Text(String(format: "%.1f", value.wrappedValue) + (unit.isEmpty ? "" : " " + unit))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(UI.text)
            }
            Slider(value: value, in: range) { editing in
                if !editing { commitDraft() }
            }
            .tint(UI.accent)
        }
    }

    // MARK: Layer stackup diagram

    private var stackupCard: some View {
        let n = max(2, current.layerCount)
        var names = ["F.Cu · components"]
        if n > 2 {
            for i in 1...(n - 2) {
                names.append("In\(i).Cu · \(i % 2 == 1 ? "GND" : "PWR") plane")
            }
        }
        names.append("B.Cu · bottom")
        return card {
            sectionTitle("LAYER STACKUP")
            ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(i == 0 ? UI.accent.opacity(0.8)
                              : i == names.count - 1 ? Color(hex: 0x4A78FF).opacity(0.8)
                              : UI.field)
                        .frame(width: 8, height: 26)
                    Text(name)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(i == 0 || i == names.count - 1 ? UI.text : UI.textDim)
                    Spacer()
                }
            }
            Text("FR-4 · \(String(format: "%.1f", current.pcbThicknessMm)) mm · \(n) copper layers")
                .font(.system(size: 10)).foregroundStyle(UI.textDim)

            let hsNets = SignalIntegrity.analyze(current).filter(\.isHighSpeed)
            if !hsNets.isEmpty {
                sectionTitle("IMPEDANCE TARGETS")
                let h = max(0.05, current.pcbThicknessMm * 0.6)
                ForEach(hsNets) { r in
                    let net = current.nets.first { $0.name == r.netName }
                    let uname = r.netName.uppercased()
                    let isDiff = uname.contains("USB") || uname.contains("MIPI") ||
                                 uname.contains("LVDS") || uname.contains("DP") ||
                                 uname.contains("SDIO")
                    // Diff pairs: solve for odd-mode ≈ Zdiff/2.
                    let target = isDiff ? 45.0 : 50.0
                    let wReq = ImpedanceSolver.microstripWidth(forZ0: target, heightMm: h)
                    // Inner-layer stripline estimate: ~20% narrower for same Z0.
                    let wStrip = wReq * 0.8
                    let wAct = net?.traceWidthMm ?? 0
                    let ok = abs(wAct - wReq) <= max(0.15, wReq * 0.2)
                    HStack(spacing: 8) {
                        Text(r.netName)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(UI.text).frame(width: 110, alignment: .leading)
                        Text(isDiff ? "90Ω diff" : "50Ω")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(UI.field, in: Capsule())
                            .foregroundStyle(UI.textDim)
                        Text("need \(String(format: "%.2f", wReq)) mm")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textSoft)
                        Text("have \(String(format: "%.2f", wAct)) mm")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(ok ? UI.green : UI.yellow)
                        if n > 2 {
                            Text("in≈\(String(format: "%.2f", wStrip))")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(UI.textDim)
                        }
                        Spacer(minLength: 0)
                    }
                }
                Text("Microstrip estimate (εr 4.4, h = 60% board thickness) — outer layers only; inner stripline runs lower Z0 for the same width.")
                    .font(.system(size: 9)).foregroundStyle(UI.textDim)
            }
        }
    }

    // MARK: BOM table

    /// Aggregates identical placements (same MPN+name) into one row.
    private struct BOMRow: Identifiable {
        let id: String
        var refs: [String] = []
        var name = ""
        var mpn = ""
        var value = ""
        var qty = 0
        var w = 0.0, h = 0.0
        var kind = ComponentKind.passive
    }

    private var bomRows: [BOMRow] {
        var map: [String: BOMRow] = [:]
        var order: [String] = []
        for c in current.components {
            let key = (c.partNumber.isEmpty ? c.name : c.partNumber) + "|" + c.name
            if map[key] == nil {
                map[key] = BOMRow(id: key, name: c.name, mpn: c.partNumber,
                                  value: c.value, kind: c.kind)
                order.append(key)
            }
            map[key]!.refs.append(c.reference)
            map[key]!.qty += max(1, c.quantity)
            map[key]!.w = c.widthMm; map[key]!.h = c.heightMm
        }
        return order.compactMap { map[$0] }
            .sorted { $0.refs.first ?? "" < $1.refs.first ?? "" }
    }

    private var bomCard: some View {
        card {
            sectionTitle("BILL OF MATERIALS · \(bomRows.count) line items / \(current.components.count) placements")
            HStack(spacing: 8) {
                Text("REF").frame(width: 52, alignment: .leading)
                Text("PART").frame(maxWidth: .infinity, alignment: .leading)
                Text("MPN").frame(width: 170, alignment: .leading)
                Text("VALUE").frame(width: 64, alignment: .leading)
                Text("QTY").frame(width: 34, alignment: .trailing)
                Text("mm").frame(width: 70, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .bold)).foregroundStyle(UI.textDim)
            ForEach(bomRows) { row in
                Button { onSelectRef(row.refs.first ?? "") } label: {
                    HStack(spacing: 8) {
                        Text(row.refs.joined(separator: ","))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(UI.yellow).frame(width: 52, alignment: .leading).lineLimit(1)
                        Text(row.name)
                            .font(.system(size: 11)).foregroundStyle(UI.text)
                            .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                        Text(row.mpn)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textDim)
                            .frame(width: 170, alignment: .leading).lineLimit(1)
                        Text(row.value.isEmpty ? "—" : row.value)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textSoft)
                            .frame(width: 64, alignment: .leading).lineLimit(1)
                        Text("\(row.qty)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textSoft)
                            .frame(width: 34, alignment: .trailing)
                        Text("\(Int(row.w))×\(Int(row.h))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textDim)
                            .frame(width: 70, alignment: .trailing)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(UI.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Netlist

    private var netlistCard: some View {
        card {
            sectionTitle("NETLIST · \(current.nets.count)")
            ForEach(current.nets) { net in
                Button { onSelectNet(net) } label: {
                    HStack(spacing: 8) {
                        Text(net.name)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(UI.text).frame(width: 90, alignment: .leading)
                        Text(net.isPowerRail ? "PWR" : "SIG")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background((net.isPowerRail ? UI.accent : UI.green).opacity(0.2),
                                        in: Capsule())
                            .foregroundStyle(net.isPowerRail ? UI.accent : UI.green)
                        Text(String(format: "%.2f mm", net.traceWidthMm))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textDim).frame(width: 56, alignment: .leading)
                        Text(net.nodes.joined(separator: " → "))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(UI.textSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(UI.field.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Helpers

    private static func hexColor(_ hex: String) -> Color {
        var v: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&v)
        return Color(hex: UInt32(v))
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(UI.textDim)
            .padding(.top, 2)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UI.card, in: RoundedRectangle(cornerRadius: UI.cornerCard))
    }
}

// MARK: - Drop test report sheet

struct DropReportSheet: View {
    let report: DropReport
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("1.5 m Drop Test")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                Text(report.verdict)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background((report.peakForce > 400 ? UI.yellow : UI.green).opacity(0.2),
                                in: Capsule())
                    .foregroundStyle(report.peakForce > 400 ? UI.yellow : UI.green)
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UI.textDim)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 16) {
                metric("Impact velocity", String(format: "%.1f m/s", report.impactVelocity))
                metric("Impact energy", String(format: "%.2f J", report.impactEnergy))
                metric("Peak force", String(format: "%.0f N", report.peakForce))
            }
            if report.hotspots.isEmpty {
                Text("No stress concentrations predicted.")
                    .font(.system(size: 12)).foregroundStyle(UI.textDim)
            } else {
                Text("Stress hotspots")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(UI.textDim)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(report.hotspots.sorted { $0.stress > $1.stress }) { h in
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(stressColor(h.stress))
                                    .frame(width: 8, height: 8).padding(.top, 4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(UI.text)
                                    Text(h.detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(UI.textDim)
                                }
                                Spacer()
                                Text("\(Int(h.stress))%")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(stressColor(h.stress))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
            HStack {
                Text("Red markers show predicted stress points in the 3D view.")
                    .font(.system(size: 10)).foregroundStyle(UI.textDim)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.bordered).tint(UI.accent)
            }
        }
        .padding(18)
        .frame(width: 460)
        .background(UI.panel)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(UI.textDim)
            Text(value).font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(UI.text)
        }
    }

    private func stressColor(_ s: Double) -> Color {
        s > 70 ? Color(hex: 0xFF453A) : s > 40 ? UI.yellow : UI.green
    }
}

// MARK: - Library sheet (custom parts + learned preferences)

struct LibrarySheet: View {
    @State private var tick = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Library")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UI.textDim)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    partsSection
                    memorySection
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
        .frame(width: 480, height: 480)
        .background(UI.panel)
        .onAppear { tick += 1 }
    }

    private var partsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Custom Parts (\(CustomPartsStore.shared.parts.count))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                Text("chat: new part / my parts / remove part")
                    .font(.system(size: 10)).foregroundStyle(UI.textDim)
            }
            let parts = CustomPartsStore.shared.parts
            if parts.isEmpty {
                Text("No custom parts yet. Register one in chat: \"new part MySensor | ABC-123 | Acme | 10x10\".")
                    .font(.system(size: 11)).foregroundStyle(UI.textDim)
            } else {
                ForEach(parts, id: \.mpn) { p in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(UI.text)
                            Text("\(p.mpn) · \(p.manufacturer) · \(Int(p.widthMM))×\(Int(p.heightMM))mm · \(p.kind)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(UI.textDim)
                        }
                        Spacer()
                        Button {
                            _ = CustomPartsStore.shared.remove(matching: p.mpn)
                            tick += 1
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: 0xFF453A))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var memorySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Learned Preferences (\(SilliMemory.facts.count))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(UI.text)
                Spacer()
                if !SilliMemory.facts.isEmpty {
                    Button("Clear all") {
                        SilliMemory.clear()
                        tick += 1
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(hex: 0xFF453A))
                }
            }
            let facts = SilliMemory.facts
            if facts.isEmpty {
                Text("Nothing learned yet. Teach silli in chat: \"remember always use ESP32-S3\".")
                    .font(.system(size: 11)).foregroundStyle(UI.textDim)
            } else {
                ForEach(facts, id: \.self) { fact in
                    HStack(spacing: 10) {
                        Image(systemName: "brain")
                            .font(.system(size: 11))
                            .foregroundStyle(UI.accent)
                        Text(fact)
                            .font(.system(size: 12))
                            .foregroundStyle(UI.textSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            _ = SilliMemory.forget(matching: fact)
                            tick += 1
                        } label: {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(UI.textDim)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(UI.field, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            let _ = tick // re-render after mutations (stores are non-observable)
        }
    }
}
