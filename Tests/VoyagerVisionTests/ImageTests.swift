import CoreGraphics
import Foundation
import ImageIO
import VoyagerActors
@testable import VoyagerLFM
@testable import VoyagerLink
@testable import VoyagerMuse
import XCTest

/// Runs the same client requests against each shipping adapter.
final class ImageTests: XCTestCase {
    private static func request(_ model: String, images: [String]) -> GenerationRequest {
        GenerationRequest(id: UUID().uuidString, cancellationKey: UUID().uuidString, model: model,
                          messages: [.user("What color is the image? Answer in one word.")],
                          maxTokens: 32, images: images)
    }

    func testCommonAdmission() throws {
        let image = try Self.jpeg(red: true)
        for (model, validate) in [(Prompt.model, Prompt.prepare), (Profile.vision.rawValue, Profile.vision.prepare)] {
            _ = try validate(Self.request(model, images: [image]))
            _ = try validate(Self.request(model, images: []))
            for images in [[image, image], ["/9j/2Q=="], ["not base64"], [String(repeating: "a", count: (4 << 20) + 1)]] {
                XCTAssertThrowsError(try validate(Self.request(model, images: images)))
            }
        }
    }

    func testMissingRestartIntervals() throws {
        let jpeg = try Self.jpeg(red: false)
        var data = try XCTUnwrap(Data(base64Encoded: jpeg))
        let start = try XCTUnwrap(data.range(of: Data([0xff, 0xda])))
        data.insert(contentsOf: [0xff, 0xdd, 0, 4, 0, 1], at: start.lowerBound)
        let input = Self.request(Prompt.model, images: [data.base64EncodedString()])
        XCTAssertThrowsError(try Prompt.prepare(input)) {
            XCTAssertEqual($0 as? ServiceFailure, .invalidRequest("image"))
        }
    }

    func testAttachmentFollowsHistoryAndPrecedesFinalQuestion() throws {
        let image = try Self.jpeg(red: false)
        let history: [ChatMessage] = [.system("Be concise."), .user("Earlier"), .assistant("Noted."), .user("Now?")]
        let muse = GenerationRequest(id: "a", cancellationKey: "b", model: Prompt.model,
                                     messages: history, maxTokens: 128, images: [image])
        _ = try Prompt.prepare(muse)
        XCTAssertThrowsError(try Prompt.render(muse))
        let segments = try Prompt.segments(muse)
        XCTAssertEqual(segments.count, 3)
        let prefix = try XCTUnwrap(segments.first?["text"] as? String)
        XCTAssertTrue(prefix.hasSuffix("Noted.<|eot|><|start|>user<|message|>"))
        XCTAssertEqual((segments.dropFirst().first?["image"] as? [String: String])?["data"], image)
        XCTAssertEqual(segments.last?["text"] as? String, "Now?<|eot|><|start|>assistant to=user<|message|>")

        let lfm = GenerationRequest(id: "a", cancellationKey: "b", model: Profile.vision.rawValue,
                                    messages: history, maxTokens: 128, images: [image])
        _ = try Profile.vision.prepare(lfm)
        let messages = Profile.messages(for: lfm)
        XCTAssertEqual(messages.dropLast().compactMap { $0["content"] as? String }, ["Be concise.", "Earlier", "Noted."])
        let content = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual((content.first?["image_url"] as? [String: String])?["url"], "data:image/jpeg;base64," + image)
        XCTAssertEqual(content.last?["text"] as? String, "Now?")
    }

    func testEarlierAttachmentAndPeerCompatibility() throws {
        let jpeg = try Self.jpeg(red: false)
        let bytes = try XCTUnwrap(Data(base64Encoded: jpeg))
        for profile in [Prompt.capabilities, Profile.vision.capabilities] {
            let chat = ChatRequest(id: "q", cancellationKey: "k", model: profile.model,
                                   messages: [.system("Be concise."), .user("Earlier", image: bytes),
                                              .assistant("Noted."), .user("Now?")], maxTokens: 32)
            XCTAssertThrowsError(try chat.encoded(for: nil))
            let input = try chat.encoded(for: profile)
            XCTAssertEqual(input.imageMessageIndex, 1)
            if profile.model == Prompt.model {
                let prepared = try Prompt.prepare(input)
                let segments = try Prompt.segments(prepared)
                let suffix = try XCTUnwrap(segments.last?["text"] as? String)
                XCTAssertTrue(suffix.hasPrefix("Earlier<|eot|><|start|>assistant to=user<|message|>Noted."))
            } else {
                let prepared = try Profile.vision.prepare(input)
                let messages = Profile.messages(for: prepared)
                let parts = try XCTUnwrap(messages[1]["content"] as? [[String: Any]])
                XCTAssertEqual(parts.last?["text"] as? String, "Earlier")
                XCTAssertEqual(messages.last?["content"] as? String, "Now?")
            }
            let last = ChatRequest(id: "q", cancellationKey: "k", model: profile.model,
                                   messages: [.user("Now?", image: bytes)], maxTokens: 32)
            let legacy = try last.encoded(for: nil)
            XCTAssertNil(legacy.imageMessageIndex)
            XCTAssertEqual(legacy.images, [jpeg])
        }
    }

