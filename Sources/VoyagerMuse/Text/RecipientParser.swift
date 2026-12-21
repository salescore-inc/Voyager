import Foundation
import VoyagerActors

/// Decodes arbitrarily fragmented Glimmer messages without forwarding private channels.
struct RecipientParser {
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
    mutating func consume(_ fragment: String) throws(ServiceFailure) -> String {
        pending += fragment
        var output = ""
        while !pending.isEmpty {
            switch phase {
            case .header:
                guard let boundary = pending.range(of: "<|message|>") else {
                    guard pending.utf8.count <= 132 else { throw .interrupted }
                    return output
                }
                switch pending[..<boundary.lowerBound] {
                case " to=self", " to=commentary": phase = .hidden
                case " to=user": phase = .visible
                default:
                    let header = pending[..<boundary.lowerBound]
                    let name = String(header.dropFirst(4))
                    guard header.hasPrefix(" to="), tools.contains(name) else { throw .interrupted }
                    recipient = name
                    phase = .tool
                }
                pending.removeSubrange(..<boundary.upperBound)
            case .hidden, .visible, .tool:
                if pending.hasPrefix("<|") || pending == "<" {
                    let marker = phase == .hidden ? "<|eom|><|start|>assistant" : "<|eot|>"
                    guard pending.hasPrefix(marker) else {
                        guard marker.hasPrefix(pending) else { throw .interrupted }
                        return output
                    }
                    pending.removeFirst(marker.count)
                    phase = phase == .hidden ? .header : .ended
                } else {
                    let boundary = pending.dropFirst().firstIndex(of: "<") ?? pending.endIndex
                    if phase == .visible {
                        output += pending[..<boundary]
                        hasText = true
                    } else if phase == .tool {
                        call += pending[..<boundary]
                        guard call.utf8.count <= 65536 else { throw .interrupted }
                    }
                    pending.removeSubrange(..<boundary)
                }
            case .ended: throw .interrupted
            }
        }
        return output
    }

    /// Requires a final message on normal stop. The native worker may strip the stop token.
    func finish(reason: String) throws(ServiceFailure) -> GenerationEvent {
        if reason == "length" { return .lengthLimit }
        if !recipient.isEmpty {
            let body = call.trimmingCharacters(in: .whitespacesAndNewlines)
            guard reason == "stop", pending.isEmpty,
                  body.hasPrefix("<atem:function_calls>"), body.hasSuffix("</atem:function_calls>"),
                  body.dropFirst("<atem:function_calls>".count).drop(while: { $0.isWhitespace })
                    .hasPrefix("<atem:invoke name=\"\(recipient)\">") else { throw .interrupted }
            return .completed
        }
        guard reason == "stop", hasText, pending.isEmpty, phase == .visible || phase == .ended else {
            throw .interrupted
        }
        return .completed
    }
}
