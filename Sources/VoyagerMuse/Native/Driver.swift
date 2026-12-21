import Foundation
import Synchronization
import VoyagerActors
import VoyagerRuntime

/// Owns the ordered wire protocol for one worker generation.
package final class Driver {
    typealias Failure = Assets.Failure

    /// Decodes only routing fields. Diagnostics never receive native content.
    private struct Frame: Decodable {
        let request_id: Int?
        let opened, closed, existed, done, cancelled: Bool?
        let token, finish_reason, error: String?
        let ready, multiplexed, supports_image, supports_video: Bool?
        let max_inflight_requests, max_named_sessions: Int?
        let default_stop_strings: [String]?

        /// Rejects conflicting events on the same operation.
        func validate() throws {
            let flags = [opened, closed, done, done == nil ? cancelled : nil]
            guard error == nil, ready == nil, request_id != nil,
                  flags.compactMap({ $0 }).count + (token == nil ? 0 : 1) == 1,
                  !flags.contains(false) else { throw Failure.protocolViolation }
        }
    }

    private let child: Child
    private var serial = 0
    private let stop: Stop

    /// Confines native process I/O and model verification to a dedicated thread.
    package static func run(directory: URL, lock: Int32, pool: Pool) async {
        let stop = Stop()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                Thread.detachNewThread {
                    defer { continuation.resume() }
                    serveNative(directory: directory, lock: lock, pool: pool, stop: stop)
                }
            }
        } onCancel: {
            stop.flag.withLock { $0 = true }
        }
    }

    private static func serveNative(directory: URL, lock: Int32, pool: Pool, stop: Stop) {
        do {
            try autoreleasepool {
                let assets = try Assets(directory: directory)
                guard !stop.flag.withLock({ $0 }) else { return }
                let child = try Child(assets: assets, lock: lock)
                let driver = Driver(child: child, stop: stop)
                try driver.serve(pool)
            }
        } catch {
            let reason = (error as? Failure).map { String(describing: $0) } ?? "worker failure"
            FileHandle.standardError.write(Data("Muse offline: \(reason)\n".utf8))
        }
    }

    private final class Stop: Sendable {
        let flag = Mutex(false)
    }

    private init(child: Child, stop: Stop) {
        self.child = child
        self.stop = stop
    }

    /// Validates native capabilities and closes a private generation before publishing readiness.
    private func serve(_ pool: Pool) throws {
        let hello = try receive()
        guard hello.ready == true, hello.multiplexed == true, hello.max_named_sessions == 1,
              hello.max_inflight_requests == 1, hello.supports_image == false, hello.supports_video == false,
              hello.default_stop_strings == ["<|end_of_text|>", "<|eot|>"], child.dflash else {
            throw Failure.incompatible
        }
        let probe = Generation(GenerationRequest(id: "probe", cancellationKey: "private", model: Prompt.model,
                                                messages: [.user("「確認完了」とだけ返答してください。")], maxTokens: 128))
        guard try generate(probe) == .completed else { throw Failure.incompatible }
        let id = pool.register()
        defer { pool.retire(id) }
        while !stop.flag.withLock({ $0 }) {
            try autoreleasepool {
                if let job = pool.assignment(for: id) {
                    let terminal = try generate(job)
                    pool.release(id, generation: job, result: terminal)
                } else if try child.pollFrame(milliseconds: 100) != nil {
                    throw Failure.protocolViolation
                }
            }
        }
    }

    /// Uses separate IDs for open, generation, optional cancellation and close.
    private func generate(_ job: Generation) throws -> GenerationEvent {
        let prompt = try Prompt.render(job.request)
        if job.cancelled { return .cancelled }
        let session = UUID().uuidString
        try sessionOperation("open", session: session)
        var result = GenerationEvent.cancelled
        if job.authorizeSend() {
            serial += 1
            try child.send(["op": "generate", "request_id": serial, "session_id": session,
                            "max_new_tokens": job.request.maxTokens, "temperature": 0, "top_p": 1,
                            "top_k": 0, "seed": 0, "stop": ["<|eot|>"], "prompt": prompt])
            result = try drain(job, operation: serial)
        }
        try sessionOperation("close", session: session)
        return result
    }

    /// Requires an acknowledgement of the exact session transition.
    private func sessionOperation(_ operation: String, session: String) throws {
        serial += 1
        try child.send(["op": operation, "request_id": serial, "session_id": session])
        let response = try receive()
        try response.validate()
        guard response.request_id == serial,
              operation == "open" ? response.opened == true : response.closed == true && response.existed == true
        else { throw Failure.protocolViolation }
    }

    /// Drains control and generation independently, regardless of arrival order.
    private func drain(_ job: Generation, operation: Int) throws -> GenerationEvent {
        var parser = RecipientParser()
        var cancellation: Int?
        var acknowledged = false
        var terminal: GenerationEvent?
        var recovery: ContinuousClock.Instant?
        while true {
            let frame = try receive {
                if job.cancelled, cancellation == nil, terminal == nil {
                    self.serial += 1
                    cancellation = self.serial
                    recovery = .now + .seconds(15)
                    try self.child.send(["op": "cancel", "request_id": self.serial, "target_request_id": operation])
                }
                if let recovery, ContinuousClock.now >= recovery { throw Failure.deadline }
            }
            try frame.validate()
            if frame.request_id == cancellation, frame.cancelled == true, frame.done == nil, !acknowledged {
                acknowledged = true
            } else if frame.request_id == operation, terminal == nil {
                if let token = frame.token {
                    if !job.cancelled {
                        let text = try parser.consume(token)
                        try job.emit(text)
                    }
                } else if frame.done == true, let reason = frame.finish_reason {
                    if frame.cancelled == true || job.cancelled { terminal = .cancelled }
                    else { terminal = try parser.finish(reason: reason) }
                } else { throw Failure.protocolViolation }
            } else { throw Failure.protocolViolation }
            if let terminal, cancellation == nil || acknowledged { return terminal }
        }
    }

    /// Bounds native silence without blocking management RPCs.
    private func receive(check: () throws -> Void = {}) throws -> Frame {
        let deadline = ContinuousClock.now + .seconds(120)
        while ContinuousClock.now < deadline {
            guard !stop.flag.withLock({ $0 }) else { throw CancellationError() }
            try check()
            if let data = try child.pollFrame(milliseconds: 50) {
                return try JSONDecoder().decode(Frame.self, from: data)
            }
        }
        throw Failure.deadline
    }
}
