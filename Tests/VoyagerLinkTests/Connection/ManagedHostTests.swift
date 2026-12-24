import Foundation
import VoyagerActors
@testable import VoyagerLink
import XCTest

final class ManagedHostTests: XCTestCase {
    func testLifetime() async throws {
        let directory = "/tmp/voyager-test-" + UUID().uuidString
        let endpoint = try Endpoint(directory: directory)
        defer {
            do { try FileManager.default.removeItem(atPath: directory) }
            catch { XCTFail("Fixture cleanup: \(error)") }
        }
        let server = Task { try await Host.serve(at: endpoint, managed: true) }
        let deadline = ContinuousClock.now + .seconds(4)
        while try !endpoint.hasValidSocket() {
            if ContinuousClock.now >= deadline { return XCTFail("Server did not start") }
            try await Task.sleep(for: .milliseconds(20))
        }
        do {
            try await endpoint.withOwnership { XCTFail("Duplicate owner") }
        } catch Endpoint.Failure.occupied {}
        let probe = try await ManagedClient.status(at: endpoint)
        let idle = try await ConnectionTests.connect(endpoint.socket)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(FileManager.default.fileExists(atPath: endpoint.socket))
        try await Connection.withService(at: endpoint.socket) { first in
            let status = try await first.acquireLease()
            let repeated = try await first.acquireLease()
            XCTAssertEqual(repeated.generation, status.generation)
            XCTAssertEqual(status.generation, probe.generation)
            XCTAssertEqual(status.readyWorkers, 0)
            XCTAssertNotNil(UUID(uuidString: status.generation))
            do {
                try await first.begin(GenerationRequest(id: "one", cancellationKey: "key", model: "test",
                                                       messages: [.user("test")], maxTokens: 8))
                XCTFail("A service without workers accepted a generation")
            } catch let failure as ServiceFailure {
                XCTAssertEqual(failure, .unavailable)
            }
            try await Connection.withService(at: endpoint.socket) { second in
                let other = try await second.acquireLease()
                XCTAssertEqual(other.generation, status.generation)
            }
            let last = try await first.status()
            XCTAssertEqual(last.generation, status.generation)
        }
        try await server.value
        try await idle.channel.closeFuture.get()
        XCTAssertFalse(FileManager.default.fileExists(atPath: endpoint.socket))
        try await endpoint.withOwnership {}
    }

    func testPendingConnectionDoesNotCancelStartupExpiry() async throws {
        let directory = "/tmp/voyager-idle-" + UUID().uuidString
        let endpoint = try Endpoint(directory: directory)
        defer {
            do { try FileManager.default.removeItem(atPath: directory) }
            catch { XCTFail("Fixture cleanup: \(error)") }
        }
        let server = Task { try await Host.serve(at: endpoint, managed: true, registrationLimit: .seconds(1)) }
        let deadline = ContinuousClock.now + .seconds(4)
        while try !endpoint.hasValidSocket() {
            guard .now < deadline else { return XCTFail("Server did not start") }
            try await Task.sleep(for: .milliseconds(10))
        }
        let idle = try await ConnectionTests.connect(endpoint.socket)
        _ = try await ManagedClient.status(at: endpoint)
        try await server.value
        try await idle.channel.closeFuture.get()
        XCTAssertFalse(FileManager.default.fileExists(atPath: endpoint.socket))
    }

    func testStagingPathCannotReplaceFiles() async throws {
        let endpoint = try Endpoint(directory: "/tmp/voyager-test-" + UUID().uuidString)
        let files = FileManager.default
        defer {
            do { try files.removeItem(atPath: endpoint.directory) }
            catch { XCTFail("Fixture cleanup: \(error)") }
        }
        try await endpoint.withOwnership {
            let path = try endpoint.prepareListener()
            try files.createSymbolicLink(atPath: path, withDestinationPath: "/dev/null")
            XCTAssertThrowsError(try endpoint.prepareListener())
            XCTAssertThrowsError(try endpoint.publishListener(at: path))
            XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: path), "/dev/null")
            XCTAssertFalse(try endpoint.hasValidSocket())
        }
    }

    func testRejectsUnexpectedPaths() throws {
        let files = FileManager.default
        let directory = "/tmp/voyager-test-" + UUID().uuidString
        let endpoint = try Endpoint(directory: directory)
        defer {
            do { try files.removeItem(atPath: directory) }
            catch { XCTFail("Fixture cleanup: \(error)") }
        }
        XCTAssertThrowsError(try endpoint.runningSocket())
        try files.createSymbolicLink(atPath: endpoint.socket, withDestinationPath: "/dev/null")
        XCTAssertThrowsError(try endpoint.runningSocket())
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory)
        XCTAssertThrowsError(try Endpoint(directory: directory))
    }
}
