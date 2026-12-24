import ActorSystemCore

public struct ServiceStatus: Codable, Sendable {
    public let generation: String
    public let readyWorkers: Int
    public let queuedRequests: Int

    /// Nil for a management-only endpoint or a peer predating discovery.
    public let capabilities: ModelCapabilities?

    public init(generation: String, readyWorkers: Int, queuedRequests: Int) {
        self.init(generation: generation, readyWorkers: readyWorkers, queuedRequests: queuedRequests, capabilities: nil)
    }

    public init(generation: String, readyWorkers: Int, queuedRequests: Int, capabilities: ModelCapabilities?) {
        self.capabilities = capabilities
        self.generation = generation
        self.readyWorkers = readyWorkers
        self.queuedRequests = queuedRequests
    }
}
