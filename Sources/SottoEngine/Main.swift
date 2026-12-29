import Darwin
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

    // Fill the model input directly so long takes don’t need a second full copy in the helper.
    private static func readSamples(_ bytes: Int) throws -> [Float] {
        try Array(unsafeUninitializedCapacity: bytes / MemoryLayout<Float>.size) { samples, count in
            let buffer = UnsafeMutableRawBufferPointer(samples)
            var offset = 0
            while offset < bytes {
                let read = Darwin.read(STDIN_FILENO, buffer.baseAddress! + offset, bytes - offset)
                if read < 0 && errno == EINTR { continue }
                guard read > 0 else { throw CocoaError(.fileReadUnknown) }
                offset += read
            }
            count = samples.count
        }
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
            let request = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            let count = request == .max ? 0 : Int(request)
            guard count <= 16_000 * 4 * 601, count.isMultiple(of: 4),
                  let samples = try? readSamples(count) else { return }
            do {
                if request == 0 { try await store.install() }
                if recognizer == nil {
                    let models = try AsrModels.loadLocal(from: store.directory, version: .v3)
                    recognizer = AsrManager(models: models)
                }
                guard count > 0, let recognizer else {
                    send(Reply(text: ""))
                    continue
                }
                var state = try TdtDecoderState()
                let result = try await recognizer.transcribe(samples, decoderState: &state)
                send(Reply(text: result.text))
            } catch {
                send(Reply(error: error.localizedDescription))
            }
        }
    }
}
