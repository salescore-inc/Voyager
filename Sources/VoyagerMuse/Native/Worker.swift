import Foundation

/// A thread-confined worker process that exchanges one JSON object per frame.
///
/// Releasing the last reference must terminate the process.
protocol Worker: AnyObject {
    /// Launches one process after its inputs have been verified.
    typealias Launcher = () throws -> any Worker
    /// Verifies the worker's inputs, calling `check` often enough to keep stopping bounded.
    typealias Preparation = @Sendable (_ check: @escaping () throws -> Void) throws -> Launcher

    /// Whether the worker announced the qualified speculative decoder.
    var dflash: Bool { get }
    /// Writes one complete operation.
    func send(_ fields: [String: Any]) throws
    /// Returns the next frame, or `nil` if none arrives within the interval.
    func pollFrame(milliseconds: Int32) throws -> Data?
}
