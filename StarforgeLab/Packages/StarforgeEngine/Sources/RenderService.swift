import Foundation
import StarforgeCore
import os

public actor RenderService {
    public init() {}

    /// The app awaits the child exiting, even on cancellation. Python owns the private
    /// staging directory. No service code removes the destination or a user's files.
    public func render(_ request: RenderRequest, into directory: URL,
                       onEvent: @escaping @Sendable (RenderEvent) -> Void) async throws -> RenderRecord {
        _ = try request.validated()
        let job = RenderProcess()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try job.execute(request, into: directory, onEvent: onEvent)
                    })
                }
            }
        } onCancel: {
            job.cancel()
        }
    }

    public func run(_ request: RenderRequest, into directory: URL) -> AsyncThrowingStream<RenderEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    _ = try await render(request, into: directory) { event in continuation.yield(event) }
                    continuation.finish()
                } catch {
                    if let error = error as? EngineError { continuation.yield(.failed(error)) }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private final class RenderProcess: Sendable {
    private let process = Process()
    private let cancelled = OSAllocatedUnfairLock(initialState: false)

    func cancel() {
        cancelled.withLock { flag in
            flag = true
            if process.isRunning { process.terminate() }
        }
    }

    func execute(_ request: RenderRequest, into directory: URL,
                 onEvent: @Sendable (RenderEvent) -> Void) throws -> RenderRecord {
        let files = FileManager.default
        if (try? files.destinationOfSymbolicLink(atPath: directory.path)) != nil ||
            (files.fileExists(atPath: directory.path) &&
             (try? files.contentsOfDirectory(atPath: directory.path).isEmpty) != true) {
            throw EngineError.validation("Choose a new or empty output folder. The existing files are safe.")
        }
        let locations = try EngineLocator.locate()
        process.executableURL = locations.executableURL
        process.arguments = locations.leadingArguments + (try ArgumentBuilder.arguments(for: request, outputDirectory: directory))
        process.environment = locations.environment
        process.currentDirectoryURL = locations.engineRoot
        // Merge and drain continuously. Waiting for exit first deadlocks on a full pipe.
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try cancelled.withLock { flag in
            guard !flag else { throw EngineError.cancelled }
            try process.run()
        }
        onEvent(.started(pid: process.processIdentifier))
        var pending = Data()
        var tail = [String]()
        func emit(_ line: String) {
            let parts = line.split(separator: " ", maxSplits: 2)
            if parts.count == 3, parts[0] == "progress", let percent = Int(parts[1]), (0...100).contains(percent) {
                onEvent(.progress(percent: percent, message: String(parts[2])))
            } else {
                tail.append(String(line.suffix(1024)))
                if tail.count > 8 { tail.removeFirst() }
                onEvent(.log(line))
            }
        }
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            while let index = pending.firstIndex(of: 10) {
                emit(String(decoding: pending[..<index], as: UTF8.self))
                pending.removeSubrange(...index)
            }
            if pending.count > 8192 { pending = pending.suffix(8192) }
        }
        if !pending.isEmpty { emit(String(decoding: pending, as: UTF8.self)) }
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            if cancelled.withLock({ $0 }) { throw EngineError.cancelled }
            let message = tail.last?.components(separatedBy: "error: ").last ?? "The export process stopped."
            throw EngineError.nonzeroExit(code: process.terminationStatus, stderrTail: message)
        }

        // If cancellation arrived after the atomic rename, the completed export wins.
        let manifestURL = directory.appendingPathComponent("manifest.json")
        guard files.fileExists(atPath: manifestURL.path) else { throw EngineError.manifestMissing }
        let manifest: Manifest
        do {
            manifest = try Manifest.decode(from: Data(contentsOf: manifestURL))
        } catch {
            throw EngineError.manifestDecode(String(describing: error))
        }
        guard manifest.assets.contains("starforge_poster.png") else {
            throw EngineError.assetMissing("starforge_poster.png")
        }
        for asset in manifest.assets {
            let url = directory.appendingPathComponent(asset)
            guard !asset.isEmpty, asset == url.lastPathComponent,
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  (try? files.destinationOfSymbolicLink(atPath: url.path)) == nil else {
                throw EngineError.assetMissing(asset)
            }
        }
        onEvent(.manifestReady(manifest))
        let record = RenderRecord(request: request, manifest: manifest, outputDirectory: directory.path)
        onEvent(.finished(record))
        return record
    }
}
