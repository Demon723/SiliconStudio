import Foundation

// MARK: - Feature auto-augment
//
// When featureGaps reports that a prompt asked for something the design
// lacks (LoRa radio, GPS, camera…), this adds a real catalog part with
// datasheet pinouts and pin-accurate nets instead of silently shipping an
// incomplete board. Bus pins are reused when the bus already exists
// (I2C_SDA/SCL, SPI_*, UART_*); spare GPIOs are allocated for the rest.
// Runs BEFORE postProcess so repair/route/DRC treat the additions like
// any other generated circuitry.

enum FeatureAugmenter {

    /// Mutates `p` adding missing requested features. Returns the list of
    /// feature labels that were added (still-missing labels are simply
    /// absent — caller re-runs featureGaps for the honest remainder).
    @discardableResult
    static func augment(_ p: inout HardwareProject, prompt: String) -> [String] {
        var gaps = AIHardwareOrchestrator.featureGaps(prompt: prompt, project: p)
        guard !gaps.isEmpty else { return [] }
        var added: [String] = []

        // --- Wireless/AI MCU gaps: one ESP32-S3 covers wifi+ble+ai ---------
        let wireless: Set<String> = ["wifi", "bluetooth", "ai accelerator"]
        let wantsWirelessMCU = gaps.contains { wireless.contains($0) }
        if wantsWirelessMCU {
            if ensureWirelessMCU(&p) {
                added += gaps.filter { wireless.contains($0) }
                gaps.removeAll { wireless.contains($0) }
            }
        }

        guard let mcuRef = primaryMCU(p)?.reference else {
            // No MCU to hang peripherals on — only power-only parts can be
            // added without dangling bus signals.
            for label in gaps where standaloneLabels.contains(label) {
                if addStandalone(&p, label: label) { added.append(label) }
            }
            return added
        }

        var ctx = BusContext(project: p, mcuRef: mcuRef)
        var pendingI2C = false

        for label in gaps {
            switch label {
            case "display":
                if addDisplay(&p, ctx: &ctx) { added.append(label); pendingI2C = true }
            case "environmental sensor":
                if addI2CSensor(&p, ctx: &ctx) { added.append(label); pendingI2C = true }
            case "gps":
                if addGPS(&p, ctx: &ctx) { added.append(label) }
            case "lora radio":
                if addLora(&p, ctx: &ctx) { added.append(label) }
            case "camera":
                if addCamera(&p, ctx: &ctx) { added.append(label); pendingI2C = true }
            case "audio":
                if addAudio(&p, ctx: &ctx) { added.append(label) }
            case "ethernet":
                if addEthernet(&p, ctx: &ctx) { added.append(label) }
            case "motor/servo":
                if addMotor(&p, ctx: &ctx, prompt: prompt) { added.append(label) }
            case "sd card":
                if addSDCard(&p, ctx: &ctx) { added.append(label) }
            case "battery":
                if addBattery(&p) { added.append(label) }
            default:
                if addStandalone(&p, label: label) { added.append(label) }
            }
        }

        if pendingI2C { ensureI2CPullups(&p) }
        return added
    }

    // MARK: - Context

    /// Bus/pin context for the primary MCU: existing bus pins to reuse and
    /// a GPIO allocator for new signal nets.
    struct BusContext {
        var usedPins: Set<String> = []
        var mcuName = ""
        var mcuRef = ""
        var nets: [ElectricalNet] = []
        var gpioPool: [String] = []
        var nextGpio = 0

