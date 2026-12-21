import Synchronization
import VoyagerActors

/// A single request with a bounded, single-reader mailbox shared with the backend thread.
package final class Generation: Sendable {
    /// Server-owned lease identity shared only by requests on one connection.
    package final class Lifetime: Sendable {
        private let closed = Mutex(false)
        package var ended: Bool { closed.withLock { $0 } }
        func close() { closed.withLock { $0 = true } }
    }
    package let lifetime: Lifetime

    /// The immutable input and connection-local cancellation credential.
    package let request: GenerationRequest
    private typealias Reply = Result<GenerationEvent, ServiceFailure>
    private typealias Reader = CheckedContinuation<Reply, Never>

    /// All transitions are synchronous. Resume readers after leaving the critical section.
    private struct State {
        var sent = false
        var text = ""
        var bytes = 0
        var terminal: Reply?
        var reader: Reader?
    }
    private let state = Mutex(State())

    /// Captures the request before reserving a worker.
    package init(_ request: GenerationRequest, lifetime: Lifetime = Lifetime()) {
        self.request = request
        self.lifetime = lifetime
    }

    /// Authorizes the only generation write unless cancellation won during open.
    package func authorizeSend() -> Bool {
        state.withLock {
            guard !$0.sent, $0.terminal == nil else { return false }
            $0.sent = true
            return true
        }
    }

    /// Indicates that the driver must stop sending output and drain the worker.
    package var cancelled: Bool {
        state.withLock { $0.terminal == .success(.cancelled) }
    }

    /// Buffers only user-facing text and refuses an oversized response.
    package func emit(_ text: String) throws(ServiceFailure) {
        guard !text.isEmpty else { return }
        let count = text.utf8.count
        let reader = try state.withLock { value throws(ServiceFailure) -> Reader? in
            guard value.terminal == nil else { return nil }
            guard count <= 65536 - value.bytes else { throw .interrupted }
            value.bytes += count
            let pending = value.reader
            if pending == nil { value.text += text }
            value.reader = nil
            return pending
        }
        reader?.resume(returning: .success(.text(text)))
    }

    /// Commits the first result and immediately releases a waiting reader.
    @discardableResult
    package func finish(_ result: Result<GenerationEvent, ServiceFailure>) -> Bool {
        let (won, reader) = state.withLock { value -> (Bool, Reader?) in
            guard value.terminal == nil else { return (false, nil) }
            value.terminal = result
            if result == .success(.cancelled) { value.text = "" }
            defer { value.reader = nil }
            return (true, value.reader)
        }
        reader?.resume(returning: result)
        return won
    }

    /// Returns a buffered delta or waits for the next transition.
    func read() async -> Result<GenerationEvent, ServiceFailure> {
        await withCheckedContinuation { reader in
            let reply = state.withLock { value -> Reply? in
                if !value.text.isEmpty {
                    defer { value.text = "" }
                    return .success(.text(value.text))
                }
                if let result = value.terminal { return result }
                guard value.reader == nil else { return .failure(.conflict) }
                value.reader = reader
                return nil
            }
            if let reply { reader.resume(returning: reply) }
        }
    }
}
