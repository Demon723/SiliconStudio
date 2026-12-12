import Foundation

// MARK: - Hardware diff ("git for PCBs")

struct HWDiffItem: Identifiable {
    let id = UUID()
    enum Kind { case added, removed, moved, rotated }
    var kind: Kind
    var ref: String
    var name: String
    var deltaX: Double   // mm moved (moved only)
    var deltaY: Double
    var oldPos: (x: Double, y: Double)?
    var newPos: (x: Double, y: Double)?
}

struct HWDiff {
    var items: [HWDiffItem] = []
    var addedCount: Int { items.filter { $0.kind == .added }.count }
    var removedCount: Int { items.filter { $0.kind == .removed }.count }
    var movedCount: Int { items.filter { $0.kind == .moved }.count }
    var rotatedCount: Int { items.filter { $0.kind == .rotated }.count }
    var isEmpty: Bool { items.isEmpty }
}

enum HardwareDiffEngine {

    /// Compares two projects by component designator.
    static func diff(old: HardwareProject, new: HardwareProject) -> HWDiff {
        var d = HWDiff()
        var oldMap: [String: BOMItem] = [:]
        for c in old.components { oldMap[c.reference] = c }
        var newMap: [String: BOMItem] = [:]
        for c in new.components { newMap[c.reference] = c }

        for (ref, n) in newMap {
            guard let o = oldMap[ref] else {
                d.items.append(.init(kind: .added, ref: ref, name: n.name,
                                     deltaX: 0, deltaY: 0,
                                     oldPos: nil,
                                     newPos: (n.xMm - new.pcbWidthMm / 2,
                                              n.yMm - new.pcbHeightMm / 2)))
                continue
            }
            let dx = n.xMm - o.xMm, dy = n.yMm - o.yMm
            if abs(dx) > 0.5 || abs(dy) > 0.5 {
                d.items.append(.init(kind: .moved, ref: ref, name: n.name,
                                     deltaX: dx, deltaY: dy,
                                     oldPos: (o.xMm - old.pcbWidthMm / 2,
                                              o.yMm - old.pcbHeightMm / 2),
                                     newPos: (n.xMm - new.pcbWidthMm / 2,
                                              n.yMm - new.pcbHeightMm / 2)))
            } else if abs(n.rotationDeg - o.rotationDeg) > 0.5 {
                d.items.append(.init(kind: .rotated, ref: ref, name: n.name,
                                     deltaX: n.rotationDeg - o.rotationDeg, deltaY: 0,
                                     oldPos: (o.xMm - old.pcbWidthMm / 2,
                                              o.yMm - old.pcbHeightMm / 2),
                                     newPos: (n.xMm - new.pcbWidthMm / 2,
                                              n.yMm - new.pcbHeightMm / 2)))
            }
        }
        for (ref, o) in oldMap where newMap[ref] == nil {
            d.items.append(.init(kind: .removed, ref: ref, name: o.name,
                                 deltaX: 0, deltaY: 0,
                                 oldPos: (o.xMm - old.pcbWidthMm / 2,
                                          o.yMm - old.pcbHeightMm / 2),
                                 newPos: nil))
        }
        // Net-level changes
        let oldNets = Set(old.nets.map(\.name)), newNets = Set(new.nets.map(\.name))
        for n in newNets.subtracting(oldNets) {
            d.items.append(.init(kind: .added, ref: n, name: "net \(n)",
                                 deltaX: 0, deltaY: 0, oldPos: nil, newPos: nil))
        }
        for n in oldNets.subtracting(newNets) {
            d.items.append(.init(kind: .removed, ref: n, name: "net \(n)",
                                 deltaX: 0, deltaY: 0, oldPos: nil, newPos: nil))
        }
        return d
    }
}
