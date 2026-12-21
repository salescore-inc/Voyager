/// A connection can acquire its own lease. Closing the transport releases it.
public protocol LeaseProviding: Sendable {
    /// Acquires this connection’s lease and returns the service status.
    func acquireLease() async throws(ServiceFailure) -> ServiceStatus
}
