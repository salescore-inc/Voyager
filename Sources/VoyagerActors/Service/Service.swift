import ActorSystemDistributed
import Distributed

/// The distributed service bound to a single transport session.
public distributed actor Service {
    /// The actor system that routes calls on this connection.
    public typealias ActorSystem = SwiftActorSystem

    /// The session handling requests for this connection.
    private let session: any InferenceSession

    /// Creates a service backed by the supplied session.
    public init(actorSystem: ActorSystem, session: any InferenceSession) {
        self.actorSystem = actorSystem
        self.session = session
    }

    /// Acquires a connection lease and returns the status, or throws if leases are unsupported.
    public distributed func acquireLease() async throws(ServiceFailure) -> ServiceStatus {
        guard let owner = session as? any LeaseProviding else { throw .unavailable }
        return try await owner.acquireLease()
    }

    /// Returns the session status without acquiring a lease.
    public distributed func status() async throws(ServiceFailure) -> ServiceStatus {
        try await session.status()
    }

    /// Validates the request and starts generation.
    public distributed func begin(_ request: GenerationRequest) async throws(ServiceFailure) {
        guard !request.id.isEmpty else { throw .invalidRequest("id") }
        guard !request.cancellationKey.isEmpty else { throw .invalidRequest("cancellationKey") }
        guard !request.model.isEmpty else { throw .invalidRequest("model") }
        guard !request.messages.isEmpty || !request.tokens.isEmpty else { throw .invalidRequest("messages") }
        guard request.maxTokens > 0 else { throw .invalidRequest("maxTokens") }
        try await session.begin(request)
    }

    /// Returns the next event for the specified request.
    public distributed func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent {
        guard !id.isEmpty else { throw .invalidRequest("id") }
        return try await session.next(id)
    }

    /// Requests cancellation with the supplied key and returns the session’s cancellation result.
    public distributed func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool {
        guard !id.isEmpty else { throw .invalidRequest("id") }
        guard !key.isEmpty else { throw .invalidRequest("cancellationKey") }
        return try await session.cancel(id, key: key)
    }
}
