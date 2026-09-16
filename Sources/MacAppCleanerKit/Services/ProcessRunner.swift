import Foundation
import os

public struct ProcessResult: Sendable, Equatable {
    public let terminationStatus: Int32
    public let stdout: Data
    public let stderr: Data

    public init(terminationStatus: Int32, stdout: Data, stderr: Data) {
        self.terminationStatus = terminationStatus
        self.stdout = stdout
        self.stderr = stderr
    }

    public var stdoutString: String {
        String(data: stdout, encoding: .utf8) ?? ""
    }

    public var stderrString: String {
        String(data: stderr, encoding: .utf8) ?? ""
    }
}

private final class ProcessCancelBox: @unchecked Sendable {
    private struct State {
        var process: Process?
        var cancelled: Bool = false
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())

    func registerRunning(_ process: Process) -> Bool {
        lock.withLock { state in
            if state.cancelled {
                return true
            }
            state.process = process
            return false
        }
    }

    func cancel() {
        let running: Process? = lock.withLock { state in
            state.cancelled = true
            return state.process
        }
        if let proc = running, proc.isRunning {
            proc.terminate()
        }
    }

    var isCancelled: Bool {
        lock.withLock { $0.cancelled }
    }
}

public enum ProcessRunner {
    public static func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]? = nil
    ) async throws -> ProcessResult {
        try Task.checkCancellation()

        let cancelBox = ProcessCancelBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    process.executableURL = executableURL
                    process.arguments = arguments
                    if let environment {
                        process.environment = environment
                    }

                    let outPipe = Pipe()
                    let errPipe = Pipe()
                    process.standardOutput = outPipe
                    process.standardError = errPipe

                    guard !cancelBox.isCancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    do {
                        try process.run()
                    } catch {
                        if cancelBox.isCancelled {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(throwing: error)
                        }
                        return
                    }

                    if cancelBox.registerRunning(process) {
                        if process.isRunning {
                            process.terminate()
                        }
                    }

                    let stdoutData = OSAllocatedUnfairLock<Data>(initialState: Data())
                    let stderrData = OSAllocatedUnfairLock<Data>(initialState: Data())
                    let group = DispatchGroup()

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                        stdoutData.withLock { $0 = data }
                        group.leave()
                    }

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                        stderrData.withLock { $0 = data }
                        group.leave()
                    }

                    // Drain pipes concurrently while waiting for exit to prevent deadlocks on >64KB output.
                    group.wait()
                    process.waitUntilExit()

                    if cancelBox.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    let result = ProcessResult(
                        terminationStatus: process.terminationStatus,
                        stdout: stdoutData.withLock { $0 },
                        stderr: stderrData.withLock { $0 }
                    )
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            cancelBox.cancel()
        }
    }
}
