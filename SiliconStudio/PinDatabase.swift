import Foundation

// MARK: - Datasheet pin database
//
// Real pinouts for the catalog part families SiliconStudio places. Used by
// ElectricalValidator to prove a declared net endpoint lands on a pin that
// actually exists and has the right electrical class (power / ground /
// signal). Pin names follow datasheet convention; "#" suffixes (CS#, SCL#)
// are stored without the # and matched case-insensitively.

enum PinClass: String, Hashable {
    case power    // VDD/VCC/VIN/VOUT/VBUS/3V3 — driven rail pins
    case ground   // GND/VSS/AGND/V-/EP
    case signal   // GPIO/I2C/SPI/UART/data pins — neither rail nor return
}

struct PinDef: Hashable {
    var name: String
    var cls: PinClass
}

struct PartPinout {
    /// All known pins for the part.
    var pins: [PinDef]
    /// Alternate names the datasheet/marketing name may carry.
    var aliases: [String] = []

    func pin(named name: String) -> PinDef? {
        let key = Self.norm(name)
        return pins.first { Self.norm($0.name) == key }
    }

    /// Strip package suffixes, "#" markers, and common decorations so
    /// "CS#", "cs", "CS" all resolve to the same pin.
    static func norm(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespaces)
    }
}

enum PinDatabase {

    // MARK: - Pin builders (keep the tables compact & readable)

    private static func p(_ names: [String], _ cls: PinClass) -> [PinDef] {
        names.map { PinDef(name: $0, cls: cls) }
    }
    private static func range(_ prefix: String, _ lo: Int, _ hi: Int,
                              _ cls: PinClass, pad: Int = 2) -> [PinDef] {
        (lo...hi).map { PinDef(name: String(format: "\(prefix)%0\(pad)d", $0), cls: cls) }
    }
    private static func out(_ pairs: [(String, PinClass)]) -> [PinDef] {
        pairs.map { PinDef(name: $0.0, cls: $0.1) }
    }

    // MARK: - Catalog part pinouts (datasheet-derived)

