import ActorSystemCore

extension ChatMessage: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var associated = ActorPayloadEncoder()
        let caseID: UInt32
        switch self {
        case .system(let value0):
            caseID = 1
            try associated.append(message: value0.encodeActorValue(), field: ActorFieldID(1))
        case .user(let value0):
            caseID = 2
            try associated.append(message: value0.encodeActorValue(), field: ActorFieldID(1))
        case .assistant(let value0):
            caseID = 3
            try associated.append(message: value0.encodeActorValue(), field: ActorFieldID(1))
        }
        var encoder = ActorPayloadEncoder()
        try encoder.appendEnumeration(caseID: caseID, associatedValues: associated.finish(), field: ActorFieldID(1))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        guard let field = try decoder.nextField(), field.id == ActorFieldID(1), field.wireType == .enumeration else { throw ActorSystemError.decodingFailed }
        if let _ = try decoder.nextField() { throw ActorSystemError.decodingFailed }
        var decoded = try field.decodeEnumeration()
        let associatedOptions = try options.descending()
        switch decoded.caseID {
        case 1:
            guard let field0 = try decoded.associatedValues.nextField(), field0.id == ActorFieldID(1), field0.wireType == .message else { throw ActorSystemError.decodingFailed }
            let value0 = try String.decodeActorValue(from: field0.payloadBuffer(), options: associatedOptions.descending())
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .system(value0)
        case 2:
            guard let field0 = try decoded.associatedValues.nextField(), field0.id == ActorFieldID(1), field0.wireType == .message else { throw ActorSystemError.decodingFailed }
            let value0 = try String.decodeActorValue(from: field0.payloadBuffer(), options: associatedOptions.descending())
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .user(value0)
        case 3:
            guard let field0 = try decoded.associatedValues.nextField(), field0.id == ActorFieldID(1), field0.wireType == .message else { throw ActorSystemError.decodingFailed }
            let value0 = try String.decodeActorValue(from: field0.payloadBuffer(), options: associatedOptions.descending())
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .assistant(value0)
        default: throw ActorSystemError.decodingFailed
        }
    }
}

extension GenerationEvent: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var associated = ActorPayloadEncoder()
        let caseID: UInt32
        switch self {
        case .text(let value0):
            caseID = 1
            try associated.append(message: value0.encodeActorValue(), field: ActorFieldID(1))
        case .result(let value0):
            caseID = 5
            try associated.append(message: value0.encodeActorValue(), field: ActorFieldID(1))
        case .completed:
            caseID = 2
        case .lengthLimit:
            caseID = 3
        case .cancelled:
            caseID = 4
        }
        var encoder = ActorPayloadEncoder()
        try encoder.appendEnumeration(caseID: caseID, associatedValues: associated.finish(), field: ActorFieldID(1))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        guard let field = try decoder.nextField(), field.id == ActorFieldID(1), field.wireType == .enumeration else { throw ActorSystemError.decodingFailed }
        if let _ = try decoder.nextField() { throw ActorSystemError.decodingFailed }
        var decoded = try field.decodeEnumeration()
        let associatedOptions = try options.descending()
        switch decoded.caseID {
        case 1:
            guard let field0 = try decoded.associatedValues.nextField(), field0.id == ActorFieldID(1), field0.wireType == .message else { throw ActorSystemError.decodingFailed }
            let value0 = try String.decodeActorValue(from: field0.payloadBuffer(), options: associatedOptions.descending())
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .text(value0)
        case 5:
            guard let field0 = try decoded.associatedValues.nextField(), field0.id == ActorFieldID(1), field0.wireType == .message else { throw ActorSystemError.decodingFailed }
            let value0 = try GenerationResult.decodeActorValue(from: field0.payloadBuffer(), options: associatedOptions.descending())
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .result(value0)
        case 2:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .completed
        case 3:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .lengthLimit
        case 4:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .cancelled
        default: throw ActorSystemError.decodingFailed
        }
    }
}

