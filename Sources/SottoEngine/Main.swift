import FluidAudio
import Foundation
import SottoCore

@main
struct Engine {
    static func send(_ reply: Reply) {
        guard var data = try? JSONEncoder().encode(reply) else { return }
        data.append(10)
        FileHandle.standardOutput.write(data)
    }

    static func main() async {
        guard CommandLine.arguments.count == 2 else { return }
        let store = ModelStore(directory: URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory))
        var recognizer: AsrManager?
        let input = FileHandle.standardInput
        // Each request starts with a byte count. Only an explicit zero requests installation.
        while true {
            let header = input.readData(ofLength: 4)
            guard header.count == 4 else { return }
            let count = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            guard count <= 16_000 * 4 * 601, count.isMultiple(of: 4) else { return }
            let pcm = input.readData(ofLength: count)
            guard pcm.count == count else { return }
            do {
                if count == 0 { try await store.install() }
                if recognizer == nil {
                    let models = try AsrModels.loadLocal(from: store.directory, version: .v3)
                    recognizer = AsrManager(models: models)
                }
                guard count > 0, let recognizer else {
                    send(Reply(text: ""))
                    continue
                }
                var state = try TdtDecoderState()
                let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                let result = try await recognizer.transcribe(samples, decoderState: &state)
                send(Reply(text: result.text))
            } catch {
                send(Reply(error: error.localizedDescription))
            }
        }
    }
}
