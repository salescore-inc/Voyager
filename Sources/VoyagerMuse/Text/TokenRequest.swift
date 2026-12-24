import VoyagerActors

/// Advanced preformatted Muse input. Images replace placeholder spans in order.
public struct TokenRequest: Sendable {
    public let id: String
    public let cancellationKey: String
    public let conversationID: String
    public let tokens: [Int]
    public let maxTokens: Int
    public let images: [String]
    public let tools: [String]
    public let recipient: String

    public init(id: String, cancellationKey: String, conversationID: String, tokens: [Int],
                maxTokens: Int, images: [String] = [], tools: [String] = [], recipient: String = "") {
        self.id = id
        self.cancellationKey = cancellationKey
        self.conversationID = conversationID
        self.tokens = tokens
        self.maxTokens = maxTokens
        self.images = images
        self.tools = tools
        self.recipient = recipient
    }

    /// Translates the native request without exposing model routing to chat callers.
    package func encoded() throws(ServiceFailure) -> GenerationRequest {
        guard !conversationID.isEmpty, !tokens.isEmpty else { throw .invalidRequest("input") }
        return GenerationRequest(id: id, cancellationKey: cancellationKey, model: Prompt.model,
                                 messages: [], maxTokens: maxTokens, conversationID: conversationID,
                                 tokens: tokens, images: images, tools: tools, recipient: recipient)
    }
}

extension Service {
    /// Submits a Muse token stream with native accounting and tool routing.
    public nonisolated func begin(tokens request: TokenRequest) async throws {
        let input = try request.encoded()
        try await begin(input)
    }
}
