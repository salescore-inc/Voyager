import ActorSystemCore
import ActorSystemDistributed
import Darwin
import Distributed
import NIOCore
import NIOPosix
import VoyagerActors

/// The connection consumes a connected NIO Unix domain socket. No request is retried.
public enum Connection {
    /// A bidirectional channel carrying framed actor messages.
    public typealias Socket = NIOAsyncChannel<ByteBuffer, ByteBuffer>

    /// Connects to the Unix socket and returns its asynchronous channel.
    static func connect(to path: String) async throws -> Socket {
        try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .connectTimeout(.seconds(1))
            .connect(unixDomainSocketPath: path) { channel in
                channel.eventLoop.makeCompletedFuture { try Socket(wrappingChannelSynchronously: channel) }
            }
    }

    /// Connects to a local service and returns the result of the scoped operation.
    public static func withService<Value: Sendable>(
        at path: String,
        perform: @Sendable (_ service: Service) async throws -> Value
    ) async throws -> Value {
        let socket = try await connect(to: path)
        return try await withService(on: socket, perform: perform)
    }

    /// Consumes the socket and returns the operation result after shutting down the actor system.
    public static func withService<Value: Sendable>(
        on socket: Socket,
        perform: @Sendable (_ service: Service) async throws -> Value
    ) async throws -> Value {
        try await socket.executeThenClose { inbound, outbound in
            try await verifyPeer(socket.channel)
            let (transport, system) = try makeSystem(outbound)
            try await system.start()
            let receiver = Task {
                do { try await transport.receive(inbound) }
                catch is CancellationError where Task.isCancelled {
                    // The connection scope cancels its private reader after the last call.
                    return
                } catch {
                    socket.channel.close(promise: nil)
                    throw error
                }
            }
            let result: Result<Value, any Error>
            do {
                let remote = try Service.resolve(id: ServiceRoute.address, using: system)
                result = .success(try await perform(remote))
            } catch {
                result = .failure(error)
            }
            receiver.cancel()
            let received = await receiver.result
            try await system.shutdown()
            let value = try result.get()
            try received.get()
            return value
        }
    }

    /// Serves one peer and shuts down its session when the transport ends.
    public static func serve(on socket: Socket, session: any InferenceSession) async throws {
        try await socket.executeThenClose { inbound, outbound in
            let transport: ActorSocket
            let system: SwiftActorSystem
            do {
                try await verifyPeer(socket.channel)
                (transport, system) = try makeSystem(outbound)
            } catch {
                await session.shutdown()
                throw error
            }
            let local = Service(actorSystem: system, session: session)
            defer { withExtendedLifetime(local) {} }
            let result: Result<Void, any Error>
            do {
                try await system.start()
                try await transport.receive(inbound)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            await session.shutdown()
            try await system.shutdown()
            try result.get()
        }
    }

    /// Creates a transport and actor system with explicit service registration.
    private static func makeSystem(
        _ writer: NIOAsyncChannelOutboundWriter<ByteBuffer>
    ) throws -> (transport: ActorSocket, system: SwiftActorSystem) {
        let route = ServiceRoute()
        let configuration = ActorSystemConfiguration(
            sessionIdentitySource: route,
            maximumInFlightCalls: 16,
            maximumConcurrentInboundCalls: 16,
            maximumRetainedInboundResults: 16,
            maximumTransportEndpoints: 1,
            maximumFrameBytes: 6 << 20, maximumPayloadBytes: 5 << 20
        )
        let transport = ActorSocket(writer, configuration: configuration)
        let system = try SwiftActorSystem(
            bootstrap: Registration.self,
            actorIdentitySource: route,
            router: route,
            transports: [ActorSocket.transport: transport],
            configuration: configuration
        )
        return (transport, system)
    }

    /// Rejects peers outside the effective user’s local socket boundary.
    private static func verifyPeer(_ channel: any Channel) async throws {
        guard case .unixDomainSocket = channel.localAddress ?? channel.remoteAddress,
              let provider = channel as? any SocketOptionProvider else {
            throw ActorSystemError.unauthorized
        }
        // Darwin's SOL_LOCAL/LOCAL_PEERCRED returns exactly one xucred value.
        let peer: xucred = try await provider.unsafeGetSocketOption(
            level: NIOBSDSocket.OptionLevel(rawValue: SOL_LOCAL),
            name: NIOBSDSocket.Option(rawValue: LOCAL_PEERCRED)
        ).get()
        guard peer.cr_version == XUCRED_VERSION, peer.cr_uid == geteuid() else {
            throw ActorSystemError.unauthorized
        }
    }
}
