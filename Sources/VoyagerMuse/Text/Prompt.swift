import Foundation
import VoyagerActors
import VoyagerRuntime

/// The pinned Glimmer 1.5 transcript and native segment bindings.
package enum Prompt {
    package static let model = "muse-glimmer-1.5-30b"
    /// Native session limits and the distinct, preformatted input path.
    package static let capabilities = ModelCapabilities(model: model, contextTokens: 16384,
        maximumOutputTokens: 1024, maximumTokenInputImages: 8, supportsTokenTools: true, supportsPrefill: true)
    private static let media = MessageImage(maximumEdge: 1024)

    /// Applies a conservative one-token-per-UTF-8-byte upper bound before admission.
    package static func prepare(_ request: GenerationRequest) throws(ServiceFailure) -> GenerationRequest {
        guard request.conversationID.utf8.count <= 1024 else { throw .invalidRequest("scope") }
        let prefix = request.isPrefill == true
        if prefix {
            guard request.conversationID.isEmpty, request.maxTokens == 1, !request.tokens.isEmpty,
                  request.images.isEmpty, request.recipient.isEmpty, request.tools.isEmpty else {
                throw .invalidRequest("prefill")
            }
        }
        if request.tokens.isEmpty {
            guard request.tools.isEmpty, request.recipient.isEmpty else { throw .invalidRequest("input") }
            _ = try transcript(request, date: currentDate())
            return try media.prepare(request, for: capabilities)
        }
        guard request.model == model, request.messages.isEmpty, prefix || !request.conversationID.isEmpty,
              request.tokens.count <= 8192, request.tokens.allSatisfy({ (0..<201088).contains($0) }),
              (1...8192).contains(request.maxTokens), request.tools.count <= 256,
              request.tools.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 128 && !["user", "self", "commentary"].contains($0) }),
              ["", "user"].contains(request.recipient) || request.tools.contains(request.recipient)
        else { throw .invalidRequest("input") }
        let prepared = try media.prepare(request, for: capabilities)
        _ = try segments(prepared)
        return prepared
    }

    /// Binds an image to its user turn or replaces pretokenized placeholder spans.
    static func segments(_ request: GenerationRequest) throws(ServiceFailure) -> [[String: Any]] {
        if request.tokens.isEmpty {
            guard request.images.count == 1, let image = request.images.first else { throw .invalidRequest("images") }
            let parts = try transcript(request, date: currentDate())
            return [["text": parts.prefix], imageSegment(image), ["text": parts.suffix]]
        }
        var remaining = request.tokens[...]
        var segments = [[String: Any]]()
        for image in request.images {
            guard let start = remaining.firstIndex(of: 200080),
                  let end = remaining[start...].firstIndex(of: 200081),
                  end > start + 1, remaining[(start+1)..<end].allSatisfy({ $0 == 200092 })
            else { throw .invalidRequest("image") }
            if start != remaining.startIndex { segments.append(["ids": Array(remaining[..<start])]) }
            segments.append(imageSegment(image))
            remaining = remaining[(end+1)...]
        }
        guard !remaining.contains(200080), !remaining.contains(200092), !remaining.contains(200081)
        else { throw .invalidRequest("image") }
        if !remaining.isEmpty { segments.append(["ids": Array(remaining)]) }
        return segments
    }

    private static func imageSegment(_ data: String) -> [String: Any] {
        ["image": ["encoding": "base64", "mime_type": "image/jpeg", "data": data]]
    }

    /// Renders text alone. Images always require ordered native segments.
    static func render(_ request: GenerationRequest, date: String = currentDate())
        throws(ServiceFailure) -> String {
        guard request.images.isEmpty else { throw .invalidRequest("images") }
        return try transcript(request, date: date).suffix
    }

    /// A direct user header in the image transcript is also consumed by the reply parser.
    static func recipient(for request: GenerationRequest) -> String {
        request.tokens.isEmpty && !request.images.isEmpty ? "user" : request.recipient
    }

    /// Splits at a structural turn boundary so user content can never position an attachment.
    private static func transcript(_ request: GenerationRequest, date: String)
        throws(ServiceFailure) -> (prefix: String, suffix: String) {
        guard request.model == model else { throw .invalidRequest("model") }
        guard (1...capabilities.maximumOutputTokens).contains(request.maxTokens) else { throw .invalidRequest("maxTokens") }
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
        var prefix = ""
        for index in turns.indices {
            let message = turns[index]
            switch (userTurn, message) {
            case (true, .user(let text)) where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                prompt += "<|start|>user<|message|>"
                if index == (request.imageMessageIndex ?? turns.endIndex - 1), !request.images.isEmpty {
                    prefix = prompt
                    prompt = ""
                }
                let content = try escape(text)
                prompt += content + "<|eot|>"
            case (false, .assistant(let text)):
                prompt += "<|start|>assistant to=user<|message|>" + (try escape(text)) + "<|eot|>"
            default: throw .invalidRequest("messages")
            }
            userTurn.toggle()
            guard prompt.utf8.count <= 8192 else { throw .invalidRequest("context") }
        }
        guard !userTurn else { throw .invalidRequest("messages") }
        prompt += "<|start|>assistant"
        if !request.images.isEmpty { prompt += " to=user<|message|>" }
        guard prefix.utf8.count + prompt.utf8.count + request.maxTokens + 1 <= 8192 else { throw .invalidRequest("context") }
        return (prefix, prompt)
    }

    /// Returns the calendar date in the given time zone, as the official template does.
    static func currentDate(_ now: Date = .now, in timeZone: TimeZone = .current) -> String {
        now.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }

    /// Neutralizes reserved markers exactly as the text template does.
    private static func escape(_ text: String) throws(ServiceFailure) -> String {
        guard text.utf8.count <= 8192, !text.utf8.contains(0) else { throw .invalidRequest("content") }
        return text.replacingOccurrences(of: "<|", with: "< |")
            .replacingOccurrences(of: "<image>", with: "< image>")
            .replacingOccurrences(of: "<video>", with: "< video>")
    }
}
