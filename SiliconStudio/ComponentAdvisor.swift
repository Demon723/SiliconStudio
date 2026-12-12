import Foundation

// MARK: - BOM substitution & supply-chain advisor

/// Heuristic second-source/lifecycle suggestions for known parts.
/// No live pricing API — flags sole-sourced or EOL-risk components with
/// pin-compatible alternatives the user should verify against a distributor.
struct SubstitutionAdvice: Identifiable {
    let id = UUID()
    var designator: String
    var partName: String
    var risk: Risk
    var suggestions: [String]
    var note: String

    enum Risk { case low, medium, high }
}

enum ComponentAdvisor {

    /// Known part → (risk, alternatives, note). Matching is by substring
    /// on the component name, case-insensitive.
    private static let table: [(match: [String], risk: SubstitutionAdvice.Risk,
                                alts: [String], note: String)] = [
        (["esp32-s3-wroom"], .medium,
         ["ESP32-S2-WROOM-1 (no native USB-OTG on S2)", "ESP32-C3-WROOM-02 (RISC-V, fewer GPIO)"],
         "S3 is current-gen; S2/C3 are pin-similar fallbacks but feature-reduced."),
        (["esp32"], .low,
         ["ESP32-WROOM-32E", "ESP32-S3-WROOM-1"],
         "Multiple ESP32 variants share the module footprint family."),
        (["tp4056"], .low,
         ["MCP73831 (single-cell LiPo charger)", "BQ2407x (power-path charger)"],
         "TP4056 is commodity; MCP73831 is a common pin-adjacent alternative."),
        (["bme280"], .medium,
         ["BMP280 (no humidity)", "BMP390 (higher accuracy, I2C/SPI)"],
         "Bosch EOL'd BME280 in some channels — BMP390 is the recommended successor."),
        (["ams1117"], .medium,
         ["AP2112K (lower quiescent current)", "ME6211 (1A LDO)"],
         "AMS1117 is mature; AP2112/ME6211 are pin-compatible modern LDOs."),
        (["sx1262"], .low,
         ["SX1276 (sub-GHz LoRa)", "SX1268 (PA variant)"],
         "Semtech Pin-to-pin LoRa family; check band plan (868/915 vs 433)."),
        (["ssd1351", "amoled"], .medium,
         ["ST7789 (cheaper TFT)", "ILI9341 (common SPI TFT)"],
         "OLED driver ICs vary by panel — verify FPC pinout before swapping."),
        (["rp2040"], .low,
         ["STM32F103 (ARM Cortex-M3)", "GD32VF103 (RISC-V)"],
         "RP2040 is plentiful; STM32 is the closest ARM alternative."),
        (["stm32"], .low,
         ["GD32F4 (pin-compatible clone)", "APM32F4"],
         "GD32/APM32 are drop-in STM32 clones — good for shortage hedging."),
    ]

    static func analyze(_ p: HardwareProject) -> [SubstitutionAdvice] {
        p.components.compactMap { c in
            let name = c.name.lowercased()
            guard let rule = table.first(where: { rule in
                rule.match.contains { name.contains($0) }
            }) else { return nil }
            return SubstitutionAdvice(
                designator: c.reference,
                partName: c.name,
                risk: rule.risk,
                suggestions: rule.alts,
                note: rule.note)
        }
    }
}
