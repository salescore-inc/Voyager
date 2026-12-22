import Foundation
@testable import VoyagerMuse

/// Speaks the worker protocol in memory. The prompt selects one failure to inject.
final class ScriptedWorker: Worker {
    enum Script: String, CaseIterable {
        case refuse = "SCRIPT-REFUSE", overflow = "SCRIPT-OVERFLOW", malformed = "SCRIPT-MALFORMED"
        case deadline = "SCRIPT-DEADLINE"
        case exit = "SCRIPT-EXIT", unknown = "SCRIPT-UNKNOWN", hold = "SCRIPT-HOLD", literal = "SCRIPT-LITERAL"
    }

    let dflash = true
    private var frames: [[String: Any]] = [[
        "ready": true, "multiplexed": true, "max_named_sessions": 1, "max_inflight_requests": 1,
        "supports_image": true, "default_stop_strings": ["<|end_of_text|>", "<|eot|>"]
    ]]
    private var timedOut = false
    private var exited = false

    func send(_ fields: [String: Any]) throws {
        guard let id = fields["request_id"] as? Int, let operation = fields["op"] as? String else {
            throw Assets.Failure.protocolViolation
        }
        switch operation {
        case "open": frames.append(["request_id": id, "opened": true])
        case "close": frames.append(["request_id": id, "closed": true, "existed": true])
        case "cancel":
            // Refuse the control first, then end its target.
            frames.append(["request_id": id, "error": "refused"])
            frames.append(["request_id": fields["target_request_id"] as? Int ?? 0, "done": true, "finish_reason": "stop"])
        case "generate": generate(id, prompt: fields["prompt"] as? String ?? "")
        default: throw Assets.Failure.protocolViolation
        }
    }

    private func generate(_ id: Int, prompt: String) {
        var body = "ok"
        switch Script.allCases.first(where: { prompt.contains($0.rawValue) }) {
        case .refuse: return frames.append(["request_id": id, "error": "refused", "code": "invalid_argument"])
        case .overflow: return frames.append(["request_id": id, "error": "long", "code": "context_length_exceeded"])
        case .unknown: return frames.append(["request_id": id + 100, "error": "stray"])
        case .deadline: timedOut = true; return
        case .exit: exited = true; return
        case .hold: return frames.append(["request_id": id, "token": " to=user<|message|>partial"])
        case .malformed: body = "a<|message|>b"
        case .literal: body = "a <| b <"
        case nil: break
        }
        frames.append(["request_id": id, "token": " to=user<|message|>" + body])
        frames.append(["request_id": id, "done": true, "finish_reason": "stop"])
    }

    func pollFrame(milliseconds: Int32) throws -> Data? {
        if timedOut { throw Assets.Failure.deadline }
        if exited { throw Assets.Failure.exited }
        guard !frames.isEmpty else { usleep(1000); return nil }
        return try JSONSerialization.data(withJSONObject: frames.removeFirst())
    }
}
