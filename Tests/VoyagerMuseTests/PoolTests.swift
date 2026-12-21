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
