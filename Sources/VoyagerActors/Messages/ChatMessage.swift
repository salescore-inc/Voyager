import ActorSystemCore

public enum ChatMessage: Codable, Sendable {
    case system(String)
    case user(String)
    case assistant(String)
}
