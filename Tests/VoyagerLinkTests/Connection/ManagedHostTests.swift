import Foundation
import VoyagerActors
@testable import VoyagerLink
import XCTest

final class ManagedHostTests: XCTestCase {
    func testLifetime() async throws {
        let directory = "/tmp/voyager-test-" + UUID().uuidString
        let endpoint = try VoyagerEndpoint(directory: directory)
        defer {
            do { try FileManager.default.removeItem(atPath: directory) }
            catch { XCTFail("Fixture cleanup: \(error)") }
        }
        let server = Task { try await VoyagerHost.serve(endpoint, managed: true) }
        let deadline = ContinuousClock.now + .seconds(4)
        while !FileManager.default.fileExists(atPath: endpoint.socket) {
            if ContinuousClock.now >= deadline { return XCTFail("Server did not start") }
            try await Task.sleep(for: .milliseconds(20))
        }
        do {
            try await endpoint.withOwnership { XCTFail("Duplicate owner") }
        } catch VoyagerEndpoint.Failure.occupied {}
        try await VoyagerConnection.withService(at: endpoint.socket) { first in
            let status = try await first.status()
            XCTAssertEqual(status.readyWorkers, 0)
            XCTAssertNotNil(UUID(uuidString: status.generation))
            do {
                try await first.begin(GenerationRequest(id: "one", cancellationKey: "key", model: "test",
                                                       messages: [.user("test")], maxTokens: 8))
                XCTFail("A service without workers accepted a generation")
            } catch let failure as ServiceFailure {
                XCTAssertEqual(failure, .unavailable)
            }
            try await VoyagerConnection.withService(at: endpoint.socket) { second in
                let other = try await second.status()
                XCTAssertEqual(other.generation, status.generation)
            }
            let last = try await first.status()
            XCTAssertEqual(last.generation, status.generation)
        }
        try await server.value
        XCTAssertFalse(FileManager.default.fileExists(atPath: endpoint.socket))
        try await endpoint.withOwnership {}
    }

    func testRejectsUnexpectedPaths() throws {
        let files = FileManager.default
        let directory = "/tmp/voyager-test-" + UUID().uuidString
        let endpoint = try VoyagerEndpoint(directory: directory)
        defer {
            do { try files.removeItem(atPath: directory) }
            catch { XCTFail("Fixture cleanup: \(error)") }
        }
        XCTAssertThrowsError(try endpoint.runningSocket())
        try files.createSymbolicLink(atPath: endpoint.socket, withDestinationPath: "/dev/null")
        XCTAssertThrowsError(try endpoint.runningSocket())
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory)
        XCTAssertThrowsError(try VoyagerEndpoint(directory: directory))
    }
}
