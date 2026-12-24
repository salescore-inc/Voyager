import Foundation
import ImageIO
import VoyagerActors

/// A target model and its matching Liquid AI DFlash2 drafter.
public enum Profile: String, Sendable, CaseIterable {
    case text = "lfm3-1.7b"
    case vision = "lfm3-vl-2b"

    /// Checks the transcript before the pool reserves its slot.
    func validate(_ request: GenerationRequest) throws(ServiceFailure) {
        guard request.model == rawValue else { throw .invalidRequest("model") }
        guard (1...1024).contains(request.maxTokens) else { throw .invalidRequest("maxTokens") }
        guard request.tokens.isEmpty, request.tools.isEmpty, request.recipient.isEmpty,
              request.conversationID.utf8.count <= 1024, (1...256).contains(request.messages.count)
        else { throw .invalidRequest("input") }
        guard request.images.count <= (self == .vision ? 1 : 0) else { throw .invalidRequest("images") }
        if let image = request.images.first {
            guard image.utf8.count <= 4 << 20, let data = Data(base64Encoded: image),
                  data.starts(with: [0xff, 0xd8]), data.suffix(2) == Data([0xff, 0xd9]),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(source) as String? == "public.jpeg",
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  (1...8192).contains(width), (1...8192).contains(height), width * height <= 16_777_216
            else { throw .invalidRequest("image") }
        }
        var userTurn = true
        var bytes = 0
        for (index, message) in request.messages.enumerated() {
            let text: String
            switch message {
            case .system(let value) where index == 0: text = value
            case .user(let value) where userTurn: text = value; userTurn = false
            case .assistant(let value) where !userTurn: text = value; userTurn = true
            default: throw .invalidRequest("messages")
            }
            bytes += text.utf8.count
            guard bytes <= 32768 else { throw .invalidRequest("context") }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !text.contains("<|"), !text.contains("<__media_") else { throw .invalidRequest("messages") }
        }
        guard !userTurn else { throw .invalidRequest("messages") }
    }

    /// Maps the validated transcript to the embedded template, with one optional final-turn JPEG.
    static func messages(for request: GenerationRequest) -> [[String: Any]] {
        request.messages.enumerated().map { index, message in
            switch message {
            case .system(let text): return ["role": "system", "content": text]
            case .assistant(let text): return ["role": "assistant", "content": text]
            case .user(let text):
                guard index == request.messages.count - 1, let image = request.images.first else {
                    return ["role": "user", "content": text]
                }
                let parts: [[String: Any]] = [
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + image]],
                    ["type": "text", "text": text]
                ]
                return ["role": "user", "content": parts]
            }
        }
    }
}
