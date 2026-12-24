import Synchronization
import VoyagerActors
@testable import VoyagerMuse
import VoyagerRuntime
import XCTest

/// Exercises the real supervisor, wire protocol and pool against a scripted worker.
final class DriverTests: XCTestCase {
    private typealias Script = ScriptedWorker.Script

    private func withDriver(managed: Bool, perform: (Pool) async throws -> Void) async throws {
        let pool = Pool(capabilities: Prompt.capabilities, prepare: Prompt.prepare)
        let mode: WorkerSupervisor.Mode = managed ? .managed : .standalone(reportZeroOnExit: true)
        let prepare = Driver.preparation { _ in { ScriptedWorker() } }
        let driver = Task {
            await WorkerSupervisor.run(pool: pool, mode: mode, profile: .init(bytes: 1, cache: .conversation),
                                       capacity: WorkerCapacity { _ in true }, report: { _, _ in }, prepare: prepare)
        }
        defer {
            driver.cancel()
            await driver.value
        }
        try await waitForWorkers(1, in: pool)
        try await perform(pool)
    }

    private func waitForWorkers(_ count: Int, in pool: Pool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        let session = pool.session(generation: "test")
        while true {
            do {
                let status = try await session.status()
                if status.readyWorkers == count { return }
            } catch ServiceFailure.unavailable where count == 0 { return }
            guard ContinuousClock.now < deadline else { throw ServiceFailure.unavailable }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    private func generate(_ prompt: String, in pool: Pool) async throws -> String {
        let session = pool.session(generation: "test")
        try await session.begin(.init(id: "one", cancellationKey: "key", model: Prompt.model,
                                      messages: [.user(prompt)], maxTokens: 64))
        var text = ""
        while case .text(let delta) = try await session.next("one") { text += delta }
        await session.shutdown()
        return text
    }

    private func assertFailure(_ script: Script, _ expected: ServiceFailure, in pool: Pool) async throws {
        do {
            _ = try await generate(script.rawValue, in: pool)
            XCTFail("Accepted \(script)")
        } catch let failure as ServiceFailure { XCTAssertEqual(failure, expected, "\(script)") }
    }

    func testRequestFailuresKeepTheWorkerAvailable() async throws {
        for managed in [true, false] {
            try await withDriver(managed: managed) { pool in
                let failures: [(Script, ServiceFailure)] = [
                    (.refuse, .interrupted), (.overflow, .invalidRequest("context")), (.malformed, .interrupted)
                ]
                for (script, failure) in failures {
                    try await assertFailure(script, failure, in: pool)
                    let status = try await pool.session(generation: "test").status()
                    XCTAssertEqual(status.readyWorkers, 1)
                    let text = try await generate("hello", in: pool)
                    XCTAssertEqual(text, "ok")
                }
                let literal = try await generate(Script.literal.rawValue, in: pool)
                XCTAssertEqual(literal, "a <| b <")
            }
        }
    }

    func testRefusedCancellationWaitsForTerminal() async throws {
        try await withDriver(managed: true) { pool in
            let session = pool.session(generation: "test")
            try await session.begin(.init(id: "held", cancellationKey: "key", model: Prompt.model,
                                          messages: [.user(Script.hold.rawValue)], maxTokens: 64))
            let first = try await session.next("held")
            XCTAssertEqual(first, .text("partial"))
            let accepted = try await session.cancel("held", key: "key")
            XCTAssertTrue(accepted)
            let deadline = ContinuousClock.now + .seconds(10)
            while true {
                do {
                    let text = try await generate("hello", in: pool)
                    XCTAssertEqual(text, "ok")
                    break
                } catch ServiceFailure.overloaded where ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(2))
                }
            }
        }
    }

    func testUnknownOperationIsolatesWorker() async throws {
        try await withDriver(managed: true) { pool in
            try await assertFailure(.unknown, .interrupted, in: pool)
            try await waitForWorkers(0, in: pool)
        }
    }

    func testDeadlineConsumesTheSameReplacementAsAnExit() async throws {
        try await withDriver(managed: true) { pool in
            try await assertFailure(.deadline, .interrupted, in: pool)
            try await waitForWorkers(1, in: pool)
            let reply = try await generate("hello", in: pool)
            XCTAssertEqual(reply, "ok")
            try await assertFailure(.deadline, .interrupted, in: pool)
            try await waitForWorkers(1, in: pool)
            try await assertFailure(.exit, .interrupted, in: pool)
            try await waitForWorkers(0, in: pool)
        }
        try await withDriver(managed: false) { pool in
            try await assertFailure(.deadline, .interrupted, in: pool)
            try await waitForWorkers(0, in: pool)
        }
    }

    func testWorkerLossPolicy() async throws {
        try await withDriver(managed: true) { pool in
            for _ in 0..<2 {
                try await assertFailure(.exit, .interrupted, in: pool)
                try await waitForWorkers(1, in: pool)
                let text = try await generate("hello", in: pool)
                XCTAssertEqual(text, "ok")
            }
            try await assertFailure(.exit, .interrupted, in: pool)
            try await waitForWorkers(1, in: pool)
            try await assertFailure(.exit, .interrupted, in: pool)
            try await Task.sleep(for: .milliseconds(100))
            try await waitForWorkers(0, in: pool)
        }
        try await withDriver(managed: false) { pool in
            try await assertFailure(.exit, .interrupted, in: pool)
            try await Task.sleep(for: .milliseconds(100))
            try await waitForWorkers(0, in: pool)
        }
    }

    func testShutdownInterruptsVerification() async throws {
        let started = AsyncStream.makeStream(of: Void.self)
        let interrupted = Mutex(false)
        await withTaskGroup { group in
            group.addTask {
                let pool = Pool(capabilities: Prompt.capabilities, prepare: Prompt.prepare)
                let prepare = Driver.preparation { check in
                    started.continuation.finish()
                    let deadline = ContinuousClock.now + .seconds(10)
                    while ContinuousClock.now < deadline {
                        do { try check() } catch {
                            interrupted.withLock { $0 = true }
                            throw error
                        }
                    }
                    return { ScriptedWorker() }
                }
                await WorkerSupervisor.run(pool: pool, mode: .managed, profile: .init(bytes: 1, cache: .conversation),
                                       capacity: WorkerCapacity { _ in true }, report: { _, _ in }, prepare: prepare)
            }
            for await _ in started.stream {}
            group.cancelAll()
        }
        XCTAssertTrue(interrupted.withLock { $0 })
    }
}
