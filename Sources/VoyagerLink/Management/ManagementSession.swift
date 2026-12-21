import Foundation
import VoyagerActors

// FIXME(INCOMPLETE_IMPLEMENTATION): The management host has no certified inference workers yet.
// GUI clients acquire a management lease. Generation requires the independent worker acceptance tests.
/// The management capabilities of one accepted connection.
struct ManagementSession: InferenceSession, LeaseProviding {
    /// The identity of this host instance.
    let generation: String
    /// The shared lease owner.
    let lifetime: ManagedLifetime
    /// The unique connection identity.
    let id: UUID

    /// Registers this connection and returns the current status.
    func acquireLease() async throws(ServiceFailure) -> ServiceStatus {
        try await lifetime.acquire(id)
        return try await status()
    }

    /// Returns the management generation and observed worker counts.
    func status() async throws(ServiceFailure) -> ServiceStatus {
        ServiceStatus(generation: generation, readyWorkers: 0, queuedRequests: 0)
    }

    /// Rejects generation while workers are unavailable.
    func begin(_ request: GenerationRequest) async throws(ServiceFailure) { throw .unavailable }
    /// Reports that the generation is absent.
    func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent { throw .notFound }
    /// Reports that there is no request to cancel.
    func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool { throw .notFound }
    /// Ends session work while the host owns lease release.
    func shutdown() async {}
}
