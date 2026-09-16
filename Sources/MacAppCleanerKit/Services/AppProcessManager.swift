import Foundation
import AppKit

internal protocol TerminatableProcess {
    var isTerminated: Bool { get }
    @discardableResult func terminate() -> Bool
    @discardableResult func forceTerminate() -> Bool
}

extension NSRunningApplication: TerminatableProcess {}

public final class AppProcessManager: Sendable {
    public static let shared = AppProcessManager()

    public init() {}

    /// Returns all running applications that match either the bundle identifier or bundle URL.
    public func runningProcesses(bundleURL: URL, bundleIdentifier: String?) -> [NSRunningApplication] {
        var matched: [NSRunningApplication] = []
        var seenPIDs: Set<pid_t> = []

        // 1. Search by bundle identifier
        if let bundleID = bundleIdentifier, !bundleID.isEmpty {
            let byID = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            for app in byID {
                if seenPIDs.insert(app.processIdentifier).inserted {
                    matched.append(app)
                }
            }
        }

        // 2. Search by bundle URL or executable path
        let standardURL = bundleURL.standardizedFileURL
        let allRunning = NSWorkspace.shared.runningApplications
        for app in allRunning {
            guard !seenPIDs.contains(app.processIdentifier) else { continue }
            if let appURL = app.bundleURL?.standardizedFileURL {
                if appURL == standardURL || appURL.path.hasPrefix(standardURL.path + "/") {
                    seenPIDs.insert(app.processIdentifier)
                    matched.append(app)
                    continue
                }
            }

            if let execURL = app.executableURL?.standardizedFileURL {
                if execURL.path.hasPrefix(standardURL.path + "/") {
                    seenPIDs.insert(app.processIdentifier)
                    matched.append(app)
                }
            }
        }

        return matched
    }

    /// Checks if any processes associated with the app are running.
    public func isAppRunning(bundleURL: URL, bundleIdentifier: String?) -> Bool {
        !runningProcesses(bundleURL: bundleURL, bundleIdentifier: bundleIdentifier).isEmpty
    }

    /// Attempts to terminate running processes gracefully, escalating to force quit ONLY when `force` is true.
    public func terminateProcesses(_ processes: [NSRunningApplication], force: Bool = false) async -> Bool {
        await terminateProcesses(
            processes,
            force: force,
            pollIntervalNanoseconds: 100_000_000,
            maxPollAttempts: 15
        )
    }

    internal func terminateProcesses(
        _ processes: [any TerminatableProcess],
        force: Bool,
        pollIntervalNanoseconds: UInt64 = 100_000_000,
        maxPollAttempts: Int = 15
    ) async -> Bool {
        guard !processes.isEmpty else { return true }

        // Always try graceful termination first.
        for proc in processes where !proc.isTerminated {
            _ = proc.terminate()
        }

        for _ in 0..<maxPollAttempts {
            if processes.allSatisfy({ $0.isTerminated }) {
                return true
            }
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }

        if force {
            var didForce = false
            for proc in processes where !proc.isTerminated {
                _ = proc.forceTerminate()
                didForce = true
            }
            if didForce {
                try? await Task.sleep(nanoseconds: pollIntervalNanoseconds * 2)
            }
        }

        return processes.allSatisfy { $0.isTerminated }
    }

    /// Convenience to terminate all processes for an app bundle.
    public func terminateApp(bundleURL: URL, bundleIdentifier: String?, force: Bool = false) async -> Bool {
        let procs = runningProcesses(bundleURL: bundleURL, bundleIdentifier: bundleIdentifier)
        guard !procs.isEmpty else { return true }
        return await terminateProcesses(procs, force: force)
    }
}
