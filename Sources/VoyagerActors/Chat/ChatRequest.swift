import Foundation

/// Model-independent chat input. Each attachment belongs to its user turn.
public struct ChatRequest: Sendable {
    public enum Turn: Sendable {
        case system(String)
        case user(String, image: Data? = nil)
        case assistant(String)
    }

    public let id: String
    public let cancellationKey: String
    public let model: String
    public let messages: [Turn]
    public let maxTokens: Int
    public let conversationID: String

    public init(id: String, cancellationKey: String, model: String, messages: [Turn],
                maxTokens: Int, conversationID: String = "") {
        self.id = id
        self.cancellationKey = cancellationKey
        self.model = model
        self.messages = messages
        self.maxTokens = maxTokens
        self.conversationID = conversationID
    }

    /// Preserves v1 final-turn semantics unless the peer supports explicit positions.
    package func encoded(for profile: ModelCapabilities?) throws(ServiceFailure) -> GenerationRequest {
        if let profile, profile.model != model { throw .invalidRequest("model") }
        var turns = [ChatMessage]()
        var images = [String]()
        var position: Int?
        for (index, message) in messages.enumerated() {
            switch message {
            case .system(let text): turns.append(.system(text))
            case .assistant(let text): turns.append(.assistant(text))
            case .user(let text, let image):
                turns.append(.user(text))
                guard let image else { continue }
                guard images.isEmpty, (profile?.maximumImages ?? 1) > 0 else { throw .invalidRequest("images") }
                if let profile, image.count > profile.maximumImageBytes { throw .invalidRequest("image") }
                if index != messages.count - 1 {
                    guard profile?.supportsImagePlacement == true else { throw .invalidRequest("imageMessageIndex") }
                    position = index
                }
                images.append(image.base64EncodedString())
            }
        }
        return GenerationRequest(id: id, cancellationKey: cancellationKey, model: model, messages: turns,
                                 maxTokens: maxTokens, conversationID: conversationID, images: images,
                                 imageMessageIndex: position)
    }
}

extension Service {
    /// Checks the current peer before submitting a turn-bound chat request.
    public nonisolated func begin(chat request: ChatRequest) async throws {
        let peer = try await status()
        let input = try request.encoded(for: peer.capabilities)
        try await begin(input)
    }
}
