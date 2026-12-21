import ActorSystemCore

public enum GenerationEvent: Codable, Sendable, Equatable {
    case text(String)
    /// A complete application response including measured cache reuse.
    case result(GenerationResult)
    case completed
    case lengthLimit
    case cancelled
}
