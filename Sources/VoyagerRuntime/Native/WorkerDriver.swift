/// One thread-confined native instance. Releasing the driver reaps its child.
package protocol WorkerDriver: AnyObject {
    /// Proves the backend's native capabilities with a private generation.
    func qualify() throws

    /// Whether private state is safe to keep while idle or for a particular assignment.
    func canReuse(for job: Generation?) -> Bool

    /// Polls for unsolicited frames or transport loss during one bounded interval.
    func pollIdle() throws

    /// Handles one assignment. Throw only when the worker can no longer serve.
    func execute(_ job: Generation) throws -> WorkerOutcome
}

extension WorkerDriver {
    /// A stateless backend can keep its process across leases.
    package func canReuse(for job: Generation?) -> Bool { true }
}
