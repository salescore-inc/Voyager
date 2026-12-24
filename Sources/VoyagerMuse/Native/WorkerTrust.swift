import Foundation
import Security
import VoyagerRuntime

/// Selects how the host authenticates the Muse executable in its supplied directory.
public enum WorkerTrust: Sendable {
    /// The exact binary installed by the pinned preparation script.
    case distribution
    /// A host-re-signed executable with an Apple certificate, team and signing identifier.
    case signed(teamID: String, identifier: String)

    /// Checks both identity components without interpolating arbitrary requirement expressions.
    func verify(_ binary: URL, check: () throws -> Void) throws {
        var requirement: SecRequirement?
        switch self {
        case .distribution:
            try WorkerResources.verify(binary, digest: "e085bf4e67f5ab6ad51aa72ca2322575c9e975124f323858c288929db2770a05", check: check)
        case .signed(let team, let identifier):
            guard team.wholeMatch(of: /[A-Z0-9]{10}/) != nil,
                  identifier.wholeMatch(of: /[A-Za-z0-9.-]+/) != nil else { throw WorkerProcess.Failure.signature }
            let rule = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\""
            guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
                  requirement != nil else { throw WorkerProcess.Failure.signature }
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(binary as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else {
            throw WorkerProcess.Failure.signature
        }
    }
}
