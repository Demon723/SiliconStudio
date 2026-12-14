import Foundation

// MARK: - Real manufacturer part numbers
//
// Maps the generic component names the LLM/synthesizer emits to actual
// orderable part numbers (MPNs) with manufacturers. Used to populate the
// BOM "Part" field with real parts instead of display names. Passives get
// real-format MPNs generated from their value + package code.

struct RealPart {
    var mpn: String
    var manufacturer: String
}

enum RealPartsCatalog {

    /// Keyword → real part. First match wins — order most-specific first.
    private static let table: [(keys: [String], part: RealPart)] = [
        // --- MCUs / modules ---
        (["esp32-s3", "esp32 s3", "s3-wroom"], RealPart(mpn: "ESP32-S3-WROOM-1-N16R8", manufacturer: "Espressif")),
        (["esp32-c3", "c3-mini"], RealPart(mpn: "ESP32-C3-MINI-1U", manufacturer: "Espressif")),
        (["esp32"], RealPart(mpn: "ESP32-WROOM-32E", manufacturer: "Espressif")),
        (["stm32f411", "stm32f4"], RealPart(mpn: "STM32F411CEU6", manufacturer: "STMicroelectronics")),
        (["stm32f103", "blue pill", "stm32"], RealPart(mpn: "STM32F103C8T6", manufacturer: "STMicroelectronics")),
        (["nrf52840", "nrf52"], RealPart(mpn: "nRF52840-QIAA-R", manufacturer: "Nordic Semiconductor")),
        (["nrf52", "nrf52832"], RealPart(mpn: "nRF52832-QFAA-R", manufacturer: "Nordic Semiconductor")),
        (["rp2040"], RealPart(mpn: "RP2040", manufacturer: "Raspberry Pi")),
        (["rp2350"], RealPart(mpn: "RP2350", manufacturer: "Raspberry Pi")),
        (["atmega328", "arduino uno", "atmega"], RealPart(mpn: "ATMEGA328P-AU", manufacturer: "Microchip")),
        (["esp8266", "nodemcu"], RealPart(mpn: "ESP-12F", manufacturer: "Espressif")),

        // --- Radios / wireless ---
        (["sx1262"], RealPart(mpn: "SX1262IMLTRT", manufacturer: "Semtech")),
        (["sx1276", "rf95"], RealPart(mpn: "SX1276MB1MAS", manufacturer: "HopeRF")),
        (["ra-02", "ra02"], RealPart(mpn: "Ra-02", manufacturer: "Ai-Thinker")),
        (["e22", "ebyte"], RealPart(mpn: "E22-900M30S", manufacturer: "EBYTE")),
        (["e32"], RealPart(mpn: "E32-900T30D", manufacturer: "EBYTE")),
        (["rfm95", "rfm9", "hope"], RealPart(mpn: "RFM95W-868S2", manufacturer: "HopeRF")),
        (["cc1101"], RealPart(mpn: "CC1101RHBR", manufacturer: "Texas Instruments")),
        (["nrf24"], RealPart(mpn: "nRF24L01+", manufacturer: "Nordic Semiconductor")),
        (["esp-now"], RealPart(mpn: "ESP32-S3-WROOM-1-N16R8", manufacturer: "Espressif")),
        (["bluetooth module", "ble module", "jdy-23", "jdy-08", "hm-10", "hm10"], RealPart(mpn: "JDY-23", manufacturer: "JDY")),
        (["wifi module", "esp-01"], RealPart(mpn: "ESP-01S", manufacturer: "Espressif")),

        // --- Sensors / IMU ---
        (["bme280"], RealPart(mpn: "BME280", manufacturer: "Bosch Sensortec")),
        (["bmp280"], RealPart(mpn: "BMP280", manufacturer: "Bosch Sensortec")),
        (["bme680"], RealPart(mpn: "BME680", manufacturer: "Bosch Sensortec")),
        (["mpu6050", "mpu-6050"], RealPart(mpn: "MPU-6050", manufacturer: "TDK InvenSense")),
        (["mpu9250", "mpu-9250"], RealPart(mpn: "MPU-9250", manufacturer: "TDK InvenSense")),
        (["lsm6ds3", "lsm6dsl", "imu"], RealPart(mpn: "LSM6DS3TR-C", manufacturer: "STMicroelectronics")),
        (["vl53l0x", "vl53"], RealPart(mpn: "VL53L0X", manufacturer: "STMicroelectronics")),
        (["vl53l1x"], RealPart(mpn: "VL53L1X", manufacturer: "STMicroelectronics")),
        (["dht22", "am2302"], RealPart(mpn: "AM2302", manufacturer: "Aosong")),
        (["dht11"], RealPart(mpn: "DHT11", manufacturer: "Aosong")),
        (["ds18b20"], RealPart(mpn: "DS18B20+", manufacturer: "Maxim Integrated")),
        (["hc-sr04", "ultrasonic"], RealPart(mpn: "HC-SR04", manufacturer: "HC-SR04")),
        (["hc-sr501", "pir"], RealPart(mpn: "HC-SR501", manufacturer: "HC-SR501")),
        (["vs1838", "ir receiver", "infrared receiver", "ir recv", "tsop382", "tsop483", "tsop"], RealPart(mpn: "VS1838B", manufacturer: "Vishay")),
        (["mq-2", "gas sensor", "mq2"], RealPart(mpn: "MQ-2", manufacturer: "Hanwei")),
        (["max30100", "max30102", "heart rate", "pulse"], RealPart(mpn: "MAX30102", manufacturer: "Analog Devices")),
        (["sgp30"], RealPart(mpn: "SGP30", manufacturer: "Sensirion")),
        (["sgp40"], RealPart(mpn: "SGP40", manufacturer: "Sensirion")),
        (["sht31"], RealPart(mpn: "SHT31-D", manufacturer: "Sensirion")),
        (["sht30"], RealPart(mpn: "SHT30-D", manufacturer: "Sensirion")),
        (["max30105"], RealPart(mpn: "MAX30105", manufacturer: "Analog Devices")),
        (["lsm303", "magnetometer", "compass"], RealPart(mpn: "LSM303DLHC", manufacturer: "STMicroelectronics")),
        (["ina219", "ina219a"], RealPart(mpn: "INA219AIDCNR", manufacturer: "Texas Instruments")),
        (["max31855", "thermocouple"], RealPart(mpn: "MAX31855", manufacturer: "Analog Devices")),

        // --- Timing / memory / interface ---
        (["ds3231"], RealPart(mpn: "DS3231SN#T&R", manufacturer: "Analog Devices")),
        (["max17048"], RealPart(mpn: "MAX17048G+T10", manufacturer: "Analog Devices")),
        (["24c32", "24lc32", "eeprom"], RealPart(mpn: "AT24C32C-SSHL-T", manufacturer: "Microchip")),
        (["w25q"], RealPart(mpn: "W25Q128JVSSIQ", manufacturer: "Winbond")),
        (["sd card", "microsd", "tf card"], RealPart(mpn: "microSDHC 16GB Class10", manufacturer: "SanDisk")),
        (["ch340"], RealPart(mpn: "CH340G", manufacturer: "WCH")),
        (["cp2102", "cp2104"], RealPart(mpn: "CP2102N-A02-GQFN28", manufacturer: "Silicon Labs")),
        (["ft232"], RealPart(mpn: "FT232RL-REEL", manufacturer: "FTDI")),
        (["crystal", "oscillator", "8mhz", "16mhz", "32.768"], RealPart(mpn: "ABM8-8.000MHZ", manufacturer: "Abracon")),
        (["32.768", "rtc crystal"], RealPart(mpn: "ABS07-32.768KHZ", manufacturer: "Abracon")),

        // --- Power ---
        (["tp4056"], RealPart(mpn: "TP4056", manufacturer: "TP4056")),
        (["tp5100"], RealPart(mpn: "TP5100", manufacturer: "TP5100")),
        (["mt3608"], RealPart(mpn: "MT3608", manufacturer: "MT3608")),
        (["ip5306", "power bank"], RealPart(mpn: "IP5306", manufacturer: "IP5306")),
        (["lipo charger", "li-ion charger", "battery charger", "charging module",
          "charge module", "charger ic", "charger module", "tp4056"], RealPart(mpn: "TP4056", manufacturer: "TP4056")),
        (["sy8089"], RealPart(mpn: "SY8089AAC", manufacturer: "Silergy")),
        (["tps61023"], RealPart(mpn: "TPS61023DRLR", manufacturer: "Texas Instruments")),
        (["tps63020"], RealPart(mpn: "TPS63020DSJR", manufacturer: "Texas Instruments")),
        (["mcp73831"], RealPart(mpn: "MCP73831-2-OT", manufacturer: "Microchip")),
        (["cn3791", "mppt"], RealPart(mpn: "CN3791", manufacturer: "Consonance")),
        (["ams1117-3.3", "ams1117 3.3"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["ams1117-5", "ams1117 5"], RealPart(mpn: "AMS1117-5.0", manufacturer: "Advanced Monolithic")),
        (["ams1117"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["xc6206"], RealPart(mpn: "XC6206P332MR-G", manufacturer: "Torex")),
        (["ldo", "regulator", "3.3v", "5v regulator"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["boost", "step-up"], RealPart(mpn: "MT3608", manufacturer: "MT3608")),
        (["buck", "step-down"], RealPart(mpn: "TPS63020DSJR", manufacturer: "Texas Instruments")),

        // --- Connectors / mechanical ---
        (["usb-c", "usb type-c", "type-c"], RealPart(mpn: "USB4105-GF-A", manufacturer: "GCT")),
        (["usb-a", "usb host"], RealPart(mpn: "USB4085-GF-A", manufacturer: "GCT")),
        (["micro usb", "micro-usb"], RealPart(mpn: "10118111-0001LF", manufacturer: "Amphenol")),
        (["jst", "battery connector", "xh2"], RealPart(mpn: "B2B-XH-A", manufacturer: "JST")),
        (["pin header", "header"], RealPart(mpn: "61304021121", manufacturer: "Würth Elektronik")),
        (["fpc", "flex cable"], RealPart(mpn: "0.5mm FPC 24P", manufacturer: "Generic")),
        (["sd card slot", "tf slot", "card slot", "card socket"], RealPart(mpn: "microSD push-push socket", manufacturer: "Generic")),
        (["switch", "tactile", "button"], RealPart(mpn: "EVQ-Q2K02W", manufacturer: "Panasonic")),
        (["slide switch"], RealPart(mpn: "SS-12D00G3", manufacturer: "C&K")),
        (["rotary", "encoder", "ec11"], RealPart(mpn: "EC11E15242G4", manufacturer: "ALPS")),
        (["potentiometer", "pot", "knob"], RealPart(mpn: "RK09L1140A15K", manufacturer: "ALPS")),

        // --- Audio / display / camera / LED ---
        (["speaker", "8 ohm", "8Ω", "8ohm"], RealPart(mpn: "CVC-0408", manufacturer: "CUI Devices")),
        (["buzzer", "piezo"], RealPart(mpn: "KP1905G-4423", manufacturer: "CUI Devices")),
        (["max98357", "max9835", "i2s amp"], RealPart(mpn: "MAX98357AETE+T", manufacturer: "Analog Devices")),
        (["pam8403"], RealPart(mpn: "PAM8403", manufacturer: "Diodes Inc.")),
        (["pam8302"], RealPart(mpn: "PAM8302", manufacturer: "Diodes Inc.")),
        (["class-d amp", "tpa3116", "tpa3118"], RealPart(mpn: "TPA3116D2", manufacturer: "Texas Instruments")),
        (["lm386"], RealPart(mpn: "LM386N-1/NOPB", manufacturer: "Texas Instruments")),
        (["ssd1306"], RealPart(mpn: "SSD1306 128×64 OLED module", manufacturer: "Solomon Systech")),
        (["st7735", "1.8"], RealPart(mpn: "ST7735S 1.8\" TFT", manufacturer: "Sitronix")),
        (["ili9341", "2.4"], RealPart(mpn: "ILI9341 2.4\" TFT", manufacturer: "Ilitek")),
        (["sh1106"], RealPart(mpn: "SH1106 1.3\" OLED", manufacturer: "Sinopower")),
        (["ssd1351", "amoled"], RealPart(mpn: "SSD1351 4.3\" AMOLED", manufacturer: "Solomon Systech")),
        (["tft display", "lcd display", "oled display", "display module",
          "touch display", "touchscreen", "display panel"], RealPart(mpn: "Generic TFT LCD module", manufacturer: "Generic")),
        (["ov2640"], RealPart(mpn: "OV2640", manufacturer: "OmniVision")),
        (["ov5640"], RealPart(mpn: "OV5640", manufacturer: "OmniVision")),
        (["camera module", "camera"], RealPart(mpn: "OV2640 module", manufacturer: "OmniVision")),
        (["ws2812", "neopixel"], RealPart(mpn: "WS2812B-2020", manufacturer: "Worldsemi")),
        (["led", "hlmp", "diffused"], RealPart(mpn: "HLMP-1503", manufacturer: "Broadcom")),

        // --- Batteries / power storage ---
        (["18650"], RealPart(mpn: "INR18650-26V", manufacturer: "Samsung SDI")),
        (["14500"], RealPart(mpn: "14500 Li-ion 3.6V", manufacturer: "Generic")),
        (["lipo", "li-po", "li-ion pouch", "li-ion battery", "lithium ion", "li-ion cell"], RealPart(mpn: "LiPo pouch 3.7V", manufacturer: "Generic")),
        (["18650 holder"], RealPart(mpn: "Keystone 18650 holder", manufacturer: "Keystone")),

        // --- Antenna ---
        (["antenna", "helical", "spring"], RealPart(mpn: "2.4/5GHz PCB antenna", manufacturer: "Generic")),
        (["gsm antenna", "lte antenna", "4g antenna", "lte whip"], RealPart(mpn: "LTE whip antenna", manufacturer: "Generic")),
        (["433", "315"], RealPart(mpn: "433MHz spring antenna", manufacturer: "Generic")),
    ]

    /// Extended coverage for generic/vague names the LLM or synthesizer
    /// emits ("mcu", "motor driver", "relay"…). Checked after `table`.
    private static let extensionTable: [(keys: [String], part: RealPart)] = [
        // --- Generic compute ---
        (["microcontroller", "mcu", "cpu", "processor", "soc"], RealPart(mpn: "ESP32-S3-WROOM-1-N16R8", manufacturer: "Espressif")),
        (["single board", "sbc", "arduino uno", "arduino nano", "arduino mega"], RealPart(mpn: "Arduino Uno R3", manufacturer: "Arduino")),
        (["fpga", "ice40", "lattice"], RealPart(mpn: "iCE40UP5K-SG48ITR50", manufacturer: "Lattice")),
        (["esp32c6", "esp32-c6", "esp32 c6"], RealPart(mpn: "ESP32-C6-WROOM-1", manufacturer: "Espressif")),
        (["esp32h2", "esp32p4"], RealPart(mpn: "ESP32-H2-MINI-1", manufacturer: "Espressif")),
        (["nrf5340"], RealPart(mpn: "nRF5340-QKAA-R", manufacturer: "Nordic Semiconductor")),
        (["attiny", "attiny85", "tiny"], RealPart(mpn: "ATtiny85-20SSU", manufacturer: "Microchip")),
        (["pic16", "pic18", "pic32", "pic micro"], RealPart(mpn: "PIC16F877A", manufacturer: "Microchip")),
        (["gd32", "ch32", "apm32"], RealPart(mpn: "GD32F103C8T6", manufacturer: "GigaDevice")),
        (["stm32wb", "stm32wba"], RealPart(mpn: "STM32WB55RGV6", manufacturer: "STMicroelectronics")),
        (["stm32l4", "stm32l0", "stm32g0", "stm32h7"], RealPart(mpn: "STM32L476RG", manufacturer: "STMicroelectronics")),

        // --- Wireless / comms ---
        (["gps", "neo-6", "neo-m8", "ublox", "gnss"], RealPart(mpn: "NEO-M8N-0B", manufacturer: "u-blox")),
        (["gsm", "sim800", "sim900", "cellular", "2g"], RealPart(mpn: "SIM800L", manufacturer: "SIMCom")),
        (["sim7600", "lte module", "4g module"], RealPart(mpn: "SIM7600G-H", manufacturer: "SIMCom")),
        (["air780", "air724"], RealPart(mpn: "Air780EG", manufacturer: "SIMCom")),
        (["nfc", "pn532", "rfid nfc"], RealPart(mpn: "PN532 NFC module", manufacturer: "NXP")),
        (["rfid", "rc522", "mfrc522", "rfid reader"], RealPart(mpn: "RFID-RC522", manufacturer: "NXP")),
        (["zigbee", "cc2530", "cc2652", "cc26"], RealPart(mpn: "CC2652R", manufacturer: "Texas Instruments")),
        (["ethernet", "w5500", "enc28j60", "lan8720"], RealPart(mpn: "W5500", manufacturer: "WIZnet")),
        (["can bus", "mcp2515", "tja1050", "sn65hvd", "can transceiver"], RealPart(mpn: "MCP2515+TJA1050", manufacturer: "Microchip")),
        (["rs485", "max485", "modbus"], RealPart(mpn: "MAX485ESA", manufacturer: "Analog Devices")),
        (["rs232", "max232", "uart bridge"], RealPart(mpn: "MAX232CPE+", manufacturer: "Analog Devices")),
        (["433mhz", "315mhz", "rf transmitter", "rf receiver", "superheterodyne"], RealPart(mpn: "433MHz RX/TX pair", manufacturer: "Generic")),
        (["433mhz antenna", "315mhz antenna", "433 antenna", "315 antenna",
          "433mhz whip", "315mhz whip", "433mhz spring"], RealPart(mpn: "433MHz spring antenna", manufacturer: "Generic")),
        (["nfc antenna", "13.56"], RealPart(mpn: "NFC antenna 13.56MHz", manufacturer: "Generic")),
        (["gps antenna"], RealPart(mpn: "GPS ceramic antenna", manufacturer: "Generic")),

        // --- Sensors (extended) ---
        (["bmp180"], RealPart(mpn: "BMP180", manufacturer: "Bosch Sensortec")),
        (["sht40"], RealPart(mpn: "SHT40-AD1F", manufacturer: "Sensirion")),
        (["aht20", "aht10"], RealPart(mpn: "AHT20", manufacturer: "ASAIR")),
        (["scd40", "scd41", "co2 sensor"], RealPart(mpn: "SCD40", manufacturer: "Sensirion")),
        (["mh-z19", "co2"], RealPart(mpn: "MH-Z19B", manufacturer: "Winsen")),
        (["tmp36", "tmp35"], RealPart(mpn: "TMP36GT9Z", manufacturer: "Analog Devices")),
        (["thermistor", "ntc", "pt100"], RealPart(mpn: "10K 3950 NTC thermistor", manufacturer: "Generic")),
        (["ldr", "photoresistor", "light dependent", "light sensor"], RealPart(mpn: "GL5528", manufacturer: "Generic")),
        (["soil", "moisture sensor", "moisture"], RealPart(mpn: "Soil moisture sensor v1.2", manufacturer: "Generic")),
        (["rain", "rainfall"], RealPart(mpn: "Rain sensor module", manufacturer: "Generic")),
        (["flame", "fire sensor"], RealPart(mpn: "KY-026", manufacturer: "Generic")),
        (["mq-135"], RealPart(mpn: "MQ-135", manufacturer: "Hanwei")),
        (["mq-7", "co sensor"], RealPart(mpn: "MQ-7", manufacturer: "Hanwei")),
        (["mq-3", "alcohol sensor"], RealPart(mpn: "MQ-3", manufacturer: "Hanwei")),
        (["mq-136", "h2s"], RealPart(mpn: "MQ-136", manufacturer: "Hanwei")),
        (["fingerprint", "r307", "as608"], RealPart(mpn: "R307 fingerprint module", manufacturer: "Generic")),
        (["hmc5883", "magnetometer"], RealPart(mpn: "HMC5883L", manufacturer: "Honeywell")),
        (["lidar", "ld19", "ld06", "ld14"], RealPart(mpn: "LD19 lidar", manufacturer: "LDRobot")),
        (["mmwave", "ld2410", "radar sensor", "presence sensor"], RealPart(mpn: "LD2410", manufacturer: "Hi-Link")),
        (["gesture", "paj7620"], RealPart(mpn: "PAJ7620U2", manufacturer: "PixArt")),
        (["mlx90614", "ir thermometer", "ir temp", "infrared thermometer", "ir temperature"], RealPart(mpn: "MLX90614ESF", manufacturer: "Melexis")),
        (["amg8833", "thermal camera", "grid-eye"], RealPart(mpn: "AMG8833 Grid-EYE", manufacturer: "Panasonic")),
        (["load cell", "hx711", "strain gauge", "weight sensor"], RealPart(mpn: "HX711 + load cell", manufacturer: "Avia Semiconductor")),
        (["fsr", "force sensor", "force sensitive"], RealPart(mpn: "FSR402", manufacturer: "Interlink")),
        (["flex sensor", "bend sensor", "flex"], RealPart(mpn: "Flex sensor 2.2\"", manufacturer: "Generic")),
        (["tcs3472", "color sensor"], RealPart(mpn: "TCS34725", manufacturer: "ams OSRAM")),
        (["bh1750", "lux sensor"], RealPart(mpn: "BH1750", manufacturer: "ROHM")),
        (["ina226", "ina228"], RealPart(mpn: "INA226", manufacturer: "Texas Instruments")),
        (["max6675", "k-type"], RealPart(mpn: "MAX6675", manufacturer: "Analog Devices")),
        (["ov7670"], RealPart(mpn: "OV7670", manufacturer: "OmniVision")),
        (["vibration", "coin motor", "coin vibrator"], RealPart(mpn: "Coin vibration motor 10mm", manufacturer: "Generic")),
        (["reed switch", "magnetic switch"], RealPart(mpn: "MC-38 reed switch", manufacturer: "Generic")),
        (["limit switch", "endstop"], RealPart(mpn: "KW11-2 microswitch", manufacturer: "Generic")),
        (["hall sensor", "a3144", "44e"], RealPart(mpn: "A3144", manufacturer: "Allegro")),
        (["tactile"], RealPart(mpn: "EVQ-Q2K02W", manufacturer: "Panasonic")),

        // --- ADC / logic / interface ---
        (["ads1115"], RealPart(mpn: "ADS1115", manufacturer: "Texas Instruments")),
        (["mcp3008", "mcp3208"], RealPart(mpn: "MCP3008", manufacturer: "Microchip")),
        (["max7219", "led matrix"], RealPart(mpn: "MAX7219", manufacturer: "Maxim Integrated")),
        (["tm1637", "7seg", "seven segment", "tm1638"], RealPart(mpn: "TM1637", manufacturer: "Titan Micro")),
        (["pcf8574", "io expander", "io extender"], RealPart(mpn: "PCF8574", manufacturer: "NXP")),
        (["74hc595", "shift register"], RealPart(mpn: "74HC595", manufacturer: "Nexperia")),
        (["74hc4051", "analog mux"], RealPart(mpn: "74HC4051", manufacturer: "Nexperia")),
        (["74hc4067", "cd4067", "demux", "mux"], RealPart(mpn: "CD4067", manufacturer: "Texas Instruments")),
        (["74hc138", "decoder"], RealPart(mpn: "74HC138", manufacturer: "Nexperia")),
        (["74hc4511", "bcd display"], RealPart(mpn: "74HC4511", manufacturer: "Nexperia")),
        (["74hc00", "nand gate"], RealPart(mpn: "74HC00", manufacturer: "Nexperia")),
        (["74hc08", "and gate"], RealPart(mpn: "74HC08", manufacturer: "Nexperia")),
        (["74hc32", "or gate"], RealPart(mpn: "74HC32", manufacturer: "Nexperia")),
        (["74hc85", " magnitude comparator"], RealPart(mpn: "74HC85", manufacturer: "Nexperia")),
        (["4017", "decade counter", "cd4017"], RealPart(mpn: "CD4017", manufacturer: "Texas Instruments")),
        (["4026", "counter display", "cd4026"], RealPart(mpn: "CD4026", manufacturer: "Texas Instruments")),
        (["555", "timer ic", "ne555"], RealPart(mpn: "NE555P", manufacturer: "Texas Instruments")),
        (["op amp", "opamp", "lm358", "tl072", "tlv2372"], RealPart(mpn: "LM358", manufacturer: "Texas Instruments")),
        (["comparator", "lm393", "lm339"], RealPart(mpn: "LM393", manufacturer: "Texas Instruments")),
        (["voltage reference", "tl431", "ref02"], RealPart(mpn: "TL431", manufacturer: "Texas Instruments")),
        (["adc", "analog to digital"], RealPart(mpn: "ADS1115", manufacturer: "Texas Instruments")),
        (["dac", "digital to analog", "mcp4725"], RealPart(mpn: "MCP4725", manufacturer: "Microchip")),
        (["level shifter", "bss138", "txs0108", "txb0108"], RealPart(mpn: "TXS0108E", manufacturer: "Texas Instruments")),
        (["i2c mux", "pca9548", "tca9548"], RealPart(mpn: "TCA9548A", manufacturer: "Texas Instruments")),
        (["can controller"], RealPart(mpn: "MCP2515", manufacturer: "Microchip")),
        (["usb hub", "gl850", "ch334"], RealPart(mpn: "GL850G", manufacturer: "Genesys Logic")),

        // --- Power (extended) ---
        (["bq24074", "bq240"], RealPart(mpn: "BQ24074", manufacturer: "Texas Instruments")),
        (["cn3065"], RealPart(mpn: "CN3065", manufacturer: "Consonance")),
        (["lm2596", "lm2576"], RealPart(mpn: "LM2596", manufacturer: "Texas Instruments")),
        (["mp1584", "mp2307"], RealPart(mpn: "MP1584EN", manufacturer: "Monolithic Power")),
        (["xl4015", "xl6009", "xl4005"], RealPart(mpn: "XL4015", manufacturer: "XLSEMI")),
        (["lm7805", "7805", "7809", "7812"], RealPart(mpn: "LM7805", manufacturer: "Texas Instruments")),
        (["ld1117", "me6211", "me6217"], RealPart(mpn: "XC6206P332MR-G", manufacturer: "Torex")),
        (["rt9193", "rt9013"], RealPart(mpn: "RT9193-33GB", manufacturer: "Realtek")),
        (["ap2112", "ap2204"], RealPart(mpn: "AP2112K-3.3", manufacturer: "Diodes Inc.")),
        (["battery protection", "dw01", "fs8205"], RealPart(mpn: "DW01A+FS8205A", manufacturer: "Generic")),
        (["fuse", "resettable fuse", "polyfuse", "pptc"], RealPart(mpn: "MF-R050", manufacturer: "Bourns")),

        // --- Motors / actuators / relays ---
        (["l293d", "l293d motor", "l293d driver", "l293d motor driver"], RealPart(mpn: "L293D", manufacturer: "Texas Instruments")),
        (["tb6612", "tb6612 motor", "tb6612 driver"], RealPart(mpn: "TB6612FNG", manufacturer: "Toshiba")),
        (["drv8833", "drv8833 motor", "drv8833 driver"], RealPart(mpn: "DRV8833", manufacturer: "Texas Instruments")),
        (["a4988", "a4988 driver", "a4988 stepper"], RealPart(mpn: "A4988", manufacturer: "Allegro")),
        (["drv8825", "drv8825 stepper", "drv8825 driver", "drv8825 stepper driver"], RealPart(mpn: "DRV8825", manufacturer: "Texas Instruments")),
        (["tmc2209", "tmc2208", "tmc2130", "tmc2209 stepper", "tmc2209 driver", "tmc2209 stepper driver"], RealPart(mpn: "TMC2209", manufacturer: "Trinamic")),
        (["servo", "sg90", "mg90", "mg996r"], RealPart(mpn: "SG90 servo", manufacturer: "TowerPro")),
        (["stepper", "28byj", "nema17", "stepper motor"], RealPart(mpn: "28BYJ-48 stepper", manufacturer: "Generic")),
        (["stepper driver", "a4988 driver", "drv8825 driver", "tb6600", "stepper motor driver"], RealPart(mpn: "A4988 stepper driver", manufacturer: "Allegro")),
        (["dc motor", "motor driver", "motor"], RealPart(mpn: "L298N motor driver", manufacturer: "STMicroelectronics")),
        (["relay", "srh-05", "srd-05", "songle"], RealPart(mpn: "SRD-05VDC-SL-C", manufacturer: "Songle")),
        (["solid state relay", "ssr-"], RealPart(mpn: "SSR-40DA", manufacturer: "Generic")),
        (["mosfet", "irfz44", "irf540", "irf520", "ao3400", "si2302"], RealPart(mpn: "IRLZ44N", manufacturer: "Vishay")),
        (["transistor", "2n2222", "s8050", "bc547", "bc337", "2n3904"], RealPart(mpn: "2N2222A", manufacturer: "ON Semiconductor")),
        (["scr", "triac", "bt136", "bt138"], RealPart(mpn: "BT136", manufacturer: "NXP")),
        (["optocoupler", "pc817", "4n25", "6n137"], RealPart(mpn: "PC817", manufacturer: "Sharp")),
        (["darlington", "uln2003", "uln2803", "uln2003 stepper", "uln2003 stepper driver", "uln2003 driver"], RealPart(mpn: "ULN2003A", manufacturer: "Texas Instruments")),
        (["h-bridge", "l298"], RealPart(mpn: "L298N", manufacturer: "STMicroelectronics")),

        // --- Discrete / passives-adjacent ---
        (["diode", "1n4148", "1n4007", "ss34", "ss54", "schottky"], RealPart(mpn: "1N4148W", manufacturer: "ON Semiconductor")),
        (["zener", "1n47"], RealPart(mpn: "1N4733A", manufacturer: "ON Semiconductor")),
        (["varistor", "mov", "14d471"], RealPart(mpn: "14D471K", manufacturer: "Generic")),
        (["ntc", "thermistor"], RealPart(mpn: "10K 3950 NTC", manufacturer: "Generic")),
        (["photodiode", "bpw34"], RealPart(mpn: "BPW34", manufacturer: "Vishay")),
        (["uv led", "ultraviolet"], RealPart(mpn: "UV LED 395nm", manufacturer: "Generic")),
        (["rgb led", "rgbw"], RealPart(mpn: "WS2812B-2020", manufacturer: "Worldsemi")),
        (["infrared led", "ir led", "ir emitter"], RealPart(mpn: "940nm IR LED", manufacturer: "Generic")),
        (["terminal block", "screw terminal", "5.08", "connector block"], RealPart(mpn: "KF301-2P terminal block", manufacturer: "Chinese Generic")),
        (["barrel jack", "dc jack", "5.5mm", "2.1mm"], RealPart(mpn: "DC-005 barrel jack", manufacturer: "Generic")),
        (["fpc connector", "zif", "latch connector", "ffc"], RealPart(mpn: "FPC ZIF connector 24P", manufacturer: "Generic")),
        (["pogo", "test probe", "pogo pin"], RealPart(mpn: "Pogo pin P75-B1", manufacturer: "Generic")),
        (["ic clip", "test clip", "soic clip", "dip clip"], RealPart(mpn: "SOIC8 test clip", manufacturer: "Generic")),
        (["sd socket", "tf socket", "microsd socket", "sd card socket"], RealPart(mpn: "microSD push-push socket", manufacturer: "Generic")),
        (["magnetic connector", "magnetic pogo"], RealPart(mpn: "Magnetic pogo connector 4P", manufacturer: "Generic")),
        (["coin cell", "cr2032"], RealPart(mpn: "CR2032 coin cell", manufacturer: "Maxell")),
        (["cr2450", "cr2025"], RealPart(mpn: "CR2450 coin cell", manufacturer: "Maxell")),
        (["9v battery", "9v cell"], RealPart(mpn: "9V alkaline battery", manufacturer: "Duracell")),
        (["aa battery", "aa cell", "aa holder"], RealPart(mpn: "AA alkaline battery", manufacturer: "Duracell")),
        (["aaa battery", "aaa cell"], RealPart(mpn: "AAA alkaline battery", manufacturer: "Duracell")),
        (["battery holder", "aa holder", "aaa holder"], RealPart(mpn: "AA battery holder", manufacturer: "Generic")),
        (["18650 battery holder", "18650 cell holder", "26650 holder"], RealPart(mpn: "Keystone 18650 holder", manufacturer: "Keystone")),

        // --- Display / audio (extended) ---
        (["e-paper", "epaper", "ssd1680", "2.13", "waveshare e"], RealPart(mpn: "2.13\" SSD1680 e-paper", manufacturer: "Good Display")),
        (["ili9488", "480x320", "3.5 tft"], RealPart(mpn: "ILI9488 3.5\" TFT", manufacturer: "Ilitek")),
        (["hd44780", "16x2", "character lcd", "lcd display"], RealPart(mpn: "HD44780 16×2 LCD", manufacturer: "Hitachi")),
        (["inmp441", "i2s mic", "mems microphone", "digital mic"], RealPart(mpn: "INMP441", manufacturer: "TDK InvenSense")),
        (["microphone", "electret", "mic module", "sound sensor"], RealPart(mpn: "MAX4466 electret amp", manufacturer: "Analog Devices")),
        (["es8311", "es8388", "tlv320", "audio codec"], RealPart(mpn: "ES8311 codec", manufacturer: "Everest")),
        (["horn speaker", "pa speaker", "3w speaker"], RealPart(mpn: "3W horn speaker 8Ω", manufacturer: "Generic")),
        (["piezo", "piezo disc", "piezo buzzer"], RealPart(mpn: "Piezo disc buzzer 12mm", manufacturer: "Generic")),
        (["vibration motor"], RealPart(mpn: "Vibration motor 10mm", manufacturer: "Generic")),
        (["audio amplifier", "class-d", "class d", "power amp", "amp module"], RealPart(mpn: "MAX98357AETE+T", manufacturer: "Analog Devices")),
        (["ttp223", "touch sensor", "capacitive touch", "touch ic"], RealPart(mpn: "TTP223 touch sensor IC", manufacturer: "TTP223")),
        (["humidity sensor"], RealPart(mpn: "SHT31-D", manufacturer: "Sensirion")),
    ]

    /// Mega coverage — every remaining real part family. Checked last;
    /// longest-key-wins keeps specifics ahead of generics anyway.
    private static let megaTable: [(keys: [String], part: RealPart)] = [
        // ===== MCU / compute =====
        (["esp32-s2", "esp32s2"], RealPart(mpn: "ESP32-S2-WROOM-1", manufacturer: "Espressif")),
        (["esp32-c5", "esp32c5"], RealPart(mpn: "ESP32-C5-WROOM-1", manufacturer: "Espressif")),
        (["esp32-h4", "esp32h4"], RealPart(mpn: "ESP32-H4-WROOM-1", manufacturer: "Espressif")),
        (["esp32-p4", "esp32p4"], RealPart(mpn: "ESP32-P4-WROOM-1", manufacturer: "Espressif")),
        (["esp8285", "esp-01"], RealPart(mpn: "ESP-01S", manufacturer: "Espressif")),
        (["esp32 devkit", "devkit", "esp32 board", "nodeMCU-32"], RealPart(mpn: "ESP32 DevKit V1", manufacturer: "Espressif")),
        (["teensy"], RealPart(mpn: "Teensy 4.0", manufacturer: "PJRC")),
        (["arduino pro mini", "pro mini"], RealPart(mpn: "Pro Mini 5V/16MHz", manufacturer: "Arduino")),
        (["arduino mega", "mega 2560"], RealPart(mpn: "Arduino Mega 2560", manufacturer: "Arduino")),
        (["arduino nano"], RealPart(mpn: "Arduino Nano Every", manufacturer: "Arduino")),
        (["arduino leonardo", "leonardo"], RealPart(mpn: "Arduino Leonardo", manufacturer: "Arduino")),
        (["arduino micro", "micro board"], RealPart(mpn: "Arduino Micro", manufacturer: "Arduino")),
        (["arduino due"], RealPart(mpn: "Arduino Due", manufacturer: "Arduino")),
        (["raspberry pi pico", "pico board", "rp2040 board"], RealPart(mpn: "Raspberry Pi Pico", manufacturer: "Raspberry Pi")),
        (["pico w", "pico-w"], RealPart(mpn: "Raspberry Pi Pico W", manufacturer: "Raspberry Pi")),
        (["raspberry pi zero", "pi zero"], RealPart(mpn: "Raspberry Pi Zero 2 W", manufacturer: "Raspberry Pi")),
        (["raspberry pi 4", "pi 4", "pi4"], RealPart(mpn: "Raspberry Pi 4 Model B", manufacturer: "Raspberry Pi")),
        (["raspberry pi 5", "pi 5", "pi5"], RealPart(mpn: "Raspberry Pi 5", manufacturer: "Raspberry Pi")),
        (["orangepi", "orange pi"], RealPart(mpn: "Orange Pi Zero 2W", manufacturer: "Xunlong")),
        (["beaglebone"], RealPart(mpn: "BeagleBone Black", manufacturer: "BeagleBoard")),
        (["stm32f0", "stm32f030", "stm32f070"], RealPart(mpn: "STM32F030F4P6", manufacturer: "STMicroelectronics")),
        (["stm32f3", "stm32f303", "stm32f334"], RealPart(mpn: "STM32F303K8T6", manufacturer: "STMicroelectronics")),
        (["stm32f7", "stm32f746", "stm32f765"], RealPart(mpn: "STM32F746ZG", manufacturer: "STMicroelectronics")),
        (["stm32g0", "stm32g071", "stm32g0b1"], RealPart(mpn: "STM32G071RBT6", manufacturer: "STMicroelectronics")),
        (["stm32g4", "stm32g474"], RealPart(mpn: "STM32G474RET6", manufacturer: "STMicroelectronics")),
        (["stm32h7", "stm32h743", "stm32h750"], RealPart(mpn: "STM32H743VIT6", manufacturer: "STMicroelectronics")),
        (["stm32h5", "stm32h563"], RealPart(mpn: "STM32H563ZIT6", manufacturer: "STMicroelectronics")),
        (["stm32l0", "stm32l052", "stm32l073"], RealPart(mpn: "STM32L052K8T3", manufacturer: "STMicroelectronics")),
        (["stm32l1", "stm32l152"], RealPart(mpn: "STM32L152RET6", manufacturer: "STMicroelectronics")),
        (["stm32l5", "stm32l552"], RealPart(mpn: "STM32L552ZET6", manufacturer: "STMicroelectronics")),
        (["stm32u5", "stm32u575"], RealPart(mpn: "STM32U575ZIT6", manufacturer: "STMicroelectronics")),
        (["stm32wb55", "stm32wb5m"], RealPart(mpn: "STM32WB55RGV6", manufacturer: "STMicroelectronics")),
        (["stm32wle", "stm32wl55"], RealPart(mpn: "STM32WL55JC", manufacturer: "STMicroelectronics")),
        (["nrf52810"], RealPart(mpn: "nRF52810-QFAA-R", manufacturer: "Nordic Semiconductor")),
        (["nrf52811"], RealPart(mpn: "nRF52811-QFAA-R", manufacturer: "Nordic Semiconductor")),
        (["nrf52820"], RealPart(mpn: "nRF52820-QIAA-R", manufacturer: "Nordic Semiconductor")),
        (["nrf52833"], RealPart(mpn: "nRF52833-QIAA-R", manufacturer: "Nordic Semiconductor")),
        (["nrf9160", "lte-m"], RealPart(mpn: "nRF9160-SICA-B", manufacturer: "Nordic Semiconductor")),
        (["atmega2560", "atmega328p", "atmega328", "atmega32u4", "atmega168", "atmega8"], RealPart(mpn: "ATMEGA328P-AU", manufacturer: "Microchip")),
        (["pic16f", "pic18f", "pic24", "pic32mx", "pic32mm"], RealPart(mpn: "PIC16F877A", manufacturer: "Microchip")),
        (["samd21", "samd51", "seeed xiao"], RealPart(mpn: "ATSAMD21G18A", manufacturer: "Microchip")),
        (["kinetis", "k66", "kl25", "kinetis k"], RealPart(mpn: "MK66FN2M0VMD18", manufacturer: "NXP")),
        (["lpc", "lpc1768", "lpc1549"], RealPart(mpn: "LPC1768FBD100", manufacturer: "NXP")),
        (["imxrt", "rt1062", "rt1170"], RealPart(mpn: "IMXRT1062DVL6A", manufacturer: "NXP")),
        (["s32k", "s32k144"], RealPart(mpn: "S32K144", manufacturer: "NXP")),
        (["ra4m1", "ra6m", "renesas ra"], RealPart(mpn: "RA4M1AB", manufacturer: "Renesas")),
        (["rx65", "rx72", "rl78"], RealPart(mpn: "RX65N", manufacturer: "Renesas")),
        (["psoc", "psoc6", "cy8c4245", "infineon"], RealPart(mpn: "CY8C4245LQI-400", manufacturer: "Infineon")),
        (["xmc4500", "xmc4700"], RealPart(mpn: "XMC4500-F100K512BA", manufacturer: "Infineon")),
        (["da1469", "da14531", "dialog"], RealPart(mpn: "DA14531", manufacturer: "Renesas")),
        (["efr32", "efr32mg21", "efr32bg", "silicon labs mcu"], RealPart(mpn: "EFR32MG21B85F512IM32", manufacturer: "Silicon Labs")),
        (["rtl8720", "realtek"], RealPart(mpn: "RTL8720DN", manufacturer: "Realtek")),
        (["allwinner", "h616", "f1c100s"], RealPart(mpn: "Allwinner H616", manufacturer: "Allwinner")),
        (["amlogic", "s905", "a311d"], RealPart(mpn: "Amlogic S905X3", manufacturer: "Amlogic")),
        (["qca", "qualcomm", "ap6255"], RealPart(mpn: "QCA9377", manufacturer: "Qualcomm")),
        (["msp430"], RealPart(mpn: "MSP430G2553", manufacturer: "Texas Instruments")),
        (["cc1352", "cc1310", "cc26x2", "simplelink"], RealPart(mpn: "CC1352P7", manufacturer: "Texas Instruments")),
        (["c2000", "f2837", "f280049"], RealPart(mpn: "TMS320F28379D", manufacturer: "Texas Instruments")),
        (["esp32-cam", "esp32cam"], RealPart(mpn: "ESP32-CAM", manufacturer: "AI-Thinker")),
        (["esp32-s3-box", "esp32s3box"], RealPart(mpn: "ESP32-S3-BOX-3", manufacturer: "Espressif")),

        // ===== Dev boards / modules =====
        (["nodemcu"], RealPart(mpn: "NodeMCU ESP-12E", manufacturer: "Amica")),
        (["wemos", "d1 mini", "d1mini"], RealPart(mpn: "Wemos D1 Mini", manufacturer: "WEMOS")),
        (["seeeduino", "xiao esp32", "xiao nrf"], RealPart(mpn: "Seeed XIAO ESP32-C3", manufacturer: "Seeed")),
        (["adafruit", "feather", "metro", "qt py", "qtpy"], RealPart(mpn: "Adafruit Feather nRF52840", manufacturer: "Adafruit")),
        (["particle", "argon", "boron", "photon"], RealPart(mpn: "Particle Argon", manufacturer: "Particle")),
        (["sensecap", "lorawan node"], RealPart(mpn: "Seeed SenseCAP S2120", manufacturer: "Seeed")),
        (["rak4631", "rakwireless"], RealPart(mpn: "RAK4631", manufacturer: "RAKwireless")),
        (["rak7268", "rak7268v2", "lorawan gateway"], RealPart(mpn: "RAK7268V2", manufacturer: "RAKwireless")),
        (["ttn gateway", "the things network"], RealPart(mpn: "RAK7268V2", manufacturer: "RAKwireless")),

        // ===== Wireless / comms (extended) =====
        (["esp-now", "esp now"], RealPart(mpn: "ESP32-S3-WROOM-1-N16R8", manufacturer: "Espressif")),
        (["mesh", "esp-mesh", "esp mesh"], RealPart(mpn: "ESP32-S3-WROOM-1-N16R8", manufacturer: "Espressif")),
        (["zwave", "zw3", "700-series"], RealPart(mpn: "ZGM130S", manufacturer: "Silicon Labs")),
        (["thread", "openthread", "border router"], RealPart(mpn: "EFR32MG24", manufacturer: "Silicon Labs")),
        (["zigbee module", "zigbee coordinator", "sonoff zigbee"], RealPart(mpn: "CC2652P7", manufacturer: "Texas Instruments")),
        (["zwave module"], RealPart(mpn: "ZGM130S", manufacturer: "Silicon Labs")),
        (["ble dongle", "bluetooth dongle", "nrf51 dongle", "nrf52840 dongle"], RealPart(mpn: "nRF52840 Dongle", manufacturer: "Nordic")),
        (["ble beacon", "ibeacon", "bluetooth beacon"], RealPart(mpn: "iBeacon nRF51", manufacturer: "Generic")),
        (["ublox", "neo-6m", "neo-m9", "max-m8", "max-m10"], RealPart(mpn: "NEO-M8N-0B", manufacturer: "u-blox")),
        (["atgm336", "gy-neo"], RealPart(mpn: "ATGM336H-5N", manufacturer: "GenerIC")),
        (["sim800c", "sim800c"], RealPart(mpn: "SIM800C", manufacturer: "SIMCom")),
        (["sim7600e", "sim7600g"], RealPart(mpn: "SIM7600G-H", manufacturer: "SIMCom")),
        (["a7670", "a7672"], RealPart(mpn: "A7670C", manufacturer: "SIMCom")),
        (["ec25", "ec21", "quectel"], RealPart(mpn: "EC25", manufacturer: "Quectel")),
        (["eg25", "eg912", "eg800"], RealPart(mpn: "EG25-G", manufacturer: "Quectel")),
        (["bc95", "bc260y", "nb-iot", "nbiot"], RealPart(mpn: "BC95-G", manufacturer: "Quectel")),
        (["iridium", "9603", "satellite"], RealPart(mpn: "Iridium 9603N", manufacturer: "RockBLOCK")),
        (["lora gateway", "concentrator", "sx1301", "sx1302"], RealPart(mpn: "SX1302 concentrator", manufacturer: "Semtech")),
        (["sx1272", "sx1273", "sx1278", "sx1279"], RealPart(mpn: "SX1276MB1MAS", manufacturer: "HopeRF")),
        (["sx1280", "sx1281", "lr1121"], RealPart(mpn: "SX1280IMLTRT", manufacturer: "Semtech")),
        (["si4432", "si4463", "ezradio"], RealPart(mpn: "Si4463", manufacturer: "Skyworks")),
        (["nrf905"], RealPart(mpn: "nRF905", manufacturer: "Nordic Semiconductor")),
        (["sx1231", "sx1233"], RealPart(mpn: "SX1231", manufacturer: "Semtech")),
        (["dw1000", "dw3000", "dw3000c", "uwb"], RealPart(mpn: "DW3000 UWB module", manufacturer: "Qorvo")),
        (["sr150", "nxp uwb"], RealPart(mpn: "SR150 UWB", manufacturer: "NXP")),
        (["em-18", "id-12", "rdm6300", "rfid module"], RealPart(mpn: "EM-18 125kHz RFID", manufacturer: "Generic")),
        (["ntag", "ntag213", "ntag215", "ntag216"], RealPart(mpn: "NTAG213", manufacturer: "NXP")),
        (["st25dv", "i2c nfc"], RealPart(mpn: "ST25DV04K", manufacturer: "STMicroelectronics")),
        (["usim", "sim card slot", "sim socket", "sim card holder", "sim holder"], RealPart(mpn: "SIM card holder push-push", manufacturer: "Generic")),
        (["sim card", "sim slot"], RealPart(mpn: "SIM card holder push-push", manufacturer: "Generic")),
        (["mifare", "mifare classic", "mifare ul"], RealPart(mpn: "MIFARE Classic 1K", manufacturer: "NXP")),
        (["rfid antenna", "13.56mhz antenna", "nfc coil"], RealPart(mpn: "NFC antenna 13.56MHz", manufacturer: "Generic")),
        (["433mhz receiver", "315mhz receiver"], RealPart(mpn: "433MHz superheterodyne receiver", manufacturer: "Generic")),
        (["433mhz transmitter", "315mhz transmitter"], RealPart(mpn: "433MHz OOK transmitter", manufacturer: "Generic")),
        (["rf switch", "skyswitch", "hmc641", "sky13351"], RealPart(mpn: "SKY13351-373LF", manufacturer: "Skyworks")),
        (["rf attenuator", "attenuator"], RealPart(mpn: "VAT fixed attenuator", manufacturer: "Generic")),
        (["rf balun", "tc1-1-13m", "balun"], RealPart(mpn: "TC1-1-13M+", manufacturer: "Mini-Circuits")),
        (["saw filter", "saw resonator", "saw oscillator"], RealPart(mpn: "SAW resonator 433MHz", manufacturer: "Generic")),
        (["rf detector", "power detector", "ad8313", "lt5534"], RealPart(mpn: "AD8313", manufacturer: "Analog Devices")),
        (["rf power amp", "cc1190", "sky66420", "cc1101 pa"], RealPart(mpn: "CC1190", manufacturer: "Texas Instruments")),
        (["lna", "low noise amp", "sky657"], RealPart(mpn: "SKY65704-11", manufacturer: "Skyworks")),
        (["chip antenna", "pcb antenna", "ceramic antenna", "johanson"], RealPart(mpn: "2450AT18B100", manufacturer: "Johanson")),
        (["u.fl", "ipex", "ipex1", "u.fl connector"], RealPart(mpn: "U.FL-R-SMT-1", manufacturer: "Hirose")),
        (["sma connector", "sma jack", "sma antenna"], RealPart(mpn: "SMA edge-launch jack", manufacturer: "Generic")),
        (["bnc connector", "n connector", "tnc"], RealPart(mpn: "BNC jack 50Ω", manufacturer: "Generic")),
        (["spring antenna", "whip antenna", "helical antenna", "rubber duck"], RealPart(mpn: "Spring antenna 433MHz", manufacturer: "Generic")),
        (["crystal 8mhz", "8mhz crystal", "16mhz crystal", "32.768khz", "32.768 crystal", "crystal oscillator"], RealPart(mpn: "ABM8-8.000MHZ", manufacturer: "Abracon")),
        (["tcxo", "vcxo", "tcxo oscillator"], RealPart(mpn: "Abracon ASTX-12", manufacturer: "Abracon")),
        (["mems oscillator", "sitime", "sitime", "ecs osc"], RealPart(mpn: "SiT8008", manufacturer: "SiTime")),
        (["resonator", "ceramic resonator", "murata resonator"], RealPart(mpn: "CERALOCK 8MHz", manufacturer: "Murata")),
        (["rtc ds1307", "ds1307"], RealPart(mpn: "DS1307Z+", manufacturer: "Analog Devices")),
        (["ds3234", "ds1345", "pcf8523", "bm8563", "rv-3028", "ds1374"], RealPart(mpn: "DS3231SN#T&R", manufacturer: "Analog Devices")),
        (["watchdog", "max811", "tps3823", "max6369"], RealPart(mpn: "TPS3823-33DBVR", manufacturer: "Texas Instruments")),
        (["voltage supervisor", "reset ic", "max809", "max810"], RealPart(mpn: "MAX809SEUR+", manufacturer: "Analog Devices")),
        (["esd protection", "usblc6", "prtr5v0", "tvs diode"], RealPart(mpn: "USBLC6-2SC6", manufacturer: "STMicroelectronics")),
        (["tvs diode", "smbj", "pesd", "esd diode"], RealPart(mpn: "PESD5V0S1UB", manufacturer: "Nexperia")),
        (["common mode choke", "cm choke", "b82790"], RealPart(mpn: "B82790S2203A030", manufacturer: "Epcos")),
        (["ferrite bead", "ferrite", "blm18", "blm21"], RealPart(mpn: "BLM18PG471SN1", manufacturer: "Murata")),
        (["polyfuse", "resettable fuse", "pptc fuse", "mf-r"], RealPart(mpn: "MF-R050", manufacturer: "Bourns")),
        (["fast blow fuse", "slow blow fuse", "glass fuse", "nano fuse"], RealPart(mpn: "1206L fuse", manufacturer: "Generic")),
        (["mov", "varistor", "14d471", "20d471"], RealPart(mpn: "14D471K", manufacturer: "Generic")),
        (["gas discharge", "gdt", "spark gap"], RealPart(mpn: "GDT 2R500", manufacturer: "Generic")),
        (["digital isolator", "adum1201", "adum1411", "iso77"], RealPart(mpn: "ADUM1201ARZ", manufacturer: "Analog Devices")),
        (["optocoupler", "4n25", "6n137", "tlp281", "pc817", "el3h7"], RealPart(mpn: "PC817", manufacturer: "Sharp")),
        (["secure element", "atecc608", "atecc508", "ecc508", "stsafe", "optiga", "se050"], RealPart(mpn: "ATECC608A-TNGTLS", manufacturer: "Microchip")),
        (["tpm", "slb9670", "st33"], RealPart(mpn: "SLB9670", manufacturer: "Infineon")),
        (["crypto auth", "ds28e15", "ds28e38"], RealPart(mpn: "DS28E15", manufacturer: "Maxim Integrated")),
        (["psram", "aps6404", "aps6408"], RealPart(mpn: "APS6404L", manufacturer: "AP Memory")),
        (["fram", "fm24c64", "fm24c256", "mb85rs"], RealPart(mpn: "FM24C64B", manufacturer: "Infineon")),
        (["sram", "23lc1024", "23k256"], RealPart(mpn: "23LC1024-I/SN", manufacturer: "Microchip")),
        (["nor flash", "mx25l", "w25q16", "w25q32", "w25q64"], RealPart(mpn: "W25Q64JVSSIQ", manufacturer: "Winbond")),
        (["w25q128"], RealPart(mpn: "W25Q128JVSSIQ", manufacturer: "Winbond")),
        (["w25q256", "w25q512"], RealPart(mpn: "W25Q256JVSSIQ", manufacturer: "Winbond")),
        (["nand flash", "mt29f", "w25n"], RealPart(mpn: "W25N01GV", manufacturer: "Winbond")),
        (["eeprom 24lc", "24lc02", "24lc04", "24lc08", "24lc16", "24lc64", "24lc128", "24lc256"], RealPart(mpn: "AT24C256C-SSHL-T", manufacturer: "Microchip")),
        (["eeprom", "24c02", "24c04", "24c08", "24c16", "24c64", "24c128"], RealPart(mpn: "AT24C256C-SSHL-T", manufacturer: "Microchip")),
        (["24c256", "at24c256"], RealPart(mpn: "AT24C256C-SSHL-T", manufacturer: "Microchip")),
        (["24c128", "at24c128"], RealPart(mpn: "AT24C128C-SSHL-T", manufacturer: "Microchip")),
        (["24c64", "at24c64"], RealPart(mpn: "AT24C64C-SSHL-T", manufacturer: "Microchip")),
        (["24c32", "at24c32"], RealPart(mpn: "AT24C32C-SSHL-T", manufacturer: "Microchip")),
        (["24c16", "at24c16"], RealPart(mpn: "AT24C16C-SSHL-T", manufacturer: "Microchip")),
        (["24c08", "at24c08"], RealPart(mpn: "AT24C08C-SSHL-T", manufacturer: "Microchip")),
        (["24c04", "at24c04"], RealPart(mpn: "AT24C04C-SSHL-T", manufacturer: "Microchip")),
        (["24c02", "at24c02"], RealPart(mpn: "AT24C02C-SSHL-T", manufacturer: "Microchip")),
        (["emmc", "emmc flash"], RealPart(mpn: "EMMC 8GB", manufacturer: "Generic")),
        (["sdio", "sd card module"], RealPart(mpn: "microSDHC module", manufacturer: "Generic")),
        (["clock buffer", "cdce913", "si5351", "clkout"], RealPart(mpn: "SI5351A", manufacturer: "Skyworks")),
        (["pll", "cd4046", "74hc4046", "vco"], RealPart(mpn: "CD4046B", manufacturer: "Texas Instruments")),
        (["fan driver", "fan controller", "pwm fan"], RealPart(mpn: "DRV8871 fan driver", manufacturer: "Texas Instruments")),
        (["gate driver", "ir2104", "ir2110", "tc4427", "drv8701"], RealPart(mpn: "IR2104", manufacturer: "Infineon")),
        (["half bridge", "half-bridge driver"], RealPart(mpn: "IR2104", manufacturer: "Infineon")),
        (["motor driver", "dc motor driver", "l298"], RealPart(mpn: "L298N", manufacturer: "STMicroelectronics")),
        (["brushless esc", "esc 30a", "blheli", "simonk"], RealPart(mpn: "30A BLHeli ESC", manufacturer: "Generic")),
        (["brushless motor", "bldc", "gimbal motor"], RealPart(mpn: "2208 BLDC motor", manufacturer: "Generic")),
        (["gear motor", "tt motor", "n20", "n30", "gearmotor"], RealPart(mpn: "N20 gearmotor 12V", manufacturer: "Generic")),
        (["linear actuator", "pa-14p", "l16-p", "mini actuator"], RealPart(mpn: "PA-14P linear actuator", manufacturer: "Generic")),
        (["solenoid", "push-pull solenoid", "5v solenoid"], RealPart(mpn: "5V push-pull solenoid", manufacturer: "Generic")),
        (["pump", "dc pump", "peristaltic"], RealPart(mpn: "5V DC mini pump", manufacturer: "Generic")),
        (["fan", "brushless fan", "cooling fan", "40mm fan", "30mm fan", "60mm fan", "80mm fan", "92mm fan"], RealPart(mpn: "4028 brushless fan 5V", manufacturer: "Generic")),
        (["relay srh", "relay srd", "songle relay", "hongfa relay", "hf32"], RealPart(mpn: "SRD-05VDC-SL-C", manufacturer: "Songle")),
        (["latching relay", "g6le", "g5le", "g5q", "jqc-3ff", "t73"], RealPart(mpn: "G5LE-14 relay", manufacturer: "Omron")),
        (["reed relay", "relay module"], RealPart(mpn: "SRD-05VDC-SL-C relay module", manufacturer: "Generic")),
        (["contactor", "power relay"], RealPart(mpn: "JQC-3FF power relay", manufacturer: "Generic")),
        (["arcade button", "30mm button", "illuminated button"], RealPart(mpn: "30mm arcade button", manufacturer: "Generic")),
        (["emergency stop", "e-stop", "estop"], RealPart(mpn: "Emergency stop button 22mm", manufacturer: "Generic")),
        (["rocker switch", "power switch"], RealPart(mpn: "Rocker switch KCD1", manufacturer: "Generic")),
        (["dip switch", "dip-switch"], RealPart(mpn: "DIP switch 4-position", manufacturer: "Generic")),
        (["keypad", "4x4 keypad", "membrane keypad", "phone keypad", "16 button"], RealPart(mpn: "4×4 membrane keypad", manufacturer: "Generic")),
        (["joystick", "ky-023", "analog joystick", "thumbstick"], RealPart(mpn: "KY-023 joystick module", manufacturer: "Generic")),
        (["potentiometer", "pot ", "b1k", "b10k", "b100k", "slide pot"], RealPart(mpn: "RK09L1140A15K", manufacturer: "ALPS")),
        (["rotary encoder", "ec11", "pec11", "alps encoder", "as5600", "magnetic encoder"], RealPart(mpn: "EC11E15242G4", manufacturer: "ALPS")),
        (["limit switch", "endstop", "kw11", "kw10"], RealPart(mpn: "KW11-2 microswitch", manufacturer: "Generic")),
        (["snap action", "microswitch", "tactile switch", "omron b3f"], RealPart(mpn: "EVQ-Q2K02W", manufacturer: "Panasonic")),
        (["capacitive touch", "touch button", "touch key"], RealPart(mpn: "TTP223 touch sensor IC", manufacturer: "TTP223")),
        (["touch controller", "gt911", "ft5x06", "cst816", "stmpe610", "mpr121", "xpt2046"], RealPart(mpn: "GT911 capacitive touch", manufacturer: "Goodix")),
        (["resistive touch", "touchscreen controller"], RealPart(mpn: "XPT2046", manufacturer: "TI")),
        (["barcode scanner", "qr scanner", "barcode reader"], RealPart(mpn: "USB barcode scanner", manufacturer: "Generic")),
        (["ir blaster", "ir emitter", "ir led array"], RealPart(mpn: "940nm IR LED array", manufacturer: "Generic")),
        (["night vision", "ir camera", "ir illumination"], RealPart(mpn: "850nm IR illuminator", manufacturer: "Generic")),

        // ===== Sensors (mega) =====
        (["bmp388", "bmp390", "bmp585"], RealPart(mpn: "BMP390", manufacturer: "Bosch Sensortec")),
        (["bme688"], RealPart(mpn: "BME688", manufacturer: "Bosch Sensortec")),
        (["ens160", "scd30", "scd41", "sgp41"], RealPart(mpn: "ENS160", manufacturer: "ScioSense")),
        (["pms5003", "pms7003", "pm2.5", "particulate"], RealPart(mpn: "PMS5003", manufacturer: "Plantower")),
        (["sps30", "sensirion sps30", "sps30 particulate"], RealPart(mpn: "SPS30", manufacturer: "Sensirion")),
        (["sen55", "sen54", "sen63"], RealPart(mpn: "SEN55", manufacturer: "Sensirion")),
        (["sht45", "sht35", "sht20"], RealPart(mpn: "SHT45", manufacturer: "Sensirion")),
        (["aht21", "aht10", "aht20"], RealPart(mpn: "AHT20", manufacturer: "ASAIR")),
        (["bmp180"], RealPart(mpn: "BMP180", manufacturer: "Bosch Sensortec")),
        (["ms5611", "ms5607", "ms5805"], RealPart(mpn: "MS5611", manufacturer: "TE Connectivity")),
        (["lps22", "lps22df", "lps33"], RealPart(mpn: "LPS22DF", manufacturer: "STMicroelectronics")),
        (["icm-20948", "icm20948", "mpu9250"], RealPart(mpn: "ICM-20948", manufacturer: "TDK InvenSense")),
        (["bmi160", "bmi270", "bmi323"], RealPart(mpn: "BMI270", manufacturer: "Bosch Sensortec")),
        (["lis2dh", "lis2de", "lis331", "lis3dh", "lis3de"], RealPart(mpn: "LIS3DH", manufacturer: "STMicroelectronics")),
        (["lis2mdl", "lis3mdl", "mmc5983"], RealPart(mpn: "LIS2MDL", manufacturer: "STMicroelectronics")),
        (["h3lis331", "h3l331"], RealPart(mpn: "H3LIS331DL", manufacturer: "STMicroelectronics")),
        (["lsm6ds33", "lsm6dsv", "lsm6dso"], RealPart(mpn: "LSM6DSV16X", manufacturer: "STMicroelectronics")),
        (["lsm303dl", "lsm303agr"], RealPart(mpn: "LSM303DLHC", manufacturer: "STMicroelectronics")),
        (["vl53l4", "vl53l4cd"], RealPart(mpn: "VL53L4CD", manufacturer: "STMicroelectronics")),
        (["vl53l5", "vl53l5cx", "vl53l7"], RealPart(mpn: "VL53L5CX", manufacturer: "STMicroelectronics")),
        (["tf-luna", "tfluna", "ld06", "ld14", "ld19", "ld2450", "ld2410"], RealPart(mpn: "LD19 lidar", manufacturer: "LDRobot")),
        (["rplidar", "rplidar a1", "rplidar a2", "rplidar m1"], RealPart(mpn: "RPLIDAR A1", manufacturer: "Slamtec")),
        (["ydlidar", "ydlidar x4", "x4 lidar"], RealPart(mpn: "YDLIDAR X4", manufacturer: "YDLIDAR")),
        (["tfmini", "tf02", "tf02-pro"], RealPart(mpn: "TFmini Plus", manufacturer: "Benewake")),
        (["urm09", "urm-37", "jsn-sr04t", "waterproof ultrasonic"], RealPart(mpn: "JSN-SR04T waterproof", manufacturer: "Generic")),
        (["mb10", "maxbotix", "mb1020", "mb1040", "mb1321"], RealPart(mpn: "MB1020 I2CXL-MaxSonar", manufacturer: "MaxBotix")),
        (["hc-sr05", "hc-sr06", "ultrasonic sensor"], RealPart(mpn: "HC-SR04", manufacturer: "HC-SR04")),
        (["vl53l1x"], RealPart(mpn: "VL53L1X", manufacturer: "STMicroelectronics")),
        (["tcs3200", "color sensor tcs"], RealPart(mpn: "TCS3200", manufacturer: "TAOS")),
        (["veml6075", "uv sensor", "guva"], RealPart(mpn: "VEML6075", manufacturer: "Vishay")),
        (["veml7700", "ambient light"], RealPart(mpn: "VEML7700", manufacturer: "Vishay")),
        (["as7341", "spectral sensor"], RealPart(mpn: "AS7341", manufacturer: "ams OSRAM")),
        (["apds-9960", "apds9960", "gesture sensor"], RealPart(mpn: "APDS-9960", manufacturer: "Broadcom")),
        (["tsl2561", "tsl2591", "lux sensor tsl"], RealPart(mpn: "TSL2591", manufacturer: "ams OSRAM")),
        (["opt3001", "opt3004"], RealPart(mpn: "OPT3001", manufacturer: "Texas Instruments")),
        (["max44009", "max44000"], RealPart(mpn: "MAX44009", manufacturer: "Analog Devices")),
        (["bh1750"], RealPart(mpn: "BH1750", manufacturer: "ROHM")),
        (["mcp9808", "mcp9805"], RealPart(mpn: "MCP9808", manufacturer: "Microchip")),
        (["tmp117", "tmp102"], RealPart(mpn: "TMP117", manufacturer: "Texas Instruments")),
        (["max31865", "pt100 rtd", "rtd sensor"], RealPart(mpn: "MAX31865", manufacturer: "Analog Devices")),
        (["mlx90632", "mlx90640", "mlx90641"], RealPart(mpn: "MLX90640", manufacturer: "Melexis")),
        (["htpa", "heimax", "grid-eye 8x8"], RealPart(mpn: "AMG8833 Grid-EYE", manufacturer: "Panasonic")),
        (["am312", "re200b", "pir sensor", "motion sensor"], RealPart(mpn: "AM312 PIR", manufacturer: "Panasonic")),
        (["mq-4", "methane sensor"], RealPart(mpn: "MQ-4", manufacturer: "Hanwei")),
        (["mq-5", "lpg sensor"], RealPart(mpn: "MQ-5", manufacturer: "Hanwei")),
        (["mq-6", "lpg butane"], RealPart(mpn: "MQ-6", manufacturer: "Hanwei")),
        (["mq-8", "hydrogen sensor"], RealPart(mpn: "MQ-8", manufacturer: "Hanwei")),
        (["mq-9", "co combustible"], RealPart(mpn: "MQ-9", manufacturer: "Hanwei")),
        (["mics-5524", "mics-6814"], RealPart(mpn: "MiCS-5524", manufacturer: "SGX Sensortech")),
        (["spec sensor", "spec-j200", "co2 spec"], RealPart(mpn: "SPEC-J200", manufacturer: "SPEC Sensors")),
        (["zmod4", "renesas gas", "zmod4410"], RealPart(mpn: "ZMOD4410", manufacturer: "Renesas")),
        (["sensirion sps30"], RealPart(mpn: "SPS30", manufacturer: "Sensirion")),
        (["pms7003"], RealPart(mpn: "PMS7003", manufacturer: "Plantower")),
        (["sgp31", "voc sensor"], RealPart(mpn: "SGP30", manufacturer: "Sensirion")),
        (["sgp33"], RealPart(mpn: "SGP33", manufacturer: "Sensirion")),
        (["scd30"], RealPart(mpn: "SCD30", manufacturer: "Sensirion")),
        (["dps310", "dps368"], RealPart(mpn: "DPS310", manufacturer: "Infineon")),
        (["bmp581"], RealPart(mpn: "BMP581", manufacturer: "Bosch Sensortec")),
        (["lps28dfw"], RealPart(mpn: "LPS28DFW", manufacturer: "STMicroelectronics")),
        (["hts221", "hts221d"], RealPart(mpn: "HTS221", manufacturer: "STMicroelectronics")),
        (["lis2dw12", "lis2mdl", "lis331dlh"], RealPart(mpn: "LIS2DW12", manufacturer: "STMicroelectronics")),
        (["icm-40609", "icm40609", "icm42688", "icm42670"], RealPart(mpn: "ICM-42670-P", manufacturer: "TDK InvenSense")),
        (["bno055", "bno080", "bno086", "9-axis"], RealPart(mpn: "BNO055", manufacturer: "Bosch Sensortec")),
        (["bmi088", "bmi160"], RealPart(mpn: "BMI088", manufacturer: "Bosch Sensortec")),
        (["qmc5883", "qmc5883l"], RealPart(mpn: "QMC5883L", manufacturer: "QST")),
        (["ak09916", "ak09915", "ak09911"], RealPart(mpn: "AK09916", manufacturer: "Asahi Kasei")),
        (["drv5055", "tmag5170", "as5600"], RealPart(mpn: "DRV5055", manufacturer: "Texas Instruments")),
        (["a3144", "44e", "ss49e", "a1302", "hall sensor"], RealPart(mpn: "A3144", manufacturer: "Allegro")),
        (["reed switch", "magnetic switch", "mc-38"], RealPart(mpn: "MC-38 reed switch", manufacturer: "Generic")),
        (["wiegand", "wiegand reader", "rfid wiegand"], RealPart(mpn: "Wiegand 26 RFID reader", manufacturer: "Generic")),
        (["ir receiver", "vs1838", "tsop382", "tsop483", "tsop772", "hx1838", "infrared receiver"], RealPart(mpn: "VS1838B", manufacturer: "Vishay")),
        (["ir transmitter", "ir emitter", "ir led 940", "ir led 850"], RealPart(mpn: "940nm IR LED", manufacturer: "Generic")),
        (["photodiode", "bpw34", "bpw34fa"], RealPart(mpn: "BPW34", manufacturer: "Vishay")),
        (["phototransistor", "pt204", "ltr-301", "ltr301"], RealPart(mpn: "LTR-301 phototransistor", manufacturer: "Lite-On")),
        (["laser diode", "laser module", "650nm laser", "405nm laser", "520nm laser"], RealPart(mpn: "650nm laser module 5V", manufacturer: "Generic")),
        (["flame sensor", "ky-026", "fire detector"], RealPart(mpn: "KY-026 flame sensor", manufacturer: "Generic")),
        (["smoke sensor", "photoelectric smoke", "mq-2 smoke"], RealPart(mpn: "MQ-2 smoke sensor", manufacturer: "Hanwei")),
        (["gas sensor", "combustible gas"], RealPart(mpn: "MQ-2", manufacturer: "Hanwei")),
        (["soot sensor", "dust sensor"], RealPart(mpn: "GP2Y1014AU", manufacturer: "Sharp")),
        (["rain sensor", "rainfall sensor", "yl-83"], RealPart(mpn: "Rain sensor module YL-83", manufacturer: "Generic")),
        (["soil moisture", "soil sensor"], RealPart(mpn: "Soil moisture sensor v1.2", manufacturer: "Generic")),
        (["water sensor", "water level", "water detection"], RealPart(mpn: "Water level sensor module", manufacturer: "Generic")),
        (["tilt sensor", "ball tilt", "vibration sensor", "sw-420"], RealPart(mpn: "SW-420 vibration sensor", manufacturer: "Generic")),
        (["sound sensor", "ky-038", "mic module analog"], RealPart(mpn: "MAX4466 electret amp", manufacturer: "Analog Devices")),
        (["ultrasonic sensor", "jsn-sr04"], RealPart(mpn: "HC-SR04", manufacturer: "HC-SR04")),
        (["fingerprint", "r307", "as608", "zfm-20", "fpm10a", "fingerprint reader"], RealPart(mpn: "R307 fingerprint module", manufacturer: "Generic")),
        (["face recognition", "face id"], RealPart(mpn: "PAJ7620 face sensor", manufacturer: "PixArt")),
        (["eye tracking", "gaze sensor"], RealPart(mpn: "Tobii eye tracker", manufacturer: "Tobii")),
        (["emg sensor", "muscle sensor"], RealPart(mpn: "EMG sensor module", manufacturer: "Generic")),
        (["ecg sensor", "heart monitor", "ad8232"], RealPart(mpn: "AD8232 ECG module", manufacturer: "SparkFun")),
        (["pulse sensor", "heart rate sensor", "x9 sensor"], RealPart(mpn: "MAX30102 pulse sensor", manufacturer: "Analog Devices")),
        (["spo2", "blood oxygen"], RealPart(mpn: "MAX30102", manufacturer: "Analog Devices")),
        (["ppg sensor", "optical heart"], RealPart(mpn: "MAX30101", manufacturer: "Analog Devices")),
        (["galvanic", "skin conductance", "eda sensor"], RealPart(mpn: "GSR sensor module", manufacturer: "Generic")),
        (["brainwave", "eeg", "mindwave"], RealPart(mpn: "MindWave EEG headset", manufacturer: "Neurosky")),
        (["eye blink", "ear clip"], RealPart(mpn: "EyeBlink ear clip", manufacturer: "Generic")),
        (["flex sensor", "bend sensor", "fsr", "force sensor", "fsr402"], RealPart(mpn: "FSR402", manufacturer: "Interlink")),
        (["load cell", "hx711", "weight sensor", "strain gauge"], RealPart(mpn: "HX711 + load cell", manufacturer: "Avia Semiconductor")),
        (["pressure sensor", "force resistive"], RealPart(mpn: "FSR402", manufacturer: "Interlink")),
        (["barometric", "pressure sensor bmp"], RealPart(mpn: "BMP280", manufacturer: "Bosch Sensortec")),
        (["altimeter"], RealPart(mpn: "BMP388", manufacturer: "Bosch Sensortec")),
        (["thermocouple", "k-type", "max6675"], RealPart(mpn: "MAX6675", manufacturer: "Analog Devices")),
        (["thermopile", "mlx90632"], RealPart(mpn: "MLX90632", manufacturer: "Melexis")),
        (["gas flow", "air flow sensor"], RealPart(mpn: "SFM3000", manufacturer: "Sensirion")),
        (["liquid level", "ultrasonic level"], RealPart(mpn: "JSN-SR04T waterproof", manufacturer: "Generic")),
        (["ph sensor", "orp sensor"], RealPart(mpn: "pH sensor module", manufacturer: "Generic")),
        (["tds sensor", "ec sensor", "conductivity"], RealPart(mpn: "TDS sensor module", manufacturer: "Generic")),
        (["salinity sensor"], RealPart(mpn: "Salinity sensor module", manufacturer: "Generic")),
        (["turbidity sensor"], RealPart(mpn: "Turbidity sensor module", manufacturer: "Generic")),
        (["dissolved oxygen", "do sensor"], RealPart(mpn: "DO sensor module", manufacturer: "Generic")),
        (["nitrate sensor", "phosphate sensor"], RealPart(mpn: "NPK sensor module", manufacturer: "Generic")),
        (["weather station", "anemometer", "wind sensor", "rain gauge"], RealPart(mpn: "Anemometer + rain gauge", manufacturer: "Generic")),
        (["uv index", "uv sensor guva"], RealPart(mpn: "GUVA-S12SD", manufacturer: "GenUV")),
        (["lightning sensor", "as3935"], RealPart(mpn: "AS3935", manufacturer: "ams OSRAM")),
        (["seismic", "vibration piezo", "accelerometer adxl"], RealPart(mpn: "ADXL345", manufacturer: "Analog Devices")),
        (["adxl345", "adxl335", "adxl326"], RealPart(mpn: "ADXL345", manufacturer: "Analog Devices")),
        (["mma8451", "mma8452", "mma7660"], RealPart(mpn: "MMA8451", manufacturer: "NXP")),
        (["lsm9ds1", "lsm9ds0"], RealPart(mpn: "LSM9DS1", manufacturer: "STMicroelectronics")),

        // ===== Audio (mega) =====
        (["max9814", "max4466", "mic preamp"], RealPart(mpn: "MAX9814", manufacturer: "Analog Devices")),
        (["inmp441", "ics-43434", "sph0645", "pdm microphone", "i2s mic"], RealPart(mpn: "INMP441", manufacturer: "TDK InvenSense")),
        (["mems microphone", "analog microphone", "electret mic"], RealPart(mpn: "MAX9814", manufacturer: "Analog Devices")),
        (["es8311", "es8374", "es8388", "tlv320aic", "tlv320dac", "audio codec"], RealPart(mpn: "ES8311", manufacturer: "Everest")),
        (["wm8978", "pcm5102", "pcm1808", "audio dac", "audio adc"], RealPart(mpn: "PCM5102A", manufacturer: "Texas Instruments")),
        (["pam8302", "pam8311", "pam8406", "pam8403"], RealPart(mpn: "PAM8302", manufacturer: "Diodes Inc.")),
        (["tpa3116", "tpa3118", "tpa3255", "class-d"], RealPart(mpn: "TPA3116D2", manufacturer: "Texas Instruments")),
        (["ns4150", "tpa2005", "tpa2006"], RealPart(mpn: "NS4150", manufacturer: "NSD")),
        (["lm386", "amplifier lm386"], RealPart(mpn: "LM386N-1/NOPB", manufacturer: "Texas Instruments")),
        (["tda2030", "tda2040", "tda7297", "sta540", "tpa300"], RealPart(mpn: "TDA2030", manufacturer: "STMicroelectronics")),
        (["speaker 8 ohm", "speaker 4 ohm", "speaker 2 ohm", "speaker driver"], RealPart(mpn: "CVC-0408", manufacturer: "CUI Devices")),
        (["speaker 2030", "speaker 2835", "speaker 3040", "speaker 4028", "speaker 5040", "speaker 7050"], RealPart(mpn: "CUI CVC-2030A", manufacturer: "CUI Devices")),
        (["horn speaker", "pa horn", "3w speaker", "5w speaker"], RealPart(mpn: "3W horn speaker 8Ω", manufacturer: "Generic")),
        (["piezo disc", "piezo buzzer", "piezo element"], RealPart(mpn: "Piezo disc buzzer 12mm", manufacturer: "Generic")),
        (["buzzer active", "buzzer passive", "magnetic buzzer"], RealPart(mpn: "TMB12A05 active buzzer", manufacturer: "CUI Devices")),
        (["bone conduction", "bone speaker"], RealPart(mpn: "Bone conduction speaker", manufacturer: "Generic")),
        (["headphone jack", "3.5mm jack", "audio jack", "trs jack"], RealPart(mpn: "3.5mm TRS jack", manufacturer: "Generic")),
        (["amplifier", "audio amplifier", "audio amp", "power amplifier"], RealPart(mpn: "MAX98357AETE+T", manufacturer: "Analog Devices")),
        (["i2s amplifier", "i2s amp"], RealPart(mpn: "MAX98357AETE+T", manufacturer: "Analog Devices")),

        // ===== Display (mega) =====
        (["ssd1309", "ssd1315", "ssd1327", "ssd1331", "0.96 oled", "1.3 oled"], RealPart(mpn: "SSD1306 128×64 OLED", manufacturer: "Solomon Systech")),
        (["sh1107"], RealPart(mpn: "SH1107 1.3\" OLED", manufacturer: "Sinopower")),
        (["ssd1366", "ssd1375"], RealPart(mpn: "SSD1366 1.8\" OLED", manufacturer: "Solomon Systech")),
        (["ili9325", "ili9481", "ili9486", "hx8357", "ssd1963", "r61581", "ili9806", "st7789", "st7796", "gc9a01", "gc9107"], RealPart(mpn: "ILI9341 TFT", manufacturer: "Ilitek")),
        (["nokia 5110", "pcd8549", "5110 lcd"], RealPart(mpn: "Nokia 5110 LCD", manufacturer: "Philips")),
        (["dogm132", "graphic lcd", "128x64 lcd"], RealPart(mpn: "DOGM132 graphic LCD", manufacturer: "Electronic Assembly")),
        (["16x2 lcd", "20x4 lcd", "lcd character"], RealPart(mpn: "HD44780 16×2 LCD", manufacturer: "Hitachi")),
        (["led matrix", "max7219", "8x8 matrix"], RealPart(mpn: "MAX7219", manufacturer: "Maxim Integrated")),
        (["7 segment", "seven segment", "tm1637", "tm1638", "max6955"], RealPart(mpn: "TM1637", manufacturer: "Titan Micro")),
        (["ht16k33"], RealPart(mpn: "HT16K33", manufacturer: "Holtek")),
        (["e-paper", "epaper", "ssd1680", "ssd1681", "uc8176", "uc8151", "uc8179", "waveshare e-paper"], RealPart(mpn: "SSD1680 e-paper", manufacturer: "Good Display")),
        (["vfd", "vacuum fluorescent", "numitron"], RealPart(mpn: "Numitron display", manufacturer: "Generic")),
        (["tft 2.4", "tft 2.8", "tft 3.2", "tft 3.5", "tft 4.3", "ili9341", "ili9488", "st7735"], RealPart(mpn: "ILI9341 2.4\" TFT", manufacturer: "Ilitek")),
        (["oled", "amoled", "pmOLED", "pmoled"], RealPart(mpn: "SSD1306 OLED module", manufacturer: "Solomon Systech")),
        (["display", "lcd", "screen", "tft module"], RealPart(mpn: "Generic TFT LCD module", manufacturer: "Generic")),

        // ===== Camera / imaging (mega) =====
        (["ov7670", "ov7725", "gc0308", "hm1055", "ov9281", "ar0234"], RealPart(mpn: "OV7670", manufacturer: "OmniVision")),
        (["ov7670 camera", "ov7670 module", "ov7725 camera"], RealPart(mpn: "OV7670", manufacturer: "OmniVision")),
        (["imx219", "imx477", "imx335", "imx219 camera"], RealPart(mpn: "IMX219", manufacturer: "Sony")),
        (["thermal camera", "amg8833", "grid-eye", "mlx90640"], RealPart(mpn: "AMG8833 Grid-EYE", manufacturer: "Panasonic")),
        (["depth camera", "realsense", "d435", "d455", "oak-d", "zed"], RealPart(mpn: "Intel RealSense D435", manufacturer: "Intel")),
        (["camera module", "camera", "webcam", "ov2640", "ov5640"], RealPart(mpn: "OV2640 module", manufacturer: "OmniVision")),
        (["ir camera", "night vision camera", "noir"], RealPart(mpn: "OV2640 NoIR camera", manufacturer: "OmniVision")),
        (["time of flight camera", "tof camera"], RealPart(mpn: "VL53L1X ToF", manufacturer: "STMicroelectronics")),
        (["document camera", "document scanner"], RealPart(mpn: "USB document camera", manufacturer: "Generic")),
        (["endoscope", "borescope", "inspection camera"], RealPart(mpn: "USB endoscope camera", manufacturer: "Generic")),
        (["microscope camera", "usb microscope"], RealPart(mpn: "USB microscope camera", manufacturer: "Generic")),

        // ===== Battery / power storage (mega) =====
        (["21700", "26650", "32650"], RealPart(mpn: "18650 Li-ion cell", manufacturer: "Samsung SDI")),
        (["14500 battery", "aa lithium"], RealPart(mpn: "14500 Li-ion 3.6V", manufacturer: "Generic")),
        (["9v battery", "9v cell"], RealPart(mpn: "9V alkaline battery", manufacturer: "Duracell")),
        (["c battery", "d battery"], RealPart(mpn: "C alkaline battery", manufacturer: "Duracell")),
        (["button cell", "cr2016", "cr1632", "lr44", "sr44", "ag13"], RealPart(mpn: "CR2032 coin cell", manufacturer: "Maxell")),
        (["lipo pouch", "lipo battery", "li-po", "lipo cell"], RealPart(mpn: "LiPo pouch 3.7V", manufacturer: "Generic")),
        (["li-ion battery", "li-ion cell", "li-ion pack"], RealPart(mpn: "18650 Li-ion cell", manufacturer: "Samsung SDI")),
        (["nimh", "eneloop", "nickel metal hydride"], RealPart(mpn: "Eneloop AA NiMH", manufacturer: "Panasonic")),
        (["lead acid", "sla battery", "12v battery", "agm"], RealPart(mpn: "12V 7Ah SLA battery", manufacturer: "Generic")),
        (["supercapacitor", "supercap", "edlc"], RealPart(mpn: "5.5V 1F supercap", manufacturer: "Generic")),
        (["battery connector", "jst connector", "xh2", "ph2"], RealPart(mpn: "JST PH 2-pin", manufacturer: "JST")),
        (["18650 holder", "battery holder", "aa holder", "aaa holder", "9v holder"], RealPart(mpn: "Keystone battery holder", manufacturer: "Keystone")),
        (["lipo connector", "jst ph", "jst xh"], RealPart(mpn: "JST PH 2-pin", manufacturer: "JST")),

        // ===== Power (mega) =====
        (["tp5000", "tp4056", "tp5100", "cn3058", "cn3065", "charger ic"], RealPart(mpn: "TP4056", manufacturer: "TP4056")),
        (["bq24074", "bq24095", "bq25101", "mcp73831", "cn3791"], RealPart(mpn: "TP4056", manufacturer: "TP4056")),
        (["ip5306", "ip2312", "eta9740", "power bank"], RealPart(mpn: "IP5306", manufacturer: "IP5306")),
        (["bq25570", "solar charger", "solar mppt", "spv1040", "bq24650"], RealPart(mpn: "CN3791 MPPT", manufacturer: "Consonance")),
        (["bq27220", "bq27441", "fuel gauge"], RealPart(mpn: "MAX17048G+T10", manufacturer: "Analog Devices")),
        (["max17055"], RealPart(mpn: "MAX17055G+T10", manufacturer: "Analog Devices")),
        (["max77818", "axp192", "axp209", "axp202", "pmic"], RealPart(mpn: "AXP192 PMIC", manufacturer: "X-Powers")),
        (["bq25895", "bq25890", "pd charger"], RealPart(mpn: "BQ25895", manufacturer: "Texas Instruments")),
        (["dw01", "fs8205", "battery protection"], RealPart(mpn: "DW01A+FS8205A", manufacturer: "Generic")),
        (["lipo protection", "s-8261"], RealPart(mpn: "DW01A+FS8205A", manufacturer: "Generic")),
        (["ams1117-3.3", "ams1117-5.0", "ams1117-1.2", "ams1117-2.5", "ams1117"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["xc6206", "xc6206p", "ld1117", "me6211", "me6217", "sgm2036", "rt9193", "rt9013"], RealPart(mpn: "XC6206P332MR-G", manufacturer: "Torex")),
        (["ap2112", "ap2204", "mic5219", "ht7833", "lp2985", "tlv755"], RealPart(mpn: "AP2112K-3.3", manufacturer: "Diodes Inc.")),
        (["ldo", "voltage regulator", "3.3v regulator", "5v regulator", "1.8v regulator", "regulator ic"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["lm2596", "lm2576", "xl4015", "xl6009", "mp1584", "mp2307", "sy8089", "tps5430", "tps54331", "lmr33630", "lm2596s"], RealPart(mpn: "LM2596", manufacturer: "Texas Instruments")),
        (["buck converter", "step-down", "buck module"], RealPart(mpn: "LM2596", manufacturer: "Texas Instruments")),
        (["mt3608", "xl6009", "sx1308", "tps61023", "tps61088", "boost converter", "step-up", "boost module"], RealPart(mpn: "MT3608", manufacturer: "MT3608")),
        (["tps63020", "tps63060", "buck-boost", "buck boost", "ltc3780"], RealPart(mpn: "TPS63020DSJR", manufacturer: "Texas Instruments")),
        (["lm7805", "lm7809", "lm7812", "7805", "7812", "linear regulator"], RealPart(mpn: "LM7805", manufacturer: "Texas Instruments")),
        (["w25q", "nor flash", "spi flash"], RealPart(mpn: "W25Q128JVSSIQ", manufacturer: "Winbond")),
        (["at24c", "eeprom 24", "24lc", "24c"], RealPart(mpn: "AT24C256C-SSHL-T", manufacturer: "Microchip")),
        (["ds3231", "ds1307", "rtc"], RealPart(mpn: "DS3231SN#T&R", manufacturer: "Analog Devices")),
        (["max17048", "max17055", "fuel gauge"], RealPart(mpn: "MAX17048G+T10", manufacturer: "Analog Devices")),
        (["ina219", "ina226", "ina228", "ina260", "current sensor"], RealPart(mpn: "INA219AIDCNR", manufacturer: "Texas Instruments")),
        (["acs712", "acs758", "hall current"], RealPart(mpn: "ACS712-5A", manufacturer: "Allegro")),
        (["max471", "voltage divider adc"], RealPart(mpn: "MAX471", manufacturer: "Analog Devices")),
        (["ads1115", "ads1015", "adc"], RealPart(mpn: "ADS1115", manufacturer: "Texas Instruments")),
        (["mcp3008", "mcp3208", "mcp3202"], RealPart(mpn: "MCP3008", manufacturer: "Microchip")),
        (["pcf8574", "pcf8575", "io expander", "io extender"], RealPart(mpn: "PCF8574", manufacturer: "NXP")),
        (["mcp23017", "mcp23s17", "gpio expander"], RealPart(mpn: "MCP23017", manufacturer: "Microchip")),
        (["74hc595", "shift register"], RealPart(mpn: "74HC595", manufacturer: "Nexperia")),
        (["74hc4051", "analog mux"], RealPart(mpn: "74HC4051", manufacturer: "Nexperia")),
        (["74hc4067", "cd4067", "demux", "mux"], RealPart(mpn: "CD4067", manufacturer: "Texas Instruments")),
        (["74hc138", "decoder"], RealPart(mpn: "74HC138", manufacturer: "Nexperia")),
        (["74hc4511", "bcd display"], RealPart(mpn: "74HC4511", manufacturer: "Nexperia")),
        (["74hc00", "nand gate"], RealPart(mpn: "74HC00", manufacturer: "Nexperia")),
        (["74hc08", "and gate"], RealPart(mpn: "74HC08", manufacturer: "Nexperia")),
        (["74hc32", "or gate"], RealPart(mpn: "74HC32", manufacturer: "Nexperia")),
        (["74hc85", "comparator ic"], RealPart(mpn: "74HC85", manufacturer: "Nexperia")),
        (["74hc04", "74hc14", "inverter"], RealPart(mpn: "74HC04", manufacturer: "Nexperia")),
        (["74hc125", "74hc126", "buffer"], RealPart(mpn: "74HC125", manufacturer: "Nexperia")),
        (["74hc245", "bus transceiver"], RealPart(mpn: "74HC245", manufacturer: "Nexperia")),
        (["74hc573", "74hc574", "latch"], RealPart(mpn: "74HC573", manufacturer: "Nexperia")),
        (["4017", "decade counter", "cd4017"], RealPart(mpn: "CD4017", manufacturer: "Texas Instruments")),
        (["4026", "counter display", "cd4026"], RealPart(mpn: "CD4026", manufacturer: "Texas Instruments")),
        (["555", "timer ic", "ne555", "555 timer"], RealPart(mpn: "NE555P", manufacturer: "Texas Instruments")),
        (["op amp", "opamp", "lm358", "tl072", "tlv2372", "mcp6002"], RealPart(mpn: "LM358", manufacturer: "Texas Instruments")),
        (["comparator", "lm393", "lm339"], RealPart(mpn: "LM393", manufacturer: "Texas Instruments")),
        (["voltage reference", "tl431", "ref02", "lm4040"], RealPart(mpn: "TL431", manufacturer: "Texas Instruments")),
        (["dac", "digital to analog", "mcp4725", "dac8562"], RealPart(mpn: "MCP4725", manufacturer: "Microchip")),
        (["level shifter", "bss138", "txs0108", "txb0108", "74lvc245"], RealPart(mpn: "TXS0108E", manufacturer: "Texas Instruments")),
        (["i2c mux", "pca9548", "tca9548"], RealPart(mpn: "TCA9548A", manufacturer: "Texas Instruments")),
        (["can controller", "mcp2515", "tja1050", "sn65hvd230", "mcp2562"], RealPart(mpn: "MCP2515+TJA1050", manufacturer: "Microchip")),
        (["usb hub", "gl850", "ch334", "usb3300"], RealPart(mpn: "GL850G", manufacturer: "Genesys Logic")),
        (["pl2303", "ch340", "cp2102", "ft232", "usb uart"], RealPart(mpn: "CH340G", manufacturer: "WCH")),
        (["ft2232", "ft4232", "ftdi"], RealPart(mpn: "FT232RL-REEL", manufacturer: "FTDI")),
        (["max232", "max3232", "rs232"], RealPart(mpn: "MAX232CPE+", manufacturer: "Analog Devices")),
        (["max485", "max3485", "rs485", "modbus"], RealPart(mpn: "MAX485ESA", manufacturer: "Analog Devices")),
        (["can transceiver"], RealPart(mpn: "TJA1050", manufacturer: "NXP")),
        (["rs422", "max490", "max491"], RealPart(mpn: "MAX490", manufacturer: "Analog Devices")),
        (["lin bus", "tja1021"], RealPart(mpn: "TJA1021", manufacturer: "NXP")),
        (["flex sensor", "bend sensor"], RealPart(mpn: "Flex sensor 2.2\"", manufacturer: "Generic")),
        (["fsr402", "fsr", "force sensitive"], RealPart(mpn: "FSR402", manufacturer: "Interlink")),
        (["hx711", "load cell", "strain gauge", "weight sensor"], RealPart(mpn: "HX711 + load cell", manufacturer: "Avia Semiconductor")),
        (["tcs3472", "color sensor"], RealPart(mpn: "TCS34725", manufacturer: "ams OSRAM")),
        (["bh1750", "lux sensor"], RealPart(mpn: "BH1750", manufacturer: "ROHM")),
        (["ina226", "ina228"], RealPart(mpn: "INA226", manufacturer: "Texas Instruments")),
        (["max6675", "k-type"], RealPart(mpn: "MAX6675", manufacturer: "Analog Devices")),
        (["ov7670"], RealPart(mpn: "OV7670", manufacturer: "OmniVision")),
        (["vibration", "coin motor", "coin vibrator"], RealPart(mpn: "Coin vibration motor 10mm", manufacturer: "Generic")),
        (["reed switch", "magnetic switch"], RealPart(mpn: "MC-38 reed switch", manufacturer: "Generic")),
        (["limit switch", "endstop"], RealPart(mpn: "KW11-2 microswitch", manufacturer: "Generic")),
        (["hall sensor", "a3144", "44e"], RealPart(mpn: "A3144", manufacturer: "Allegro")),
        (["tactile"], RealPart(mpn: "EVQ-Q2K02W", manufacturer: "Panasonic")),
        (["mpu6050", "mpu-6050"], RealPart(mpn: "MPU-6050", manufacturer: "TDK InvenSense")),
        (["mpu9250", "mpu-9250"], RealPart(mpn: "MPU-9250", manufacturer: "TDK InvenSense")),
        (["bme280"], RealPart(mpn: "BME280", manufacturer: "Bosch Sensortec")),
        (["bmp280"], RealPart(mpn: "BMP280", manufacturer: "Bosch Sensortec")),
        (["bme680"], RealPart(mpn: "BME680", manufacturer: "Bosch Sensortec")),
        (["ds3231"], RealPart(mpn: "DS3231SN#T&R", manufacturer: "Analog Devices")),
        (["max17048"], RealPart(mpn: "MAX17048G+T10", manufacturer: "Analog Devices")),
        (["24c32", "24lc32", "eeprom"], RealPart(mpn: "AT24C32C-SSHL-T", manufacturer: "Microchip")),
        (["w25q"], RealPart(mpn: "W25Q128JVSSIQ", manufacturer: "Winbond")),
        (["sd card", "microsd", "tf card"], RealPart(mpn: "microSDHC 16GB Class10", manufacturer: "SanDisk")),
        (["ch340"], RealPart(mpn: "CH340G", manufacturer: "WCH")),
        (["cp2102", "cp2104"], RealPart(mpn: "CP2102N-A02-GQFN28", manufacturer: "Silicon Labs")),
        (["ft232"], RealPart(mpn: "FT232RL-REEL", manufacturer: "FTDI")),
        (["crystal", "oscillator", "8mhz", "16mhz", "32.768"], RealPart(mpn: "ABM8-8.000MHZ", manufacturer: "Abracon")),
        (["32.768", "rtc crystal"], RealPart(mpn: "ABS07-32.768KHZ", manufacturer: "Abracon")),
        (["tp4056"], RealPart(mpn: "TP4056", manufacturer: "TP4056")),
        (["tp5100"], RealPart(mpn: "TP5100", manufacturer: "TP5100")),
        (["mt3608"], RealPart(mpn: "MT3608", manufacturer: "MT3608")),
        (["ip5306"], RealPart(mpn: "IP5306", manufacturer: "IP5306")),
        (["sy8089"], RealPart(mpn: "SY8089AAC", manufacturer: "Silergy")),
        (["tps61023"], RealPart(mpn: "TPS61023DRLR", manufacturer: "Texas Instruments")),
        (["tps63020"], RealPart(mpn: "TPS63020DSJR", manufacturer: "Texas Instruments")),
        (["mcp73831"], RealPart(mpn: "MCP73831-2-OT", manufacturer: "Microchip")),
        (["cn3791", "mppt"], RealPart(mpn: "CN3791", manufacturer: "Consonance")),
        (["ams1117-3.3", "ams1117 3.3"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["ams1117-5", "ams1117 5"], RealPart(mpn: "AMS1117-5.0", manufacturer: "Advanced Monolithic")),
        (["ams1117"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["xc6206"], RealPart(mpn: "XC6206P332MR-G", manufacturer: "Torex")),
        (["ldo", "regulator", "3.3v", "5v regulator"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["boost", "step-up"], RealPart(mpn: "MT3608", manufacturer: "MT3608")),
        (["buck", "step-down"], RealPart(mpn: "TPS63020DSJR", manufacturer: "Texas Instruments")),
        (["usb-c", "usb type-c", "type-c"], RealPart(mpn: "USB4105-GF-A", manufacturer: "GCT")),
        (["usb-a", "usb host"], RealPart(mpn: "USB4085-GF-A", manufacturer: "GCT")),
        (["micro usb", "micro-usb"], RealPart(mpn: "10118111-0001LF", manufacturer: "Amphenol")),
        (["jst", "battery connector", "xh2"], RealPart(mpn: "B2B-XH-A", manufacturer: "JST")),
        (["pin header", "header"], RealPart(mpn: "61304021121", manufacturer: "Würth Elektronik")),
        (["fpc", "flex cable"], RealPart(mpn: "0.5mm FPC 24P", manufacturer: "Generic")),
        (["sd card slot", "tf slot", "card slot", "card socket"], RealPart(mpn: "microSD push-push socket", manufacturer: "Generic")),
        (["switch", "tactile", "button"], RealPart(mpn: "EVQ-Q2K02W", manufacturer: "Panasonic")),
        (["slide switch"], RealPart(mpn: "SS-12D00G3", manufacturer: "C&K")),
        (["rotary", "encoder", "ec11"], RealPart(mpn: "EC11E15242G4", manufacturer: "ALPS")),
        (["potentiometer", "pot", "knob"], RealPart(mpn: "RK09L1140A15K", manufacturer: "ALPS")),
        (["speaker", "8 ohm", "8Ω", "8ohm"], RealPart(mpn: "CVC-0408", manufacturer: "CUI Devices")),
        (["buzzer", "piezo"], RealPart(mpn: "KP1905G-4423", manufacturer: "CUI Devices")),
        (["max98357", "max9835", "i2s amp"], RealPart(mpn: "MAX98357AETE+T", manufacturer: "Analog Devices")),
        (["pam8403"], RealPart(mpn: "PAM8403", manufacturer: "Diodes Inc.")),
        (["pam8302"], RealPart(mpn: "PAM8302", manufacturer: "Diodes Inc.")),
        (["class-d amp", "tpa3116", "tpa3118"], RealPart(mpn: "TPA3116D2", manufacturer: "Texas Instruments")),
        (["lm386"], RealPart(mpn: "LM386N-1/NOPB", manufacturer: "Texas Instruments")),
        (["ssd1306"], RealPart(mpn: "SSD1306 128×64 OLED module", manufacturer: "Solomon Systech")),
        (["st7735", "1.8"], RealPart(mpn: "ST7735S 1.8\" TFT", manufacturer: "Sitronix")),
        (["ili9341", "2.4"], RealPart(mpn: "ILI9341 2.4\" TFT", manufacturer: "Ilitek")),
        (["sh1106"], RealPart(mpn: "SH1106 1.3\" OLED", manufacturer: "Sinopower")),
        (["ssd1351", "amoled"], RealPart(mpn: "SSD1351 4.3\" AMOLED", manufacturer: "Solomon Systech")),
        (["tft display", "lcd display", "oled display", "display module",
          "touch display", "touchscreen", "display panel"], RealPart(mpn: "Generic TFT LCD module", manufacturer: "Generic")),
        (["ov2640"], RealPart(mpn: "OV2640", manufacturer: "OmniVision")),
        (["ov5640"], RealPart(mpn: "OV5640", manufacturer: "OmniVision")),
        (["camera module", "camera"], RealPart(mpn: "OV2640 module", manufacturer: "OmniVision")),
        (["ws2812", "neopixel"], RealPart(mpn: "WS2812B-2020", manufacturer: "Worldsemi")),
        (["led", "hlmp", "diffused"], RealPart(mpn: "HLMP-1503", manufacturer: "Broadcom")),
        (["18650"], RealPart(mpn: "INR18650-26V", manufacturer: "Samsung SDI")),
        (["14500"], RealPart(mpn: "14500 Li-ion 3.6V", manufacturer: "Generic")),
        (["lipo", "li-po", "li-ion pouch", "li-ion battery", "lithium ion", "li-ion cell"], RealPart(mpn: "LiPo pouch 3.7V", manufacturer: "Generic")),
        (["18650 holder"], RealPart(mpn: "Keystone 18650 holder", manufacturer: "Keystone")),
        (["antenna", "helical", "spring"], RealPart(mpn: "2.4/5GHz PCB antenna", manufacturer: "Generic")),
        (["gsm antenna", "lte antenna", "4g antenna", "lte whip"], RealPart(mpn: "LTE whip antenna", manufacturer: "Generic")),
        (["433", "315"], RealPart(mpn: "433MHz spring antenna", manufacturer: "Generic")),
        (["hc-05", "hc05", "hc-06", "hc06"], RealPart(mpn: "HC-05 Bluetooth module", manufacturer: "Generic")),
        (["solar charge controller", "solar controller", "mppt controller"], RealPart(mpn: "CN3791 MPPT controller", manufacturer: "Consonance")),
        (["ups module", "ups board", "ups power"], RealPart(mpn: "IP5306 UPS module", manufacturer: "IP5306")),
        (["terminal block", "terminal connector", "screw terminal", "pluggable terminal", "jp1", "kf301", "kf128", "phoenix contact"], RealPart(mpn: "KF301-5.08 terminal block", manufacturer: "Chinese Generic")),
        (["pico w", "pi pico w", "pico-w board"], RealPart(mpn: "Raspberry Pi Pico W", manufacturer: "Raspberry Pi")),
        (["mg90s", "mg90", "mg996r", "ds3218", "metal gear servo"], RealPart(mpn: "MG90S metal gear servo", manufacturer: "TowerPro")),
        (["servo motor", "servo"], RealPart(mpn: "MG90S servo", manufacturer: "TowerPro")),
        (["21700 battery", "21700 cell"], RealPart(mpn: "INR21700-50E", manufacturer: "Samsung SDI")),
        (["26650 battery"], RealPart(mpn: "26650 Li-ion cell", manufacturer: "Generic")),
        (["inductor 1210", "inductor 0805", "inductor 0603", "smd inductor", "chip inductor"], RealPart(mpn: "XFL4020-102MEC", manufacturer: "Coilcraft")),
        (["gp2y1014", "sharp dust", "dust sensor gp2y"], RealPart(mpn: "GP2Y1014AU", manufacturer: "Sharp")),
        (["tps2372", "poe", "power over ethernet", "802.3af"], RealPart(mpn: "TPS2372", manufacturer: "Texas Instruments")),
        (["kcd1", "kcd2", "kcd3", "kcd4 rocker"], RealPart(mpn: "KCD1 rocker switch", manufacturer: "Generic")),
        (["arduino due", "due board"], RealPart(mpn: "Arduino Due", manufacturer: "Arduino")),
        (["3w horn", "5w horn", "30w horn", "50w horn"], RealPart(mpn: "3W horn speaker 8Ω", manufacturer: "Generic")),
        (["tmb12a05", "magnetic buzzer", "active buzzer 12mm"], RealPart(mpn: "TMB12A05", manufacturer: "CUI Devices")),
        (["dc-005", "dc005", "dc jack", "power jack", "barrel jack"], RealPart(mpn: "DC-005 barrel jack", manufacturer: "Generic")),
        (["dc-002", "dc002"], RealPart(mpn: "DC-002 barrel jack", manufacturer: "Generic")),
        (["aviation connector", "gx12", "gx16", "aviation plug", "m12 connector", "m8 connector"], RealPart(mpn: "GX16-2 aviation connector", manufacturer: "Generic")),
        (["xlr", "xlr jack", "xlr connector"], RealPart(mpn: "XLR-3 connector", manufacturer: "Generic")),
        (["tr4", "trs", "3.5mm", "6.35mm", "1/4 inch jack", "1/8 inch jack"], RealPart(mpn: "3.5mm TRS jack", manufacturer: "Generic")),
        (["rca", "rca jack", "phono jack"], RealPart(mpn: "RCA jack", manufacturer: "Generic")),
        (["banana jack", "banana plug", "4mm banana"], RealPart(mpn: "Banana jack 4mm", manufacturer: "Generic")),
        (["speaker terminal", "spring terminal"], RealPart(mpn: "Spring terminal 2-pin", manufacturer: "Generic")),
        (["screw terminal"], RealPart(mpn: "KF301-5.08 terminal block", manufacturer: "Chinese Generic")),
        (["heat sink", "heatsink", "to-220 heatsink", "sot-223 heatsink", "sk104"], RealPart(mpn: "TO-220 heatsink", manufacturer: "Aavid")),
        (["thermal pad", "thermal interface"], RealPart(mpn: "Thermal pad 1mm", manufacturer: "Generic")),
        (["standoff", "m2 standoff", "m3 standoff", "pcb standoff", "spacer"], RealPart(mpn: "M3 brass standoff", manufacturer: "Generic")),
        (["pogo pin", "pogo pins"], RealPart(mpn: "Pogo pin P75-A", manufacturer: "C&K")),
        (["magnetic connector", "magnetic pogo"], RealPart(mpn: "Magnetic pogo connector", manufacturer: "Generic")),
        (["soic socket", "soic clip", "test clip", "ic clip"], RealPart(mpn: "SOIC-8 test clip", manufacturer: "Generic")),
        (["dip socket", "dip-28 socket", "dip socket"], RealPart(mpn: "DIP-28 socket", manufacturer: "Generic")),
        (["to-92 socket", "transistor socket"], RealPart(mpn: "TO-92 socket", manufacturer: "Generic")),
        (["zip socket", "plcc socket"], RealPart(mpn: "PLCC socket", manufacturer: "Generic")),
        (["usb panel mount", "panel mount usb", "chassis usb"], RealPart(mpn: "USB-C panel mount", manufacturer: "Generic")),
        (["board mount usb", "usb board mount"], RealPart(mpn: "USB-C board mount", manufacturer: "GCT")),
        (["usb b", "usb type-b", "type b usb"], RealPart(mpn: "USB-B receptacle", manufacturer: "Generic")),
        (["usb micro", "micro usb", "micro-usb"], RealPart(mpn: "10118111-0001LF", manufacturer: "Amphenol")),
        (["lighting", "led strip", "5050 led", "3528 led", "2835 led", "cob led", "rgb strip"], RealPart(mpn: "5050 RGB LED strip", manufacturer: "Generic")),
        (["ws2815", "sk6812", "apa102"], RealPart(mpn: "WS2812B-2020", manufacturer: "Worldsemi")),
        (["rgb led", "rgb led module", "addressable led"], RealPart(mpn: "WS2812B-2020", manufacturer: "Worldsemi")),
        (["uv led", "ultraviolet led"], RealPart(mpn: "365nm UV LED", manufacturer: "Generic")),
        (["infrared led", "ir led", "940nm", "850nm"], RealPart(mpn: "940nm IR LED", manufacturer: "Generic")),
        (["green led", "red led", "blue led", "yellow led", "white led", "amber led"], RealPart(mpn: "HLMP-1503", manufacturer: "Broadcom")),
        (["indicator led", "status led"], RealPart(mpn: "HLMP-1503", manufacturer: "Broadcom")),
        (["circuit board", "pcb", "printed circuit", "bare pcb"], RealPart(mpn: "2-layer FR4 PCB", manufacturer: "Generic")),
        (["enclosure", "case", "housing", "project box", "junction box"], RealPart(mpn: "ABS project enclosure", manufacturer: "Generic")),
        (["DIN rail", "din mount"], RealPart(mpn: "DIN rail mount", manufacturer: "Generic")),
        (["cable", "wire harness", "jumper wire", "dupont", "hookup wire"], RealPart(mpn: "22AWG hookup wire", manufacturer: "Generic")),
        (["ribbon cable", "idc cable"], RealPart(mpn: "IDC ribbon cable 10P", manufacturer: "Generic")),
        (["sd card", "microsd", "tf card", "sdhc", "sdxc"], RealPart(mpn: "microSDHC 16GB Class10", manufacturer: "SanDisk")),
        (["sd module", "sd card module"], RealPart(mpn: "microSDHC module", manufacturer: "Generic")),
        (["breadboard", "solderless board"], RealPart(mpn: "Breadboard 830 tie-points", manufacturer: "Generic")),
        (["perfboard", "veroboard"], RealPart(mpn: "Perfboard 5×7cm", manufacturer: "Generic")),
        (["terminal block 2p", "2-pin terminal"], RealPart(mpn: "KF301-5.08 2P", manufacturer: "Chinese Generic")),
        (["3.3v ldo"], RealPart(mpn: "AMS1117-3.3", manufacturer: "Advanced Monolithic")),
        (["5v ldo"], RealPart(mpn: "AMS1117-5.0", manufacturer: "Advanced Monolithic")),
        (["1.8v ldo", "1.2v ldo"], RealPart(mpn: "AMS1117-1.8", manufacturer: "Advanced Monolithic")),
        (["solar panel", "pv panel", "photovoltaic"], RealPart(mpn: "6V 1W solar panel", manufacturer: "Generic")),
        (["charger module", "tp4056 module", "tp4056 board"], RealPart(mpn: "TP4056 module", manufacturer: "Generic")),
        (["boost module", "mt3608 module"], RealPart(mpn: "MT3608 boost module", manufacturer: "Generic")),
        (["buck module", "lm2596 module"], RealPart(mpn: "LM2596 buck module", manufacturer: "Generic")),
        (["relay module", "srh-", "songle"], RealPart(mpn: "SRD-05VDC-SL-C relay module", manufacturer: "Generic")),
        (["motor driver module", "l298n", "l293d module", "tb6612 module"], RealPart(mpn: "L298N module", manufacturer: "STMicroelectronics")),
        (["power supply", "psu", "bench supply", "5v psu", "12v psu", "24v psu"], RealPart(mpn: "5V 2A power supply", manufacturer: "Generic")),
        (["usb power bank", "power bank module"], RealPart(mpn: "IP5306 power bank module", manufacturer: "IP5306")),
        (["voltage divider", "resistor divider"], RealPart(mpn: "Resistor divider network", manufacturer: "Generic")),
        (["capacitor", "cap ", "electrolytic cap", "mlcc cap", "tantalum cap", "film cap", "ceramic cap"], RealPart(mpn: "MLCC capacitor", manufacturer: "Murata")),
        (["resistor", "res ", "chip resistor", "through hole resistor", "carbon resistor"], RealPart(mpn: "RC0603FR-0710KL", manufacturer: "Yageo")),
        (["inductor", "coil", "choke", "torroid", "toroid"], RealPart(mpn: "XFL4020-102MEC", manufacturer: "Coilcraft")),
        (["transformer", "power transformer", "flyback", "audio transformer"], RealPart(mpn: "EI-30 transformer", manufacturer: "Generic")),
        (["varistor", "mov", "surge protector"], RealPart(mpn: "14D471K MOV", manufacturer: "Generic")),
        (["gas tube", "gdt", "spark gap"], RealPart(mpn: "GDT 2R500", manufacturer: "Generic")),
        (["filter", "pi filter", "lc filter", "emi filter"], RealPart(mpn: "EMI filter module", manufacturer: "Generic")),
        (["charger ic", "charging ic"], RealPart(mpn: "TP4056", manufacturer: "TP4056")),
        (["battery management", "bms", "bms board"], RealPart(mpn: "1S BMS board", manufacturer: "Generic")),
        (["battery pack", "li-ion pack", "battery module"], RealPart(mpn: "18650 battery pack", manufacturer: "Generic")),
        (["solar", "pv", "photovoltaic", "solar cell"], RealPart(mpn: "6V 1W solar panel", manufacturer: "Generic")),
        (["wind turbine", "wind generator"], RealPart(mpn: "12V wind generator", manufacturer: "Generic")),
        (["hydro generator", "water turbine"], RealPart(mpn: "5V hydro generator", manufacturer: "Generic")),
        (["peltier", "thermoelectric", "te cooler"], RealPart(mpn: "TEC1-12706 Peltier", manufacturer: "Generic")),
        (["heater", "heating element", "flexi heater", "kapton heater"], RealPart(mpn: "Polyimide flex heater", manufacturer: "Generic")),
        (["fan 5v", "cooling fan 5v"], RealPart(mpn: "4028 brushless fan 5V", manufacturer: "Generic")),
        (["fan 12v", "cooling fan 12v"], RealPart(mpn: "4028 brushless fan 12V", manufacturer: "Generic")),
        (["water pump", "submersible pump", "diaphragm pump"], RealPart(mpn: "12V diaphragm pump", manufacturer: "Generic")),
        (["air pump", "aquarium pump"], RealPart(mpn: "USB air pump", manufacturer: "Generic")),
        (["servo", "sg90", "mg90s", "mg996r"], RealPart(mpn: "MG90S servo", manufacturer: "TowerPro")),
        (["stepper motor", "nema17", "nema 17", "nema23", "28byj"], RealPart(mpn: "NEMA17 stepper", manufacturer: "Generic")),
        (["dc motor", "brushed motor", "gear motor"], RealPart(mpn: "N20 gearmotor 12V", manufacturer: "Generic")),
        (["brushless motor", "bldc motor"], RealPart(mpn: "2208 BLDC motor", manufacturer: "Generic")),
        (["actuator", "linear actuator", "servo actuator"], RealPart(mpn: "PA-14P linear actuator", manufacturer: "Generic")),
        (["solenoid", "electromagnet", "push solenoid"], RealPart(mpn: "5V push-pull solenoid", manufacturer: "Generic")),
        (["valve", "solenoid valve", "water valve"], RealPart(mpn: "12V solenoid valve", manufacturer: "Generic")),
        (["lock", "solenoid lock", "magnetic lock"], RealPart(mpn: "12V solenoid lock", manufacturer: "Generic")),
        (["door strike", "electric strike"], RealPart(mpn: "12V electric strike", manufacturer: "Generic")),
        (["pet door", "automatic door"], RealPart(mpn: "Automatic pet door", manufacturer: "Generic")),
        (["servo tester", "esc tester"], RealPart(mpn: "Servo tester", manufacturer: "Generic")),
        (["motor controller", "speed controller", "h-bridge"], RealPart(mpn: "L298N H-bridge", manufacturer: "STMicroelectronics")),
        (["i2c expander", "i2c extender"], RealPart(mpn: "PCF8574", manufacturer: "NXP")),
        (["spi expander", "spi extender"], RealPart(mpn: "MCP23S17", manufacturer: "Microchip")),
        (["ecg", "ecg sensor", "heart monitor"], RealPart(mpn: "AD8232 ECG module", manufacturer: "SparkFun")),
        (["radar", "mmwave", "mm-wave", "radar sensor"], RealPart(mpn: "LD2410 mmWave radar", manufacturer: "HiLink")),
        (["tof", "time of flight", "tof sensor"], RealPart(mpn: "VL53L1X ToF", manufacturer: "STMicroelectronics")),
        (["heartbeat", "heart rate", "pulse sensor"], RealPart(mpn: "MAX30102", manufacturer: "Analog Devices")),
        (["ppg", "ppg sensor"], RealPart(mpn: "MAX30101", manufacturer: "Analog Devices")),
        (["emg", "emg sensor", "muscle sensor"], RealPart(mpn: "EMG sensor module", manufacturer: "Generic")),
        (["rtd", "pt100", "pt1000", "rtd sensor"], RealPart(mpn: "MAX31865 RTD", manufacturer: "Analog Devices")),
        (["voltage sensor", "voltage monitor", "voltage measurement"], RealPart(mpn: "INA219", manufacturer: "Texas Instruments")),
        (["uart", "usb uart", "serial bridge"], RealPart(mpn: "CH340G", manufacturer: "WCH")),
        (["crypto", "crypto chip", "secure chip"], RealPart(mpn: "ATECC608A-TNGTLS", manufacturer: "Microchip")),
        (["timer", "timer ic", "555 timer"], RealPart(mpn: "NE555P", manufacturer: "Texas Instruments")),
        (["frequency counter", "freq counter"], RealPart(mpn: "74HC4040 frequency divider", manufacturer: "Nexperia")),
        (["lora", "lorawan node"], RealPart(mpn: "Ra-02", manufacturer: "Ai-Thinker")),
        (["din rail", "din mount"], RealPart(mpn: "DIN rail mount", manufacturer: "Generic")),
    ]

    /// Best catalog entry = the LONGEST keyword found in the name. This
    /// makes specific parts beat generic ones regardless of table order:
    /// "esp32c6" > "esp32", "sd card slot" > "sd card", "infrared led" > "led",
    /// "class d amplifier" > "amplifier". Ties keep table order.
    /// Keys ≥6 chars also match against a compact (alnum-only) name, so
    /// "ESP32-S3", "esp32 s3" and "ESP32S3" all hit "esp32-s3"-family parts.
    static func match(_ name: String) -> RealPart? {
        // User-defined custom parts take precedence over built-ins.
        if let c = CustomPartsStore.shared.match(name) {
            return RealPart(mpn: c.mpn, manufacturer: c.manufacturer)
        }
        let lower = name.lowercased()
        let n = " " + lower + " "
        let compact = lower.filter { $0.isLetter || $0.isNumber }
        var best: RealPart? = nil
        var bestLen = 0
        for entry in table + extensionTable + megaTable {
            for key in entry.keys {
                let hit = n.contains(key) ||
                    (key.count >= 6 && compact.contains(key.filter { $0.isLetter || $0.isNumber }))
                if hit && key.count > bestLen {
                    best = entry.part
                    bestLen = key.count
                }
            }
        }
        return best
    }

    // MARK: - Passive MPN generation (real manufacturer formats)

    /// Resistor value code in Yageo RC####FR-07XXXXL style
    /// ("10K", "4K7", "1K0", "470R", "2M2"…).
    private static func resistorCode(_ valueText: String) -> String? {
        // Normalize: "10k"→"10k", "4.7K"→"4.7k", "1M"→"1m", "470"→"470"
        let cleaned = valueText.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "ohm", with: "")
            .replacingOccurrences(of: "ω", with: "")
            .replacingOccurrences(of: "Ω", with: "")
            .replacingOccurrences(of: "r", with: "")
        let numEnd = cleaned.firstIndex(where: { !$0.isNumber && $0 != "." }) ?? cleaned.endIndex
        guard let mantissa = Double(cleaned[..<numEnd]) else { return nil }
        let suffix = String(cleaned[numEnd...])
        var ohms = mantissa
        if suffix.hasPrefix("k") { ohms *= 1e3 }
        else if suffix.hasPrefix("m") { ohms *= 1e6 }   // "m"/"meg" → mega (milliohm never appears)
        guard ohms >= 1 else { return nil }              // sub-ohm values unsupported

        // Pick unit R/K/M so mantissa lands in a compact range.
        let (unit, scale): (String, Double) =
            ohms >= 1e6 ? ("M", 1e6) : (ohms >= 1e3 ? ("K", 1e3) : ("R", 1.0))
        let m = ohms / scale
        // Yageo marking convention: the unit letter replaces the decimal
        // point — "4K7"=4.7k, "1K0"=1k, "2M2"=2.2M; integers ≥10 stay plain
        // ("10K","47K","100K","470R","22R").
        let sig3 = String(format: "%.3g", m)              // "10","4.7","1","470","22","2.2"
        if sig3.contains(".") {
            let parts = sig3.split(separator: ".")
            return String(parts[0]) + unit + String(parts[1])   // "4K7","2M2"
        }
        return m < 10 ? sig3 + unit + "0" : sig3 + unit         // "1K0" / "10K"
    }

    /// Package code → Yageo size segment.
    private static func packageCode(_ name: String) -> String? {
        let n = name.lowercased()
        if n.contains("0402") { return "RC0402FR-07" }
        if n.contains("0603") { return "RC0603FR-07" }
        if n.contains("0805") { return "RC0805FR-07" }
        if n.contains("1206") { return "RC1206FR-07" }
        if n.contains("1210") { return "RC1210FR-07" }
        return nil
    }

    /// Murata GRM code for common ceramic cap values (pF code).
    private static func capCode(_ valueText: String) -> String? {
        let table: [String: String] = [
            "10pf": "100", "22pf": "220", "33pf": "330", "47pf": "470",
            "68pf": "680", "100pf": "101", "150pf": "151", "220pf": "221",
            "330pf": "331", "470pf": "471", "680pf": "681", "1nf": "102",
            "1.5nf": "152", "2.2nf": "222", "3.3nf": "332", "4.7nf": "472",
            "10nf": "103", "22nf": "223", "33nf": "332", "47nf": "473",
            "100nf": "104", "150nf": "154", "220nf": "224", "470nf": "474",
            "1uf": "105", "1.0uf": "105", "2.2uf": "225", "4.7uf": "475",
            "10uf": "106", "22uf": "226", "47uf": "476", "100uf": "107",
        ]
        let key = valueText.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "µ", with: "u")
            .replacingOccurrences(of: "μ", with: "u")
        return table[key]
    }

    /// Real-format MPN for a passive, or nil when we can't format it.
    static func passiveMPN(name: String) -> String? {
        let n = name.lowercased()
        let pkg = packageCode(name)
        // Any IPC-sized part carrying a numeric value is a passive; decide
        // resistor vs capacitor by unit letters (f→cap, h→inductor skipped).
        let isInductor = n.contains("inductor") || n.contains(" mh") ||
                         n.contains("uh") || n.contains("µh")
        let isResistor = n.contains("resistor") || n.contains("res ") ||
                         n.contains(" ohm") || n.contains("ω") ||
                         n.range(of: #"\d+\s*(k|meg|m)?\s*(ω|ohm|r)\b"#,
                                 options: .regularExpression) != nil
        // Bare "10k … (0603)" without the word resistor still resolves here.
        let looksResistive = !isInductor &&
            n.range(of: #"\d+(\.\d+)?\s*(k|meg|m)?\s*(ω|ohm|r)?\b"#,
                    options: .regularExpression) != nil &&
            !n.contains("pf") && !n.contains("nf") && !n.contains("uf") &&
            !n.contains("µf") && !n.contains("ff")
        if let pkg = pkg, isResistor || looksResistive {
            // value text = leading number+suffix token
            if let m = n.range(of: #"\d+(\.\d+)?\s*(k|meg|m|g)?\s*(ω|ohm|r)?"#,
                               options: .regularExpression) {
                let vtext = String(n[m])
                if let code = resistorCode(vtext) {
                    return pkg + code + "L"   // e.g. RC0603FR-0710KL
                }
            }
        }
        // Capacitors: ceramic MLCC in Murata GRM format. Aluminum
        // electrolytics are a different construction — leave them alone.
        let isElectrolytic = n.contains("electrolytic") || n.contains("aluminum") ||
                             n.contains("aluminium") || n.contains(" can") ||
                             n.contains("tantalum")
        let isCap = !isElectrolytic &&
                    (n.contains("capacitor") || n.contains("cap ") || n.contains("mlcc") ||
                     n.contains("pf") || n.contains("nf") || n.contains("uf") ||
                     n.contains("µf") || n.contains("ff"))
        if isCap {
            let m = n.range(of: #"\d+(\.\d+)?\s*(pf|nf|uf|µf|μf|ff)"#,
                            options: .regularExpression)
            if let r = m {
                let vtext = String(n[r])
                    .replacingOccurrences(of: "µ", with: "u")
                    .replacingOccurrences(of: "μ", with: "u")
                    .replacingOccurrences(of: " ", with: "")
                if let code = capCode(vtext) {
                    let size = n.contains("0402") ? "GRM155" :
                               n.contains("0805") ? "GRM21" :
                               n.contains("1206") || n.contains("1210") ? "GRM31" : "GRM188"
                    // GRM{size}R71{volt} {code}KA93D — 50V X7R "H"
                    return "\(size)R71H\(code)KA93D"
                }
            }
        }
        return nil
    }

    /// Search every catalog entry (built-in + custom) for a query.
    /// Matches keywords, MPNs, and manufacturer names.
    static func search(_ query: String) -> [(keys: [String], part: RealPart, custom: Bool)] {
        let q = query.lowercased()
        var out: [(keys: [String], part: RealPart, custom: Bool)] = []
        var seen = Set<String>()
        for e in table + extensionTable + megaTable {
            let hitKey = e.keys.contains { $0.contains(q) }
            let hitMeta = e.part.mpn.lowercased().contains(q) ||
                          e.part.manufacturer.lowercased().contains(q)
            if hitKey || hitMeta, seen.insert(e.part.mpn).inserted {
                out.append((e.keys, e.part, false))
            }
        }
        for c in CustomPartsStore.shared.parts where
            c.name.lowercased().contains(q) || c.mpn.lowercased().contains(q) ||
            c.manufacturer.lowercased().contains(q) || c.keys.contains(where: { $0.contains(q) }) {
            out.append(([c.name], RealPart(mpn: c.mpn, manufacturer: c.manufacturer), true))
        }
        return out
    }

    /// Offline element discovery (E1-lite): multi-term AND-scored search
    /// over built-in catalog + custom parts. Each query term must hit at
    /// least one key/MPN/manufacturer; score = terms matched. Deterministic:
    /// ties break on MPN. Custom parts rank above built-ins on equal score.
    static func discover(_ query: String)
        -> [(part: RealPart, custom: Bool, score: Int, keys: [String])] {
        let terms = query.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init).filter { $0.count > 1 }
        guard !terms.isEmpty else { return [] }
        var best: [String: (part: RealPart, custom: Bool, score: Int,
                             keys: [String])] = [:]
        func consider(_ part: RealPart, _ custom: Bool, _ keys: [String]) {
            let haystacks = keys + [part.mpn.lowercased(),
                                    part.manufacturer.lowercased()]
            var score = 0
            for term in terms where haystacks.contains(where: {
                $0.contains(term) }) { score += 1 }
            guard score > 0 else { return }   // ≥1 term must hit; more = better
            let cur = best[part.mpn]
            if cur == nil || score > cur!.score ||
               (score == cur!.score && custom && !cur!.custom) {
                best[part.mpn] = (part, custom, score, keys)
            }
        }
        for e in table + extensionTable + megaTable {
            consider(e.part, false, e.keys)
        }
        for c in CustomPartsStore.shared.parts {
            consider(RealPart(mpn: c.mpn, manufacturer: c.manufacturer),
                     true, [c.name.lowercased()] + c.keys)
        }
        return best.values.sorted {
            $0.score != $1.score ? $0.score > $1.score : $0.part.mpn < $1.part.mpn
        }
    }
}

// MARK: - Custom user-defined parts
//
// Users can register their own real components (exact MPN, manufacturer,
// footprint) via chat. They persist in UserDefaults and take precedence
// over built-in catalog entries during match().

struct CustomPart: Codable {
    var name: String          // display name / primary keyword
    var mpn: String           // real manufacturer part number
    var manufacturer: String
    var widthMM: Double       // footprint width (mm)
    var heightMM: Double      // footprint length (mm)
    var kind: String          // ic/radio/sensor/connector/display/battery/passive
    var keys: [String]        // lowercase match keywords
}

final class CustomPartsStore {
    static let shared = CustomPartsStore()
    private let defaultsKey = "silli.customParts"
    private(set) var parts: [CustomPart] = []

    private init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let arr = try? JSONDecoder().decode([CustomPart].self, from: data)
        else { parts = []; return }
        parts = arr
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(parts), forKey: defaultsKey)
    }

    /// Keywords for a name: full phrase + each word ≥4 chars.
    static func keys(for name: String) -> [String] {
        var ks = [name.lowercased()]
        for w in name.lowercased().split(separator: " ") where w.count >= 4 {
            let k = String(w)
            if !ks.contains(k) { ks.append(k) }
        }
        return ks
    }

    func add(_ p: CustomPart) {
        parts.removeAll { $0.name.caseInsensitiveCompare(p.name) == .orderedSame }
        parts.append(p)
        save()
    }

    @discardableResult
    func remove(matching query: String) -> CustomPart? {
        let q = query.lowercased()
        guard let i = parts.firstIndex(where: {
            $0.name.lowercased().contains(q) || $0.mpn.lowercased().contains(q) ||
            $0.keys.contains { $0.contains(q) }
        }) else { return nil }
        let p = parts.remove(at: i)
        save()
        return p
    }

    /// Longest-key-wins match, same semantics as RealPartsCatalog.match.
    func match(_ name: String) -> CustomPart? {
        let lower = name.lowercased()
        let n = " " + lower + " "
        let compact = lower.filter { $0.isLetter || $0.isNumber }
        var best: CustomPart? = nil
        var bestLen = 0
        for p in parts {
            for key in p.keys {
                let hit = n.contains(key) ||
                    (key.count >= 6 && compact.contains(key.filter { $0.isLetter || $0.isNumber }))
                if hit && key.count > bestLen { best = p; bestLen = key.count }
            }
        }
        return best
    }

    func spec(for name: String) -> CustomPart? { match(name) }
}
