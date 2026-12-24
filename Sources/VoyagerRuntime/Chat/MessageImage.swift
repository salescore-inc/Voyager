import Foundation
import ImageIO
import VoyagerActors

/// Shared envelope for a JPEG attached to the last user message.
package enum MessageImage {
    package static let byteLimit = 3 << 20
    private static let encodedLimit = ((byteLimit + 2) / 3) * 4

    /// Bounds decoded dimensions before either native pipeline accepts the attachment.
    package static func validate(_ images: [String]) throws(ServiceFailure) {
        guard images.count <= 1 else { throw .invalidRequest("images") }
        if let image = images.first {
            guard image.utf8.count <= encodedLimit, let data = Data(base64Encoded: image),
                  data.starts(with: [0xff, 0xd8]), data.suffix(2) == Data([0xff, 0xd9]),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  CGImageSourceGetType(source) as String? == "public.jpeg",
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  (1...8192).contains(width), (1...8192).contains(height), width * height <= 16_777_216
            else { throw .invalidRequest("image") }
        }
    }
}
