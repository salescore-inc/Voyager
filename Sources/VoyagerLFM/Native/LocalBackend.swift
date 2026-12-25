import Foundation
import VoyagerActors
import VoyagerLink
import VoyagerRuntime

/// Owns one driver and the pool shared by its leased clients.
struct LocalBackend: Backend {
    let directory: URL
    let pool: Pool
    let managed: Bool

    init(directory: URL, profile: Profile, managed: Bool = false) {
        self.managed = managed
        self.directory = directory
        pool = Pool(capabilities: profile.capabilities, prepare: profile.prepare)
    }

    func session(generation: String) -> any InferenceSession {
        pool.session(generation: generation)
    }

    /// Supplies verified native inputs. Runtime owns cancellation, recovery and slot transitions.
    func run(lock: Int32) async {
        await WorkerSupervisor.run(pool: pool, mode: managed ? .managed : .standalone(reportZeroOnExit: false),
                                   profile: .init(bytes: 4 << 30, cache: .stateless),
                                   ready: { !managed || Assets.downloaded }, report: { _, reason in
            FileHandle.standardError.write(Data("LFM3 offline: \(reason)\n".utf8))
        }) { check in
            let assets = try Assets(directory: directory, check: check)
            return { try Driver(assets: assets, lock: lock, check: check) }
        }
    }
}
