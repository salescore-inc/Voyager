import Foundation
import VoyagerActors
import VoyagerLink
import VoyagerRuntime

/// Composes the qualified native worker and the shared admission pool.
struct LocalBackend: Backend {
    let directory: URL
    let managed: Bool
    private let pool = Pool(capabilities: Prompt.capabilities, prepare: Prompt.prepare)

    /// Starts one native instance under the host lock.
    func run(lock: Int32) async {
        defer { if managed { pool.finishSupervision() } }
        if managed {
            let files = FileManager.default
            let tokenizer = files.homeDirectoryForCurrentUser.appendingPathComponent(
                ".cache/huggingface/hub/models--mlx-community--Muse-Glimmer-1.5-30B-MLX-4bit/snapshots/1ede117ae1ba2dc0b9fa8bc840bf5bd809d6b607")
            while !["model.pte", "pos_embed.bin"].allSatisfy({ files.isReadableFile(atPath: Assets.checkpoint.appendingPathComponent($0).path) })
                || !["tokenizer.json", "chat_template.jinja"].allSatisfy({ files.isReadableFile(atPath: tokenizer.appendingPathComponent($0).path) }) {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        await Driver.run(directory: directory, lock: lock, pool: pool, managed: managed)
    }

    /// Allocates a connection-scoped request owner.
    func session(generation: String) -> any InferenceSession {
        pool.session(generation: generation)
    }
}
