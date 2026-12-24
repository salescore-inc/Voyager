import Foundation
import VoyagerRuntime

/// Translates the Muse launch profile and diagnostic into the worker contract.
final class Child: Worker {
    private let process: WorkerProcess
    var dflash: Bool { process.observedDiagnostic }

    /// Launches the native binary with no inherited Python or dynamic loader settings.
    init(assets: Assets, lock: Int32) throws {
        let args = ["--pte=" + assets.model.path, "--tokenizer=" + assets.tokenizer.path,
                    "--backend=mlx", "--dflash=true", "--dflash_n_draft=7", "--max_sessions=1",
                    "--max_session_tokens=\(Prompt.capabilities.contextTokens)", "--max_inflight_requests=1", "--max_decode_sequences=1",
                    "--pos_embed_path=" + assets.positions.path, "--prefix_cache_entries=4",
                    "--prefix_checkpoint_interval=512", "--bos_id=200000", "--eos_id=200001"]
        let env = ["ET_MLX_ENABLE_HELION_CACHE_KERNELS=1", "ET_MLX_ENABLE_HELION_LINEAR_KERNELS=1"]
        process = try WorkerProcess(binary: assets.binary, arguments: args, environment: env, lock: lock,
                                    diagnostic: "Muse Glimmer DFlash2: draft block 16, up to 7 proposals per round")
    }

    func send(_ fields: [String: Any]) throws {
        try process.send(fields)
    }

    func pollFrame(milliseconds: Int32) throws -> Data? {
        try process.pollFrame(milliseconds: milliseconds)
    }
}
