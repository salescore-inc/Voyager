import Foundation
import VoyagerActors

/// Deterministic transport fixture. No inference engine is involved.
actor TestSession: InferenceSession {
    private var request: GenerationRequest?
    private var emitted = false
    private var cancelled = false
    private var waiting: CheckedContinuation<GenerationEvent, Never>?
    private(set) var stopped = false

    func status() -> ServiceStatus {
        ServiceStatus(generation: String(getpid()), readyWorkers: 1, queuedRequests: waiting == nil ? 0 : 1)
    }

    func begin(_ request: GenerationRequest) throws(ServiceFailure) {
        guard self.request == nil else { throw .conflict }
        guard request.model == "fixture", request.messages.count == 1 else { throw .invalidRequest("messages") }
        self.request = request
    }

    func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent {
        guard let request, id == request.id else { throw .notFound }
        if cancelled { return .cancelled }
        if emitted {
            guard request.id == "waiting" else { return .completed }
            guard waiting == nil else { throw .conflict }
            return await withCheckedContinuation { waiting = $0 }
        }
        guard case .user(let message) = request.messages[0] else { throw .invalidRequest("messages") }
        emitted = true
        return .text(message)
    }

    func cancel(_ id: String, key: String) throws(ServiceFailure) -> Bool {
        guard let request, request.id == id else { throw .notFound }
        guard request.cancellationKey == key else { throw .unauthorized }
        cancelled = true
        waiting?.resume(returning: .cancelled)
        waiting = nil
        return true
    }

    func shutdown() {
        stopped = true
        waiting?.resume(returning: .cancelled)
        waiting = nil
    }
}