        init(project: HardwareProject, mcuRef: String) {
            self.mcuRef = mcuRef
            self.nets = project.nets
            guard let mcu = project.components.first(where: { $0.reference == mcuRef }) else { return }
            mcuName = mcu.name
            // Collect every pin already spoken for on this MCU.
            for net in project.nets {
                for (ref, pin) in [(net.nodes.first, net.fromPin),
                                   (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                    if ref == mcuRef, let pin { usedPins.insert(PartPinout.norm(pin)) }
                }
            }
            // Candidate GPIO pool: signal-class pins from the datasheet
            // pinout, preferring GPIO/IO/P-numbered pins over fixed
            // function pins (EN, TXD, USB…).
            if let po = PinDatabase.pinout(forName: mcu.name, mpn: mcu.partNumber) {
                let bad = ["en", "reset", "txd", "rxd", "usb", "boot", "vdd", "vcc",
                           "3v3", "gnd", "dec", "dcd", "dtr", "rts", "cts"]
                gpioPool = po.pins.filter {
                    $0.cls == .signal && !bad.contains(PartPinout.norm($0.name))
                }.map(\.name)
            }
            if gpioPool.isEmpty {
                // Fallback pool for MCUs without a pin DB entry.
                gpioPool = (0..<30).map { "IO\($0)" }
            }
        }

        /// Next unused GPIO pin name, or nil when the pool is exhausted.
        mutating func allocGPIO() -> String? {
            while nextGpio < gpioPool.count {
                let pin = gpioPool[nextGpio]; nextGpio += 1
                if !usedPins.contains(PartPinout.norm(pin)) {
                    usedPins.insert(PartPinout.norm(pin))
                    return pin
                }
            }
            return nil
        }

        /// MCU pin already used on `netName`, if the project has that bus —
        /// new devices then share the same bus segment convention.
        func busPinReuse(_ netName: String) -> String? {
            for net in nets where net.name == netName {
                for (ref, pin) in [(net.nodes.first, net.fromPin),
                                   (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                    if ref == mcuRef, let pin { return pin }
                }
            }
            return nil
        }
    }

    /// Rail endpoint (ref, pin) already used on a power/ground net — new
    /// parts hang their VCC/GND off the same rail segment convention.
    static func railEndpoint(_ p: HardwareProject, names: [String])
        -> (ref: String, pin: String)? {
        for net in p.nets where names.contains(where: { net.name.contains($0) }) {
            for (ref, pin) in [(net.nodes.first, net.fromPin),
                               (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                guard let ref, let pin,
                      let comp = p.components.first(where: { $0.reference == ref }),
                      let cls = PinDatabase.pinClass(pin, partName: comp.name,
                                                     mpn: comp.partNumber),
                      cls == .power || cls == .ground else { continue }
                return (ref, pin)
            }
        }
        return nil
    }

    static func primaryMCU(_ p: HardwareProject) -> BOMItem? {
        p.components.first { c in
            c.kind == .ic && ["esp", "stm32", "nrf", "rp2040", "arduino", "mcu",
                              "processor", "soc", "chip"].contains { c.name.lowercased().contains($0) }
        } ?? p.components.first { $0.kind == .ic }
    }

    // MARK: - Placement / references / nets

    /// Next free designator for a prefix family ("U","S","DISP","BAT"…).
    static func nextRef(_ p: HardwareProject, prefix: String) -> String {
        var maxN = 0
        for c in p.components {
            guard c.reference.hasPrefix(prefix),
                  let n = Int(c.reference.dropFirst(prefix.count)) else { continue }
            maxN = max(maxN, n)
        }
        return "\(prefix)\(maxN + 1)"
    }

    /// First free top-left-origin center position for a w×h part, scanning
    /// a 2 mm grid inside the 2 mm edge keepout. Falls back to board center.
    static func freeSpot(_ p: HardwareProject, w: Double, h: Double) -> (x: Double, y: Double) {
        let W = p.pcbWidthMm, H = p.pcbHeightMm
        func overlaps(_ x: Double, _ y: Double) -> Bool {
            for c in p.components where c.layer == 0 || c.zMm >= 0 {
                if abs(c.xMm - x) < (c.widthMm + w) / 2 + 1.0 &&
                   abs(c.yMm - y) < (c.heightMm + h) / 2 + 1.0 { return true }
            }
            return false
        }
        var y = 2 + h / 2
        while y <= H - 2 - h / 2 {
            var x = 2 + w / 2
            while x <= W - 2 - w / 2 {
                if !overlaps(x, y) { return (x, y) }
                x += 2
            }
            y += 2
        }
        return (W / 2, H / 2)
    }

    static func makePart(_ p: inout HardwareProject, ref: String, name: String,
                         mpn: String, kind: ComponentKind,
                         w: Double, h: Double) -> BOMItem {
        let spot = freeSpot(p, w: w, h: h)
        let item = BOMItem(reference: ref, name: name, partNumber: mpn,
                           kind: kind, quantity: 1,
                           xMm: (spot.x * 2).rounded() / 2,
                           yMm: (spot.y * 2).rounded() / 2,
                           widthMm: w, heightMm: h, value: "",
                           layer: 0, zMm: 1.6, rotationDeg: 0)
        p.components.append(item)
        return item
    }

    /// Appends a 2-node net. nodes[0]↔fromPin, nodes[1]↔toPin.
    static func addNet(_ p: inout HardwareProject, _ name: String,
                       _ a: String, _ aPin: String?,
                       _ b: String, _ bPin: String?,
                       width: Double = 0.25, power: Bool = false) {
        p.nets.append(ElectricalNet(name: name, nodes: [a, b],
                                    routePoints: [], traceWidthMm: width,
                                    isPowerRail: power,
                                    fromPin: aPin, toPin: bPin))
    }

    /// Adds a 100nF decoupling cap across the 3V3/GND rails — every
    /// augmented powered IC gets one, matching the synthesizer's C1/C2.
    static func addDecoupling(_ p: inout HardwareProject) {
        guard let rail = railEndpoint(p, names: ["VDD_3V3", "3V3", "VOUT"]),
              let gnd = railEndpoint(p, names: ["GND"]) else { return }
        let cRef = nextRef(p, prefix: "C")
        _ = makePart(&p, ref: cRef,
                     name: "100nF Decoupling Capacitor 0402",
                     mpn: "GRM155R71C104KA88D", kind: .passive, w: 1.0, h: 0.5)
        addNet(&p, "VDD_3V3", cRef, "1", rail.ref, rail.pin, width: 0.3, power: true)
        addNet(&p, "GND", cRef, "2", gnd.ref, gnd.pin, width: 0.3, power: true)
    }

    /// Connects a new part's power pins to the design's existing rails.
    @discardableResult
    static func connectPower(_ p: inout HardwareProject, part: BOMItem,
                             vccPin: String, gndPin: String) -> Bool {
        var ok = false
        if let rail = railEndpoint(p, names: ["VDD_3V3", "3V3", "VCC_3V3", "VDD"]) {
            addNet(&p, "VDD_3V3", part.reference, vccPin, rail.ref, rail.pin,
                   width: 0.4, power: true)
            ok = true
        } else if let rail = railEndpoint(p, names: ["VBUS", "VBAT", "VIN", "5V"]) {
            addNet(&p, "VBUS_5V", part.reference, vccPin, rail.ref, rail.pin,
                   width: 0.4, power: true)
            ok = true
        }
        var gndOk = false
        if let gnd = railEndpoint(p, names: ["GND"]) {
            addNet(&p, "GND", part.reference, gndPin, gnd.ref, gnd.pin,
                   width: 0.4, power: true)
            gndOk = true
        }
        // Fallback for projects whose rail nets carry no pin declarations:
        // hang the part off the first IC's rail pins, reusing whatever net
        // name that pin already lives on (avoids same-pin/different-net
        // shorts the validator would flag).
        if (!ok || !gndOk),
           let ic = p.components.first(where: { $0.kind == .ic }),
           let po = PinDatabase.pinout(forName: ic.name, mpn: ic.partNumber) {
            if !ok, let pp = po.pins.first(where: {
                $0.cls == .power && ["3v3", "vdd", "vcc", "vin"].contains(PartPinout.norm($0.name))
            }) {
                let netName = existingNetName(p, ref: ic.reference, pin: pp.name) ?? "VDD_3V3"
                addNet(&p, netName, part.reference, vccPin, ic.reference, pp.name,
                       width: 0.4, power: true)
                ok = true
            }
            if !gndOk, let gp = po.pins.first(where: { $0.cls == .ground }) {
                let netName = existingNetName(p, ref: ic.reference, pin: gp.name) ?? "GND"
                addNet(&p, netName, part.reference, gndPin, ic.reference, gp.name,
                       width: 0.4, power: true)
            }
        }
        return ok
    }

    /// Net name already declaring (ref, pin), if any — reused so a rail pin
    /// never lands on two different net names.
    static func existingNetName(_ p: HardwareProject, ref: String, pin: String) -> String? {
        let norm = PartPinout.norm(pin)
        for net in p.nets {
            for (r, pn) in [(net.nodes.first, net.fromPin),
                            (net.nodes.count > 1 ? net.nodes[1] : nil, net.toPin)] {
                if r == ref, let pn, PartPinout.norm(pn) == norm { return net.name }
            }
        }
        return nil
    }

    // MARK: - Feature templates

    /// Swaps the main MCU for an ESP32-S3 (wifi+ble+ai in one) or adds one
    /// when the design has no MCU at all.
    static func ensureWirelessMCU(_ p: inout HardwareProject) -> Bool {
        if let mcu = primaryMCU(p) {
            let n = mcu.name.lowercased()
            guard !n.contains("esp32-s3") else { return true }
            // In-place upgrade: nets keep working because ElectricalRepair
            // re-maps pin names to the new datasheet pinout.
            if let i = p.components.firstIndex(where: { $0.reference == mcu.reference }) {
                p.components[i].name = "ESP32-S3-WROOM-1 Module"
                p.components[i].partNumber = "ESP32-S3-WROOM-1-N16R8"
                p.components[i].widthMm = 18
                p.components[i].heightMm = 25
                return true
            }
            return false
        }
        // No MCU: add a bare ESP32-S3 module with power only.
        let ref = nextRef(p, prefix: "U")
        let part = makePart(&p, ref: ref, name: "ESP32-S3-WROOM-1 Module",
                            mpn: "ESP32-S3-WROOM-1-N16R8", kind: .ic,
                            w: 18, h: 25)
        let ok = connectPower(&p, part: part, vccPin: "3V3", gndPin: "GND")
        addDecoupling(&p)
        return ok
    }

    /// 0.96" SSD1306 OLED on the I2C bus (SCL/SDA/RES + power).
    static func addDisplay(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "DISP")
        let part = makePart(&p, ref: ref,
                            name: "0.96in OLED Display SSD1306",
                            mpn: "SSD1306", kind: .display, w: 27, h: 27)
        var ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
        let sda = ctx.busPinReuse("I2C_SDA") ?? ctx.allocGPIO()
        let scl = ctx.busPinReuse("I2C_SCL") ?? ctx.allocGPIO()
        if let sda {
            addNet(&p, "I2C_SDA", ctx.mcuRef, sda, ref, "SDA", width: 0.2)
            ok = true
        }
        if let scl {
            addNet(&p, "I2C_SCL", ctx.mcuRef, scl, ref, "SCL", width: 0.2)
            ok = true
        }
        if let res = ctx.allocGPIO() {
            addNet(&p, "OLED_RES", ctx.mcuRef, res, ref, "RES", width: 0.2)
        }
        return ok
    }

    /// BME280 environmental sensor on I2C.
    static func addI2CSensor(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "S")
        let part = makePart(&p, ref: ref,
                            name: "BME280 Environmental Sensor",
                            mpn: "BME280", kind: .sensor, w: 20, h: 15)
        var ok = connectPower(&p, part: part, vccPin: "VDD", gndPin: "GND")
        if let sda = ctx.busPinReuse("I2C_SDA") ?? ctx.allocGPIO() {
            addNet(&p, "I2C_SDA", ctx.mcuRef, sda, ref, "SDA", width: 0.2)
            ok = true
        }
        if let scl = ctx.busPinReuse("I2C_SCL") ?? ctx.allocGPIO() {
            addNet(&p, "I2C_SCL", ctx.mcuRef, scl, ref, "SCL", width: 0.2)
            ok = true
        }
        return ok
    }

