import CryptoKit
import Darwin
import Foundation
import Metal

/// Common integrity and memory admission checks for a single native process.
package enum WorkerResources {
    typealias Failure = WorkerProcess.Failure

    /// Streams the model once, bounding transient allocations independently of file size.
    package static func verify(_ url: URL, digest: String, check: () throws -> Void) throws {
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
    static func hasCapacity(budget: UInt64) throws -> Bool {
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
        let physical = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS, let gpu = MTLCreateSystemDefaultDevice(),
              gpu.recommendedMaxWorkingSetSize >= budget, physical >= budget,
              physical - budget >= (4 << 30) else { throw Failure.capacity }
        return reserved <= physical - budget - (4 << 30)
    }
}
