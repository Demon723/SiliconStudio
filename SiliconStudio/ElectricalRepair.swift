import Foundation

// MARK: - Electrical (pin-level) auto-repair
//
// Deterministic fixer that runs inside postProcess on EVERY project —
// LLM-generated, offline-synthesized, chat-edited, or restored. It rewrites
// bad pin declarations until ElectricalValidator reports zero errors:
//
//   1. Phantom pin (not in datasheet)      → best compatible free pin
//   2. Wrong pin class (rail on signal…)   → best compatible free pin
//   3. Pin claimed by two different nets   → reassign the later net
//   4. No compatible pin exists            → declaration dropped to nil
//      ("unverified" — honest, never a false error)
//
// Replacement scoring prefers pins whose name appears in the net name
// (I2C_SDA → SDA, VDD_3V3 → 3V3/VDD), then unused pins, then rail outputs.

enum ElectricalRepair {

    /// Repairs all pin declarations in place. Returns human-readable fixes
    /// (empty when the design was already clean).
    @discardableResult
    static func repair(_ p: inout HardwareProject) -> [String] {
        var fixes: [String] = []
        let byRef = Dictionary(uniqueKeysWithValues: p.components.map { ($0.reference, $0) })

        // Bounded fixpoint: each pass resolves what it can; conflicts created
        // by earlier fixes in the same pass are caught next pass.
        for _ in 0..<4 {
            var changed = false

            // pinKey "REF.pin" → set of net names currently claiming it.
            var usage: [String: Set<String>] = [:]
            for net in p.nets {
                for (ref, pin) in endpoints(of: net) {
                    guard let ref, let pin, !pin.isEmpty else { continue }
                    usage["\(ref).\(PartPinout.norm(pin))", default: []].insert(net.name)
                }
            }

            for ni in p.nets.indices {
                let net = p.nets[ni]
                let expected = ElectricalValidator.expectedClass(net)
                for end in 0..<2 {
                    // Resolve which (node, pinField) this endpoint is.
                    let nodeIdx = end
                    let isFrom = end == 0
                    guard nodeIdx < net.nodes.count else { continue }
                    let ref = net.nodes[nodeIdx]
                    guard var pin = isFrom ? net.fromPin : net.toPin,
                          !pin.isEmpty else { continue }
                    guard let comp = byRef[ref] else { continue }
                    guard let pinout = PinDatabase.pinout(forName: comp.name,
                                                          mpn: comp.partNumber) else {
                        continue   // unknown pinout → unverified, leave alone
                    }

                    let existing = pinout.pin(named: pin)
                    let pinOK = existing.map {
                        ElectricalValidator.isCompatible($0.cls, expected: expected)
                    } ?? false
                    // Conflict = this pin is claimed by a DIFFERENT net name.
                    let key = "\(ref).\(PartPinout.norm(pin))"
                    let conflict = (usage[key] ?? []).contains { $0 != net.name }

                    guard !pinOK || conflict else { continue }

                    // Choose the best replacement pin on this part.
                    if let rep = bestPin(in: pinout, expected: expected,
                                         netName: net.name, ref: ref,
                                         usage: usage, currentNet: net.name) {
                        let oldKey = key
                        if isFrom { p.nets[ni].fromPin = rep.name }
                        else      { p.nets[ni].toPin = rep.name }
                        usage[oldKey]?.remove(net.name)
                        usage["\(ref).\(PartPinout.norm(rep.name))", default: []]
                            .insert(net.name)
                        fixes.append("\(net.name): \(ref).\(pin) → \(rep.name)")
                        pin = rep.name
                        changed = true
                    } else {
                        // No legal pin — drop the claim rather than lie.
                        if isFrom { p.nets[ni].fromPin = nil }
                        else      { p.nets[ni].toPin = nil }
                        usage[key]?.remove(net.name)
                        fixes.append("\(net.name): \(ref).\(pin) unpinned (no compatible pin)")
                        changed = true
                    }
                }
            }
            if !changed { break }
        }
        return fixes
    }

    /// (ref, pin) endpoint pairs of a net — pins only exist for nodes[0]/[1].
    private static func endpoints(of net: ElectricalNet)
        -> [(ref: String?, pin: String?)] {
        [(net.nodes.first, net.fromPin),
         (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)]
    }

    /// Scores candidate pins: net-name similarity dominates, then
    /// not-already-claimed, then rail outputs for power nets.
    private static func bestPin(in pinout: PartPinout, expected: PinClass,
                                netName: String, ref: String,
                                usage: [String: Set<String>],
                                currentNet: String) -> PinDef? {
        let nn = netName.lowercased()
            .replacingOccurrences(of: "_", with: "")
        let tokens = Set(netName.lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map { String($0) })
        var best: (pin: PinDef, score: Int)?
        for cand in pinout.pins {
            guard ElectricalValidator.isCompatible(cand.cls, expected: expected)
            else { continue }
            let cKey = "\(ref).\(PartPinout.norm(cand.name))"
            let claimedElsewhere = (usage[cKey] ?? []).contains { $0 != currentNet }
            guard !claimedElsewhere else { continue }
            let pn = cand.name.lowercased()
            var score = 0
            if nn.contains(pn) || pn.contains(nn) { score += 100 }
            if tokens.contains(pn) { score += 50 }
            if !claimedElsewhere { score += 10 }
            // On power nets prefer driven outputs (VOUT/3V3/VCC) over inputs.
            if expected == .power &&
               (pn.contains("out") || pn.contains("vout") ||
                pn.contains("3v3") || pn.contains("vcc") || pn.contains("vdd")) {
                score += 20
            }
            // Chip-control pins (EN/RESET) are signal-class but not usable
            // as data GPIOs — deprioritize them for signal nets.
            if expected == .signal &&
               ["en", "reset", "rst", "enable"].contains(pn) {
                score -= 30
            }
            if best == nil || score > best!.score { best = (cand, score) }
        }
        return best?.pin
    }
}
