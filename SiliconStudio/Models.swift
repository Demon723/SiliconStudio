import Foundation

// MARK: - SiliconStudio data model

enum ComponentKind: String, Codable, CaseIterable {
    case ic, connector, passive, battery, display, radio, sensor

    var defaultColorHex: UInt32 {
        switch self {
        case .ic:       return 0x1F1F1F
        case .connector: return 0xEBB838
        case .passive:  return 0xC7C7C7
        case .battery:  return 0x3E7C4F
        case .display:  return 0x141416
        case .radio:    return 0x8E5BD6
        case .sensor:   return 0xFF9F0A
        }
    }

    var defaultHeightMm: Double {
        switch self {
        case .ic:       return 1.2
        case .connector: return 2.4
        case .passive:  return 0.8
        case .battery:  return 4.0
        case .display:  return 1.0
        case .radio:    return 1.0
        case .sensor:   return 0.9
        }
    }
}

struct BOMItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var reference: String
    var name: String
    var partNumber: String
    var kind: ComponentKind
    var quantity: Int
    /// Center position on the PCB in millimeters (board origin = top-left).
    var xMm: Double
    var yMm: Double
    /// Footprint size in millimeters.
    var widthMm: Double
    var heightMm: Double
    var value: String
    var layer: Int = 0
    /// Mount height: positive = top side, negative = bottom side.
    var zMm: Double = 1.6
    /// Board-plane rotation in degrees (0/90/180/270 typical).
    var rotationDeg: Double = 0

    enum CodingKeys: String, CodingKey {
        case id, reference, name, partNumber, kind, quantity
        case xMm, yMm, widthMm, heightMm, value, layer, zMm, rotationDeg
    }
}

extension BOMItem {
    /// Tolerates archives saved before `rotationDeg` existed.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        reference = try c.decode(String.self, forKey: .reference)
        name = try c.decode(String.self, forKey: .name)
        partNumber = try c.decode(String.self, forKey: .partNumber)
        kind = try c.decode(ComponentKind.self, forKey: .kind)
        quantity = try c.decode(Int.self, forKey: .quantity)
        xMm = try c.decode(Double.self, forKey: .xMm)
        yMm = try c.decode(Double.self, forKey: .yMm)
        widthMm = try c.decode(Double.self, forKey: .widthMm)
        heightMm = try c.decode(Double.self, forKey: .heightMm)
        value = try c.decode(String.self, forKey: .value)
        layer = try c.decodeIfPresent(Int.self, forKey: .layer) ?? 0
        zMm = try c.decodeIfPresent(Double.self, forKey: .zMm) ?? 1.6
        rotationDeg = try c.decodeIfPresent(Double.self, forKey: .rotationDeg) ?? 0
    }
}

struct ElectricalNet: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// Component references connected by this net.
    var nodes: [String]
    /// Routed Manhattan waypoints as "x,y" mm strings.
    var routePoints: [String] = []
    /// Trace width in mm (0.15–0.3 signal, 0.5–1.0 power).
    var traceWidthMm: Double = 0.25
    /// True for power rails (VBUS/VDD/VBAT), false for signals.
    var isPowerRail: Bool = false
    /// Datasheet pin on the `nodes[0]` endpoint (e.g. "3V3", "IO4", "SDA").
    /// nil = pin unspecified (legacy/unverified connectivity).
    var fromPin: String? = nil
    /// Datasheet pin on the `nodes[1]` endpoint.
    var toPin: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, nodes, routePoints, traceWidthMm, isPowerRail, fromPin, toPin
    }
}

struct EnclosureSpec: Codable, Hashable {
    var widthMm: Double
    var heightMm: Double
    var depthMm: Double
    /// Housing wall thickness.
    var wallMm: Double
    /// Screen bezel lip width.
    var bezelMm: Double
    /// Fill color for the translucent glass housing.
    var colorHex: UInt32 = 0x73A6D9
    var cornerRadiusMm: Double = 4.0
    /// Translucency of the housing (0.25–0.45).
    var materialOpacity: Double = 0.32

    enum CodingKeys: String, CodingKey {
        case widthMm, heightMm, depthMm, wallMm, bezelMm, colorHex
        case cornerRadiusMm, materialOpacity
    }
}

struct SpiceSpec: Codable, Hashable {
    var supplyVoltage: Double = 5.0
    var loadResistanceOhm: Double = 50.0
    var decouplingCapacitanceUF: Double = 10.0
    var simSeconds: Double = 0.01

    enum CodingKeys: String, CodingKey {
        case supplyVoltage, loadResistanceOhm, decouplingCapacitanceUF, simSeconds
    }
}