extension GenerationRequest: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var encoder = ActorPayloadEncoder()
        try encoder.append(message: id.encodeActorValue(), field: ActorFieldID(1))
        try encoder.append(message: cancellationKey.encodeActorValue(), field: ActorFieldID(2))
        try encoder.append(message: model.encodeActorValue(), field: ActorFieldID(3))
        try encoder.append(message: messages.encodeActorValue(), field: ActorFieldID(4))
        try encoder.append(message: maxTokens.encodeActorValue(), field: ActorFieldID(5))
        try encoder.append(message: conversationID.encodeActorValue(), field: ActorFieldID(6))
        try encoder.append(message: tokens.encodeActorValue(), field: ActorFieldID(7))
        try encoder.append(message: images.encodeActorValue(), field: ActorFieldID(8))
        try encoder.append(message: tools.encodeActorValue(), field: ActorFieldID(9))
        try encoder.append(message: recipient.encodeActorValue(), field: ActorFieldID(10))
        try encoder.append(message: imageMessageIndex.encodeActorValue(), field: ActorFieldID(11))
        try encoder.append(message: isPrefill.encodeActorValue(), field: ActorFieldID(12))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        var _id: String?
        var _cancellationKey: String?
        var _model: String?
        var _messages: [ChatMessage]?
        var _maxTokens: Int?
        var _conversationID: String?
        var _tokens: [Int]?
        var _images: [String]?
        var _tools: [String]?
        var _recipient: String?
        var _imageMessageIndex: Int??
        var _isPrefill: Bool??
        while let field = try decoder.nextField() {
            switch field.id {
            case ActorFieldID(1):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _id = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(2):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _cancellationKey = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(3):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _model = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(4):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _messages = try [ChatMessage].decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(5):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maxTokens = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(6):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _conversationID = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(7):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _tokens = try [Int].decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(8):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _images = try [String].decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(9):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _tools = try [String].decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(10):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _recipient = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(11):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _imageMessageIndex = try Int?.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(12):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _isPrefill = try Bool?.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            default: continue
            }
        }
        guard let id = _id else { throw ActorSystemError.decodingFailed }
        guard let cancellationKey = _cancellationKey else { throw ActorSystemError.decodingFailed }
        guard let model = _model else { throw ActorSystemError.decodingFailed }
        guard let messages = _messages else { throw ActorSystemError.decodingFailed }
        guard let maxTokens = _maxTokens else { throw ActorSystemError.decodingFailed }
        guard let conversationID = _conversationID else { throw ActorSystemError.decodingFailed }
        guard let tokens = _tokens else { throw ActorSystemError.decodingFailed }
        guard let images = _images else { throw ActorSystemError.decodingFailed }
        guard let tools = _tools else { throw ActorSystemError.decodingFailed }
        guard let recipient = _recipient else { throw ActorSystemError.decodingFailed }
        let imageMessageIndex: Int? = _imageMessageIndex ?? nil
        let isPrefill: Bool? = _isPrefill ?? nil
        return Self(_actorSystemDecoded_id: id, _actorSystemDecoded_cancellationKey: cancellationKey, _actorSystemDecoded_model: model, _actorSystemDecoded_messages: messages, _actorSystemDecoded_maxTokens: maxTokens, _actorSystemDecoded_conversationID: conversationID, _actorSystemDecoded_tokens: tokens, _actorSystemDecoded_images: images, _actorSystemDecoded_tools: tools, _actorSystemDecoded_recipient: recipient, _actorSystemDecoded_imageMessageIndex: imageMessageIndex, _actorSystemDecoded_isPrefill: isPrefill)
    }
    private init(_actorSystemDecoded_id id: String, _actorSystemDecoded_cancellationKey cancellationKey: String, _actorSystemDecoded_model model: String, _actorSystemDecoded_messages messages: [ChatMessage], _actorSystemDecoded_maxTokens maxTokens: Int, _actorSystemDecoded_conversationID conversationID: String, _actorSystemDecoded_tokens tokens: [Int], _actorSystemDecoded_images images: [String], _actorSystemDecoded_tools tools: [String], _actorSystemDecoded_recipient recipient: String, _actorSystemDecoded_imageMessageIndex imageMessageIndex: Int?, _actorSystemDecoded_isPrefill isPrefill: Bool?) {
        self.id = id
        self.cancellationKey = cancellationKey
        self.model = model
        self.messages = messages
        self.maxTokens = maxTokens
        self.conversationID = conversationID
        self.tokens = tokens
        self.images = images
        self.tools = tools
        self.recipient = recipient
        self.imageMessageIndex = imageMessageIndex
        self.isPrefill = isPrefill
    }
}

