import Foundation
import VoyagerActors
import VoyagerLink
import VoyagerRuntime

/// Hosts a single LFM3 profile under the standard Voyager endpoint lock.
public enum Server {
    /// Serves leased clients until shutdown. The caller supplies a prepared local runtime.
    public static func serve(at endpoint: Endpoint, directory: URL, profile: Profile) async throws {
        try await serve(at: endpoint, directory: directory, profile: profile, managed: false)
    }

    /// Waits for host-installed weights and follows client leases when managed.
    public static func serve(at endpoint: Endpoint, directory: URL, profile: Profile, managed: Bool) async throws {
        let backend = LocalBackend(directory: directory, profile: profile, managed: managed)
        try await Host.serve(at: endpoint, managed: managed, registrationLimit: .seconds(10), backend: backend)
    }
}
