import Foundation

// Exports silli training data: prompt → AIHardwareSpec JSONL for MLX
// fine-tuning. Usage: sillitrain <output.jsonl> [limit]
// The corpus comes from SilliTrainingData.corpus() and labels are
// produced by the deterministic offline synthesizer (the teacher).

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: sillitrain <output.jsonl> [limit]\n".data(using: .utf8)!)
    exit(2)
}
let outURL = URL(fileURLWithPath: args[1])
let limit = args.count > 2 ? Int(args[2]) ?? 0 : 0

do {
    let count = try await SilliTrainingData.exportJSONL(to: outURL, limit: limit)
    print("wrote \(count) examples → \(outURL.path)")
} catch {
    FileHandle.standardError.write("export failed: \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
}
