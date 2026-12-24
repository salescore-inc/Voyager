import Foundation
import OSLog
import VoyagerActors
import VoyagerLink
import VoyagerRuntime

/// Composes the qualified native worker and the shared admission pool.
struct LocalBackend: Backend {
    let directory: URL
    let managed: Bool
    private let pool = Pool(capabilities: Prompt.capabilities, prepare: Prompt.prepare)

    /// Supplies the native factory and host-specific diagnostic sink to Runtime.
    func run(lock: Int32) async {
        let mode: WorkerSupervisor.Mode = managed ? .managed : .standalone(reportZeroOnExit: true)
        let prepare = Driver.preparation { check in
            let assets = try Assets(directory: directory, check: check)
            return { try Child(assets: assets, lock: lock) }
        }
        await WorkerSupervisor.run(pool: pool, mode: mode, ready: { !managed || Assets.downloaded },
                                   report: Self.report, prepare: prepare)
    }

    private static func report(stage: String, reason: String) {
        Logger(subsystem: "jp.salescore.orion.voyager", category: "worker")
            .error("Worker stopped at \(stage, privacy: .public): \(reason, privacy: .public)")
        FileHandle.standardError.write(Data("Muse offline: \(reason)\n".utf8))
    }

    /// Allocates a connection-scoped request owner.
    func session(generation: String) -> any InferenceSession {
        pool.session(generation: generation)
    }
}
