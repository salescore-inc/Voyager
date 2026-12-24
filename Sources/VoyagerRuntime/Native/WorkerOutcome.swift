import VoyagerActors

/// Native disposition after an assignment. Runtime decides cache retention and settlement.
package enum WorkerOutcome {
    /// A drained generation terminal.
    case finished(GenerationEvent)
    /// A request-local error.
    case rejected(ServiceFailure)
    /// A cancelled operation whose native protocol cannot acknowledge a drain.
    case recycleAfterCancellation
}
