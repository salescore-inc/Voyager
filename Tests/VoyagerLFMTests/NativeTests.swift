import CoreGraphics
import Foundation
import ImageIO
import VoyagerActors
@testable import VoyagerLFM
@testable import VoyagerLink
import VoyagerRuntime
import XCTest

/// Exercises both actual Metal profiles, under the same exclusive lock as the CLI.
final class NativeTests: XCTestCase {
    /// Checks a damaged executable against the actual build receipt without modifying the runtime.
    func testCorruptWorker() throws {
        guard let path = ProcessInfo.processInfo.environment["VOYAGER_LFM3"] else {
            throw XCTSkip("Prepare a worker and set VOYAGER_LFM3")
        }
        let source = URL(fileURLWithPath: path)
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            do { try files.removeItem(at: directory) }
            catch { XCTFail("Fixture cleanup failed: \(error)") }
        }
        try files.copyItem(at: source.appendingPathComponent("worker.sha256"),
                           to: directory.appendingPathComponent("worker.sha256"))
        try Data("truncated".utf8).write(to: directory.appendingPathComponent("voyager-lfm3"))
        XCTAssertThrowsError(try Assets(directory: directory, profile: .text, check: {})) { error in
            guard case WorkerProcess.Failure.integrity("voyager-lfm3") = error else {
                return XCTFail("Unexpected integrity failure: \(error)")
            }
        }
    }

    func testMetalProfiles() async throws {
        guard let path = ProcessInfo.processInfo.environment["VOYAGER_LFM3"] else {
            throw XCTSkip("Prepare both profiles and set VOYAGER_LFM3")
        }
        let endpoint = try Endpoint.makeForCurrentUser()
        try await endpoint.withLockedDescriptor { lock in
            for profile in Profile.allCases {
                let backend = LocalBackend(directory: URL(fileURLWithPath: path), profile: profile)
                let driver = Task { await backend.run(lock: lock) }
                defer {
                    driver.cancel()
                    await driver.value
                }
                let session = backend.session(generation: "integration")
                defer { await session.shutdown() }
                let deadline = ContinuousClock.now + .seconds(90)
                while try await session.status().readyWorkers == 0 {
                    guard ContinuousClock.now < deadline else { return XCTFail("No verified DFlash2 worker") }
                    try await Task.sleep(for: .milliseconds(50))
                }
                let request = GenerationRequest(id: "cancel", cancellationKey: "secret", model: profile.rawValue,
                                                messages: [.user("List the integers from 1 to 500.")], maxTokens: 1024)
                try await session.begin(request)
                guard case .text = try await session.next(request.id) else { return XCTFail("Missing stream") }
                let cancelled = try await session.cancel(request.id, key: request.cancellationKey)
                XCTAssertTrue(cancelled)
                let end = try await session.next(request.id)
                XCTAssertEqual(end, .cancelled)

                let recovery = ContinuousClock.now + .seconds(60)
                while true {
                    do {
                        try await session.begin(.init(id: "limit", cancellationKey: "k", model: profile.rawValue,
                                                      messages: [.user("Count from one to ten in English.")], maxTokens: 1))
                        break
                    } catch let error as ServiceFailure where (error == .unavailable || error == .overloaded) && ContinuousClock.now < recovery {
                        try await Task.sleep(for: .milliseconds(50))
                    }
                }
                let limited = try await Self.read(session, id: "limit")
                XCTAssertEqual(limited.1, .lengthLimit)
                let overflow = String(repeating: " x", count: 9000)
                try await session.begin(.init(id: "context", cancellationKey: "c", model: profile.rawValue,
                                              messages: [.user(overflow)], maxTokens: 32))
                do {
                    _ = try await session.next("context")
                    XCTFail("Accepted oversized context")
                } catch let error as ServiceFailure { XCTAssertEqual(error, .invalidRequest("input")) }

                try await session.begin(.init(id: "answer", cancellationKey: "k", model: profile.rawValue,
                                              messages: [.user("日本の首都はどこですか？")], maxTokens: 128))
                let answer = try await Self.read(session, id: "answer")
                XCTAssertEqual(answer.1, .completed)
                XCTAssertTrue(answer.0.contains("東京"))
                XCTAssertFalse(answer.0.contains("<think>"))
                if profile == .vision {
                    for red in [true, false] {
                        let image = try Self.jpeg(red: red)
                        try await session.begin(.init(id: "color", cancellationKey: UUID().uuidString, model: profile.rawValue,
                                                      messages: [.user("What color is the image? Answer in one word.")],
                                                      maxTokens: 32, images: [image]))
                        let reply = try await Self.read(session, id: "color")
                        XCTAssertEqual(reply.1, .completed)
                        XCTAssertTrue(reply.0.lowercased().contains(red ? "red" : "blue"))
                    }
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
