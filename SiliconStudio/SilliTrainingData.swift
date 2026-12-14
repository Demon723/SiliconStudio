import Foundation

/// Exports prompt → AIHardwareSpec JSONL training pairs for fine-tuning
/// a local MLX model into "silli". Uses the deterministic offline
/// synthesizer as the teacher: same prompt always yields the same spec,
/// so the dataset is reproducible and free of LLM noise.
///
/// Output format is mlx-lm chat JSONL:
///   {"messages":[{"role":"system",...},{"role":"user",...},{"role":"assistant",...}]}
enum SilliTrainingData {

    /// Deterministic prompt corpus: device nouns × MCU families × feature
    /// bundles, seeded-shuffled so coverage is broad but reproducible.
    static func corpus() -> [String] {
        let devices = [
            "weather station", "environmental monitor", "gps tracker",
            "smart button", "robot controller", "data logger",
            "security camera", "fitness tracker", "industrial sensor node",
            "portable radio", "smart display", "battery monitor",
            "soil sensor", "air quality monitor", "pet feeder",
            "smart lock", "water quality sensor", "noise monitor",
        ]
        let mcus = [
            "esp32-s3", "arduino uno", "rp2040", "nrf52832", "stm32",
            "esp32 classic", "esp8266 nodemcu", "rp2350",
        ]
        let features = [
            "lora radio", "wifi", "ble", "gps", "camera", "temperature sensor",
            "accelerometer", "gyroscope", "microphone", "speaker",
            "sd card", "motor driver", "servo", "ethernet", "barometer",
            "ambient light sensor", "oled display", "touchscreen",
            "battery", "usb-c charging", "ai accelerator", "nfc",
            "ultrasonic sensor", "ir receiver", "relay", "fan controller",
            "stepper motor", "current sensor", "magnetometer",
        ]
        // Deterministic LCG so corpus() is stable across runs/platforms.
        var seed: UInt64 = 0x5eed_5eed_5eed_5eed
        func next(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }

        var prompts = Set<String>()
        // Single-feature prompts: every feature alone on every other device.
        for d in devices {
            for f in features {
                prompts.insert("\(d) with \(f)")
                prompts.insert("\(d) with \(f) and battery")
            }
        }
        // MCU-anchored prompts.
        for m in mcus {
            for d in devices {
                prompts.insert("\(m) based \(d)")
            }
        }
        // Multi-feature bundles: seeded sampling for combinatorial coverage.
        for _ in 0..<1200 {
            let d = devices[next(devices.count)]
            let m = mcus[next(mcus.count)]
            let k = 2 + next(3)   // 2–4 features
            var picked = Set<String>()
            while picked.count < k { picked.insert(features[next(features.count)]) }
            prompts.insert("\(m) \(d) with " + picked.sorted().joined(separator: ", "))
        }
        return prompts.sorted()
    }

    /// Writes chat-format JSONL: one line per prompt, assistant content is
    /// the spec JSON the offline synthesizer produces for that prompt.
    /// Returns the number of examples written.
    @MainActor
    static func exportJSONL(to url: URL, limit: Int = 0) async throws -> Int {
        let all = corpus()
        let prompts = limit > 0 ? Array(all.prefix(limit)) : all
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var lines: [String] = []
        lines.reserveCapacity(prompts.count)
        for prompt in prompts {
            let spec = AIHardwareOrchestrator.synthesize(prompt: prompt)
            guard let specData = try? encoder.encode(spec),
                  let specText = String(data: specData, encoding: .utf8) else {
                continue
            }
            let line: [String: Any] = [
                "messages": [
                    ["role": "system", "content": AIHardwareOrchestrator.architectBasePrompt],
                    ["role": "user", "content": prompt],
                    ["role": "assistant", "content": specText],
                ]
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: line),
                  let text = String(data: data, encoding: .utf8) else { continue }
            lines.append(text)
        }
        try lines.joined(separator: "\n").write(to: url,
                                                atomically: true,
                                                encoding: .utf8)
        return lines.count
    }
}
