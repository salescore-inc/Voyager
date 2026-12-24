import ActorSystemCore
import ActorSystemDistributed

public enum Registration: SwiftActorSystemBootstrap {
    public static let bootstrapIdentifier = "voyager:VoyagerActors"
    public static let actorTypeDescriptors = Schema.actorTypeDescriptors
    public static let dependencies: [any SwiftActorSystemBootstrap.Type] = []

    public static func register(in actorSystem: SwiftActorSystem) throws {
        try actorSystem.registerCodec(Bool.self, typeID: ActorTypeID(high: 16069254110702640002, low: 5706500491729596739), codec: .portable())
        try actorSystem.registerCodec(Bool?.self, typeID: ActorTypeID(high: 15243524792472464881, low: 948752878466856892), codec: .portable())
        try actorSystem.registerCodec(ChatMessage.self, typeID: ActorTypeID(high: 9412056588926816635, low: 14320638662073618864), codec: .portable())
        try actorSystem.registerCodec(GenerationEvent.self, typeID: ActorTypeID(high: 13154188845673556468, low: 13431197797034340391), codec: .portable())
        try actorSystem.registerCodec(GenerationRequest.self, typeID: ActorTypeID(high: 12933743830115386629, low: 8623974162447133002), codec: .portable())
        try actorSystem.registerCodec(GenerationResult.self, typeID: ActorTypeID(high: 18277589795349774949, low: 18428668611034355868), codec: .portable())
        try actorSystem.registerCodec(Int.self, typeID: ActorTypeID(high: 17136416053037652511, low: 11586992519881825816), codec: .portable())
        try actorSystem.registerCodec(Int?.self, typeID: ActorTypeID(high: 6170630135201802008, low: 12844695100346250907), codec: .portable())
        try actorSystem.registerCodec(ModelCapabilities.self, typeID: ActorTypeID(high: 5567751354334594917, low: 11094745695141256738), codec: .portable())
        try actorSystem.registerCodec(ModelCapabilities?.self, typeID: ActorTypeID(high: 14411190764761668242, low: 9990581609522207289), codec: .portable())
        try actorSystem.registerCodec(ServiceFailure.self, typeID: ActorTypeID(high: 9971603736104959917, low: 7462605477296752728), codec: .portable())
        try actorSystem.registerCodec(ServiceStatus.self, typeID: ActorTypeID(high: 4626730568470216459, low: 9970703287909627636), codec: .portable())
        try actorSystem.registerCodec(String.self, typeID: ActorTypeID(high: 14594293797946687167, low: 3568203327642865058), codec: .portable())
        try actorSystem.registerCodec([ChatMessage].self, typeID: ActorTypeID(high: 9298980925251603071, low: 7794707069246561578), codec: .portable())
        try actorSystem.registerCodec([Int].self, typeID: ActorTypeID(high: 4600700369463515987, low: 8781246992969537266), codec: .portable())
        try actorSystem.registerCodec([String].self, typeID: ActorTypeID(high: 3813507304012471155, low: 6642447041939455604), codec: .portable())
        let serviceAliases = try ActorTargetAliasTable(
            toolchainFingerprint: "swiftc-6ae2c29fa541e3c1b986a4e240444182",
            aliases: [
                "$s13VoyagerActors7ServiceC12acquireLeaseAA0C6StatusVyYaKFTE": ActorMethodID(10177797416337535193),
                "$s13VoyagerActors7ServiceC5beginyyAA17GenerationRequestVYaKFTE": ActorMethodID(16097010837571320374),
                "$s13VoyagerActors7ServiceC6cancel_3keySbSS_SStYaKFTE": ActorMethodID(18428362564365740985),
                "$s13VoyagerActors7ServiceC4nextyAA15GenerationEventOSSYaKFTE": ActorMethodID(17813161142677351458),
                "$s13VoyagerActors7ServiceC6statusAA0C6StatusVyYaKFTE": ActorMethodID(14792165013436428736),
            ]
        )
        try actorSystem.register(
            DistributedActorTypeRegistration(
                Service.self,
                descriptor: ServiceActorSchema.descriptor,
                aliases: serviceAliases
            ).eraseToAnyRegistration()
        )
    }
}
