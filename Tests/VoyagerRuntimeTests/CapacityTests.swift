import Synchronization
import VoyagerActors
@testable import VoyagerRuntime
import XCTest

final class CapacityTests: XCTestCase {
    func testExclusiveBookingAndRollback() throws {
        let capacity = WorkerCapacity { bytes in
            if bytes > 10 { throw WorkerProcess.Failure.capacity }
            return true
        }
        XCTAssertThrowsError(try capacity.reserve(bytes: 11))
        let ticket = try capacity.reserve(bytes: 10)
        try withExtendedLifetime(ticket) {
            XCTAssertThrowsError(try capacity.reserve(bytes: 1))
        }
    }

    func testReclamationAndCancellationBeforeLaunch() throws {
        let probes = Mutex(0)
        let capacity = WorkerCapacity { _ in probes.withLock { $0 += 1; return $0 == 2 || $0 >= 4 } }
        do {
            let ticket = try capacity.reserve(bytes: 1)
            withExtendedLifetime(ticket) { XCTAssertEqual(probes.withLock { $0 }, 2) }
        }
        XCTAssertThrowsError(try capacity.reserve(bytes: 1) {
            if probes.withLock({ $0 == 3 }) { throw CancellationError() }
        }) { XCTAssertTrue($0 is CancellationError) }
        _ = try capacity.reserve(bytes: 1)
        XCTAssertEqual(probes.withLock { $0 }, 4)
        let pressured = WorkerCapacity(reclamationLimit: .zero) { _ in false }
        XCTAssertThrowsError(try pressured.reserve(bytes: 1))
    }

    private final class Meter: Sendable {
        let checks = Mutex(0)
        let sends = Mutex<[String]>([])
        func measure(_ bytes: UInt64) throws -> Bool {
            let count = checks.withLock { count in count += 1; return count }
            if count == 2 { throw WorkerProcess.Failure.capacity }
            return true
        }
    }

    private final class Driver: WorkerDriver {
        let meter: Meter
        init(_ meter: Meter) { self.meter = meter }
        func qualify() throws {}
        func pollIdle() throws { Thread.sleep(forTimeInterval: 0.001) }
        func execute(_ job: Generation) throws -> WorkerOutcome {
            meter.sends.withLock { $0.append(job.request.id) }
            return .finished(.completed)
        }
    }

    func testPrivateResetRechecksBudgetAndRejectsWithoutSending() async throws {
        let pool = Pool { $0 }
        let meter = Meter()
        let capacity = WorkerCapacity(check: meter.measure)
        let server = Task {
            await WorkerSupervisor.run(pool: pool, mode: .managed, profile: .init(bytes: 10, cache: .conversation),
                                       capacity: capacity, report: { _, _ in }) { _ in { Driver(meter) } }
        }
        defer {
            server.cancel()
            await server.value
            do { _ = try capacity.reserve(bytes: 10) }
            catch { XCTFail("Leaked reservation: \(error)") }
        }
        let client = pool.session(generation: "g")
        let deadline = ContinuousClock.now + .seconds(5)
        while try await client.status().readyWorkers == 0 {
            guard ContinuousClock.now < deadline else { throw ServiceFailure.unavailable }
            try await Task.sleep(for: .milliseconds(2))
        }
        for id in ["first", "repeat", "denied", "fresh"] {
            try await client.begin(.init(id: id, cancellationKey: "k", model: "m", messages: [.user("input")],
                                         maxTokens: 2, conversationID: id == "repeat" ? "first" : id))
            do {
                let result = try await client.next(id)
                XCTAssertNotEqual(id, "denied")
                XCTAssertEqual(result, .completed)
            } catch ServiceFailure.unavailable {
                XCTAssertEqual(id, "denied")
            }
        }
        XCTAssertEqual(meter.sends.withLock { $0 }, ["first", "repeat", "fresh"])
        XCTAssertEqual(meter.checks.withLock { $0 }, 3)
        await client.shutdown()
    }
}
