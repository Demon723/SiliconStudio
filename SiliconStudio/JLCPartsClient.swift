import Foundation

// MARK: - JLCPCB parts intelligence (jlcsearch.tscircuit.com)
//
// Live parts data from the JLCPCB catalog via the community jlcsearch API:
// LCSC part numbers, stock, unit price, package, and per-category attributes
// (MCU flash/RAM/GPIO/interfaces, passive values/tolerance/power…). Used to
// fill the LCSC column, estimate BOM cost, and suggest in-stock alternates.
// All lookups are best-effort — offline/failed queries degrade to "" not errors.

struct JLCPart: Decodable {
    var lcsc: Int?
    var mfr: String?
    var package: String?
    var description: String?
    var stock: Int?
    var price1: Double?
    var inStock: Bool?

    enum CodingKeys: String, CodingKey {
        case lcsc, mfr, package, description, stock, price1
        case inStock = "in_stock"
    }

    /// One-line summary for advisor text.
    var summary: String {
        var bits: [String] = []
        if let p = package { bits.append(p) }
        if let pr = price1 { bits.append(String(format: "$%.4f", pr)) }
        if let s = stock { bits.append("stock \(s)") }
        return bits.isEmpty ? (mfr ?? "") : bits.joined(separator: " · ")
    }
}

enum JLCPartsClient {

    static let base = "https://jlcsearch.tscircuit.com"

    /// jlcsearch categories mapped from our component names.
    enum Category: String {
        case resistors, capacitors, inductors
        case voltageRegulators = "voltage_regulators"
        case microcontrollers
        case usbC = "usb_c_connectors"
        case oled = "oled_display"
        case tft = "tft_display"
        case sensors = "sensors"
        case connectors = "connectors"
        case batteries = "batteries"
        case audioAmps = "audio_amplifiers"
        case motorDrivers = "stepper_motor_drivers"
        case crystals = "crystals"

        /// Best-guess category for a component display name.
        static func guess(_ name: String) -> Category? {
            let n = name.lowercased()
            if n.contains("resistor") || n.contains(" pull") { return .resistors }
            if n.contains("capacitor") || n.contains("decoupl") { return .capacitors }
            if n.contains("inductor") { return .inductors }
            if n.contains("ldo") || n.contains("regulator") || n.contains("ams1117") ||
               n.contains("tp4056") || n.contains("mcp73831") || n.contains("buck") { return .voltageRegulators }
            if n.contains("esp32") || n.contains("stm32") || n.contains("rp2040") ||
               n.contains("nrf52") || n.contains("mcu") || n.contains("arm") { return .microcontrollers }
            if n.contains("usb-c") || n.contains("usb type-c") { return .usbC }
            if n.contains("oled") { return .oled }
            if n.contains("tft") || n.contains("lcd") || n.contains("display") { return .tft }
            if n.contains("sensor") || n.contains("bme") || n.contains("bmp") ||
               n.contains("dht") || n.contains("imu") || n.contains("mpu") ||
               n.contains("gps") || n.contains("tof") || n.contains("vl53") { return .sensors }
            if n.contains("connector") || n.contains("header") { return .connectors }
            if n.contains("battery") || n.contains("lipo") { return .batteries }
            if n.contains("speaker") || n.contains("amplifier") || n.contains("audio") { return .audioAmps }
            if n.contains("motor") || n.contains("driver") { return .motorDrivers }
            if n.contains("crystal") || n.contains("oscillator") || n.contains("resonator") { return .crystals }
            return nil
        }
    }

