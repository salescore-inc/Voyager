import Foundation
import VoyagerActors

/// Decodes arbitrarily fragmented Glimmer messages without forwarding private channels.
struct RecipientParser {
    /// The pinned model's framing vocabulary. Any other `<|` sequence is ordinary text.
    private static let controls = ["start", "message", "channel", "constrain", "end", "eom", "eot"].map { "<|\($0)|>" }
    /// Content-free reasons for rejecting an otherwise routable response.
    enum Rejection: String, Error {
        case oversizedHeader, unknownRecipient, unexpectedControl, trailingData
        case oversizedCall, invalidEnvelope, missingFinal
    }

    private enum Phase { case header, hidden, visible, tool, ended }
    private let tools: Set<String>
    private var recipient = ""
    private(set) var call = ""

    /// Constrains routing to this request's advertised recipients.
    init(tools: [String] = []) { self.tools = Set(tools) }

    private var phase = Phase.header
    private var pending = ""
    private var hasText = false

    /// Emits only unambiguous final-recipient text, retaining partial control markers.
    mutating func consume(_ fragment: String) throws(Rejection) -> String {
        pending += fragment
        var output = ""
        while !pending.isEmpty {
            switch phase {
            case .header:
                guard let boundary = pending.range(of: "<|message|>") else {
                    guard pending.utf8.count <= 132 else { throw .oversizedHeader }
                    return output
                }
                switch pending[..<boundary.lowerBound] {
                case " to=self", " to=commentary": phase = .hidden
                case " to=user": phase = .visible
                default:
                    let header = pending[..<boundary.lowerBound]
                    let name = String(header.dropFirst(4))
                    guard header.hasPrefix(" to="), tools.contains(name) else { throw .unknownRecipient }
                    recipient = name
                    phase = .tool
                }
                pending.removeSubrange(..<boundary.upperBound)
            case .hidden, .visible, .tool:
                if Self.controls.contains(where: { $0 != pending && $0.hasPrefix(pending) }) { return output }
                if Self.controls.contains(where: { pending.hasPrefix($0) }) {
                    let marker = phase == .hidden ? "<|eom|><|start|>assistant" : "<|eot|>"
                    guard pending.hasPrefix(marker) else {
                        guard marker.hasPrefix(pending) else { throw .unexpectedControl }
                        return output
                    }
                    pending.removeFirst(marker.count)
                    phase = phase == .hidden ? .header : .ended
                } else {
                    let boundary = pending.dropFirst().firstIndex(of: "<") ?? pending.endIndex
                    output += try body(pending[..<boundary])
                    pending.removeSubrange(..<boundary)
                }
            case .ended: throw .trailingData
            }
        }
        return output
    }

    /// Routes body text to its channel and returns only the user-visible part.
    private mutating func body(_ text: Substring) throws(Rejection) -> String {
        switch phase {
        case .visible:
            hasText = true
            return String(text)
        case .tool:
            call += text
            guard call.utf8.count <= 65536 else { throw .oversizedCall }
            return ""
        case .header, .hidden, .ended: return ""
        }
    }

    /// Returns the withheld visible text and the terminal event.
    ///
    /// A normal stop requires a final message. The native worker may strip the stop token.
    /// Control markers are atomic tokens, so an unfinished one at the end of the stream is text.
    mutating func finish(reason: String) throws(Rejection) -> (text: String, event: GenerationEvent) {
        var text = ""
        if phase == .visible || phase == .tool, !pending.isEmpty, !Self.controls.contains(where: { pending.hasPrefix($0) }) {
            text = try body(pending[...])
            pending = ""
        }
        return (text, try terminal(reason: reason))
    }

    private func terminal(reason: String) throws(Rejection) -> GenerationEvent {
        if reason == "length" { return .lengthLimit }
        if !recipient.isEmpty {
            let body = call.trimmingCharacters(in: .whitespacesAndNewlines)
            guard reason == "stop", pending.isEmpty,
                  body.hasPrefix("<atem:function_calls>"), body.hasSuffix("</atem:function_calls>"),
                  body.dropFirst("<atem:function_calls>".count).drop(while: { $0.isWhitespace })
                    .hasPrefix("<atem:invoke name=\"\(recipient)\">") else { throw .invalidEnvelope }
            return .completed
        }
        guard reason == "stop", hasText, pending.isEmpty, phase == .visible || phase == .ended else {
            throw .missingFinal
        }
        return .completed
    }
}
