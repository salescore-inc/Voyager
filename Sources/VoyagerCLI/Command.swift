import Darwin
import Foundation
import VoyagerLink
import VoyagerLFM
import VoyagerMuse

/// The command line interface for hosting and inspecting a service.
@main
enum Command {
    /// The same selectors apply to server startup and generation.
    private static let profiles: [String: Profile] = ["--lfm3": .text, "--lfm3-vl": .vision]

    /// Runs the selected operation and reports failures through the process exit status.
    static func main() async {
        do {
            let endpoint = try Endpoint.makeForCurrentUser()
            switch Array(CommandLine.arguments.dropFirst()) {
            case ["serve"], ["serve", "--managed"]:
                _ = umask(0o177)
                try await Host.serve(at: endpoint, managed: CommandLine.arguments.last == "--managed")
            case let args where args.count == 3 && args.prefix(2) == ["serve", "--muse"]:
                _ = umask(0o177)
                try await VoyagerMuse.Server.serve(at: endpoint, directory: URL(fileURLWithPath: args[2], isDirectory: true), managed: false)
            case let args where args.count == 3 && args[0] == "serve" && profiles[args[1]] != nil:
                guard let profile = profiles[args[1]] else { exit(EX_USAGE) }
                _ = umask(0o177)
                let runtime = URL(fileURLWithPath: args[2], isDirectory: true)
                try await VoyagerLFM.Server.serve(at: endpoint, directory: runtime, profile: profile)
            case let args where args.count == 2 && args[0] == "chat" && profiles[args[1]] != nil:
                guard let profile = profiles[args[1]] else { exit(EX_USAGE) }
                try await Chat.run(at: endpoint, model: profile.rawValue)
            case let args where args.count == 4 && args.prefix(3) == ["chat", "--lfm3-vl", "--image"]:
                try await Chat.run(at: endpoint, model: Profile.vision.rawValue, image: URL(fileURLWithPath: args[3]))
            case ["chat"]:
                try await Chat.run(at: endpoint)
            case ["status"]:
                let status = try await ManagedClient.status(at: endpoint)
                print("generation=\(status.generation) readyWorkers=\(status.readyWorkers) queuedRequests=\(status.queuedRequests)")
            default:
                FileHandle.standardError.write(Data("Usage: voyager serve [--managed | (--muse | --lfm3 | --lfm3-vl) DIR] | status | chat [--lfm3 | --lfm3-vl [--image JPEG]] < prompt.txt\n".utf8))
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
