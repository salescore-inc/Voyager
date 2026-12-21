import Foundation
import NIOCore
import VoyagerActors

/// Only a verified lease RPC promotes a pending channel to a live client.
actor ManagedLifetime {
    /// The channel accepting new clients.
    private let listener: any Channel
    /// Whether the last lease release stops the listener.
    private let managed: Bool
    /// Channels awaiting lease acquisition, indexed by connection identity.
    private var pending: [UUID: any Channel] = [:]
    /// Connections holding a lease.
    private var leases: Set<UUID> = []
    /// Whether shutdown has begun.
    private var closing = false

    /// Creates a lifetime bound to the supplied listener.
    init(listener: any Channel, managed: Bool) {
        self.listener = listener
        self.managed = managed
    }

    /// Reserves a pending slot and returns its identity, or nil if admission is closed.
    func admit(_ channel: any Channel) -> UUID? {
        guard !closing, pending.count + leases.count < 64 else { return nil }
        let id = UUID()
        pending[id] = channel
        return id
    }

    /// Promotes a pending connection to a lease exactly once.
    func acquire(_ id: UUID) throws(ServiceFailure) {
        guard !closing else { throw .unavailable }
        if leases.contains(id) { return }
        guard let channel = pending.removeValue(forKey: id), channel.isActive else {
            throw .interrupted
        }
        leases.insert(id)
    }

    /// Closes a connection if it still awaits registration.
    func expire(_ id: UUID) {
        pending.removeValue(forKey: id)?.close(promise: nil)
    }

    /// Removes the connection and reevaluates shutdown after a lease ends.
    func release(_ id: UUID) {
        pending.removeValue(forKey: id)
        if leases.remove(id) != nil { closeIfIdle() }
    }

    /// Closes a managed listener and its pending connections when no leases remain.
    func closeIfIdle() {
        guard managed, !closing, leases.isEmpty else { return }
        closing = true
        listener.close(promise: nil)
        for channel in pending.values { channel.close(promise: nil) }
        pending.removeAll()
    }
}
