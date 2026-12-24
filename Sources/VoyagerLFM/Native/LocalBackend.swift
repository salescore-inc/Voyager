import Foundation
import Synchronization
import VoyagerActors
import VoyagerLink
import VoyagerRuntime

/// Owns one standalone driver and the pool shared by its leased clients.
struct LocalBackend: Backend {
    private final class Stop: Sendable { let flag = Mutex(false) }
    let directory: URL
    let profile: Profile
    let pool: Pool

    init(directory: URL, profile: Profile) {
        self.directory = directory
        self.profile = profile
        pool = Pool { request throws(ServiceFailure) in try profile.validate(request) }
    }

    func session(generation: String) -> any InferenceSession {
        pool.session(generation: generation)
    }

    /// Keeps blocking pipe I/O off the cooperative executor until the child is reaped.
    func run(lock: Int32) async {
        let stop = Stop()
        defer { pool.finishSupervision() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                Thread.detachNewThread {
                    defer { continuation.resume() }
                    do {
                        let check = {
                            if stop.flag.withLock({ $0 }) { throw CancellationError() }
                        }
                        while true {
                            try check()
                            try autoreleasepool {
                                let assets = try Assets(directory: directory, profile: profile, check: check)
                                try check()
                                let driver = try Driver(assets: assets, lock: lock)
                                try driver.serve(pool: pool, check: check)
                            }
                        }
                    } catch is CancellationError {
                        // Host shutdown.
                    } catch {
                        let reason = (error as? WorkerProcess.Failure).map { String(describing: $0) } ?? "startup or frame failure"
                        FileHandle.standardError.write(Data("LFM3 offline: \(reason)\n".utf8))
                    }
                }
            }
        } onCancel: {
            stop.flag.withLock { $0 = true }
        }
    }
}