    func testImageBindings() throws {
        let jpeg = try Self.jpeg(red: true)
        func request(_ ids: [Int], images: [String]) -> GenerationRequest {
            .init(id: "turn", cancellationKey: "key", model: Prompt.model, messages: [], maxTokens: 64,
                  conversationID: "chat", tokens: ids, images: images)
        }
        let ids = [200000, 200080, 200092, 200092, 200081, 10]
        XCTAssertThrowsError(try Prompt.prepare(request(ids, images: [])))
        XCTAssertThrowsError(try Prompt.prepare(request([1, 2], images: [jpeg])))
        XCTAssertThrowsError(try Prompt.prepare(request(ids, images: ["bad"])))
        let typed = TokenRequest(id: "turn", cancellationKey: "key", conversationID: "chat",
                                 tokens: ids, maxTokens: 64, images: [jpeg])
        let encoded = try typed.encoded()
        let checked = try Prompt.prepare(encoded)
        let parts = try Prompt.segments(checked)
        XCTAssertEqual(parts.count, 3)
        XCTAssertEqual(parts.first?["ids"] as? [Int], [200000])
        XCTAssertEqual(parts.last?["ids"] as? [Int], [10])
    }

    func testImageLimitMatchesWorker() throws {
        let jpeg = try Self.jpeg(red: true)
        func request(_ count: Int) -> GenerationRequest {
            .init(id: "turn", cancellationKey: "key", model: Prompt.model, messages: [], maxTokens: 64, conversationID: "chat",
                  tokens: (0..<count).flatMap { _ in [200080, 200092, 200081] } + [10], images: Array(repeating: jpeg, count: count))
        }
        _ = try Prompt.prepare(request(8))
        XCTAssertThrowsError(try Prompt.prepare(request(9)))
    }

    func testMetalRecognition() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let muse = environment["VOYAGER_NATIVE"], let lfm = environment["VOYAGER_LFM3"] else {
            throw XCTSkip("Prepare both vision workers and set VOYAGER_NATIVE and VOYAGER_LFM3")
        }
        let backends: [(String, any Backend)] = [
            (Prompt.model, VoyagerMuse.LocalBackend(directory: URL(fileURLWithPath: muse), managed: false)),
            (Profile.vision.rawValue, VoyagerLFM.LocalBackend(directory: URL(fileURLWithPath: lfm), profile: .vision))
        ]
        let endpoint = try Endpoint.makeForCurrentUser()
        try await endpoint.withLockedDescriptor { lock in
            for (model, backend) in backends {
                let driver = Task { await backend.run(lock: lock) }
                defer {
                    driver.cancel()
                    await driver.value
                }
                let session = backend.session(generation: "vision")
                defer { await session.shutdown() }
                let deadline = ContinuousClock.now + .seconds(120)
                while try await session.status().readyWorkers == 0 {
                    guard ContinuousClock.now < deadline else { return XCTFail("Vision worker unavailable") }
                    try await Task.sleep(for: .milliseconds(100))
                }
                let status = try await session.status()
                XCTAssertEqual(status.capabilities?.model, model)
                XCTAssertEqual(status.capabilities?.maximumImages, 1)
                XCTAssertEqual(status.capabilities?.maximumTokenInputImages, model == Prompt.model ? 8 : 0)
                let blue = try Self.jpeg(red: false, width: 256, height: 256)
                let bytes = try XCTUnwrap(Data(base64Encoded: blue))
                let scan = try XCTUnwrap(bytes.range(of: Data([0xff, 0xda])))
                let cut = Data(bytes.prefix(scan.lowerBound + 18)) + Data([0xff, 0xd9])
                for corrupt in ["/9j/2Q==", cut.base64EncodedString()] {
                    do {
                        try await session.begin(Self.request(model, images: [corrupt]))
                        XCTFail("Accepted a corrupt JPEG")
                    } catch ServiceFailure.invalidRequest("image") {}
                }
                let cases = [
                    (try Self.jpeg(red: true), "red", false),
                    (try Self.jpeg(red: true, width: 4096, height: 4096), "red", false),
                    (try Self.jpeg(red: true, width: 480, height: 320, rotated: true), "blue", true),
                    (blue, "blue", false)
                ]
                for (index, item) in cases.enumerated() {
                    let (image, expected, rotated) = item
                    let request = rotated ? GenerationRequest(id: "rotated", cancellationKey: "cancel", model: model,
                        messages: [.user("What color is the left half of this image? Answer in one word.")],
                        maxTokens: 32, images: [image]) : Self.request(model, images: [image])
                    let reply = try await Self.recognize(session, request: request, label: "image \(index)")
                    XCTAssertEqual(reply.1, .completed, model)
                    let color = reply.0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                    XCTAssertEqual(color, expected, model)
                }
                let chat = ChatRequest(id: "history", cancellationKey: "key", model: model,
                    messages: [.user("Remember this picture.", image: bytes), .assistant("OK."),
                               .user("What color was the image? Answer in one word.")], maxTokens: 32)
                let history = try chat.encoded(for: status.capabilities)
                let (answer, terminal) = try await Self.recognize(session, request: history, label: "history")
                XCTAssertEqual(terminal, .completed, model)
                XCTAssertEqual(answer.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)), "blue", model)
            }
        }
    }

    /// Identify the failing stage independently of decoder errors caught by earlier negative tests.
    private static func recognize(_ session: any InferenceSession, request: GenerationRequest,
                                  label: String) async throws -> (String, GenerationEvent) {
        do { try await session.begin(request) }
        catch {
            XCTFail("\(request.model) \(label) admission failed: \(error)")
            throw error
        }
        do { return try await read(session, id: request.id) }
        catch {
            XCTFail("\(request.model) \(label) generation failed: \(error)")
            throw error
        }
    }

    private static func read(_ session: any InferenceSession, id: String) async throws -> (String, GenerationEvent) {
        var output = ""
        while true {
            let event = try await session.next(id)
            guard case .text(let text) = event else { return (output, event) }
            output += text
        }
    }

    private static func jpeg(red: Bool, width: Int = 224, height: Int = 224, rotated: Bool = false) throws -> String {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if rotated {
            context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
            context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        }
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil))
        let image = try XCTUnwrap(context.makeImage())
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: rotated ? 3 : 1] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return bytes.base64EncodedString()
    }
}
