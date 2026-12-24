import Foundation
import Synchronization
import VoyagerActors

/// Reserves healthy single-slot workers without queuing behind another connection.
package final class Pool: Sendable {
    /// A worker admission remains reserved until its driver reports cleanup.
    private struct Slot {
        var active: Generation?
    }
    private let slots = Mutex<[UUID: Slot]>([:])
    private let offline = Mutex(false)

    /// Called only by the supervisor after the final slot has been retired.
    package func finishSupervision() {
        offline.withLock { $0 = true }
    }

    private let capabilities: ModelCapabilities?
    private let prepare: @Sendable (GenerationRequest) throws(ServiceFailure) -> GenerationRequest

    /// Installs the input policy for the pool's model.
    package init(capabilities: ModelCapabilities? = nil,
                 prepare: @escaping @Sendable (GenerationRequest) throws(ServiceFailure) -> GenerationRequest) {
        self.capabilities = capabilities
        self.prepare = prepare
    }

    /// Publishes a new instance after a successful probe.
    package func register() -> UUID {
        let id = UUID()
        slots.withLock { $0[id] = Slot() }
        return id
    }

    /// Atomically withdraws the failed instance and interrupts its sole owner.
    package func retire(_ id: UUID) {
        let pending = slots.withLock { $0.removeValue(forKey: id)?.active }
        pending?.finish(.failure(.interrupted))
    }

    /// Returns the assignment owned exclusively by this driver's thread.
    package func assignment(for id: UUID) -> Generation? {
        slots.withLock { $0[id]?.active }
    }

    /// Makes the slot reusable after close, then wakes the terminal reader.
    /// Returns whether this terminal won against cancellation and disconnect.
    @discardableResult
    package func release(_ id: UUID, generation: Generation, result: GenerationEvent) -> Bool {
        finish(id, generation: generation, outcome: .success(result))
    }

    /// Keeps a healthy supervisor available after an invalid recipient or oversized response.
    package func reject(_ id: UUID, generation: Generation, failure: ServiceFailure) {
        _ = finish(id, generation: generation, outcome: .failure(failure))
    }

    private func finish(_ id: UUID, generation: Generation, outcome: Result<GenerationEvent, ServiceFailure>) -> Bool {
        let owned = slots.withLock { slots in
            guard slots[id]?.active === generation else { return false }
            slots[id]?.active = nil
            return true
        }
        return owned && generation.finish(outcome)
    }

    /// Creates isolated connection state for the host.
    package func session(generation: String) -> any InferenceSession {
        Session(pool: self, generation: generation)
    }

    /// Holds one request until its terminal has been consumed or the peer leaves.
    private actor Session: InferenceSession {
        let pool: Pool
        let generation: String
        let lifetime = Generation.Lifetime()
        var current: Generation?
        var reading = false
        var closed = false

        init(pool: Pool, generation: String) {
            self.pool = pool
            self.generation = generation
        }

        func status() async throws(ServiceFailure) -> ServiceStatus {
            guard !pool.offline.withLock({ $0 }) else { throw .unavailable }
            return ServiceStatus(generation: generation, readyWorkers: pool.slots.withLock { $0.count }, queuedRequests: 0, capabilities: pool.capabilities)
        }

        func begin(_ request: GenerationRequest) async throws(ServiceFailure) {
            guard !closed else { throw .interrupted }
            guard current == nil else { throw .conflict }
            let prepared = try pool.prepare(request)
            let job = Generation(prepared, lifetime: lifetime)
            try pool.slots.withLock { slots throws(ServiceFailure) in
                guard !slots.isEmpty else { throw .unavailable }
                guard let id = slots.first(where: { $0.value.active == nil })?.key else { throw .overloaded }
                slots[id]?.active = job
            }
            current = job
        }

        func next(_ id: String) async throws(ServiceFailure) -> GenerationEvent {
            guard let job = current, job.request.id == id else { throw .notFound }
            guard !reading else { throw .conflict }
            reading = true
            defer { reading = false }
            let reply = await job.read()
            guard !closed else { throw .interrupted }
            if case .success(.text) = reply { return try reply.get() }
            current = nil
            return try reply.get()
        }

        func cancel(_ id: String, key: String) async throws(ServiceFailure) -> Bool {
            guard let job = current, job.request.id == id else { throw .notFound }
            guard job.request.cancellationKey == key else { throw .unauthorized }
            return job.finish(.success(.cancelled))
        }

        func shutdown() async {
            closed = true
            lifetime.close()
            current?.finish(.success(.cancelled))
            current = nil
        }
    }
}
