import ActorSystemDistributed
import Distributed

public distributed actor VoyagerService {
    public typealias ActorSystem = SwiftActorSystem

    private let session: any InferenceSession

    public init(actorSystem: ActorSystem, session: any InferenceSession) {
        self.actorSystem = actorSystem
        self.session = session
    }

    public distributed func status() async throws(ServiceFailure) -> ServiceStatus {
        try await session.status()
    }

    public distributed func begin(_ request: GenerationRequest) async throws(ServiceFailure) {
        guard !request.id.isEmpty else { throw .invalidRequest("id") }
        guard !request.cancellationKey.isEmpty else { throw .invalidRequest("cancellationKey") }
        guard !request.model.isEmpty else { throw .invalidRequest("model") }
        guard !request.messages.isEmpty else { throw .invalidRequest("messages") }
        guard request.maxTokens > 0 else { throw .invalidRequest("maxTokens") }
        try await session.begin(request)
    }

    public distributed func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent {
        guard !id.isEmpty else { throw .invalidRequest("id") }
        return try await session.next(id)
    }

    public distributed func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool {
        guard !id.isEmpty else { throw .invalidRequest("id") }
        guard !key.isEmpty else { throw .invalidRequest("cancellationKey") }
        return try await session.cancel(id, key: key)
    }
}
