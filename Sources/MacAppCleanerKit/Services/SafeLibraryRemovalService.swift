import Foundation

public enum LibraryRemovalError: LocalizedError, Sendable, Equatable {
    case systemProtected(name: String)
    case hasDependencies(name: String, dependents: [String])
    case executionFailed(name: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .systemProtected(let name):
            return "Thư viện '\(name)' là thành phần hệ thống được macOS bảo vệ và không thể xóa."
        case .hasDependencies(let name, let dependents):
            let list = dependents.joined(separator: ", ")
            return "Không thể xóa '\(name)' vì các công cụ sau đang phụ thuộc vào nó: \(list)."
        case .executionFailed(let name, let message):
            return "Gỡ bỏ '\(name)' thất bại: \(message)"
        }
    }
}

public final class SafeLibraryRemovalService: Sendable {
    public typealias CommandRunner = @Sendable (URL, [String]) async throws -> ProcessResult
    public typealias ExecutableFinder = @Sendable (String) -> String?

    public static let shared = SafeLibraryRemovalService()

    private let safetyGuard: SafetyGuardService
    private let trashService: TrashService
    private let commandRunner: CommandRunner
    private let executableFinder: ExecutableFinder

    public init(
        safetyGuard: SafetyGuardService = .shared,
        trashService: TrashService = .shared,
        commandRunner: @escaping CommandRunner = { url, args in
            try await ProcessRunner.run(executableURL: url, arguments: args)
        },
        executableFinder: @escaping ExecutableFinder = SafeLibraryRemovalService.defaultFindExecutable(named:)
    ) {
        self.safetyGuard = safetyGuard
        self.trashService = trashService
        self.commandRunner = commandRunner
        self.executableFinder = executableFinder
    }

    public static func defaultFindExecutable(named name: String) -> String? {
        let paths = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)",
            "\(NSHomeDirectory())/.nvm/versions/node/current/bin/\(name)"
        ]
        return paths.first(where: { FileManager.default.fileExists(atPath: $0) })
    }

    private func validatePackageName(_ name: String) throws {
        guard !name.isEmpty, !name.hasPrefix("-") else {
            throw LibraryRemovalError.executionFailed(
                name: name,
                message: "Tên gói không hợp lệ."
            )
        }
        let hasInvalidChar = name.unicodeScalars.contains { scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar)
                || CharacterSet.controlCharacters.contains(scalar)
        }
        if hasInvalidChar {
            throw LibraryRemovalError.executionFailed(
                name: name,
                message: "Tên gói chứa khoảng trắng hoặc ký tự điều khiển không hợp lệ."
            )
        }
    }

    /// Checks if other packages or tools depend on this library
    public func checkReverseDependencies(for library: InstalledLibrary) async -> [String] {
        guard library.category == .homebrew else {
            return []
        }
        guard (try? validatePackageName(library.name)) != nil else {
            return []
        }
        guard let brewExe = executableFinder("brew") else {
            return []
        }

        do {
            let result = try await commandRunner(
                URL(fileURLWithPath: brewExe),
                ["uses", "--installed", "--", library.name]
            )
            guard result.terminationStatus == 0 else { return [] }
            return result.stdoutString
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        } catch {
            return []
        }
    }

    /// Safely removes an installed library using either TrashService or official CLI command
    public func removeLibrary(_ library: InstalledLibrary) async throws {
        // 1. Guard against system protection
        guard !library.isSystemProtected else {
            throw LibraryRemovalError.systemProtected(name: library.name)
        }
        guard !safetyGuard.isSystemProtected(url: library.installPath) else {
            throw LibraryRemovalError.systemProtected(name: library.name)
        }
        if library.installPath.path.hasPrefix("/System") {
            throw LibraryRemovalError.systemProtected(name: library.name)
        }

        // 2. Package Managers (CLI uninstallation)
        switch library.category {
        case .homebrew:
            try validatePackageName(library.name)
            try await runCLICommand(
                executable: executableFinder("brew"),
                arguments: ["uninstall", "--", library.name],
                libraryName: library.name
            )
        case .node:
            try validatePackageName(library.name)
            try await runCLICommand(
                executable: executableFinder("npm"),
                arguments: ["uninstall", "-g", "--", library.name],
                libraryName: library.name
            )
        case .python:
            try validatePackageName(library.name)
            if let pipExe = executableFinder("pip3") ?? executableFinder("pip") {
                try await runCLICommand(
                    executable: pipExe,
                    arguments: ["uninstall", "-y", "--", library.name],
                    libraryName: library.name
                )
                return
            }
            try trashService.trashItem(at: library.installPath)

        case .aiModels:
            if library.descriptionText?.contains("Ollama") == true {
                try validatePackageName(library.name)
                try await runCLICommand(
                    executable: executableFinder("ollama"),
                    arguments: ["rm", library.name],
                    libraryName: library.name
                )
                return
            }
            try trashService.trashItem(at: library.installPath)

        case .frameworks, .audioPlugins, .quickLook, .all:
            // Safe filesystem trash with Put Back support
            try trashService.trashItem(at: library.installPath)
        }
    }

    private func runCLICommand(
        executable: String?,
        arguments: [String],
        libraryName: String
    ) async throws {
        guard let exe = executable, !exe.isEmpty else {
            throw LibraryRemovalError.executionFailed(
                name: libraryName,
                message: "Không tìm thấy công cụ dòng lệnh cần thiết trên hệ thống."
            )
        }

        do {
            let result = try await commandRunner(URL(fileURLWithPath: exe), arguments)
            if result.terminationStatus != 0 {
                let errText = result.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
                let msg = errText.isEmpty ? "Mã lỗi: \(result.terminationStatus)" : errText
                throw LibraryRemovalError.executionFailed(name: libraryName, message: msg)
            }
        } catch let error as LibraryRemovalError {
            throw error
        } catch {
            throw LibraryRemovalError.executionFailed(
                name: libraryName,
                message: error.localizedDescription
            )
        }
    }
}
