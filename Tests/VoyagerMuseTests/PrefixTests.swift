import VoyagerActors
@testable import VoyagerMuse
import XCTest

final class PrefixTests: XCTestCase {
    func testRejectsMixedIntentBeforeAssignment() throws {
        let chat = GenerationRequest(id: "p", cancellationKey: "k", model: Prompt.model, messages: [.user("hi")],
                                     maxTokens: 1, imageMessageIndex: nil, isPrefill: true)
        XCTAssertThrowsError(try Prompt.prepare(chat))
        let prefix = PrefixRequest(id: "p", cancellationKey: "k", tokens: [42])
        XCTAssertThrowsError(try prefix.encoded(for: nil))
        let input = try prefix.encoded(for: Prompt.capabilities)
        _ = try Prompt.prepare(input)
        for (scope, count, tools, images) in [("thread", 1, [], []), ("", 2, [], []),
                                              ("", 1, ["lookup"], []), ("", 1, [], ["jpeg"])] as [(String, Int, [String], [String])] {
            let mixed = GenerationRequest(id: "p", cancellationKey: "k", model: Prompt.model, messages: [],
                                           maxTokens: count, conversationID: scope, tokens: [42], images: images,
                                           tools: tools, imageMessageIndex: nil, isPrefill: true)
            XCTAssertThrowsError(try Prompt.prepare(mixed))
        }
    }
}
