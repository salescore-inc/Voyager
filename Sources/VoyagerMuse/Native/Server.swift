import Foundation
import VoyagerLink

/// Composes a leased server with one local Muse backend.
public enum Server {
    /// Hosts inference for the lifetime of the listener.
    public static func serve(at endpoint: Endpoint, directory: URL, managed: Bool) async throws {
        try await serve(at: endpoint, directory: directory, managed: managed, trust: .distribution)
    }

    /// Hosts an explicitly authenticated worker at a caller-selected location.
    public static func serve(at endpoint: Endpoint, directory: URL, managed: Bool, trust: WorkerTrust) async throws {
        let backend = LocalBackend(directory: directory, managed: managed, trust: trust)
        try await Host.serve(at: endpoint, managed: managed, registrationLimit: .seconds(10), backend: backend)
    }
}
