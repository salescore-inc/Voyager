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
        for (model, validate) in [(Prompt.model, Prompt.validate), (Profile.vision.rawValue, Profile.vision.validate)] {
            try validate(Self.request(model, images: [image]))
            try validate(Self.request(model, images: []))
            for images in [[image, image], ["/9j/2Q=="], ["not base64"], [String(repeating: "a", count: (4 << 20) + 1)]] {
                XCTAssertThrowsError(try validate(Self.request(model, images: images)))
            }
        }
    }

    func testAttachmentFollowsHistoryAndPrecedesFinalQuestion() throws {
        let image = try Self.jpeg(red: false)
        let history: [ChatMessage] = [.system("Be concise."), .user("Earlier"), .assistant("Noted."), .user("Now?")]
        let muse = GenerationRequest(id: "a", cancellationKey: "b", model: Prompt.model,
                                     messages: history, maxTokens: 128, images: [image])
        try Prompt.validate(muse)
        XCTAssertThrowsError(try Prompt.render(muse))
        let segments = try Prompt.segments(muse)
        XCTAssertEqual(segments.count, 3)
        let prefix = try XCTUnwrap(segments.first?["text"] as? String)
        XCTAssertTrue(prefix.hasSuffix("Noted.<|eot|><|start|>user<|message|>"))
        XCTAssertEqual((segments.dropFirst().first?["image"] as? [String: String])?["data"], image)
        XCTAssertEqual(segments.last?["text"] as? String, "Now?<|eot|><|start|>assistant to=user<|message|>")

        let lfm = GenerationRequest(id: "a", cancellationKey: "b", model: Profile.vision.rawValue,
                                    messages: history, maxTokens: 128, images: [image])
        try Profile.vision.validate(lfm)
        let messages = Profile.messages(for: lfm)
        XCTAssertEqual(messages.dropLast().compactMap { $0["content"] as? String }, ["Be concise.", "Earlier", "Noted."])
        let content = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual((content.first?["image_url"] as? [String: String])?["url"], "data:image/jpeg;base64," + image)
        XCTAssertEqual(content.last?["text"] as? String, "Now?")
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
                do {
                    try await session.begin(Self.request(model, images: ["/9j/2Q=="]))
                    XCTFail("Accepted a corrupt JPEG")
                } catch ServiceFailure.invalidRequest("image") {}
                for red in [true, false] {
                    let image = try Self.jpeg(red: red)
                    let request = Self.request(model, images: [image])
                    try await session.begin(request)
                    let reply = try await Self.read(session, id: request.id)
                    XCTAssertEqual(reply.1, .completed, model)
                    let color = reply.0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                    XCTAssertEqual(color, red ? "red" : "blue", model)
                }
            }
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

    private static func jpeg(red: Bool) throws -> String {
        let context = try XCTUnwrap(CGContext(data: nil, width: 224, height: 224, bitsPerComponent: 8, bytesPerRow: 896,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 224, height: 224))
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, "public.jpeg" as CFString, 1, nil))
        let image = try XCTUnwrap(context.makeImage())
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return bytes.base64EncodedString()
    }
}
