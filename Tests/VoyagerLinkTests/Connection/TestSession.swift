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
        let profile = ModelCapabilities(model: "fixture", contextTokens: 2048, maximumOutputTokens: 256,
            maximumImages: 1, maximumImageBytes: 256, maximumImagePixels: 64, maximumImageDimension: 8,
            supportsImagePlacement: true, maximumTokenInputImages: 0, supportsTokenTools: false)
        return ServiceStatus(generation: String(getpid()), readyWorkers: 1,
                             queuedRequests: waiting == nil ? 0 : 1, capabilities: profile)
    }

    func begin(_ request: GenerationRequest) throws(ServiceFailure) {
        guard self.request == nil else { throw .conflict }
        guard request.model == "fixture" else { throw .invalidRequest("model") }
        if request.id == "history" {
            guard request.imageMessageIndex == 0, request.messages.count == 3, request.images == ["AQI="]
            else { throw .invalidRequest("imageMessageIndex") }
        } else {
            guard request.messages.count == 1, request.imageMessageIndex == nil else { throw .invalidRequest("messages") }
        }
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
