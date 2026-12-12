import Foundation

// MARK: - Real component package database
//
// Datasheet-derived pin counts, pitch, and thermal flags for the parts the
// synthesizer actually places. Used by the 3D viewport (pin geometry) and the
// 2D PCB view (pad arrays) so boards look like real fab outputs.

struct PackageSpec {
    /// Pins along each footprint edge (top = -Y, bottom = +Y in board coords).
    var topPins: Int = 0
    var bottomPins: Int = 0
    var leftPins: Int = 0
    var rightPins: Int = 0
    /// Nominal pin/pad pitch in mm.
    var pitchMm: Double = 1.0
    /// Exposed thermal pad under the package (QFN-style).
    var thermalPad: Bool = false
    /// Laser-etched top marking shown on the package lid.
    var marking: String = ""
    /// Package footprint dimensions (datasheet-accurate).
    var widthMM: Double = 10.0
    var lengthMM: Double = 10.0
    var heightMM: Double = 1.2
    /// True when the name matched a specific known package — callers may
    /// override LLM-supplied dimensions with these datasheet values.
    /// False for generic/mechanical fallbacks where the spec's own
    /// dimensions (display size, battery capacity) are more accurate.
    var isCatalogMatch: Bool = false

    var totalPins: Int { topPins + bottomPins + leftPins + rightPins }
    var hasEdgePins: Bool { totalPins > 0 }
}

enum ComponentLibrary {

