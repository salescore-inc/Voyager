import Foundation
import VoyagerActors
import VoyagerLink
import VoyagerMuse

/// Sends a single bounded UTF-8 prompt and streams only final-recipient deltas.
enum Chat {
    static func run(at endpoint: Endpoint) async throws {
        var bytes = Data()
        while let data = try FileHandle.standardInput.read(upToCount: 8193 - bytes.count), !data.isEmpty {
            bytes.append(data)
            guard bytes.count <= 8192 else { throw ServiceFailure.invalidRequest("context") }
        }
        guard let prompt = String(data: bytes, encoding: .utf8) else { throw ServiceFailure.invalidRequest("UTF-8") }
        let request = GenerationRequest(id: UUID().uuidString, cancellationKey: UUID().uuidString,
                                        model: Prompt.model, messages: [.user(prompt)], maxTokens: 1024)
        let path = try endpoint.runningSocket()
        try await Connection.withService(at: path) { service in
            _ = try await service.acquireLease()
            try await service.begin(request)
            while true {
                switch try await service.next(request.id) {
                case .text(let text): try FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
                case .completed, .result:
                    try FileHandle.standardOutput.write(contentsOf: Data([10]))
                    return
                case .lengthLimit: throw ChatFailure.lengthLimit
                case .cancelled: throw ChatFailure.cancelled
                }
            }
        }
    }

    private enum ChatFailure: Error { case lengthLimit, cancelled }
}
