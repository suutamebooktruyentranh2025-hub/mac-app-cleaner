import Foundation
import os

private final class SharedByteCountFormatterBox: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private let formatter: ByteCountFormatter

    init() {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useAll]
        f.countStyle = .file
        f.includesUnit = true
        f.isAdaptive = true
        self.formatter = f
    }

    func string(fromByteCount bytes: Int64) -> String {
        lock.withLock {
            formatter.string(fromByteCount: bytes)
        }
    }
}

private let sharedFormatterBox = SharedByteCountFormatterBox()

extension ByteCountFormatter {
    public static func format(bytes: Int64) -> String {
        sharedFormatterBox.string(fromByteCount: bytes)
    }
}
