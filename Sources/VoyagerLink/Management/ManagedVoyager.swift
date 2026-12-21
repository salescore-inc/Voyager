import Darwin
import Foundation
import NIOCore
import NIOPosix
import VoyagerActors

public enum ManagedVoyager {
    static let startupLimit: Duration = .seconds(10)

    /// Holds one GUI lease. Only initial connection attempts can launch a process.
    public static func run(
        executable: URL,
        connected: @escaping @Sendable (ServiceStatus) async -> Void
    ) async throws {
        let endpoint = try VoyagerEndpoint.currentUser()
        let deadline = ContinuousClock.now + startupLimit
        let socket = try await acquire(endpoint, executable: executable, deadline: deadline)
        let channel = socket.channel
        try await withTaskCancellationHandler {
            try await VoyagerConnection.withService(on: socket) { service in
                let watchdog = Task {
                    try await Task.sleep(until: deadline, clock: .continuous)
                    channel.close(promise: nil)
                }
                defer { watchdog.cancel() }
                let status = try await service.status()
                watchdog.cancel()
                try Task.checkCancellation()
                guard UUID(uuidString: status.generation) != nil else { throw VoyagerEndpoint.Failure.incompatible }
                await connected(status)
                try await channel.closeFuture.get()
                try Task.checkCancellation()
                throw VoyagerEndpoint.Failure.disconnected
            }
        } onCancel: {
            channel.close(promise: nil)
        }
    }

    private static func acquire(
        _ endpoint: VoyagerEndpoint, executable: URL, deadline: ContinuousClock.Instant
    ) async throws -> VoyagerConnection.Socket {
        var process: Process?
        var delay = Duration.milliseconds(20)
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if try endpoint.checkSocket() {
                do {
                    return try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
                        .connectTimeout(.seconds(1))
                        .connect(unixDomainSocketPath: endpoint.socket) { channel in
                            channel.eventLoop.makeCompletedFuture {
                                try VoyagerConnection.Socket(wrappingChannelSynchronously: channel)
                            }
                        }
                } catch let error as IOError where error.errnoCode == ENOENT || error.errnoCode == ECONNREFUSED {
                    // The former owner exited or the listener has not reached listen(2) yet.
                }
            }
            if let process, !process.isRunning {
                let code = process.terminationStatus
                guard code == EX_TEMPFAIL else { throw VoyagerEndpoint.Failure.launchFailed(code) }
            }
            if process == nil {
                let helper = Process()
                helper.executableURL = executable
                helper.arguments = ["serve", "--managed"]
                helper.standardInput = FileHandle.nullDevice
                helper.standardOutput = FileHandle.nullDevice
                helper.standardError = FileHandle.nullDevice
                try helper.run()
                process = helper
            }
            try await Task.sleep(for: delay)
            delay = min(delay * 2, .milliseconds(250))
        }
        throw VoyagerEndpoint.Failure.startupExpired
    }
}
