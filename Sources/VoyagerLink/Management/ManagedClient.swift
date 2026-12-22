import Darwin
import Foundation
import NIOCore
import VoyagerActors

/// Client operations for the local management service.
public enum ManagedClient {
    /// The time budget for a status probe or initial lease acquisition.
    static let startupLimit: Duration = .seconds(10)

    /// Returns the current status without launching a helper or acquiring a lease.
    public static func status(at endpoint: Endpoint) async throws -> ServiceStatus {
        let path = try endpoint.runningSocket()
        let deadline = ContinuousClock.now + startupLimit
        let socket = try await Connection.connect(to: path)
        let watchdog = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            socket.channel.close(promise: nil)
        }
        defer { watchdog.cancel() }
        do {
            let status = try await Connection.withService(on: socket) { service in
                try await service.status()
            }
            guard ContinuousClock.now < deadline else { throw Endpoint.Failure.statusExpired }
            return status
        } catch {
            if ContinuousClock.now >= deadline { throw Endpoint.Failure.statusExpired }
            throw error
        }
    }

    /// Acquires a GUI lease, reports the initial status, and waits for cancellation or disconnection.
    public static func run(
        executable: URL,
        serviceReady: @escaping @Sendable (Service) async throws -> Void = { _ in },
        connected: @escaping @Sendable (_ status: ServiceStatus) async -> Void
    ) async throws {
        let endpoint = try Endpoint.makeForCurrentUser()
        let deadline = ContinuousClock.now + startupLimit
        let socket = try await connect(to: endpoint, executable: executable, deadline: deadline)
        let channel = socket.channel
        try await withTaskCancellationHandler {
            try await Connection.withService(on: socket) { service in
                let watchdog = Task {
                    try await Task.sleep(until: deadline, clock: .continuous)
                    channel.close(promise: nil)
                }
                defer { watchdog.cancel() }
                let status = try await service.acquireLease()
                watchdog.cancel()
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw Endpoint.Failure.startupExpired }
                guard channel.isActive else { throw Endpoint.Failure.disconnected }
                guard UUID(uuidString: status.generation) != nil else { throw Endpoint.Failure.incompatible }
                await connected(status)
                try await serviceReady(service)
                try await channel.closeFuture.get()
                try Task.checkCancellation()
                throw Endpoint.Failure.disconnected
            }
        } onCancel: {
            channel.close(promise: nil)
        }
    }

    /// Returns a connected socket, launching a helper if the previous owner has exited.
    private static func connect(
        to endpoint: Endpoint, executable: URL, deadline: ContinuousClock.Instant
    ) async throws -> Connection.Socket {
        var process: Process?
        var delay = Duration.milliseconds(20)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if try endpoint.hasValidSocket() {
                do {
                    return try await Connection.connect(to: endpoint.socket)
                } catch let error as IOError where error.errnoCode == ENOENT || error.errnoCode == ECONNREFUSED {
                    // The former owner exited or the listener has not reached listen(2) yet.
                }
            }
            if let child = process, !child.isRunning {
                let code = child.terminationStatus
                guard code == EX_TEMPFAIL else { throw Endpoint.Failure.launchFailed(code) }
                process = nil
            }
            if process == nil, try endpoint.isOwnershipAvailable() {
                try Task.checkCancellation()
                let helper = Process()
                helper.executableURL = executable
                helper.arguments = ["serve", "--managed"]
                helper.standardInput = FileHandle.nullDevice
                helper.standardOutput = FileHandle.nullDevice
                helper.standardError = FileHandle.nullDevice
                try helper.run()
                process = helper
            }
            try await Task.sleep(until: min(deadline, .now + delay), clock: .continuous)
            delay = min(delay * 2, .milliseconds(250))
        }
        throw Endpoint.Failure.startupExpired
    }
}