struct HardwareProject: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var summary: String
    /// PCB dimensions in millimeters.
    var pcbWidthMm: Double
    var pcbHeightMm: Double
    var pcbThicknessMm: Double = 1.6
    var layerCount: Int = 2
    var components: [BOMItem]
    var nets: [ElectricalNet]
    var enclosure: EnclosureSpec
    var spice: SpiceSpec
    /// Routed trace polylines, each a flat [x1,y1,x2,y2,...] array in mm.
    var routedTraces: [[Double]] = []
    /// Parallel to routedTraces: copper width per trace in mm.
    var routedTraceWidths: [Double] = []
    /// Solder mask color hex string (e.g. "#0B5332").
    var solderMaskColorHex: String? = nil
    /// Parallel to routedTraces: index into `nets` for each trace segment,
    /// enabling per-net highlighting. Empty for pre-router projects.
    var routedTraceNetIndices: [Int] = []
    /// Archive schema version. v1 = current. Bump when the on-disk shape
    /// changes; the decoder migrates older archives forward.
    var schemaVersion: Int = 1

    enum CodingKeys: String, CodingKey {
        case id, name, summary, pcbWidthMm, pcbHeightMm, pcbThicknessMm
        case layerCount, components, nets, enclosure, spice, routedTraces
        case routedTraceWidths, solderMaskColorHex, routedTraceNetIndices
        case schemaVersion
    }
}

extension HardwareProject {
    /// Tolerates archives saved before `routedTraceNetIndices` existed.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        summary = try c.decode(String.self, forKey: .summary)
        pcbWidthMm = try c.decode(Double.self, forKey: .pcbWidthMm)
        pcbHeightMm = try c.decode(Double.self, forKey: .pcbHeightMm)
        pcbThicknessMm = try c.decodeIfPresent(Double.self, forKey: .pcbThicknessMm) ?? 1.6
        layerCount = try c.decodeIfPresent(Int.self, forKey: .layerCount) ?? 2
        components = try c.decode([BOMItem].self, forKey: .components)
        nets = try c.decode([ElectricalNet].self, forKey: .nets)
        enclosure = try c.decode(EnclosureSpec.self, forKey: .enclosure)
        spice = try c.decode(SpiceSpec.self, forKey: .spice)
        routedTraces = try c.decodeIfPresent([[Double]].self, forKey: .routedTraces) ?? []
        routedTraceWidths = try c.decodeIfPresent([Double].self, forKey: .routedTraceWidths) ?? []
        solderMaskColorHex = try c.decodeIfPresent(String.self, forKey: .solderMaskColorHex)
        routedTraceNetIndices = try c.decodeIfPresent([Int].self, forKey: .routedTraceNetIndices) ?? []
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
    }
}

// MARK: - AI endpoint schema (Principal Hardware Architect contract)

struct AIHardwareSpec: Codable {
    struct Board: Codable {
        var widthMM: Double
        var heightMM: Double
        var thicknessMM: Double
        var layers: Int
        var solderMaskColorHex: String
    }
    struct Enclosure: Codable {
        var widthMM: Double
        var heightMM: Double
        var depthMM: Double
        var cornerRadiusMM: Double
        var materialOpacity: Double
        var hasScreenCutout: Bool
        var usbCPortBottom: Bool
    }
    struct Component: Codable {
        var id: String
        var designator: String
        var name: String
        var category: String   // MCU|Display|Battery|PMIC|Passive|Connector
        var xMM: Double        // center origin
        var yMM: Double        // center origin
        var zMM: Double        // 1.6 top, -2.2 bottom
        var widthMM: Double
        var lengthMM: Double
        var heightMM: Double
        var valueOhmsOrFarads: Double
        /// Real orderable MPN when the architect specifies one — catalog
        /// resolution still wins for recognized families, this fills gaps.
        var partNumber: String? = nil
        var manufacturer: String? = nil
        /// Board-plane rotation in degrees (optional; 0 = axis-aligned).
        var rotationDeg: Double? = nil
    }
    struct Net: Codable {
        var id: String
        var netName: String
        var fromComponentID: String
        var toComponentID: String
        var traceWidthMM: Double
        var isPowerRail: Bool
        /// Datasheet pin names for each endpoint (e.g. "3V3", "SDA", "IO4").
        /// nil = unspecified; the electrical validator skips unpinned nets.
        var fromPin: String? = nil
        var toPin: String? = nil
    }
    struct SimConfig: Codable {
        var supplyVoltage: Double
        var loadResistanceOhms: Double
        var decouplingCapacitanceUF: Double
        var durationMS: Double
    }

    var deviceName: String
    var summary: String
    var board: Board
    var enclosure: Enclosure
    var components: [Component]
    var nets: [Net]
    var simulationConfig: SimConfig
}

// MARK: - Simulation output shared with SwiftUI

struct TransientWaveform {
    var times: [Double] = []
    var volts: [Double] = []
    var currentMA: [Double] = []

    var isEmpty: Bool { times.isEmpty }
}