    /// Parses a jlcsearch list response: {"<category_key>": [ {...}, ... ]}.
    /// The wrapper key varies per category, so we take the first array value.
    static func decodeParts(_ data: Data) -> [JLCPart] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        for (_, v) in obj {
            if let arr = v as? [[String: Any]] {
                return arr.compactMap { dict in
                    guard let d = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
                    return try? JSONDecoder().decode(JLCPart.self, from: d)
                }
            }
        }
        return []
    }

    /// Fetches a category list with optional query items appended.
    static func fetch(category: Category, query: String = "") async -> [JLCPart] {
        var comps = URLComponents(string: "\(base)/\(category.rawValue)/list.json")!
        if !query.isEmpty {
            // jlcsearch accepts arbitrary ?key=value filters; a free-text
            // "q" is ignored harmlessly, category filters do the real work.
            comps.queryItems = query.split(separator: "&").compactMap {
                let kv = $0.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { return nil }
                return URLQueryItem(name: String(kv[0]), value: String(kv[1]))
            }
        }
        guard let url = comps.url,
              let (data, _) = try? await URLSession.shared.data(from: url) else { return [] }
        return decodeParts(data)
    }

    // MARK: - Passive lookup (value + package → LCSC match)

    /// Finds the best in-stock passive match for "10k resistor 0603".
    /// Returns the JLCPart or nil. Deterministic: first in-stock hit sorted
    /// by lowest price.
    static func findPassive(name: String) async -> JLCPart? {
        let n = name.lowercased()
        let pkg = ["0402", "0603", "0805", "1206"].first { n.contains($0) }
        var category: Category?
        var valueParam = ""
        if n.contains("resistor") || n.contains(" pull") {
            category = .resistors
            valueParam = resistanceParam(n)
        } else if n.contains("capacitor") || n.contains("decoupl") {
            category = .capacitors
            valueParam = capacitanceParam(n)
        } else if n.contains("inductor") {
            category = .inductors
        }
        guard let cat = category else { return nil }
        var q = ""
        if !valueParam.isEmpty { q += "&\(valueParam)" }
        if let pkg { q += "&package=\(pkg)" }
        let parts = await fetch(category: cat, query: q)
        return parts.filter { $0.inStock != false }
            .sorted { ($0.price1 ?? 9) < ($1.price1 ?? 9) }
            .first
    }

    /// Extracts `resistance=10k` from a name like "10kΩ Resistor 0603".
    static func resistanceParam(_ n: String) -> String {
        // Find first number with optional k/m suffix.
        let pattern = #"(\d+(?:\.\d+)?)(k|m|K|M|Ω|ohm|OHM)?"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return "" }
        let matches = re.matches(in: n, range: NSRange(n.startIndex..., in: n))
        // Prefer a match carrying a k/m suffix (the actual resistance value)
        // over bare package digits like "0603".
        guard let m = matches.first(where: {
            $0.range(at: 2).location != NSNotFound
        }) ?? matches.first,
              let r = Range(m.range(at: 1), in: n) else { return "" }
        var v = String(n[r])
        if m.range(at: 2).location != NSNotFound,
           let sr = Range(m.range(at: 2), in: n) {
            let sfx = n[sr].lowercased()
            // Ω/ohm suffixes carry no multiplier — drop them.
            v += (sfx == "Ω" || sfx == "ohm") ? "" : sfx
        }
        return "resistance=\(v)"
    }

    static func capacitanceParam(_ n: String) -> String {
        // "10µF" / "100nF" / "47uF" → capacitance=10u etc.
        let re = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)(µ|u|n|p|m)?F"#)
        guard let re, let m = re.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)),
              let r = Range(m.range(at: 1), in: n) else { return "" }
        var v = String(n[r])
        if m.range(at: 2).location != NSNotFound,
           let sr = Range(m.range(at: 2), in: n) {
            v += n[sr] == "µ" ? "u" : String(n[sr]).lowercased()
        }
        return "capacitance=\(v)"
    }

    // MARK: - LCSC map for exports

    /// Resolves LCSC numbers + unit prices for passives and recognizable ICs.
    /// Returns [designator: lcscNumber]; prices land in `priceCache`.
    static var lcscCache: [String: Int] = [:]
    static var priceCache: [String: Double] = [:]

    static func resolveLCSC(_ project: HardwareProject) async -> [String: Int] {
        var map = lcscCache
        for c in project.components {
            if map[c.reference] != nil { continue }
            let name = c.name.lowercased()
            if name.contains("resistor") || name.contains("capacitor") ||
               name.contains("inductor") || name.contains(" pull") ||
               name.contains("decoupl") {
                if let part = await findPassive(name: name), let lcsc = part.lcsc {
                    map[c.reference] = lcsc
                    lcscCache[c.reference] = lcsc
                    if let pr = part.price1 { priceCache[c.reference] = pr }
                }
            } else if let cat = Category.guess(name) {
                let parts = await fetch(category: cat)
                let needle = (c.partNumber.isEmpty ? c.name : c.partNumber).lowercased()
                if let hit = parts.first(where: {
                    ($0.mfr?.lowercased().contains(needle) == true) ||
                    ($0.description?.lowercased().contains(needle) == true)
                }), let lcsc = hit.lcsc {
                    map[c.reference] = lcsc
                    lcscCache[c.reference] = lcsc
                    if let pr = hit.price1 { priceCache[c.reference] = pr }
                }
            }
        }
        return map
    }

    /// BOM cost estimate in USD: sum of cached unit prices × quantities.
    /// Returns nil when nothing could be priced (offline / unknown parts).
    static func costEstimate(_ project: HardwareProject) -> Double? {
        var total = 0.0
        var matched = 0
        for c in project.components {
            guard let pr = priceCache[c.reference] else { continue }
            total += pr * Double(c.quantity)
            matched += 1
        }
        return matched > 0 ? total : nil
    }
}
