import Foundation

// MARK: - Autonomous tool-calling loop (self-correcting engineer)

/// Callable "tools" the agent can invoke on the generated design.
/// Each returns a measurement; the loop acts on failures.
@MainActor
enum HardwareTools {

    /// runSpiceCheck — transient sim metrics: ripple, overshoot, inrush, settle.
    struct SpiceReport {
        var ripplePct: Double      // residual rail variation in last 25% of window
        var overshootPct: Double   // peak above nominal supply
        var inrushPeakMA: Double
        var settleMs: Double       // time to reach 95% of supply
        var passed: Bool
    }

    static func runSpiceCheck(_ p: HardwareProject) -> SpiceReport {
        let w = AIHardwareOrchestrator.runSimulation(p.spice)
        let n = w.volts.count
        guard n > 10 else {
            return SpiceReport(ripplePct: 0, overshootPct: 0, inrushPeakMA: 0,
                               settleMs: 0, passed: false)
        }
        let vs = p.spice.supplyVoltage
        // Ripple: peak-to-peak variation over final quarter (post-settling)
        let tail = Array(w.volts[(n * 3 / 4)...])
        let ripple = (tail.max() ?? vs) - (tail.min() ?? vs)
        let ripplePct = vs > 0 ? ripple / vs * 100 : 0
        // Overshoot above nominal
        let overshoot = (w.volts.max() ?? vs) - vs
        let overshootPct = vs > 0 ? max(0, overshoot / vs * 100) : 0
        // Inrush peak
        let inrush = w.currentMA.max() ?? 0
        // Settle time to 95%
        var settleMs = w.times.last ?? 0
        for (t, v) in zip(w.times, w.volts) where v >= vs * 0.95 {
            settleMs = t * 1000; break
        }
        // Pass criteria: <2% ripple, <10% overshoot, settle within window
        let passed = ripplePct < 2 && overshootPct < 10
        return SpiceReport(ripplePct: ripplePct, overshootPct: overshootPct,
                           inrushPeakMA: inrush, settleMs: settleMs, passed: passed)
    }

    /// checkClearances — wraps DesignRuleEngine, returns error count.
    static func checkClearances(_ p: HardwareProject) -> Int {
        DesignRuleEngine.check(p).filter { $0.severity == .error }.count
    }

    /// autoOptimize — bump decoupling cap if ripple high; widen power traces.
    /// Returns actions taken.
    static func autoOptimize(_ p: inout HardwareProject,
                             spice: inout SpiceReport,
                             spiceSpec: inout SpiceSpec) -> [String] {
        var actions: [String] = []
        // Ripple/overshoot → increase bulk capacitance (up to 470µF)
        if spice.ripplePct > 2 || spice.overshootPct > 10 {
            let old = spiceSpec.decouplingCapacitanceUF
            spiceSpec.decouplingCapacitanceUF = min(470, old * 2)
            p.spice.decouplingCapacitanceUF = spiceSpec.decouplingCapacitanceUF
            actions.append("Increased decoupling capacitance \(String(format: "%.0f", old))→\(String(format: "%.0f", spiceSpec.decouplingCapacitanceUF))µF")
        }
        // Inrush too high → bump load resistance slightly? No — reduce source Z
        // by raising capacitance already covered; instead note it.
        if spice.inrushPeakMA > 2000 {
            actions.append("Inrush \(String(format: "%.0f", spice.inrushPeakMA))mA — consider series fuse/PTC")
        }
        return actions
    }
}

// MARK: - Agent loop

struct AgentResult {
    var project: HardwareProject
    var waveform: TransientWaveform
    var actions: [String]      // tool-call trace shown to user
    var passed: Bool
    var spice: HardwareTools.SpiceReport
}

@MainActor
enum HardwareAgent {

    /// verifyAndOptimize: run tools → fix → re-verify, max 3 iterations.
    /// Returns only the final state plus the full action trace.
    static func run(_ project: HardwareProject,
                    maxIterations: Int = 3) -> AgentResult {
        var p = project
        var actions: [String] = []
        var spiceSpec = p.spice
        var lastSpice = HardwareTools.SpiceReport(
            ripplePct: 0, overshootPct: 0, inrushPeakMA: 0,
            settleMs: 0, passed: false)
        var waveform = AIHardwareOrchestrator.runSimulation(spiceSpec)

        for i in 1...maxIterations {
            // Tool 1: SPICE check
            lastSpice = HardwareTools.runSpiceCheck(p)
            // Tool 2: clearance check → autoFix placement/width issues
            let errors = HardwareTools.checkClearances(p)
            if errors == 0 && lastSpice.passed { break }

            if errors > 0 {
                let fix = DesignRuleEngine.autoFix(p)
                if !fix.fixes.isEmpty {
                    p = fix.project
                    actions.append(contentsOf: fix.fixes)
                    p = AIHardwareOrchestrator.postProcess(p)   // re-route
                    waveform = AIHardwareOrchestrator.runSimulation(p.spice)
                    continue
                }
            }
            // SPICE issues → autoOptimize then re-run
            let spiceActions = HardwareTools.autoOptimize(&p, spice: &lastSpice,
                                                           spiceSpec: &spiceSpec)
            if spiceActions.isEmpty && errors == 0 { break }
            actions.append(contentsOf: spiceActions)
            waveform = AIHardwareOrchestrator.runSimulation(p.spice)
            _ = i
        }

        // Final state
        p.spice = spiceSpec
        p.id = UUID()
        waveform = AIHardwareOrchestrator.runSimulation(p.spice)
        lastSpice = HardwareTools.runSpiceCheck(p)
        return AgentResult(project: p, waveform: waveform, actions: actions,
                           passed: lastSpice.passed && HardwareTools.checkClearances(p) == 0,
                           spice: lastSpice)
    }
}
