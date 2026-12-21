import Foundation
import VoyagerActors

/// Gates optional inference on the connection's own management lease.
actor ManagementSession: InferenceSession, LeaseProviding {
    private let generation: String
    private let lifetime: ManagedLifetime
    private let id: UUID
    private let inference: (any InferenceSession)?
    private var leased = false

    /// Binds a private inference session to one admitted socket.
    init(generation: String, lifetime: ManagedLifetime, id: UUID, inference: (any InferenceSession)?) {
        self.generation = generation
        self.lifetime = lifetime
        self.id = id
        self.inference = inference
    }

    /// Registers this connection and returns the current status.
    func acquireLease() async throws(ServiceFailure) -> ServiceStatus {
        try await lifetime.acquire(id)
        leased = true
        return try await status()
    }

    /// Returns the management generation and observed worker counts.
    func status() async throws(ServiceFailure) -> ServiceStatus {
        if let inference { return try await inference.status() }
        return ServiceStatus(generation: generation, readyWorkers: 0, queuedRequests: 0)
    }

    /// Starts a request for this lease only.
    func begin(_ request: GenerationRequest) async throws(ServiceFailure) {
        guard let inference else { throw .unavailable }
        guard leased else { throw .unauthorized }
        try await inference.begin(request)
    }

    /// Reads only this connection's requests.
    func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent {
        guard let inference, leased else { throw .notFound }
        return try await inference.next(id)
    }

    /// Verifies the key within this connection's private request namespace.
    func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool {
        guard let inference, leased else { throw .notFound }
        return try await inference.cancel(id, key: key)
    }

    /// Withdraws pending work before the host releases this lease.
    func shutdown() async {
        leased = false
        await inference?.shutdown()
    }
}