extension GenerationResult: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var encoder = ActorPayloadEncoder()
        try encoder.append(message: call.encodeActorValue(), field: ActorFieldID(1))
        try encoder.append(message: prompt.encodeActorValue(), field: ActorFieldID(2))
        try encoder.append(message: cached.encodeActorValue(), field: ActorFieldID(3))
        try encoder.append(message: generated.encodeActorValue(), field: ActorFieldID(4))
        try encoder.append(message: prefillMilliseconds.encodeActorValue(), field: ActorFieldID(5))
        try encoder.append(message: decodeMilliseconds.encodeActorValue(), field: ActorFieldID(6))
        try encoder.append(message: truncated.encodeActorValue(), field: ActorFieldID(7))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        var _call: String?
        var _prompt: Int?
        var _cached: Int?
        var _generated: Int?
        var _prefillMilliseconds: Int?
        var _decodeMilliseconds: Int?
        var _truncated: Bool?
        while let field = try decoder.nextField() {
            switch field.id {
            case ActorFieldID(1):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _call = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(2):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _prompt = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(3):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _cached = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(4):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _generated = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(5):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _prefillMilliseconds = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(6):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _decodeMilliseconds = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(7):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _truncated = try Bool.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            default: continue
            }
        }
        guard let call = _call else { throw ActorSystemError.decodingFailed }
        guard let prompt = _prompt else { throw ActorSystemError.decodingFailed }
        guard let cached = _cached else { throw ActorSystemError.decodingFailed }
        guard let generated = _generated else { throw ActorSystemError.decodingFailed }
        guard let prefillMilliseconds = _prefillMilliseconds else { throw ActorSystemError.decodingFailed }
        guard let decodeMilliseconds = _decodeMilliseconds else { throw ActorSystemError.decodingFailed }
        guard let truncated = _truncated else { throw ActorSystemError.decodingFailed }
        return Self(_actorSystemDecoded_call: call, _actorSystemDecoded_prompt: prompt, _actorSystemDecoded_cached: cached, _actorSystemDecoded_generated: generated, _actorSystemDecoded_prefillMilliseconds: prefillMilliseconds, _actorSystemDecoded_decodeMilliseconds: decodeMilliseconds, _actorSystemDecoded_truncated: truncated)
    }
    private init(_actorSystemDecoded_call call: String, _actorSystemDecoded_prompt prompt: Int, _actorSystemDecoded_cached cached: Int, _actorSystemDecoded_generated generated: Int, _actorSystemDecoded_prefillMilliseconds prefillMilliseconds: Int, _actorSystemDecoded_decodeMilliseconds decodeMilliseconds: Int, _actorSystemDecoded_truncated truncated: Bool) {
        self.call = call
        self.prompt = prompt
        self.cached = cached
        self.generated = generated
        self.prefillMilliseconds = prefillMilliseconds
        self.decodeMilliseconds = decodeMilliseconds
        self.truncated = truncated
    }
}

