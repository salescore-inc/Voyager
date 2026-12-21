import Darwin
import Foundation
import VoyagerLink

/// The command line interface for hosting and inspecting a service.
@main
enum Command {
    /// Runs the selected operation and reports failures through the process exit status.
    static func main() async {
        do {
            let endpoint = try Endpoint.makeForCurrentUser()
            switch Array(CommandLine.arguments.dropFirst()) {
            case ["serve"], ["serve", "--managed"]:
                _ = umask(0o177)
                try await Host.serve(at: endpoint, managed: CommandLine.arguments.last == "--managed")
            #if SWIFT_PACKAGE
            case let args where args.count == 3 && args.prefix(2) == ["serve", "--muse"]:
                _ = umask(0o177)
                let backend = LocalBackend(directory: URL(fileURLWithPath: args[2], isDirectory: true))
                try await Host.serve(at: endpoint, backend: backend)
            case ["chat"]:
                try await Chat.run(at: endpoint)
            #endif
            case ["status"]:
                let status = try await ManagedClient.status(at: endpoint)
                print("generation=\(status.generation) readyWorkers=\(status.readyWorkers) queuedRequests=\(status.queuedRequests)")
            default:
                #if SWIFT_PACKAGE
                FileHandle.standardError.write(Data("Usage: voyager serve [--managed | --muse NATIVE_DIR] | status | chat < prompt.txt\n".utf8))
                #else
                FileHandle.standardError.write(Data("Usage: voyager serve [--managed] | status\n".utf8))
                #endif
                exit(EX_USAGE)
            }
        } catch Endpoint.Failure.occupied {
            exit(EX_TEMPFAIL)
        } catch {
            FileHandle.standardError.write(Data("Voyager: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }
}
