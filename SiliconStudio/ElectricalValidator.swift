import Foundation

// MARK: - Electrical (pin-level) validator
//
// The missing "real-life knowledge" layer: every declared net endpoint is
// checked against the datasheet pinout of its component. Catches the failure
// modes that make generated boards fictional — a GND net landing on a 3V3
// pin, an SDA net on a GPIO that isn't SDA, or the same physical pin shorted
// onto two different nets.
//
// Nets without pin data are skipped (legacy projects stay green); parts
// without a known pinout produce INFO "unverified" notes, never errors.

enum ElectricalValidator {

    /// Net-name → expected pin class. Power/ground mismatches are errors;
    /// everything else is signal-class and compatible with signal pins.
    static func expectedClass(_ net: ElectricalNet) -> PinClass {
        let n = net.name.lowercased()
        if n.contains("gnd") || n.contains("vss") || n.contains("ground") ||
           n.hasSuffix("_v-") || n.contains("_v-") { return .ground }
        if net.isPowerRail || n.contains("vbus") || n.contains("vbat") ||
           n.contains("3v3") || n.contains("vdd") || n.contains("vcc") ||
           n.contains("5v") || n.contains("vin") || n.contains("vout") ||
           n.contains("pwr") || n.contains("power") { return .power }
        return .signal
    }

    /// True when a pin of `cls` may legally sit on a net expecting `expected`.
    /// Mirrors the error rules below — the repair pass uses this to pick
    /// replacement pins that won't re-flag.
    static func isCompatible(_ cls: PinClass, expected: PinClass) -> Bool {
        switch expected {
        case .ground: return cls != .power   // GND/AGND/V- fine; power = short
        case .power:  return cls != .ground  // VCC/VOUT/3V3 fine; GND = short
        case .signal: return cls == .signal  // GPIO/SDA/SCK only — no rails
        }
    }

