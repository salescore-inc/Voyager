/// The only reusable private state of a live process. The native engine matches actual tokens.
struct SessionScope {
    /// A prefix has no private conversation and can seed only its own lease.
    private enum Binding {
        case prefix
        case conversation(String, tools: Set<String>)
    }
    private let lifetime: Generation.Lifetime
    private let binding: Binding

    /// Records only fully drained private samples or successful text turns.
    init(_ job: Generation) {
        lifetime = job.lifetime
        let request = job.request
        binding = request.isPrefill == true ? .prefix : .conversation(request.conversationID, tools: Set(request.tools))
    }

    /// Ends ownership on disconnect, lease transfer, image boundaries and permission changes.
    func allows(_ job: Generation?) -> Bool {
        guard !lifetime.ended else { return false }
        guard let job else { return true }
        let request = job.request
        guard job.lifetime === lifetime, request.images.isEmpty, request.isPrefill != true else { return false }
        switch binding {
        case .prefix: return true
        case .conversation(let conversation, let tools):
            return conversation == request.conversationID && tools == Set(request.tools)
        }
    }
}
