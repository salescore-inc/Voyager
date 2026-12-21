import NIOCore

actor ManagedLifetime {
    let listener: any Channel
    let managed: Bool
    private var connected = 0
    private var closing = false

    init(listener: any Channel, managed: Bool) {
        self.listener = listener
        self.managed = managed
    }

    func admit() -> Bool {
        guard !closing, connected < 64 else { return false }
        connected += 1
        return true
    }

    func release() {
        connected -= 1
        closeIfIdle()
    }

    func closeIfIdle() {
        guard managed, !closing, connected == 0 else { return }
        closing = true
        listener.close(promise: nil)
    }
}
