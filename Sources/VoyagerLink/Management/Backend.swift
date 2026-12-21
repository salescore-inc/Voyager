import VoyagerActors

/// A standalone backend scoped to the host's exclusive ownership.
package protocol Backend: Sendable {
    /// Serves until cancelled. The descriptor is borrowed until this operation returns.
    func run(lock: Int32) async
    /// Creates an isolated request owner for one verified connection.
    func session(generation: String) -> any InferenceSession
}