    /// Match a component display name to its package spec. Substring matching
    /// keeps it robust to naming variations from the AI or synthesizer.
    static func spec(for name: String) -> PackageSpec {
        let n = name.lowercased()

        // --- Passives by IPC size code ---
        // Checked first: "0603"/"0805" in a name is unambiguous — a
        // "button pull-up (0603)" is a resistor, not a tactile switch.
        if n.contains("0603") {
            return PackageSpec(topPins: 2, bottomPins: 2,
                               pitchMm: 0.95, marking: "0603",
                               widthMM: 1.6, lengthMM: 0.8, heightMM: 0.6,
                               isCatalogMatch: true)
        }
        if n.contains("0805") {
            return PackageSpec(topPins: 2, bottomPins: 2,
                               pitchMm: 1.2, marking: "0805",
                               widthMM: 2.0, lengthMM: 1.2, heightMM: 0.7,
                               isCatalogMatch: true)
        }
        if n.contains("0402") {
            return PackageSpec(topPins: 2, bottomPins: 2,
                               pitchMm: 0.65, marking: "0402",
                               widthMM: 1.0, lengthMM: 0.5, heightMM: 0.4,
                               isCatalogMatch: true)
        }
        if n.contains("1210") {
            return PackageSpec(topPins: 2, bottomPins: 2,
                               pitchMm: 2.1, marking: "1210",
                               widthMM: 3.2, lengthMM: 2.5, heightMM: 1.9,
                               isCatalogMatch: true)
        }
        if n.contains("1206") {
            return PackageSpec(topPins: 2, bottomPins: 2,
                               pitchMm: 1.7, marking: "1206",
                               widthMM: 3.2, lengthMM: 1.6, heightMM: 0.9,
                               isCatalogMatch: true)
        }

        // --- More real parts (checked before generic catches like "usb",
        //     "sensor", "tps" which would mis-dimension these) ---
        if n.contains("ds3231") {
            // DS3231 RTC: SOIC-8, 4 pins per long side.
            return PackageSpec(leftPins: 4, rightPins: 4,
                               pitchMm: 1.27, marking: "DS3231",
                               widthMM: 5, lengthMM: 6, heightMM: 1.5,
                               isCatalogMatch: true)
        }
        if n.contains("max17048") || n.contains("max1704") {
            // MAX17048 fuel gauge: 8-bump DSBGA ≈1.5×1.5mm.
            return PackageSpec(bottomPins: 8, pitchMm: 0.5, marking: "MAX17048",
                               widthMM: 1.5, lengthMM: 1.5, heightMM: 0.8,
                               isCatalogMatch: true)
        }
        if n.contains("mpu6050") || n.contains("mpu6500") {
            // MPU-60xx IMU: QFN-24 + thermal pad.
            return PackageSpec(topPins: 6, bottomPins: 6,
                               leftPins: 6, rightPins: 6,
                               pitchMm: 0.5, thermalPad: true, marking: "MPU60x0",
                               widthMM: 4, lengthMM: 4, heightMM: 0.9,
                               isCatalogMatch: true)
        }
        if n.contains("ch340") {
            // CH340G USB-UART: SOP-16, 8 pins per long side.
            return PackageSpec(leftPins: 8, rightPins: 8,
                               pitchMm: 1.27, marking: "CH340G",
                               widthMM: 6, lengthMM: 10, heightMM: 1.5,
                               isCatalogMatch: true)
        }
        if n.contains("cp2102") {
            // CP2102 USB-UART: QFN-28.
            return PackageSpec(topPins: 7, bottomPins: 7,
                               leftPins: 7, rightPins: 7,
                               pitchMm: 0.5, thermalPad: true, marking: "CP2102",
                               widthMM: 4, lengthMM: 4, heightMM: 0.9,
                               isCatalogMatch: true)
        }
        if n.contains("w25q") {
            // W25Q SPI flash: SOIC-8.
            return PackageSpec(leftPins: 4, rightPins: 4,
                               pitchMm: 1.27, marking: "W25Q",
                               widthMM: 5.3, lengthMM: 6, heightMM: 1.5,
                               isCatalogMatch: true)
        }
        if n.contains("mt3608") {
            // MT3608 boost converter: SOT-23-6.
            return PackageSpec(topPins: 3, bottomPins: 3,
                               pitchMm: 0.95, marking: "MT3608",
                               widthMM: 2.9, lengthMM: 1.6, heightMM: 1.1,
                               isCatalogMatch: true)
        }
        if n.contains("ip5306") {
            // IP5306 power-bank PMIC module.
            return PackageSpec(marking: "IP5306",
                               widthMM: 10, lengthMM: 10, heightMM: 3.0,
                               isCatalogMatch: true)
        }
        if n.contains("neopixel") || n.contains("ws2812") {
            // WS2812 RGB LED: 5050 package.
            return PackageSpec(bottomPins: 4, pitchMm: 2.54, marking: "WS2812",
                               widthMM: 5, lengthMM: 5, heightMM: 1.0,
                               isCatalogMatch: true)
        }

        // --- MCUs / modules ---
        if n.contains("esp32-s3") || n.contains("wroom") {
            // ESP32-S3-WROOM-1: 18×25.5mm module, castellated pads on the two
            // long edges only, 1.27mm pitch.
            return PackageSpec(topPins: 0, bottomPins: 0,
                               leftPins: 13, rightPins: 13,
                               pitchMm: 1.27, marking: "ESP32-S3",
                               widthMM: 18, lengthMM: 25.5, heightMM: 3.3,
                               isCatalogMatch: true)
        }
        if n.contains("esp32") {
            return PackageSpec(topPins: 7, bottomPins: 7,
                               leftPins: 7, rightPins: 7,
                               pitchMm: 1.27, marking: "ESP32",
                               widthMM: 14, lengthMM: 14, heightMM: 1.8,
                               isCatalogMatch: true)
        }
        if n.contains("stm32") {
            // STM32F411CEU6: LQFP-48.
            return PackageSpec(topPins: 12, bottomPins: 12,
                               leftPins: 12, rightPins: 12,
                               pitchMm: 0.5, marking: "STM32F411",
                               widthMM: 7, lengthMM: 7, heightMM: 1.4,
                               isCatalogMatch: true)
        }
        if n.contains("nrf52") || n.contains("nrf52840") {
            // nRF52840-QIAA: QFN-48 + thermal pad.
            return PackageSpec(topPins: 12, bottomPins: 12,
                               leftPins: 12, rightPins: 12,
                               pitchMm: 0.5, thermalPad: true, marking: "nRF52840",
                               widthMM: 7, lengthMM: 7, heightMM: 0.9,
                               isCatalogMatch: true)
        }
        if n.contains("rp2040") {
            // RP2040: QFN-56 + thermal pad.
            return PackageSpec(topPins: 14, bottomPins: 14,
                               leftPins: 14, rightPins: 14,
                               pitchMm: 0.4, thermalPad: true, marking: "RP2040",
                               widthMM: 8, lengthMM: 8, heightMM: 1.0,
                               isCatalogMatch: true)
        }
        if n.contains("sx1262") || n.contains("sx1276") || n.contains("lora") {
            // Known RF module families (Ra-02, E22, E32, EBYTE…) are ~17×16mm
            // boards with a pin header — keep caller-supplied dims. Bare
            // "module" wording is NOT enough: SX1262IMLTRT is the QFN chip.
            if n.contains("ra-02") || n.contains("e22") || n.contains("e32") ||
               n.contains("ebyte") || n.contains("lora module") ||
               n.contains("rf module") || n.contains("rfm9") ||
               n.contains("hope") || n.contains("transceiver module") {
                // HopeRF RFM9x series: 16×16×3.3 mm module with U.FL.
                if n.contains("rfm9") {
                    return PackageSpec(bottomPins: 14, pitchMm: 2.0,
                                       marking: "RFM9x",
                                       widthMM: 16, lengthMM: 16, heightMM: 3.3,
                                       isCatalogMatch: true)
                }
                return PackageSpec(bottomPins: 14, pitchMm: 2.54, marking: "RF",
                                   widthMM: 17, lengthMM: 16, heightMM: 2.3)
            }
            // SX1262: QFN-24 + thermal pad.
            return PackageSpec(topPins: 6, bottomPins: 6,
                               leftPins: 6, rightPins: 6,
                               pitchMm: 0.65, thermalPad: true, marking: "SX1262",
                               widthMM: 4, lengthMM: 4, heightMM: 0.9,
                               isCatalogMatch: true)
        }

        // --- Power ---
        if n.contains("tp4056") {
            // TP4056: SOT-23-6.
            return PackageSpec(topPins: 3, bottomPins: 3,
                               pitchMm: 0.95, marking: "4056",
                               widthMM: 2.9, lengthMM: 1.6, heightMM: 1.1,
                               isCatalogMatch: true)
        }
        if n.contains("ams1117") || n.contains("regulator") || n.contains("ldo") {
            // AMS1117: SOT-223 (3 leads + tab).
            return PackageSpec(bottomPins: 3, pitchMm: 2.3, marking: "AMS1117",
                               widthMM: 6.5, lengthMM: 3.5, heightMM: 1.6,
                               isCatalogMatch: true)
        }
        if n.contains("tps61023") || n.contains("tps63020") {
            // TPS61023/63020: SOT-23-6 boost/buck converter.
            return PackageSpec(topPins: 3, bottomPins: 3,
                               pitchMm: 0.95, marking: "TPS6102x",
                               widthMM: 2.9, lengthMM: 1.6, heightMM: 1.1,
                               isCatalogMatch: true)
        }
        if n.contains("tps") || n.contains("buck") || n.contains("pmic") {
            return PackageSpec(topPins: 8, bottomPins: 8,
                               leftPins: 4, rightPins: 4,
                               pitchMm: 0.5, thermalPad: true, marking: "PMIC",
                               widthMM: 5, lengthMM: 5, heightMM: 1.2,
                               isCatalogMatch: true)
        }

        // --- Sensors / modules ---
        if n.contains("bme280") || n.contains("bmp") {
            // BME280: LGA-8 (2 pads per side).
            return PackageSpec(topPins: 2, bottomPins: 2,
                               leftPins: 2, rightPins: 2,
                               pitchMm: 1.5, marking: "BME280",
                               widthMM: 2.5, lengthMM: 2.5, heightMM: 0.95,
                               isCatalogMatch: true)
        }
        if n.contains("sensor") {
            // Generic sensor module — keep caller-supplied footprint.
            return PackageSpec(topPins: 4, bottomPins: 4,
                               pitchMm: 1.27, marking: "SNSR",
                               widthMM: 10, lengthMM: 10, heightMM: 1.5)
        }
        if n.contains("camera") {
            // Camera modules (OV2640, IMX…) are ~24×24mm PCBs — catalog
            // default beats LLM-guessed footprints; FPC means no edge pins.
            if n.contains("module") || n.contains("ov2640") ||
               n.contains("ov5640") || n.contains("imx") {
                return PackageSpec(marking: "CAM",
                                   widthMM: 24, lengthMM: 24, heightMM: 3.0,
                                   isCatalogMatch: true)
            }
            // Bare camera IC: 15-pin FPC edge connector.
            return PackageSpec(bottomPins: 15, pitchMm: 0.5, marking: "CAM",
                               widthMM: 8, lengthMM: 8, heightMM: 3.0,
                               isCatalogMatch: true)
        }

        // --- Human interface / audio ---
        if n.contains("tactile") || n.contains("button") || n.contains("switch") {
            // 6×6 tactile switch: 2 pins per side.
            return PackageSpec(topPins: 2, bottomPins: 2,
                               leftPins: 2, rightPins: 2,
                               pitchMm: 3.0, marking: "SW",
                               widthMM: 6, lengthMM: 6, heightMM: 2.5,
                               isCatalogMatch: true)
        }
        if n.contains("speaker") {
            // Drivers range 8–40mm — keep caller dims, spec height only.
            return PackageSpec(leftPins: 1, rightPins: 1,
                               pitchMm: 4.0, marking: "SPK",
                               widthMM: 10, lengthMM: 10, heightMM: 3.0)
        }

        // --- Displays ---
        if n.contains("ssd1351") || n.contains("amoled") || n.contains("display") ||
           n.contains("lcd") || n.contains("oled") {
            // RGB/FPC display interface ~ 36 pins on one edge.
            return PackageSpec(bottomPins: 36, pitchMm: 0.5, marking: "DISP",
                               widthMM: 45, lengthMM: 50, heightMM: 1.2)
        }

        // --- Connectors ---
        if n.contains("usb-c") || n.contains("usb") {
            // USB-C mid-mount receptacle: two rows of pads.
            return PackageSpec(topPins: 12, bottomPins: 12,
                               pitchMm: 0.5, marking: "USB-C",
                               widthMM: 9, lengthMM: 7.5, heightMM: 3.4,
                               isCatalogMatch: true)
        }

        // --- Antennas ---
        if n.contains("antenna") || n.contains("helical") {
            // SMD antenna: 2 solder pads, no package pins.
            return PackageSpec(bottomPins: 2, pitchMm: 2.0, marking: "ANT",
                               widthMM: 3, lengthMM: 3, heightMM: 1.0)
        }

        // --- Battery ---
        if n.contains("lipo") || n.contains("battery") || n.contains("18650") ||
           n.contains("li-ion") || n.contains("14500") {
            // Recognized cell form factors beat LLM-guessed footprints.
            // Code = thickness×width×length mm (e.g. 503040 → 5×30×40).
            if n.contains("18650") {
                return PackageSpec(marking: "18650",
                                   widthMM: 18, lengthMM: 65, heightMM: 18,
                                   isCatalogMatch: true)
            }
            for (code, w, l, h) in [("503040", 30.0, 40.0, 5.0),
                                    ("502030", 20.0, 30.0, 5.0),
                                    ("402535", 20.0, 35.0, 4.0),
                                    ("652535", 25.0, 35.0, 6.5),
                                    ("502535", 25.0, 35.0, 5.0)] {
                if n.contains(code) {
                    return PackageSpec(marking: "LiPo",
                                       widthMM: w, lengthMM: l, heightMM: h,
                                       isCatalogMatch: true)
                }
            }
            return PackageSpec(marking: "LiPo",
                               widthMM: 28, lengthMM: 20, heightMM: 4.0)
        }
        // --- Generic passives (axial, no IPC size code) ---
        if n.contains("capacitor") || n.contains("resistor") || n.contains("inductor") {
            // Axial chip part: two terminations, no edge pins.
            return PackageSpec(widthMM: 1.6, lengthMM: 0.8, heightMM: 0.6)
        }

        // --- Fallbacks by kind are handled by callers; generic IC guess. ---
        return PackageSpec(topPins: 8, bottomPins: 8,
                           leftPins: 8, rightPins: 8,
                           pitchMm: 1.0, marking: "",
                           widthMM: 8, lengthMM: 8, heightMM: 1.2)
    }

    /// Per-edge pin counts as an ordered tuple (top, bottom, left, right).
    static func edgeCounts(_ spec: PackageSpec) -> (Int, Int, Int, Int) {
        (spec.topPins, spec.bottomPins, spec.leftPins, spec.rightPins)
    }
}