    /// Validates all pin declarations in the project. Pure — no mutation.
    static func validate(_ p: HardwareProject) -> [VerificationIssue] {
        var issues: [VerificationIssue] = []
        let byRef = Dictionary(uniqueKeysWithValues: p.components.map { ($0.reference, $0) })

        // 1) Per-endpoint checks: pin exists + class compatibility.
        for net in p.nets {
            let expected = expectedClass(net)
            let endpoints: [(ref: String?, pin: String?)] = [
                (net.nodes.first, net.fromPin),
                (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin),
            ]
            for ep in endpoints {
                guard let ref = ep.ref, let pinName = ep.pin else { continue }
                guard let comp = byRef[ref] else {
                    issues.append(.init(domain: .electrical, level: .error,
                        message: "\(net.name): pin \(pinName) on missing part \(ref)"))
                    continue
                }
                guard let pinout = PinDatabase.pinout(forName: comp.name,
                                                      mpn: comp.partNumber) else {
                    issues.append(.init(domain: .electrical, level: .info,
                        message: "\(ref) \(comp.name): pin \(pinName) on \(net.name) — pinout unverified"))
                    continue
                }
                guard let pin = pinout.pin(named: pinName) else {
                    let known = pinout.pins.prefix(8).map(\.name).joined(separator: ", ")
                    issues.append(.init(domain: .electrical, level: .error,
                        message: "\(net.name): \(ref) has no pin '\(pinName)' (has: \(known)…)"))
                    continue
                }
                // Class rules: a rail pin on the wrong rail is a dead short.
                // Signal pins are allowed on any net (MCU GPIOs are
                // multiplexed); passives expose pins "1"/"2" as signal.
                if expected == .ground && pin.cls == .power {
                    issues.append(.init(domain: .electrical, level: .error,
                        message: "\(net.name): \(ref).\(pin.name) is a POWER pin on a ground net — short"))
                } else if expected == .power && pin.cls == .ground {
                    issues.append(.init(domain: .electrical, level: .error,
                        message: "\(net.name): \(ref).\(pin.name) is a GROUND pin on a power net — short"))
                } else if expected == .signal && (pin.cls == .power || pin.cls == .ground) {
                    issues.append(.init(domain: .electrical, level: .error,
                        message: "\(net.name): \(ref).\(pin.name) is a \(pin.cls.rawValue.uppercased()) pin on a signal net"))
                }
            }
        }

        // 2) Pin uniqueness across DIFFERENT net names: the same physical
        //    pin on two distinct nets = a dead short. Same-name nets are
        //    segments of one rail (the model stores power rails as pairs).
        var pinNets: [String: Set<String>] = [:]
        for net in p.nets {
            for (ref, pin) in [(net.nodes.first, net.fromPin),
                               (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                guard let ref, let pin, !pin.isEmpty else { continue }
                pinNets["\(ref).\(PartPinout.norm(pin))", default: []]
                    .insert(net.name)
            }
        }
        for (pinKey, names) in pinNets where names.count > 1 {
            issues.append(.init(domain: .electrical, level: .error,
                message: "Pin \(pinKey) appears on \(names.count) different nets (\(names.sorted().joined(separator: ", "))) — short"))
        }

        // 3) Rail completeness: power nets should reach at least one power
        //    pin, ground nets at least one ground pin (declared pins only).
        for net in p.nets {
            let expected = expectedClass(net)
            guard expected == .power || expected == .ground else { continue }
            var sawMatch = false, sawAny = false
            for (ref, pin) in [(net.nodes.first, net.fromPin),
                               (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                guard let ref, let pin, let comp = byRef[ref],
                      let cls = PinDatabase.pinClass(pin, partName: comp.name,
                                                     mpn: comp.partNumber) else { continue }
                sawAny = true
                if cls == expected { sawMatch = true }
            }
            if sawAny && !sawMatch {
                issues.append(.init(domain: .electrical, level: .warning,
                    message: "\(net.name): no \(expected.rawValue) pin among declared endpoints"))
            }
        }

        // 4) Rail-voltage consistency: a power pin whose name declares an
        //    explicit voltage (3V3, 5V, 1V8…) sitting on a rail whose name
        //    declares a different voltage is a real miswire — e.g. a 3.3V
        //    sensor pin landed on the 5V VBUS rail. Only fires when BOTH
        //    sides carry an explicit voltage token; VDD/VIN/VOUT pins are
        //    rail-agnostic and skipped.
        for net in p.nets {
            guard expectedClass(net) == .power,
                  let netV = Self.voltageHint(net.name) else { continue }
            for (ref, pinName) in [(net.nodes.first, net.fromPin),
                                   (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                guard let ref, let pinName, let comp = byRef[ref],
                      let pinout = PinDatabase.pinout(forName: comp.name,
                                                      mpn: comp.partNumber),
                      let pin = pinout.pin(named: pinName),
                      pin.cls == .power,
                      let pinV = Self.voltageHint(pin.name),
                      abs(pinV - netV) > 0.25 else { continue }
                issues.append(.init(domain: .electrical, level: .warning,
                    message: "\(net.name): \(ref).\(pin.name) is a \(Self.fmtV(pinV))V pin on a \(Self.fmtV(netV))V rail"))
            }
        }
        return issues
    }

    /// Explicit voltage in volts from names like "VDD_3V3" (→3.3),
    /// "VBUS_5V" (→5), "VBAT_3V7" (→3.7), "1V8" (→1.8). Returns nil when
    /// no voltage token exists — callers treat nil as "unknown", never
    /// as a mismatch.
    static func voltageHint(_ s: String) -> Double? {
        let n = s.lowercased()
        // NvM / Nv notation: "3v3"→3.3, "5v"→5, "12v"→12, "1v8"→1.8.
        if let re = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)[vV](\d)?"#),
           let m = re.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)),
           let r1 = Range(m.range(at: 1), in: n) {
            var v = Double(n[r1]) ?? 0
            if m.range(at: 2).location != NSNotFound,
               let r2 = Range(m.range(at: 2), in: n) {
                v += (Double(String(n[r2])) ?? 0) / 10
            }
            if v > 0 { return v }
        }
        // Keyword rails without digits.
        if n.contains("vbus") { return 5 }
        return nil
    }

    static func fmtV(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