extension ModelCapabilities: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var encoder = ActorPayloadEncoder()
        try encoder.append(message: model.encodeActorValue(), field: ActorFieldID(1))
        try encoder.append(message: contextTokens.encodeActorValue(), field: ActorFieldID(2))
        try encoder.append(message: maximumOutputTokens.encodeActorValue(), field: ActorFieldID(3))
        try encoder.append(message: maximumImages.encodeActorValue(), field: ActorFieldID(4))
        try encoder.append(message: maximumImageBytes.encodeActorValue(), field: ActorFieldID(5))
        try encoder.append(message: maximumImagePixels.encodeActorValue(), field: ActorFieldID(6))
        try encoder.append(message: maximumImageDimension.encodeActorValue(), field: ActorFieldID(7))
        try encoder.append(message: supportsImagePlacement.encodeActorValue(), field: ActorFieldID(8))
        try encoder.append(message: maximumTokenInputImages.encodeActorValue(), field: ActorFieldID(9))
        try encoder.append(message: supportsTokenTools.encodeActorValue(), field: ActorFieldID(10))
        try encoder.append(message: supportsPrefill.encodeActorValue(), field: ActorFieldID(11))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        var _model: String?
        var _contextTokens: Int?
        var _maximumOutputTokens: Int?
        var _maximumImages: Int?
        var _maximumImageBytes: Int?
        var _maximumImagePixels: Int?
        var _maximumImageDimension: Int?
        var _supportsImagePlacement: Bool?
        var _maximumTokenInputImages: Int?
        var _supportsTokenTools: Bool?
        var _supportsPrefill: Bool??
        while let field = try decoder.nextField() {
            switch field.id {
            case ActorFieldID(1):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _model = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(2):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _contextTokens = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(3):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maximumOutputTokens = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(4):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maximumImages = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(5):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maximumImageBytes = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(6):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maximumImagePixels = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(7):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maximumImageDimension = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(8):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _supportsImagePlacement = try Bool.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(9):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _maximumTokenInputImages = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(10):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _supportsTokenTools = try Bool.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(11):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _supportsPrefill = try Bool?.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            default: continue
            }
        }
        guard let model = _model else { throw ActorSystemError.decodingFailed }
        guard let contextTokens = _contextTokens else { throw ActorSystemError.decodingFailed }
        guard let maximumOutputTokens = _maximumOutputTokens else { throw ActorSystemError.decodingFailed }
        guard let maximumImages = _maximumImages else { throw ActorSystemError.decodingFailed }
        guard let maximumImageBytes = _maximumImageBytes else { throw ActorSystemError.decodingFailed }
        guard let maximumImagePixels = _maximumImagePixels else { throw ActorSystemError.decodingFailed }
        guard let maximumImageDimension = _maximumImageDimension else { throw ActorSystemError.decodingFailed }
        guard let supportsImagePlacement = _supportsImagePlacement else { throw ActorSystemError.decodingFailed }
        guard let maximumTokenInputImages = _maximumTokenInputImages else { throw ActorSystemError.decodingFailed }
        guard let supportsTokenTools = _supportsTokenTools else { throw ActorSystemError.decodingFailed }
        let supportsPrefill: Bool? = _supportsPrefill ?? nil
        return Self(_actorSystemDecoded_model: model, _actorSystemDecoded_contextTokens: contextTokens, _actorSystemDecoded_maximumOutputTokens: maximumOutputTokens, _actorSystemDecoded_maximumImages: maximumImages, _actorSystemDecoded_maximumImageBytes: maximumImageBytes, _actorSystemDecoded_maximumImagePixels: maximumImagePixels, _actorSystemDecoded_maximumImageDimension: maximumImageDimension, _actorSystemDecoded_supportsImagePlacement: supportsImagePlacement, _actorSystemDecoded_maximumTokenInputImages: maximumTokenInputImages, _actorSystemDecoded_supportsTokenTools: supportsTokenTools, _actorSystemDecoded_supportsPrefill: supportsPrefill)
    }
    private init(_actorSystemDecoded_model model: String, _actorSystemDecoded_contextTokens contextTokens: Int, _actorSystemDecoded_maximumOutputTokens maximumOutputTokens: Int, _actorSystemDecoded_maximumImages maximumImages: Int, _actorSystemDecoded_maximumImageBytes maximumImageBytes: Int, _actorSystemDecoded_maximumImagePixels maximumImagePixels: Int, _actorSystemDecoded_maximumImageDimension maximumImageDimension: Int, _actorSystemDecoded_supportsImagePlacement supportsImagePlacement: Bool, _actorSystemDecoded_maximumTokenInputImages maximumTokenInputImages: Int, _actorSystemDecoded_supportsTokenTools supportsTokenTools: Bool, _actorSystemDecoded_supportsPrefill supportsPrefill: Bool?) {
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
        self.supportsPrefill = supportsPrefill
    }
}

