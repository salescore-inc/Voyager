import CryptoKit
import Foundation
import VoyagerActors
@testable import VoyagerMuse
import XCTest

final class TextTests: XCTestCase {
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
            XCTAssertEqual(try parser.finish(reason: "stop"), .completed)
        }
        var parser = RecipientParser()
        XCTAssertEqual(try full.map { try parser.consume(String($0)) }.joined(), "2 < 3です")
        XCTAssertThrowsError(try parser.consume("extra"))
    }

    func testTruncationAndWrongRecipients() throws {
        var parser = RecipientParser()
        XCTAssertEqual(try parser.consume(" to=self<|message|>private"), "")
        XCTAssertThrowsError(try parser.finish(reason: "stop"))
        XCTAssertEqual(try parser.finish(reason: "length"), .lengthLimit)
        XCTAssertThrowsError(try parser.consume("<|eom|><|start|>assistant to=tool<|message|>payload"))
    }
}
