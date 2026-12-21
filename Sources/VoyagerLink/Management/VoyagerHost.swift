import Darwin
import Foundation
import NIOCore
import NIOPosix

public enum VoyagerHost {
    public static func serve(_ endpoint: VoyagerEndpoint, managed: Bool) async throws {
        try await endpoint.withOwnership {
            let generation = UUID().uuidString
            let listener = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
                .bind(unixDomainSocketPath: endpoint.socket) { channel in
                    channel.eventLoop.makeCompletedFuture {
                        try VoyagerConnection.Socket(wrappingChannelSynchronously: channel)
                    }
                }
            try await listener.executeThenClose { incoming in
                guard chmod(endpoint.socket, 0o600) == 0 else { throw VoyagerEndpoint.error() }
                let lifetime = ManagedLifetime(listener: listener.channel, managed: managed)
                let startup = Task {
                    try await Task.sleep(for: ManagedVoyager.startupLimit)
                    await lifetime.closeIfIdle()
                }
                defer { startup.cancel() }
                try await withThrowingDiscardingTaskGroup { group in
                    for try await socket in incoming {
                        guard await lifetime.admit() else {
                            socket.channel.close(promise: nil)
                            continue
                        }
                        startup.cancel()
                        group.addTask {
                            do {
                                try await VoyagerConnection.serve(on: socket, session: ManagementSession(generation: generation))
                            } catch {
                                FileHandle.standardError.write(Data("Voyager session failed: \(error)\n".utf8))
                            }
                            await lifetime.release()
                        }
                    }
                }
            }
        }
    }
}
