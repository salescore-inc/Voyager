import VoyagerActors

/// Native disposition after an assignment. Only the supervisor settles the slot.
package enum WorkerOutcome {
    /// Describes which native state survives a race between completion and cancellation.
    package enum Retention {
        case stateless
        case session
        case discard
    }

    /// A drained terminal, with the safety of retaining private state and the origin of the operation.
    case finished(GenerationEvent, retention: Retention = .stateless, user: Bool = true)
    /// A request-local error. A contaminated session requires a clean process on next use.
    case rejected(ServiceFailure, retain: Bool = true)
    /// A cancelled operation whose native protocol cannot acknowledge a drain.
    case recycleAfterCancellation
}
