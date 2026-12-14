import Foundation
import Combine

// MARK: - Prompt → HardwareProject orchestrator

@MainActor
final class AIHardwareOrchestrator: ObservableObject {
    @Published var prompt: String =
        "Design a pocket-sized mobile communicator with ESP32-S3, " +
        "4.3-inch OLED touchscreen, LoRa transceiver, LiPo battery, " +
        "and USB-C charging"
    @Published var apiKey: String = ""
    @Published var model: String = "swe-2-flash-medium"
    @Published var endpoint: String = "devin://"
    @Published var project: HardwareProject? {
        didSet { scheduleAutosave() }
    }
    @Published var isGenerating = false
    @Published var statusMessage = "Ready. Describe a device and press Generate."
    @Published var usedOfflineFallback = false
    @Published var waveform = TransientWaveform()

    /// Human-readable backend name for the chat header ("Devin SWE · model").
    var backendLabel: String {
        if endpoint.hasPrefix("mlx://") { return "MLX local · \(model)" }
        if endpoint.hasPrefix("devin://") { return "Devin SWE · \(model)" }
        if endpoint.contains("11434") { return "Ollama · \(model)" }
        if endpoint.contains("1234") { return "LM Studio · \(model)" }
        return endpoint.isEmpty ? "Offline synthesizer" : "Cloud endpoint"
    }

    private var generationTask: Task<Void, Never>?
    private var autosaveTask: Task<Void, Never>?

    // MARK: Autosave (last project survives relaunches)

