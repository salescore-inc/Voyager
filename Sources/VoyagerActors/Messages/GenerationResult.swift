/// Native token accounting and the optional complete ATEM call.
public struct GenerationResult: Codable, Sendable, Equatable {
    public let call: String
    public let prompt: Int
    public let cached: Int
    public let generated: Int
    public let prefillMilliseconds: Int
    public let decodeMilliseconds: Int
    public let truncated: Bool

    /// Captures a validated terminal frame.
    public init(call: String, prompt: Int, cached: Int, generated: Int,
                prefillMilliseconds: Int, decodeMilliseconds: Int, truncated: Bool) {
        self.call = call
        self.prompt = prompt
        self.cached = cached
        self.generated = generated
        self.prefillMilliseconds = prefillMilliseconds
        self.decodeMilliseconds = decodeMilliseconds
        self.truncated = truncated
    }
}
