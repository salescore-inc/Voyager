import ActorSystemCore

public struct ServiceStatus: Codable, Sendable {
    public let generation: String
    public let readyWorkers: Int
    public let queuedRequests: Int

    public init(generation: String, readyWorkers: Int, queuedRequests: Int) {
        self.generation = generation
        self.readyWorkers = readyWorkers
        self.queuedRequests = queuedRequests
    }
}
