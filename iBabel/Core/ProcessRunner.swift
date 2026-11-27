//
//  ProcessRunner.swift
//  iBabel
//
//  Runs external command-line tools asynchronously with an argument array
//  (no shell), capturing stdout and stderr without blocking the main thread.
//

import Foundation

struct ProcessResult: Sendable {
    let status: Int32
    let stdout: Data
    let stderr: Data
    /// True when the program was killed by a signal (crashed) rather than exiting.
    var crashed = false

    var succeeded: Bool { status == 0 && !crashed }
    var output: String { String(decoding: stdout, as: UTF8.self) }
    var errorOutput: String { String(decoding: stderr, as: UTF8.self) }
}

enum ProcessRunnerError: LocalizedError {
    case executableNotFound(String)
    case failed(command: String, status: Int32, stderr: String)
    case crashed(command: String, signal: Int32)

    var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Could not find the program at \(path). Check the Open Babel path in Preferences."
        case .failed(let command, let status, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(command) failed (exit status \(status))" + (detail.isEmpty ? "" : ":\n\(detail)")
        case .crashed(let command, let signal):
            return "\(command) crashed (signal \(signal)). This is a bug in that Open Babel program; try another input or Open Babel version."
        }
    }
}

enum ProcessRunner {

    /// A child that exits (or crashes) before reading all its input would otherwise kill
    /// the app with SIGPIPE while we write to its stdin.
    private static let ignoreSIGPIPE: Void = { signal(SIGPIPE, SIG_IGN); return () }()

    /// Runs `executable` with `arguments`.
    /// - Parameters:
    ///   - stdin: data written to the process's standard input, if any.
    ///   - stdoutFile: when given, standard output is streamed to this file instead of memory.
    ///   - currentDirectory: working directory for the process.
    /// Cancelling the calling task terminates the process.
    static func run(_ executable: URL,
                    _ arguments: [String],
                    stdin: Data? = nil,
                    stdoutFile: URL? = nil,
                    currentDirectory: URL? = nil) async throws -> ProcessResult {
        _ = ignoreSIGPIPE
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw ProcessRunnerError.executableNotFound(executable.path)
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }

        let errPipe = Pipe()
        process.standardError = errPipe

        let outPipe: Pipe? = stdoutFile == nil ? Pipe() : nil
        let outHandle: FileHandle?
        if let stdoutFile {
            FileManager.default.createFile(atPath: stdoutFile.path, contents: nil)
            outHandle = try FileHandle(forWritingTo: stdoutFile)
            process.standardOutput = outHandle
        } else {
            outHandle = nil
            process.standardOutput = outPipe
        }

        var inPipe: Pipe?
        if stdin != nil {
            let pipe = Pipe()
            inPipe = pipe
            process.standardInput = pipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessResult, Error>) in
                // Read both pipes on background threads so a full pipe can never deadlock the child.
                let group = DispatchGroup()
                let buffers = OutputBuffers()
                if let outPipe {
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        buffers.out = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                }
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    buffers.err = errPipe.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }

                process.terminationHandler = { proc in
                    group.notify(queue: .global()) {
                        try? outHandle?.close()
                        continuation.resume(returning: ProcessResult(status: proc.terminationStatus,
                                                                     stdout: buffers.out,
                                                                     stderr: buffers.err,
                                                                     crashed: proc.terminationReason == .uncaughtSignal))
                    }
                }

                do {
                    try process.run()
                } catch {
                    try? outHandle?.close()
                    // Unblock the reader threads.
                    try? outPipe?.fileHandleForWriting.close()
                    try? errPipe.fileHandleForWriting.close()
                    continuation.resume(throwing: error)
                    return
                }

                if let stdin, let inPipe {
                    DispatchQueue.global(qos: .userInitiated).async {
                        // The throwing write reports EPIPE instead of raising an exception.
                        try? inPipe.fileHandleForWriting.write(contentsOf: stdin)
                        try? inPipe.fileHandleForWriting.close()
                    }
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}

/// Collects pipe output; each field is written by one reader thread and read only after
/// the DispatchGroup has finished, so no further locking is needed.
private final class OutputBuffers: @unchecked Sendable {
    var out = Data()
    var err = Data()
}

enum ShellQuoting {
    /// Quotes an argument so the displayed command can be pasted into a Terminal.
    static func quote(_ arg: String) -> String {
        if arg.isEmpty { return "''" }
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./=:,+@%")
        if arg.unicodeScalars.allSatisfy({ safe.contains($0) }) { return arg }
        return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func commandLine(_ executable: String, _ args: [String]) -> String {
        ([executable] + args).map(quote).joined(separator: " ")
    }
}
