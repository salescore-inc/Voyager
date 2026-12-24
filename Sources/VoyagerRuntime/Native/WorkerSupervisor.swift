import Foundation
import Synchronization
import VoyagerActors

/// Owns one verified worker slot and its sequence of non-overlapping native processes.
package final class WorkerSupervisor {
    /// Standalone endpoints retain their existing terminal status contracts.
    package enum Mode: Sendable {
        case managed
        case standalone(reportZeroOnExit: Bool)
    }

    /// The backend declares its native state and measured per-process memory requirement.
    package struct Profile: Sendable {
        package enum Cache: Sendable { case stateless, conversation }
        let bytes: UInt64
        let cache: Cache

        package init(bytes: UInt64, cache: Cache) {
            self.bytes = bytes
            self.cache = cache
        }
    }

    /// A driver factory bound to verified assets and the host's borrowed lock.
    package typealias Launch = () throws -> any WorkerDriver
    /// Verifies backend inputs before reservation and qualification.
    package typealias Preparation = @Sendable (_ check: @escaping () throws -> Void) throws -> Launch
    /// Receives a stage name and a content-free error category.
    package typealias Report = @Sendable (String, String) -> Void

    /// Only this signal crosses from task cancellation to the blocking worker thread.
    private final class Stop: Sendable {
        let requested = Mutex(false)
        var isSet: Bool { requested.withLock { $0 } }

        func check() throws {
            if isSet { throw CancellationError() }
        }
    }

    private let pool: Pool
    private let stop: Stop
    private let mode: Mode
    private let profile: Profile
    private let capacity: WorkerCapacity
    private var reservation: WorkerCapacity.Reservation?
    private var scope: SessionScope?
    private var driver: (any WorkerDriver)?
    private var stage = Stage.assets
    private var replacementAvailable = true

    private enum Stage: String { case assets, qualification, serving }

    private init(pool: Pool, mode: Mode, stop: Stop, profile: Profile, capacity: WorkerCapacity) {
        self.capacity = capacity
        self.profile = profile
        self.pool = pool
        self.mode = mode
        self.stop = stop
    }

    /// Waits for optional host assets, then joins the dedicated thread before returning the lock.
    package static func run(pool: Pool, mode: Mode, profile: Profile,
                            capacity: WorkerCapacity = .local, ready: @Sendable () -> Bool = { true },
                            report: @escaping Report, prepare: @escaping Preparation) async {
        defer {
            switch mode {
            case .managed, .standalone(reportZeroOnExit: false): pool.finishSupervision()
            case .standalone(reportZeroOnExit: true): break
            }
        }
        while !ready() {
            do { try await Task.sleep(for: .seconds(1)) }
            catch { return }
        }
        let stop = Stop()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                Thread.detachNewThread {
                    defer { continuation.resume() }
                    let supervisor = WorkerSupervisor(pool: pool, mode: mode, stop: stop, profile: profile, capacity: capacity)
                    supervisor.supervise(prepare, report: report)
                }
            }
        } onCancel: {
            stop.requested.withLock { $0 = true }
        }
    }

    /// Only qualified transport loss may spend a managed replacement. Never replay a generation.
    private func supervise(_ prepare: Preparation, report: Report) {
        while !stop.isSet {
            do {
                try autoreleasepool { try serve(prepare) }
            } catch {
                if stop.isSet { return }
                let failure = error as? WorkerProcess.Failure
                report(stage.rawValue, failure?.category ?? "unexpected")
                guard case .managed = mode, stage == .serving, replacementAvailable else { return }
                switch failure {
                case .exited, .deadline: replacementAvailable = false
                default: return
                }
            }
        }
    }

    /// Book before spawning, including after a private session reset.
    private func start(_ launch: Launch, for job: Generation? = nil) throws {
        func check() throws {
            try stop.check()
            if job?.cancelled == true { throw CancellationError() }
        }
        let ticket = try capacity.reserve(bytes: profile.bytes, checkCancellation: check)
        try check()
        driver = try launch()
        reservation = ticket
    }

    /// The synchronous driver destructor joins the child before releasing its budget.
    private func reap() {
        scope = nil
        driver = nil
        reservation = nil
    }

    /// Borrow the initial driver for the probe only, so a later reset can release it.
    private func qualify() throws {
        guard let driver else { throw WorkerProcess.Failure.exited }
        try driver.qualify()
    }

    /// A normal return means a cancelled operation requires full requalification.
    private func serve(_ prepare: Preparation) throws {
        stage = .assets
        let launch = try prepare(stop.check)
        try stop.check()
        stage = .qualification
        defer { reap() }
        try start(launch)
        try stop.check()
        try qualify()
        try stop.check()
        stage = .serving
        let slot = pool.register()
        defer { pool.retire(slot) }
        while true {
            try stop.check()
            let recycle = try autoreleasepool { try step(slot: slot, launch: launch) }
            if recycle { return }
        }
    }

    /// Keeps private cache resets inside a qualified slot and fault replacement outside it.
    private func step(slot: UUID, launch: Launch) throws -> Bool {
        let job = pool.assignment(for: slot)
        if scope?.allows(job) == false { reap() }
        guard let job else {
            if let driver { try driver.pollIdle() }
            else { Thread.sleep(forTimeInterval: 0.05) }
            return false
        }
        if job.cancelled {
            pool.release(slot, generation: job, result: .cancelled)
            return false
        }
        try stop.check()
        if driver == nil {
            do { try start(launch, for: job) }
            catch is CancellationError where job.cancelled {
                pool.release(slot, generation: job, result: .cancelled)
                return false
            } catch WorkerProcess.Failure.capacity {
                pool.reject(slot, generation: job, failure: .unavailable)
                return false
            }
        }
        try stop.check()
        guard let outcome = try driver?.execute(job) else { throw WorkerProcess.Failure.exited }
        switch outcome {
        case .recycleAfterCancellation:
            guard job.cancelled else { throw WorkerProcess.Failure.protocolViolation }
            return true
        case .rejected(let failure):
            if profile.cache == .conversation { reap() }
            pool.reject(slot, generation: job, failure: failure)
        case .finished(let result):
            let completed: Bool
            switch result {
            case .text: throw WorkerProcess.Failure.protocolViolation
            case .completed: completed = true
            case .result(let usage): completed = !usage.truncated
            default: completed = false
            }
            let prefix = job.request.isPrefill == true
            let eligible = !job.cancelled && !job.lifetime.ended
            if profile.cache == .conversation {
                if eligible && job.request.images.isEmpty && completed {
                    scope = SessionScope(job)
                } else {
                    reap()
                }
            }
            let committed = pool.release(slot, generation: job, result: result)
            if !committed && scope != nil { reap() }
            if committed && eligible && completed && !prefix { replacementAvailable = true }
        }
        return false
    }
}
