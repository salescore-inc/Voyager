import Foundation
import VoyagerActors
@testable import VoyagerLink
import VoyagerMuse
import VoyagerRuntime
import XCTest

/// Exercises the host's inference gate and connection cleanup over the real UDS transport.
final class AdmissionTests: XCTestCase {
    private struct Fixture: Backend {
        let pool = Pool(capabilities: Prompt.capabilities, prepare: Prompt.prepare)
        func run(lock: Int32) async {}
        func session(generation: String) -> any InferenceSession { pool.session(generation: generation) }
    }

    func testLeaseAndDisconnect() async throws {
        let endpoint = try Endpoint(directory: "/tmp/voyager-lease-" + UUID().uuidString)
        defer {
            do { try FileManager.default.removeItem(atPath: endpoint.directory) }
            catch { XCTFail("Fixture cleanup failed: \(error)") }
        }
        let backend = Fixture()
        let id = backend.pool.register()
        let server = Task {
            try await Host.serve(at: endpoint, managed: true, registrationLimit: .seconds(4), backend: backend)
        }
        let deadline = ContinuousClock.now + .seconds(4)
        while try !endpoint.hasValidSocket() {
            guard ContinuousClock.now < deadline else { return XCTFail("Missing listener") }
            try await Task.sleep(for: .milliseconds(10))
        }
        let request = GenerationRequest(id: "one", cancellationKey: "key", model: Prompt.model,
                                        messages: [.user("hello")], maxTokens: 10)
        try await Connection.withService(at: endpoint.socket) { service in
            do { try await service.begin(request); XCTFail("Unregistered request accepted") }
            catch let failure as ServiceFailure { XCTAssertEqual(failure, .unauthorized) }
            XCTAssertNil(backend.pool.assignment(for: id))
            let registered = try await service.acquireLease()
            XCTAssertEqual(registered.readyWorkers, 1)
            XCTAssertEqual(registered.capabilities, Prompt.capabilities)
            let prefix = PrefixRequest(id: "prefix", cancellationKey: "key", tokens: [42])
            try await service.begin(prefill: prefix)
            let sample = try XCTUnwrap(backend.pool.assignment(for: id))
            XCTAssertEqual(sample.request.isPrefill, true)
            XCTAssertTrue(sample.request.conversationID.isEmpty)
            backend.pool.release(id, generation: sample, result: .cancelled)
            let cancelled = try await service.next(prefix.id)
            XCTAssertEqual(cancelled, .cancelled)
            let tokenInput = TokenRequest(id: "token", cancellationKey: "key", conversationID: "thread",
                                          tokens: [42], maxTokens: 16, tools: ["lookup"], recipient: "lookup")
            try await service.begin(tokens: tokenInput)
            let native = try XCTUnwrap(backend.pool.assignment(for: id))
            XCTAssertEqual(native.request.tokens, [42])
            XCTAssertEqual(native.request.recipient, "lookup")
            backend.pool.release(id, generation: native, result: .completed)
            let end = try await service.next(tokenInput.id)
            XCTAssertEqual(end, .completed)
            try await service.begin(request)
            let job = try XCTUnwrap(backend.pool.assignment(for: id))
            XCTAssertTrue(job.authorizeSend())
            try job.emit("visible")
            let text = try await service.next(request.id)
            XCTAssertEqual(text, .text("visible"))
        }
        try await server.value
        let job = try XCTUnwrap(backend.pool.assignment(for: id))
        XCTAssertTrue(job.cancelled)
        backend.pool.retire(id)
    }
}
