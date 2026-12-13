import Foundation

// MARK: - Freerouting bridge
//
// Optional integration with freerouting (https://github.com/freerouting/freerouting),
// the open-source Specctra autorouter. When a freerouting jar is available we
// export the board as .dsn, run the router headlessly, and import the .ses
// session back as routedTraces. When absent, callers get a clear message —
// the built-in Manhattan router remains the default.

enum FreeroutingBridge {

    struct RouteResult {
        var project: HardwareProject
        var wiresImported: Int
        var message: String
    }

    /// Candidate jar locations, in priority order.
    static func jarCandidates() -> [URL] {
        var urls: [URL] = []
        if let env = ProcessInfo.processInfo.environment["FREEROUTING_JAR"],
           !env.isEmpty {
            urls.append(URL(fileURLWithPath: env))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        urls.append(home.appendingPathComponent("freerouting.jar"))
        urls.append(home.appendingPathComponent("Applications/freerouting/freerouting.jar"))
        urls.append(URL(fileURLWithPath: "/Applications/freerouting/freerouting.jar"))
        urls.append(URL(fileURLWithPath: "/opt/homebrew/bin/freerouting.jar"))
        return urls
    }

    /// First existing jar, or nil.
    static func locateJar() -> URL? {
        jarCandidates().first { FileManager.default.fileExists(atPath: $0.path) }
    }

    enum Tool {
        case jar(URL)    // run via `java -jar`
        case cli(URL)    // native freerouting-cli binary, same flags
    }

    /// Native CLI candidates (v2.x ships platform binaries alongside the jar).
    static func cliCandidates() -> [URL] {
        var urls: [URL] = []
        if let env = ProcessInfo.processInfo.environment["FREEROUTING_CLI"],
           !env.isEmpty {
            urls.append(URL(fileURLWithPath: env))
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        urls.append(home.appendingPathComponent("freerouting/freerouting-cli"))
        urls.append(URL(fileURLWithPath: "/opt/homebrew/bin/freerouting-cli"))
        urls.append(URL(fileURLWithPath: "/usr/local/bin/freerouting-cli"))
        return urls
    }

    /// Preferred router: native CLI first (no JVM startup cost), then jar.
    static func locateTool() -> Tool? {
        if let cli = cliCandidates().first(where: {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }) { return .cli(cli) }
        if let jar = locateJar() { return .jar(jar) }
        return nil
    }

    /// Synchronous route: writes DSN, runs `java -jar`, parses SES, returns
    /// the project with freerouting's wires. Safe to call off-main.
    /// - Parameter passes: max router passes (-mp). 100 is freerouting's default.
    static func route(project: HardwareProject, passes: Int = 100,
                      workDir: URL? = nil) -> RouteResult? {
        guard let tool = locateTool() else { return nil }
        let dir = workDir ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("siliconstudio-freerouting-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let base = dir.appendingPathComponent("board")
        let dsnURL = base.appendingPathExtension("dsn")
        let sesURL = base.appendingPathExtension("ses")
        let logURL = base.appendingPathExtension("log")

        do {
            try ManufacturingExporter.specctraDSN(project)
                .write(to: dsnURL, atomically: true, encoding: .utf8)
        } catch { return nil }

        // freerouting CLI: -de design in, -do session out, -mp passes,
        // -l log file. Runs headless on the .dsn directly — native binary
        // or `java -jar`, identical flags.
        let proc = Process()
        switch tool {
        case .cli(let bin):
            proc.executableURL = bin
            proc.arguments = ["-de", dsnURL.path,
                              "-do", sesURL.path,
                              "-mp", "\(passes)",
                              "-l", logURL.path]
        case .jar(let jar):
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/java")
            proc.arguments = ["-jar", jar.path,
                              "-de", dsnURL.path,
                              "-do", sesURL.path,
                              "-mp", "\(passes)",
                              "-l", logURL.path]
        }
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0,
              let ses = try? String(contentsOf: sesURL, encoding: .utf8) else {
            return nil
        }

        var routed = project
        let imported = importSES(ses, into: project)
        guard !imported.traces.isEmpty else {
            return RouteResult(project: routed, wiresImported: 0,
                               message: "freerouting produced no wires")
        }
        routed.routedTraces = imported.traces
        routed.routedTraceWidths = imported.widths
        routed.routedTraceNetIndices = imported.netIdx
        for i in routed.nets.indices {
            if let flat = imported.bestWire[routed.nets[i].name] {
                var pts: [String] = []
                var j = 0
                while j + 1 < flat.count {
                    pts.append(String(format: "%.2f,%.2f", flat[j], flat[j + 1]))
                    j += 2
                }
                routed.nets[i].routePoints = pts
            }
        }
        return RouteResult(project: routed, wiresImported: imported.traces.count,
                           message: "freerouting: \(imported.traces.count) wires imported")
    }

    /// Converts an SES session into routedTraces-compatible arrays plus the
    /// longest wire per net (for routePoints). Coordinates arrive in µm,
    /// y-up; converted to mm, y-down. Nets with no matching project net are
    /// skipped. Pure — no I/O.
    static func importSES(_ ses: String, into project: HardwareProject)
        -> (traces: [[Double]], widths: [Double], netIdx: [Int],
            bestWire: [String: [Double]]) {
        var traces: [[Double]] = []
        var widths: [Double] = []
        var netIdx: [Int] = []
        var bestWire: [String: [Double]] = [:]
        let netIndex: [String: Int] = Dictionary(
            uniqueKeysWithValues: project.nets.enumerated().map { ($0.element.name, $0.offset) })

        // Real freerouting SES nests wires inside (net ...) blocks under
        // (network_out ...) — iterate nets, then their wires.
        for nb in netBlocks(in: ses) {
            guard let name = netName(in: nb), let idx = netIndex[name] else { continue }
            for block in wireBlocks(in: nb) {
                guard let coords = pathCoords(in: block), coords.count >= 4 else { continue }
                var flat: [Double] = []
                flat.reserveCapacity(coords.count)
                var i = 0
                while i + 1 < coords.count {
                    flat.append(coords[i] / 1000.0)
                    flat.append(project.pcbHeightMm - coords[i + 1] / 1000.0)
                    i += 2
                }
                if flat.count >= 4 {
                    traces.append(flat)
                    widths.append(project.nets[idx].traceWidthMm)
                    netIdx.append(idx)
                    if flat.count > (bestWire[name]?.count ?? 0) {
                        bestWire[name] = flat
                    }
                }
            }
        }
        return (traces, widths, netIdx, bestWire)
    }

    // MARK: - SES parsing

    /// Extracts each top-level `(wire ...)` block via paren balancing.
    static func wireBlocks(in ses: String) -> [String] {
        balancedBlocks(prefixedBy: "(wire", in: ses)
    }

    /// Extracts each `(net NAME ...)` block. The char after "(net" must be a
    /// delimiter so `(network_out` isn't matched.
    static func netBlocks(in ses: String) -> [String] {
        var blocks: [String] = []
        var searchFrom = ses.startIndex
        while let r = ses.range(of: "(net", range: searchFrom..<ses.endIndex) {
            let after = r.upperBound
            guard after < ses.endIndex else { break }
            let ch = ses[after]
            guard ch == " " || ch == "\t" || ch == "\n" || ch == "\"" else {
                searchFrom = r.upperBound
                continue
            }
            // Paren-balance from r.lowerBound (same logic as wireBlocks).
            var depth = 0, j = r.lowerBound, inString = false, end = ses.endIndex
            while j < ses.endIndex {
                let c = ses[j]
                if c == "\"" { inString.toggle() }
                if !inString {
                    if c == "(" { depth += 1 }
                    else if c == ")" {
                        depth -= 1
                        if depth == 0 { end = ses.index(after: j); break }
                    }
                }
                j = ses.index(after: j)
            }
            blocks.append(String(ses[r.lowerBound..<end]))
            searchFrom = end
        }
        return blocks
    }

    /// Generic paren-balanced block extractor for a literal prefix.
    private static func balancedBlocks(prefixedBy prefix: String, in text: String) -> [String] {
        var blocks: [String] = []
        var searchFrom = text.startIndex
        while let r = text.range(of: prefix, range: searchFrom..<text.endIndex) {
            var depth = 0
            var j = r.lowerBound
            var inString = false
            var end = text.endIndex
            while j < text.endIndex {
                let ch = text[j]
                if ch == "\"" { inString.toggle() }
                if !inString {
                    if ch == "(" { depth += 1 }
                    else if ch == ")" {
                        depth -= 1
                        if depth == 0 { end = text.index(after: j); break }
                    }
                }
                j = text.index(after: j)
            }
            blocks.append(String(text[r.lowerBound..<end]))
            searchFrom = end
        }
        return blocks
    }

    /// Coordinate pairs inside a `(path LAYER WIDTH x y ...)` group, in µm.
    /// Real SES paths carry a width token after the layer — drop both.
    static func pathCoords(in block: String) -> [Double]? {
        guard let r = block.range(of: "(path") else { return nil }
        let t = block[r.upperBound...]
        guard let close = t.firstIndex(of: ")") else { return nil }
        // Drop layer + width tokens, then parse coordinate numbers.
        let body = t[..<close].drop(while: { $0 == " " || $0 == "\t" || $0 == "\n" })
        let nums = body.split { $0 == " " || $0 == "\t" || $0 == "\n" }
            .dropFirst(2)  // layer name + width (µm)
            .compactMap { Double($0) }
        return nums.count >= 4 && nums.count % 2 == 0 ? nums : nil
    }

    /// Net name inside a `(net "NAME" ...)` or `(net NAME ...)` group.
    static func netName(in block: String) -> String? {
        guard let r = block.range(of: "(net") else { return nil }
        var t = block[r.upperBound...]
            .drop(while: { $0 == " " || $0 == "\t" || $0 == "\n" })
        if t.first == "\"" {
            t = t.dropFirst()
            guard let end = t.firstIndex(of: "\"") else { return nil }
            return String(t[..<end])
        }
        let name = t.prefix { $0 != " " && $0 != "\t" && $0 != "\n" && $0 != ")" }
        return name.isEmpty ? nil : String(name)
    }
}