    /// Ordered most-specific first — first substring hit wins.
    private static let table: [(keys: [String], pins: [PinDef])] = [
        // --- MCUs / modules ---
        (["esp32-s3", "esp32s3"], out([
            ("3V3", .power), ("EN", .signal),
            ("IO0", .signal), ("IO1", .signal), ("IO2", .signal), ("IO3", .signal),
            ("IO4", .signal), ("IO5", .signal), ("IO6", .signal), ("IO7", .signal),
            ("IO8", .signal), ("IO9", .signal), ("IO10", .signal), ("IO11", .signal),
            ("IO12", .signal), ("IO13", .signal), ("IO14", .signal), ("IO15", .signal),
            ("IO16", .signal), ("IO17", .signal), ("IO18", .signal), ("IO19", .signal),
            ("IO20", .signal), ("IO21", .signal),
            ("TXD0", .signal), ("RXD0", .signal),
            ("USB_D+", .signal), ("USB_D-", .signal),
            ("GND", .ground), ("GND2", .ground), ("GND3", .ground),
        ])),
        (["esp32-c3", "c3-mini", "esp32c3"], out([
            ("3V3", .power), ("EN", .signal),
            ("GPIO0", .signal), ("GPIO1", .signal), ("GPIO2", .signal),
            ("GPIO3", .signal), ("GPIO4", .signal), ("GPIO5", .signal),
            ("GPIO12", .signal), ("GPIO13", .signal),
            ("GPIO18", .signal), ("GPIO19", .signal), ("GPIO20", .signal),
            ("GPIO21", .signal),
            ("GND", .ground), ("GND2", .ground), ("GND3", .ground),
        ])),
        (["esp32"], out([
            ("3V3", .power), ("EN", .signal),
            ("GPIO0", .signal), ("GPIO1", .signal), ("GPIO2", .signal),
            ("GPIO3", .signal), ("GPIO4", .signal), ("GPIO5", .signal),
            ("GPIO12", .signal), ("GPIO13", .signal), ("GPIO14", .signal),
            ("GPIO15", .signal), ("GPIO16", .signal), ("GPIO17", .signal),
            ("GPIO18", .signal), ("GPIO19", .signal), ("GPIO21", .signal),
            ("GPIO22", .signal), ("GPIO23", .signal), ("GPIO25", .signal),
            ("GPIO26", .signal), ("GPIO27", .signal), ("GPIO32", .signal),
            ("GPIO33", .signal), ("GPIO34", .signal), ("GPIO35", .signal),
            ("GPIO36", .signal), ("GPIO39", .signal),
            ("TXD0", .signal), ("RXD0", .signal),
            ("GND", .ground), ("GND2", .ground), ("GND3", .ground),
        ])),
        (["nrf52840", "nrf52"], out([
            ("VDD", .power), ("DEC1", .power), ("DEC4", .power),
            ("P0.00", .signal), ("P0.01", .signal), ("P0.02", .signal),
            ("P0.03", .signal), ("P0.04", .signal), ("P0.05", .signal),
            ("P0.06", .signal), ("P0.07", .signal), ("P0.08", .signal),
            ("P0.09", .signal), ("P0.10", .signal), ("P0.11", .signal),
            ("P0.12", .signal), ("P0.13", .signal), ("P0.14", .signal),
            ("P0.15", .signal), ("P0.16", .signal), ("P0.17", .signal),
            ("P0.18", .signal), ("P0.19", .signal), ("P0.20", .signal),
            ("P0.21", .signal), ("P0.22", .signal), ("P0.23", .signal),
            ("P0.24", .signal), ("P0.25", .signal), ("P0.26", .signal),
            ("P0.27", .signal), ("P0.28", .signal), ("P0.29", .signal),
            ("P0.30", .signal), ("P0.31", .signal),
            ("GND", .ground), ("GND2", .ground), ("GND3", .ground),
            ("GND4", .ground),
        ])),
        (["stm32f411", "stm32"], out([
            ("VDD", .power), ("VDDA", .power), ("VREF+", .power),
            ("PA0", .signal), ("PA1", .signal), ("PA2", .signal),
            ("PA3", .signal), ("PA4", .signal), ("PA5", .signal),
            ("PA6", .signal), ("PA7", .signal), ("PA8", .signal),
            ("PA9", .signal), ("PA10", .signal), ("PA11", .signal),
            ("PA12", .signal), ("PA13", .signal), ("PA14", .signal),
            ("PA15", .signal), ("PB0", .signal), ("PB1", .signal),
            ("PB3", .signal), ("PB4", .signal), ("PB5", .signal),
            ("PB6", .signal), ("PB7", .signal), ("PB8", .signal),
            ("PB9", .signal), ("PB10", .signal), ("PB11", .signal),
            ("PB12", .signal), ("PB13", .signal), ("PB14", .signal),
            ("PB15", .signal), ("PC13", .signal), ("PC14", .signal),
            ("PC15", .signal), ("NRST", .signal),
            ("GND", .ground), ("GND2", .ground), ("VSSA", .ground),
        ])),
        (["rp2040"], out([
            ("VSYS", .power), ("VBUS", .power), ("3V3_EN", .power),
            ("3V3_OUT", .power), ("VBAT", .power),
            ("GP0", .signal), ("GP1", .signal), ("GP2", .signal),
            ("GP3", .signal), ("GP4", .signal), ("GP5", .signal),
            ("GP6", .signal), ("GP7", .signal), ("GP8", .signal),
            ("GP9", .signal), ("GP10", .signal), ("GP11", .signal),
            ("GP12", .signal), ("GP13", .signal), ("GP14", .signal),
            ("GP15", .signal), ("GP16", .signal), ("GP17", .signal),
            ("GP18", .signal), ("GP19", .signal), ("GP20", .signal),
            ("GP21", .signal), ("GP22", .signal),
            ("GND", .ground), ("GND2", .ground), ("GND3", .ground),
        ])),
        (["rp2350"], out([
            ("VSYS", .power), ("VBUS", .power), ("3V3_EN", .power),
            ("3V3_OUT", .power), ("VBAT", .power),
            ("GPIO0", .signal), ("GPIO1", .signal), ("GPIO2", .signal),
            ("GPIO3", .signal), ("GPIO4", .signal), ("GPIO5", .signal),
            ("GPIO6", .signal), ("GPIO7", .signal), ("GPIO8", .signal),
            ("GPIO9", .signal), ("GPIO10", .signal), ("GPIO11", .signal),
            ("GPIO12", .signal), ("GPIO13", .signal), ("GPIO14", .signal),
            ("GPIO15", .signal), ("GPIO16", .signal), ("GPIO17", .signal),
            ("GPIO18", .signal), ("GPIO19", .signal), ("GPIO20", .signal),
            ("GPIO21", .signal), ("GPIO22", .signal),
            ("GPIO_ADC0", .signal), ("GPIO_ADC1", .signal),
            ("GND", .ground), ("GND2", .ground), ("GND3", .ground),
        ])),
        (["atmega328", "atmega", "arduino", "uno"], out([
            ("VIN", .power), ("5V", .power), ("3V3", .power),
            ("GND", .ground), ("GND2", .ground),
            ("RESET", .signal), ("AREF", .signal), ("IOREF", .signal),
            ("D0", .signal), ("D1", .signal), ("D2", .signal), ("D3", .signal),
            ("D4", .signal), ("D5", .signal), ("D6", .signal), ("D7", .signal),
            ("D8", .signal), ("D9", .signal), ("D10", .signal), ("D11", .signal),
            ("D12", .signal), ("D13", .signal),
            ("A0", .signal), ("A1", .signal), ("A2", .signal), ("A3", .signal),
            ("A4", .signal), ("A5", .signal),
        ])),

        // --- Power management ---
        (["tp4056"], out([
            ("VCC", .power), ("BAT", .power), ("OUT", .power),
            ("CE", .signal), ("PROG", .signal), ("TEMP", .signal),
            ("CHRG", .signal), ("STDBY", .signal),
            ("GND", .ground),
        ])),
        (["ams1117"], out([
            ("VIN", .power), ("VOUT", .power), ("GND", .ground),
        ])),
        (["mt3608"], out([
            ("VIN", .power), ("VOUT", .power), ("SW", .power),
            ("EN", .signal), ("GND", .ground),
        ])),
        (["xc6206"], out([
            ("VIN", .power), ("VOUT", .power), ("GND", .ground),
        ])),
        (["tp", "pmic"], out([   // generic PMIC fallback
            ("VIN", .power), ("VOUT", .power), ("GND", .ground),
        ])),

        // --- USB / serial bridges ---
        (["ch340"], out([
            ("VCC", .power), ("V3", .power),
            ("TXD", .signal), ("RXD", .signal),
            ("D+", .signal), ("D-", .signal),
            ("GND", .ground),
        ])),
        (["cp210"], out([
            ("VDD", .power), ("VBUS", .power),
            ("TXD", .signal), ("RXD", .signal),
            ("D+", .signal), ("D-", .signal),
            ("RTS", .signal), ("CTS", .signal),
            ("GND", .ground),
        ])),
        (["usb-c", "usb type-c", "type-c"], out([
            ("VBUS", .power), ("GND", .ground),
            ("CC1", .signal), ("CC2", .signal),
            ("D+", .signal), ("D-", .signal),
            ("SBU1", .signal), ("SBU2", .signal),
        ])),
        (["usb"], out([
            ("VBUS", .power), ("GND", .ground),
            ("D+", .signal), ("D-", .signal),
        ])),

        // --- Memory / storage ---
        (["w25q", "flash", "eeprom", "24c", "25q"], out([
            ("VCC", .power), ("GND", .ground),
            ("CS", .signal), ("CLK", .signal),
            ("DI", .signal), ("DO", .signal),
            ("MOSI", .signal), ("MISO", .signal),
            ("SCK", .signal), ("WP", .signal), ("HOLD", .signal),
            ("SDA", .signal), ("SCL", .signal),
        ])),

        // --- Sensors ---
        (["bme280", "bmp280", "bme680"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal),
            ("CSB", .signal), ("SDO", .signal),
        ])),
        // --- More sensor families (must precede generic "imu"/"sensor") ---
        (["dht22", "am2302", "dht11", "dht21"], out([
            ("VCC", .power), ("DATA", .signal), ("GND", .ground),
        ])),
        (["ds18b20", "ds18s20", "onewire"], out([
            ("VCC", .power), ("DATA", .signal), ("GND", .ground),
        ])),
        (["hc-sr04", "hcsr04", "ultrasonic"], out([
            ("VCC", .power), ("TRIG", .signal), ("ECHO", .signal), ("GND", .ground),
        ])),
        (["rcwl-0516", "rcwl0516", "microwave radar"], out([
            ("VCC", .power), ("Trig", .signal), ("Echo", .signal), ("GND", .ground),
        ])),
        (["neo-6m", "neo6m", "ublox", "gnss", "gps module"], out([
            ("VCC", .power), ("GND", .ground),
            ("TX", .signal), ("RX", .signal), ("PPK", .signal),
        ])),
        (["mpu9250", "bno055", "bno085", "lsm6dsv"], out([
            ("VCC", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("INT", .signal),
        ])),
        (["max30102", "max30100", "heart rate"], out([
            ("VIN", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("INT", .signal),
        ])),
        (["apds-9960", "apds9960", "gesture", "proximity sensor"], out([
            ("VIN", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("INT", .signal),
        ])),
        (["mcp73831", "mcp73832"], out([
            ("VIN", .power), ("STAT", .signal), ("GND", .ground),
            ("BAT", .power), ("PROG", .signal),
        ])),
        (["ip5306", "power bank", "powerbank soc"], out([
            ("BAT", .power), ("VOUT", .power), ("5V", .power),
            ("KEY1", .signal), ("KEY2", .signal), ("GND", .ground),
        ])),
        (["pca9685", "servo driver"], out([
            ("VCC", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("OE", .signal),
        ])),
        (["w5500", "ethernet", "enc28j60"], out([
            ("VCC", .power), ("GND", .ground),
            ("MOSI", .signal), ("MISO", .signal), ("SCK", .signal),
            ("SCS", .signal), ("INT", .signal), ("RST", .signal),
        ])),
        // Specific sensor parts must precede the generic "sensor"/"vl53"
        // fallbacks below.
        (["vl53l1x", "vl53l4cd", "lidar"], out([
            ("VIN", .power), ("GND", .ground),
            ("SCL", .signal), ("SDA", .signal),
            ("INT", .signal), ("XSHUT", .signal),
        ])),
        (["tcs34725", "color sensor"], out([
            ("VCC", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("INT", .signal),
        ])),
        (["ttp223", "touch sensor", "capacitive touch"], out([
            ("VCC", .power), ("GND", .ground), ("SIG", .signal),
            ("A", .signal), ("B", .signal),
        ])),
        (["mpu-6050", "mpu6050", "imu"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal),
            ("XDA", .signal), ("AD0", .signal), ("INT", .signal),
        ])),
        (["vl53", "tof", "distance"], out([
            ("VCC", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal),
            ("XSHUT", .signal), ("GPIO1", .signal),
        ])),
        (["ds3231", "rtc", "ds1307"], out([
            ("VCC", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal),
            ("SQW", .signal),
        ])),
        (["max17048", "fuel gauge", "max1704"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("ALERT", .signal),
        ])),
        (["hall", "ky-003", "ah3144"], out([
            ("VCC", .power), ("GND", .ground), ("OUT", .signal),
        ])),
        (["sensor"], out([   // generic sensor fallback
            ("VCC", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("OUT", .signal),
        ])),

        // --- Radio / wireless ---
        (["sx1262", "sx1276", "rfm95", "lora"], out([
            ("VCC", .power), ("GND", .ground),
            ("NSS", .signal), ("RESET", .signal), ("BUSY", .signal),
            ("DIO0", .signal), ("DIO1", .signal), ("DIO2", .signal),
            ("SCK", .signal), ("MISO", .signal), ("MOSI", .signal),
            ("RXEN", .signal), ("TXEN", .signal),
            ("RFIO", .signal), ("RFO", .signal),
        ])),
        // --- Displays ---
        (["ssd1351", "ssd1306", "sh1106", "oled"], out([
            ("VCC", .power), ("GND", .ground),
            ("SCL", .signal), ("SDA", .signal),
            ("DC", .signal), ("RES", .signal), ("RST", .signal),
            ("CS", .signal), ("LED", .signal),
        ])),
        (["st7735", "ili9341", "ili9488", "tft", "lcd"], out([
            ("VCC", .power), ("GND", .ground),
            ("SCL", .signal), ("SDA", .signal), ("MOSI", .signal),
            ("DC", .signal), ("RES", .signal), ("RST", .signal),
            ("CS", .signal), ("LED", .signal),
            ("IM0", .signal), ("IM1", .signal), ("IM2", .signal), ("IM3", .signal),
        ])),
        (["display"], out([   // generic display fallback
            ("VCC", .power), ("GND", .ground),
            ("SCL", .signal), ("SDA", .signal), ("RES", .signal),
        ])),

        // --- Audio ---
        (["max98357", "max9835"], out([
            ("VIN", .power), ("GND", .ground),
            ("BCLK", .signal), ("LRCLK", .signal), ("DIN", .signal),
            ("SD_MODE", .signal), ("GAIN", .signal),
        ])),
        (["pam8403", "pam8406", "audio amp", "amplifier"], out([
            ("VCC", .power), ("GND", .ground),
            ("INL", .signal), ("INR", .signal),
            ("OUTL+", .signal), ("OUTL-", .signal),
            ("OUTR+", .signal), ("OUTR-", .signal),
        ])),

        // --- LEDs / discretes ---
        (["ws2812", "neopixel", "ws2811"], out([
            ("VDD", .power), ("GND", .ground),
            ("DIN", .signal), ("DOUT", .signal), ("DATA", .signal),
        ])),
        (["led", "diode"], out([
            ("A", .signal), ("K", .signal), ("1", .signal), ("2", .signal),
        ])),

        // --- Connectors / electromechanical ---
        (["battery", "lipo", "18650", "li-ion"], out([
            ("VBAT", .power), ("B+", .power), ("POS", .power),
            ("GND", .ground), ("B-", .ground), ("NEG", .ground),
        ])),
        (["speaker", "spk", "buzzer"], out([
            ("SPK+", .signal), ("SPK-", .signal), ("1", .signal), ("2", .signal),
        ])),
        (["button", "switch", "tactile", "sw"], out([
            ("1", .signal), ("2", .signal), ("A", .signal), ("B", .signal),
        ])),
        (["connector", "header", "jack", "terminal", "pin header"], out([
            ("1", .signal), ("2", .signal), ("3", .signal), ("4", .signal),
            ("5", .signal), ("6", .signal), ("GND", .ground),
            ("VCC", .power), ("VBUS", .power),
        ])),
        (["camera", "ov2640", "ov5640", "ov7670"], out([
            ("VCC", .power), ("GND", .ground),
            ("SCL", .signal), ("SDA", .signal),
            ("VSYNC", .signal), ("HREF", .signal), ("PCLK", .signal),
            ("XCLK", .signal), ("D0", .signal), ("D1", .signal),
            ("D2", .signal), ("D3", .signal), ("D4", .signal),
            ("D5", .signal), ("D6", .signal), ("D7", .signal),
            ("PWDN", .signal), ("RESET", .signal),
        ])),

        // --- Connectivity / wireless ---
        (["esp8266", "esp-12", "nodemcu"], out([
            ("3V3", .power), ("GND", .ground), ("EN", .signal),
            ("GPIO0", .signal), ("GPIO1", .signal), ("GPIO2", .signal),
            ("GPIO3", .signal), ("GPIO4", .signal), ("GPIO5", .signal),
            ("GPIO12", .signal), ("GPIO13", .signal), ("GPIO14", .signal),
            ("GPIO15", .signal), ("TX", .signal), ("RX", .signal),
        ])),
        (["nrf24l01", "nrf24", "si24r1"], out([
            ("VCC", .power), ("GND", .ground),
            ("CE", .signal), ("CSN", .signal),
            ("SCK", .signal), ("MOSI", .signal), ("MISO", .signal),
            ("IRQ", .signal),
        ])),
        (["hc-05", "hc05", "hc-06", "hc06", "bluetooth module", "ble module"], out([
            ("VCC", .power), ("GND", .ground),
            ("TXD", .signal), ("RXD", .signal), ("STATE", .signal),
        ])),
        (["sim800", "sim7600", "sim808", "gsm module", "4g module", "lte module"], out([
            ("VCC", .power), ("GND", .ground),
            ("TXD", .signal), ("RXD", .signal), ("RST", .signal),
        ])),

        // --- IO expanders / drivers / actuators ---
        (["mcp23017", "mcp23x17"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("INT", .signal),
            ("RESET", .signal), ("ADDR", .signal),
        ])),
        (["pcf8574", "pcf8575"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("INT", .signal),
            ("ADDR", .signal),
        ])),
        (["uln2003", "darlington"], out([
            ("COM", .power), ("GND", .ground),
            ("IN1", .signal), ("IN2", .signal), ("IN3", .signal),
            ("IN4", .signal), ("IN5", .signal), ("IN6", .signal),
            ("IN7", .signal), ("IN8", .signal),
        ])),
        (["a4988", "drv8825", "tmc2209", "stepper driver"], out([
            ("VMOT", .power), ("VDD", .power), ("GND", .ground),
            ("STEP", .signal), ("DIR", .signal),
            ("MS1", .signal), ("MS2", .signal), ("MS3", .signal),
            ("ENABLE", .signal), ("RESET", .signal), ("SLEEP", .signal),
        ])),
        (["drv8833", "tb6612", "motor driver"], out([
            ("VM", .power), ("VCC", .power), ("GND", .ground),
            ("AIN1", .signal), ("AIN2", .signal),
            ("BIN1", .signal), ("BIN2", .signal),
            ("STBY", .signal), ("AO1", .signal), ("AO2", .signal),
        ])),
        (["sg90", "servo", "mg90s"], out([
            ("VCC", .power), ("GND", .ground), ("SIG", .signal),
        ])),

        // --- Audio / sensing add-ons ---
        (["inmp441", "mems microphone", "mic module"], out([
            ("VDD", .power), ("GND", .ground),
            ("SCK", .signal), ("WS", .signal), ("SD", .signal),
        ])),
        (["max7219", "dot matrix"], out([
            ("VCC", .power), ("GND", .ground),
            ("DIN", .signal), ("CLK", .signal), ("LOAD", .signal),
        ])),
        (["ads1115"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal), ("ADDR", .signal),
            ("ALERT", .signal),
        ])),
        (["sht30", "sht31", "sht4x"], out([
            ("VDD", .power), ("GND", .ground),
            ("SDA", .signal), ("SCL", .signal),
        ])),
        (["mcp3008", "mcp3208", "adc spi"], out([
            ("VDD", .power), ("DGND", .ground), ("AGND", .ground),
            ("CLK", .signal), ("DIN", .signal), ("DOUT", .signal),
            ("CS", .signal),
        ])),
        (["as5600", "magnetic encoder"], out([
            ("VCC", .power), ("GND", .ground),
            ("SCL", .signal), ("SDA", .signal),
            ("IN", .signal), ("OUT", .signal),
        ])),
        // SD-mode SPI pinout (SCK/MOSI/MISO/CS naming).
        (["sd card", "microsd", "micro sd", "sdio", "tf card"], out([
            ("VDD", .power), ("GND", .ground),
            ("SCK", .signal), ("MOSI", .signal), ("MISO", .signal),
            ("CS", .signal),
        ])),
        (["mcp2551", "tja1050", "tja1042", "tja1051", "sn65hvd", "can transceiver"], out([
            ("VCC", .power), ("GND", .ground),
            ("TXD", .signal), ("RXD", .signal), ("VREF", .signal),
            ("CANH", .signal), ("CANL", .signal),
        ])),

        // --- Power / interface ---
        (["lm2596", "mp1584", "xl4015", "xl4005", "buck", "step-down"], out([
            ("VIN", .power), ("GND", .ground),
            ("EN", .signal), ("FB", .signal),
        ])),
        // NOTE: no bare "ldo" key — it substring-matches "pulldown".
        (["ap2112", "me6211", "sy8088", "rt9193", "low dropout"], out([
            ("VIN", .power), ("VOUT", .power), ("GND", .ground),
            ("EN", .signal), ("BP", .signal),
        ])),
        (["ft232", "ch340", "cp210", "usb-serial", "usb serial"], out([
            ("VCC", .power), ("GND", .ground),
            ("TXD", .signal), ("RXD", .signal),
            ("DTR", .signal), ("RTS", .signal), ("CTS", .signal),
        ])),
        (["relay", "srd-05", "songle"], out([
            ("VCC", .power), ("GND", .ground), ("IN", .signal),
            ("COM", .signal), ("NO", .signal), ("NC", .signal),
        ])),

        // --- Passives (last: generic names) ---
        (["resistor", "res", "capacitor", "cap", "inductor", "ind", "0603",
          "0805", "0402", "1206", "passive", "pull-up", "pull-up resistor",
          "decoupling"], out([
            ("1", .signal), ("2", .signal),
        ])),
    ]

    /// Looks up the pinout for a component by display name first, then by
    /// resolved MPN. Returns nil when the part family is unknown — callers
    /// treat that as "unverified", not "wrong".
    static func pinout(forName name: String, mpn: String? = nil) -> PartPinout? {
        var candidates = [name.lowercased()]
        if let m = mpn?.lowercased(), !m.isEmpty { candidates.append(m) }
        for key in table {
            for cand in candidates {
                if key.keys.contains(where: { cand.contains($0) }) {
                    return PartPinout(pins: key.pins)
                }
            }
        }
        return nil
    }

    /// Convenience: pin class for `pinName` on a part identified by name/MPN.
    static func pinClass(_ pinName: String, partName: String,
                         mpn: String? = nil) -> PinClass? {
        pinout(forName: partName, mpn: mpn)?.pin(named: pinName)?.cls
    }
}
