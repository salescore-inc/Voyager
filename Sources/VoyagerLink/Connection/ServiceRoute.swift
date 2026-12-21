import ActorSystemCore
import VoyagerActors

/// An actor name belongs to exactly one connected socket, never to a global registry.
struct ServiceRoute: ActorRouter, ActorIdentitySource, ActorSessionIdentitySource {
    /// The connection-local service address.
    static let address = ActorAddress(type: Service.actorTypeID, name: "voyager.inference.v1")

    /// Returns the identity reserved for this service.
    func nextIdentity(for actorType: ActorTypeID) -> String {
        Self.address.identity
    }

    /// Creates a fresh nonzero session identifier.
    func makeSessionID() async throws -> ActorSessionID {
        ActorSessionID(UInt64.random(in: 1...UInt64.max))
    }

    /// Returns the peer route for the service and rejects unknown addresses.
    func route(to recipient: ActorAddress) async throws -> ActorRoute {
        guard recipient == Self.address else { throw ActorSystemError.routeNotFound(recipient) }
        return ActorRoute(transport: ActorSocket.transport, endpoint: ActorSocket.peer)
    }
}
