import Foundation

// MARK: - Unified design verification report
//
// Deterministic "verification compiler": one pass aggregates every analysis
// domain — DRC, signal integrity, mechanical drop, exactness (grid/MPN), and
// the composite DesignScorer — into a single gradeable report. This is the
// same evidence the agent loop acts on, exposed as data.

struct VerificationIssue: Identifiable {
    let id = UUID()
    enum Domain: String {
        case drc = "DRC"
        case si = "SI"
        case mechanical = "MECH"
        case exactness = "EXACT"
        case electrical = "ELEC"
    }
    enum Level: String { case error = "ERR", warning = "WARN", info = "INFO" }
    var domain: Domain
    var level: Level
    var message: String
}

struct DesignReport {
    var issues: [VerificationIssue]
    var drcErrors: Int
    var drcWarnings: Int
    var siViolations: Int
    var siMarginal: Int
    var score: Int
    var grade: String
    var scorerLines: [String]
    var dropPeakForceN: Double
    var dropVerdict: String
    /// Components off the 0.5 mm placement grid.
    var gridViolations: Int
    /// BOM lines without a real orderable MPN.
    var genericMPNs: Int
    /// Routed copper net-index coverage (0…1); 1 = every trace mapped.
    var traceNetCoverage: Double
    /// Pin-level electrical errors (wrong pin class, phantom pins, shorts).
    var electricalErrors: Int

    /// Hard pass: zero errors anywhere plus exactness guarantees.
    var passed: Bool {
        drcErrors == 0 && siViolations == 0 && gridViolations == 0 &&
        genericMPNs == 0 && electricalErrors == 0
    }
    var errorCount: Int { issues.filter { $0.level == .error }.count }
    var warningCount: Int { issues.filter { $0.level == .warning }.count }
}

enum DesignVerification {

    /// Runs every check domain once. Pure function — no mutation, no I/O.
    static func verify(_ p: HardwareProject) -> DesignReport {
        var issues: [VerificationIssue] = []

        // 1. Design rules
        let drc = DesignRuleEngine.check(p)
        var drcE = 0, drcW = 0
        for v in drc {
            let lvl: VerificationIssue.Level =
                v.severity == .error ? .error : v.severity == .warning ? .warning : .info
            if v.severity == .error { drcE += 1 } else if v.severity == .warning { drcW += 1 }
            issues.append(.init(domain: .drc, level: lvl, message: v.message))
        }

        // 2. Signal integrity (high-speed nets only)
        var siV = 0, siM = 0
        for r in SignalIntegrity.analyze(p) where r.isHighSpeed {
            switch r.verdict {
            case "Violation":
                siV += 1
                issues.append(.init(domain: .si, level: .error,
                    message: "\(r.netName): SI violation — Z₀≈\(Int(r.impedanceOhm))Ω, \(Int(r.ringingPct))% ringing"))
            case "Marginal":
                siM += 1
                issues.append(.init(domain: .si, level: .warning,
                    message: "\(r.netName): marginal — Z₀≈\(Int(r.impedanceOhm))Ω"))
            default:
                break
            }
        }

        // 3. Mechanical drop survival
        let drop = MechanicalAnalysis.dropTest(p)
        if drop.peakForce > 400 {
            issues.append(.init(domain: .mechanical,
                level: drop.peakForce > 800 ? .error : .warning,
                message: "Drop: \(Int(drop.peakForce)) N peak — \(drop.verdict)"))
        }

        // 4. Exactness: grid placement + real MPNs + trace→net coverage
        var gridV = 0, mpnV = 0
        for c in p.components {
            let onGrid = abs(c.xMm * 2 - (c.xMm * 2).rounded()) < 0.001 &&
                         abs(c.yMm * 2 - (c.yMm * 2).rounded()) < 0.001
            if !onGrid {
                gridV += 1
                issues.append(.init(domain: .exactness, level: .warning,
                    message: "\(c.reference) at (\(c.xMm), \(c.yMm)) off 0.5mm grid"))
            }
            let pn = c.partNumber.trimmingCharacters(in: .whitespaces)
            // Generic = unresolved: empty, or the raw display name used as
            // a placeholder. Catalog-assigned descriptive codes (e.g. pouch
            // cells, which have no universal MPN) count as resolved.
            if pn.isEmpty || pn == c.name {
                mpnV += 1
                issues.append(.init(domain: .exactness, level: .warning,
                    message: "\(c.reference) \(c.name) has no orderable MPN"))
            }
        }
        let coverage = p.routedTraces.isEmpty ? 1.0 :
            Double(p.routedTraceNetIndices.count) / Double(p.routedTraces.count)
        if coverage < 1 {
            issues.append(.init(domain: .exactness, level: .info,
                message: "Trace→net mapping \(Int(coverage * 100))% — re-run postProcess to backfill"))
        }

        // 5. Electrical: pin-level datasheet validation
        let elecIssues = ElectricalValidator.validate(p)
        let elecE = elecIssues.filter { $0.level == .error }.count
        issues.append(contentsOf: elecIssues)

        // 6. Composite score
        let score = DesignScorer.evaluate(p)

        return DesignReport(
            issues: issues.sorted { rank($0.level) > rank($1.level) },
            drcErrors: drcE, drcWarnings: drcW,
            siViolations: siV, siMarginal: siM,
            score: score.score, grade: score.grade, scorerLines: score.lines,
            dropPeakForceN: drop.peakForce, dropVerdict: drop.verdict,
            gridViolations: gridV, genericMPNs: mpnV,
            traceNetCoverage: coverage, electricalErrors: elecE)
    }

    private static func rank(_ l: VerificationIssue.Level) -> Int {
        switch l { case .error: return 2; case .warning: return 1; case .info: return 0 }
    }

    /// Compact multi-line summary for chat / status surfaces.
    static func summary(_ r: DesignReport) -> String {
        var lines = [
            "VERIFICATION REPORT — \(r.grade) (\(r.score)/100) \(r.passed ? "PASS" : "FAIL")",
            "DRC \(r.drcErrors) err / \(r.drcWarnings) warn · SI \(r.siViolations) viol / \(r.siMarginal) marginal",
            "Drop peak \(Int(r.dropPeakForceN)) N — \(r.dropVerdict)",
            "Exactness: \(r.gridViolations) off-grid · \(r.genericMPNs) missing MPNs · net-map \(Int(r.traceNetCoverage * 100))%",
            "Electrical: \(r.electricalErrors) pin error(s)",
        ]
        let top = r.issues.prefix(8)
        if !top.isEmpty {
            lines.append("Top issues:")
            lines += top.map { "• [\($0.domain.rawValue)/\($0.level.rawValue)] \($0.message)" }
        }
        if !r.scorerLines.isEmpty {
            lines.append("Score deductions:")
            lines += r.scorerLines.prefix(5).map { "• \($0)" }
        }
        return lines.joined(separator: "\n")
    }
}
