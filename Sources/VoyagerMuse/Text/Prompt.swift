import Foundation
import VoyagerActors

/// The pinned Glimmer 1.5 text template with low reasoning and no tools.
package enum Prompt {
    package static let model = "muse-glimmer-1.5-30b"

    /// Applies a conservative one-token-per-UTF-8-byte upper bound before admission.
    package static func validate(_ request: GenerationRequest) throws(ServiceFailure) {
        _ = try render(request)
    }

    /// Renders a system instruction followed by alternating user/assistant turns.
    static func render(_ request: GenerationRequest, date: String = Date.now.ISO8601Format().prefix(10).description)
        throws(ServiceFailure) -> String {
        guard request.model == model else { throw .invalidRequest("model") }
        guard (1...1024).contains(request.maxTokens) else { throw .invalidRequest("maxTokens") }
        guard (1...256).contains(request.messages.count) else { throw .invalidRequest("messages") }
        var parts = ["You are an open source large language model trained by Meta Superintelligence Labs",
                     "Knowledge cutoff: 2026-02-28.", "Current date: \(date)."]
        var turns = request.messages[...]
        var instructions = ""
        if case .system(let text) = turns.first {
            instructions = try escape(text)
                .replacingOccurrences(of: "Reasoning effort", with: "Reasoning strength")
                .replacingOccurrences(of: "Reasoning Effort", with: "Reasoning Strength")
                .replacingOccurrences(of: "reasoning effort", with: "reasoning strength")
                .replacingOccurrences(of: "REASONING EFFORT", with: "REASONING STRENGTH")
            if !instructions.isEmpty { parts.append(instructions) }
            turns = turns.dropFirst()
        }
        if !instructions.lowercased().contains("reasoning strength:") { parts.append("Reasoning strength: 8.") }
        parts.append("""
        Use the appropriate recipient for each message:

        - "self": private reasoning and tool planning.
        - "commentary": user-visible intermediate updates while the assistant will continue working, including messages sent to the user before or between tool calls.
        - "user": messages that end the assistant turn, such as a completed response or clarification question that waits for the user's reply; do not use for pre-tool updates or partial responses.

        # Valid recipients: "self", "commentary", "user".
        """)
        var prompt = "<|begin_of_text|><|start|>system<|message|>" + parts.joined(separator: "\n\n") + "<|eot|>"
        var userTurn = true
        for message in turns {
            switch (userTurn, message) {
            case (true, .user(let text)) where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                prompt += "<|start|>user<|message|>" + (try escape(text)) + "<|eot|>"
            case (false, .assistant(let text)):
                prompt += "<|start|>assistant to=user<|message|>" + (try escape(text)) + "<|eot|>"
            default: throw .invalidRequest("messages")
            }
            userTurn.toggle()
            guard prompt.utf8.count <= 8192 else { throw .invalidRequest("context") }
        }
        guard !userTurn else { throw .invalidRequest("messages") }
        prompt += "<|start|>assistant"
        guard prompt.utf8.count + request.maxTokens + 1 <= 8192 else { throw .invalidRequest("context") }
        return prompt
    }

    /// Neutralizes reserved markers exactly as the text template does.
    private static func escape(_ text: String) throws(ServiceFailure) -> String {
        guard text.utf8.count <= 8192, !text.utf8.contains(0) else { throw .invalidRequest("content") }
        return text.replacingOccurrences(of: "<|", with: "< |")
            .replacingOccurrences(of: "<image>", with: "< image>")
            .replacingOccurrences(of: "<video>", with: "< video>")
    }
}
