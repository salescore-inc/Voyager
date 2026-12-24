import Foundation
import VoyagerRuntime
import VoyagerActors

/// A target model and its matching Liquid AI DFlash2 drafter.
public enum Profile: String, Sendable, CaseIterable {
    case vision = "lfm3-vl-2b"

    /// LFM uses a bounded native vision input with a separate context budget.
    var capabilities: ModelCapabilities {
        ModelCapabilities(model: rawValue, contextTokens: 8192, maximumOutputTokens: 1024)
    }

    /// Checks the transcript before the pool reserves its slot.
    func prepare(_ request: GenerationRequest) throws(ServiceFailure) -> GenerationRequest {
        guard request.isPrefill != true else { throw .invalidRequest("prefill") }
        guard request.model == rawValue else { throw .invalidRequest("model") }
        guard (1...capabilities.maximumOutputTokens).contains(request.maxTokens) else { throw .invalidRequest("maxTokens") }
        guard request.tokens.isEmpty, request.tools.isEmpty, request.recipient.isEmpty,
              request.conversationID.utf8.count <= 1024, (1...256).contains(request.messages.count)
        else { throw .invalidRequest("input") }
        var userTurn = true
        var bytes = 0
        for (index, message) in request.messages.enumerated() {
            let text: String
            switch message {
            case .system(let value) where index == 0: text = value
            case .user(let value) where userTurn: text = value; userTurn = false
            case .assistant(let value) where !userTurn: text = value; userTurn = true
            default: throw .invalidRequest("messages")
            }
            bytes += text.utf8.count
            guard bytes <= 32768 else { throw .invalidRequest("context") }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !text.contains("<|"), !text.contains("<__media_") else { throw .invalidRequest("messages") }
        }
        guard !userTurn else { throw .invalidRequest("messages") }
        return try MessageImage(maximumEdge: 1280).prepare(request, for: capabilities)
    }

    /// Maps the validated transcript to the embedded template, with one optional turn-bound JPEG.
    static func messages(for request: GenerationRequest) -> [[String: Any]] {
        request.messages.enumerated().map { index, message in
            switch message {
            case .system(let text): return ["role": "system", "content": text]
            case .assistant(let text): return ["role": "assistant", "content": text]
            case .user(let text):
                guard index == (request.imageMessageIndex ?? request.messages.count - 1), let image = request.images.first else {
                    return ["role": "user", "content": text]
                }
                let parts: [[String: Any]] = [
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + image]],
                    ["type": "text", "text": text]
                ]
                return ["role": "user", "content": parts]
            }
        }
    }
}
