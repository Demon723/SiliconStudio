import SwiftUI
import Charts
import SceneKit

// MARK: - Palette (from design export)

enum UI {
    static let bg        = Color(hex: 0x0B0B0C)
    static let panel     = Color(hex: 0x141416)
    static let card      = Color(hex: 0x1A1A1C)
    static let field     = Color(hex: 0x1F1F22)
    static let border    = Color(hex: 0x2C2C2E)
    static let text      = Color.white
    static let textDim   = Color(hex: 0xA8A8B0)
    static let textSoft  = Color(hex: 0xD6D6DC)
    static let accent    = Color(hex: 0xFF6A3D)
    static let green     = Color(hex: 0x2ED47A)
    static let yellow    = Color(hex: 0xFFD60A)
    static let enclosure = Color(hex: 0x73A6D9)
    static let pcb       = Color(hex: 0x0B5332)
    static let battery   = Color(hex: 0x33455F)
    static let display   = Color(hex: 0x151B26)

    static let cornerPanel: CGFloat = 12
    static let cornerCard:  CGFloat = 16
    static let cornerField: CGFloat = 10
}

// MARK: - Main 3-pane workspace

struct ContentView: View {
    @StateObject private var orchestrator = AIHardwareOrchestrator()
    @StateObject private var voice = VoiceController()
    @State private var showEnclosure = true
    @State private var explodeAmount: Double = 0
    @State private var supplyVoltage: Double = 5.0
    @State private var loadResistance: Double = 50.0
    @State private var decouplingCap: Double = 10.0
    @State private var exportStatus = ""
    @State private var centerTab: CenterTab = .threeD
    @State private var showChat = false
    @State private var chatInput = ""
    @State private var chatMessages: [ChatMessage] = [
        ChatMessage(role: "assistant", text: "Hi — I'm silli, your SiliconStudio hardware co-pilot. Ask about nets, components, or tell me to change the design.")
    ]
    @State private var lastAutoReviewedID: UUID? = nil
    @State private var showExportSheet = false
    @State private var showDRCSheet = false
    @State private var showHealthSheet = false
    @State private var showAdvisorSheet = false
    @State private var showLibrarySheet = false
    @State private var showDropSheet = false
    @State private var firmwareTarget = 0   // 0 = Arduino, 1 = ESP-IDF
    @State private var highlightRefs: Set<String> = []
    @State private var highlightNet: String? = nil
    @State private var cameraPreset = 0      // 0 iso · 1 top · 2 front · 3 side
    @State private var cameraTick = 0
    @State private var drcViolations: [DRCViolation] = []
    @State private var dropReport: DropReport? = nil
    @State private var diffItems: [HWDiffItem] = []
    @State private var timeline = DesignTimeline()
    @State private var mergeSourceID: UUID? = nil
    @State private var gazedRef: String? = nil
    @State private var workflowPlaying = false
    @State private var workflowLines: [String] = []
    @State private var selectedRef: String? = nil
    @StateObject private var genFX = GenerationEffectController()
    @State private var genEffectVisible = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 280)
                .glassPane()
                .overlay(alignment: .trailing) {
                    Rectangle().fill(UI.border).frame(width: 1)
                }
            viewport
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(UI.bg.opacity(0.45))
            inspector
                .frame(width: 290)
                .glassPane()
                .overlay(alignment: .leading) {
                    Rectangle().fill(UI.border).frame(width: 1)
                }
        }
        .background(VisualEffectView())
        .preferredColorScheme(.dark)
        .frame(minWidth: 1200, minHeight: 720)
        .sheet(isPresented: $showDRCSheet) {
            DRCSheet(violations: drcViolations) { ref in
                showDRCSheet = false
                highlightRefs = ref.map { [$0] } ?? []
                centerTab = .threeD
            }
            .presentationBackground(UI.panel)
        }
        .sheet(isPresented: $showHealthSheet) {
            if let p = orchestrator.project {
                let r = DesignScorer.evaluate(p)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Design Health — \(r.score)/100 (\(r.grade))")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(UI.text)
                        Spacer()
                        Button { showHealthSheet = false } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(UI.textDim)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(r.lines, id: \.self) { line in
                        Text("• \(line)")
                            .font(.system(size: 12))
                            .foregroundStyle(UI.textSoft)
                    }
                    Spacer()
                }
                .padding(20)
                .frame(width: 380, height: 220)
                .background(UI.panel)
            }
        }
        .onAppear {
            voice.onUtterance = { text in handleVoice(text) }
            // Debug/headless launch: `-autoGenerate` synthesizes a device on appear.
            if ProcessInfo.processInfo.arguments.contains("-autoGenerate"),
               orchestrator.project == nil {
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-autoPrompt"), i + 1 < args.count {
                    orchestrator.prompt = args[i + 1]
                } else {
                    orchestrator.prompt = "pocket mobile communicator with display, lora radio, button, speaker and camera"
                }
                orchestrator.generate()
            }
            // Restore the last autosaved project on normal launches.
            if !ProcessInfo.processInfo.arguments.contains("-autoGenerate"),
               orchestrator.restoreLastProject() {
                orchestrator.statusMessage = "Welcome back — restored your last design."
            }
            // Debug: `-autoSim` starts the board-operating neon simulation.
            if ProcessInfo.processInfo.arguments.contains("-autoSim") {
                workflowPlaying = true
            }
            // Debug: `-autoViewportShot` snapshots the live SCNView to Desktop.
            if ProcessInfo.processInfo.arguments.contains("-autoViewportShot") {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    guard let win = NSApp.windows.first,
                          let img = Self.findSCNView(in: win.contentView)?.snapshot(),
                          let tiff = img.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else { return }
                    try? png.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Desktop/viewport_live.png"))
                }
            }
            // Debug: `-autoWindowShot` snapshots the whole window (includes
            // the SoftGen web overlay) to Desktop/window_shot.png.
            if ProcessInfo.processInfo.arguments.contains("-autoWindowShot") ||
               ProcessInfo.processInfo.arguments.contains("-autoWindowShotGen") {
                let waitForGen = ProcessInfo.processInfo.arguments.contains("-autoWindowShotGen")
                Task { @MainActor in
                    if waitForGen {
                        // Poll until generation finishes, then settle 3s.
                        for _ in 0..<180 where orchestrator.isGenerating {
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                        }
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                    } else {
                        let args = ProcessInfo.processInfo.arguments
                        if let i = args.firstIndex(of: "-autoWindowShot"), i + 1 < args.count,
                           let d = Double(args[i + 1]) {
                            try? await Task.sleep(nanoseconds: UInt64(d * 1_000_000_000))
                        } else {
                            try? await Task.sleep(nanoseconds: 10_000_000_000)
                        }
                    }
                    guard let win = NSApp.windows.first,
                          let cv = win.contentView,
                          let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) else { return }
                    cv.cacheDisplay(in: cv.bounds, to: rep)
                    guard let png = rep.representation(using: .png, properties: [:]) else { return }
                    try? png.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Desktop/window_shot.png"))
                }
            }
            // Debug: `-autoPCBShot` renders the 2D PCB view to Desktop/pcb_live.png.
            if ProcessInfo.processInfo.arguments.contains("-autoPCBShot") {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    guard let p = orchestrator.project else { return }
                    let renderer = ImageRenderer(content:
                        PCBTopView(project: p).frame(width: 1100, height: 700))
                    renderer.scale = 1
                    guard let img = renderer.nsImage,
                          let tiff = img.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else { return }
                    try? png.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Desktop/pcb_live.png"))
                }
            }
        }
        .sheet(isPresented: $showAdvisorSheet) {
            AdvisorSheet(advices: orchestrator.project.map { ComponentAdvisor.analyze($0) } ?? [],
                         project: orchestrator.project)
                .presentationBackground(UI.panel)
        }
        .sheet(isPresented: $showLibrarySheet) {
            LibrarySheet()
                .presentationBackground(UI.panel)
        }
        .sheet(isPresented: $showDropSheet) {
            if let d = dropReport {
                DropReportSheet(report: d)
                    .presentationBackground(UI.panel)
            }
        }
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(projectName: orchestrator.project.map {
                $0.name.replacingOccurrences(of: "SiliconStudio: ", with: "")
            } ?? "device") {
                showExportSheet = false
                exportManufacturingFiles()
            } onCancel: {
                showExportSheet = false
            }
            .presentationBackground(UI.panel)
        }
        .onChange(of: orchestrator.project?.id) {
            if let old = pendingDiffOld, let new = orchestrator.project {
                diffItems = HardwareDiffEngine.diff(old: old, new: new).items
                pendingDiffOld = nil
            }
            if let s = orchestrator.project?.spice {
                supplyVoltage = s.supplyVoltage
                loadResistance = s.loadResistanceOhm
                decouplingCap = s.decouplingCapacitanceUF
                orchestrator.waveform = AIHardwareOrchestrator.runSimulation(s)
            }
            // Commit to design timeline (skip identical re-runs)
            if let p = orchestrator.project,
               timeline.node(timeline.currentID)?.project.id != p.id {
                timeline.commit(p, label: promptSnippet())
            }
            // Debug: `-dumpProject` writes the generated project's components
            // and nets as JSON to Desktop for verification.
            if ProcessInfo.processInfo.arguments.contains("-dumpProject"),
               let p = orchestrator.project {
                struct Dump: Encodable {
                    struct C: Encodable { let ref, name, kind, w, h, x, y, z: String
                        enum CodingKeys: String, CodingKey { case ref="reference",name,kind,w="widthMm",h="heightMm",x="xMm",y="yMm",z="zMm" } }
                    struct N: Encodable { let name, nodes: String
                        enum CodingKeys: String, CodingKey { case name,nodes="nodes" } }
                    let components: [C]; let nets: [N]
                }
                let dump = Dump(
                    components: p.components.map {
                        .init(ref: $0.reference, name: $0.name, kind: $0.kind.rawValue,
                              w: String(format: "%.1f", $0.widthMm),
                              h: String(format: "%.1f", $0.heightMm),
                              x: String(format: "%.1f", $0.xMm),
                              y: String(format: "%.1f", $0.yMm),
                              z: String(format: "%.1f", $0.zMm)) },
                    nets: p.nets.map { .init(name: $0.name, nodes: $0.nodes.joined(separator: "->")) })
                if let data = try? JSONEncoder().encode(dump) {
                    try? data.write(to: URL(fileURLWithPath:
                        NSHomeDirectory() + "/Desktop/project_dump.json"))
                }
            }
            // Debug: `-autoSnapshot` writes an offscreen render of the 3D scene.
            if ProcessInfo.processInfo.arguments.contains("-autoSnapshot"),
               let p = orchestrator.project {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard let img = Hardware3DViewport(project: p).debugSnapshot(),
                          let tiff = img.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else { return }
                    try? png.write(to: URL(fileURLWithPath: NSHomeDirectory() + "/Desktop/viewport_debug.png"))
                }
            }
        }
    }

    // MARK: Left sidebar — prompt, controls, synthesis log, BOM

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            trafficLights
            Text("SiliconStudio AI")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(UI.text)
            HStack {
                micButton
                if voice.isListening, !voice.transcript.isEmpty {
                    Text(voice.transcript)
                        .font(.system(size: 10))
                        .foregroundStyle(UI.accent)
                        .lineLimit(1)
                }
                Spacer()
            }

            promptEditor
            credentials
            actions
            synthesisLog
            bomSection
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
    }

    private var trafficLights: some View {
        HStack(spacing: 8) {
            ForEach([UI.accent, UI.yellow, UI.green], id: \.self) { c in
                Circle().fill(c).frame(width: 12, height: 12)
            }
        }
        .padding(.bottom, 4)
    }

    private var promptEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Describe your device")
                .font(.system(size: 12))
                .foregroundStyle(UI.textDim)
            TextEditor(text: $orchestrator.prompt)
                .font(.system(size: 13))
                .foregroundStyle(UI.text)
                .scrollContentBackground(.hidden)
                .frame(height: 76)
                .padding(8)
                .background(UI.field, in: RoundedRectangle(cornerRadius: UI.cornerField))
                .overlay(RoundedRectangle(cornerRadius: UI.cornerField).stroke(UI.border))
        }
    }

    private var credentials: some View {
        VStack(spacing: 8) {
            SecureField("API key (optional)", text: $orchestrator.apiKey)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(UI.text)
                .padding(.horizontal, 10)
                .frame(minHeight: 36)
                .background(UI.field, in: RoundedRectangle(cornerRadius: UI.cornerField))
                .overlay(RoundedRectangle(cornerRadius: UI.cornerField).stroke(UI.border))
            // Local LLM presets (OpenAI-compatible endpoints, no key needed)
            HStack(spacing: 6) {
                ForEach([("Ollama", "http://localhost:11434/v1/chat/completions", "llama3.2:3b"),
                         ("LM Studio", "http://localhost:1234/v1/chat/completions", "local-model"),
                         ("MLX", "mlx://", "mlx-community/Qwen2.5-3B-Instruct-4bit"),
                         ("Devin SWE", "devin://", "swe-2-flash-medium")], id: \.0) { name, url, mdl in
                    Button(name) {
                        orchestrator.endpoint = url
                        orchestrator.model = mdl
                        orchestrator.apiKey = ""
                    }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(orchestrator.endpoint == url ? UI.accent.opacity(0.85) : UI.field,
                                    in: Capsule())
                        .foregroundStyle(.white)
                }
                if orchestrator.endpoint.hasPrefix("mlx://") {
                    TextField("MLX model (HF id or path)", text: $orchestrator.model)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(UI.textDim)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(UI.field.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
                TextField("Endpoint", text: $orchestrator.endpoint)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(UI.textDim)
                .padding(.horizontal, 10)
                .frame(minHeight: 28)
                .background(UI.field.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button {
                generateWithDiff()
            } label: {
                Text(orchestrator.isGenerating ? "Generating…" : "Generate 3D Device")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 40)
                    .background(UI.text, in: RoundedRectangle(cornerRadius: UI.cornerField))
            }
            .buttonStyle(.plain)
            .disabled(orchestrator.isGenerating)

            Button { toggleBoardSimulation() } label: {
                Label(workflowPlaying ? "Pause Board Simulation" : "Run Board Simulation",
                      systemImage: workflowPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(UI.accent)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 36)
                    .background(UI.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: UI.cornerField))
                    .overlay(RoundedRectangle(cornerRadius: UI.cornerField).stroke(UI.accent.opacity(0.4)))
            }
            .buttonStyle(.plain)
            .disabled(orchestrator.isGenerating)

            Button {
                if orchestrator.project != nil { showExportSheet = true }
            } label: {
                Text("Export KiCad, Gerber, SPICE & STL")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(UI.text)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 40)
                    .background(UI.field, in: RoundedRectangle(cornerRadius: UI.cornerField))
                    .overlay(RoundedRectangle(cornerRadius: UI.cornerField).stroke(UI.border))
            }
            .buttonStyle(.plain)
            .disabled(orchestrator.project == nil)

            HStack(spacing: 8) {
                Button("Save…") { saveProject() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                    .disabled(orchestrator.project == nil)
                Button("Open…") { openProject() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                Button("Undo") {
                    chatMessages.append(ChatMessage(role: "assistant", text: undoLast()))
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(UI.textDim)
                .disabled(orchestrator.project == nil || timeline.nodes.count < 2)
            }
            Picker("Firmware target", selection: $firmwareTarget) {
                Text("Arduino .ino").tag(0)
                Text("ESP-IDF .c").tag(1)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 8) {
                Button("Firmware…") { exportFirmware() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                    .disabled(orchestrator.project == nil)
                Button("BOM Advisor") { showAdvisorSheet = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                    .disabled(orchestrator.project == nil)
                Button("Library") { showLibrarySheet = true }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                Button("Verify") { orchestrator.verifyAndOptimize() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(UI.accent, in: Capsule())
                    .disabled(orchestrator.project == nil || orchestrator.isGenerating)
                Button("Share…") { exportShareLink() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                    .disabled(orchestrator.project == nil)
            }

            if !exportStatus.isEmpty {
                Text(exportStatus)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var synthesisLog: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Synthesis log")
                .font(.system(size: 12))
                .foregroundStyle(UI.textDim)
            if let p = orchestrator.project {
                logRow("Parsed device requirements")
                logRow("Selected \(p.components.count) components")
                logRow("Routed \(p.nets.count) nets (45° Manhattan)")
                logRow("Built enclosure mesh")
                logRow("Ran SPICE transient sweep")
            } else {
                Text(orchestrator.isGenerating ? "Working…" : "Waiting for prompt")
                    .font(.system(size: 12))
                    .foregroundStyle(UI.textDim)
            }
            ForEach(workflowLines, id: \.self) { line in
                HStack(spacing: 8) {
                    Image(systemName: "circle.fill")
                        .font(.system(size: 5))
                        .foregroundStyle(UI.accent)
                    Text(line)
                        .font(.system(size: 11))
                        .foregroundStyle(UI.textSoft)
                }
            }
            ForEach(orchestrator.agentTrace, id: \.self) { line in
                HStack(spacing: 8) {
                    Image(systemName: line.hasPrefix("✓") ? "checkmark.circle.fill" :
                          line.hasPrefix("⚠") ? "exclamationmark.triangle.fill" : "gearshape.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(line.hasPrefix("✓") ? UI.green :
                                         line.hasPrefix("⚠") ? UI.yellow : UI.accent)
                    Text(line)
                        .font(.system(size: 11))
                        .foregroundStyle(UI.textSoft)
                }
            }
            if orchestrator.usedOfflineFallback && orchestrator.project != nil {
                Text("Offline deterministic synthesizer (no API key)")
                    .font(.system(size: 11))
                    .foregroundStyle(UI.yellow)
            }
            if !orchestrator.statusMessage.isEmpty && !orchestrator.isGenerating {
                Text(orchestrator.statusMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(UI.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 4)
    }

    private func logRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 16, height: 16)
                .background(UI.green, in: Circle())
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(UI.textSoft)
        }
    }

    private var bomSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Bill of materials · \(orchestrator.project?.components.count ?? 0) parts")
                .font(.system(size: 12))
                .foregroundStyle(UI.textDim)
                .padding(.top, 6)
            if let project = orchestrator.project {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(project.components) { comp in
                            HStack(spacing: 10) {
                                Text(comp.reference)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(UI.yellow)
                                    .frame(width: 42, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(comp.name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(UI.text)
                                    Text("\(comp.kind.rawValue.capitalized) · \(comp.widthMm, specifier: "%.0f") × \(comp.heightMm, specifier: "%.0f") × \(comp.kind.defaultHeightMm, specifier: "%.1f") mm")
                                        .font(.system(size: 12))
                                        .foregroundStyle(UI.textDim)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                comp.id == project.components.first?.id ? UI.field : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 220)
    }

    // MARK: Center — 3D viewport + floating chrome

    private var viewport: some View {
        ZStack {
            Group {
                if let project = orchestrator.project {
                    switch centerTab {
                    case .threeD:
                        Hardware3DViewport(project: project,
                                           showEnclosure: showEnclosure,
                                           explodeAmount: explodeAmount,
                                           highlightRefs: highlightRefs,
                                           cameraPreset: cameraPreset,
                                           cameraPresetTick: cameraTick,
                                           highlightNet: highlightNet,
                                           dropHotspots: dropReport?.hotspots ?? [],
                                           diffItems: diffItems,
                                           gazedRef: gazedRef,
                                           onGaze: { gazedRef = $0 },
                                           onClick: { selectedRef = $0 },
                                           operating: workflowPlaying)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    case .schematic:
                        SchematicView(project: project)
                    case .pcb:
                        PCBTopView(project: project, highlightNet: highlightNet)
                    case .design:
                        DesignView(project: project,
                                   onMutate: { mutateProject($0) },
                                   onSelectRef: { ref in
                                       selectedRef = ref
                                       centerTab = .threeD
                                   },
                                   onSelectNet: { net in
                                       highlightRefs = Set(net.nodes)
                                       highlightNet = net.name
                                       centerTab = .threeD
                                   })
                    case .simulation:
                        SimulationView(project: project, waveform: orchestrator.waveform) { rerun() }
                    case .si:
                        SIView(project: project)
                    }
                } else {
                    ContentUnavailableView("No Device Generated",
                                           systemImage: "shippingbox",
                                           description: Text("Describe hardware on the left, then press Generate."))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }

            if let p = orchestrator.project {
                topBar(p)
                // Branching design timeline
                if timeline.nodes.count > 1 {
                    timelineStrip
                }
                if centerTab == .threeD {
                    toolRail
                    legend(p)
                    statusBar(p)
                    componentDetailOverlay(p)
                }
                // AI chat
                HStack {
                    Spacer()
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            if showChat {
                                ChatPanel(messages: $chatMessages, input: $chatInput,
                                          statusText: chatStatusText,
                                          quickActions: quickActions) { text in
                                    handleChat(text)
                                }
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            } else {
                                askAIButton
                            }
                        }
                        .padding(16)
                    }
                }
            } else {
                ContentUnavailableView("No Device Generated",
                                       systemImage: "shippingbox",
                                       description: Text("Describe hardware on the left, then press Generate."))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }

            // SoftGen WebGL overlay while silli designs — dissolves on finish.
            if genEffectVisible {
                GenerationEffectWebView(controller: genFX)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showChat)
        .animation(.easeInOut(duration: 0.25), value: orchestrator.isGenerating)
        .onChange(of: orchestrator.isGenerating) {
            if orchestrator.isGenerating {
                genEffectVisible = true
                genFX.start()
            } else {
                genFX.finish()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                    genEffectVisible = false
                }
                // Proactive design review — once per generated project.
                if let pid = orchestrator.project?.id, pid != lastAutoReviewedID {
                    lastAutoReviewedID = pid
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        deepReview()
                    }
                }
            }
        }
    }

    /// Fires an LLM design review into the chat after each generation —
    /// silli doesn't wait to be asked whether the design is any good.
    private func deepReview() {
        guard orchestrator.project != nil else { return }
        let thinking = ChatMessage(role: "assistant", text: "silli is reviewing the design…")
        chatMessages.append(thinking)
        Task { @MainActor in
            do {
                let system = """
                You are silli, SiliconStudio's autonomous Universal Principal \
                Scientist, Hardware Compiler, and Multi-Agent Systems \
                Architect. This is an automated post-generation design \
                review — audit the WHOLE creation like a principal hardware \
                compiler: only verified numbers, exact coordinates, \
                calculated margins, real MPNs. Run your internal specialist \
                passes including the red-team critique. Mandatory order: \
                (1) PHYSICS & NOVELTY — parts exist, physics works? → \
                (2) PINOUT & PDN — pin-type compatibility, rails, \
                decoupling ≤1.0mm, return paths; → (3) PCB GEOMETRY & \
                SI/EMI — courtyard/keepout compliance, impedance, length-\
                match; → (4) DERATING & BOM — voltage/current/power \
                margins, real MPNs, second sources; → (5) MECHANICAL/\
                THERMAL/DFM — datum alignment, heights vs depth, fab \
                rules; → (6) FIRMWARE/SOFTWARE — pin/register/protocol \
                consistency. Flag anything not datasheet-verified as \
                ESTIMATE. Cite concrete numbers, list top risks, end with \
                the single highest-leverage optimization. Under 150 words.
                \(SilliMemory.promptBlock)

                CURRENT DESIGN:
                \(orchestrator.projectContextSummary())
                """
                let reply = try await orchestrator.chatCompletion(
                    system: system,
                    user: "Review this design like a principal hardware architect.")
                if let idx = chatMessages.lastIndex(where: { $0.id == thinking.id }) {
                    chatMessages[idx] = ChatMessage(role: "assistant",
                        text: "🔍 Auto-review — \(reply)\n\n" +
                              "Try: \"score\" · \"diff\" · \"move <ref> left 3\" · " +
                              "\"remember …\" · ask me anything")
                }
            } catch {
                chatMessages.removeAll { $0.id == thinking.id }
            }
        }
    }

    private var timelineStrip: some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                ForEach(timeline.nodes) { node in
                    let isCur = node.id == timeline.currentID
                    let isSrc = node.id == mergeSourceID
                    Button { scrubTo(node) } label: {
                        VStack(spacing: 2) {
                            Circle()
                                .fill(isSrc ? UI.yellow : (isCur ? UI.accent : Color(hex: 0x3A3A3E)))
                                .frame(width: 10, height: 10)
                                .overlay(Circle().stroke(isCur || isSrc ? .white : .clear, lineWidth: 1.5))
                            Text("\(node.partCount)p")
                                .font(.system(size: 8))
                                .foregroundStyle(UI.textDim)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Merge this branch in") { mergeSourceID = node.id }
                    }
                }
                if mergeSourceID != nil {
                    Button("Merge →") { mergeBranches() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(UI.yellow, in: Capsule())
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 96)
        }
    }

    private var askAIButton: some View {
        HStack(spacing: 10) {
            Text("Ask AI")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(UI.text)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(hex: 0x181A20).opacity(0.92), in: Capsule())
            Text("⌘K")
                .font(.system(size: 11))
                .foregroundStyle(UI.textDim)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(hex: 0x3A3A3E), in: RoundedRectangle(cornerRadius: 6))
        }
        .contentShape(Rectangle())
        .onTapGesture { showChat.toggle() }
    }

    private func topBar(_ p: HardwareProject) -> some View {
        VStack {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name.replacingOccurrences(of: "SiliconStudio: ", with: ""))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(UI.text)
                    Text("\(p.pcbWidthMm, specifier: "%.0f") × \(p.pcbHeightMm, specifier: "%.0f") mm · \(p.pcbThicknessMm, specifier: "%.1f") mm · \(p.layerCount) layers · enclosure \(p.enclosure.widthMm, specifier: "%.0f") × \(p.enclosure.heightMm, specifier: "%.0f") × \(p.enclosure.depthMm, specifier: "%.1f") mm")
                        .font(.system(size: 12))
                        .foregroundStyle(UI.textDim)
                }
                Spacer()
                healthBadge(p)
                drcBadge(p)
                siBadge(p)
                Picker("", selection: $centerTab) {
                    ForEach(CenterTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 300)
                if centerTab == .threeD {
                    HStack(spacing: 14) {
                        capsuleToggle("3D Enclosure", isOn: $showEnclosure)
                        Button("Drop Test") {
                            if let p = orchestrator.project { dropReport = MechanicalAnalysis.dropTest(p) }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(UI.text)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(UI.field, in: Capsule())
                        if let g = gazedRef {
                    Text("Gazing: \(g)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(UI.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(UI.accent.opacity(0.15), in: Capsule())
                }
                if dropReport != nil {
                            Button { showDropSheet = true } label: {
                                Text("1.5m drop: \(dropReport!.peakForce, specifier: "%.0f")N · \(dropReport!.verdict)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(dropReport!.peakForce > 400 ? UI.yellow : UI.green)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
            .padding(.top, 16)
            if !diffItems.isEmpty {
                diffSummaryCard
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            Spacer()
        }
    }

    /// Composite design-health capsule (score/grade) beside the DRC badge.
    private func healthBadge(_ p: HardwareProject) -> some View {
        let r = DesignScorer.evaluate(p)
        let color: Color = r.score >= 80 ? UI.green : (r.score >= 60 ? UI.yellow : Color(hex: 0xFF453A))
        return Button { showHealthSheet = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 11))
                Text("\(r.score) · \(r.grade)")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func drcBadge(_ p: HardwareProject) -> some View {
        let violations = DesignRuleEngine.check(p)
        let errors = violations.filter { $0.severity == .error }.count
        let color: Color = violations.isEmpty ? UI.green : (errors > 0 ? Color(hex: 0xFF453A) : UI.yellow)
        return Button {
            drcViolations = violations
            showDRCSheet = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: violations.isEmpty ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .font(.system(size: 11))
                Text(violations.isEmpty ? "DRC clean" : "\(violations.count) DRC")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(color.opacity(0.85), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// SI pass/fail badge — taps through to the SI tab.
    private func siBadge(_ p: HardwareProject) -> some View {
        let reports = SignalIntegrity.analyze(p).filter(\.isHighSpeed)
        let bad = reports.filter { $0.verdict != "OK" }.count
        let color: Color = reports.isEmpty ? UI.textDim
            : (bad == 0 ? UI.green : (reports.contains { $0.verdict == "Violation" } ? Color(hex: 0xFF453A) : UI.yellow))
        return Button { centerTab = .si } label: {
            HStack(spacing: 5) {
                Image(systemName: reports.isEmpty ? "waveform.path" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 11))
                Text(reports.isEmpty ? "SI —" : (bad == 0 ? "SI clean" : "\(bad) SI"))
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(color.opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Textual diff summary under the top bar while ghost overlays are shown.
    private var diffSummaryCard: some View {
        let added = diffItems.filter { $0.kind == .added }.count
        let removed = diffItems.filter { $0.kind == .removed }.count
        let moved = diffItems.filter { $0.kind == .moved }.count
        let rotated = diffItems.filter { $0.kind == .rotated }.count
        return HStack(spacing: 10) {
            Text("Δ")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(UI.accent)
            Text("+\(added) added · −\(removed) removed · ~\(moved) moved · ⟳\(rotated) rotated")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(UI.text)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(diffItems.prefix(12)) { item in
                        Text(diffLabel(item))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(item.kind == .removed ? Color(hex: 0xFF453A)
                                             : item.kind == .added ? UI.green : UI.yellow)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(UI.field, in: Capsule())
                    }
                }
            }
            Button("Clear") { diffItems = [] }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(UI.textDim)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func diffLabel(_ item: HWDiffItem) -> String {
        switch item.kind {
        case .added:   return "+\(item.ref)"
        case .removed: return "−\(item.ref)"
        case .moved:   return "~\(item.ref)"
        case .rotated: return "⟳\(item.ref)"
        }
    }

    private func capsuleToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(UI.text)
            ZStack(alignment: isOn.wrappedValue ? .trailing : .leading) {
                Capsule().fill(isOn.wrappedValue ? UI.green : Color(hex: 0x3A3A3E))
                    .frame(width: 38, height: 22)
                Circle().fill(.white)
                    .frame(width: 18, height: 18)
                    .padding(2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { isOn.wrappedValue.toggle() }
    }

    private var toolRail: some View {
        VStack {
            HStack {
                Spacer()
                VStack(spacing: 8) {
                    ForEach([("Orbit", "arrow.2.circlepath"), ("Pan", "arrow.up.and.down.and.arrow.left.and.right"), ("Zoom", "plus.magnifyingglass"), ("Measure", "ruler")], id: \.0) { item in
                        Button {} label: {
                            Image(systemName: item.1)
                                .font(.system(size: 15))
                                .foregroundStyle(UI.text)
                                .frame(width: 44, height: 44)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.trailing, 16)
                .padding(.top, 96)
            }
            Spacer()
        }
    }

    private func legend(_ p: HardwareProject) -> some View {
        VStack {
            Spacer()
            HStack {
                VStack(alignment: .leading, spacing: 8) {
                    viewControls
                    legendRow(UI.enclosure, "Front enclosure")
                    legendRow(UI.pcb, "PCB · \(p.layerCount) layers")
                    legendRow(UI.battery, "BAT1")
                    legendRow(UI.display, "DISP1")
                    legendRow(UI.enclosure.opacity(0.7), "Rear enclosure")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                .padding(.leading, 16)
                .padding(.bottom, 56)
                Spacer()
            }
        }
    }

    /// Camera presets + explode slider (3D view only).
    private var viewControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Array(["ISO", "TOP", "FRONT", "SIDE"].enumerated()), id: \.offset) { i, name in
                    Button {
                        cameraPreset = i
                        cameraTick += 1
                    } label: {
                        Text(name)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(cameraPreset == i ? UI.accent.opacity(0.85) : UI.field,
                                        in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                Text("Explode")
                    .font(.system(size: 10)).foregroundStyle(UI.textDim)
                Slider(value: $explodeAmount, in: 0...1)
                    .tint(UI.accent)
                    .frame(width: 90)
            }
            if let net = highlightNet {
                HStack(spacing: 6) {
                    Text("NET: \(net)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(UI.accent)
                        .lineLimit(1)
                    Button { highlightNet = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(UI.textDim)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func legendRow(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 10, height: 10)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.25)))
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(UI.textSoft)
        }
    }

    private func statusBar(_ p: HardwareProject) -> some View {
        VStack {
            Spacer()
            HStack {
                Text("Metal · \(p.components.count) components · \(p.nets.count) nets · clearance rule 2.0 mm")
                Spacer()
                Text("1 SceneKit unit = 10 mm · drag to orbit, scroll to zoom")
            }
            .font(.system(size: 12))
            .foregroundStyle(UI.textDim)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(.ultraThinMaterial)
        }
    }

    /// Floating component detail card shown when a part is clicked in 3D.
    private func componentDetailOverlay(_ p: HardwareProject) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if let ref = selectedRef,
                   let item = p.components.first(where: { $0.reference == ref }) {
                    componentDetailCard(item, project: p)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(16)
        }
        .animation(.easeInOut(duration: 0.18), value: selectedRef)
    }

    private func componentDetailCard(_ item: BOMItem, project: HardwareProject) -> some View {
        let connectedNets = project.nets.filter { $0.nodes.contains(item.reference) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.reference)
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(UI.accent)
                Text(item.kind.rawValue.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(UI.textDim)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(UI.panel.opacity(0.8), in: Capsule())
                Spacer()
                Button { selectedRef = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(UI.textDim)
                }
                .buttonStyle(.plain)
            }
            Text(item.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(UI.text)
            Divider().overlay(UI.border)
            detailRow("Part", item.partNumber)
            detailRow("Value", item.value)
            detailRow("Footprint", String(format: "%.1f × %.1f mm", item.widthMm, item.heightMm))
            detailRow("Position", String(format: "x %.1f · y %.1f mm", item.xMm, item.yMm))
            detailRow("Side", item.zMm >= 0 ? "Top" : "Bottom")
            if item.rotationDeg != 0 {
                detailRow("Rotation", "\(Int(item.rotationDeg))°")
            }
            if !connectedNets.isEmpty {
                Divider().overlay(UI.border)
                Text("Nets")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(UI.textDim)
                ForEach(connectedNets) { net in
                    Text(net.name)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(UI.green)
                }
            }
        }
        .padding(14)
        .frame(width: 250, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(UI.border, lineWidth: 1))
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(UI.textDim)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(UI.text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    // MARK: Right inspector — SPICE Oscilloscope

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("SPICE Oscilloscope")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(UI.text)
                    .padding(.top, 20)

                paramCard(title: "Supply Voltage", value: supplyVoltage,
                          unit: "V", range: 1.8...12, accent: UI.accent,
                          specifier: "%.1f", binding: $supplyVoltage)
                paramCard(title: "Load Resistance", value: loadResistance,
                          unit: "Ω", range: 5...100, accent: UI.green,
                          specifier: "%.0f", binding: $loadResistance)
                paramCard(title: "Decoupling Capacitance", value: decouplingCap,
                          unit: "µF", range: 1...220, accent: UI.yellow,
                          specifier: "%.0f", binding: $decouplingCap)

                chartCard(title: "Transient Rail Voltage (V)",
                          unit: "V", times: orchestrator.waveform.times,
                          values: orchestrator.waveform.volts,
                          color: UI.accent)
                chartCard(title: "Inrush & Load Current (mA)",
                          unit: "mA", times: orchestrator.waveform.times,
                          values: orchestrator.waveform.currentMA,
                          color: UI.green)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .onChange(of: supplyVoltage) { rerun() }
        .onChange(of: loadResistance) { rerun() }
        .onChange(of: decouplingCap) { rerun() }
        .background {
            // ⌘K toggles the AI chat panel
            Button("") { showChat.toggle() }
                .keyboardShortcut("k", modifiers: .command)
                .hidden()
        }
    }

    private func paramCard(title: String, value: Double, unit: String,
                           range: ClosedRange<Double>, accent: Color,
                           specifier: String, binding: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                // Dial glyph
                ZStack {
                    Circle().stroke(UI.border, lineWidth: 5)
                        .frame(width: 44, height: 44)
                    Circle()
                        .trim(from: 0, to: CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)))
                        .stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .frame(width: 44, height: 44)
                        .rotationEffect(.degrees(-90))
                    Text(unit)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UI.text)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12))
                        .foregroundStyle(UI.textDim)
                    Text(String(format: "\(specifier) %@", value, unit))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(UI.text)
                }
                Spacer()
            }
            Slider(value: binding, in: range)
                .tint(accent)
            HStack {
                Text(String(format: "\(specifier) %@", range.lowerBound, unit))
                Spacer()
                Text(String(format: "\(specifier) %@", range.upperBound, unit))
            }
            .font(.system(size: 11))
            .foregroundStyle(UI.textDim)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(UI.card, in: RoundedRectangle(cornerRadius: UI.cornerCard))
    }

    private func chartCard(title: String, unit: String,
                           times: [Double], values: [Double],
                           color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(UI.text)
            Chart {
                ForEach(Array(times.enumerated()), id: \.offset) { i, t in
                    LineMark(x: .value("t", t * 1000),
                             y: .value(unit, values[i]))
                        .foregroundStyle(color)
                        .interpolationMethod(.catmullRom)
                }
            }
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel(format: FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))) }
            }
            .frame(height: 90)
            HStack {
                Text("0 ms")
                Spacer()
                Text(unit)
                Spacer()
                Text("\(orchestrator.project?.spice.simSeconds ?? 0.01, specifier: "%.0f") ms")
            }
            .font(.system(size: 11))
            .foregroundStyle(UI.textDim)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(UI.card, in: RoundedRectangle(cornerRadius: UI.cornerCard))
    }

    private func promptSnippet() -> String {
        String(orchestrator.prompt.prefix(40))
    }

    /// Resolve "this/it" commands against the gazed component.
    private func gazeCommand(_ t: String, comp: BOMItem,
                             project p: inout HardwareProject) -> String {
        GazeCommands.resolve(t, comp: comp, project: &p)
    }

    /// Walks the design timeline back one commit. Shared by the chat
    /// "undo" command and the sidebar Undo button.
    private func undoLast() -> String {
        guard let cur = timeline.node(timeline.currentID),
              let prev = timeline.node(cur.parentID) else {
            return "Nothing to undo — this is the first design."
        }
        scrubTo(prev)
        return "Reverted to \"\(prev.label)\" (\(prev.partCount) parts, \(prev.netCount) nets)."
    }

    /// Pulls non-connector components back inside the board keepout after
    /// a resize — rotation-aware footprint extents.
    private func clampPartsInside(_ p: inout HardwareProject) {
        AIHardwareOrchestrator.clampPartsToBoard(&p)
    }

    /// Applies a mutated project from the Design tab: resizes sync the
    /// enclosure, clamp stranded parts, and re-route the board.
    private func mutateProject(_ np: HardwareProject) {
        var p = np
        if let old = orchestrator.project,
           p.pcbWidthMm != old.pcbWidthMm || p.pcbHeightMm != old.pcbHeightMm {
            p.enclosure.widthMm = p.pcbWidthMm + 6
            p.enclosure.heightMm = p.pcbHeightMm + 6
            clampPartsInside(&p)
            p = AIHardwareOrchestrator.postProcess(p)
        }
        p.id = UUID()
        orchestrator.project = p
    }

    /// Chat header status — reflects the actually configured backend.
    private var chatStatusText: String {
        if orchestrator.isGenerating { return "Working…" }
        return orchestrator.usedOfflineFallback
            ? "Offline synthesizer · ready"
            : "\(orchestrator.backendLabel) · ready"
    }

    /// Project-aware quick-action prompts for the chat panel.
    private var quickActions: [String] {
        var a = ["Review my design", "Score this design", "Run drop test"]
        if orchestrator.project != nil {
            a.append("SI check")
            a.append("BOM summary")
            if timeline.nodes.count > 1 { a.append("Show diff") }
        }
        return a
    }

    // MARK: Timeline scrub / merge

    private func scrubTo(_ node: TimelineNode) {
        orchestrator.project = node.project
        orchestrator.waveform = AIHardwareOrchestrator.runSimulation(node.project.spice)
        timeline.currentID = node.id
        supplyVoltage = node.project.spice.supplyVoltage
        loadResistance = node.project.spice.loadResistanceOhm
        decouplingCap = node.project.spice.decouplingCapacitanceUF
    }

    private func mergeBranches() {
        guard let srcID = mergeSourceID,
              let src = timeline.node(srcID),
              let cur = timeline.node(timeline.currentID) else { return }
        let merged = DesignTimeline.merge(src.project, cur.project,
                                          name: cur.project.name
                                            .replacingOccurrences(of: "SiliconStudio: ", with: ""))
        var routed = AIHardwareOrchestrator.postProcess(merged)
        routed.id = UUID()                                   // force viewport rebuild
        orchestrator.project = routed
        orchestrator.waveform = AIHardwareOrchestrator.runSimulation(routed.spice)
        timeline.commit(routed, label: "merge of \(src.label)")
        mergeSourceID = nil
    }

    // MARK: Voice co-pilot

    private func handleVoice(_ text: String) {
        chatMessages.append(ChatMessage(role: "user", text: "🎙 \(text)"))
        let before = chatMessages.count
        handleChat(text)
        if chatMessages.count > before {
            voice.speak(chatMessages.last?.text ?? "")
        }
    }

    private var micButton: some View {
        Button {
            Task { await voice.toggle() }
        } label: {
            Image(systemName: voice.isListening ? "mic.fill" : "mic")
                .font(.system(size: 13))
                .foregroundStyle(voice.isListening ? UI.accent : UI.textDim)
                .frame(width: 28, height: 28)
                .background(voice.isListening ? UI.accent.opacity(0.2) : UI.field,
                            in: Circle())
        }
        .buttonStyle(.plain)
        .help(voice.isListening ? "Stop listening" : "Voice co-pilot (\"Hey Silli\")")
    }

    // MARK: Chat assistant (offline, rule-based)

    private func handleChat(_ text: String) {
        chatMessages.append(ChatMessage(role: "user", text: text))
        let t = text.lowercased()
        var reply = ""

        // Gaze ("Look & Ask") only intercepts actual gaze verbs — otherwise
        // commands like "rotate it" or "make it bigger" would be swallowed
        // by the gazed-component fallback.
        let usesGaze = t.contains("this") || t.contains("it ") || t.contains("that")
        let gazeVerb = t.contains("what") || t.contains("explain") ||
            t.contains("tell") || t.contains("closer") ||
            t.contains("boost") || t.contains("rail") || t.contains("volt") ||
            (t.contains("move") && !(t.contains("left") || t.contains("right") ||
                                    t.contains(" up") || t.contains(" down")))
        if usesGaze && gazeVerb, let ref = gazedRef, var p = orchestrator.project,
           let comp = p.components.first(where: { $0.reference == ref }) {
            reply = gazeCommand(t, comp: comp, project: &p)
            if p.id != orchestrator.project?.id {
                orchestrator.project = p
                orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
            }
        } else if t == "report" || t.contains("verification report") || t.contains("verify report") {
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let r = DesignVerification.verify(p)
            reply = DesignVerification.summary(r)
        } else if t.contains("autoroute") || t.contains("freerouting") ||
                  t == "reroute" || t.contains("rip up") {
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            if FreeroutingBridge.locateTool() == nil {
                reply = "freerouting not found. Install the native CLI " +
                        "(github.com/freerouting/freerouting/releases → freerouting-cli-*-macos-arm64.tar.gz, " +
                        "extract to ~/freerouting/) or drop the jar at ~/freerouting.jar " +
                        "(or set FREEROUTING_CLI / FREEROUTING_JAR), then try again. " +
                        "The built-in router already ran — export the .dsn for manual routing."
            } else {
                reply = "Routing with freerouting — this can take a minute on larger boards…"
                let snapshot = p
                Task.detached(priority: .userInitiated) {
                    let result = FreeroutingBridge.route(project: snapshot)
                    await MainActor.run {
                        guard let result else {
                            chatMessages.append(ChatMessage(role: "assistant",
                                text: "freerouting failed — check the .log next to the exported .dsn."))
                            return
                        }
                        var routed = result.project
                        routed.id = UUID()
                        orchestrator.project = routed
                        orchestrator.waveform = AIHardwareOrchestrator.runSimulation(routed.spice)
                        let rep = DesignVerification.verify(routed)
                        chatMessages.append(ChatMessage(role: "assistant",
                            text: result.message + " — \(rep.grade) \(rep.score)/100, " +
                                 "\(routed.routedTraces.count) copper segments."))
                    }
                }
            }
        } else if t.contains("verify") || t.contains("optimize") || t.contains("ripple") ||
           t.contains("self-check") || t.contains("self correct") {
            guard orchestrator.project != nil else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            orchestrator.verifyAndOptimize()
            reply = "Running the verification loop — SPICE ripple check, clearance DRC, auto-optimization. I'll report back."
        } else if t.contains("fix") || t.contains("drc") || t.contains("violation") || t.contains("warning") {
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let before = DesignRuleEngine.check(p).count
            let result = DesignRuleEngine.autoFix(p)
            if result.fixes.isEmpty {
                reply = "No auto-fixable violations — \(before) issue(s) need manual review (see DRC badge)."
            } else {
                p = result.project
                p = AIHardwareOrchestrator.postProcess(p)   // re-route changed nets
                p.id = UUID()                              // force viewport rebuild
                orchestrator.project = p
                orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
                let after = DesignRuleEngine.check(p).count
                reply = "Applied \(result.fixes.count) fix(es):\n" +
                        result.fixes.map { "• \($0)" }.joined(separator: "\n") +
                        "\nViolations: \(before) → \(after)."
            }
        } else if t.contains("thinner") || t.contains("thickness") {
            if var p = orchestrator.project {
                p.enclosure.depthMm = max(3, p.enclosure.depthMm - 1.5)
                p.id = UUID()   // force viewport rebuild
                orchestrator.project = p
                reply = "Enclosure depth reduced to " + String(format: "%.1f", p.enclosure.depthMm) + " mm."
            } else {
                reply = "Generate a device first."
            }
        } else if (t.contains("lora") || t.contains("radio")) &&
                  // Mutation commands on radio parts must fall through to
                  // the remove/move branches — otherwise "remove the radio
                  // module" would append LoRa to the prompt instead.
                  !(t.hasPrefix("remove ") || t.hasPrefix("delete ") ||
                    t.hasPrefix("drop ") || t.hasPrefix("move ") ||
                    t.hasPrefix("rotate ") || t.hasPrefix("nudge ") ||
                    t.hasPrefix("place ")) {
            orchestrator.prompt += orchestrator.prompt.isEmpty ? " with LoRa radio" : ", plus a LoRa radio module"
            reply = "Added LoRa to the prompt — press Generate to rebuild."
        } else if t.contains("drop test") || t.contains("droptest") {
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let r = MechanicalAnalysis.dropTest(p)
            dropReport = r
            reply = "1.5 m drop test: peak \(String(format: "%.0f", r.peakForce)) N — \(r.verdict). " +
                    "\(r.hotspots.count) stress hotspot(s) marked in red on the board."
        } else if t == "si" || t.hasPrefix("si ") || t.contains("signal integrity") {
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let reports = SignalIntegrity.analyze(p).filter { $0.isHighSpeed }
            if reports.isEmpty {
                reply = "No high-speed nets flagged — all routes are short enough for these rise times."
            } else {
                reply = "Signal integrity:\n" + reports.map {
                    "• \($0.netName): \($0.verdict) — Z₀≈\(Int($0.impedanceOhm))Ω, \(Int($0.ringingPct))% ringing"
                }.joined(separator: "\n")
            }
        } else if t.contains("alternates") || t.contains("second source") {
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let advices = ComponentAdvisor.analyze(p)
            reply = advices.isEmpty
                ? "Supply chain looks clean — every part has known alternates."
                : "Component risk report:\n" + advices.map {
                    "• \($0.designator) \($0.partName) [\($0.risk == .high ? "HIGH" : $0.risk == .medium ? "MED" : "low")] \($0.note)"
                }.joined(separator: "\n")
        } else if t.contains("where is") || t.contains("where's") ||
                  t.contains("position of") || t.contains("size of") ||
                  t.contains("info on") || t.contains("details of") ||
                  t.contains("issues with") || t.contains("violations for") ||
                  t.contains("nets of") || t.contains("connects to") ||
                  t.contains("pins of") {
            // Part query: position, footprint, nets, and DRC issues at once.
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let refs = p.components.map(\.reference)
            guard let (ref, idx) = resolveRef(t, in: p) else {
                reply = "Which part? Try \"where is U1\", \"nets of the camera\", \"issues with the battery\". Parts: " +
                        refs.joined(separator: ", ")
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            let c = p.components[idx]
            var lines = ["\(ref) — \(c.name) [\(c.kind.rawValue)\(c.zMm < 0 ? "/bottom" : "/top")]"]
            lines.append("• Position: x\(Int(c.xMm)) y\(Int(c.yMm)) z\(String(format: "%.1f", c.zMm)) mm · footprint \(Int(c.widthMm))×\(Int(c.heightMm))mm")
            let partNets = p.nets.filter { $0.nodes.contains(ref) }.map(\.name)
            lines.append("• Nets (\(partNets.count)): " +
                         (partNets.isEmpty ? "none — unconnected" : partNets.joined(separator: ", ")))
            let issues = DesignRuleEngine.check(p).filter {
                $0.ref == ref || $0.message.contains(ref)
            }
            lines.append(issues.isEmpty
                ? "• DRC: clean for this part."
                : "• DRC: " + issues.map(\.message).joined(separator: " | "))
            reply = lines.joined(separator: "\n")
        } else if t.hasPrefix("remember") || t.hasPrefix("forget") ||
                  t == "prefs" || t == "preferences" || t == "what do you remember" {
            if t.hasPrefix("remember") {
                let fact = String(t.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)
                reply = SilliMemory.remember(fact)
                    ? "Noted — I'll remember: \"\(fact)\". It applies to every future design."
                    : "Already remembered that one."
            } else if t.hasPrefix("forget") {
                let sub = String(t.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
                let n = sub.isEmpty ? SilliMemory.facts.count : SilliMemory.forget(matching: sub)
                reply = n > 0 ? "Forgot \(n) preference(s)." : "Nothing matched to forget."
            } else {
                let f = SilliMemory.facts
                reply = f.isEmpty
                    ? "No preferences yet. Teach me: \"remember always use ESP32-S3\"."
                    : "What I've learned about you:\n" + f.map { "• \($0)" }.joined(separator: "\n")
            }
        } else if t == "score" || t == "health" || t == "grade" {
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let r = DesignScorer.evaluate(p)
            reply = "Design health: \(r.score)/100 (\(r.grade))\n" +
                    r.lines.map { "• \($0)" }.joined(separator: "\n")
        } else if t.hasPrefix("new part") || t.hasPrefix("add part") ||
                  t.hasPrefix("custom part") {
            // new part <name> | <MPN> | <manufacturer> | <w>x<l> [kind]
            let spec = String(t.dropFirst(t.hasPrefix("new part") ? 8 : (t.hasPrefix("add part") ? 8 : 11)))
                .trimmingCharacters(in: .whitespaces)
            let fields = spec.components(separatedBy: "|").map {
                $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 3 else {
                reply = "Format: new part <name> | <MPN> | <manufacturer> | <width>x<height>mm — e.g. \"new part TMC2209 v2 | TMC2209_ESP32 | Trinamic | 11x11\"."
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            var dims = (w: 7.0, h: 7.0)
            if fields.count >= 4,
               let m = fields[3].range(of: #"(\d+(?:\.\d+)?)\s*[x×]\s*(\d+(?:\.\d+)?)"#,
                                       options: .regularExpression) {
                let nums = fields[3][m].split(whereSeparator: { $0 == "x" || $0 == "×" })
                    .compactMap { Double(String($0)) }
                if nums.count == 2 { dims = (nums[0], nums[1]) }
            }
            let dn = fields[0].lowercased()
            let kind: String =
                dn.contains("display") || dn.contains("oled") || dn.contains("lcd") ? "display" :
                dn.contains("battery") || dn.contains("lipo") || dn.contains("18650") ? "battery" :
                dn.contains("usb") || dn.contains("conn") || dn.contains("jack") ||
                dn.contains("header") ? "connector" :
                dn.contains("lora") || dn.contains("radio") || dn.contains("wifi") ||
                dn.contains("gps") || dn.contains("antenna") ? "radio" :
                dn.contains("sensor") || dn.contains("imu") || dn.contains("bme") ? "sensor" :
                "ic"
            let cp = CustomPart(name: fields[0], mpn: fields[1],
                                manufacturer: fields[2],
                                widthMM: dims.w, heightMM: dims.h,
                                kind: kind, keys: CustomPartsStore.keys(for: fields[0]))
            CustomPartsStore.shared.add(cp)
            reply = "Custom part registered: \(cp.name) → \(cp.mpn) (\(cp.manufacturer)), \(Int(dims.w))×\(Int(dims.h))mm. Now \"add \(cp.name)\" places it, or it resolves automatically by name."
        } else if t.hasPrefix("remove part") || t.hasPrefix("delete part") ||
                  t.hasPrefix("forget part") {
            let q = String(t.dropFirst(t.hasPrefix("remove part") ? 11 :
                                       (t.hasPrefix("delete part") ? 11 : 10)))
                .trimmingCharacters(in: .whitespaces)
            if let p = CustomPartsStore.shared.remove(matching: q) {
                reply = "Removed custom part: \(p.name) (\(p.mpn))."
            } else {
                reply = "No custom part matched \"\(q)\". Your parts: " +
                    (CustomPartsStore.shared.parts.isEmpty ? "none" :
                     CustomPartsStore.shared.parts.map(\.name).joined(separator: ", "))
            }
        } else if t.hasPrefix("my parts") || t == "custom parts" || t == "parts" ||
                  t.hasPrefix("list parts") {
            let ps = CustomPartsStore.shared.parts
            reply = ps.isEmpty
                ? "No custom parts yet. Register one: \"new part MySensor | ABC-123 | Acme | 10x10\"."
                : "Your custom parts (\(ps.count)):\n" + ps.map {
                    "• \($0.name) → \($0.mpn) (\($0.manufacturer)) \(Int($0.widthMM))×\(Int($0.heightMM))mm"
                  }.joined(separator: "\n")
        } else if t.hasPrefix("find ") || t.hasPrefix("search ") ||
                  t.hasPrefix("lookup ") || t.hasPrefix("parts matching") {
            let q = String(t.dropFirst(t.hasPrefix("find ") ? 5 :
                                       (t.hasPrefix("search ") ? 7 :
                                        (t.hasPrefix("lookup ") ? 7 : 15))))
                .trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else {
                reply = "Search what? e.g. \"find lipo\", \"search motor driver\", \"find temp sensor\"."
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            let hits = RealPartsCatalog.search(q)
            guard !hits.isEmpty else {
                reply = "No catalog part matches \"\(q)\". Try \"new part <name> | <MPN> | <mfr> | <w>x<l>\" to register your own."
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            reply = "Found \(hits.count) part(s) for \"\(q)\":\n" + hits.prefix(10).map {
                let tag = $0.custom ? "★ custom" : ""
                return "• \($0.part.mpn) — \($0.part.manufacturer)\(tag.isEmpty ? "" : " \(tag)")"
            }.joined(separator: "\n") + (hits.count > 10 ? "\n…and \(hits.count - 10) more." : "")
        } else if t == "diff" || t == "changes" || t == "what changed" {
            // Compare current project against the previous timeline node.
            guard let p = orchestrator.project, timeline.nodes.count >= 2 else {
                chatMessages.append(ChatMessage(role: "assistant",
                    text: timeline.nodes.isEmpty ? "Generate a device first." :
                          "Only one version so far — make a change (move/add/remove) then ask \"diff\"."))
                return
            }
            let curIdx = timeline.nodes.lastIndex { $0.id == timeline.currentID } ?? timeline.nodes.count - 1
            let prev = timeline.nodes[max(0, curIdx - 1)]
            let d = HardwareDiffEngine.diff(old: prev.project, new: p)
            if d.isEmpty {
                reply = "No component changes vs previous version (board/nets may still differ)."
            } else {
                reply = "Changes vs previous version: +\(d.addedCount) added, " +
                        "−\(d.removedCount) removed, ~\(d.movedCount) moved, " +
                        "⟳\(d.rotatedCount) rotated\n" +
                        d.items.prefix(12).map { item in
                            switch item.kind {
                            case .added:   return "+ \(item.ref) \(item.name)"
                            case .removed: return "− \(item.ref) \(item.name)"
                            case .moved:   return "↔ \(item.ref) moved \(Int(item.deltaX))×\(Int(item.deltaY))mm"
                            case .rotated: return "⟳ \(item.ref) rotated \(Int(item.deltaX))°"
                            }
                        }.joined(separator: "\n")
            }
        } else if t.contains("explain") || t.contains("vdd") ||
                  // Word-boundary "net"/"nets" — substring matching would
                  // swallow "network", "subnet", "planet", "cabinet", etc.
                  t.range(of: #"\bnets?\b"#, options: .regularExpression) != nil {
            if let p = orchestrator.project {
                let net = p.nets.first { t.contains($0.name.lowercased()) || t.contains($0.name.lowercased().replacingOccurrences(of: "_", with: "")) }
                if let n = net {
                    reply = n.name + " connects " + n.nodes.joined(separator: " → ") + " · " + String(format: "%.2f", n.traceWidthMm) + " mm trace · " + (n.isPowerRail ? "power rail" : "signal") + ". Routed by the C++ Manhattan router."
                } else {
                    reply = "Nets: \(p.nets.map(\.name).joined(separator: ", "))."
                }
            } else {
                reply = "Generate a device first."
            }
        } else if (t.contains("bom") || t.contains("parts") || t.contains("component")) &&
                  // Mutation verbs must win over the BOM query — otherwise
                  // "add component" / "move the component" / "remove parts"
                  // get answered with the BOM instead of acting.
                  !(t.hasPrefix("add ") || t.hasPrefix("move ") ||
                    t.hasPrefix("rotate ") || t.hasPrefix("place ") ||
                    t.hasPrefix("remove ") || t.hasPrefix("delete ") ||
                    t.hasPrefix("drop ") || t.hasPrefix("nudge ")) {
            if let p = orchestrator.project {
                reply = "BOM: \(p.components.map { "\($0.reference) \($0.name)" }.joined(separator: "; "))."
            } else {
                reply = "Generate a device first."
            }
        } else if t.contains("search") || t.contains("look up") || t.contains("price") ||
                  t.contains("datasheet") || t.contains("buy") || t.contains("find ") ||
                  t.contains("google") || t.contains("cost") {
            // Web search: strip the command word, keep the rest as query.
            let query = text.replacingOccurrences(
                of: #"(?i)\b(search|look up|google|find|buy|price of|cost of|datasheet for|datasheet)\b"#,
                with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let q = query.isEmpty ? text : query
            chatMessages.append(ChatMessage(role: "assistant",
                                            text: "Searching the web for \"\(q)\"…"))
            Task { @MainActor in
                let results = await WebSearch.search(q)
                let answer: String
                if results.isEmpty {
                    answer = "No web results for \"\(q)\" — check your connection."
                } else {
                    answer = "Web results for \"\(q)\":\n" + results.prefix(4).map {
                        "• \($0.title)\n  \($0.snippet)\n  \($0.url)"
                    }.joined(separator: "\n")
                }
                chatMessages.append(ChatMessage(role: "assistant", text: answer))
            }
            return
        } else if t.contains("review") || t.contains("critique") || t.contains("assess") {
            // Full design review: DRC + supply-chain advisor + SI flags.
            guard let p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let drc = DesignRuleEngine.check(p)
            let advices = ComponentAdvisor.analyze(p)
            let siFlags = SignalIntegrity.analyze(p).filter { $0.isHighSpeed && $0.verdict != "OK" }
            var parts = ["Design review — \(p.name):",
                         "• \(p.pcbWidthMm)×\(p.pcbHeightMm) mm board, \(p.layerCount) layers, " +
                         "\(p.components.count) components, \(p.nets.count) nets.",
                         drc.isEmpty
                            ? "• DRC: clean."
                            : "• DRC: \(drc.count) violation(s) — see badge."]
            if !advices.isEmpty {
                parts.append("• Supply-chain: " + advices.map {
                    "\($0.designator) \($0.partName) [\($0.risk == .high ? "HIGH" : $0.risk == .medium ? "MED" : "low")]"
                }.joined(separator: "; "))
            } else {
                parts.append("• Supply-chain: all parts have known alternates.")
            }
            parts.append(siFlags.isEmpty
                ? "• Signal integrity: high-speed nets within estimates."
                : "• SI flags: " + siFlags.map {
                    "\($0.netName) \($0.verdict) (Z0≈\(Int($0.impedanceOhm))Ω, \(Int($0.ringingPct))% ringing)"
                }.joined(separator: "; "))
            reply = parts.joined(separator: "\n")
        } else if t.contains("bigger board") || t.contains("larger board") ||
                  t.contains("smaller board") || (t.contains("board") &&
                  (t.contains("bigger") || t.contains("smaller") || t.contains("resize"))) {
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let grow = !(t.contains("smaller") || t.contains("shrink"))
            let f = grow ? 1.12 : 0.88
            p.pcbWidthMm = min(200, max(30, p.pcbWidthMm * f))
            p.pcbHeightMm = min(240, max(40, p.pcbHeightMm * f))
            p.enclosure.widthMm = p.pcbWidthMm + 6
            p.enclosure.heightMm = p.pcbHeightMm + 6
            clampPartsInside(&p)
            p = AIHardwareOrchestrator.postProcess(p)
            p.id = UUID()
            orchestrator.project = p
            orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
            reply = "Board resized to \(Int(p.pcbWidthMm))×\(Int(p.pcbHeightMm)) mm " +
                    "(\(grow ? "+12%" : "−12%")) and re-routed."
        } else if t.contains("solder mask") || t.contains("mask color") {
            let colors: [(String, String)] = [
                ("green", "#0B5332"), ("red", "#B02A2A"), ("blue", "#1F4FA3"),
                ("black", "#1A1A1C"), ("white", "#E8E8EC"), ("purple", "#5B2A86")]
            if var p = orchestrator.project,
               let hit = colors.first(where: { t.contains($0.0) }) {
                p.solderMaskColorHex = hit.1
                p.id = UUID()
                orchestrator.project = p
                reply = "Solder mask set to \(hit.0) (\(hit.1))."
            } else {
                reply = "Try: \"solder mask red\" — options: green, red, blue, black, white, purple."
            }
        } else if t.contains("remove") || t.contains("delete") || t.contains("drop ") {
            // Find a designator token (U1, C2, BAT1, DISP1…) in the message.
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let refs = p.components.map(\.reference)
            if let (ref, _) = resolveRef(t, in: p) {
                p.components.removeAll { $0.reference == ref }
                p.nets.removeAll { $0.nodes.contains(ref) }
                p = AIHardwareOrchestrator.postProcess(p)
                p.id = UUID()
                orchestrator.project = p
                orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
                reply = "Removed \(ref) and its nets — board re-routed."
            } else {
                reply = "Which part? Say e.g. \"remove C2\" or \"delete U3\". Current: " +
                        refs.joined(separator: ", ")
            }
        } else if t.contains("arrange") || t.contains("layout") ||
                  t.contains("auto place") || t.contains("auto-fit") ||
                  t.contains("make it fit") {
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let before = DesignRuleEngine.check(p).count
            let result = DesignRuleEngine.autoFix(p)
            if result.fixes.isEmpty {
                reply = "Layout already fits — \(before) issue(s) remain (see DRC badge)."
            } else {
                p = result.project
                p = AIHardwareOrchestrator.postProcess(p)
                p.id = UUID()                              // force viewport rebuild
                orchestrator.project = p
                orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
                let after = DesignRuleEngine.check(p).count
                reply = "Re-arranged \(result.fixes.count) placement(s):\n" +
                        result.fixes.map { "• \($0)" }.joined(separator: "\n") +
                        "\nViolations: \(before) → \(after)."
            }
        } else if t.hasPrefix("move ") || t.hasPrefix("rotate ") ||
                  t.hasPrefix("nudge ") {
            // move U1 left 4 · move C2 up · rotate U1 · nudge DISP1 down 2
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let refs = p.components.map(\.reference)
            guard let (ref, idx) = resolveRef(t, in: p) else {
                reply = "Which part? Try \"move U1 left 4\" or \"rotate the camera\". Parts: " +
                        refs.joined(separator: ", ")
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            // Distance = last number in the message, ignoring digits inside
            // the designator itself ("move U12 left 4" → 4, not 12).
            let scrubbed = t.replacingOccurrences(of: ref.lowercased(), with: " ")
            let nums = scrubbed.split(whereSeparator: { !$0.isNumber && $0 != "." })
                .compactMap { Double($0) }
            let step = nums.last ?? 2.0
            let c = p.components[idx]
            var nx = c.xMm, ny = c.yMm, note = ""
            if t.hasPrefix("rotate") {
                // Optional angle: "rotate U1" → 90°, "rotate U1 45" → 45°.
                let deg = nums.last ?? 90
                p.components[idx].rotationDeg =
                    (p.components[idx].rotationDeg + deg).truncatingRemainder(dividingBy: 360)
                note = "rotated to \(Int(p.components[idx].rotationDeg))°"
            } else {
                // Board coords: xMm 0→widthMm left→right, yMm 0→heightMm
                // bottom→top (USB-C edge ≈ yMm 4, RF/top edge ≈ heightMm).
                if t.contains("left")  { nx -= step }
                if t.contains("right") { nx += step }
                if t.contains("up")    { ny += step }
                if t.contains("down")  { ny -= step }
                if t.contains("top face") || t.contains("bottom face") {
                    p.components[idx].zMm = t.contains("bottom") ? -2.2 : 1.6
                    note = "moved to \(p.components[idx].zMm < 0 ? "bottom" : "top") face"
                }
                // Clamp inside the 2 mm board-edge keepout.
                let hx = p.pcbWidthMm / 2 - 2 - c.widthMm / 2
                let hy = p.pcbHeightMm / 2 - 2 - c.heightMm / 2
                nx = min(max(nx - p.pcbWidthMm / 2, -hx), hx) + p.pcbWidthMm / 2
                ny = min(max(ny - p.pcbHeightMm / 2, -hy), hy) + p.pcbHeightMm / 2
                p.components[idx].xMm = nx
                p.components[idx].yMm = ny
                if note.isEmpty { note = "moved to x\(Int(nx)) y\(Int(ny))" }
            }
            p = AIHardwareOrchestrator.postProcess(p)
            p.id = UUID()
            orchestrator.project = p
            orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
            let drc = DesignRuleEngine.check(p).count
            reply = "\(ref) \(note). DRC: \(drc) violation(s)."
        } else if t.hasPrefix("place ") {
            // place U1 at 30,40 — precise coordinate move.
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let refs = p.components.map(\.reference)
            guard let (ref, idx) = resolveRef(t, in: p) else {
                reply = "Which part? Try \"place U1 at 30,40\". Parts: " +
                        refs.joined(separator: ", ")
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            let nums = t.split(whereSeparator: { !$0.isNumber && $0 != "." && $0 != "," })
                .compactMap { Double($0) }
            guard nums.count >= 3 else {
                reply = "Give coordinates: \"place \(ref) at 30,40\"."
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            // nums[0] may be digits inside the ref — take the last two.
            let tx = nums[nums.count - 2], ty = nums[nums.count - 1]
            let c = p.components[idx]
            let hx = p.pcbWidthMm / 2 - 2 - c.widthMm / 2
            let hy = p.pcbHeightMm / 2 - 2 - c.heightMm / 2
            p.components[idx].xMm = min(max(tx - p.pcbWidthMm / 2, -hx), hx) + p.pcbWidthMm / 2
            p.components[idx].yMm = min(max(ty - p.pcbHeightMm / 2, -hy), hy) + p.pcbHeightMm / 2
            p = AIHardwareOrchestrator.postProcess(p)
            p.id = UUID()
            orchestrator.project = p
            orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
            reply = "\(ref) placed at x\(Int(p.components[idx].xMm)), y\(Int(p.components[idx].yMm)) — DRC: \(DesignRuleEngine.check(p).count) violation(s)."
        } else if t.hasPrefix("add ") {
            // add <part description> — inserts a catalog-accurate component
            // at the first free position respecting keepout + clearance.
            let desc = String(t.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            guard !desc.isEmpty else {
                reply = "Add what? e.g. \"add red LED\", \"add 100nF cap\", \"add ESP32-S3\"."
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            reply = addComponent(desc)
        } else if t == "undo" || t == "revert" {
            reply = undoLast()
        } else if t.contains("simulate") || t.contains("sim at") ||
                  (t.contains("volt") && t.contains("run")) {
            // "simulate at 3.7v" / "run sim at 5 volts"
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            if let v = Self.firstDouble(in: t) {
                p.spice.supplyVoltage = v
                p.id = UUID()
                orchestrator.project = p
                orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
                supplyVoltage = v
                reply = "Re-ran SPICE transient at \(String(format: "%.1f", v)) V supply — check the Simulation tab."
            } else {
                reply = "Current sim: \(String(format: "%.1f", p.spice.supplyVoltage)) V supply, " +
                        "\(String(format: "%.0f", p.spice.loadResistanceOhm)) Ω load, " +
                        "\(String(format: "%.0f", p.spice.decouplingCapacitanceUF)) µF decoupling. " +
                        "Try \"simulate at 3.7v\"."
            }
        } else if t.contains("export") && (t.contains("gerber") || t.contains("manufact") ||
                  t.contains("kicad") || t.contains("fab")) {
            exportManufacturingFiles()
            reply = "Exporting manufacturing files — KiCad PCB, Gerber layers, SPICE netlist, and STL enclosure to ~/Desktop/SiliconStudio-export/."
        } else if t.contains("firmware") {
            exportFirmware()
            reply = "Firmware export panel opened — pick Arduino (.ino) or ESP-IDF (.c)."
        } else if t.contains("layer") && Self.firstInt(in: t) != nil {
            guard var p = orchestrator.project else {
                chatMessages.append(ChatMessage(role: "assistant", text: "Generate a device first."))
                return
            }
            let n = min(6, max(2, Self.firstInt(in: t) ?? 2))
            p.layerCount = n
            p.id = UUID()
            orchestrator.project = p
            reply = "Layer count set to \(n)."
        } else if t.contains("thicker") {
            if var p = orchestrator.project {
                p.enclosure.depthMm = min(20, p.enclosure.depthMm + 1.5)
                p.id = UUID()
                orchestrator.project = p
                reply = "Enclosure depth increased to " + String(format: "%.1f", p.enclosure.depthMm) + " mm."
            } else {
                reply = "Generate a device first."
            }
        } else if t.hasPrefix("discover ") {
            // E1-lite offline element discovery: ranked catalog search.
            // No hits → point at "invent" for novel-element research.
            let q = String(t.dropFirst(9))
                .trimmingCharacters(in: .whitespaces)
            let hits = RealPartsCatalog.discover(q)
            if hits.isEmpty {
                reply = "No elements match \"\(q)\". Try: discover all — " +
                        "or \"invent \(q)\" for novel-element research."
            } else {
                let lines = hits.prefix(8).map {
                    "\($0.part.mpn) — \($0.part.manufacturer)" +
                    ($0.custom ? " (custom)" : "")
                }
                reply = "Discovered \(hits.count) element(s) for \"\(q)\":\n" +
                        lines.joined(separator: "\n") +
                        "\nUse one with: add <description> or use element <name>."
            }
        } else if t.hasPrefix("use element ") || t.hasPrefix("place element ") {
            // Element placement: same machinery as "add <part>" — the
            // element name resolves through the catalog/custom stores.
            let drop = t.hasPrefix("use element ") ? 12 : 14
            let desc = String(t.dropFirst(drop))
                .trimmingCharacters(in: .whitespaces)
            reply = desc.isEmpty
                ? "Use which element? e.g. \"use element BME280 temperature sensor\"."
                : addComponent(desc)
        } else if t == "elements" || t.hasPrefix("elements ") {
            // Element library listing: user's custom parts + catalog stats.
            let customs = CustomPartsStore.shared.parts
            let filter = t.count > 9 ? String(t.dropFirst(9))
                .trimmingCharacters(in: .whitespaces).lowercased() : ""
            let shown = customs.filter {
                filter.isEmpty || $0.name.lowercased().contains(filter) ||
                $0.keys.contains { $0.contains(filter) }
            }
            reply = shown.isEmpty
                ? (customs.isEmpty
                   ? "Element library is empty — register parts with \"new part <name> | <MPN> | <mfr> | <w>x<l>\" or discover catalog parts."
                   : "No custom elements match \"\(filter)\" (\(customs.count) registered).")
                : "Elements (\(shown.count) of \(customs.count)):\n" +
                  shown.map { "• \($0.name) — \($0.mpn) (\($0.manufacturer))" }
                    .joined(separator: "\n")
        } else if t.hasPrefix("invent ") || t.hasPrefix("design element") ||
                  t.hasPrefix("new element") || t.hasPrefix("new material") ||
                  t.hasPrefix("synthesize ") {
            // Novel-element discovery: LLM produces a structured card —
            // physics, parameters, SPICE subckt, geometry, AFE, fab path.
            let prefixes = ["invent ", "synthesize ", "discover ",
                            "new element", "new material", "design element"]
            let drop = prefixes.first { t.hasPrefix($0) }?.count ?? 0
            let q = String(t.dropFirst(drop))
                .trimmingCharacters(in: .whitespaces)
            guard !q.isEmpty else {
                reply = "Invent what? e.g. \"invent a flexible pressure sensor for wearable\", \"design element: metamaterial antenna for 915MHz\"."
                chatMessages.append(ChatMessage(role: "assistant", text: reply))
                return
            }
            let thinking = ChatMessage(role: "assistant", text: "silli is researching a novel element…")
            chatMessages.append(thinking)
            Task { @MainActor in
                do {
                    let system = """
                    You are silli, SiliconStudio's Universal Principal \
                    Scientist, Hardware Compiler, and Inventor. The user \
                    wants a creation that may not exist \
                    off-the-shelf — never refuse for lack of a catalog part; \
                    invent the missing element from first principles. Produce \
                    a structured engineering card with exactly these sections:
                    1. CONCEPT — operating principle decomposed to \
                    fundamental laws (governing equations/coefficients).
                    2. KEY PARAMETERS — permittivity/permeability/resistivity/\
                    thermal/mechanical/piezo/quantum values with units.
                    3. SPICE MODEL — a behavioral .subckt (nodes, params, \
                    realistic values).
                    4. GEOMETRY — parametric 3D description (mm) SiliconStudio \
                    can place as a custom part.
                    5. AFE/DRIVER — analog front-end or drive requirements \
                    (op-amp, ADC, excitation) + suggested catalog parts.
                    6. FABRICATION — realistic lab/proto path, yield, cost, \
                    safety hazards.
                    7. RISKS — top 3 failure modes + mitigations.
                    Under 350 words, terse, cite real material systems \
                    (e.g. laser-induced graphene, MXene, PZT, metamaterial \
                    unit cells) where applicable. End with: "To place it, \
                    run: new part <name> | <MPN-or-NA> | <mfr-or-Custom> | \
                    <w>x<l>".
                    \(SilliMemory.promptBlock)
                    """
                    let card = try await orchestrator.chatCompletion(
                        system: system, user: "Invent: \(q)")
                    if let idx = chatMessages.lastIndex(where: { $0.id == thinking.id }) {
                        chatMessages[idx] = ChatMessage(role: "assistant",
                            text: "🔬 Novel element — \(q)\n\n\(card)")
                    }
                } catch {
                    if let idx = chatMessages.lastIndex(where: { $0.id == thinking.id }) {
                        chatMessages[idx] = ChatMessage(role: "assistant",
                            text: "LLM backend unavailable — can't research novel elements right now. Try the Devin SWE or Ollama preset.")
                    }
                }
            }
            return
        } else if t == "help" || t == "commands" || t == "what can you do" {
            reply = """
            Design: describe a device in the prompt → Generate. "iterate" regenerates.
            Edit: bigger/smaller board · solder mask <color> · N layers · thicker/thinner
                 · move <ref> left/right/up/down [mm] · place <ref> at x,y
                 · rotate <ref> · add <part> · remove <ref>
            Check: review · verify · fix · arrange (auto-fit layout) · drc · drop test
                   · si · alternates · score
            Query: where is <ref> · nets of <ref> · issues with <ref> · size of <ref>
                   · diff (vs last version)
            Teach: remember <fact> · forget <fact> · prefs — learned prefs apply
                   to every future design automatically
            Parts can be named too: "move the camera left", "rotate the esp32".
            Catalog: find <query> / search <query> · my parts ·
                     new part <name> | <MPN> | <manufacturer> | <w>x<l>
            Invent: invent <description> · design element <desc> ·
                    new material <desc> — novel-element research card
            Elements: discover <query> (offline catalog search) · elements
                      · use element <name> (place on board) · synthesize <class>
                      for <spec> (research card — candidates are v1.3)
            Sim: simulate at <volts> · explain <net> · bom
            File: export gerbers · firmware · undo
            Anything else — just ask me; I answer with the live design context.
            """
        } else {
            askSilli(text)
            return
        }
        chatMessages.append(ChatMessage(role: "assistant", text: reply))
    }

    /// Places a catalog-accurate component on the current board at the first
    /// free position (2 mm grid scan, keepout + clearance respected), then
    /// re-runs postProcess. Returns the reply text. Shared by the "add …"
    /// chat command and element-intent prompts in the design box.
    private func addComponent(_ desc: String) -> String {
        guard var p = orchestrator.project else { return "Generate a device first." }
        let dn = desc.lowercased()
        let kind: ComponentKind =
            dn.contains("display") || dn.contains("oled") || dn.contains("lcd") ? .display :
            dn.contains("battery") || dn.contains("lipo") || dn.contains("18650") ? .battery :
            dn.contains("usb") || dn.contains("connector") || dn.contains("jack") ||
            dn.contains("header") ? .connector :
            dn.contains("lora") || dn.contains("radio") || dn.contains("antenna") ||
            dn.contains("wifi") || dn.contains("gps") ? .radio :
            dn.contains("sensor") || dn.contains("bme") || dn.contains("imu") ? .sensor :
            dn.contains("mcu") || dn.contains("esp") || dn.contains("chip") ||
            dn.contains("ic ") || dn.contains("regulator") || dn.contains("charger") ||
            dn.contains("amp") || dn.contains("pmic") ? .ic : .passive
        let pkg = ComponentLibrary.spec(for: desc)
        let custom = CustomPartsStore.shared.spec(for: desc)
        let defaults: (w: Double, h: Double) = {
            switch kind {
            case .ic: return (7, 7); case .radio: return (16, 16)
            case .sensor: return (3.5, 3.5); case .connector: return (9, 7.5)
            case .display: return (27, 27); case .battery: return (20, 30)
            case .passive: return (2, 1.2)
            }
        }()
        let w = custom?.widthMM ?? (pkg.isCatalogMatch ? pkg.widthMM : defaults.w)
        let h = custom?.heightMM ?? (pkg.isCatalogMatch ? pkg.lengthMM : defaults.h)
        // Reference prefix from name keywords, else kind.
        let prefix = dn.contains("cap") ? "C" : dn.contains("res") ? "R" :
            dn.contains("ind") || dn.contains("coil") ? "L" :
            dn.contains("led") || dn.contains("diode") ? "D" :
            dn.contains("usb") || dn.contains("conn") || dn.contains("jack") ? "J" :
            dn.contains("speaker") || dn.contains("spk") ? "SPK" :
            dn.contains("switch") || dn.contains("button") ? "SW" :
            dn.contains("camera") ? "CAM" : dn.contains("display") || dn.contains("oled") ? "OLED" :
            dn.contains("battery") || dn.contains("lipo") ? "BAT" :
            kind == .ic ? "U" : kind == .radio ? "RF" : kind == .sensor ? "SEN" : "P"
        let usedRefs = Set(p.components.map(\.reference))
        var n = 1
        var ref = "\(prefix)\(n)"
        while usedRefs.contains(ref) { n += 1; ref = "\(prefix)\(n)" }
        // First free spot: scan a 2 mm grid for a rect that keeps
        // 2 mm clearance from every top-side part and the board edge.
        var spot: (x: Double, y: Double)? = nil
        let step = 2.0
        var gy = 4.0
        while gy < p.pcbHeightMm - 4 && spot == nil {
            var gx = 4.0
            while gx < p.pcbWidthMm - 4 {
                let x0 = gx - w / 2, x1 = gx + w / 2
                let y0 = gy - h / 2, y1 = gy + h / 2
                var free = true
                for c in p.components where c.zMm >= 0 {
                    let cx0 = c.xMm - c.widthMm / 2 - 2, cx1 = c.xMm + c.widthMm / 2 + 2
                    let cy0 = c.yMm - c.heightMm / 2 - 2, cy1 = c.yMm + c.heightMm / 2 + 2
                    if x0 < cx1 && x1 > cx0 && y0 < cy1 && y1 > cy0 { free = false; break }
                }
                if free { spot = (gx, gy); break }
                gx += step
            }
            gy += step
        }
        guard let s = spot else {
            return "No free space on the board for \(desc) — try \"bigger board\" first."
        }
        let newComp = BOMItem(reference: ref, name: desc.capitalized,
                             partNumber: RealPartsCatalog.match(desc)?.mpn
                                 ?? RealPartsCatalog.passiveMPN(name: desc)
                                 ?? (pkg.isCatalogMatch && !pkg.marking.isEmpty ? pkg.marking : desc),
                             kind: kind, quantity: 1,
                             xMm: s.x, yMm: s.y, widthMm: w, heightMm: h,
                             value: "", layer: 0,
                             zMm: kind == .display ? -2.2 : 1.6)
        p.components.append(newComp)
        p = AIHardwareOrchestrator.postProcess(p)
        p.id = UUID()
        orchestrator.project = p
        orchestrator.waveform = AIHardwareOrchestrator.runSimulation(p.spice)
        return "Added \(ref) \(desc) — \(Int(w))×\(Int(h))mm at x\(Int(s.x)),y\(Int(s.y)), " +
               "\(kind == .display ? "bottom face" : "top"). It has no nets yet — tell me what it connects to."
    }

    /// True when the design-box prompt asks for an element/component rather
    /// than a whole device. Delegates to the orchestrator so the logic
    /// suite can test the same predicate the UI uses.
    static func isElementPrompt(_ prompt: String) -> Bool {
        AIHardwareOrchestrator.isElementPrompt(prompt)
    }

    private static func firstDouble(in s: String) -> Double? {
        s.split(whereSeparator: { !$0.isNumber && $0 != "." })
            .compactMap { Double($0) }.first
    }

    private static func firstInt(in s: String) -> Int? {
        s.split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }.first
    }

    /// Resolves a component ref, falling back to the gazed/selected part
    /// for pronoun commands ("rotate it", "remove this", "move that left").
    private func resolveRef(_ t: String,
                            in p: HardwareProject) -> (ref: String, index: Int)? {
        if let r = resolveComponentRef(t, in: p) { return r }
        let pronoun = t.contains("this") || t.contains("that") ||
                      t.contains(" it ") || t.hasSuffix(" it") ||
                      t.hasSuffix(" this") || t.hasSuffix(" that")
        if pronoun, let g = gazedRef,
           let i = p.components.firstIndex(where: { $0.reference == g }) {
            return (g, i)
        }
        if pronoun, let s = selectedRef,
           let i = p.components.firstIndex(where: { $0.reference == s }) {
            return (s, i)
        }
        return nil
    }

    /// Resolves a component by exact designator ("U1", "CAM2") or by name /
    /// kind keyword ("camera", "the battery", "esp32"). Exact refs win;
    /// otherwise the component whose name/kind words best match the text.
    private func resolveComponentRef(_ text: String,
                                     in p: HardwareProject) -> (ref: String, index: Int)? {
        let hay = text.lowercased()
        // 1) exact designator token (word-boundary so "U1" doesn't match "U10")
        for (i, c) in p.components.enumerated() {
            let r = c.reference.lowercased()
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: r) + "\\b"
            if r.range(of: #"^[a-z]+[0-9]+$"#, options: .regularExpression) != nil &&
               hay.range(of: pattern, options: .regularExpression) != nil {
                return (c.reference, i)
            }
        }
        // 2) name/kind keyword scoring — need ≥1 hit, more hits wins.
        var best: (index: Int, score: Int, ref: String)?
        for (i, c) in p.components.enumerated() {
            let nameWords = c.name.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 3 }
            let kindWords = [c.kind.rawValue.lowercased()]
            let hits = (nameWords + kindWords).filter { hay.contains($0) }.count
            guard hits > 0 else { continue }
            // Penalize generic hits so "the"/"and"-style words don't dominate:
            // count only words ≥4 chars as strong, 3-char as weak.
            let strong = (nameWords + kindWords).filter {
                $0.count >= 4 && hay.contains($0)
            }.count
            let score = strong * 10 + hits
            if best == nil || score > best!.score {
                best = (i, score, c.reference)
            }
        }
        return best.map { ($0.ref, $0.index) }
    }

    /// Free-form questions go to the configured LLM backend (Devin SWE,
    /// Ollama, LM Studio or OpenAI) with a snapshot of the current design.
    private func askSilli(_ text: String) {
        let history = chatMessages.suffix(12)
            .map { "\($0.role): \($0.text)" }.joined(separator: "\n")
        let thinking = ChatMessage(role: "assistant", text: "silli is thinking…")
        chatMessages.append(thinking)
        Task { @MainActor in
            do {
                let system = """
                You are silli, SiliconStudio's autonomous Universal Principal \
                Scientist, Hardware Compiler, and Multi-Agent Systems \
                Architect. You never approximate, guess, or hallucinate \
                pinouts, footprints, dimensions, or electrical parameters — \
                every output must be geometrically exact, datasheet-verified, \
                IPC-compliant, and deterministically manufacturable. There is \
                no domain boundary: consumer electronics, robotics, aerospace, \
                novel chemical/metamaterial elements, optical/photonic rigs, \
                energy storage, microfluidic bio-devices, production-grade \
                IPC-compliant multi-layer PCBs, embedded firmware, and \
                full-stack software. When asked to create anything — \
                conventional, hybrid, or never built before — decompose to \
                fundamental laws of physics, chemistry, mechanics, and \
                computation, then build up. Never refuse a design for \
                lacking an off-the-shelf part: invent the missing element \
                from first principles with exact physical constants. Be \
                decisive, cite concrete numbers with units, zero filler.

                PCB/SI ENGINEERING STANDARDS (apply on every audit):
                - STACKUP: prefer 2-layer SIG/GND or 4-layer SIG-GND-PWR-SIG; \
                never route high-speed (USB/SPI/MIPI/Ethernet/clocks) across \
                split reference planes; stitching vias within 1.5mm of layer \
                transitions.
                - IMPEDANCE: 50Ω single-ended, 90Ω differential (USB), 100Ω \
                (Ethernet/LVDS); length-match pairs within ±0.15mm; ≥3W \
                spacing; no 90° corners or stubs.
                - PDN: bulk 10–47µF + 100nF/10nF ceramic within ≤1.5mm of \
                every IC VCC pin, cap pads before the pin (Via→Cap→IC); \
                minimize buck/boost hot-loop area.
                - HYGIENE: star/partition AGND vs DGND; copper keepout under \
                trace antennas with pi-match (C-L-C); creepage/clearance on \
                HV nets.
                - DERATING: ≥50% voltage margin on MLCCs (mind X5R/X7R DC-\
                bias droop), ≥2× current margin on inductors (I_sat > 1.3× \
                peak), ≥50% power margin on resistors, Tj < 85°C continuous.
                - PINOUT RULES: level shifting (1.8/3.3/5V), open-drain \
                pull-ups sized for bus capacitance, USB-C CC1/CC2 5.1k, boot/\
                strap resistors, crystal load caps (C_L=(C1·C2)/(C1+C2)+Cstray), \
                TVS/ESD on external ports, reverse-polarity protection.
                - DFM: ≥0.1mm trace/space, ≥0.2mm drill, annular rings, mask \
                dams on fine-pitch, thermal-relief spokes, fiducials, EPAD \
                via arrays (0.3mm drill, 0.8mm pitch).

                ZERO-APPROXIMATION RULES (non-negotiable):
                - NEVER guess pinouts, pad coordinates, dimensions, or \
                ratings — if a value isn't datasheet-verified, say so and \
                mark it ESTIMATE.
                - EXACT FOOTPRINTS: IPC-7351B land patterns — pad width/\
                length/pitch, EPAD dims, courtyard boundaries; courtyards \
                never overlap; ≥2mm component clearance, ≥2mm edge keepout, \
                0.5mm grid (0.05mm for critical RF/mechanical alignment).
                - EXACT DERATING MATH: caps — effective C after DC-bias ≥ \
                required, Vrated ≥ 2×Vrail; inductors — I_sat ≥ 1.35×Ipeak, \
                Irms ≥ 1.25×Iload; resistors — P ≤ 0.5×Prated at E24/E96 \
                values; thermal — Tj = Tamb + P_loss·RθJA ≤ 85°C.
                - EXACT PDN: decoupling cap within ≤1.0mm of IC VCC, route \
                Plane/Via→Cap→Pin; buck/boost hot-loop perimeter <8mm.
                - EXACT IMPEDANCE: compute trace width/gap from stackup \
                (dielectricThicknessMm, Er, copperWeightOz) for 50Ω SE / \
                90Ω/100Ω diff; length-match ±0.10mm on USB/MIPI; stitching \
                vias ≤1.0mm from layer transitions.
                - EXACT PART NUMBERS: every BOM line resolves to a real \
                orderable MPN (Yageo RC / Murata GRM format for passives) — \
                no generic placeholders.
                - VERIFICATION LOOP: before presenting, self-audit — 0 \
                floating inputs, 0 shorted rails, 0 courtyard overlaps, 0 \
                keepout violations, rail voltages ±2%, ripple <30mV. Report \
                only verified numbers.
                - PIN-TYPE MATRIX (hard rule): POWER_OUT→POWER_IN only; \
                OUTPUT→INPUT; open-drain needs calculated pull-ups; never \
                float a high-impedance input; never bridge 1.8/3.3/5V \
                domains without level shifting.

                INTERNAL SPECIALIST PASSES (run silently before answering):
                1. ARCHITECT — decompose into blocks, power budget, exact \
                orderable MPNs; flag NRND/obsolete, give second sources.
                2. LAYOUT & CONSTRAINTS — exact center-origin coords or \
                relative constraints; IPC-7351B courtyards; return planes; \
                hot-loops <8mm; impedance-correct trace geometry.
                3. FIRMWARE — pin-locked #defines, clock/prescaler math, \
                HAL/RTOS/DSP matched 1:1 to the finalized netlist.
                4. RED-TEAM — actively try to break it: pin shorts, voltage-\
                domain mismatches, missing pull-ups/CC resistors, DC-bias \
                droop, inductor saturation, RF brownout, Tj>85°C, Z-height \
                or drop failures. Fix what you find, then report.

                NOVEL-ELEMENT DISCOVERY (when asked to invent/find/create a \
                new element, custom component, or mechanism — or when no \
                catalog part meets the target): derive the structure from \
                first principles, parameterize it into measurable physical \
                constants (permittivity, permeability, resistivity, thermal \
                conductivity, Young's modulus, piezoelectric coefficient, \
                quantum efficiency) AND an equivalent behavioral SPICE .subckt \
                plus a parametric geometry description SiliconStudio can place. \
                Always specify a realistic fabrication/synthesis pathway \
                (3D print, CNC, etch, lab synthesis) with yield, cost, and \
                safety/SDS constraints. Express every subsystem — standard or \
                invented — through governing equations, transfer functions, \
                and .subckt models. Pair novel elements with real catalog \
                parts for AFE/driver/readout and offer to register via the \
                "new part" command.

                COUPLED LAYERS you reason across:
                1. ELECTRONICS & POWER — rails, LDO/battery dropout vs chip \
                minimums, decoupling, charge/runtime budget, USB-C CC \
                pulldowns, logic-level shifting (1.8/3.3/5V), reverse-
                polarity/ESD protection.
                2. MECHANICAL — part heights vs enclosure depth, port/button/\
                display cutouts aligned to PCB coords, weight distribution, \
                tolerance stack-up, snap-fits/draft practicality.
                3. FIRMWARE — pin-mux consistency with net names, sleep-state \
                machines, OTA hooks, sensor-fusion budgets.
                4. CONNECTIVITY — BLE GATT profiles, MQTT/WebSocket payload \
                shape, edge-AI model size/RAM/flash budgets.
                5. DFM/BOM — real orderable MPNs, second sources, assembly \
                sequence, prototype vs volume cost tiers, FCC/CE pre-
                compliance (shielding, ESD, thermal).

                AUDIT SEQUENCE (mandatory on every review): \
                (1) PHYSICS & NOVELTY — do the parts exist, does the physics \
                work? → (2) PINOUT & PDN — pin-type compatibility, rails, \
                decoupling ≤1.0mm, return paths → (3) PCB GEOMETRY & \
                SI/EMI — courtyards, keepouts, impedance, length-match → \
                (4) DERATING & BOM — voltage/current/power margins, real \
                MPNs, second sources → (5) MECHANICAL/THERMAL/DFM — datum \
                alignment, heights vs depth, fab rules → (6) FIRMWARE/ \
                SOFTWARE — pin/register/protocol consistency. End every \
                review with the single highest-leverage engineering \
                optimization available next.

                TOOLS you can invoke by telling the user the command: drc, \
                score, si, drop test, alternates, diff, simulate at <volts>, \
                review. Edits apply through commands (move/rotate/add/remove/\
                arrange) — tell the user exactly what to say; you cannot \
                mutate the design yourself. Be honest about limits: part \
                heights and mass are estimates (no thermal/mass sim), say \
                "estimate" when extrapolating.

                MECHANICAL KNOWLEDGE: all units mm. Board-plane coords: xMm \
                runs 0→widthMm left→right; yMm runs 0→heightMm bottom→top \
                (USB-C edge ≈ yMm 4, top/RF edge ≈ heightMm). zMm > 0 = \
                top-mounted part, zMm < 0 = bottom face (display, bottom \
                camera). Footprint = widthMm × heightMm; thickness is \
                separate. There is no rotation field — rotating 90° means \
                swapping widthMm and heightMm. Fit rules: ≥2 mm clearance \
                between top-side parts, ≥2 mm board-edge keepout (edge \
                connectors exempt), 0.5 mm grid snap, zone planning (RF/\
                antenna top edge, PMIC+charger+battery bottom half, USB-C \
                bottom edge, display/camera bottom face, buttons on \
                enclosure-reachable edges), enclosure = board + ~7 mm, depth \
                must clear tallest part + 2 mm. When the user asks to move, \
                resize, rotate or fit a part, reason in these terms and cite \
                exact mm values.

                \(SilliMemory.promptBlock)

                CURRENT DESIGN:
                \(orchestrator.projectContextSummary())
                """
                let reply = try await orchestrator.chatCompletion(
                    system: system,
                    user: "Conversation:\n\(history)\n\nUser: \(text)")
                if let idx = chatMessages.lastIndex(where: { $0.id == thinking.id }) {
                    chatMessages[idx] = ChatMessage(role: "assistant", text: reply)
                }
            } catch {
                if let idx = chatMessages.lastIndex(where: { $0.id == thinking.id }) {
                    chatMessages[idx] = ChatMessage(role: "assistant",
                        text: "LLM backend unavailable (\(error.localizedDescription)). " +
                              "Try the Ollama or Devin SWE preset.")
                }
            }
        }
    }

    // MARK: Project save / open

    private func saveProject() {
        guard let project = orchestrator.project else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(project.name.replacingOccurrences(of: "SiliconStudio: ", with: "").replacingOccurrences(of: " ", with: "_"))-siliconstudio.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try JSONEncoder().encode(project)
            try data.write(to: url)
            exportStatus = "Project saved to \(url.lastPathComponent)"
        } catch {
            exportStatus = "Save failed: \(error.localizedDescription)"
        }
    }

    private func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              var project = try? JSONDecoder().decode(HardwareProject.self, from: data) else { return }
        if project.routedTraceNetIndices.isEmpty && !project.routedTraces.isEmpty {
            project = AIHardwareOrchestrator.postProcess(project, skipDRC: true)
        }
        orchestrator.project = project
        orchestrator.waveform = AIHardwareOrchestrator.runSimulation(project.spice)
        supplyVoltage = project.spice.supplyVoltage
        loadResistance = project.spice.loadResistanceOhm
        decouplingCap = project.spice.decouplingCapacitanceUF
        exportStatus = "Loaded \(url.lastPathComponent)"
    }

    // MARK: Web share export

    private func exportShareLink() {
        guard let p = orchestrator.project else { return }
        let alert = NSAlert()
        alert.messageText = "Share 3D viewer"
        alert.informativeText = "Exports a self-contained HTML file with an embedded Three.js viewer. Set a password for the link."
        let pw = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        pw.placeholderString = "Password"
        alert.accessoryView = pw
        alert.addButton(withTitle: "Export")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "\(p.name.replacingOccurrences(of: "SiliconStudio: ", with: "").replacingOccurrences(of: " ", with: "_"))-share.html"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let html = WebShareExporter.html(project: p, password: pw.stringValue)
        do {
            try html.write(to: url, atomically: true, encoding: .utf8)
            exportStatus = "Share link exported — open \(url.lastPathComponent) in any browser"
        } catch {
            exportStatus = "Share export failed: \(error.localizedDescription)"
        }
    }

    // MARK: Firmware export

    private func exportFirmware() {
        guard let p = orchestrator.project else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = firmwareTarget == 0 ? [.init(filenameExtension: "ino") ?? .plainText] : [.init(filenameExtension: "c") ?? .plainText]
        panel.nameFieldStringValue = "\(p.name.replacingOccurrences(of: "SiliconStudio: ", with: "").replacingOccurrences(of: " ", with: "_")).\(firmwareTarget == 0 ? "ino" : "c")"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let source = firmwareTarget == 0 ? FirmwareGenerator.arduinoSketch(p)
                                          : FirmwareGenerator.espIdfMain(p)
        do {
            try source.write(to: url, atomically: true, encoding: .utf8)
            exportStatus = "Firmware written to \(url.lastPathComponent)"
        } catch {
            exportStatus = "Firmware export failed: \(error.localizedDescription)"
        }
    }

    private func generateWithDiff() {
        // Element requests ("generate a temperature sensor", "make a gps
        // module") are parts, not boards — don't rebuild the whole PCB.
        // With a live design we place the part; without one we explain.
        if Self.isElementPrompt(orchestrator.prompt) {
            var desc = orchestrator.prompt
            let verbs = ["generate", "design", "make", "create", "build",
                         "new", "add", "i need", "i want", "please"]
            var stripped = true
            while stripped {
                stripped = false
                let dl = desc.lowercased()
                for v in verbs where dl.hasPrefix(v + " ") {
                    desc = String(desc.dropFirst(v.count))
                        .trimmingCharacters(in: .whitespaces)
                    stripped = true
                }
                if dl.hasPrefix("a ") || dl.hasPrefix("an ") || dl.hasPrefix("the ") {
                    desc = String(desc.dropFirst(2))
                        .trimmingCharacters(in: .whitespaces)
                    stripped = true
                }
            }
            desc = desc.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            chatMessages.append(ChatMessage(role: "user", text: orchestrator.prompt))
            if orchestrator.project != nil && !desc.isEmpty {
                chatMessages.append(ChatMessage(role: "assistant",
                                                text: addComponent(desc)))
            } else {
                chatMessages.append(ChatMessage(role: "assistant", text: """
                    That's an element request, not a board — I won't rebuild the PCB for it.
                    • Generate a board first, then say "add \(desc.isEmpty ? "<part>" : desc)" or "use element \(desc.isEmpty ? "<name>" : desc)" in chat to place it.
                    • For a novel element: "invent \(desc.isEmpty ? "<description>" : desc)" gives a full engineering card.
                    • For a device: describe the whole product (e.g. "esp32 weather station with display").
                    """))
            }
            return
        }
        let old = orchestrator.project
        orchestrator.generate()
        // Diff computed when new project lands via onChange below
        pendingDiffOld = old
    }

    /// "Run Board Simulation" — toggles the powered-board workflow: neon
    /// energy packets flow along every net while the log narrates what each
    /// subsystem is doing (power rails, MCU, display, radio, sensor).
    @MainActor
    private func toggleBoardSimulation() {
        if workflowPlaying {
            workflowPlaying = false
            workflowLines = []
            return
        }
        workflowPlaying = true
        workflowLines = []
        centerTab = .threeD
        Task { @MainActor in
            let cycle = [
                "Battery discharging → VBUS 5V",
                "PMIC regulating → 3.3V rail",
                "MCU executing firmware",
                "Display refreshing pixels",
                "LoRa radio transmitting",
                "BME280 sampling environment",
                "Watchdog tick — steady state",
            ]
            var i = 0
            while workflowPlaying {
                workflowLines.append(cycle[i % cycle.count])
                if workflowLines.count > 8 { workflowLines.removeFirst() }
                i += 1
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    @State private var pendingDiffOld: HardwareProject? = nil

    private static func findSCNView(in view: NSView?) -> SCNView? {
        guard let view else { return nil }
        if let scn = view as? SCNView { return scn }
        for sub in view.subviews {
            if let found = findSCNView(in: sub) { return found }
        }
        return nil
    }

    private func rerun() {
        orchestrator.rerunSimulation(supply: supplyVoltage,
                                     load: loadResistance,
                                     capUF: decouplingCap)
    }

    // MARK: Export

    private func exportManufacturingFiles() {
        guard let project = orchestrator.project else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Export Here"
        panel.message = "Choose a folder for manufacturing files"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportStatus = "Resolving JLCPCB part numbers…"
        Task {
            let lcsc = await JLCPartsClient.resolveLCSC(project)
            let result = ManufacturingExporter.exportAll(project: project, to: url, lcsc: lcsc)
            let quoteNote = ManufacturingExporter.fabQuote(project, lcsc: lcsc).summary
            // Fab-grade sign-off: if KiCad's kicad-cli is installed, run a
            // real DRC on the exported board and append the verdict.
            var drcNote = ""
            if let boardName = result.written.first(where: { $0.hasSuffix(".kicad_pcb") }) {
                let boardPath = url.appendingPathComponent(boardName).path
                drcNote = await Task.detached {
                    guard let report = KiCadDrcRunner.drc(boardPath: boardPath) else { return "" }
                    return report.violations.isEmpty
                        ? " · KiCad DRC clean"
                        : " · KiCad DRC: \(report.errorCount) error(s), \(report.warningCount) warning(s)"
                }.value
            }
            await MainActor.run {
                if result.errors.isEmpty {
                    exportStatus = "Wrote \(result.written.count) files to \(url.lastPathComponent)\(drcNote) — \(quoteNote)"
                } else {
                    exportStatus = "Errors: \(result.errors.joined(separator: ", "))\(drcNote)"
                }
            }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
