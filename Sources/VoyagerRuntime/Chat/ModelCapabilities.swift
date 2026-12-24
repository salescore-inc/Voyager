import VoyagerActors

extension ModelCapabilities {
    /// Combines native limits with the shared chat envelope for a vision backend.
    package init(model: String, contextTokens: Int, maximumOutputTokens: Int,
                 maximumTokenInputImages: Int = 0, supportsTokenTools: Bool = false, supportsPrefill: Bool = false) {
        self.init(model: model, contextTokens: contextTokens, maximumOutputTokens: maximumOutputTokens,
                  maximumImages: 1, maximumImageBytes: MessageImage.byteLimit,
                  maximumImagePixels: MessageImage.pixelLimit, maximumImageDimension: MessageImage.dimensionLimit,
                  supportsImagePlacement: true, maximumTokenInputImages: maximumTokenInputImages,
                  supportsTokenTools: supportsTokenTools, supportsPrefill: supportsPrefill)
    }
}
