import VoyagerActors
import VoyagerRuntime
import XCTest

final class PoolTests: XCTestCase {
    private let request = GenerationRequest(id: "one", cancellationKey: "key", model: "text",
                                            messages: [.user("hello")], maxTokens: 10)

    func testCancellationHoldsSlotUntilReclaimed() async throws {
        let pool = Pool { _ in }
        let id = pool.register()
        let client = pool.session(generation: "test")
        let other = pool.session(generation: "test")
        try await client.begin(request)
        let job = try XCTUnwrap(pool.assignment(for: id))
        do { _ = try await other.cancel("one", key: "key"); XCTFail() }
        catch { XCTAssertEqual(error, .notFound) }
        do { _ = try await client.cancel("one", key: "wrong"); XCTFail() }
        catch { XCTAssertEqual(error, .unauthorized) }
        let accepted = try await client.cancel("one", key: "key")
        XCTAssertTrue(accepted)
        XCTAssertFalse(job.authorizeSend())
        let terminal = try await client.next("one")
        XCTAssertEqual(terminal, .cancelled)
        do { try await other.begin(request); XCTFail() }
        catch { XCTAssertEqual(error, .overloaded) }
        pool.release(id, generation: job, result: .completed)
        try await other.begin(request)
        let replacement = try XCTUnwrap(pool.assignment(for: id))
        XCTAssertTrue(replacement.authorizeSend())
        XCTAssertFalse(replacement.authorizeSend())
        pool.release(id, generation: job, result: .completed)
        XCTAssertTrue(pool.assignment(for: id) === replacement)
        await other.shutdown()
        XCTAssertTrue(replacement.cancelled)
    }

    func testRejectionIsScopedAndReplacementRequiresAdmission() async throws {
        let pool = Pool { _ in }
        let id = pool.register()
        let client = pool.session(generation: "test")
        try await client.begin(request)
        let job = try XCTUnwrap(pool.assignment(for: id))
        pool.reject(id, generation: job, failure: .interrupted)
        do { _ = try await client.next("one"); XCTFail() }
        catch { XCTAssertEqual(error, .interrupted) }
        try await client.begin(request)
        let second = try XCTUnwrap(pool.assignment(for: id))
        pool.reject(id, generation: job, failure: .interrupted)
        XCTAssertTrue(pool.assignment(for: id) === second)
        pool.retire(id)
        let recovering = try await client.status()
        XCTAssertEqual(recovering.readyWorkers, 0)
        do { _ = try await client.next("one"); XCTFail() }
        catch { XCTAssertEqual(error, .interrupted) }
        let replacement = pool.register()
        XCTAssertNil(pool.assignment(for: replacement))
        try await client.begin(request)
        let fresh = try XCTUnwrap(pool.assignment(for: replacement))
        pool.release(replacement, generation: fresh, result: .completed)
        let terminal = try await client.next("one")
        XCTAssertEqual(terminal, .completed)
        pool.retire(replacement)
        pool.finishSupervision()
        do { _ = try await client.status(); XCTFail() }
        catch { XCTAssertEqual(error, .unavailable) }
    }

    func testDeliveryAndWorkerLoss() async throws {
        let pool = Pool { _ in }
        let id = pool.register()
        let client = pool.session(generation: "test")
        try await client.begin(request)
        let job = try XCTUnwrap(pool.assignment(for: id))
        try job.emit("hello")
        let text = try await client.next("one")
        XCTAssertEqual(text, .text("hello"))
        XCTAssertThrowsError(try job.emit(String(repeating: "x", count: 65536)))
        let waiting = Task { try await client.next("one") }
        pool.retire(id)
        do { _ = try await waiting.value; XCTFail() }
        catch { XCTAssertEqual(error as? ServiceFailure, .interrupted) }
        do { try await client.begin(request); XCTFail() }
        catch { XCTAssertEqual(error, .unavailable) }
    }
}
