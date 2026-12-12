import Foundation

// MARK: - Branching design timeline ("parallel design universes")

struct TimelineNode: Identifiable {
    let id = UUID()
    var project: HardwareProject
    var label: String
    var parentID: UUID?
    var createdAt = Date()
    // Quick stats for side-by-side compare
    var partCount: Int { project.components.count }
    var netCount: Int { project.nets.count }
    var boardArea: Double { project.pcbWidthMm * project.pcbHeightMm }
    var spiceSummary: String {
        let s = project.spice
        return "\(String(format: "%.1f", s.supplyVoltage))V · \(String(format: "%.0f", s.loadResistanceOhm))Ω · \(String(format: "%.0f", s.decouplingCapacitanceUF))µF"
    }
}

struct DesignTimeline {
    var nodes: [TimelineNode] = []
    var currentID: UUID?

    mutating func commit(_ project: HardwareProject, label: String) {
        let node = TimelineNode(project: project, label: label,
                                parentID: currentID)
        nodes.append(node)
        currentID = node.id
    }

    func node(_ id: UUID?) -> TimelineNode? {
        nodes.first { $0.id == id }
    }

    /// Merge features from two branches: union of components by designator
    /// (newer branch wins conflicts), union of nets by name.
    static func merge(_ a: HardwareProject, _ b: HardwareProject,
                      name: String) -> HardwareProject {
        var result = b   // b is "current" base
        // Add components from a that b lacks
        let bRefs = Set(result.components.map(\.reference))
        for c in a.components where !bRefs.contains(c.reference) {
            result.components.append(c)
        }
        // Add nets from a that b lacks
        let bNets = Set(result.nets.map(\.name))
        for n in a.nets where !bNets.contains(n.name) {
            result.nets.append(n)
        }
        result.name = "SiliconStudio: \(name) (merged)"
        result.id = UUID()
        return result
    }
}
