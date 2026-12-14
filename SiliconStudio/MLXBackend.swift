import Foundation
import AppKit

/// MLX backend: runs silli's reasoning on a local MLX model served by
/// `mlx_lm.server` (Apple Silicon). The endpoint looks like `mlx://` and
/// `model` carries an HF repo id (e.g. "mlx-community/Qwen2.5-3B-Instruct-4bit")
/// or a local model directory path.
///
/// The server exposes an OpenAI-compatible API at
/// http://127.0.0.1:<port>/v1/chat/completions, so once it is up the
/// orchestrator uses the same request path as any other endpoint.
enum MLXBackend {

    /// Ports tried in order: reuse a matching server, else spawn on the
    /// first free one. Keeps clear of other local LLM servers.
    static let portCandidates = Array(8080...8085)
    static let chatPath = "/v1/chat/completions"

    /// Candidate locations for the mlx_lm.server console script.
    static func binaryCandidates() -> [String] {
        var urls = [
            "/opt/homebrew/bin/mlx_lm.server",
            "/usr/local/bin/mlx_lm.server",
            NSHomeDirectory() + "/.local/bin/mlx_lm.server",
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for dir in path.split(separator: ":") {
                urls.append(String(dir) + "/mlx_lm.server")
            }
        }
        return urls
    }

    static func locateBinary() -> String? {
        binaryCandidates().first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    static func chatCompletionsURL(port: Int) -> URL? {
        URL(string: "http://127.0.0.1:\(port)\(chatPath)")
    }

    /// Returns the model id the server on `port` is serving, or nil when
    /// nothing is answering / the payload is unparseable.
    static func servedModel(port: Int) async -> String? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/v1/models") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 2)
        req.httpMethod = "GET"
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let data0 = json["data"] as? [[String: Any]] else { return nil }
        return data0.first?["id"] as? String
    }

    /// True when `port` answers /v1/models with a model matching `model`.
    /// Matches on basename so "mlx-community/Qwen2.5-3B-Instruct-4bit"
    /// matches a server reporting the same repo id or local path tail.
    static func isServing(model: String, port: Int) async -> Bool {
        guard let served = await servedModel(port: port) else { return false }
        let want = (model as NSString).lastPathComponent.lowercased()
        let got = (served as NSString).lastPathComponent.lowercased()
        return served.lowercased().contains(want) || got == want ||
               served.lowercased() == model.lowercased()
    }

    /// Ensures an mlx_lm.server for `model` is running and returns the
    /// chat-completions URL to POST to.
    ///
    /// Order: (1) reuse a server already serving this model on any
    /// candidate port; (2) spawn `mlx_lm.server --model …` on the first
    /// port with no server; (3) throw a typed error.
    @discardableResult
    static func ensureServer(model: String,
                             timeoutSeconds: TimeInterval = 600) async throws -> URL {
        for port in portCandidates where await isServing(model: model, port: port) {
            if let url = chatCompletionsURL(port: port) { return url }
        }
        guard let binary = locateBinary() else {
            throw MLXError.serverNotFound
        }
        guard let port = await firstFreePort() else {
            throw MLXError.allPortsBusy
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["--model", model, "--host", "127.0.0.1",
                             "--port", String(port)]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        serverProcess = process
        serverPort = port
        installShutdownObserver()

        // First launch may download weights from HuggingFace — allow a
        // generous window, then poll every 2s.
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline {
            if process.isRunning == false {
                throw MLXError.serverExited
            }
            if await isServing(model: model, port: port),
               let url = chatCompletionsURL(port: port) {
                return url
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        process.terminate()
        throw MLXError.serverTimeout
    }

    /// First candidate port with no mlx server answering.
    private static func firstFreePort() async -> Int? {
        for port in portCandidates where await servedModel(port: port) == nil {
            return port
        }
        return nil
    }

    /// Terminates the server process this process spawned, if any.
    /// Safe to call when nothing was spawned or the server was reused.
    static func shutdown() {
        serverProcess?.terminate()
        serverProcess = nil
        serverPort = nil
    }

    /// The port our spawned server is on (nil when reused or not running).
    private(set) static var serverPort: Int?
    private static var serverProcess: Process?
    private static var shutdownObserver: NSObjectProtocol?

    /// Kills the spawned server when the app terminates so we don't leak
    /// a model-loaded process. Registered once, lazily.
    private static func installShutdownObserver() {
        guard shutdownObserver == nil else { return }
        shutdownObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { _ in
            MLXBackend.shutdown()
        }
    }
}

enum MLXError: LocalizedError {
    case serverNotFound
    case serverExited
    case serverTimeout
    case allPortsBusy

    var errorDescription: String? {
        switch self {
        case .serverNotFound:
            return "mlx_lm.server not found — install with `uv tool install mlx-lm` " +
                   "or `pip install mlx-lm`, then retry."
        case .serverExited:
            return "mlx_lm.server exited during startup — check the model id/path."
        case .serverTimeout:
            return "mlx_lm.server did not become ready in time " +
                   "(first run may be downloading weights)."
        case .allPortsBusy:
            return "Ports 8080–8085 are all serving other MLX models — " +
                   "stop one or free a port."
        }
    }
}
