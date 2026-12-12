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

    /// Synchronous route: writes DSN, runs `java -jar`, parses SES, returns
    /// the project with freerouting's wires. Safe to call off-main.
    /// - Parameter passes: max router passes (-mp). 100 is freerouting's default.
    static func route(project: HardwareProject, passes: Int = 100,
                      workDir: URL? = nil) -> RouteResult? {
        guard let jar = locateJar() else { return nil }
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
        // -l log file. Runs headless on the .dsn directly.
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/java")
        proc.arguments = ["-jar", jar.path,
                          "-de", dsnURL.path,
                          "-do", sesURL.path,
                          "-mp", "\(passes)",
                          "-l", logURL.path]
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

        for block in wireBlocks(in: ses) {
            guard let coords = pathCoords(in: block), coords.count >= 4,
                  let name = netName(in: block),
                  let idx = netIndex[name] else { continue }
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
        return (traces, widths, netIdx, bestWire)
    }

    // MARK: - SES parsing

    /// Extracts each top-level `(wire ...)` block via paren balancing.
    static func wireBlocks(in ses: String) -> [String] {
        var blocks: [String] = []
        var searchFrom = ses.startIndex
        while let r = ses.range(of: "(wire", range: searchFrom..<ses.endIndex) {
            var depth = 0
            var j = r.lowerBound
            var inString = false
            var end = ses.endIndex
            while j < ses.endIndex {
                let ch = ses[j]
                if ch == "\"" { inString.toggle() }
                if !inString {
                    if ch == "(" { depth += 1 }
                    else if ch == ")" {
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

    /// Coordinate pairs inside a `(path LAYER x y ...)` group, in µm.
    static func pathCoords(in block: String) -> [Double]? {
        guard let r = block.range(of: "(path") else { return nil }
        let t = block[r.upperBound...]
        guard let close = t.firstIndex(of: ")") else { return nil }
        // Drop the layer token, then parse numbers.
        let body = t[..<close].drop(while: { $0 == " " || $0 == "\t" || $0 == "\n" })
        let nums = body.split { $0 == " " || $0 == "\t" || $0 == "\n" }
            .dropFirst()  // layer name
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
