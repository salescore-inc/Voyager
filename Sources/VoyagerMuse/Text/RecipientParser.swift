import Foundation
import VoyagerActors

/// Decodes arbitrarily fragmented Glimmer messages without forwarding private channels.
struct RecipientParser {
    private enum Phase { case header, hidden, visible, ended }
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
                    guard pending.utf8.count <= 64 else { throw .interrupted }
                    return output
                }
                switch pending[..<boundary.lowerBound] {
                case " to=self", " to=commentary": phase = .hidden
                case " to=user": phase = .visible
                default: throw .interrupted
                }
                pending.removeSubrange(..<boundary.upperBound)
            case .hidden, .visible:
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
        guard reason == "stop", hasText, pending.isEmpty, phase == .visible || phase == .ended else {
            throw .interrupted
        }
        return .completed
    }
}
