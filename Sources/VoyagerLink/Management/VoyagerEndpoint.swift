import Darwin
import Foundation

public struct VoyagerEndpoint: Sendable {
    public enum Failure: Error {
        case unsafePath, occupied, notRunning, startupExpired, disconnected, incompatible, launchFailed(Int32)
    }

    let directory: String
    public var socket: String { directory + "/service.sock" }

    public static func currentUser() throws -> Self {
        try Self(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".voyager").path)
    }

    init(directory: String) throws {
        self.directory = directory
        guard socket.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else { throw Failure.unsafePath }
        if mkdir(directory, 0o700) != 0 && errno != EEXIST { throw Self.error() }
        guard try Self.check(directory, type: S_IFDIR, permissions: 0o700) else { throw Failure.unsafePath }
    }

    public func runningSocket() throws -> String {
        guard try checkSocket() else { throw Failure.notRunning }
        return socket
    }

    func checkSocket() throws -> Bool {
        try Self.check(socket, type: S_IFSOCK, permissions: 0o600)
    }

    private static func check(_ path: String, type: mode_t, permissions: mode_t) throws -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw error()
        }
        guard info.st_uid == geteuid(), info.st_mode & S_IFMT == type,
              info.st_mode & 0o777 == permissions else { throw Failure.unsafePath }
        return true
    }

    func withOwnership(operation: () async throws -> Void) async throws {
        let descriptor = open(directory + "/service.lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw Self.error() }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & 0o777 == 0o600, info.st_nlink == 1 else { throw Failure.unsafePath }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw Failure.occupied }
            throw Self.error()
        }
        if try checkSocket(), unlink(socket) != 0 { throw Self.error() }
        try await operation()
        if try checkSocket(), unlink(socket) != 0 { throw Self.error() }
    }

    static func error() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
