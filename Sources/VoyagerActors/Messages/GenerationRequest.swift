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
    /// One base64 JPEG for the last user message, or JPEGs in placeholder order for pretokenized Muse input.
    /// Message input supports up to 3 MiB before encoding. Omit tokens and recipient for this mode.
    public let images: [String]
    /// Allowed recipients and any prefilled destination.
    public let tools: [String]
    public let recipient: String

    /// Zero-based user message owning the JPEG. Nil preserves final-turn binding.
    public let imageMessageIndex: Int?

    /// Only the explicit prefix operation sets this field. Absent on legacy inputs.
    public let isPrefill: Bool?

    /// Creates a transcript or an already templated request.
    public init(id: String, cancellationKey: String, model: String, messages: [ChatMessage], maxTokens: Int,
                conversationID: String = "", tokens: [Int] = [], images: [String] = [],
                tools: [String] = [], recipient: String = "") {
        self.init(id: id, cancellationKey: cancellationKey, model: model, messages: messages,
                  maxTokens: maxTokens, conversationID: conversationID, tokens: tokens, images: images,
                  tools: tools, recipient: recipient, imageMessageIndex: nil)
    }

    /// Explicit placement is reserved for peers advertising the extension.
    package init(id: String, cancellationKey: String, model: String, messages: [ChatMessage], maxTokens: Int,
                 conversationID: String = "", tokens: [Int] = [], images: [String] = [],
                 tools: [String] = [], recipient: String = "", imageMessageIndex: Int?, isPrefill: Bool? = nil) {
        self.isPrefill = isPrefill
        self.imageMessageIndex = imageMessageIndex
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
