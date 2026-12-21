import Darwin
import Foundation
import VoyagerLink

@main
enum VoyagerEntry {
    static func main() async {
        do {
            let endpoint = try VoyagerEndpoint.currentUser()
            switch Array(CommandLine.arguments.dropFirst()) {
            case ["serve"], ["serve", "--managed"]:
                _ = umask(0o177)
                try await VoyagerHost.serve(endpoint, managed: CommandLine.arguments.last == "--managed")
            case ["status"]:
                let socket = try endpoint.runningSocket()
                let status = try await VoyagerConnection.withService(at: socket) { service in
                    try await service.status()
                }
                print("generation=\(status.generation) readyWorkers=\(status.readyWorkers) queuedRequests=\(status.queuedRequests)")
            default:
                FileHandle.standardError.write(Data("Usage: voyager serve [--managed] | status\n".utf8))
                exit(EX_USAGE)
            }
        } catch VoyagerEndpoint.Failure.occupied {
            exit(EX_TEMPFAIL)
        } catch {
            FileHandle.standardError.write(Data("Voyager: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }
}
