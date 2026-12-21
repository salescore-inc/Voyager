import VoyagerActors

// FIXME(INCOMPLETE_IMPLEMENTATION): The management host has no certified inference workers yet.
// GUI clients use status only. Generation requires the independent worker acceptance tests.
struct ManagementSession: InferenceSession {
    let generation: String

    func status() async throws(ServiceFailure) -> ServiceStatus {
        ServiceStatus(generation: generation, readyWorkers: 0, queuedRequests: 0)
    }

    func begin(_ request: GenerationRequest) async throws(ServiceFailure) { throw .unavailable }
    func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent { throw .notFound }
    func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool { throw .notFound }
    func shutdown() async {}
}
