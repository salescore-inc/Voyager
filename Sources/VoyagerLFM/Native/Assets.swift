import Foundation
import Security
import VoyagerRuntime

/// Resolves only the locally built worker and the matching pinned GGUF files.
struct Assets {
    let binary: URL
    let arguments: [String]

    /// Verifies the local build receipt and model bytes before each launch.
    init(directory: URL, profile: Profile, check: () throws -> Void) throws {
        typealias Failure = WorkerProcess.Failure
        try WorkerResources.checkCapacity(budget: 4 << 30)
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
        let hub = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub")
        let name = profile == .text ? "LFM3-1.7B" : "LFM3-VL-2B"
        let target = profile == .text ? "cd0c74c575b5c416f3011b5b4c298077f26ca8c2" : "1add221a5ea6c047fcf1eaaf2d247939d7cf8849"
        let draft = profile == .text ? "d061c25fbbc1c516a1e0ff077e0195bf860d2277" : "029d22bdaef815fd6ec44e9a6b01521b947a1729"
        let base = hub.appendingPathComponent("models--LiquidAI--\(name)-GGUF/snapshots/\(target)")
        let model = base.appendingPathComponent("\(name)-QAD-Q4_0.gguf")
        let drafter = hub.appendingPathComponent("models--LiquidAI--\(name)-DFlash2-GGUF/snapshots/\(draft)/\(name)-DFlash2-Q4_0.gguf")
        try WorkerResources.verify(model, digest: profile == .text
            ? "43a7d09a0e9cba91b63eb7052488b9564569bddfd65754d2e426465e572a7452"
            : "621c455376cb96a20891697deb9975c6fb47dd5ea98ed3ad1f3b7e8f24f0b1e6", check: check)
        try WorkerResources.verify(drafter, digest: profile == .text
            ? "21f902addbb3c402f022a63fc2b06f94393eccc091de3c9da7f61451ddd63707"
            : "f6df837d96a28440f252450cabc8ba9555300eb86f68231c75ffeac9c596feeb", check: check)
        var args = ["-m", model.path, "-md", drafter.path, "--spec-type", "draft-dflash2",
                    "--spec-draft-n-max", "15", "-fa", "on", "--jinja"]
        if profile == .vision {
            let projector = base.appendingPathComponent("mmproj-\(name)-F16.gguf")
            try WorkerResources.verify(projector, digest: "1d8e6e58eefc093e09d6332f081516e1ddbd5b35cfca7f35463fb270db230b1e", check: check)
            args += ["--mmproj", projector.path]
        }
        arguments = args
    }
}
