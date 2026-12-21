import ActorSystemCore
import VoyagerActors

/// An actor name belongs to exactly one connected socket, never to a global registry.
struct ServiceRoute: ActorRouter, ActorIdentitySource, ActorSessionIdentitySource {
    static let address = ActorAddress(type: VoyagerService.actorTypeID, name: "voyager.inference.v1")

    func nextIdentity(for actorType: ActorTypeID) -> String {
        Self.address.identity
    }

    func makeSessionID() async throws -> ActorSessionID {
        ActorSessionID(UInt64.random(in: 1...UInt64.max))
    }

    func route(to recipient: ActorAddress) async throws -> ActorRoute {
        guard recipient == Self.address else { throw ActorSystemError.routeNotFound(recipient) }
        return ActorRoute(transport: ActorSocket.transport, endpoint: ActorSocket.peer)
    }
}
