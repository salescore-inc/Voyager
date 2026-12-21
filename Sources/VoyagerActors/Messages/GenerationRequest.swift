import ActorSystemCore

public struct GenerationRequest: Codable, Sendable {
    public let id: String
    public let cancellationKey: String
    public let model: String
    public let messages: [ChatMessage]
    public let maxTokens: Int

    /// Opaque client scope, additionally isolated by the service connection.
    public let conversationID: String
    /// Complete Glimmer input including image placeholder spans.
    public let tokens: [Int]
    /// JPEG payloads in placeholder order.
    public let images: [String]
    /// Allowed recipients and any prefilled destination.
    public let tools: [String]
    public let recipient: String

    /// Creates a transcript or an already templated request.
    public init(id: String, cancellationKey: String, model: String, messages: [ChatMessage], maxTokens: Int,
                conversationID: String = "", tokens: [Int] = [], images: [String] = [],
                tools: [String] = [], recipient: String = "") {
        self.conversationID = conversationID
        self.tokens = tokens
        self.images = images
        self.tools = tools
        self.recipient = recipient
        self.id = id
        self.cancellationKey = cancellationKey
        self.model = model
        self.messages = messages
        self.maxTokens = maxTokens
    }
}
