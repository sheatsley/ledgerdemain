import Foundation

/// Runs shortcuts with the `shortcuts` command, which comes with macOS.
///
/// EventKit can't put a reminder in a section, but Reminders' Shortcuts
/// actions can, so a shortcut that the user adds once, the helper, creates
/// the reminders that go in a section (see docs/sections.md).
public struct Shortcuts {
    /// The helper shortcut's name. The version changes when the input it
    /// takes changes, so an old helper is never given input it can't read.
    public static let helperName = "Ledgerdemain Helper v1"

    public enum Failure: DescribedError, Equatable {
        /// The command couldn't be started.
        case unavailable(String)
        /// It ran, and exited with this status.
        case failed(status: Int32, message: String)
        case timedOut(seconds: Int)

        public var description: String {
            switch self {
            case .unavailable(let reason): return "can't run shortcuts: \(reason)"
            case .failed(let status, let message): return "shortcuts exited with status \(status)" + (message.isEmpty ? "" : ": \(message)")
            case .timedOut(let seconds): return "shortcuts didn’t finish within \(seconds) seconds"
            }
        }
    }

    public var executable: String
    /// How long a run may take before it is stopped and counts as failed.
    public var timeout: TimeInterval

    public init(executable: String = "/usr/bin/shortcuts", timeout: TimeInterval = 30) {
        self.executable = executable
        self.timeout = timeout
    }

    /// The names of the user's shortcuts (`shortcuts list`).
    public func names() throws -> [String] {
        let output = try execute(["list"])
        return output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// True when the helper shortcut is in the user's library.
    public func hasHelper() throws -> Bool { try names().contains(Self.helperName) }

    /// Runs a shortcut with `input` in a temporary file, as
    /// `shortcuts run <name> --input-path <file>`. Exit status 0 is success;
    /// anything else, or no exit within `timeout`, throws. Blocks, so call it
    /// off the main thread in the app.
    public func run(_ name: String, input: Data) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ledgerdemain-\(UUID().uuidString).json")
        do {
            try input.write(to: file, options: .atomic)
        } catch {
            throw Failure.unavailable("can't write its input: \(error.localizedDescription)")
        }
        defer { try? FileManager.default.removeItem(at: file) }
        _ = try execute(["run", name, "--input-path", file.path])
    }

    /// Runs the command and returns what it printed. Its standard input is
    /// empty, so it never waits for a terminal.
    private func execute(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            throw Failure.unavailable(error.localizedDescription)
        }
        // Read both pipes while it runs, so a full pipe can't stall it
        let reading = DispatchGroup()
        let output = Collected(), errors = Collected()
        DispatchQueue.global().async(group: reading) { output.data = out.fileHandleForReading.readDataToEndOfFile() }
        DispatchQueue.global().async(group: reading) { errors.data = err.fileHandleForReading.readDataToEndOfFile() }

        if exited.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if exited.wait(timeout: .now() + 5) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            throw Failure.timedOut(seconds: Int(timeout))
        }
        reading.wait()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: errors.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure.failed(status: process.terminationStatus, message: String(message.prefix(500)))
        }
        return String(decoding: output.data, as: UTF8.self)
    }
}

/// A command's output, filled in by one reader and read once it is done.
private final class Collected: @unchecked Sendable {
    var data = Data()
}
