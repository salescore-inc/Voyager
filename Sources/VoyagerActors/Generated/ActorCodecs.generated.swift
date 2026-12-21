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
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        var _id: String?
        var _cancellationKey: String?
        var _model: String?
        var _messages: [ChatMessage]?
        var _maxTokens: Int?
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
            default: continue
            }
        }
        guard let id = _id else { throw ActorSystemError.decodingFailed }
        guard let cancellationKey = _cancellationKey else { throw ActorSystemError.decodingFailed }
        guard let model = _model else { throw ActorSystemError.decodingFailed }
        guard let messages = _messages else { throw ActorSystemError.decodingFailed }
        guard let maxTokens = _maxTokens else { throw ActorSystemError.decodingFailed }
        return Self(_actorSystemDecoded_id: id, _actorSystemDecoded_cancellationKey: cancellationKey, _actorSystemDecoded_model: model, _actorSystemDecoded_messages: messages, _actorSystemDecoded_maxTokens: maxTokens)
    }
    private init(_actorSystemDecoded_id id: String, _actorSystemDecoded_cancellationKey cancellationKey: String, _actorSystemDecoded_model model: String, _actorSystemDecoded_messages messages: [ChatMessage], _actorSystemDecoded_maxTokens maxTokens: Int) {
        self.id = id
        self.cancellationKey = cancellationKey
        self.model = model
        self.messages = messages
        self.maxTokens = maxTokens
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
        return encoder.finish()
    }
    public static func decodeActorValue(from payload: ActorByteBuffer, options: ActorPortableDecodingOptions) throws -> Self {
        var decoder = try ActorPayloadDecoder(payload, options: options)
        var _generation: String?
        var _readyWorkers: Int?
        var _queuedRequests: Int?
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
            default: continue
            }
        }
        guard let generation = _generation else { throw ActorSystemError.decodingFailed }
        guard let readyWorkers = _readyWorkers else { throw ActorSystemError.decodingFailed }
        guard let queuedRequests = _queuedRequests else { throw ActorSystemError.decodingFailed }
        return Self(_actorSystemDecoded_generation: generation, _actorSystemDecoded_readyWorkers: readyWorkers, _actorSystemDecoded_queuedRequests: queuedRequests)
    }
    private init(_actorSystemDecoded_generation generation: String, _actorSystemDecoded_readyWorkers readyWorkers: Int, _actorSystemDecoded_queuedRequests queuedRequests: Int) {
        self.generation = generation
        self.readyWorkers = readyWorkers
        self.queuedRequests = queuedRequests
    }
}
