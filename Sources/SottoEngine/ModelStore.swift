import CryptoKit
import Foundation
import SottoCore

struct ModelStore {
    struct Asset {
        let path: String
        let bytes: Int64
        let sha256: String

        func valid(_ url: URL) throws -> Bool {
            guard let file = try? FileHandle(forReadingFrom: url) else { return false }
            defer { try? file.close() }
            var hash = SHA256()
            while let data = try file.read(upToCount: 1 << 20), !data.isEmpty {
                hash.update(data: data)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined() == sha256
        }
    }

    let directory: URL

    func install() async throws {
        var completed: Int64 = 0
        let total = Self.files.reduce(Int64.zero) { $0 + $1.bytes }
        for asset in Self.files {
            let target = directory.appending(path: asset.path)
            if try !asset.valid(target) {
                let manager = FileManager.default
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                let url = URL(string: "https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/resolve/\(Self.revision)/\(asset.path)")!
                let temp = try await Meter(offset: completed, total: total).fetch(url)
                defer { try? manager.removeItem(at: temp) }
                guard try asset.valid(temp) else { throw URLError(.cannotDecodeContentData) }
                if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
                try manager.moveItem(at: temp, to: target)
            }
            completed += asset.bytes
            Engine.send(Reply(progress: Double(completed) / Double(total)))
        }
    }

    private final class Meter: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
        // Set before resume, then accessed only on URLSession's serial delegate queue.
        private var continuation: CheckedContinuation<URL, Error>?
        func fetch(_ url: URL) async throws -> URL {
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            return try await withCheckedThrowingContinuation {
                continuation = $0
                session.downloadTask(with: url).resume()
            }
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            continuation?.resume(throwing: error ?? URLError(.badServerResponse))
            continuation = nil
        }
        let offset: Int64
        let total: Int64
        init(offset: Int64, total: Int64) {
            self.offset = offset
            self.total = total
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
            do {
                try FileManager.default.moveItem(at: location, to: temp)
                continuation?.resume(returning: temp)
            } catch { continuation?.resume(throwing: error) }
            continuation = nil
        }
        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            let bytes = offset + totalBytesWritten
            if bytes / 524288 != (bytes - bytesWritten) / 524288 {
                Engine.send(Reply(progress: min(1, Double(bytes) / Double(total))))
            }
        }
    }
}
