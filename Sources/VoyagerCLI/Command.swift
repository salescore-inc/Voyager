import Darwin
import Foundation
import VoyagerLink
import VoyagerLFM
import VoyagerMuse

/// The command line interface for hosting and inspecting a service.
@main
enum Command {
    /// Both spellings select the same verified vision worker.
    private static let lfmFlags: Set<String> = ["--lfm3", "--lfm3-vl"]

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
            case let args where args.count == 3 && args[0] == "serve" && lfmFlags.contains(args[1]):
                _ = umask(0o177)
                let runtime = URL(fileURLWithPath: args[2], isDirectory: true)
                try await VoyagerLFM.Server.serve(at: endpoint, directory: runtime, profile: .vision)
            case let args where args.first == "chat":
                var options = args.dropFirst()
                var model = Prompt.model
                if let flag = options.first, lfmFlags.contains(flag) || flag == "--muse" {
                    if lfmFlags.contains(flag) { model = Profile.vision.rawValue }
                    options = options.dropFirst()
                }
                if options.isEmpty {
                    try await Chat.run(at: endpoint, model: model)
                } else if options.count == 2, options.first == "--image", let path = options.last {
                    try await Chat.run(at: endpoint, model: model, image: URL(fileURLWithPath: path))
                } else {
                    usage()
                }
            case ["status"]:
                let status = try await ManagedClient.status(at: endpoint)
                let configured = status.capabilities.map {
                    " model=\($0.model) context=\($0.contextTokens) maxOutput=\($0.maximumOutputTokens) images=\($0.maximumImages) tokenImages=\($0.maximumTokenInputImages) tokenTools=\($0.supportsTokenTools)"
                } ?? ""
                print("generation=\(status.generation) readyWorkers=\(status.readyWorkers) queuedRequests=\(status.queuedRequests)\(configured)")
            default:
                usage()
            }
        } catch Endpoint.Failure.occupied {
            exit(EX_TEMPFAIL)
        } catch {
            FileHandle.standardError.write(Data("Voyager: \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func usage() -> Never {
        FileHandle.standardError.write(Data("Usage: voyager serve [--managed | (--muse | --lfm3 | --lfm3-vl) DIR] | status | chat [--muse | --lfm3 | --lfm3-vl] [--image JPEG] < prompt.txt\n".utf8))
        exit(EX_USAGE)
    }
}
