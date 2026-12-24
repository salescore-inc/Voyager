import Foundation
import ImageIO
import VoyagerActors

/// The common JPEG envelope and a backend's working resolution.
package struct MessageImage: Sendable {
    package static let byteLimit = 3 << 20
    private static let encodedLimit = ((byteLimit + 2) / 3) * 4
    package static let dimensionLimit = 8192
    package static let pixelLimit = 16_777_216
    private let maximumEdge: Int

    package init(maximumEdge: Int) {
        self.maximumEdge = maximumEdge
    }

    /// Applies attachment rules once, before the request can own a worker slot.
    package func prepare(_ request: GenerationRequest, for capabilities: ModelCapabilities) throws(ServiceFailure) -> GenerationRequest {
        let chat = request.tokens.isEmpty
        let limit = chat ? capabilities.maximumImages : capabilities.maximumTokenInputImages
        guard request.images.count <= limit else { throw .invalidRequest("images") }
        if let index = request.imageMessageIndex {
            guard chat, !request.images.isEmpty, request.messages.indices.contains(index),
                  case .user = request.messages[index] else { throw .invalidRequest("imageMessageIndex") }
        }
        guard !request.images.isEmpty else { return request }
        var inputs = Self.encodedLimit
        var outputs = Self.encodedLimit
        var prepared = [String]()
        for image in request.images {
            inputs -= image.utf8.count
            guard inputs >= 0 else { throw .invalidRequest("image") }
            let result: String
            do {
                result = try autoreleasepool { try normalize(image) }
            } catch { throw .invalidRequest("image") }
            outputs -= result.utf8.count
            guard outputs >= 0 else { throw .invalidRequest("image") }
            prepared.append(result)
        }
        return GenerationRequest(id: request.id, cancellationKey: request.cancellationKey,
            model: request.model, messages: request.messages, maxTokens: request.maxTokens,
            conversationID: request.conversationID, tokens: request.tokens, images: prepared,
            tools: request.tools, recipient: request.recipient, imageMessageIndex: request.imageMessageIndex)
    }

    /// Validates full-resolution scans before ImageIO downsamples and applies all EXIF transforms.
    private func normalize(_ image: String) throws -> String {
        guard let data = Data(base64Encoded: image), data.count <= Self.byteLimit,
              data.starts(with: [0xff, 0xd8]), data.suffix(2) == Data([0xff, 0xd9]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...Self.dimensionLimit).contains(width), (1...Self.dimensionLimit).contains(height),
              width * height <= Self.pixelLimit else { throw ServiceFailure.invalidRequest("image") }
        var scan = JPEGScan(data: data)
        try scan.verify(width: width, height: height)
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let edge = max(width, height)
        guard edge > maximumEdge || orientation != 1 else { return image }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(edge, maximumEdge)
        ]
        let output = NSMutableData()
        guard (1...8).contains(orientation),
              let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              max(pixels.width, pixels.height) <= maximumEdge,
              let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil)
        else { throw ServiceFailure.invalidRequest("image") }
        CGImageDestinationAddImage(destination, pixels, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ServiceFailure.invalidRequest("image") }
        return output.base64EncodedString()
    }
}
