import Foundation
import VoyagerActors
@testable import VoyagerLink
@testable import VoyagerMuse
import XCTest

/// Exercises explicit prefix negotiation and the host trust boundary through a leased socket.
final class NativePrefixTests: XCTestCase {
    func testPrivatePrefixAndConversationIsolation() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["VOYAGER_NATIVE"] else { throw XCTSkip("Set VOYAGER_NATIVE") }
        let directory: URL
        let trust: WorkerTrust
        if let signed = env["VOYAGER_SIGNED_NATIVE"] {
            directory = URL(fileURLWithPath: signed)
            let team = try XCTUnwrap(env["VOYAGER_SIGNED_TEAM"])
            let identifier = try XCTUnwrap(env["VOYAGER_SIGNED_ID"])
            let binary = directory.appendingPathComponent("muse_glimmer_batching_worker")
            XCTAssertThrowsError(try WorkerTrust.distribution.verify(binary, check: {}))
            XCTAssertThrowsError(try WorkerTrust.signed(teamID: team, identifier: identifier + ".other").verify(binary, check: {}))
            XCTAssertThrowsError(try WorkerTrust.signed(teamID: "0000000000", identifier: identifier).verify(binary, check: {}))
            trust = .signed(teamID: team, identifier: identifier)
        } else {
            directory = URL(fileURLWithPath: path)
            trust = .distribution
        }
        let host = try Endpoint.makeForCurrentUser()
        try await host.withOwnership {
            let endpoint = try Endpoint(directory: "/tmp/voyager-prefix-" + UUID().uuidString)
            defer {
                do { try FileManager.default.removeItem(atPath: endpoint.directory) }
                catch { XCTFail("Failed to remove fixture: \(error)") }
            }
            let task = Task { try await Server.serve(at: endpoint, directory: directory, managed: true, trust: trust) }
            defer {
                task.cancel()
                do { try await task.value }
                catch is CancellationError {}
                catch { XCTFail("Server failed: \(error)") }
            }
            let deadline = ContinuousClock.now + .seconds(120)
            while try !endpoint.hasValidSocket() {
                guard ContinuousClock.now < deadline else { throw ServiceFailure.unavailable }
                try await Task.sleep(for: .milliseconds(50))
            }
            try await Connection.withService(at: endpoint.socket) { service in
                _ = try await service.acquireLease()
                while try await service.status().readyWorkers == 0 {
                    guard ContinuousClock.now < deadline else { throw ServiceFailure.unavailable }
                    try await Task.sleep(for: .milliseconds(100))
                }
                // Pinned template header and numeric padding span a native 512-token checkpoint.
                let header = [200000, 200022, 15651, 200023, 4662, 583, 262, 19933, 43910, 26, 10505, 310,
                              1085, 2918, 26, 200008, 200022, 1556, 200023, 24026, 290, 2182, 4428, 38]
                let prefix = header + Array(repeating: [220, 7235], count: 260).flatMap { $0 }
                try await service.begin(prefill: .init(id: "warm", cancellationKey: "k", tokens: prefix))
                guard case .result(let usage) = try await service.next("warm") else {
                    return XCTFail("Expected private usage only")
                }
                XCTAssertEqual(usage.generated, 1)
                XCTAssertTrue(usage.call.isEmpty)
                XCTAssertFalse(usage.truncated)
                let first = try await Self.answer(service, prefix, "startup", red: false)
                let edited = try await Self.answer(service, prefix, "startup", red: true)
                let isolated = try await Self.answer(service, prefix, "other", red: true)
                print("Muse cached tokens: prefix=\(first), edited=\(edited), different conversation=\(isolated)")
                XCTAssertGreaterThan(first, 0)
                XCTAssertGreaterThan(edited, 0)
                XCTAssertEqual(isolated, 0)
            }
        }
    }

    /// Changes one color token while preserving the reusable prefix.
    private static func answer(_ service: Service, _ prefix: [Int], _ scope: String, red: Bool) async throws -> Int {
        let tokens = prefix + [8193, 22383, 517, 1910, 290, 2918, red ? 4242 : 10950, 26, 200008,
                               200022, 140680, 328, 76976, 200023]
        try await service.begin(tokens: .init(id: "answer", cancellationKey: "k", conversationID: scope,
                                              tokens: tokens, maxTokens: 32, recipient: "user"))
        var output = ""
        while true {
            let event = try await service.next("answer")
            if case .text(let text) = event { output += text; continue }
            guard case .result(let usage) = event else { throw ServiceFailure.interrupted }
            XCTAssertFalse(usage.truncated)
            XCTAssertEqual(output.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)),
                           red ? "red" : "blue")
            return usage.cached
        }
    }
}
