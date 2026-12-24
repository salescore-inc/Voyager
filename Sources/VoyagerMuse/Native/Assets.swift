import Foundation
import VoyagerRuntime
import Security

/// Immutable local assets for the qualified Glimmer text-vision profile.
struct Assets {
    typealias Failure = WorkerProcess.Failure
    let binary: URL
    static let checkpoint = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        ".cache/huggingface/hub/models--meta-models--Muse-Glimmer-1.5-30B-ExecuTorch/snapshots/e290bb1556dce9ffc4d90b19ee819ea3b5ad89f9/metal-int4-text-vision")
    private static let text = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        ".cache/huggingface/hub/models--mlx-community--Muse-Glimmer-1.5-30B-MLX-4bit/snapshots/1ede117ae1ba2dc0b9fa8bc840bf5bd809d6b607")

    /// Checks readiness for verification while the managed host downloads the model.
    static var downloaded: Bool {
        let files = FileManager.default
        return ["model.pte", "pos_embed.bin"].allSatisfy { files.isReadableFile(atPath: checkpoint.appendingPathComponent($0).path) }
            && ["tokenizer.json", "chat_template.jinja"].allSatisfy { files.isReadableFile(atPath: text.appendingPathComponent($0).path) }
    }

    let positions: URL
    let model: URL
    let tokenizer: URL

    /// Verifies pinned inputs without executing the Python package or reading credentials.
    ///
    /// - Parameter check: Called before each chunk. Throws to interrupt verification.
    init(directory: URL, check: () throws -> Void) throws {
        model = Self.checkpoint.appendingPathComponent("model.pte")
        positions = Self.checkpoint.appendingPathComponent("pos_embed.bin")
        tokenizer = Self.text.appendingPathComponent("tokenizer.json")
        binary = directory.appendingPathComponent("muse_glimmer_batching_worker")
        var requirement: SecRequirement?
        let contents = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
        if directory.standardizedFileURL.path == contents.appendingPathComponent("Resources/Muse").standardizedFileURL.path {
            let rule = "anchor apple generic and certificate leaf[subject.OU] = \"P5HW7D8529\" and identifier \"jp.salescore.orion.muse\""
            guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else { throw Failure.signature }
        } else {
            try WorkerResources.verify(binary, digest: "e085bf4e67f5ab6ad51aa72ca2322575c9e975124f323858c288929db2770a05", check: check)
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(binary as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else { throw Failure.signature }
        try WorkerResources.verify(directory.appendingPathComponent("mlx.metallib"), digest: "0d7017f30b67f25b4ecb8195cb6e5ca4a91c605e79ce5dbb3857713c092716f0", check: check)
        try WorkerResources.verify(tokenizer, digest: "c9dbee66967b58f31a7c27f723c3760da3526ccd0427578e8905b0abb0031c4d", check: check)
        try WorkerResources.verify(Self.text.appendingPathComponent("chat_template.jinja"), digest: "ea996e9c9830d740c1527fbd51a3dd88ef2633bbfce9a6e969b2d617af5f5be3", check: check)
        try WorkerResources.verify(positions, digest: "271ebba764adc9076a3ff1afcf04c8d53aecc38ee7484efaa3f13425f8a7f828", check: check)
        try WorkerResources.verify(model, digest: "c44f6c107f40b1b1217e1589aecdfa5c02f4017ee93dc3c05e0737730e022dc4", check: check)
        try WorkerResources.checkCapacity(budget: 21 << 30)
    }
}
