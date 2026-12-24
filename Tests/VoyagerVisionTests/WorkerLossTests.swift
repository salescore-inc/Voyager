import Darwin
import Foundation
import VoyagerActors
@testable import VoyagerLFM
@testable import VoyagerLink
@testable import VoyagerMuse
import XCTest

/// Observes child loss and replacement while holding the exclusive test host lock.
final class WorkerLossTests: XCTestCase {
    /// Selects only an exact executable launched directly by this test process.
    private static func child(_ executable: URL) throws -> pid_t {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,ppid=,comm="]
        process.standardOutput = output
        try process.run()
        let bytes = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ServiceFailure.unavailable }
        let matches = String(decoding: bytes, as: UTF8.self).split(separator: "\n").compactMap { row -> pid_t? in
            let fields = row.split(separator: " ", maxSplits: 2)
            guard fields.count == 3, pid_t(fields[1]) == getpid(), fields[2] == executable.path,
                  let pid = pid_t(fields[0]), pid > 1 else { return nil }
            return pid
        }
        XCTAssertEqual(matches.count, 1)
        guard matches.count == 1, let pid = matches.first else { throw ServiceFailure.unavailable }
        return pid
    }

    private static func waitUntilReady(_ session: any InferenceSession) async throws {
        let deadline = ContinuousClock.now + .seconds(120)
        while try await session.status().readyWorkers == 0 {
            guard ContinuousClock.now < deadline else { throw ServiceFailure.unavailable }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    func testQualifiedLossDuringGeneration() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let muse = env["VOYAGER_NATIVE"], let lfm = env["VOYAGER_LFM3"] else {
            throw XCTSkip("Set both native directories for worker loss verification")
        }
        let glimmer = URL(fileURLWithPath: muse)
        let liquid = URL(fileURLWithPath: lfm)
        let backends: [(String, any Backend, URL, Bool)] = [
            (Prompt.model, VoyagerMuse.LocalBackend(directory: glimmer, managed: true),
             glimmer.appendingPathComponent("muse_glimmer_batching_worker"), true),
            (Profile.vision.rawValue, VoyagerLFM.LocalBackend(directory: liquid, profile: .vision),
             liquid.appendingPathComponent("voyager-lfm3"), false)
        ]
        let endpoint = try Endpoint.makeForCurrentUser()
        try await endpoint.withLockedDescriptor { lock in
            for (model, backend, executable, managed) in backends {
                let task = Task { await backend.run(lock: lock) }
                defer {
                    task.cancel()
                    await task.value
                }
                let session = backend.session(generation: "loss")
                defer { await session.shutdown() }
                try await Self.waitUntilReady(session)
                let original = try Self.child(executable)
                try await session.begin(.init(id: "active", cancellationKey: "k", model: model,
                    messages: [.user("List the integers from 1 to 500.")], maxTokens: 1024))
                guard case .text = try await session.next("active") else { return XCTFail("Expected streaming text") }
                guard kill(original, SIGKILL) == 0 else { return XCTFail("Could not interrupt the test worker") }
                do {
                    while case .text = try await session.next("active") {}
                    XCTFail("A lost generation cannot complete")
                } catch ServiceFailure.interrupted {}
                if managed {
                    let recovering = try await session.status()
                    XCTAssertEqual(recovering.readyWorkers, 0)
                    try await Self.waitUntilReady(session)
                    let replacement = try Self.child(executable)
                    XCTAssertNotEqual(original, replacement)
                    do {
                        _ = try await session.next("active")
                        XCTFail("Old request survived replacement")
                    } catch ServiceFailure.notFound {}
                    try await session.begin(.init(id: "fresh", cancellationKey: "k", model: model,
                        messages: [.user("「確認完了」とだけ返答してください。")], maxTokens: 128))
                    var answer = ""
                    while true {
                        let event = try await session.next("fresh")
                        guard case .text(let text) = event else {
                            XCTAssertEqual(event, .completed)
                            break
                        }
                        answer += text
                    }
                    XCTAssertEqual(answer, "確認完了")
                } else {
                    await task.value
                    do {
                        _ = try await session.status()
                        XCTFail("A failed standalone LFM worker was still available")
                    } catch ServiceFailure.unavailable {}
                }
                let gone = kill(original, 0) == -1 && errno == ESRCH
                XCTAssertTrue(gone, "The retired child must be reaped")
            }
        }
    }
}
