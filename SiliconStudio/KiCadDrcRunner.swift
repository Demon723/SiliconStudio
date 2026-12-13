import Foundation

// MARK: - KiCad DRC integration
//
// Optional fab-grade sign-off: when KiCad's `kicad-cli` is installed we run
// `pcb drc` on the exported .kicad_pcb and parse the JSON report back into
// structured violations. Returns nil when the CLI is absent or the run
// fails — the export itself is never blocked.

enum KiCadDrcRunner {

    struct Violation: Equatable {
        var severity: String      // "error" | "warning" | "info"
        var type: String          // e.g. "clearance", "shorting_items"
        var description: String
    }

    struct Report {
        var violations: [Violation]
        var unconnectedCount: Int
        var errorCount: Int { violations.filter { $0.severity == "error" }.count }
        var warningCount: Int { violations.filter { $0.severity == "warning" }.count }
    }

    /// Candidate binary locations (macOS app bundle, Homebrew, PATH).
    static func locateBinary() -> String? {
        let candidates = [
            ProcessInfo.processInfo.environment["KICAD_CLI"],
            "/Applications/KiCad/KiCad.app/Contents/MacOS/kicad-cli",
            "/opt/homebrew/bin/kicad-cli",
            "/usr/local/bin/kicad-cli",
        ].compactMap { $0 }
        for c in candidates where FileManager.default.isExecutableFile(atPath: c) {
            return c
        }
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for dir in path.split(separator: ":") {
                let candidate = "\(dir)/kicad-cli"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    /// Runs `kicad-cli pcb drc` on the exported board. Nil when the CLI is
    /// missing or the run fails — callers should treat nil as "unavailable".
    static func drc(boardPath: String) -> Report? {
        guard let bin = locateBinary() else { return nil }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("siliconstudio-kicad-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let outURL = dir.appendingPathComponent("drc.json")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        // --severity-all reports every finding; --exit-code-violations makes
        // the exit code reflect violations, so we ignore terminationStatus
        // and rely on the JSON report alone.
        proc.arguments = [
            "pcb", "drc",
            "--format", "json",
            "--severity-all",
            "--units", "mm",
            "--output", outURL.path,
            boardPath,
        ]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return nil
        }
        guard let data = try? Data(contentsOf: outURL) else { return nil }
        return parseReport(data)
    }

    /// Parses `kicad-cli pcb drc --format json` output. Exposed for tests.
    static func parseReport(_ data: Data) -> Report? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var violations: [Violation] = []
        if let list = root["violations"] as? [[String: Any]] {
            for v in list {
                violations.append(Violation(
                    severity: v["severity"] as? String ?? "warning",
                    type: v["type"] as? String ?? "",
                    description: v["description"] as? String ?? ""))
            }
        }
        let unconnected = (root["unconnected_items"] as? [[String: Any]])?.count ?? 0
        return Report(violations: violations, unconnectedCount: unconnected)
    }
}
