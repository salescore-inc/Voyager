import Darwin
import Foundation
import NIOCore
import NIOPosix

/// The local management service host.
public enum Host {
    /// Serves clients at the endpoint until shutdown, tying managed operation to active leases.
    public static func serve(at endpoint: Endpoint, managed: Bool) async throws {
        try await serve(at: endpoint, managed: managed, registrationLimit: ManagedClient.startupLimit)
    }

    /// Serves clients with a deadline for initial and per-connection registration.
    static func serve(at endpoint: Endpoint, managed: Bool, registrationLimit: Duration) async throws {
        try await endpoint.withOwnership {
            let generation = UUID().uuidString
            let listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
                .bind(unixDomainSocketPath: endpoint.socket) { channel in
                    channel.eventLoop.makeCompletedFuture {
                        try Connection.Socket(wrappingChannelSynchronously: channel)
                    }
                }
            try await listener.executeThenClose { incoming in
                guard chmod(endpoint.socket, 0o600) == 0 else { throw Endpoint.error() }
                let lifetime = ManagedLifetime(listener: listener.channel, managed: managed)
                let startup = Task {
                    try await Task.sleep(for: registrationLimit)
                    await lifetime.closeIfIdle()
                }
                defer { startup.cancel() }
                try await withThrowingDiscardingTaskGroup { group in
                    for try await socket in incoming {
                        guard let id = await lifetime.admit(socket.channel) else {
                            socket.channel.close(promise: nil)
                            continue
                        }
                        group.addTask {
                            let expiry = Task {
                                try await Task.sleep(for: registrationLimit)
                                await lifetime.expire(id)
                            }
                            defer { expiry.cancel() }
                            let session = ManagementSession(generation: generation, lifetime: lifetime, id: id)
                            do {
                                try await Connection.serve(on: socket, session: session)
                            } catch {
                                FileHandle.standardError.write(Data("Voyager session failed: \(error)\n".utf8))
                            }
                            await lifetime.release(id)
                        }
                    }
                }
            }
        }
    }
}
