import ActorSystemCore
import Foundation
import NIOCore
import NIOPosix
import VoyagerActors
import VoyagerLink
import XCTest

final class ConnectionTests: XCTestCase {
    typealias Socket = Connection.Socket
    static let pathVariable = "VOYAGER_TEST_LISTENER"

    func testRemoteService() async throws {
        if let path = ProcessInfo.processInfo.environment[Self.pathVariable] {
            try await Self.host(path)
            return
        }

        let folder = "/tmp/voyager-" + UUID().uuidString
        let path = folder + "/socket"
        let files = FileManager.default
        try files.createDirectory(atPath: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer {
            do { try files.removeItem(atPath: folder) }
            catch { XCTFail("Could not remove fixture: \(error)") }
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["xctest", "-XCTest", "VoyagerLinkTests.ConnectionTests/testRemoteService", Bundle(for: Self.self).bundlePath]
        var env = ProcessInfo.processInfo.environment
        env[Self.pathVariable] = path
        process.environment = env
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let deadline = ContinuousClock.now + .seconds(12)
        while !files.fileExists(atPath: path + ".ready") {
            guard process.isRunning, ContinuousClock.now < deadline else {
                XCTFail("Listener did not start")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        for cancelling in [false, true] {
            try await Connection.withService(at: path) { service in
                let status = try await service.status()
                XCTAssertNotEqual(status.generation, String(getpid()))
                XCTAssertEqual(status.readyWorkers, 1)
                let text = String(repeating: "ボイジャー", count: 2_000)
                let id = cancelling ? "waiting" : "r"
                let request = GenerationRequest(id: id, cancellationKey: "secret", model: "fixture",
                                                messages: [.user(text)], maxTokens: 128)
                try await service.begin(request)
                let first = try await service.next(id)
                XCTAssertEqual(first, .text(text))
                async let terminal = service.next(id)
                if cancelling {
                    let readDeadline = ContinuousClock.now + .seconds(3)
                    while try await service.status().queuedRequests == 0 {
                        guard ContinuousClock.now < readDeadline else { throw ServiceFailure.interrupted }
                        try await Task.sleep(for: .milliseconds(5))
                    }
                    do {
                        _ = try await service.cancel(id, key: "wrong")
                        XCTFail("Accepted the wrong key")
                    } catch let failure as ServiceFailure {
                        XCTAssertEqual(failure, .unauthorized)
                    }
                    let cancelled = try await service.cancel(id, key: "secret")
                    XCTAssertTrue(cancelled)
                }
                let last = try await terminal
                XCTAssertEqual(last, cancelling ? .cancelled : .completed)
            }
        }
        try await Connection.withService(at: path) { service in
            let request = ChatRequest(id: "history", cancellationKey: "k", model: "fixture",
                messages: [.user("first", image: Data([1, 2])), .assistant("ok"), .user("last")],
                maxTokens: 32)
            try await service.begin(chat: request)
            let reply = try await service.next(request.id)
            XCTAssertEqual(reply, .text("first"))
            let terminal = try await service.next(request.id)
            XCTAssertEqual(terminal, .completed)
        }
        do {
            _ = try await Connection.withService(at: path) { service in
                try await service.status()
            }
            XCTFail("EOF was accepted as a valid response")
        } catch ActorSystemError.transportClosed {
            // The peer closed with one pending invocation.
        }
        for header: [UInt8] in [[255, 255, 255, 255], [0, 0, 0, 40, 1]] {
            let socket = try await Self.connect(path)
            try await Connection.withService(on: socket) { service in
                // Complete peer verification before injecting a bad frame and closing the connection.
                _ = try await service.status()
                try await socket.channel.writeAndFlush(ByteBuffer(bytes: header))
            }
        }
        while process.isRunning && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard !process.isRunning else { return XCTFail("Listener did not stop") }
        XCTAssertEqual(process.terminationStatus, 0)
    }

    static func connect(_ path: String) async throws -> Socket {
        try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .connect(unixDomainSocketPath: path) { channel in
                channel.eventLoop.makeCompletedFuture { try Socket(wrappingChannelSynchronously: channel) }
            }
    }

    static func host(_ path: String) async throws {
        let server = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .bind(unixDomainSocketPath: path) { channel in
                channel.eventLoop.makeCompletedFuture { try Socket(wrappingChannelSynchronously: channel) }
            }
        try await server.executeThenClose { incoming in
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            try Data().write(to: URL(fileURLWithPath: path + ".ready"))
            var iterator = incoming.makeAsyncIterator()
            for _ in 0..<3 {
                guard let socket = try await iterator.next() else { return XCTFail("No connection") }
                let session = TestSession()
                try await Connection.serve(on: socket, session: session)
                let stopped = await session.stopped
                XCTAssertTrue(stopped)
            }
            guard let dropping = try await iterator.next() else { return XCTFail("No disconnect fixture") }
            try await dropping.executeThenClose { frames, _ in
                var frameIterator = frames.makeAsyncIterator()
                let frame = try await frameIterator.next()
                XCTAssertNotNil(frame)
            }
            for _ in 0..<2 {
                guard let socket = try await iterator.next() else { return XCTFail("No malformed frame fixture") }
                let session = TestSession()
                do {
                    try await Connection.serve(on: socket, session: session)
                    XCTFail("Malformed frame accepted")
                } catch ActorSystemError.decodingFailed {
                    let stopped = await session.stopped
                    XCTAssertTrue(stopped)
                }
            }
        }
    }
}
