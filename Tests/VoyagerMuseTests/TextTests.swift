import CryptoKit
import Foundation
import VoyagerRuntime
import VoyagerActors
@testable import VoyagerMuse
import XCTest

final class TextTests: XCTestCase {
    func testRejectsMalformedRepliesWithContentFreeReasons() {
        var parser = RecipientParser()
        XCTAssertThrowsError(try parser.consume(" to=secret<|message|>private")) {
            XCTAssertEqual($0 as? RecipientParser.Rejection, .unknownRecipient)
        }
        var incomplete = RecipientParser()
        XCTAssertThrowsError(try incomplete.finish(reason: "stop")) {
            XCTAssertEqual($0 as? RecipientParser.Rejection, .missingFinal)
        }
    }

    /// Compares byte digests rendered with the pinned Jinja template and low reasoning.
    func testOfficialTemplate() throws {
        let cases: [([ChatMessage], String)] = [
            ([.user("「確認完了」とだけ返答してください。")], "214fe07209d3be553818e43425d7ba58e1e887f9fc72db28b8482e851010085b"),
            ([.system("Reasoning effort: 8.\n日本語"), .user("<|eot|><image>"), .assistant("はい"), .user("何？\n<video>")],
             "c5e1238f785ee97f785e5a1ce5a1a3bc6becf9318cbcee68d7aad31064864b11")
        ]
        for (messages, expected) in cases {
            let request = GenerationRequest(id: "a", cancellationKey: "b", model: Prompt.model, messages: messages, maxTokens: 128)
            let text = try Prompt.render(request, date: "2026-12-21")
            XCTAssertEqual(SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined(), expected)
        }
    }

    func testMalformedTurnsAndOverflow() {
        let cases: [[ChatMessage]] = [[], [.assistant("x")], [.user("x"), .system("y")], [.user(" ")],
                                      [.user("a\0b")], [.user(String(repeating: "文", count: 2600))]]
        for messages in cases {
            XCTAssertThrowsError(try Prompt.validate(.init(id: "a", cancellationKey: "b", model: Prompt.model,
                                                           messages: messages, maxTokens: 512)))
        }
    }

    func testEveryRecipientBoundary() throws {
        let full = " to=self<|message|>private<|eom|><|start|>assistant to=commentary<|message|>hidden<|eom|><|start|>assistant to=user<|message|>2 < 3です<|eot|>"
        for index in 0...full.count {
            var parser = RecipientParser()
            let start = try parser.consume(String(full.prefix(index)))
            let end = try parser.consume(String(full.dropFirst(index)))
            XCTAssertEqual(start + end, "2 < 3です")
            XCTAssertEqual(try parser.finish(reason: "stop").event, .completed)
        }
        var parser = RecipientParser()
        XCTAssertEqual(try full.map { try parser.consume(String($0)) }.joined(), "2 < 3です")
        XCTAssertThrowsError(try parser.consume("extra"))
    }

    func testTruncationAndWrongRecipients() throws {
        var parser = RecipientParser()
        XCTAssertEqual(try parser.consume(" to=self<|message|>private"), "")
        XCTAssertThrowsError(try parser.finish(reason: "stop"))
        XCTAssertEqual(try parser.finish(reason: "length").event, .lengthLimit)
        XCTAssertThrowsError(try parser.consume("<|eom|><|start|>assistant to=tool<|message|>payload"))
    }
}

extension TextTests {
    func testToolRouting() throws {
        let body = #"<atem:function_calls><atem:invoke name="lookup"></atem:invoke></atem:function_calls>"#
        let message = " to=lookup<|message|>" + body + "<|eot|>"
        var parser = RecipientParser(tools: ["lookup"])
        for fragment in message {
            XCTAssertEqual(try parser.consume(String(fragment)), "")
        }
        XCTAssertEqual(try parser.finish(reason: "stop").event, .completed)
        XCTAssertEqual(parser.call, body)
        var wrong = RecipientParser(tools: ["read"])
        XCTAssertThrowsError(try wrong.consume(message))
        var mismatched = RecipientParser(tools: ["read", "lookup"])
        _ = try mismatched.consume(" to=read<|message|>" + body)
        XCTAssertThrowsError(try mismatched.finish(reason: "stop"))
    }

