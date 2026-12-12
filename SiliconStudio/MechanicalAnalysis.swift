import Foundation

// MARK: - Mechanical / structural analysis (analytic approximations)

struct DropHotspot: Identifiable {
    let id = UUID()
    var label: String
    var position: SIMD3<Float>   // scene coords (mm)
    var stress: Double           // 0-100 relative stress index
    var detail: String
}

struct DropReport {
    var impactVelocity: Double       // m/s at 1.5 m
    var impactEnergy: Double         // Joules
    var peakForce: Double            // N estimate
    var hotspots: [DropHotspot]
    var verdict: String
}

enum MechanicalAnalysis {

    /// Simulates a 1.5 m corner drop onto concrete.
    /// v = sqrt(2gh); peak force ≈ m·v / t_stop; stress concentrates at
    /// corners, glass edges, and heavy battery joints.
    static func dropTest(_ p: HardwareProject) -> DropReport {
        let g = 9.81, h = 1.5
        let v = (2 * g * h).squareRoot()

        // Estimate mass: battery dominates (~40g), board+parts ~25g, shell ~15g
        let hasBattery = p.components.contains { $0.kind == .battery }
        let massKg = (hasBattery ? 0.040 : 0.010) + 0.025 + 0.015
        let energy = massKg * v * v / 2
        let stopDist = 0.003   // 3 mm crush zone (corner + foam + PCB flex)
        let peakForce = massKg * v / stopDist

        var spots: [DropHotspot] = []

        // Enclosure corners — worst stress concentration.
        let enc = p.enclosure
        for sx in [-1.0, 1.0] {
            for sy in [-1.0, 1.0] {
                spots.append(.init(
                    label: "Corner",
                    position: SIMD3(Float(sx * enc.widthMm / 2),
                                    Float(sy * enc.heightMm / 2),
                                    Float(enc.depthMm / 2)),
                    stress: 92,
                    detail: "Corner impact — highest stress concentration. Fillet radius \(enc.cornerRadiusMm)mm helps."))
            }
        }

        // Screen glass edges.
        if p.components.contains(where: { $0.kind == .display }) {
            spots.append(.init(
                label: "Display glass",
                position: SIMD3(0, Float(enc.heightMm * 0.3), Float(enc.depthMm / 2)),
                stress: 74,
                detail: "Glass edge impact — recommend chemically strengthened cover glass (Gorilla-class)."))
        }

        // Battery solder joints — heavy mass on soft joints.
        if let bat = p.components.first(where: { $0.kind == .battery }) {
            spots.append(.init(
                label: "Battery joints",
                position: SIMD3(Float(bat.xMm - p.pcbWidthMm / 2),
                                Float(bat.yMm - p.pcbHeightMm / 2),
                                Float(p.pcbThicknessMm / 2)),
                stress: 68,
                detail: "Heavy cell on solder tabs — add spot-welded nickel tabs or foam padding."))
        }

        // USB-C connector — protruding, fragile.
        if let usb = p.components.first(where: { $0.kind == .connector && $0.widthMm >= 6 }) {
            spots.append(.init(
                label: "USB-C port",
                position: SIMD3(Float(usb.xMm - p.pcbWidthMm / 2),
                                Float(usb.yMm - p.pcbHeightMm / 2),
                                Float(-enc.depthMm / 2)),
                stress: 55,
                detail: "Recessed port would survive drops better; current flush mount is adequate."))
        }

        let verdict: String =
            peakForce > 800 ? "HIGH RISK — redesign corners or add bumper" :
            peakForce > 400 ? "MODERATE — consider TPU bumper case" :
            "ACCEPTABLE for consumer handheld"

        return DropReport(impactVelocity: v, impactEnergy: energy,
                          peakForce: peakForce, hotspots: spots, verdict: verdict)
    }

    /// Which parametric housing features the design calls for.
    static func housingFeatures(_ p: HardwareProject) -> (buttons: Int, speaker: Bool, camera: Bool) {
        let names = p.components.map(\.name).joined(separator: " ").lowercased()
        let switches = p.components.filter {
            $0.name.localizedCaseInsensitiveContains("button") ||
            $0.name.localizedCaseInsensitiveContains("switch") ||
            $0.name.localizedCaseInsensitiveContains("tactile")
        }.count
        return (buttons: max(1, switches),          // always ≥1 side button
                speaker: names.contains("speaker") || names.contains("audio") || names.contains("mic"),
                camera: names.contains("camera") || names.contains("lens") || names.contains("photo"))
    }
}
