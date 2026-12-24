import VoyagerActors

/// A private prefix for the next conversation on this lease.
public struct PrefixRequest: Sendable {
    public let id: String
    public let cancellationKey: String
    public let tokens: [Int]

    /// Creates a cancellable operation from public, reusable input tokens.
    public init(id: String, cancellationKey: String, tokens: [Int]) {
        self.id = id
        self.cancellationKey = cancellationKey
        self.tokens = tokens
    }

    /// Requires explicit support so an older peer cannot treat the sample as a reply.
    package func encoded(for profile: ModelCapabilities?) throws(ServiceFailure) -> GenerationRequest {
        guard let profile, profile.model == Prompt.model, profile.supportsPrefill == true,
              !tokens.isEmpty else { throw .invalidRequest("prefill") }
        return .init(id: id, cancellationKey: cancellationKey, model: Prompt.model,
                     messages: [], maxTokens: 1, tokens: tokens, imageMessageIndex: nil, isPrefill: true)
    }
}

extension Service {
    /// Starts private prefix preparation. Read usage or cancellation with next(_:).
    public nonisolated func begin(prefill request: PrefixRequest) async throws {
        let peer = try await status()
        let input = try request.encoded(for: peer.capabilities)
        try await begin(input)
    }
}
