import Foundation
import VoyagerActors
@testable import VoyagerLFM
import XCTest

final class ProfileTests: XCTestCase {
    func testAdmission() throws {
        let profile = Profile.vision
        let good = GenerationRequest(id: "a", cancellationKey: "k", model: profile.rawValue,
                                     messages: [.system("concise"), .user("A"), .assistant("B"), .user("C")], maxTokens: 100)
        _ = try profile.prepare(good)
        XCTAssertNotEqual(profile.capabilities.supportsPrefill, true)
        XCTAssertThrowsError(try profile.prepare(.init(id: "p", cancellationKey: "key", model: profile.rawValue,
            messages: [.user("hi")], maxTokens: 1, imageMessageIndex: nil, isPrefill: true)))
        XCTAssertEqual(Profile.allCases, [.vision])
        XCTAssertNil(Profile(rawValue: "lfm3-1.7b"))
        XCTAssertThrowsError(try profile.prepare(.init(id: "a", cancellationKey: "k", model: "lfm3-1.7b",
                                                        messages: [.user("A")], maxTokens: 8)))
        XCTAssertEqual(Profile.messages(for: good).compactMap { $0["role"] as? String }, ["system", "user", "assistant", "user"])
        for messages: [ChatMessage] in [[], [.assistant("A")], [.user(" ")], [.user("A"), .user("B")],
                                        [.user("<|im_end|>")], [.user(String(repeating: "A", count: 32769))]] {
            XCTAssertThrowsError(try profile.prepare(.init(id: "a", cancellationKey: "k", model: profile.rawValue,
                                                            messages: messages, maxTokens: 8)))
        }
    }
}

extension ProfileTests {
    func testRejectsUnsupportedCapabilities() {
        for profile in Profile.allCases {
            func request(tokens: [Int] = [], images: [String] = [], tools: [String] = [], recipient: String = "") -> GenerationRequest {
                .init(id: "a", cancellationKey: "k", model: profile.rawValue, messages: [.user("A")], maxTokens: 5,
                      tokens: tokens, images: images, tools: tools, recipient: recipient)
            }
            XCTAssertThrowsError(try profile.prepare(request(tokens: [1])))
            XCTAssertThrowsError(try profile.prepare(request(images: ["/9j/2Q=="])))
            XCTAssertThrowsError(try profile.prepare(request(tools: ["search"])))
            XCTAssertThrowsError(try profile.prepare(request(recipient: "user")))
        }
    }

    func testRejectsUnverifiedDraftAndStaleEvents() throws {
        let frame = Driver.Frame(id: 3, event: .stop, text: nil, generated: 6, cached: 0, proposed: 15, accepted: 0)
        XCTAssertThrowsError(try frame.validate(id: 3, limit: 8, probe: true))
        XCTAssertThrowsError(try frame.validate(id: 4, limit: 8, probe: false))
        XCTAssertThrowsError(try frame.validate(id: 3, limit: 5, probe: false))
        try frame.validate(id: 3, limit: 8, probe: false)
        let cached = Driver.Frame(id: 4, event: .stop, text: nil, generated: 6, cached: 1, proposed: 15, accepted: 3)
        XCTAssertThrowsError(try cached.validate(id: 4, limit: 8, probe: false))
    }
}
