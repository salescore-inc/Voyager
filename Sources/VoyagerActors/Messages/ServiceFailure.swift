import ActorSystemCore

public enum ServiceFailure: Error, Codable, Sendable, Equatable {
    case invalidRequest(String)
    case unavailable
    case unauthorized
    case notFound
    case conflict
    case overloaded
    case interrupted
}
