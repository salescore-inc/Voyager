import ActorSystemCore

public struct GenerationRequest: Codable, Sendable {
    public let id: String
    public let cancellationKey: String
    public let model: String
    public let messages: [ChatMessage]
    public let maxTokens: Int

    public init(id: String, cancellationKey: String, model: String, messages: [ChatMessage], maxTokens: Int) {
        self.id = id
        self.cancellationKey = cancellationKey
        self.model = model
        self.messages = messages
        self.maxTokens = maxTokens
    }
}