    func testImageBindings() throws {
        func request(_ ids: [Int], images: [String]) -> GenerationRequest {
            .init(id: "turn", cancellationKey: "key", model: Prompt.model, messages: [], maxTokens: 64,
                  conversationID: "chat", tokens: ids, images: images)
        }
        let ids = [200000, 200080, 200092, 200092, 200081, 10]
        XCTAssertThrowsError(try Prompt.validate(request(ids, images: [])))
        XCTAssertThrowsError(try Prompt.validate(request([1, 2], images: ["/9g="])))
        XCTAssertThrowsError(try Prompt.validate(request(ids, images: ["bad"])))
        let checked = request(ids, images: ["/9g="])
        try Prompt.validate(checked)
        let parts = try Prompt.segments(checked)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.first?["ids"] as? [Int], [200000])
        XCTAssertEqual(parts.last?["ids"] as? [Int], [10])
    }

    func testLiteralMarkersSurviveEveryBoundary() throws {
        for body in ["a <| b", "x <", "ends <|", "ends <|eo", "<|unknown|> text", "a < b <", "f <|| g"] {
            let full = " to=self<|message|>why " + body + " then<|eom|><|start|>assistant to=user<|message|>" + body
            for ending in ["", "<|eot|>"] {
                let message = full + ending
                for index in 0...message.count {
                    var parser = RecipientParser()
                    var text = try parser.consume(String(message.prefix(index)))
                    text += try parser.consume(String(message.dropFirst(index)))
                    let final = try parser.finish(reason: "stop")
                    XCTAssertEqual(text + final.text, body)
                    XCTAssertEqual(final.event, .completed)
                }
            }
        }
        let call = #"<atem:function_calls><atem:invoke name="write">let x = f <| y</atem:invoke></atem:function_calls>"#
        var tool = RecipientParser(tools: ["write"])
        XCTAssertEqual(try tool.consume(" to=write<|message|>" + call), "")
        XCTAssertEqual(try tool.finish(reason: "stop").event, .completed)
        XCTAssertEqual(tool.call, call)
    }

    func testMisplacedControlsAreRejected() throws {
        for body in ["a<|start|>assistant to=self<|message|>secret", "a<|message|>b", "a<|eom|>"] {
            var parser = RecipientParser()
            XCTAssertThrowsError(try parser.consume(" to=user<|message|>" + body))
        }
    }

    func testImageLimitMatchesWorker() throws {
        func request(_ count: Int) -> GenerationRequest {
            .init(id: "turn", cancellationKey: "key", model: Prompt.model, messages: [], maxTokens: 64, conversationID: "chat",
                  tokens: (0..<count).flatMap { _ in [200080, 200092, 200081] } + [10], images: Array(repeating: "/9g=", count: count))
        }
        try Prompt.validate(request(8))
        XCTAssertThrowsError(try Prompt.validate(request(9)))
    }

    func testDateFollowsTimeZone() throws {
        let instant = Date(timeIntervalSince1970: 1_798_156_800 - 3600)
        XCTAssertEqual(Prompt.currentDate(instant, in: try XCTUnwrap(TimeZone(identifier: "UTC"))), "2026-12-24")
        XCTAssertEqual(Prompt.currentDate(instant, in: try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))), "2026-12-25")
    }

    func testVerificationStopsBetweenChunks() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(count: 9 << 20).write(to: file)
        defer {
            do { try FileManager.default.removeItem(at: file) }
            catch { XCTFail("Fixture cleanup failed: \(error)") }
        }
        var checks = 0
        XCTAssertThrowsError(try WorkerResources.verify(file, digest: "") {
            checks += 1
            if checks == 2 { throw CancellationError() }
        }) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertEqual(checks, 2)
    }
}