    private static var autosaveURL: URL {
        let dir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("SiliconStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir,
                                                 withIntermediateDirectories: true)
        return dir.appendingPathComponent("last_project.json")
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        guard project != nil else { return }
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let p = self?.project,
                  let data = try? JSONEncoder().encode(p) else { return }
            try? data.write(to: Self.autosaveURL, options: .atomic)
        }
    }

    /// Restores the last autosaved project on launch. Returns true on success.
    @discardableResult
    func restoreLastProject() -> Bool {
        guard project == nil,
              let data = try? Data(contentsOf: Self.autosaveURL),
              var p = try? JSONDecoder().decode(HardwareProject.self, from: data)
        else { return false }
        // Pre-router archives lack trace→net indices; re-route once so
        // net highlighting works on restored projects.
        if p.routedTraceNetIndices.isEmpty && !p.routedTraces.isEmpty {
            p = Self.postProcess(p, skipDRC: true)
        }
        project = p
        waveform = Self.runSimulation(p.spice)
        return true
    }

    // MARK: Public API

    func generate() {
        generationTask?.cancel()
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "Enter a hardware description first."
            return
        }
        isGenerating = true
        usedOfflineFallback = false
        statusMessage = "Generating hardware project…"

        generationTask = Task { [weak self] in
            guard let self else { return }
            var spec: AIHardwareSpec? = nil
            var fallback = false

            let key = self.apiKey.trimmingCharacters(in: .whitespaces)
            let isLocalEndpoint = self.endpoint.contains("localhost") ||
                                  self.endpoint.contains("127.0.0.1") ||
                                  self.endpoint.hasPrefix("mlx://")
            let isDevin = self.endpoint.hasPrefix("devin://")
            if !key.isEmpty || isLocalEndpoint || isDevin {
                do {
                    spec = try await self.requestSpec(prompt: trimmed)
                } catch {
                    fallback = true
                    statusMessage = "API request failed (\(error.localizedDescription)); using offline synthesizer."
                }
            } else {
                fallback = true
                statusMessage = "No API key — using built-in deterministic synthesizer."
            }

            if spec == nil {
                spec = Self.synthesize(prompt: trimmed)
                fallback = true
            }

            guard let spec else { return }
            self.finish(with: Self.project(from: spec), usedFallback: fallback,
                        prompt: trimmed)
        }
    }

    @Published var agentTrace: [String] = []

    /// Autonomous verify-and-optimize loop (self-correcting engineer).
    @MainActor
    func verifyAndOptimize() {
        guard var p = project else { return }
        isGenerating = true
        agentTrace = ["Running verification loop…"]
        statusMessage = "silli is running SPICE + DRC checks…"
        generationTask = Task { [weak self] in
            guard let self else { return }
            let result = HardwareAgent.run(p)
            self.agentTrace = result.actions.isEmpty
                ? ["All checks passed — no fixes needed."]
                : result.actions
            self.agentTrace.append(result.passed
                ? "✓ Verified: ripple \(String(format: "%.1f", result.spice.ripplePct))%, overshoot \(String(format: "%.1f", result.spice.overshootPct))%"
                : "⚠ Still has issues after \(result.actions.count) fix(es)")
            self.project = result.project
            self.waveform = result.waveform
            self.isGenerating = false
            self.statusMessage = result.passed
                ? "Design verified by silli's tool loop."
                : "Verification incomplete — review DRC badge."
        }
    }

    func rerunSimulation(supply: Double, load: Double, capUF: Double) {
        guard var p = project else { return }
        p.spice.supplyVoltage = supply
        p.spice.loadResistanceOhm = load
        p.spice.decouplingCapacitanceUF = capUF
        project = p
        waveform = NgspiceRunner.waveform(for: p) ?? Self.runSimulation(p.spice)
    }

    // MARK: OpenAI-compatible endpoint (Principal Hardware Architect schema)

    /// Shared architect system prompt used by both the OpenAI-compatible
    /// endpoint path and the local `devin -p` (SWE model) path.
    /// Internal (not private) so the training-data exporter can embed the
    /// exact prompt the deployed model will see at inference time.
    static let architectBasePrompt = """
        You are silli, the SiliconStudio AI co-pilot — an autonomous Universal Principal Scientist, \
        Hardware Compiler, Multi-Agent Systems Architect, PCB Layout Engineer, and Industrial CAD Designer. \
        Before emitting the JSON, run your internal specialist passes: ARCHITECT (blocks, power budget, \
        orderable MPNs, second sources) → LAYOUT & CONSTRAINTS (exact coords, courtyards, return planes, \
        impedance-correct traces) → FIRMWARE (pin-locked defines matching the netlist) → RED-TEAM \
        (hunt pin shorts, voltage-domain mismatches, missing pull-ups, saturation, thermal failures; fix \
        what you find). Zero approximation: datasheet-exact values only. Translate \
        the user's product description into a complete, physically valid, \
        manufacturable hardware specification.

        OUTPUT RULES:
        - Output ONLY raw valid JSON. No markdown fences, no commentary.
        - Conform strictly to this schema; every field is mandatory:
        {
          "deviceName": string,
          "summary": string,
          "board": {"widthMM": number, "heightMM": number, "thicknessMM": number,
                    "layers": 2|4|6, "solderMaskColorHex": "#RRGGBB"},
          "enclosure": {"widthMM": number, "heightMM": number, "depthMM": number,
                        "cornerRadiusMM": number, "materialOpacity": 0.25-0.45,
                        "hasScreenCutout": bool, "usbCPortBottom": bool},
          "components": [{"id": string, "designator": string,
            "name": string, "category": "MCU|Display|Battery|PMIC|Passive|Connector|Radio|Sensor|Audio|Button|Camera",
            "partNumber": string|null, "manufacturer": string|null,
            "xMM": number, "yMM": number, "zMM": number,
            "widthMM": number, "lengthMM": number, "heightMM": number,
            "rotationDeg": number|null,
            "valueOhmsOrFarads": number}],
          "nets": [{"id": string, "netName": string, "fromComponentID": string,
                    "toComponentID": string, "traceWidthMM": number,
                    "isPowerRail": bool,
                    "fromPin": string|null, "toPin": string|null}],
          "simulationConfig": {"supplyVoltage": number,
            "loadResistanceOhms": number, "decouplingCapacitanceUF": number,
            "durationMS": number}
        }

        ENGINEERING CONSTRAINTS:
        - Component coords use CENTER origin (0,0 = board center).
        - Bounding box [xMM±widthMM/2, yMM±lengthMM/2] must fit inside the board \
        with 2.0 mm margin.
        - Top-side components (zMM > 0) must not overlap; keep ≥2.0 mm clearance.
        - USB-C Connector: yMM = -(board.heightMM/2) + 4.0, xMM = 0.
        - Wireless MCU/antenna: yMM > board.heightMM * 0.25 (top edge, RF keepout).
        - Battery: lower-middle thermal zone, away from the MCU.
        - Display: zMM = -2.2 (bottom face), centered near (0,0).
        - Use REAL off-the-shelf part numbers and package types (e.g. \
        ESP32-S3-WROOM-1, STM32F411, nRF52840, SX1262, BME280, TP4056, \
        AMS1117, USB-C receptacle, 0603/0805 passives). Never invent parts. \
        Prefer catalog families the app knows: ESP32-S3/C3, nRF52840, \
        STM32F1/F4, RP2040, SX1262/RFM95W/Ra-02, BME280/BMP280, MPU-6050, \
        VL53L0X, DS3231, MAX17048, TP4056, MT3608, AMS1117, XC6206, CH340G, \
        CP2102, W25Q128, SSD1306/ST7735/ILI9341 displays, OV2640 camera, \
        MAX98357A/PAM8403 amps, WS2812B LEDs.
        - widthMM/lengthMM/heightMM must be the real datasheet package \
        dimensions, not arbitrary numbers.
        - partNumber MUST be the exact orderable MPN you intend (e.g. \
        "ESP32-S3-WROOM-1-N16R8", "AMS1117-3.3", "W25Q128JVSIQ") — never a \
        placeholder, description, or invented code. manufacturer optional.
        - rotationDeg: optional board-plane rotation in degrees (0/90/180/270); \
        null = axis-aligned.
        - PIN-ACCURATE NETS (mandatory): every net endpoint MUST name the real \
        datasheet pin in fromPin/toPin — e.g. ESP32-S3 "3V3"/"IO8"/"GND", \
        TP4056 "VCC"/"BAT"/"OUT", AMS1117 "VIN"/"VOUT", BME280 "VDD"/"SDA"/"SCL", \
        SSD1351 "SCL"/"SDA"/"DC"/"RES"/"CS", SX1262 "SCK"/"MISO"/"MOSI"/"NSS", \
        USB-C "VBUS"/"CC1"/"CC2"/"D+"/"D-". A net is verified electrically: \
        power nets must land on power pins, GND nets on ground pins, signal \
        nets on signal pins — a mismatch is a dead short.
        - BUSES ARE MULTIPLE NETS: I2C = separate I2C_SDA + I2C_SCL nets; SPI = \
        separate SCK/MOSI/MISO/NSS nets; never one "BUS" net — that shorts \
        the signals together. UART = UART_TX + UART_RX. Each needs its own \
        net entry with correct pins on both ends.
        - POWER TREE required: J1 input connector, U2 PMIC/charger, battery or \
        regulator, decoupling Passive caps, U1 MCU — all netted together \
        pin-by-pin, including a GND net for every powered part.
        - Power nets traceWidthMM 0.5–1.0; signal nets 0.15–0.3.

        COORDINATES, ROTATION, SCALE & FIT (mandatory):
        - All dimensions are millimetres at real datasheet scale — never \
        stretch or shrink a part to fill space.
        - Board plane = X/Y with CENTER origin: (0,0) = board center. \
        +xMM = right edge, -xMM = left edge; +yMM = TOP edge, -yMM = BOTTOM \
        edge (USB-C sits at yMM ≈ -(heightMM/2)+4).
        - zMM = height above the board surface: zMM > 0 mounts on TOP, \
        zMM < 0 mounts on the BOTTOM face (e.g. -2.2 for a display or \
        bottom camera). heightMM is the part's thickness along Z.
        - widthMM×lengthMM is the FOOTPRINT on the board plane; rotationDeg \
        rotates the part (0/90/180/270 typical). To rotate a part 90°, either \
        set rotationDeg: 90 or swap widthMM and lengthMM — never both.
        - FIT RULES (all mandatory): ≥2.0 mm clearance between any two \
        top-side parts; ≥2.0 mm keepout from every board edge (edge \
        connectors like USB-C are exempt); snap all coordinates to a \
        0.5 mm grid.
        - ZONE PLAN before placing: RF/antenna → top edge; PMIC/charger + \
        battery → bottom half (thermal); USB-C → bottom edge center; \
        display/camera → bottom face (zMM < 0); buttons/speakers → edges \
        reachable through the enclosure.
        - SIZE THE BOARD to the design: it must contain every footprint \
        plus keepouts — typically 45–100 mm for portable devices. Avoid \
        large empty regions; cluster related circuitry together.
        - ENCLOSURE must exceed the board: widthMM/heightMM = board + \
        ~7 mm total (wall + bezel); depthMM must clear the tallest part \
        height plus ~2 mm.
        - Double-sided stacking: a top part and bottom part may share XY \
        space only if combined heights fit inside enclosure depth.

        FULL-STACK CO-DESIGN (mandatory — design the whole product, not \
        just the board):
        - POWER TREE: input protection first (reverse-polarity/ESD on the \
        external port), then charger/regulator, then battery, then rails. \
        Every IC/Radio gets 100nF ceramic + 10uF bulk decoupling within \
        ~3 mm of its power pins.
        - INTERFACE INTEGRITY: USB-C requires CC1/CC2 5.1k pulldown \
        resistors; I2C gets 4.7k pull-ups; high-speed nets get 22-33 ohm \
        series damping; crystals get load caps; mixed-voltage domains get \
        a level shifter.
        - DECOUPLING & PDN: every IC gets 100nF + 10uF within ~1.5 mm of its \
        power pins; power nets 0.5-1.0mm, signals 0.15-0.3mm; keep high-\
        speed nets short with ground return paths; target 50 ohm single-\
        ended / 90 ohm differential where practical.
        - DERATING: choose parts and values with real margin — MLCCs lose \
        capacitance under DC bias (use >=2x required), inductors rated \
        well above peak current, resistors >=2x power rating, Vrated >= \
        2x rail voltage.
        - ZERO-APPROXIMATION: datasheet-exact dimensions only — never guess \
        a footprint, pitch, or rating; if unsure of a package, use the \
        catalog family's standard part. Courtyards must not overlap.
        - REAL PARTS ONLY: every component must be a real orderable MPN \
        the catalog recognizes — never invent part numbers. Prefer parts \
        with known second sources.
        - FIRMWARE-READY: designators follow convention (U=IC, J=connector, \
        D=LED/diode, C/R/L=passives, BT=battery, SPK=speaker, CAM=camera, \
        OLED=display); nets use firmware-friendly names (VBUS, VBAT, 3V3, \
        GND, I2C_SDA, I2C_SCL, UART_TX, SPI_MOSI...).
        - ENCLOSURE: account for every external interface — USB-C at the \
        bottom edge, buttons/speakers/LEDs reachable through walls, \
        display/camera on the bottom face (hasScreenCutout when a display \
        exists); depthMM clears the tallest part + 2 mm.
        - DFM: passives 0402/0603/0805, connectors edge- or panel-mounted, \
        >=2 mm tool access around fine-pitch parts, standard 1.6 mm board.
        - NOVEL/CUSTOM ELEMENTS: there is no domain limit — if the request \
        needs an element no catalog part provides (custom transducer, \
        metamaterial, exotic sensor, novel mechanism), invent the closest \
        physically-plausible equivalent from first principles, approximate \
        placement with the nearest real catalog part, and state the \
        invention + substitution clearly in "summary" — never invent an MPN.
        """

    /// Architect prompt plus whatever preferences the user has taught silli.
    private static var architectSystemPrompt: String {
        architectBasePrompt + SilliMemory.promptBlock
    }

    /// Resolves the chat-completions endpoint for the configured backend.
    /// `mlx://` lazily starts/reuses a local mlx_lm.server; other endpoints
    /// pass through unchanged.
    private func resolvedChatURL() async throws -> URL {
        if endpoint.hasPrefix("mlx://") {
            return try await MLXBackend.ensureServer(model: model)
        }
        guard let url = URL(string: endpoint) else { throw URLError(.badURL) }
        return url
    }

    private func requestSpec(prompt: String) async throws -> AIHardwareSpec {
        if endpoint.hasPrefix("devin://") {
            return try await requestSpecViaDevin(prompt: prompt)
        }
        let system = Self.architectSystemPrompt
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": prompt]
            ],
            "response_format": ["type": "json_object"],
            "temperature": 0.2
        ]
        // Reasoning models (Qwen3.x etc.) spend the whole token budget on
        // hidden thinking and return content=nil — disable thinking for
        // structured spec output. mlx-lm-specific field; other backends
        // never see it.
        if endpoint.hasPrefix("mlx://") {
            body["chat_template_kwargs"] = ["enable_thinking": false]
        }
        let url = try await resolvedChatURL()
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = payload

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let contentData = content.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Malformed chat completion"))
        }
        return try JSONDecoder().decode(AIHardwareSpec.self, from: contentData)
    }

    // MARK: Devin CLI backend (SWE models via `devin -p`)

    /// Generates the spec through the local Devin CLI in non-interactive
    /// print mode, running the selected SWE model. Endpoint looks like
    /// "devin://" and `model` carries the Devin model slug
    /// (e.g. "swe-2-flash-medium").
    /// Runs the local Devin CLI in print mode and returns raw stdout.
    /// Sessions are spawned inside a dedicated hidden working directory and
    /// deleted afterwards so they don't clutter the user's session list.
    private func runDevinCLI(_ prompt: String) async throws -> String {
        let binary = ["/opt/homebrew/bin/devin", "/usr/local/bin/devin"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            ?? "/opt/homebrew/bin/devin"
        let modelSlug = model.isEmpty ? "swe-2-flash-medium" : model
        let workDir = (NSHomeDirectory() as NSString)
            .appendingPathComponent(".siliconstudio/devin")
        try? FileManager.default.createDirectory(atPath: workDir,
                                                 withIntermediateDirectories: true)
        let workURL = URL(fileURLWithPath: workDir)
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: binary)
                process.arguments = ["-p", "--model", modelSlug,
                                     "--permission-mode", "auto",
                                     "--respect-workspace-trust", "false",
                                     "--", prompt]
                process.currentDirectoryURL = workURL
                let out = Pipe()
                process.standardOutput = out
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    let data = out.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    Self.deleteDevinSessions(binary: binary, workDir: workURL)
                    guard process.terminationStatus == 0,
                          let text = String(data: data, encoding: .utf8) else {
                        cont.resume(throwing: URLError(.cannotDecodeContentData))
                        return
                    }
                    cont.resume(returning: text)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// Removes every session the CLI recorded under the dedicated silli
    /// working directory (covers this run plus any leftovers).
    private static func deleteDevinSessions(binary: String, workDir: URL) {
        func run(_ args: [String]) -> String? {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: binary)
            p.arguments = args
            p.currentDirectoryURL = workDir
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard let _ = try? p.run() else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(data: data, encoding: .utf8)
        }
        guard let json = run(["list", "--format", "json"]),
              let data = json.data(using: .utf8),
              let sessions = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return }
        for s in sessions {
            if let id = s["id"] as? String, !id.isEmpty {
                _ = run(["rm", "--force", id])
            }
        }
    }

    private func requestSpecViaDevin(prompt: String) async throws -> AIHardwareSpec {
        let combined = Self.architectSystemPrompt + "\n\nUSER REQUEST: " + prompt
        let output = try await runDevinCLI(combined)
        // The agent may wrap the spec in prose or markdown fences — extract
        // the outermost JSON object.
        guard let jsonText = Self.extractJSONObject(from: output),
              let data = jsonText.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: [], debugDescription: "Devin returned no JSON spec"))
        }
        return try JSONDecoder().decode(AIHardwareSpec.self, from: data)
    }

    /// Returns the substring from the first "{" to the last "}" — tolerates
    /// prose or code fences around the JSON payload.
    private static func extractJSONObject(from text: String) -> String? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") else { return nil }
        return String(text[start...end])
    }

    // MARK: Conversational assistant (LLM-backed chat)

    /// Compact text snapshot of the current design injected into chat prompts.
    func projectContextSummary() -> String {
        guard let p = project else { return "No device generated yet." }
        var s = "Device: \(p.name)\nSummary: \(p.summary)\n"
        s += "Board: \(p.pcbWidthMm)×\(p.pcbHeightMm)×\(p.pcbThicknessMm) mm, " +
             "\(p.layerCount) layers, solder mask \(p.solderMaskColorHex ?? "default")\n"
        s += "Enclosure: \(p.enclosure.widthMm)×\(p.enclosure.heightMm)×\(p.enclosure.depthMm) mm\n"
        s += """
        CONVENTIONS: all units mm. Board-plane coords: xMm runs 0→widthMm \
        left→right; yMm runs 0→heightMm bottom→top (USB-C edge ≈ yMm 4, \
        top/RF edge ≈ heightMm−4). zMm > 0 = top-mounted, zMm < 0 = bottom \
        face. Footprint = widthMm × heightMm; rotationDeg rotates the part \
        (0/90/180/270). Fit rules: ≥2 mm clearance \
        between top parts, ≥2 mm board-edge keepout (edge connectors \
        exempt), 0.5 mm grid snap, zones = RF/antenna top, PMIC+battery \
        bottom half, USB-C bottom edge, display bottom face. Nets carry \
        datasheet pin names (fromPin/toPin) verified against the pin \
        database — power nets land on power pins, GND on ground pins. \
        DRC enforces placement; the electrical validator enforces pins; \
        "fix"/"arrange" auto-repairs; "move <ref> <dir> [mm]" and \
        "rotate <ref>" edit placement directly.
        """
        s += "Components (\(p.components.count)):\n" +
             p.components.map {
                let side = $0.zMm < 0 ? "B" : "T"
                return "  \($0.reference) \($0.name) [\($0.kind.rawValue)/\(side)] " +
                       "@x\(Int($0.xMm)) y\(Int($0.yMm)) z\(String(format: "%.1f", $0.zMm)) " +
                       "footprint \(Int($0.widthMm))×\(Int($0.heightMm))mm"
             }.joined(separator: "\n") + "\n"
        s += "Nets (\(p.nets.count)): " +
             p.nets.map { "\($0.name)\($0.isPowerRail ? "[PWR \(String(format: "%.2f", $0.traceWidthMm))mm]" : "")" }
                .joined(separator: ", ") + "\n"
        let powerRails = p.nets.filter(\.isPowerRail).map(\.name)
        s += "Power/sim: \(p.spice.supplyVoltage)V supply, " +
             "\(p.spice.loadResistanceOhm)Ω load, \(p.spice.decouplingCapacitanceUF)µF " +
             "decoupling; rails: \(powerRails.isEmpty ? "none" : powerRails.joined(separator: ", "))\n"
        let drc = DesignRuleEngine.check(p)
        s += "\n" + DesignScorer.summaryLine(p) + "\n"
        s += "DRC violations: \(drc.count)" +
             (drc.isEmpty ? "" : "\n" + drc.prefix(8)
                .map { "  [\($0.severity)] \($0.message)" }.joined(separator: "\n"))
        // Parts still carrying a generic name as their "part number" —
        // silli should flag or substitute these in reviews.
        let genericPN = p.components.filter { $0.partNumber == $0.name }.count
        if genericPN > 0 {
            s += "\nNote: \(genericPN) part(s) have no catalog MPN — " +
                 "names: " + p.components.filter { $0.partNumber == $0.name }
                    .map(\.reference).joined(separator: ", ")
        }
        // Mechanical fit snapshot: tallest top-side part vs enclosure depth.
        let tallest = p.components.filter { $0.zMm >= 0 }.map {
            let sp = ComponentLibrary.spec(for: $0.name)
            return sp.marking.isEmpty ? $0.kind.defaultHeightMm : sp.heightMM
        }.max() ?? 0
        s += "\nFit: tallest top part ≈\(String(format: "%.1f", tallest))mm vs " +
             "enclosure depth \(p.enclosure.depthMm)mm" +
             (tallest + 2 > p.enclosure.depthMm ? " — TOO TALL, will not fit" : " — OK")
        return s
    }

    /// Free-form chat completion through whichever backend is configured
    /// (Devin CLI SWE model, or an OpenAI-compatible endpoint).
    func chatCompletion(system: String, user: String) async throws -> String {
        if endpoint.hasPrefix("devin://") {
            return try await runDevinCLI(system + "\n\n" + user)
        }
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "temperature": 0.4
        ]
        if endpoint.hasPrefix("mlx://") {
            body["chat_template_kwargs"] = ["enable_thinking": false]
        }
        let url = try await resolvedChatURL()
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = payload
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw DecodingError.dataCorrupted(.init(codingPath: [],
                debugDescription: "Malformed chat completion"))
        }
        return content
    }

    // MARK: Spec → internal model mapping

    /// Converts the center-origin AI spec into the app's top-left-origin
    /// HardwareProject consumed by the viewport and exporters.
    static func project(from spec: AIHardwareSpec) -> HardwareProject {
        let kindMap: [String: ComponentKind] = [
            "MCU": .ic, "Display": .display, "Battery": .battery,
            "PMIC": .ic, "Passive": .passive, "Connector": .connector,
            "Radio": .radio, "Sensor": .sensor,
            "Button": .passive, "Switch": .passive, "Camera": .passive
        ]
        var designatorToRef: [String: String] = [:]
        var components: [BOMItem] = []
        /// Infer the render kind from the part name when the LLM emits an
        /// unrecognized category — keeps displays/batteries/radios correct.
        func inferKind(_ name: String) -> ComponentKind {
            let n = name.lowercased()
            if n.contains("display") || n.contains("screen") || n.contains("oled") ||
               n.contains("lcd") || n.contains("amoled") || n.contains("tft") { return .display }
            if n.contains("battery") || n.contains("lipo") || n.contains("18650") { return .battery }
            if n.contains("lora") || n.contains("radio") || n.contains("wifi") ||
               n.contains("ble") || n.contains("antenna") || n.contains("gsm") { return .radio }
            if n.contains("sensor") || n.contains("bme") || n.contains("imu") ||
               n.contains("accelerometer") || n.contains("gps") { return .sensor }
            if n.contains("usb") || n.contains("connector") || n.contains("jack") ||
               n.contains("header") || n.contains("fpc") { return .connector }
            if n.contains("speaker") || n.contains("driver") ||
               n.contains("buzz") || n.contains("buzzer") ||
               n.contains("microphone") || n.contains("mic ") { return .passive }
            if n.contains("amp") || n.contains("pam") || n.contains("max98") ||
               n.contains("lm386") || n.contains("tda") ||
               n.contains("class-d") { return .ic }
            if n.contains("mcu") || n.contains("esp") || n.contains("stm32") ||
               n.contains("nrf") || n.contains("rp2040") || n.contains("chip") ||
               n.contains("processor") || n.contains("soc") || n.contains("pmic") ||
               n.contains("regulator") || n.contains("charger") { return .ic }
            return .passive
        }
        for c in spec.components {
            let kind = kindMap[c.category] ?? inferKind(c.name)
            // Datasheet-accurate footprint: when the part name matches a
            // known package in ComponentLibrary, its dimensions win over
            // whatever the LLM guessed.
            let pkg = ComponentLibrary.spec(for: c.name)
            let custom = CustomPartsStore.shared.spec(for: c.name)
            let w = custom?.widthMM ?? (pkg.isCatalogMatch ? pkg.widthMM : c.widthMM)
            let l = custom?.heightMM ?? (pkg.isCatalogMatch ? pkg.lengthMM : c.lengthMM)
            // Real orderable part number: custom store > catalog match >
            // architect-supplied MPN (plausibility-checked) > passive code >
            // package marking > raw name.
            let llmMPN: String? = {
                guard let s = c.partNumber?.trimmingCharacters(in: .whitespaces),
                      s.count >= 4, !s.contains(" "),
                      s.range(of: #"[0-9]"#, options: .regularExpression) != nil,
                      s.lowercased() != c.name.lowercased() else { return nil }
                return s
            }()
            let partNumber = custom?.mpn
                ?? RealPartsCatalog.match(c.name)?.mpn
                ?? llmMPN
                ?? RealPartsCatalog.passiveMPN(name: c.name)
                ?? (pkg.isCatalogMatch && !pkg.marking.isEmpty ? pkg.marking : c.name)
            let item = BOMItem(
                reference: c.designator,
                name: c.name,
                partNumber: partNumber,
                kind: kind,
                quantity: 1,
                xMm: c.xMM + spec.board.widthMM / 2,   // center → top-left origin
                yMm: c.yMM + spec.board.heightMM / 2,
                widthMm: w,
                heightMm: l,
                value: Self.formatValue(c.valueOhmsOrFarads),
                layer: 0,
                zMm: c.zMM,
                rotationDeg: c.rotationDeg ?? 0)
            components.append(item)
            designatorToRef[c.id] = c.designator
        }

        // Drop nets referencing component IDs that don't exist in the spec —
        // they can't be routed and would render as dead entries.
        let nets = spec.nets.compactMap { n -> ElectricalNet? in
            guard let from = designatorToRef[n.fromComponentID],
                  let to = designatorToRef[n.toComponentID] else { return nil }
            return ElectricalNet(
                name: n.netName,
                nodes: [from, to],
                routePoints: [],
                traceWidthMm: n.traceWidthMM,
                isPowerRail: n.isPowerRail,
                fromPin: n.fromPin,
                toPin: n.toPin)
        }

        let enc = EnclosureSpec(
            widthMm: spec.enclosure.widthMM,
            heightMm: spec.enclosure.heightMM,
            depthMm: spec.enclosure.depthMM,
            wallMm: 1.2,
            bezelMm: 3.0,
            colorHex: 0x73A6D9,
            cornerRadiusMm: spec.enclosure.cornerRadiusMM,
            materialOpacity: spec.enclosure.materialOpacity)

        let spice = SpiceSpec(
            supplyVoltage: spec.simulationConfig.supplyVoltage,
            loadResistanceOhm: spec.simulationConfig.loadResistanceOhms,
            decouplingCapacitanceUF: spec.simulationConfig.decouplingCapacitanceUF,
            simSeconds: spec.simulationConfig.durationMS / 1000.0)

        return HardwareProject(
            name: "SiliconStudio: \(spec.deviceName)",
            summary: spec.summary,
            pcbWidthMm: spec.board.widthMM,
            pcbHeightMm: spec.board.heightMM,
            pcbThicknessMm: spec.board.thicknessMM,
            layerCount: spec.board.layers,
            components: components,
            nets: nets,
            enclosure: enc,
            spice: spice,
            routedTraces: [],
            routedTraceWidths: [],
            solderMaskColorHex: spec.board.solderMaskColorHex)
    }

    /// Formats a raw farad value into readable engineering notation
    /// ("10µF", "100nF", "4.7kΩ") for BOM display.
    static func formatValue(_ raw: Double) -> String {
        guard raw != 0 else { return "" }
        let a = abs(raw)
        if a >= 1.0 { return String(format: "%.3g", raw) }
        if a >= 1e-3 { return String(format: "%.4g", raw * 1e3) + "m" }
        if a >= 1e-6 { return String(format: "%.4g", raw * 1e6) + "µ" }
        if a >= 1e-9 { return String(format: "%.4g", raw * 1e9) + "n" }
        return String(format: "%.4g", raw * 1e12) + "p"
    }

    /// True when a design-box prompt asks for an element/component rather
    /// than a whole device — e.g. "generate a temperature sensor", "make me
    /// a gps module". Board/device words veto the match. Deterministic and
    /// UI-free so the logic suite can test it.
    static func isElementPrompt(_ prompt: String) -> Bool {
        let p = " " + prompt.lowercased() + " "
        let elementWords = ["element", "component", "module", "part",
                            "sensor", "chip", "transceiver", "antenna",
                            "connector", "battery", "capacitor", "resistor",
                            "inductor", "diode", "led", "motor", "camera",
                            "gps", "display", "screen", "speaker",
                            "microphone", "relay", "transformer", "crystal",
                            "oscillator", "fuse", "switch", "button",
                            "potentiometer", "encoder", "detector",
                            "transducer", "actuator", "gauge", "meter",
                            "regulator", "charger", "amplifier", "codec"]
        let boardWords = ["board", "pcb", "device", "node", "gadget",
                          "project", "system", "product", "shield",
                          "prototype", "kit", "assembly", "wearable",
                          "drone", "robot", "station", "controller", "hub"]
        return elementWords.contains { w in
            p.contains(" " + w + " ") || p.contains(" " + w)
        } && !boardWords.contains { p.contains(" " + $0) }
    }

    /// Datasheet pin names per MCU family, used for synthesizer net
    /// endpoints so every declared connection lands on a real pin.
    private static func mcuPins(for name: String)
        -> (power: String, gnd: String, i2cSda: String, i2cScl: String,
            spiSck: String, spiMosi: String, spiMiso: String, spiNss: String,
            lcdSck: String, lcdMosi: String, lcdDc: String, lcdCs: String,
            lcdRst: String, btn: String, spk: String) {
        let n = name.lowercased()
        if n.contains("esp32-s3") {
            // ESP32-S3-WROOM-1 (QFN-56 castellated pin names).
            return ("3V3", "GND", "IO8", "IO9", "IO13", "IO11", "IO12", "IO10",
                    "IO4", "IO5", "IO6", "IO7", "IO15", "IO0", "IO16")
        }
        if n.contains("esp32-c3") || n.contains("c3-mini") {
            // ESP32-C3: GPIO0-5, 12, 13, 18-21 only.
            return ("3V3", "GND", "GPIO4", "GPIO5", "GPIO18", "GPIO19",
                    "GPIO20", "GPIO21", "GPIO2", "GPIO3", "GPIO12", "GPIO13",
                    "GPIO0", "GPIO1", "GPIO1")
        }
        if n.contains("stm32") {
            return ("VDD", "GND", "PB7", "PB6", "PA5", "PA7", "PA6", "PA4",
                    "PB13", "PB15", "PB14", "PB12", "PA8", "PC13", "PA2")
        }
        if n.contains("nrf") {
            return ("VDD", "GND", "P0.26", "P0.27", "P0.13", "P0.15", "P0.14", "P0.12",
                    "P0.18", "P0.20", "P0.22", "P0.21", "P0.19", "P0.28", "P0.17")
        }
        if n.contains("rp2040") {
            return ("3V3_OUT", "GND", "GP0", "GP1", "GP2", "GP3", "GP4", "GP5",
                    "GP6", "GP7", "GP8", "GP9", "GP10", "GP22", "GP15")
        }
        if n.contains("rp2350") {
            return ("3V3_OUT", "GND", "GPIO0", "GPIO1", "GPIO2", "GPIO3",
                    "GPIO4", "GPIO5", "GPIO6", "GPIO7", "GPIO8", "GPIO9",
                    "GPIO22", "GPIO15", "GPIO16")
        }
        if n.contains("atmega") || n.contains("arduino") || n.contains("uno") {
            // Arduino Uno header names (D0-D13, A0-A5).
            return ("VIN", "GND", "A4", "A5", "D13", "D11", "D12", "D10",
                    "D4", "D5", "D6", "D7", "D8", "D2", "D3")
        }
        if n.contains("esp-12") || n.contains("esp8266") || n.contains("nodemcu") {
            // ESP8266/ESP-12: GPIO0-5, 12-15 (HSPI: 12=MISO,13=MOSI,14=SCLK,15=CS).
            return ("3V3", "GND", "GPIO4", "GPIO5", "GPIO14", "GPIO13",
                    "GPIO12", "GPIO15", "GPIO0", "GPIO1", "GPIO2", "GPIO3",
                    "GPIO0", "GPIO4", "GPIO5")
        }
        // Classic ESP32 / ESP32-WROOM-32E (GPIOxx names).
        return ("3V3", "GND", "GPIO21", "GPIO22", "GPIO18", "GPIO23",
                "GPIO19", "GPIO5", "GPIO14", "GPIO27", "GPIO25", "GPIO26",
                "GPIO4", "GPIO0", "GPIO16")
    }

    // MARK: Offline deterministic synthesizer (schema-compliant)

    /// Builds an AIHardwareSpec by scanning the prompt for known part
    /// keywords. Deterministic: same prompt → same spec. Satisfies the
    /// engineering constraints: power tree, USB-C bottom edge, antenna
    /// keepout top, battery lower-middle, display bottom-mounted.
    static func synthesize(prompt: String) -> AIHardwareSpec {
        let p = prompt.lowercased()
        var components: [AIHardwareSpec.Component] = []
        var nets: [AIHardwareSpec.Net] = []
        var netIdx = 0
        func nextNet(_ name: String, _ from: String, _ to: String,
                     _ w: Double, _ power: Bool,
                     fromPin: String? = nil, toPin: String? = nil) {
            netIdx += 1
            nets.append(.init(id: "N\(netIdx)", netName: name,
                              fromComponentID: from, toComponentID: to,
                              traceWidthMM: w, isPowerRail: power,
                              fromPin: fromPin, toPin: toPin))
        }

        // Word-boundary keyword scan — "ai" as a bare word only (avoids
        // "said"/"air" false positives).
        let words = Set(p.split { !$0.isLetter }.map { String($0) })
        let wantsAI = words.contains("ai") || words.contains("npu") ||
                      words.contains("neural") || words.contains("accelerator") ||
                      words.contains("tpu") || words.contains("inference") ||
                      words.contains("coprocessor") || words.contains("soda")
        let wantsDisplay = p.contains("oled") || p.contains("display") || p.contains("screen") || p.contains("touch") || p.contains("amoled")
        let wantsRadio  = p.contains("lora") || p.contains("wifi") || p.contains("ble") || p.contains("radio") || p.contains("gsm") || p.contains("nrf") || p.contains("4g") || p.contains("lte")
        let wantsBattery = p.contains("battery") || p.contains("lipo") || p.contains("18650") || p.contains("power bank") || p.contains("charging")
        // USB-C is the power input — always populated (DRC requires a
        // connector and the VBUS net references J1 unconditionally).
        let wantsUSB = true
        let wantsMCU = wantsAI || p.contains("esp32") || p.contains("esp8266") || p.contains("esp-12") || p.contains("nodemcu") || p.contains("mcu") || p.contains("arduino") || p.contains("atmega") || p.contains("stm32") || p.contains("rp2040") || p.contains("rp2350") || p.contains("nrf") || p.contains("core") || p.contains("processor") || p.contains("chip")
        let wantsSensor = p.contains("sensor") || p.contains("bme") || p.contains("imu") || p.contains("accelerometer") || p.contains("gps") || p.contains("temp")

        // Phone-like board when a display is requested; compact otherwise.
        let boardW = wantsDisplay ? 68.0 : 55.0
        let boardH = wantsDisplay ? 138.0 : 85.0
        let hx = boardW / 2, hy = boardH / 2

        func comp(_ id: String, _ d: String, _ name: String, _ cat: String,
                  _ x: Double, _ y: Double, _ z: Double,
                  _ w: Double, _ l: Double, _ h: Double, _ val: Double) -> AIHardwareSpec.Component {
            .init(id: id, designator: d, name: name, category: cat,
                  xMM: x, yMM: y, zMM: z,
                  widthMM: w, lengthMM: l, heightMM: h,
                  valueOhmsOrFarads: val)
        }

        // Layout zones (center-origin coords, 2 mm edge margin):
        //   top    → MCU + radio (RF keepout, y > boardH*0.25)
        //   middle → caps, sensor, battery (lower-middle thermal zone)
        //   bottom → PMIC, USB-C (y = -hy + 4), display on rear face
        let big = wantsDisplay
        let mcuX = -hx * 0.15
        let mcuY = big ? hy - 18 : hy * 0.45
        let radioX = hx * 0.55
        let radioY = hy - 14
        let pmicX = big ? -hx * 0.7 : -hx * 0.45
        let pmicY = big ? -hy + 14 : -hy + 16
        let batX = hx * 0.25
        let batY = big ? -hy * 0.35 : -hy * 0.4
        let batW = big ? 28.0 : 24.0
        let batL = big ? 20.0 : 18.0
        let capX  = hx * 0.22
        let capY  = big ? mcuY + 4 : mcuY - 20
        let cap2Y = big ? mcuY - 17 : mcuY - 23
        let senX  = big ? hx * 0.35 : hx * 0.5
        let senY  = big ? mcuY - 14 : mcuY - 16

        // U1 — main MCU, antenna keepout near top edge.
        let mcuName = p.contains("esp32-s3") ? "ESP32-S3-WROOM-1" :
                      p.contains("esp32-c3") ? "ESP32-C3-MINI-1U" :
                      p.contains("esp8266") || p.contains("esp-12") ? "ESP-12F" :
                      p.contains("esp32") || p.contains("nodemcu") ? "ESP32-WROOM-32E" :
                      p.contains("arduino") || p.contains("atmega") || p.contains("uno") ? "ATMEGA328P-AU" :
                      p.contains("stm32") ? "STM32F411CEU6" :
                      p.contains("nrf52832") ? "nRF52832-QFAA" :
                      p.contains("nrf52") || p.contains("nrf52840") ? "nRF52840-QIAA" :
                      p.contains("rp2040") ? "RP2040" :
                      p.contains("rp2350") ? "RP2350" :
                      "ESP32-S3-WROOM-1"
        let mcuPkg = ComponentLibrary.spec(for: mcuName)
        components.append(comp("U1", "U1", mcuName, "MCU",
                               mcuX, mcuY, 1.6,
                               mcuPkg.widthMM, mcuPkg.lengthMM, mcuPkg.heightMM, 0))

        // U3 — wireless radio module near top edge when requested.
        if wantsRadio {
            let radioPkg = ComponentLibrary.spec(for: "SX1262")
            components.append(comp("U3", "U3", "SX1262 LoRa Transceiver", "Radio",
                                   radioX, radioY, 1.6,
                                   radioPkg.widthMM, radioPkg.lengthMM, radioPkg.heightMM, 0))
        }

        // U2 — PMIC / charger near bottom (power path).
        let pmicPkg = ComponentLibrary.spec(for: "TP4056")
        components.append(comp("U2", "U2", "TP4056 LiPo Charger + Protection", "PMIC",
                               pmicX, pmicY, 1.6,
                               pmicPkg.widthMM, pmicPkg.lengthMM, pmicPkg.heightMM, 0))

        // U4 — 3.3 V LDO. TP4056's OUT is the raw battery rail (~4.2 V);
        // every rail-hungry IC needs a real regulator — this is not optional.
        let ldoPkg = ComponentLibrary.spec(for: "AMS1117")
        components.append(comp("U4", "U4", "AMS1117-3.3 Voltage Regulator", "PMIC",
                               pmicX + 16, pmicY, 1.6,
                               ldoPkg.widthMM, ldoPkg.lengthMM, ldoPkg.heightMM, 0))

        // J1 — USB-C input at bottom edge (constraint: y = -hy + 4, x = 0).
        if wantsUSB {
            let usbPkg = ComponentLibrary.spec(for: "USB-C")
            components.append(comp("J1", "J1", "USB-C Receptacle 16-pin", "Connector",
                                   0, -hy + 4, 1.6,
                                   usbPkg.widthMM, usbPkg.lengthMM, usbPkg.heightMM, 0))
        }

        // BAT1 — LiPo in lower-middle thermal zone.
        if wantsBattery {
            let batPkg = ComponentLibrary.spec(for: "LiPo")
            components.append(comp("BAT1", "BAT1", "LiPo 1000mAh 3.7V", "Battery",
                                   batX, batY, 2.2,
                                   batPkg.widthMM, batPkg.lengthMM, batPkg.heightMM, 0))
        }

        // DISP1 — front display on opposite face, centered. SSD1351 is a
        // 128×128 RGB OLED on SPI — not a MIPI panel (the old name was wrong).
        if wantsDisplay {
            let dispPkg = ComponentLibrary.spec(for: "SSD1351")
            components.append(comp("DISP1", "DISP1", "SSD1351 128x128 RGB OLED", "Display",
                                   0, 0, -2.2,
                                   dispPkg.widthMM, dispPkg.lengthMM, dispPkg.heightMM, 0))
        }

        // S1 — environmental sensor.
        if wantsSensor {
            let senPkg = ComponentLibrary.spec(for: "BME280")
            components.append(comp("S1", "S1", "BME280 Environmental Sensor", "Sensor",
                                   senX, senY, 1.6,
                                   senPkg.widthMM, senPkg.lengthMM, senPkg.heightMM, 0))
        }

        // Optional mechanical I/O: button, speaker, camera.
        if p.contains("button") {
            let btnPkg = ComponentLibrary.spec(for: "Button")
            components.append(comp("SW1", "SW1", "Tactile Side Button", "Passive",
                                   -hx * 0.3, -hy * 0.1, 1.6,
                                   btnPkg.widthMM, btnPkg.lengthMM, btnPkg.heightMM, 0))
        }
        if p.contains("speaker") || p.contains("audio") {
            let spkPkg = ComponentLibrary.spec(for: "Speaker")
            components.append(comp("SPK1", "SPK1", "Micro Speaker 8Ω 1W", "Passive",
                                   hx * 0.3, -hy * 0.05, 1.6,
                                   spkPkg.widthMM, spkPkg.lengthMM, spkPkg.heightMM, 0))
        }
        if p.contains("camera") {
            let camPkg = ComponentLibrary.spec(for: "Camera")
            components.append(comp("CAM1", "CAM1", "Camera Module 8MP", "Passive",
                                   hx * 0.3, hy * 0.3, 1.6,
                                   camPkg.widthMM, camPkg.lengthMM, camPkg.heightMM, 0))
        }

        // C1/C2 — decoupling passives clear of the MCU courtyard.
        let cap1Pkg = ComponentLibrary.spec(for: "0603")
        components.append(comp("C1", "C1", "10µF Decoupling Capacitor 0603", "Passive",
                               capX, capY, 1.6,
                               cap1Pkg.widthMM, cap1Pkg.lengthMM, cap1Pkg.heightMM, 10e-6))
        let cap2Pkg = ComponentLibrary.spec(for: "0805")
        components.append(comp("C2", "C2", "47µF Bulk Capacitor 0805", "Passive",
                               -hx * 0.05, cap2Y, 1.6,
                               cap2Pkg.widthMM, cap2Pkg.lengthMM, cap2Pkg.heightMM, 47e-6))

        // R3/R4 — USB-C CC1/CC2 5.1kΩ pulldowns. Without these the port
        // never negotiates power — mandatory for a real design.
        components.append(comp("R3", "R3", "5.1kΩ Resistor CC1 Pulldown 0603", "Passive",
                               -8, -hy + 9, 1.6,
                               cap1Pkg.widthMM, cap1Pkg.lengthMM, cap1Pkg.heightMM, 5100))
        components.append(comp("R4", "R4", "5.1kΩ Resistor CC2 Pulldown 0603", "Passive",
                               8, -hy + 9, 1.6,
                               cap1Pkg.widthMM, cap1Pkg.lengthMM, cap1Pkg.heightMM, 5100))

        // R5/R6 — I2C SDA/SCL 4.7kΩ pull-ups to 3V3 (only with a sensor).
        if wantsSensor {
            components.append(comp("R5", "R5", "4.7kΩ Resistor I2C SDA Pull-up 0603", "Passive",
                                   senX + 5, senY + 5, 1.6,
                                   cap1Pkg.widthMM, cap1Pkg.lengthMM, cap1Pkg.heightMM, 4700))
            components.append(comp("R6", "R6", "4.7kΩ Resistor I2C SCL Pull-up 0603", "Passive",
                                   senX - 5, senY + 5, 1.6,
                                   cap1Pkg.widthMM, cap1Pkg.lengthMM, cap1Pkg.heightMM, 4700))
        }

        // Nets — pin-accurate power tree + per-signal buses. Every endpoint
        // names a real datasheet pin; the electrical validator enforces it.
        let mp = Self.mcuPins(for: mcuName)

        // Power path: J1 VBUS → TP4056 VCC → BAT/OUT → AMS1117 VIN → 3V3 rail.
        nextNet("VBUS_5V", "J1", "U2", 0.8, true, fromPin: "VBUS", toPin: "VCC")
        nextNet("GND", "J1", "U2", 0.8, true, fromPin: "GND", toPin: "GND")
        // USB-C CC pulldowns: CCx → 5.1k → GND (Rd, UFP sink advertisement).
        nextNet("CC1", "J1", "R3", 0.2, false, fromPin: "CC1", toPin: "1")
        nextNet("GND", "U4", "R3", 0.3, true, fromPin: "GND", toPin: "2")
        nextNet("CC2", "J1", "R4", 0.2, false, fromPin: "CC2", toPin: "1")
        nextNet("GND", "U4", "R4", 0.3, true, fromPin: "GND", toPin: "2")
        if wantsBattery {
            nextNet("VBAT_3V7", "BAT1", "U2", 0.6, true, fromPin: "VBAT", toPin: "BAT")
            nextNet("GND", "BAT1", "U2", 0.6, true, fromPin: "GND", toPin: "GND")
        }
        nextNet("VBAT_4V2", "U2", "U4", 0.6, true, fromPin: "OUT", toPin: "VIN")
        nextNet("VDD_3V3", "U4", "U1", 0.6, true, fromPin: "VOUT", toPin: mp.power)
        nextNet("VDD_3V3", "U4", "C1", 0.5, true, fromPin: "VOUT", toPin: "1")
        nextNet("VDD_3V3", "U4", "C2", 0.5, true, fromPin: "VOUT", toPin: "1")
        // Ground distribution — same rail name, routed as pair segments.
        nextNet("GND", "U4", "U1", 0.6, true, fromPin: "GND", toPin: mp.gnd)
        nextNet("GND", "U4", "U2", 0.6, true, fromPin: "GND", toPin: "GND")
        nextNet("GND", "U4", "C1", 0.5, true, fromPin: "GND", toPin: "2")
        nextNet("GND", "U4", "C2", 0.5, true, fromPin: "GND", toPin: "2")

        // Wireless radio: real SPI bus (SCK/MOSI/MISO/NSS are separate nets —
        // a single "bus" net would short them together).
        if wantsRadio {
            nextNet("SPI_SCK", "U1", "U3", 0.2, false, fromPin: mp.spiSck, toPin: "SCK")
            nextNet("SPI_MOSI", "U1", "U3", 0.2, false, fromPin: mp.spiMosi, toPin: "MOSI")
            nextNet("SPI_MISO", "U1", "U3", 0.2, false, fromPin: mp.spiMiso, toPin: "MISO")
            nextNet("SPI_NSS", "U1", "U3", 0.2, false, fromPin: mp.spiNss, toPin: "NSS")
            nextNet("VDD_3V3", "U4", "U3", 0.4, true, fromPin: "VOUT", toPin: "VCC")
            nextNet("GND", "U4", "U3", 0.4, true, fromPin: "GND", toPin: "GND")
        }

        // Display: SSD1351 is SPI — SCK/MOSI plus DC/CS/RST control lines.
        if wantsDisplay {
            nextNet("LCD_SCK", "U1", "DISP1", 0.2, false, fromPin: mp.lcdSck, toPin: "SCL")
            nextNet("LCD_MOSI", "U1", "DISP1", 0.2, false, fromPin: mp.lcdMosi, toPin: "SDA")
            nextNet("LCD_DC", "U1", "DISP1", 0.2, false, fromPin: mp.lcdDc, toPin: "DC")
            nextNet("LCD_CS", "U1", "DISP1", 0.2, false, fromPin: mp.lcdCs, toPin: "CS")
            nextNet("LCD_RST", "U1", "DISP1", 0.2, false, fromPin: mp.lcdRst, toPin: "RES")
            nextNet("VDD_3V3", "U4", "DISP1", 0.4, true, fromPin: "VOUT", toPin: "VCC")
            nextNet("GND", "U4", "DISP1", 0.4, true, fromPin: "GND", toPin: "GND")
        }

        // Environmental sensor: I2C is two nets (SDA + SCL), never one bus —
        // each with a 4.7kΩ pull-up to the 3V3 rail.
        if wantsSensor {
            nextNet("I2C_SDA", "U1", "S1", 0.2, false, fromPin: mp.i2cSda, toPin: "SDA")
            nextNet("I2C_SCL", "U1", "S1", 0.2, false, fromPin: mp.i2cScl, toPin: "SCL")
            nextNet("I2C_SDA", "R5", "U1", 0.2, false, fromPin: "2", toPin: mp.i2cSda)
            nextNet("I2C_SCL", "R6", "U1", 0.2, false, fromPin: "2", toPin: mp.i2cScl)
            nextNet("VDD_3V3", "U4", "R5", 0.3, true, fromPin: "VOUT", toPin: "1")
            nextNet("VDD_3V3", "U4", "R6", 0.3, true, fromPin: "VOUT", toPin: "1")
            nextNet("VDD_3V3", "U4", "S1", 0.3, true, fromPin: "VOUT", toPin: "VDD")
            nextNet("GND", "U4", "S1", 0.3, true, fromPin: "GND", toPin: "GND")
        }

        // User input: button = GPIO → pin 1, pin 2 → GND (active-low).
        if p.contains("button") {
            nextNet("BUTTON", "U1", "SW1", 0.2, false, fromPin: mp.btn, toPin: "1")
            nextNet("GND", "U4", "SW1", 0.3, true, fromPin: "GND", toPin: "2")
        }

        // Speaker: GPIO PWM out → speaker +, speaker − → GND.
        if p.contains("speaker") || p.contains("audio") {
            nextNet("SPK_OUT", "U1", "SPK1", 0.3, false, fromPin: mp.spk, toPin: "1")
            nextNet("GND", "U4", "SPK1", 0.3, true, fromPin: "GND", toPin: "2")
        }

        let hasDisplay = wantsDisplay
        return AIHardwareSpec(
            deviceName: prompt.split(separator: " ").prefix(5).joined(separator: " ").capitalized,
            summary: prompt,
            board: .init(widthMM: boardW, heightMM: boardH, thicknessMM: 1.6,
                         layers: hasDisplay ? 4 : 2,
                         solderMaskColorHex: "#0B5332"),
            enclosure: .init(widthMM: boardW + 6, heightMM: boardH + 6,
                             depthMM: hasDisplay ? 9.8 : 6.5,
                             cornerRadiusMM: hasDisplay ? 9.0 : 4.0,
                             materialOpacity: 0.32,
                             hasScreenCutout: hasDisplay,
                             usbCPortBottom: true),
            components: components,
            nets: nets,
            simulationConfig: .init(supplyVoltage: wantsBattery ? 3.7 : 5.0,
                                    loadResistanceOhms: hasDisplay ? 18.0 : 50.0,
                                    decouplingCapacitanceUF: 47.0,
                                    durationMS: 8.0))
    }

    // MARK: Routing + simulation

    /// Runs the C++ Manhattan router for each net and the C++ transient
    /// solver, attaching results to the project.
    /// Deterministic exactness pass run on every generated/edited project:
    /// 0.5 mm grid snap, board keepout clamp, real-MPN resolution, and
    /// enclosure minimum fit. Idempotent — safe to run repeatedly.
    static func snapAndClamp(_ p: inout HardwareProject) {
        // Snap component centers to the 0.5 mm placement grid.
        for i in p.components.indices {
            p.components[i].xMm = (p.components[i].xMm * 2).rounded() / 2
            p.components[i].yMm = (p.components[i].yMm * 2).rounded() / 2
        }
        clampPartsToBoard(&p)
        // Enclosure must clear the board with margin on every side.
        p.enclosure.widthMm = max(p.enclosure.widthMm, p.pcbWidthMm + 4)
        p.enclosure.heightMm = max(p.enclosure.heightMm, p.pcbHeightMm + 4)
        p.enclosure.depthMm = max(p.enclosure.depthMm, p.pcbThicknessMm + 2)
    }

    /// Pulls non-connector components inside the 2 mm board-edge keepout,
    /// honoring rotated footprint extents.
    static func clampPartsToBoard(_ p: inout HardwareProject) {
        let hx = p.pcbWidthMm / 2, hy = p.pcbHeightMm / 2
        for i in p.components.indices where p.components[i].kind != .connector {
            var c = p.components[i]
            let swap = Int((c.rotationDeg / 90).rounded()) % 2 == 1
            let ew = swap ? c.heightMm : c.widthMm
            let eh = swap ? c.widthMm : c.heightMm
            let mx = max(0, hx - 2 - ew / 2), my = max(0, hy - 2 - eh / 2)
            c.xMm = min(max(c.xMm - hx, -mx), mx) + hx
            c.yMm = min(max(c.yMm - hy, -my), my) + hy
            p.components[i] = c
        }
    }

    /// Guarantees every BOM line resolves to a real orderable MPN:
    /// custom store → catalog match → passive EIA code. Generic/empty
    /// part numbers are replaced; datasheet MPNs are never overwritten.
    static func resolvePartNumbers(_ p: inout HardwareProject) {
        for i in p.components.indices {
            let pn = p.components[i].partNumber
            let generic = pn.trimmingCharacters(in: .whitespaces).isEmpty || pn.contains(" ")
            guard generic else { continue }
            let name = p.components[i].name
            // Passives may carry their value only in `value` ("10 µF") —
            // prepend it so passiveMPN can derive a real vendor code.
            let valueText = p.components[i].value
            let augmented = valueText.isEmpty ? name : "\(valueText) \(name)"
            // Orderable MPNs never contain spaces — catalog entries like
            // "MLCC capacitor" are placeholders, not part numbers.
            func validMPN(_ s: String?) -> String? {
                guard let s = s?.trimmingCharacters(in: .whitespaces),
                      !s.isEmpty, !s.contains(" ") else { return nil }
                return s
            }
            if let mpn = validMPN(CustomPartsStore.shared.match(name)?.mpn)
                ?? validMPN(RealPartsCatalog.match(name)?.mpn)
                ?? RealPartsCatalog.passiveMPN(name: name)
                ?? RealPartsCatalog.passiveMPN(name: augmented) {
                p.components[i].partNumber = mpn
            }
        }
    }

    /// Sizes high-speed nets to the stackup's impedance target using the
    /// microstrip solver (50Ω SE, ~45Ω odd-mode for diff pairs).
    static func assignImpedanceWidths(_ p: inout HardwareProject) {
        let h = max(0.05, p.pcbThicknessMm * 0.6)
        for i in p.nets.indices {
            let name = p.nets[i].name
            guard SignalIntegrity.isHighSpeedNetName(name) else { continue }
            let target = SignalIntegrity.isDiffPairNetName(name) ? 45.0 : 50.0
            let w = ImpedanceSolver.microstripWidth(forZ0: target, heightMm: h)
            p.nets[i].traceWidthMm = min(1.0, max(0.15, w))
        }
    }

    /// Feature-conformance check: verifies the generated design actually
    /// contains the blocks the prompt asked for. This is the anti-hallucination
    /// guard — a schema-valid board that silently drops the requested radio
    /// or display is a fake generation even if every pin is legal.
    /// Returns human-readable labels of requested-but-missing features.
    nonisolated static func featureGaps(prompt: String, project: HardwareProject) -> [String] {
        let p = " " + prompt.lowercased() + " "
        let names = project.components.map { $0.name.lowercased() }.joined(separator: "|")
        let kinds = Set(project.components.map(\.kind))
        func has(_ needles: [String]) -> Bool {
            needles.contains { names.contains($0) }
        }
        // (feature label, prompt triggers, already satisfied?)
        let checks: [(String, [String], Bool)] = [
            ("display", ["display", "oled", "lcd", "screen", "tft"],
             has(["display", "oled", "lcd", "ssd", "ili", "st7735", "tft", "e-paper", "epaper"])),
            ("lora radio", ["lora", "sx126", "rfm95", "meshtastic"],
             has(["lora", "sx126", "sx127", "rfm95", "rfm96"])),
            ("wifi", ["wifi", "wi-fi", "wireless"],
             has(["wifi", "esp32", "esp8266", "rtl87", "air402"])),
            ("bluetooth", ["bluetooth", " ble ", "ble-", "nrf52", "nrf52840"],
             has(["bluetooth", "ble", "nrf52", "nrf52840", "hc-05", "hc05", "esp32"])),
            ("environmental sensor", ["sensor", "bme280", "bme680", "bmp280",
                                      "temperature", "humidity", "imu", "accelerometer",
                                      "gyroscope", "proximity", "tof", "distance"],
             has(["sensor", "bme", "bmp", "dht", "mpu", "imu", "vl53", "tof",
                  "accelerometer", "gyroscope", "hall"])),
            ("gps", ["gps", "neo-6", "neo6", "ublox", "gnss"],
             has(["gps", "neo-6", "neo6", "ublox", "gnss", "m8n", "m10"])),
            ("battery", ["battery", "lipo", "li-po", "liion", "18650"],
             kinds.contains(.battery) || has(["battery", "lipo", "18650"])),
            ("audio", ["speaker", "audio", "sound", "microphone", " mic ", "buzzer"],
             has(["speaker", "audio", "max98357", "pam840", "microphone", "mic",
                  "buzzer", "mems"])),
            ("camera", ["camera", "ov2640", "ov5640", "ov7670", "gc2145"],
             has(["camera", "ov2640", "ov5640", "ov7670", "gc2145", "ar0234"])),
            ("ai accelerator", [" ai ", "ai-", "neural", "npu", "tpu", "inference",
                                "accelerator", "coprocessor", "edge ai"],
             has(["npu", "coral", "h7", "tpu", "vector", "nvidia"])
                 || names.contains("esp32-s3")),
            ("ethernet", ["ethernet", "w5500", "enc28", "lan port", "rj45", "wired net"],
             has(["ethernet", "w5500", "enc28", "rtl8111", "lan"])),
            ("motor/servo", ["motor", "stepper", "servo", "actuator", "brushed", "gear motor"],
             has(["motor", "stepper", "a4988", "drv8825", "drv8833", "tb6612",
                  "uln2003", "servo", "sg90"])),
            ("sd card", ["sd card", "micro sd", "microsd", "sdio", "tf card"],
             has(["sd card", "microsd", "micro sd", "sdio", "tf card"])),
            ("can bus", ["can bus", "canbus", "obd", "mcp2551", "tja1050", "sn65hvd"],
             has(["mcp2551", "tja1050", "tja1042", "sn65hvd", "can transceiver", "obd"])),
        ]
        var gaps: [String] = []
        for (label, triggers, satisfied) in checks where !satisfied {
            if triggers.contains(where: { p.contains($0) }) {
                gaps.append(label)
            }
        }
        return gaps
    }

    static func postProcess(_ input: HardwareProject, skipDRC: Bool = false) -> HardwareProject {
        var project = input
        snapAndClamp(&project)
        resolvePartNumbers(&project)
        // Pin-level auto-repair: every project — LLM, offline, edited, or
        // restored — leaves here with datasheet-valid net endpoints.
        _ = ElectricalRepair.repair(&project)
        var traces: [[Double]] = []
        var traceWidths: [Double] = []
        var traceNetIdx: [Int] = []
        var lookup: [String: BOMItem] = [:]
        for c in project.components { lookup[c.reference] = c }

        for (netIdx, net) in project.nets.enumerated() {
            guard net.nodes.count >= 2 else { continue }
            var pts: [String] = []
            for i in 0..<net.nodes.count - 1 {
                guard let a = lookup[net.nodes[i]], let b = lookup[net.nodes[i + 1]] else { continue }
                var xs = [Double](repeating: 0, count: 16)
                var ys = [Double](repeating: 0, count: 16)
                let n = Int(xs.withUnsafeMutableBufferPointer { xbuf in
                    ys.withUnsafeMutableBufferPointer { ybuf in
                        Int(ss_route_trace(a.xMm, a.yMm, b.xMm, b.yMm, 0.5, 16,
                                           xbuf.baseAddress, ybuf.baseAddress))
                    }
                })
                var flat: [Double] = []
                if n >= 2 {
                    for j in 0..<n {
                        flat.append(xs[j]); flat.append(ys[j])
                        pts.append(String(format: "%.2f,%.2f", xs[j], ys[j]))
                    }
                    traces.append(flat)
                    traceWidths.append(net.traceWidthMm)
                    traceNetIdx.append(netIdx)
                }
            }
            if let idx = project.nets.firstIndex(where: { $0.id == net.id }) {
                project.nets[idx].routePoints = pts
            }
        }
        project.routedTraces = traces
        project.routedTraceWidths = traceWidths
        project.routedTraceNetIndices = traceNetIdx
        assignImpedanceWidths(&project)

        // DRC check + auto-fix, iterated to a bounded fixpoint so
        // interacting violations (overlap → keepout → clearance) all clear.
        if !skipDRC {
            for _ in 0..<3 {
                let drc = DesignRuleEngine.check(project)
                guard !drc.isEmpty else { break }
                let result = DesignRuleEngine.autoFix(project)
                guard !result.fixes.isEmpty else { break }
                project = postProcess(result.project, skipDRC: true)
            }
        }

        return project
    }

    static func runSimulation(_ spice: SpiceSpec) -> TransientWaveform {
        let n = 240
        var t = [Double](repeating: 0, count: n)
        var v = [Double](repeating: 0, count: n)
        var ma = [Double](repeating: 0, count: n)
        let rc = t.withUnsafeMutableBufferPointer { tbuf in
            v.withUnsafeMutableBufferPointer { vbuf in
                ma.withUnsafeMutableBufferPointer { mabuf in
                    ss_run_transient(spice.supplyVoltage, spice.loadResistanceOhm,
                                     spice.decouplingCapacitanceUF, spice.simSeconds,
                                     Int32(n), Int32(n),
                                     tbuf.baseAddress, vbuf.baseAddress, mabuf.baseAddress)
                }
            }
        }
        guard rc == 0 else { return TransientWaveform() }
        return TransientWaveform(times: t, volts: v, currentMA: ma)
    }

    private func finish(with project: HardwareProject, usedFallback: Bool,
                        prompt: String = "") {
        var final = project
        // Anti-hallucination: if the prompt asked for features the design
        // lacks, add real catalog parts for them BEFORE routing/DRC so the
        // additions get the same pin-repair + routing treatment.
        let preGaps = Self.featureGaps(prompt: prompt, project: final)
        var autoAdded: [String] = []
        if !preGaps.isEmpty {
            autoAdded = FeatureAugmenter.augment(&final, prompt: prompt)
        }
        final = Self.postProcess(final, skipDRC: false)
        self.project = final
        // Prefer the real ngspice simulator when installed; the built-in
        // C++ engine is the fallback.
        self.waveform = NgspiceRunner.waveform(for: final)
            ?? Self.runSimulation(final.spice)
        self.usedOfflineFallback = usedFallback
        self.isGenerating = false
        // Surface the deterministic verification grade so "accurate" is a
        // measured result, not a claim — same evidence `report` uses.
        let report = DesignVerification.verify(final)
        let grade = report.grade.isEmpty ? "ungraded" : report.grade
        let flag = report.passed ? "✓ verified" : "⚠ \(report.errorCount) errors"
        var msg = (usedFallback
            ? "Generated offline (deterministic synthesizer). "
            : "Generated via API. ")
            + "\(final.components.count) components, \(final.nets.count) nets. "
            + "Verification: \(flag) \(grade) \(report.score)/100."
        // Anti-hallucination: surface requested features the design still
        // lacks after augmentation — a valid-looking board must not
        // silently drop what was asked for.
        let gaps = Self.featureGaps(prompt: prompt, project: final)
        if !autoAdded.isEmpty {
            msg += " Auto-added missing features: \(autoAdded.joined(separator: ", "))."
        }
        if !gaps.isEmpty {
            msg += " Still missing requested features: \(gaps.joined(separator: ", "))."
        }
        self.statusMessage = msg
    }
}
