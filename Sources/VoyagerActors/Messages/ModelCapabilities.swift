/// Limits of the configured backend, independent of current worker availability.
public struct ModelCapabilities: Codable, Sendable, Equatable {
    public let model: String
    public let contextTokens: Int
    public let maximumOutputTokens: Int
    public let maximumImages: Int
    public let maximumImageBytes: Int
    public let maximumImagePixels: Int
    public let maximumImageDimension: Int
    public let supportsImagePlacement: Bool
    public let maximumTokenInputImages: Int
    public let supportsTokenTools: Bool

    /// Creates a description of chat input and optional advanced token input.
    public init(model: String, contextTokens: Int, maximumOutputTokens: Int, maximumImages: Int,
                maximumImageBytes: Int, maximumImagePixels: Int, maximumImageDimension: Int,
                supportsImagePlacement: Bool, maximumTokenInputImages: Int, supportsTokenTools: Bool) {
        self.model = model
        self.contextTokens = contextTokens
        self.maximumOutputTokens = maximumOutputTokens
        self.maximumImages = maximumImages
        self.maximumImageBytes = maximumImageBytes
        self.maximumImagePixels = maximumImagePixels
        self.maximumImageDimension = maximumImageDimension
        self.supportsImagePlacement = supportsImagePlacement
        self.maximumTokenInputImages = maximumTokenInputImages
        self.supportsTokenTools = supportsTokenTools
    }
}
