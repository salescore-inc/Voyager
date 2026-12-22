import CryptoKit
import Darwin
import Foundation
import Metal
import Security

/// Immutable local assets for the qualified Glimmer text-vision profile.
struct Assets {
    enum Failure: Error {
        case integrity(String), signature, capacity, incompatible, protocolViolation, deadline, exited
    }
    let binary: URL
    static let checkpoint = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        ".cache/huggingface/hub/models--meta-models--Muse-Glimmer-1.5-30B-ExecuTorch/snapshots/e290bb1556dce9ffc4d90b19ee819ea3b5ad89f9/metal-int4-text-vision")
    let positions: URL
    let model: URL
    let tokenizer: URL

    /// Verifies pinned inputs without executing the Python package or reading credentials.
    ///
    /// - Parameter check: Called before each chunk. Throws to interrupt verification.
    init(directory: URL, check: () throws -> Void) throws {
        let hub = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub")
        model = Self.checkpoint.appendingPathComponent("model.pte")
        positions = Self.checkpoint.appendingPathComponent("pos_embed.bin")
        let text = hub.appendingPathComponent("models--mlx-community--Muse-Glimmer-1.5-30B-MLX-4bit/snapshots/1ede117ae1ba2dc0b9fa8bc840bf5bd809d6b607")
        tokenizer = text.appendingPathComponent("tokenizer.json")
        binary = directory.appendingPathComponent("muse_glimmer_batching_worker")
        var requirement: SecRequirement?
        let contents = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
        if directory.standardizedFileURL.path == contents.appendingPathComponent("Resources/Muse").standardizedFileURL.path {
            let rule = "anchor apple generic and certificate leaf[subject.OU] = \"P5HW7D8529\" and identifier \"jp.salescore.orion.muse\""
            guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess else { throw Failure.signature }
        } else {
            try Self.verify(binary, digest: "e085bf4e67f5ab6ad51aa72ca2322575c9e975124f323858c288929db2770a05", check: check)
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(binary as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess else { throw Failure.signature }
        try Self.verify(directory.appendingPathComponent("mlx.metallib"), digest: "0d7017f30b67f25b4ecb8195cb6e5ca4a91c605e79ce5dbb3857713c092716f0", check: check)
        try Self.verify(tokenizer, digest: "c9dbee66967b58f31a7c27f723c3760da3526ccd0427578e8905b0abb0031c4d", check: check)
        try Self.verify(text.appendingPathComponent("chat_template.jinja"), digest: "ea996e9c9830d740c1527fbd51a3dd88ef2633bbfce9a6e969b2d617af5f5be3", check: check)
        try Self.verify(positions, digest: "271ebba764adc9076a3ff1afcf04c8d53aecc38ee7484efaa3f13425f8a7f828", check: check)
        try Self.verify(model, digest: "c44f6c107f40b1b1217e1589aecdfa5c02f4017ee93dc3c05e0737730e022dc4", check: check)
        try Self.checkCapacity()
    }

    /// Streams the model once, bounding transient allocations independently of file size.
    static func verify(_ url: URL, digest: String, check: () throws -> Void) throws {
        let file = try FileHandle(forReadingFrom: url)
        var hash = SHA256()
        while true {
            try check()
            guard let chunk = try autoreleasepool(invoking: { try file.read(upToCount: 4 << 20) }), !chunk.isEmpty else { break }
            hash.update(data: chunk)
        }
        try file.close()
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == digest else {
            throw Failure.integrity(url.lastPathComponent)
        }
    }

    /// Checks the single admission under the host lock, including existing wired GPU allocations.
    private static func checkCapacity() throws {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        // Mach writes at most count integer words into this aligned stack record during the call.
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let reserved = (UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * UInt64(getpagesize())
        let budget: UInt64 = 21 << 30
        guard result == KERN_SUCCESS, let gpu = MTLCreateSystemDefaultDevice(),
              gpu.recommendedMaxWorkingSetSize >= budget,
              ProcessInfo.processInfo.physicalMemory >= reserved + budget + (4 << 30) else { throw Failure.capacity }
    }
}