    /// u-blox Neo-6M GPS on UART (TX/RX crossed) + power.
    static func addGPS(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "GPS")
        let part = makePart(&p, ref: ref,
                            name: "Neo-6M GPS Module", mpn: "NEO-6M-0-001",
                            kind: .sensor, w: 25, h: 25)
        var ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
        // UART_TX net = MCU TX → GPS RX; UART_RX = GPS TX → MCU RX.
        if let tx = ctx.busPinReuse("UART_TX") ?? ctx.allocGPIO() {
            addNet(&p, "UART_TX", ctx.mcuRef, tx, ref, "RX", width: 0.2)
            ok = true
        }
        if let rx = ctx.busPinReuse("UART_RX") ?? ctx.allocGPIO() {
            addNet(&p, "UART_RX", ref, "TX", ctx.mcuRef, rx, width: 0.2)
            ok = true
        }
        return ok
    }

    /// Semtech SX1262 LoRa module on SPI (SCK/MOSI/MISO/NSS) + power.
    static func addLora(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "U")
        let part = makePart(&p, ref: ref,
                            name: "SX1262 LoRa Module", mpn: "SX1262IMLTRT",
                            kind: .radio, w: 20, h: 20)
        var ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
        if let sck = ctx.busPinReuse("SPI_SCK") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_SCK", ctx.mcuRef, sck, ref, "SCK", width: 0.2)
            ok = true
        }
        if let mosi = ctx.busPinReuse("SPI_MOSI") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_MOSI", ctx.mcuRef, mosi, ref, "MOSI", width: 0.2)
            ok = true
        }
        if let miso = ctx.busPinReuse("SPI_MISO") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_MISO", ref, "MISO", ctx.mcuRef, miso, width: 0.2)
            ok = true
        }
        if let nss = ctx.allocGPIO() {
            addNet(&p, "LORA_NSS", ctx.mcuRef, nss, ref, "NSS", width: 0.2)
        }
        if let dio = ctx.allocGPIO() {
            addNet(&p, "LORA_DIO0", ctx.mcuRef, dio, ref, "DIO0", width: 0.2)
        }
        addDecoupling(&p)
        return ok
    }

    /// OV2640 camera module: SCCB (I2C) config + parallel DVP data bus.
    /// Data lines are allocated until the GPIO pool runs out — a partially
    /// populated bus is reported honestly via the returned Bool only when
    /// at least the control + power links landed.
    static func addCamera(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "CAM")
        let part = makePart(&p, ref: ref,
                            name: "OV2640 Camera Module", mpn: "OV2640",
                            kind: .sensor, w: 24, h: 24)
        var ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
        if let sda = ctx.busPinReuse("I2C_SDA") ?? ctx.allocGPIO() {
            addNet(&p, "I2C_SDA", ctx.mcuRef, sda, ref, "SDA", width: 0.2)
            ok = true
        }
        if let scl = ctx.busPinReuse("I2C_SCL") ?? ctx.allocGPIO() {
            addNet(&p, "I2C_SCL", ctx.mcuRef, scl, ref, "SCL", width: 0.2)
            ok = true
        }
        // Control + pixel-clock lines.
        for (net, pin) in [("CAM_XCLK", "XCLK"), ("CAM_PCLK", "PCLK"),
                           ("CAM_VSYNC", "VSYNC"), ("CAM_HREF", "HREF")] {
            if let g = ctx.allocGPIO() {
                addNet(&p, net, ctx.mcuRef, g, ref, pin, width: 0.2)
            }
        }
        // D0–D7 data bus — as many as GPIOs remain.
        for i in 0..<8 {
            if let g = ctx.allocGPIO() {
                addNet(&p, "CAM_D\(i)", ctx.mcuRef, g, ref, "D\(i)", width: 0.2)
            }
        }
        addDecoupling(&p)
        return ok
    }

    /// WIZnet W5500 Ethernet module on SPI (SCK/MOSI/MISO/SCS) + power.
    static func addEthernet(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "ETH")
        let part = makePart(&p, ref: ref,
                            name: "W5500 Ethernet Module", mpn: "W5500",
                            kind: .ic, w: 20, h: 18)
        var ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
        if let sck = ctx.busPinReuse("SPI_SCK") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_SCK", ctx.mcuRef, sck, ref, "SCK", width: 0.2)
            ok = true
        }
        if let mosi = ctx.busPinReuse("SPI_MOSI") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_MOSI", ctx.mcuRef, mosi, ref, "MOSI", width: 0.2)
            ok = true
        }
        if let miso = ctx.busPinReuse("SPI_MISO") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_MISO", ref, "MISO", ctx.mcuRef, miso, width: 0.2)
            ok = true
        }
        if let cs = ctx.allocGPIO() {
            addNet(&p, "ETH_CS", ctx.mcuRef, cs, ref, "SCS", width: 0.2)
        }
        if let irq = ctx.allocGPIO() {
            addNet(&p, "ETH_INT", ctx.mcuRef, irq, ref, "INT", width: 0.2)
        }
        addDecoupling(&p)
        return ok
    }

    /// Motor/servo: SG90 for "servo" prompts, DRV8833 dual driver otherwise.
    static func addMotor(_ p: inout HardwareProject, ctx: inout BusContext,
                         prompt: String) -> Bool {
        if prompt.lowercased().contains("servo") &&
           !prompt.lowercased().contains("stepper") {
            let ref = nextRef(p, prefix: "SV")
            let part = makePart(&p, ref: ref,
                                name: "SG90 Servo Motor", mpn: "SG90",
                                kind: .ic, w: 12, h: 30)
            var ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
            if let sig = ctx.allocGPIO() {
                addNet(&p, "SERVO_SIG", ctx.mcuRef, sig, ref, "SIG", width: 0.2)
                ok = true
            }
            return ok
        }
        // DRV8833 dual H-bridge: logic on 3V3, motor supply on the
        // battery/VBUS rail when one exists.
        let ref = nextRef(p, prefix: "DRV")
        let part = makePart(&p, ref: ref,
                            name: "DRV8833 Dual Motor Driver", mpn: "DRV8833",
                            kind: .ic, w: 17, h: 17)
        let ok = connectPower(&p, part: part, vccPin: "VCC", gndPin: "GND")
        if let vm = railEndpoint(p, names: ["VBAT", "VBUS_5V", "5V"]) {
            addNet(&p, "VM_5V", part.reference, "VM", vm.ref, vm.pin,
                   width: 0.5, power: true)
        }
        for (net, pin) in [("MOTOR_AIN1", "AIN1"), ("MOTOR_AIN2", "AIN2"),
                           ("MOTOR_BIN1", "BIN1"), ("MOTOR_BIN2", "BIN2"),
                           ("MOTOR_STBY", "STBY")] {
            if let g = ctx.allocGPIO() {
                addNet(&p, net, ctx.mcuRef, g, ref, pin, width: 0.2)
            }
        }
        addDecoupling(&p)
        return ok
    }

    /// Micro SD card module on SPI (SCK/MOSI/MISO/CS) + power.
    static func addSDCard(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "SD")
        let part = makePart(&p, ref: ref,
                            name: "Micro SD Card Module", mpn: "MICROSD-SPI",
                            kind: .connector, w: 24, h: 32)
        var ok = connectPower(&p, part: part, vccPin: "VDD", gndPin: "GND")
        if let sck = ctx.busPinReuse("SPI_SCK") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_SCK", ctx.mcuRef, sck, ref, "SCK", width: 0.2)
            ok = true
        }
        if let mosi = ctx.busPinReuse("SPI_MOSI") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_MOSI", ctx.mcuRef, mosi, ref, "MOSI", width: 0.2)
            ok = true
        }
        if let miso = ctx.busPinReuse("SPI_MISO") ?? ctx.allocGPIO() {
            addNet(&p, "SPI_MISO", ref, "MISO", ctx.mcuRef, miso, width: 0.2)
            ok = true
        }
        if let cs = ctx.allocGPIO() {
            addNet(&p, "SD_CS", ctx.mcuRef, cs, ref, "CS", width: 0.2)
        }
        return ok
    }

    /// 8Ω speaker driven from an MCU GPIO (buzzer-style single-ended
    /// drive through the GPIO's drive strength — same convention the
    /// synthesizer uses for its spk pin).
    static func addAudio(_ p: inout HardwareProject, ctx: inout BusContext) -> Bool {
        let ref = nextRef(p, prefix: "SPK")
        guard let g = ctx.allocGPIO() else { return false }
        _ = makePart(&p, ref: ref,
                     name: "8Ω Mini Speaker", mpn: "SPK-8R-2030",
                     kind: .passive, w: 20, h: 15)
        addNet(&p, "AUDIO_OUT", ctx.mcuRef, g, ref, "1", width: 0.25)
        if let gnd = railEndpoint(p, names: ["GND"]) {
            addNet(&p, "GND", ref, "2", gnd.ref, gnd.pin, width: 0.4, power: true)
        }
        return true
    }

    /// LiPo cell wired into the power tree: charger BAT pin when a charger
    /// exists, else the regulator VIN, else the board's VBAT rail.
    static func addBattery(_ p: inout HardwareProject) -> Bool {
        let ref = nextRef(p, prefix: "BAT")
        // Host: charger (BAT pin) > regulator (VIN) > first power IC.
        var host: (ref: String, pin: String)?
        for c in p.components {
            let n = c.name.lowercased()
            if n.contains("tp4056") || n.contains("mcp73831") || n.contains("charger") {
                host = (c.reference, "BAT"); break
            }
        }
        if host == nil {
            for c in p.components {
                let n = c.name.lowercased()
                if n.contains("ams1117") || n.contains("regulator") ||
                   n.contains("mt3608") || n.contains("mp1584") ||
                   n.contains("ldo") {
                    host = (c.reference, "VIN"); break
                }
            }
        }
        guard let h = host else { return false }
        _ = makePart(&p, ref: ref,
                     name: "LiPo Battery 3.7V 1000mAh",
                     mpn: "LiPo-3.7V-1000", kind: .battery,
                     w: 30, h: 20)
        addNet(&p, "VBAT_3V7", ref, "VBAT", h.ref, h.pin, width: 0.6, power: true)
        if let gnd = railEndpoint(p, names: ["GND"]) {
            addNet(&p, "GND", ref, "GND", gnd.ref, gnd.pin, width: 0.6, power: true)
        }
        return true
    }

    /// Features that need no MCU bus (power-only or self-contained).
    static let standaloneLabels: Set<String> = ["battery"]

    /// Last-resort: adds a minimal representative part for labels without
    /// a dedicated template.
    static func addStandalone(_ p: inout HardwareProject, label: String) -> Bool {
        switch label {
        case "battery": return addBattery(&p)
        default: return false
        }
    }

    // MARK: - I2C pull-ups

    /// Ensures every I2C_* net has a pull-up resistor endpoint. Adds a
    /// 4.7kΩ resistor per un-pulled line, wired rail→line like the
    /// synthesizer does.
    static func ensureI2CPullups(_ p: inout HardwareProject) {
        for line in ["I2C_SDA", "I2C_SCL"] {
            let nets = p.nets.filter { $0.name == line }
            guard !nets.isEmpty else { continue }
            // Already pulled up if any endpoint is a resistor-kind part.
            let pulled = nets.contains { net in
                net.nodes.contains { ref in
                    p.components.first { $0.reference == ref }?.kind == .passive &&
                    (p.components.first { $0.reference == ref }?.name
                        .lowercased().contains("resistor") ?? false)
                }
            }
            if pulled { continue }
            // Host ref+pin: reuse the bus pin already on the net.
            guard let hostNet = nets.first,
                  let hostRef = hostNet.nodes.first,
                  let hostPin = hostNet.fromPin,
                  let rail = railEndpoint(p, names: ["VDD_3V3", "3V3", "VOUT"]) else { continue }
            let rRef = nextRef(p, prefix: "R")
            let r = makePart(&p, ref: rRef,
                             name: "4.7kΩ Resistor \(line) Pull-up 0603",
                             mpn: "RC0603FR-074K7L", kind: .passive, w: 1.6, h: 0.8)
            _ = r
            addNet(&p, "VDD_3V3", rRef, "1", rail.ref, rail.pin,
                   width: 0.3, power: true)
            addNet(&p, line, rRef, "2", hostRef, hostPin, width: 0.2)
        }
    }
}

