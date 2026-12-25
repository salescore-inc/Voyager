import Foundation
import Security
import VoyagerRuntime

/// Resolves only the locally built worker and the matching pinned GGUF files.
struct Assets {
    private static let hub = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub")
    private static let name = "LFM3-VL-2B"
    private static let target = "1add221a5ea6c047fcf1eaaf2d247939d7cf8849"
    private static let draft = "029d22bdaef815fd6ec44e9a6b01521b947a1729"
    private static let base = hub.appendingPathComponent("models--LiquidAI--\(name)-GGUF/snapshots/\(target)")
    private static let model = base.appendingPathComponent("\(name)-QAD-Q4_0.gguf")
    private static let drafter = hub.appendingPathComponent("models--LiquidAI--\(name)-DFlash2-GGUF/snapshots/\(draft)/\(name)-DFlash2-Q4_0.gguf")
    private static let projector = base.appendingPathComponent("mmproj-\(name)-F16.gguf")

    /// The host publishes complete snapshots before the supervisor probes them.
    static var downloaded: Bool {
        [model, drafter, projector].allSatisfy { FileManager.default.isReadableFile(atPath: $0.path) }
    }

    let binary: URL
    let arguments: [String]

    /// Verifies the local build receipt and model bytes before each launch.
    init(directory: URL, check: () throws -> Void) throws {
        typealias Failure = WorkerProcess.Failure
        binary = directory.appendingPathComponent("voyager-lfm3")
        let receipt = try String(contentsOf: directory.appendingPathComponent("worker.sha256"), encoding: .utf8)
        let digest = String(receipt.prefix(64))
        guard receipt == digest + "  voyager-lfm3\n" else { throw Failure.signature }
        try WorkerResources.verify(binary, digest: digest, check: check)
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("identifier \"voyager.lfm3\"" as CFString, [], &requirement) == errSecSuccess,
              SecStaticCodeCreateWithPath(binary as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else { throw Failure.signature }
        let model = Self.model
        let drafter = Self.drafter
        let projector = Self.projector
        try WorkerResources.verify(model, digest: "621c455376cb96a20891697deb9975c6fb47dd5ea98ed3ad1f3b7e8f24f0b1e6", check: check)
        try WorkerResources.verify(drafter, digest: "f6df837d96a28440f252450cabc8ba9555300eb86f68231c75ffeac9c596feeb", check: check)
        try WorkerResources.verify(projector, digest: "1d8e6e58eefc093e09d6332f081516e1ddbd5b35cfca7f35463fb270db230b1e", check: check)
        arguments = ["-m", model.path, "-md", drafter.path, "--spec-type", "draft-dflash2",
                     "--spec-draft-n-max", "15", "-fa", "on", "--jinja", "--mmproj", projector.path]
    }
}
