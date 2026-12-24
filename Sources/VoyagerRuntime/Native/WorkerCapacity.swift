import Foundation
import Synchronization

/// One qualified process across the host. The endpoint lock excludes other hosts.
package final class WorkerCapacity: Sendable {
    /// One ticket owns the launch cost through teardown. It cannot release a later booking.
    final class Reservation {
        private let owner: WorkerCapacity
        fileprivate init(_ owner: WorkerCapacity) { self.owner = owner }
        deinit { owner.held.withLock { $0 = nil } }
    }

    package static let local = WorkerCapacity(check: WorkerResources.hasCapacity)
    private let held = Mutex<UInt64?>(nil)
    private let check: @Sendable (UInt64) throws -> Bool
    private let reclamationLimit: Duration

    /// Receives a fresh platform observation per launch, outside the mutex.
    package init(reclamationLimit: Duration = .seconds(10), check: @escaping @Sendable (UInt64) throws -> Bool) {
        self.reclamationLimit = reclamationLimit
        self.check = check
    }

    /// Reserves the slot and cost together. Failed measurement rolls back before returning.
    func reserve(bytes: UInt64, checkCancellation: () throws -> Void = {}) throws -> Reservation {
        let admitted = held.withLock { current in
            guard current == nil, bytes > 0 else { return false }
            current = bytes
            return true
        }
        guard admitted else { throw WorkerProcess.Failure.capacity }
        let reservation = Reservation(self)
        let deadline = ContinuousClock.now + reclamationLimit
        while true {
            try checkCancellation()
            if try check(bytes) { return reservation }
            // The kernel can still charge pages to a child that has already exited.
            guard ContinuousClock.now < deadline else { throw WorkerProcess.Failure.capacity }
            Thread.sleep(forTimeInterval: 0.1)
            guard ContinuousClock.now < deadline else { throw WorkerProcess.Failure.capacity }
        }
    }
}
