import Foundation

// MARK: - Gaze command resolution ("Look & Ask" — pure, testable)

enum GazeCommands {

    /// Resolve "this/it" commands against the gazed component.
    /// Mutates the project in place; returns the reply text.
    @discardableResult
    static func resolve(_ t: String, comp: BOMItem,
                        project p: inout HardwareProject) -> String {
        let ref = comp.reference
        if t.contains("what") || t.contains("explain") || t.contains("tell") {
            let nets = p.nets.filter { $0.nodes.contains(ref) }.map(\.name)
            return "\(ref) — \(comp.name) (\(comp.kind.rawValue)). Nets: \(nets.isEmpty ? "none" : nets.joined(separator: ", "))."
        }
        if t.contains("move") || t.contains("closer") {
            let cx = p.pcbWidthMm / 2, cy = p.pcbHeightMm / 2
            if let i = p.components.firstIndex(where: { $0.reference == ref }) {
                p.components[i].xMm += (cx - p.components[i].xMm) * 0.15
                p.components[i].yMm += (cy - p.components[i].yMm) * 0.15
                p.id = UUID()
                return "Moved \(ref) 15% toward board center."
            }
        }
        if t.contains("boost") || t.contains("rail") || t.contains("volt") {
            var changed = false
            for i in p.nets.indices where p.nets[i].isPowerRail &&
                                        p.nets[i].nodes.contains(ref) &&
                                        p.nets[i].traceWidthMm < 1.0 {
                p.nets[i].traceWidthMm = 1.0
                changed = true
            }
            if changed {
                p.id = UUID()
                return "Boosted power traces on \(ref)'s nets to 1.0mm. Re-routing…"
            }
            return "No power nets touch \(ref)."
        }
        return "Looking at \(ref) — \(comp.name). Try 'explain this', 'move this', or 'boost this rail'."
    }
}
