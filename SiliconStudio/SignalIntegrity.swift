import Foundation

// MARK: - Signal integrity analysis (analytic, no simulator needed)

struct SINetReport: Identifiable {
    let id = UUID()
    var netName: String
    var isHighSpeed: Bool
    var impedanceOhm: Double      // estimated microstrip Z0
    var delayPs: Double           // propagation delay estimate
    var ringingPct: Double        // overshoot % estimate
    var eyeOpenPct: Double        // 0-100 eye opening
    var verdict: String           // "OK" | "Marginal" | "Violation"
    var eyeSamples: [Double]      // normalized eye trace 0...1
}

/// Analytic SI estimator for the routed nets. Uses microstrip impedance
/// approximation and a simple LC-ringing model — suitable for design-stage
/// flagging, not sign-off.
enum SignalIntegrity {

    /// Net-name heuristic for high-speed buses (shared with DRC + router).
    static func isHighSpeedNetName(_ name: String) -> Bool {
        let n = name.uppercased()
        return n.contains("USB") || n.contains("MIPI") || n.contains("SPI") ||
               n.contains("SDIO") || n.contains("DDR") || n.contains("CLOCK") ||
               n.contains("LVDS")
    }

    /// Differential-pair buses get a 90Ω target (solved as ~45Ω odd-mode).
    static func isDiffPairNetName(_ name: String) -> Bool {
        let n = name.uppercased()
        return n.contains("USB") || n.contains("MIPI") || n.contains("LVDS") ||
               n.contains("DP") || n.contains("SDIO")
    }

    static func analyze(_ p: HardwareProject) -> [SINetReport] {
        p.nets.map { net in
            let highSpeed = isHighSpeedNetName(net.name)
            guard highSpeed else {
                return SINetReport(netName: net.name, isHighSpeed: false,
                                   impedanceOhm: 0, delayPs: 0, ringingPct: 0,
                                   eyeOpenPct: 100, verdict: "—", eyeSamples: [])
            }

            // Microstrip Z0 ≈ 87/sqrt(εr+1.41) * ln(5.98h / (0.8w+t))
            // FR4 εr≈4.4, h≈ dielectric height (use board thickness proxy),
            // w = trace width, t ≈ 35µm copper.
            let h = max(0.05, p.pcbThicknessMm * 0.6)   // effective dielectric mm
            let w = max(0.1, net.traceWidthMm)
            let t = 0.035
            let eps = 4.4
            var z0 = 87.0 / sqrt(eps + 1.41) * log(5.98 * h / (0.8 * w + t))
            z0 = min(120, max(25, z0))

            // Length from routePoints
            var lenMm = 0.0
            for i in stride(from: 0, to: net.routePoints.count - 1, by: 2) {
                let a = net.routePoints[i].split(separator: ",")
                let b = net.routePoints[i + 1].split(separator: ",")
                if a.count >= 2, b.count >= 2,
                   let ax = Double(a[0]), let ay = Double(a[1]),
                   let bx = Double(b[0]), let by = Double(b[1]) {
                    lenMm += hypot(bx - ax, by - ay)
                }
            }
            let delayPs = lenMm * 180.0   // ~180 ps/mm FR4

            // Ringing: mismatch-driven overshoot estimate vs 50Ω target.
            let mismatch = abs(z0 - 50) / 50
            let ringingPct = min(60, mismatch * 100 * (lenMm > 30 ? 1.4 : 1.0))

            // Eye opening: degrade with jitter (delay spread) + ringing.
            let jitterPct = min(30, delayPs / 2000.0)
            let eyeOpen = max(5, 100 - ringingPct * 1.5 - jitterPct)

            let verdict: String =
                ringingPct > 35 ? "Violation" : (ringingPct > 20 || eyeOpen < 60 ? "Marginal" : "OK")

            // Synthetic eye: PRBS-like transition density folded into eye window.
            var samples: [Double] = []
            for i in 0..<80 {
                let x = Double(i) / 79.0
                // two rails with transition band in middle
                let rail = x < 0.3 ? 0.9 : (x > 0.7 ? 0.1 : 0.5 + 0.4 * sin(x * .pi * 8))
                samples.append(rail)
            }

            return SINetReport(netName: net.name, isHighSpeed: true,
                               impedanceOhm: z0, delayPs: delayPs,
                               ringingPct: ringingPct, eyeOpenPct: eyeOpen,
                               verdict: verdict, eyeSamples: samples)
        }
    }
}

// MARK: - Stackup impedance solver (analytic synthesis)

/// Microstrip impedance synthesis for the project's FR-4 stackup.
/// Design-stage estimate only — sign-off needs a 2D field solver.
enum ImpedanceSolver {

    /// Hammerstad–Jensen microstrip Z0 for a trace of `widthMm` over a
    /// dielectric `heightMm` thick with relative permittivity `er`.
    static func microstripZ0(widthMm w: Double, heightMm h: Double,
                            er: Double = 4.4) -> Double {
        guard w > 0, h > 0 else { return 0 }
        let u = w / h
        let ee = (er + 1) / 2 + (er - 1) / 2 * pow(1 + 12 / u, -0.5)
        if u <= 1 {
            return 60 / sqrt(ee) * log(8 / u + u / 4)
        }
        return 120 * .pi / (sqrt(ee) * (u + 1.393 + 0.667 * log(u + 1.444)))
    }

    /// Trace width (mm) that hits `targetZ0` on the given dielectric —
    /// bisection on the monotonic Z0(w) curve.
    static func microstripWidth(forZ0 targetZ0: Double, heightMm h: Double,
                                er: Double = 4.4) -> Double {
        guard targetZ0 > 0, h > 0 else { return 0 }
        var lo = 0.05, hi = 40.0
        // Z0 falls as width grows; 60 iterations is sub-nanometer precision.
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if microstripZ0(widthMm: mid, heightMm: h, er: er) > targetZ0 {
                lo = mid
            } else {
                hi = mid
            }
        }
        return (lo + hi) / 2
    }
}