extension ServiceFailure: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var associated = ActorPayloadEncoder()
        let caseID: UInt32
        switch self {
        case .invalidRequest(let value0):
            caseID = 1
            try associated.append(message: value0.encodeActorValue(), field: ActorFieldID(1))
        case .unavailable:
            caseID = 2
        case .unauthorized:
            caseID = 3
        case .notFound:
            caseID = 4
        case .conflict:
            caseID = 5
        case .overloaded:
            caseID = 6
        case .interrupted:
            caseID = 7
        }
        var encoder = ActorPayloadEncoder()
        try encoder.appendEnumeration(caseID: caseID, associatedValues: associated.finish(), field: ActorFieldID(1))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        guard let field = try decoder.nextField(), field.id == ActorFieldID(1), field.wireType == .enumeration else { throw ActorSystemError.decodingFailed }
        if let _ = try decoder.nextField() { throw ActorSystemError.decodingFailed }
        var decoded = try field.decodeEnumeration()
        let associatedOptions = try options.descending()
        switch decoded.caseID {
        case 1:
            guard let field0 = try decoded.associatedValues.nextField(), field0.id == ActorFieldID(1), field0.wireType == .message else { throw ActorSystemError.decodingFailed }
            let value0 = try String.decodeActorValue(from: field0.payloadBuffer(), options: associatedOptions.descending())
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .invalidRequest(value0)
        case 2:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .unavailable
        case 3:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .unauthorized
        case 4:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .notFound
        case 5:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .conflict
        case 6:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .overloaded
        case 7:
            if let _ = try decoded.associatedValues.nextField() { throw ActorSystemError.decodingFailed }
            return .interrupted
        default: throw ActorSystemError.decodingFailed
        }
    }
}

extension ServiceStatus: ActorPortableValue {
    public func encodeActorValue() throws -> ActorByteBuffer {
        var encoder = ActorPayloadEncoder()
        try encoder.append(message: generation.encodeActorValue(), field: ActorFieldID(1))
        try encoder.append(message: readyWorkers.encodeActorValue(), field: ActorFieldID(2))
        try encoder.append(message: queuedRequests.encodeActorValue(), field: ActorFieldID(3))
        try encoder.append(message: capabilities.encodeActorValue(), field: ActorFieldID(4))
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        var _generation: String?
        var _readyWorkers: Int?
        var _queuedRequests: Int?
        var _capabilities: ModelCapabilities??
        while let field = try decoder.nextField() {
            switch field.id {
            case ActorFieldID(1):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _generation = try String.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(2):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _readyWorkers = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(3):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _queuedRequests = try Int.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            case ActorFieldID(4):
                guard field.wireType == .message else { throw ActorSystemError.decodingFailed }
                _capabilities = try ModelCapabilities?.decodeActorValue(from: field.payloadBuffer(), options: options.descending())
            default: continue
            }
        }
        guard let generation = _generation else { throw ActorSystemError.decodingFailed }
        guard let readyWorkers = _readyWorkers else { throw ActorSystemError.decodingFailed }
        guard let queuedRequests = _queuedRequests else { throw ActorSystemError.decodingFailed }
        let capabilities: ModelCapabilities? = _capabilities ?? nil
        return Self(_actorSystemDecoded_generation: generation, _actorSystemDecoded_readyWorkers: readyWorkers, _actorSystemDecoded_queuedRequests: queuedRequests, _actorSystemDecoded_capabilities: capabilities)
    }
    private init(_actorSystemDecoded_generation generation: String, _actorSystemDecoded_readyWorkers readyWorkers: Int, _actorSystemDecoded_queuedRequests queuedRequests: Int, _actorSystemDecoded_capabilities capabilities: ModelCapabilities?) {
        self.generation = generation
        self.readyWorkers = readyWorkers
        self.queuedRequests = queuedRequests
        self.capabilities = capabilities
    }
}
