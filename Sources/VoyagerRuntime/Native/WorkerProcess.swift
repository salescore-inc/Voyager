import Darwin
import Foundation

/// Thread-confined subprocess. Only the three streams and the host lock survive exec.
package final class WorkerProcess {
    package enum Failure: Error {
        case integrity(String), signature, capacity, incompatible, protocolViolation, deadline, exited

        /// Drops associated payloads before reporting a lifecycle failure.
        var category: String {
            switch self {
            case .integrity: "integrity"
            case .signature: "signature"
            case .capacity: "capacity"
            case .incompatible: "incompatible"
            case .protocolViolation: "protocolViolation"
            case .deadline: "deadline"
            case .exited: "exited"
            }
        }
    }
    private let diagnostic: String?
    private let input = Pipe()
    private let output = Pipe()
    private let diagnostics = Pipe()
    private var pid: pid_t = 0
    private var buffer = Data()
    private var diagnosticTail = ""
    package private(set) var observedDiagnostic = false

    /// Spawns an isolated JSONL peer, optionally watching for a fixed capability marker.
    package init(binary: URL, arguments: [String], environment env: [String], lock: Int32,
                 diagnostic: String? = nil) throws {
        self.diagnostic = diagnostic
        let args = [binary.path] + arguments
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        try Self.check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try Self.check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        try Self.check(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)))
        for (index, handle) in [input.fileHandleForReading, output.fileHandleForWriting,
                                diagnostics.fileHandleForWriting].enumerated() {
            try Self.check(posix_spawn_file_actions_adddup2(&actions, handle.fileDescriptor, Int32(index)))
        }
        // dup2(fd, fd) would preserve close-on-exec. Keep the duplicate clear of the worker’s stdio redirection.
        let inherited: Int32 = lock == 20 ? 21 : 20
        try Self.check(posix_spawn_file_actions_adddup2(&actions, lock, inherited))
        // strdup owns each NUL-terminated argument until spawn returns. No pointer escapes this scope.
        var argv = args.map { strdup($0) } + [nil]
        var envp = env.map { strdup($0) } + [nil]
        defer { for string in argv + envp { free(string) } }
        guard argv.dropLast().allSatisfy({ $0 != nil }), envp.dropLast().allSatisfy({ $0 != nil }) else {
            throw Failure.capacity
        }
        let descriptor = input.fileHandleForWriting.fileDescriptor
        guard fcntl(descriptor, F_SETNOSIGPIPE, 1) == 0, fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
            throw Failure.incompatible
        }
        var child: pid_t = 0
        try Self.check(posix_spawn(&child, binary.path, &actions, &attributes, &argv, &envp))
        pid = child
        try input.fileHandleForReading.close()
        try output.fileHandleForWriting.close()
        try diagnostics.fileHandleForWriting.close()
    }

    private static func check(_ result: Int32) throws {
        guard result == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(result)) }
    }

    /// Closes stdin first and reaps only this child. A stalled worker cannot retain the slot.
    deinit {
        guard pid > 0 else { return }
        input.fileHandleForWriting.closeFile()
        for _ in 0..<100 {
            let result = waitpid(pid, nil, WNOHANG)
            if result == pid || (result == -1 && errno == ECHILD) { return }
            usleep(10_000)
        }
        kill(pid, SIGKILL)
        while waitpid(pid, nil, 0) == -1 && errno == EINTR {}
    }

    /// Writes a whole bounded JSONL operation or poisons the connection on any partial failure.
    package func send(_ fields: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: fields)
        data.append(10)
        let fd = input.fileHandleForWriting.fileDescriptor
        let end = ContinuousClock.now + .seconds(5)
        // The syscall borrows only the unwritten suffix of the frame for the duration of write.
        try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { throw Failure.protocolViolation }
            var offset = 0
            while offset < bytes.count {
                guard ContinuousClock.now < end else { throw Failure.deadline }
                let written = Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
                if written > 0 { offset += written }
                else if written < 0 && (errno == EAGAIN || errno == EINTR) { usleep(1000) }
                else { throw Failure.exited }
            }
        }
    }

    /// Drains diagnostics concurrently with stdout. Returns nil on an idle polling interval.
    package func pollFrame(milliseconds: Int32) throws -> Data? {
        if !buffer.contains(10) {
            var streams = [output.fileHandleForReading, diagnostics.fileHandleForReading].map {
                pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0)
            }
            let count = poll(&streams, 2, milliseconds)
            if count == 0 || (count < 0 && errno == EINTR) { return nil }
            guard count > 0 else { throw Failure.exited }
            if streams[1].revents != 0 {
                let chunk = diagnostics.fileHandleForReading.availableData
                guard !chunk.isEmpty else { throw Failure.exited }
                if let diagnostic, !observedDiagnostic {
                    diagnosticTail += String(decoding: chunk, as: UTF8.self)
                    observedDiagnostic = diagnosticTail.contains(diagnostic)
                    diagnosticTail = String(diagnosticTail.suffix(128))
                }
            }
            if streams[0].revents != 0 {
                let chunk = output.fileHandleForReading.availableData
                guard !chunk.isEmpty else { throw Failure.exited }
                buffer.append(chunk)
            }
        }
        guard buffer.count <= 131072 else { throw Failure.protocolViolation }
        guard let end = buffer.firstIndex(of: 10) else { return nil }
        defer { buffer.removeSubrange(...end) }
        return buffer.prefix(upTo: end)
    }
}
