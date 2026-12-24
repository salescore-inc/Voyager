import VoyagerActors
@testable import VoyagerRuntime
import XCTest

final class SessionTests: XCTestCase {
    func testIsolation() {
        let lease = Generation.Lifetime()
        func turn(_ name: String = "", tools: [String] = [], prefix: Bool = false,
                  image: Bool = false, owner: Generation.Lifetime? = nil) -> Generation {
            let request = GenerationRequest(id: "q", cancellationKey: "k", model: "model", messages: [],
                maxTokens: 1, conversationID: name, tokens: [42], images: image ? ["jpeg"] : [],
                tools: tools, imageMessageIndex: nil, isPrefill: prefix)
            return Generation(request, lifetime: owner ?? lease)
        }
        let prefix = SessionScope(turn(prefix: true))
        XCTAssertTrue(prefix.allows(turn("thread")))
        XCTAssertFalse(prefix.allows(turn("thread", owner: .init())))
        let session = SessionScope(turn("thread", tools: ["x", "y"]))
        XCTAssertTrue(session.allows(turn("thread", tools: ["y", "x"])))
        XCTAssertFalse(session.allows(turn("thread", tools: ["x"])))
        XCTAssertFalse(session.allows(turn("thread", tools: ["x", "y"], image: true)))
        XCTAssertFalse(session.allows(turn("thread", tools: ["x", "y"], owner: .init())))
        XCTAssertFalse(session.allows(turn(prefix: true)))
        XCTAssertFalse(SessionScope(turn()).allows(turn("standalone")))
        lease.close()
        XCTAssertFalse(session.allows(nil))
        XCTAssertFalse(prefix.allows(turn("thread")))
    }
}
