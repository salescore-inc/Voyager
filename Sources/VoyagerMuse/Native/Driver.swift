import Foundation
import Synchronization
import OSLog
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
        let code: String?

        /// The client-visible reason for a refused operation. Native messages stay private.
        var refusal: Refusal? {
            guard error != nil else { return nil }
            switch code {
            case "context_length_exceeded": return .context
            case "invalid_argument": return .invalidArgument
            default: return .other
            }
        }

        /// Rejects conflicting events on the same operation.
        func validate() throws {
            let flags = [opened, closed, done, done == nil ? cancelled : nil]
            guard ready == nil, request_id != nil,
                  flags.compactMap({ $0 }).count + (token == nil ? 0 : 1) + (error == nil ? 0 : 1) == 1,
                  !flags.contains(false) else { throw Failure.protocolViolation }
        }
    }

    /// Whitelists native categories without exposing arbitrary worker strings.
    private enum Refusal: String, Error {
        case context, invalidArgument, other
    }

    private let launcher: Worker.Launcher
    private var child: (any Worker)?
    private var scope: (lease: Generation.Lifetime, conversation: String)?
    private var session = ""
    private var serial = 0
    private let stop: Stop

    /// Confines native process I/O and model verification to a dedicated thread.
    package static func run(directory: URL, lock: Int32, pool: Pool, managed: Bool = false) async {
        await run(pool: pool, managed: managed) { check in
            let assets = try Assets(directory: directory, check: check)
            return { try Child(assets: assets, lock: lock) }
        }
    }

    /// Supervises workers from the supplied source on a dedicated thread.
    static func run(pool: Pool, managed: Bool, prepare: @escaping Worker.Preparation) async {
        let stop = Stop()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                Thread.detachNewThread {
                    defer { continuation.resume() }
                    var permitted = managed
                    while !stop.flag.withLock({ $0 }) {
                        let loss = serveNative(prepare: prepare, pool: pool, stop: stop, managed: managed)
                        guard managed, let renewed = loss, permitted || renewed else { break }
                        permitted = false
                    }
                }
            }
        } onCancel: {
            stop.flag.withLock { $0 = true }
        }
    }

    private var qualified = false
    private var served = false

    /// Nil stops supervision. A real completion renews the one-replacement allowance.
    private static func serveNative(prepare: Worker.Preparation, pool: Pool, stop: Stop, managed: Bool) -> Bool? {
        var loss: Bool?
        var stage = "assets"
        do {
            try autoreleasepool {
                let launcher = try prepare(stop.check)
                try stop.check()
                let driver = Driver(launcher: launcher, stop: stop)
                defer { driver.discard() }
                stage = "qualification"
                defer { if driver.qualified { stage = "serving" } }
                do { try driver.serve(pool) }
                catch let failure as Failure where driver.qualified {
                    switch failure {
                    case .exited, .deadline: loss = driver.served
                    default: break
                    }
                    throw failure
                }
            }
        } catch is CancellationError where stop.flag.withLock({ $0 }) {
            // Shutdown is not a worker failure.
        } catch {
            let reason = (error as? Failure).map { String(describing: $0) } ?? String(describing: type(of: error))
            Logger(subsystem: "jp.salescore.orion.voyager", category: "worker")
                .error("Worker stopped at \(stage, privacy: .public): \(reason, privacy: .public)")
            FileHandle.standardError.write(Data("Muse offline: \(reason)\n".utf8))
        }
        return loss
    }

    private final class Stop: Sendable {
        let flag = Mutex(false)

        /// Throws once shutdown has been requested.
        func check() throws {
            guard !flag.withLock({ $0 }) else { throw CancellationError() }
        }
    }

    private init(launcher: @escaping Worker.Launcher, stop: Stop) {
        self.launcher = launcher
        self.stop = stop
    }

    /// Requires the actual native DFlash and vision capability announcement.
    private func launch() throws {
        let child = try launcher()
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
        qualified = true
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
                    let terminal: GenerationEvent
                    do {
                        terminal = try generate(job)
                    } catch {
                        let reason: String
                        let failure: ServiceFailure
                        switch error {
                        case let refusal as Refusal:
                            reason = "native." + refusal.rawValue
                            failure = refusal == .context ? .invalidRequest("context") : .interrupted
                        case let rejection as RecipientParser.Rejection:
                            reason = "reply." + rejection.rawValue
                            failure = .interrupted
                        case let delivery as ServiceFailure:
                            reason = "service"
                            failure = delivery
                        default: throw error
                        }
                        discard()
                        pool.reject(id, generation: job, failure: failure)
                        Logger(subsystem: "jp.salescore.orion.voyager", category: "worker")
                            .error("Rejected request operation=\(self.serial, privacy: .public) reason=\(reason, privacy: .public) prefill=\(Self.isPrefill(request), privacy: .public)")
                        return
                    }
                    pool.release(id, generation: job, result: terminal)
                    let complete: Bool
                    switch terminal {
                    case .completed: complete = true
                    case .result(let result): complete = !result.truncated
                    default: complete = false
                    }
                    if complete && !job.cancelled && !job.lifetime.ended && request.conversationID != "startup" {
                        served = true
                    }
                    if Self.isPrefill(request), !job.cancelled, !job.lifetime.ended {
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
        if request.tokens.isEmpty && request.images.isEmpty { command["prompt"] = try Prompt.render(request) }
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
        if response.request_id == serial, let refusal = response.refusal { throw refusal }
        guard response.request_id == serial,
              operation == "open" ? response.opened == true : response.closed == true && response.existed == true
        else { throw Failure.protocolViolation }
    }

    /// Only a single private sample can warm the startup prefix.
    private static func isPrefill(_ request: GenerationRequest) -> Bool {
        request.conversationID == "startup" && request.maxTokens == 1 && !request.tokens.isEmpty
            && request.images.isEmpty && request.tools.isEmpty && request.recipient.isEmpty
    }

    /// Drains control and generation independently, regardless of arrival order.
    private func drain(_ job: Generation, operation: Int) throws -> GenerationEvent {
        guard let child else { throw Failure.exited }
        let prefill = Self.isPrefill(job.request)
        var parser = RecipientParser(tools: job.request.tools)
        let recipient = Prompt.recipient(for: job.request)
        if !recipient.isEmpty {
            _ = try parser.consume(" to=" + recipient + "<|message|>")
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
            if frame.request_id == cancellation, !acknowledged,
               frame.error != nil || (frame.cancelled == true && frame.done == nil) {
                // A refused control is settled, but only the generation terminal frees the slot.
                acknowledged = true
            } else if frame.request_id == operation, terminal == nil {
                if let refusal = frame.refusal {
                    guard job.cancelled else { throw refusal }
                    terminal = .cancelled
                } else if let token = frame.token {
                    if !job.cancelled && !prefill {
                        let text = try parser.consume(token)
                        try job.emit(text)
                    }
                } else if frame.done == true, let reason = frame.finish_reason {
                    if frame.cancelled == true || job.cancelled { terminal = .cancelled }
                    else {
                        let finish: GenerationEvent
                        if prefill {
                            guard reason == "length" || reason == "stop" else { throw Failure.protocolViolation }
                            finish = .lengthLimit
                        } else {
                            let final = try parser.finish(reason: reason)
                            try job.emit(final.text)
                            finish = final.event
                        }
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
            try stop.check()
            try check()
            if let data = try child.pollFrame(milliseconds: 50) {
                return try JSONDecoder().decode(Frame.self, from: data)
            }
        }
        throw Failure.deadline
    }
}
