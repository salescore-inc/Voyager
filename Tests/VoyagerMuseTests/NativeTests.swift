import Foundation
import VoyagerActors
@testable import VoyagerLink
import VoyagerMuse
import VoyagerRuntime
import XCTest

/// Opt-in Metal integration under the real user's exclusive service lock.
final class NativeTests: XCTestCase {
    func testNativeCancellationAndReuse() async throws {
        guard let path = ProcessInfo.processInfo.environment["VOYAGER_NATIVE"] else {
            throw XCTSkip("Set VOYAGER_NATIVE to the pinned native directory")
        }
        let endpoint = try Endpoint.makeForCurrentUser()
        try await endpoint.withLockedDescriptor { lock in
            let pool = Pool(capabilities: Prompt.capabilities, prepare: Prompt.prepare)
            let session = pool.session(generation: "integration")
            let driver = Task { await Driver.run(directory: URL(fileURLWithPath: path), lock: lock, pool: pool) }
            defer {
                driver.cancel()
                await driver.value
            }
            let until = ContinuousClock.now + .seconds(90)
            while try await session.status().readyWorkers == 0 {
                guard ContinuousClock.now < until else { return XCTFail("Native instance unavailable") }
                try await Task.sleep(for: .milliseconds(100))
            }
            try await session.begin(.init(id: "long", cancellationKey: "secret", model: Prompt.model,
                                          messages: [.user("日本経済の歴史を詳しく説明してください。")], maxTokens: 1024))
            guard case .text = try await session.next("long") else { return XCTFail("Expected text") }
            let accepted = try await session.cancel("long", key: "secret")
            XCTAssertTrue(accepted)
            let result = try await session.next("long")
            XCTAssertEqual(result, .cancelled)
            let recovery = ContinuousClock.now + .seconds(20)
            while true {
                do {
                    try await session.begin(.init(id: "new", cancellationKey: "other", model: Prompt.model,
                                                  messages: [.user("「確認完了」とだけ返答してください。")], maxTokens: 128))
                    break
                } catch ServiceFailure.overloaded where ContinuousClock.now < recovery {
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
            var output = ""
            while true {
                let event = try await session.next("new")
                if case .text(let delta) = event { output += delta; continue }
                XCTAssertEqual(event, .completed)
                break
            }
            XCTAssertEqual(output, "確認完了")
            await session.shutdown()
        }
    }
}
