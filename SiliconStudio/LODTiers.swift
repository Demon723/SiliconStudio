import Foundation

// MARK: - LOD tier logic (pure, testable — used by Hardware3DViewport)

enum LODZone: Int {
    case product = 0     // >160mm: full casing, solid board
    case casingWire = 1  // 60-160mm: casing wireframe, translucent board, vias
    case insideCase = 2    // 25-60mm: no casing, ghosted board, vias + die
    case dieView = 3     // <25mm: inside the package, die blocks pulsing

    static func zone(forDistance d: Float) -> LODZone {
        switch d {
        case ..<25: return .dieView
        case ..<60: return .insideCase
        case ..<160: return .casingWire
        default: return .product
        }
    }

    /// Expected state for each zone — single source of truth for tests & renderer.
    var casingHidden: Bool { self == .insideCase || self == .dieView }
    var casingWireframe: Bool { self == .casingWire }
    var boardTransparency: Float {
        switch self {
        case .product: return 1.0
        case .casingWire: return 0.55
        case .insideCase: return 0.28
        case .dieView: return 0.12
        }
    }
    var showVias: Bool { self != .product }
    var showDie: Bool { self == .insideCase || self == .dieView }
}
