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

    /// Runs a standalone service whose backend is bound to the listener lifetime.
    package static func serve(at endpoint: Endpoint, backend: any Backend) async throws {
        try await serve(at: endpoint, managed: false, registrationLimit: ManagedClient.startupLimit, backend: backend)
    }

    /// Serves clients with a deadline for initial and per-connection registration.
    package static func serve(
        at endpoint: Endpoint, managed: Bool, registrationLimit: Duration, backend: (any Backend)? = nil
    ) async throws {
        try await endpoint.withLockedDescriptor { lock in
            let generation = UUID().uuidString
            let staging = try endpoint.prepareListener()
            let listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
                .bind(unixDomainSocketPath: staging) { channel in
                    channel.eventLoop.makeCompletedFuture {
                        try Connection.Socket(wrappingChannelSynchronously: channel)
                    }
                }
            try await listener.executeThenClose { incoming in
                try endpoint.publishListener(at: staging)
                let lifetime = ManagedLifetime(listener: listener.channel, managed: managed)
                let startup = Task {
                    try await Task.sleep(for: registrationLimit)
                    await lifetime.closeIfIdle()
                }
                defer { startup.cancel() }
                try await withThrowingDiscardingTaskGroup { group in
                    if let backend { group.addTask { await backend.run(lock: lock) } }
                    defer { group.cancelAll() }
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
                            let session = ManagementSession(
                                generation: generation, lifetime: lifetime, id: id,
                                inference: backend?.session(generation: generation)
                            )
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
