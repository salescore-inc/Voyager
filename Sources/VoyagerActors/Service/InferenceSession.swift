/// One connection's view of the runtime. Closing a session must unblock all outstanding reads.
public protocol InferenceSession: Sendable {
    func status() async throws(ServiceFailure) -> ServiceStatus
    func begin(_ request: GenerationRequest) async throws(ServiceFailure)
    func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent
    func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool
    func shutdown() async
}
