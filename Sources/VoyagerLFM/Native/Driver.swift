import Foundation
import VoyagerActors
import VoyagerRuntime

/// One private Metal process. Only a cancelled assignment permits a fresh instance.
final class Driver {
    typealias Failure = WorkerProcess.Failure
    private let child: WorkerProcess
    private var serial = 0

    /// Each frame belongs to exactly one request on this child.
    struct Frame: Decodable {
        enum Event: String, Decodable { case text, stop, limit, invalid }
        let id: Int
        let event: Event
        let text: String?
        let generated, cached, proposed, accepted: Int?

        /// Requires measured DFlash2 acceptance during private qualification.
        func validate(id expected: Int, limit: Int, probe: Bool) throws {
            guard id == expected else { throw Failure.protocolViolation }
            switch event {
            case .text, .invalid:
                guard generated == nil, cached == nil, proposed == nil, accepted == nil,
                      event == .text ? text?.isEmpty == false : text == nil else { throw Failure.protocolViolation }
            case .stop, .limit:
                guard text == nil, let generated, (1...limit).contains(generated), cached == 0,
                      let proposed, let accepted, accepted >= 0, accepted <= proposed, accepted <= generated,
                      !probe || accepted > 0 else { throw Failure.protocolViolation }
            }
        }
    }

    init(assets: Assets, lock: Int32) throws {
        child = try WorkerProcess(binary: assets.binary, arguments: assets.arguments, environment: [], lock: lock)
    }

    /// Registers only after a private generation. Tear down on cancellation before serving another client.
    func serve(pool: Pool, check: () throws -> Void) throws {
        let probe = [["role": "user", "content": "Count from one to ten in English."]]
        guard try generate(messages: probe, limit: 64, job: nil, check: check) == .success(.completed) else {
            throw Failure.incompatible
        }
        try check()
        let slot = pool.register()
        defer { pool.retire(slot) }
        while true {
            try check()
            guard let job = pool.assignment(for: slot) else {
                if try child.pollFrame(milliseconds: 5) != nil { throw Failure.protocolViolation }
                continue
            }
            guard job.authorizeSend() else {
                pool.release(slot, generation: job, result: .cancelled)
                continue
            }
            let result = try autoreleasepool {
                try generate(messages: Profile.messages(for: job.request), limit: job.request.maxTokens, job: job, check: check)
            }
            switch result {
            case .success(.cancelled): return
            case .success(let terminal):
                pool.release(slot, generation: job, result: terminal)
            case .failure(let failure):
                pool.reject(slot, generation: job, failure: failure)
            }
        }
    }

    /// Drains only the current operation. A request refusal is scoped to its assignment.
    private func generate(messages: [[String: Any]], limit: Int, job: Generation?,
                          check: () throws -> Void) throws -> Result<GenerationEvent, ServiceFailure> {
        serial += 1
        try child.send(["id": serial, "messages": messages, "limit": limit])
        let deadline = ContinuousClock.now + .seconds(90)
        var visible = false
        var deliveryFailure: ServiceFailure?
        while true {
            try check()
            if job?.cancelled == true { return .success(.cancelled) }
            guard ContinuousClock.now < deadline else { throw Failure.deadline }
            guard let data = try child.pollFrame(milliseconds: 10) else { continue }
            let frame = try JSONDecoder().decode(Frame.self, from: data)
            try frame.validate(id: serial, limit: limit, probe: job == nil)
            switch frame.event {
            case .text:
                guard let text = frame.text else { throw Failure.protocolViolation }
                visible = visible || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                // Drain through the terminal frame even if the delivery budget was exceeded.
                if let job, deliveryFailure == nil {
                    do { try job.emit(text) }
                    catch { deliveryFailure = error }
                }
            case .invalid:
                guard !visible else { throw Failure.protocolViolation }
                return .failure(.invalidRequest("input"))
            case .stop, .limit:
                if job == nil, let accepted = frame.accepted, let proposed = frame.proposed {
                    FileHandle.standardError.write(Data("LFM3 Metal DFlash2 probe: \(accepted)/\(proposed) accepted\n".utf8))
                }
                if let deliveryFailure { return .failure(deliveryFailure) }
                if frame.event == .limit { return .success(.lengthLimit) }
                return visible ? .success(.completed) : .failure(.interrupted)
            }
        }
    }
}
