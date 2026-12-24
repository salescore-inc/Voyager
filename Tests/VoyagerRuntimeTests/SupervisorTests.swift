import Foundation
import Synchronization
import VoyagerActors
@testable import VoyagerRuntime
import XCTest

/// Checks the lifetime of the actual shared supervisor without loading a model.
final class SupervisorTests: XCTestCase {
    private final class Record: Sendable {
        let events = Mutex<[String]>([])
        func append(_ value: String) { events.withLock { $0.append(value) } }
    }

    private final class Probe: WorkerDriver {
        let record: Record
        let failProbe: Bool

        init(_ record: Record, failProbe: Bool) {
            self.record = record
            self.failProbe = failProbe
            record.append("launch")
        }

        deinit { record.append("reap") }

        func qualify() throws {
            record.append("probe")
            if failProbe { throw WorkerProcess.Failure.exited }
        }

        func pollIdle() throws { Thread.sleep(forTimeInterval: 0.001) }

        func execute(_ job: Generation) throws -> WorkerOutcome {
            record.append(job.request.id)
            switch job.request.id {
            case "cancel":
                job.finish(.success(.cancelled))
                return .recycleAfterCancellation
            case "refuse": return .rejected(.interrupted)
            case "prefill": return .finished(.completed)
            case "aborted": return .finished(.cancelled)
            case "lost-race", "drained":
                job.finish(.success(.cancelled))
                return .finished(.completed)
            default: throw WorkerProcess.Failure.exited
            }
        }
    }

    private func run(_ ids: [String], failProbe: Bool = false) async throws -> [String] {
        let record = Record()
        let pool = Pool { $0 }
        let task = Task {
            await WorkerSupervisor.run(pool: pool, mode: .managed,
                                       profile: .init(bytes: 1, cache: ids.contains("drained") ? .stateless : .conversation),
                                       capacity: WorkerCapacity { _ in true }, report: { _, _ in }) { _ in
                record.append("verify")
                return { Probe(record, failProbe: failProbe) }
            }
        }
        defer {
            task.cancel()
            await task.value
        }
        let session = pool.session(generation: "supervisor")
        let deadline = ContinuousClock.now + .seconds(5)
        for id in ids {
            while try await session.status().readyWorkers == 0 {
                guard ContinuousClock.now < deadline else { throw ServiceFailure.unavailable }
                try await Task.sleep(for: .milliseconds(2))
            }
            try await session.begin(.init(id: id, cancellationKey: "key", model: "test",
                                          messages: [.user("question")], maxTokens: 5, imageMessageIndex: nil, isPrefill: id == "prefill" || id == "aborted"))
            do {
                let event = try await session.next(id)
                XCTAssertEqual(event, id == "prefill" ? .completed : .cancelled)
                XCTAssertTrue(["cancel", "lost-race", "drained", "prefill", "aborted"].contains(id))
            } catch {
                XCTAssertEqual(error, .interrupted)
                XCTAssertTrue(["first", "second", "refuse"].contains(id))
            }
        }
        while ContinuousClock.now < deadline {
            do { _ = try await session.status() }
            catch ServiceFailure.unavailable { return record.events.withLock { $0 } }
            try await Task.sleep(for: .milliseconds(2))
        }
        throw ServiceFailure.conflict
    }

    func testRecoveryReapsBeforeRequalificationAndNeverReplays() async throws {
        let attempt = ["verify", "launch", "probe"]
        let events = try await run(["first", "refuse", "cancel", "prefill", "lost-race", "second"])
        var expected = attempt + ["first", "reap"]
        expected += attempt + ["refuse", "reap", "launch", "cancel", "reap"]
        expected += attempt + ["prefill", "lost-race", "reap", "launch", "second", "reap"]
        XCTAssertEqual(events, expected)
    }

    func testDrainedStatelessCancellationDoesNotLaunchAnUnqualifiedChild() async throws {
        let events = try await run(["first", "drained", "second"])
        let attempt = ["verify", "launch", "probe"]
        let expected = attempt + ["first", "reap"] + attempt + ["drained", "second", "reap"]
        XCTAssertEqual(events, expected)
    }

    func testNativeCancellationCannotSeedConversation() async throws {
        let events = try await run(["first", "aborted", "second"])
        let attempt = ["verify", "launch", "probe"]
        let expected = attempt + ["first", "reap"] + attempt + ["aborted", "reap", "launch", "second", "reap"]
        XCTAssertEqual(events, expected)
    }

    func testQualificationFailureDoesNotReplace() async throws {
        let events = try await run([], failProbe: true)
        XCTAssertEqual(events, ["verify", "launch", "probe", "reap"])
    }
}
