import Foundation

// MARK: - ngspice integration
//
// Optional real-SPICE backend. When the ngspice binary is installed we run
// the project's netlist through the actual simulator and parse the wrdata
// output back into a TransientWaveform. Falls back to the built-in C++
// transient engine when ngspice is absent — same waveform shape either way.

enum NgspiceRunner {

    /// Candidate binary locations.
    static func locateBinary() -> String? {
        let candidates = [
            "/opt/homebrew/bin/ngspice",
            "/usr/local/bin/ngspice",
            "/Applications/ngspice.app/Contents/MacOS/ngspice",
        ]
        for c in candidates where FileManager.default.isExecutableFile(atPath: c) {
            return c
        }
        // PATH lookup.
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for dir in path.split(separator: ":") {
                let candidate = "\(dir)/ngspice"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    /// Runs `project.spice`'s netlist through ngspice and returns the V(VCC)
    /// transient. Returns nil when ngspice is missing or the run fails.
    static func waveform(for project: HardwareProject) -> TransientWaveform? {
        guard let bin = locateBinary() else { return nil }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("siliconstudio-ngspice-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let netURL = dir.appendingPathComponent("design.cir")
        let outURL = dir.appendingPathComponent("vout.csv")

        // spiceNetlist emits .tran + .end; append a .control block that runs
        // the sim and dumps V(VCC) to CSV via wrdata.
        var cir = ManufacturingExporter.spiceNetlist(project)
        // .end must come after .control/.endc in ngspice batch files.
        cir = cir.replacingOccurrences(of: ".end\n", with: "")
            .replacingOccurrences(of: ".end", with: "")
        cir += """

        .control
        run
        wrdata "\(outURL.path)" v(VCC)
        .endc
        .end

        """
        do {
            try cir.write(to: netURL, atomically: true, encoding: .utf8)
        } catch { return nil }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = ["-b", netURL.path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else { return nil }
        // wrdata may emit "vout.csv" or per-vector names like
        // "vout.csv_v(vcc)" — take whichever exists, preferring exact match.
        var candidates = [outURL]
        if let listing = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil) {
            candidates += listing.filter {
                $0.lastPathComponent.hasPrefix(outURL.lastPathComponent) &&
                $0 != outURL
            }
        }
        for url in candidates {
            if let text = try? String(contentsOf: url, encoding: .utf8),
               let wf = parseWrdata(text, sampleCount: 240) {
                return wf
            }
        }
        return nil
    }

    /// Parses ngspice wrdata output: header line "# time ...", then
    /// "<time>,<value>" rows (scale-aware: values may be in engineering
    /// notation — wrdata writes plain floats for our ranges).
    static func parseWrdata(_ text: String, sampleCount: Int) -> TransientWaveform? {
        var times: [Double] = []
        var volts: [Double] = []
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { continue }
            // wrdata emits space/tab-separated columns; accept commas too.
            let fields = t.contains(",")
                ? t.split(separator: ",")
                : t.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2,
                  let ti = Double(fields[0].trimmingCharacters(in: .whitespaces)),
                  let vi = Double(fields[1].trimmingCharacters(in: .whitespaces))
            else { continue }
            times.append(ti); volts.append(vi)
        }
        guard times.count >= 2 else { return nil }
        // Resample to sampleCount if ngspice produced a different count.
        if times.count != sampleCount {
            var rt = [Double](repeating: 0, count: sampleCount)
            var rv = [Double](repeating: 0, count: sampleCount)
            for i in 0..<sampleCount {
                let pos = Double(i) / Double(sampleCount - 1) * Double(times.count - 1)
                let lo = Int(pos), hi = min(times.count - 1, lo + 1)
                let f = pos - Double(lo)
                rt[i] = times[lo] + (times[hi] - times[lo]) * f
                rv[i] = volts[lo] + (volts[hi] - volts[lo]) * f
            }
            return TransientWaveform(times: rt, volts: rv,
                                     currentMA: [Double](repeating: 0, count: sampleCount))
        }
        return TransientWaveform(times: times, volts: volts,
                                 currentMA: [Double](repeating: 0, count: sampleCount))
    }
}
