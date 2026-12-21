import Foundation
import VoyagerLink

/// Composes a leased server with one local Muse backend.
public enum Server {
    /// Hosts inference for the lifetime of the listener.
    public static func serve(at endpoint: Endpoint, directory: URL, managed: Bool) async throws {
        let backend = LocalBackend(directory: directory, managed: managed)
        try await Host.serve(at: endpoint, managed: managed, registrationLimit: .seconds(10), backend: backend)
    }
}
