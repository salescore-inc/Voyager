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
        let prompt_tokens, reused_prompt_tokens, completion_tokens: Int?
        let prefill_ms, decode_ms: Double?
        let default_stop_strings: [String]?

        /// Rejects conflicting events on the same operation.
        func validate() throws {
            let flags = [opened, closed, done, done == nil ? cancelled : nil]
            guard error == nil, ready == nil, request_id != nil,
                  flags.compactMap({ $0 }).count + (token == nil ? 0 : 1) == 1,
                  !flags.contains(false) else { throw Failure.protocolViolation }
        }
    }

    private let assets: Assets
    private let lock: Int32
    private var child: Child?
    private var scope: (lease: Generation.Lifetime, conversation: String)?
    private var session = ""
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
                let driver = Driver(assets: assets, lock: lock, stop: stop)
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

    private init(assets: Assets, lock: Int32, stop: Stop) {
        self.assets = assets
        self.lock = lock
        self.stop = stop
    }

    /// Requires the actual native DFlash and vision capability announcement.
    private func launch() throws {
        let child = try Child(assets: assets, lock: lock)
        self.child = child
        let hello = try receive()
        guard hello.ready == true, hello.multiplexed == true, hello.max_named_sessions == 1,
              hello.max_inflight_requests == 1, hello.supports_image == true,
              hello.default_stop_strings == ["<|end_of_text|>", "<|eot|>"], child.dflash else {
            throw Failure.incompatible
        }
    }

    /// A named session close alone leaves process-wide prefix checkpoints alive.
    private func discard() {
        child = nil
        session = ""
        scope = nil
    }

    private func serve(_ pool: Pool) throws {
        try launch()
        let probe = Generation(GenerationRequest(id: "probe", cancellationKey: "private", model: Prompt.model,
                                                messages: [.user("「確認完了」とだけ返答してください。")], maxTokens: 128))
        guard try generate(probe) == .completed else { throw Failure.incompatible }
        try sessionOperation("close", session: session)
        session = ""
        let id = pool.register()
        defer { pool.retire(id) }
        while !stop.flag.withLock({ $0 }) {
            try autoreleasepool {
                if scope?.lease.ended == true { discard() }
                if let job = pool.assignment(for: id) {
                    let request = job.request
                    if let scope, scope.lease !== job.lifetime || (scope.conversation != (request.conversationID.isEmpty ? "standalone" : request.conversationID) && !scope.conversation.isEmpty) ||
                        !request.images.isEmpty { discard() }
                    if child == nil { try launch() }
                    let terminal = try generate(job)
                    pool.release(id, generation: job, result: terminal)
                    let complete: Bool
                    switch terminal {
                    case .completed: complete = true
                    case .result(let result): complete = !result.truncated
                    default: complete = false
                    }
                    if request.conversationID == "startup", request.maxTokens == 1, !job.cancelled,
                       request.images.isEmpty, !job.lifetime.ended {
                        // Only this lease may adopt its own public prefill on the first real turn.
                        scope = (job.lifetime, "")
                    } else if complete && !job.cancelled && !job.lifetime.ended && request.images.isEmpty {
                        scope = (job.lifetime, request.conversationID.isEmpty ? "standalone" : request.conversationID)
                    } else { discard() }
                } else if let child {
                    if try child.pollFrame(milliseconds: 100) != nil { throw Failure.protocolViolation }
                } else { Thread.sleep(forTimeInterval: 0.05) }
            }
        }
    }

    /// Sends the entire authoritative prompt. Native token comparison selects reusable KV.
    private func generate(_ job: Generation) throws -> GenerationEvent {
        guard let child else { throw Failure.exited }
        if job.cancelled { return .cancelled }
        if session.isEmpty {
            session = UUID().uuidString
            try sessionOperation("open", session: session)
        }
        guard job.authorizeSend() else { return .cancelled }
        serial += 1
        let request = job.request
        var command: [String: Any] = ["op": "generate", "request_id": serial, "session_id": session,
            "max_new_tokens": request.maxTokens, "temperature": 0, "top_p": 1, "top_k": 0,
            "seed": 0, "stop": ["<|eot|>"]]
        if request.tokens.isEmpty { command["prompt"] = try Prompt.render(request) }
        else { command["prompt_segments"] = try Prompt.segments(request) }
        try child.send(command)
        return try drain(job, operation: serial)
    }

    /// Requires an acknowledgement of the exact session transition.
    private func sessionOperation(_ operation: String, session: String) throws {
        guard let child else { throw Failure.exited }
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
        guard let child else { throw Failure.exited }
        var parser = RecipientParser(tools: job.request.tools)
        if !job.request.recipient.isEmpty {
            _ = try parser.consume(" to=" + job.request.recipient + "<|message|>")
        }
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
                    try child.send(["op": "cancel", "request_id": self.serial, "target_request_id": operation])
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
                    else {
                        let finish = try parser.finish(reason: reason)
                        if job.request.tokens.isEmpty { terminal = finish }
                        else {
                            guard let prompt = frame.prompt_tokens, let cached = frame.reused_prompt_tokens,
                                  let generated = frame.completion_tokens, let prefill = frame.prefill_ms,
                                  let decode = frame.decode_ms, prompt > 0, (0...prompt).contains(cached),
                                  generated > 0, (0...86400000).contains(prefill), (0...86400000).contains(decode)
                            else { throw Failure.protocolViolation }
                            terminal = .result(.init(call: finish == .completed ? parser.call : "",
                                prompt: prompt, cached: cached, generated: generated,
                                prefillMilliseconds: Int(prefill), decodeMilliseconds: Int(decode),
                                truncated: finish == .lengthLimit))
                        }
                    }
                } else { throw Failure.protocolViolation }
            } else { throw Failure.protocolViolation }
            if let terminal, cancellation == nil || acknowledged { return terminal }
        }
    }

    /// Bounds native silence without blocking management RPCs.
    private func receive(check: () throws -> Void = {}) throws -> Frame {
        guard let child else { throw Failure.exited }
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
