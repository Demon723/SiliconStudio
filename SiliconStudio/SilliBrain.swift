import Foundation

// MARK: - Silli memory (persistent user preferences)
//
// Facts the user teaches silli ("remember: always use ESP32-S3", "forget
// battery") persist across launches in UserDefaults and are injected into
// both the generation architect prompt and the chat system context, so
// silli designs around them automatically.

enum SilliMemory {
    private static let key = "silli.learnedFacts"
    private static let maxFacts = 24

    static var facts: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    /// Facts formatted for prompt injection; empty string when none learned.
    static var promptBlock: String {
        let f = facts
        guard !f.isEmpty else { return "" }
        return "\n\nUSER PREFERENCES (learned, always honor these):\n" +
               f.map { "- \($0)" }.joined(separator: "\n")
    }

    /// Adds a fact (deduplicated, capped). Returns false if it was a dupe.
    @discardableResult
    static func remember(_ fact: String) -> Bool {
        var f = facts
        let clean = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        guard !f.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) else {
            return false
        }
        f.append(clean)
        if f.count > maxFacts { f.removeFirst(f.count - maxFacts) }
        UserDefaults.standard.set(f, forKey: key)
        return true
    }

    /// Removes facts containing `substring` (case-insensitive). Returns count.
    @discardableResult
    static func forget(matching substring: String) -> Int {
        var f = facts
        let before = f.count
        f.removeAll { $0.localizedCaseInsensitiveContains(substring) }
        UserDefaults.standard.set(f, forKey: key)
        return before - f.count
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

// MARK: - Design health score (0–100)
//
// Composite grade combining the mechanical, electrical, and integration
// checks the app already computes. Used by the `score` chat command, the
// top-bar badge, and the post-generation summary.

enum DesignScorer {
    struct Report {
        var score: Int          // 0–100
        var grade: String       // A+ … F
        var lines: [String]     // human-readable deductions
    }

    static func evaluate(_ p: HardwareProject) -> Report {
        var score = 100
        var lines: [String] = []

        // --- DRC ---
        let drc = DesignRuleEngine.check(p)
        let errors = drc.filter { $0.severity == .error }.count
        let warns = drc.filter { $0.severity == .warning }.count
        let drcHit = min(40, errors * 12 + warns * 4)
        if drcHit > 0 {
            score -= drcHit
            lines.append("DRC: \(errors) error(s), \(warns) warning(s) (−\(drcHit))")
        }

        // --- Signal integrity on high-speed nets ---
        let siBad = SignalIntegrity.analyze(p).filter {
            $0.isHighSpeed && $0.verdict != "OK"
        }.count
        if siBad > 0 {
            let hit = min(20, siBad * 8)
            score -= hit
            lines.append("Signal integrity: \(siBad) marginal/violating net(s) (−\(hit))")
        }

        // --- Mechanical fit ---
        let tallest = p.components.filter { $0.zMm >= 0 }.map {
            let sp = ComponentLibrary.spec(for: $0.name)
            return sp.marking.isEmpty ? $0.kind.defaultHeightMm : sp.heightMM
        }.max() ?? 0
        if tallest + 2 > p.enclosure.depthMm {
            score -= 20
            lines.append("Fit: tallest part \(String(format: "%.1f", tallest))mm exceeds " +
                         "enclosure depth \(p.enclosure.depthMm)mm (−20)")
        }

        // --- Power tree completeness ---
        let powerNets = p.nets.filter(\.isPowerRail).count
        let hasCharger = p.components.contains {
            let n = $0.name.lowercased()
            return n.contains("tp4056") || n.contains("charger") || n.contains("ip5306")
        }
        let hasReg = p.components.contains {
            let n = $0.name.lowercased()
            return n.contains("ams1117") || n.contains("tps") || n.contains("regulator") ||
                   n.contains("ldo") || n.contains("buck")
        }
        if powerNets == 0 {
            score -= 15
            lines.append("Power: no power rails defined (−15)")
        } else if !hasReg && !hasCharger {
            score -= 10
            lines.append("Power: no charger/regulator detected (−10)")
        }

        // --- Connectivity ---
        let unconnected = p.components.filter { c in
            !p.nets.contains { $0.nodes.contains(c.reference) }
        }.count
        if unconnected > 0 {
            let hit = min(15, unconnected * 3)
            score -= hit
            lines.append("Connectivity: \(unconnected) unconnected part(s) (−\(hit))")
        }

        // --- Component risk (single-source / obsolete flags) ---
        let risk = ComponentAdvisor.analyze(p).filter { $0.risk == .high }.count
        if risk > 0 {
            score -= min(10, risk * 4)
            lines.append("Supply chain: \(risk) high-risk part(s) (−\(min(10, risk * 4)))")
        }

        score = max(0, min(100, score))
        let grade: String =
            score >= 95 ? "A+" : score >= 90 ? "A" : score >= 85 ? "A−" :
            score >= 80 ? "B+" : score >= 75 ? "B" : score >= 70 ? "B−" :
            score >= 65 ? "C+" : score >= 60 ? "C" : score >= 50 ? "D" : "F"
        if lines.isEmpty { lines.append("All checks clean.") }
        return Report(score: score, grade: grade, lines: lines)
    }

    /// One-line summary for prompts and status surfaces.
    static func summaryLine(_ p: HardwareProject) -> String {
        let r = evaluate(p)
        return "Health \(r.score)/100 (\(r.grade))"
    }
}
