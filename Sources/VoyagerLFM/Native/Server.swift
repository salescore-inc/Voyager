import Foundation
import VoyagerActors
import VoyagerLink
import VoyagerRuntime

/// Hosts a single LFM3 profile under the standard Voyager endpoint lock.
public enum Server {
    /// Serves leased clients until shutdown. The caller supplies a prepared local runtime.
    public static func serve(at endpoint: Endpoint, directory: URL, profile: Profile) async throws {
        let backend = LocalBackend(directory: directory, profile: profile)
        try await Host.serve(at: endpoint, backend: backend)
    }
}
