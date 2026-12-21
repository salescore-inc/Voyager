import ActorSystemCore

enum ServiceActorSchema {
    static let typeID = ActorTypeID(high: 10146484884067951705, low: 14210545836246557794)
    static let fingerprint = ActorSchemaFingerprint(high: 11886344157642723319, low: 14127353603372556914)
    static let acquireLease_10177797416337535193MethodID = ActorMethodID(10177797416337535193)
    static let begin_16097010837571320374MethodID = ActorMethodID(16097010837571320374)
    static let cancel_18428362564365740985MethodID = ActorMethodID(18428362564365740985)
    static let next_17813161142677351458MethodID = ActorMethodID(17813161142677351458)
    static let status_14792165013436428736MethodID = ActorMethodID(14792165013436428736)
    static let descriptor = ActorTypeDescriptor(
        id: typeID,
        schemaFingerprint: fingerprint,
        methods: [
            ActorMethodDescriptor(id: ActorMethodID(10177797416337535193), parameterTypeIDs: [], resultTypeID: ActorTypeID(high: 4626730568470216459, low: 9970703287909627636), errorTypeID: ActorTypeID(high: 9971603736104959917, low: 7462605477296752728)),
            ActorMethodDescriptor(id: ActorMethodID(16097010837571320374), parameterTypeIDs: [ActorTypeID(high: 12933743830115386629, low: 8623974162447133002)], resultTypeID: nil, errorTypeID: ActorTypeID(high: 9971603736104959917, low: 7462605477296752728)),
            ActorMethodDescriptor(id: ActorMethodID(18428362564365740985), parameterTypeIDs: [ActorTypeID(high: 14594293797946687167, low: 3568203327642865058), ActorTypeID(high: 14594293797946687167, low: 3568203327642865058)], resultTypeID: ActorTypeID(high: 16069254110702640002, low: 5706500491729596739), errorTypeID: ActorTypeID(high: 9971603736104959917, low: 7462605477296752728)),
            ActorMethodDescriptor(id: ActorMethodID(17813161142677351458), parameterTypeIDs: [ActorTypeID(high: 14594293797946687167, low: 3568203327642865058)], resultTypeID: ActorTypeID(high: 13154188845673556468, low: 13431197797034340391), errorTypeID: ActorTypeID(high: 9971603736104959917, low: 7462605477296752728)),
            ActorMethodDescriptor(id: ActorMethodID(14792165013436428736), parameterTypeIDs: [], resultTypeID: ActorTypeID(high: 4626730568470216459, low: 9970703287909627636), errorTypeID: ActorTypeID(high: 9971603736104959917, low: 7462605477296752728)),
        ]
    )
}

extension Service: ActorSystemReference {
    public nonisolated static var actorTypeID: ActorTypeID { ServiceActorSchema.typeID }
    public nonisolated static var actorSchemaFingerprint: ActorSchemaFingerprint { ServiceActorSchema.fingerprint }
    public nonisolated static var actorTypeDescriptor: ActorTypeDescriptor { ServiceActorSchema.descriptor }
}

public enum Schema: ActorSchemaModule {
    public static let actorTypeDescriptors: [ActorTypeDescriptor] = [
        ServiceActorSchema.descriptor,
    ]
}
