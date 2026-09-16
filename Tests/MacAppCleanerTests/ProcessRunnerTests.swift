import XCTest
@testable import MacAppCleanerKit

final class ProcessRunnerTests: XCTestCase {
    func testCapturesStdoutStderrAndZeroExitCode() async throws {
        let result = try await ProcessRunner.run(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "printf 'hello-out'; printf 'hello-err' >&2"]
        )

        XCTAssertEqual(result.terminationStatus, 0)
        XCTAssertEqual(result.stdoutString, "hello-out")
        XCTAssertEqual(result.stderrString, "hello-err")
    }

    func testCapturesNonZeroExitCode() async throws {
        let result = try await ProcessRunner.run(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "printf 'boom' >&2; exit 42"]
        )

        XCTAssertEqual(result.terminationStatus, 42)
        XCTAssertEqual(result.stderrString, "boom")
    }

    func testHandlesLargeConcurrentStdoutAndStderrWithoutDeadlock() async throws {
        // Emit > 256 KB on both stdout and stderr simultaneously
        let script = """
        /usr/bin/python3 -c "import sys; sys.stdout.write('A' * 300000); sys.stdout.flush(); sys.stderr.write('B' * 300000); sys.stderr.flush()"
        """
        let result = try await ProcessRunner.run(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script]
        )

        XCTAssertEqual(result.terminationStatus, 0)
        XCTAssertEqual(result.stdout.count, 300_000)
        XCTAssertEqual(result.stderr.count, 300_000)
    }

    func testSupportsCooperativeTaskCancellation() async throws {
        let start = Date()
        let task = Task {
            try await ProcessRunner.run(
                executableURL: URL(fileURLWithPath: "/bin/sleep"),
                arguments: ["10"]
            )
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected task to throw CancellationError or return terminated non-zero status")
        } catch is CancellationError {
            // Expected
        } catch {
            XCTFail("Unexpected error type on cancellation: \(error)")
        }

        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 3.0, "Cancellation should terminate the child process promptly")
    }
}
