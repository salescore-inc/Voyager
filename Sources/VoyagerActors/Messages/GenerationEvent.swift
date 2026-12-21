import ActorSystemCore

public enum GenerationEvent: Codable, Sendable, Equatable {
    case text(String)
    case completed
    case lengthLimit
    case cancelled
}
