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

    /// Absent on peers predating explicit private prefix preparation.
    public let supportsPrefill: Bool?

    /// Creates a description of chat input and optional advanced token input.
    public init(model: String, contextTokens: Int, maximumOutputTokens: Int, maximumImages: Int,
                maximumImageBytes: Int, maximumImagePixels: Int, maximumImageDimension: Int,
                supportsImagePlacement: Bool, maximumTokenInputImages: Int, supportsTokenTools: Bool) {
        self.init(model: model, contextTokens: contextTokens, maximumOutputTokens: maximumOutputTokens,
                  maximumImages: maximumImages, maximumImageBytes: maximumImageBytes,
                  maximumImagePixels: maximumImagePixels, maximumImageDimension: maximumImageDimension,
                  supportsImagePlacement: supportsImagePlacement, maximumTokenInputImages: maximumTokenInputImages,
                  supportsTokenTools: supportsTokenTools, supportsPrefill: nil)
    }

    /// Describes a backend with explicit prefix support negotiation.
    public init(model: String, contextTokens: Int, maximumOutputTokens: Int, maximumImages: Int,
                maximumImageBytes: Int, maximumImagePixels: Int, maximumImageDimension: Int,
                supportsImagePlacement: Bool, maximumTokenInputImages: Int, supportsTokenTools: Bool,
                supportsPrefill: Bool?) {
        self.supportsPrefill = supportsPrefill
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
