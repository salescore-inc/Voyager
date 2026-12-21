import Foundation
import VoyagerActors
import VoyagerLink
import VoyagerMuse
import VoyagerRuntime

/// Composes the qualified native worker and the shared admission pool.
struct LocalBackend: Backend {
    let directory: URL
    private let pool = Pool(validate: Prompt.validate)

    /// Starts one native instance under the host lock.
    func run(lock: Int32) async {
        await Driver.run(directory: directory, lock: lock, pool: pool)
    }

    /// Allocates a connection-scoped request owner.
    func session(generation: String) -> any InferenceSession {
        pool.session(generation: generation)
    }
}
