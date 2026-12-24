import Darwin
import Foundation

/// The private socket and ownership lock for a local service.
public struct Endpoint: Sendable {
    /// A path, ownership, connection, or startup failure.
    public enum Failure: Error {
        case unsafePath, occupied, notRunning, statusExpired, startupExpired, disconnected, incompatible, launchFailed(Int32)
    }

    /// The directory owned by the effective user.
    let directory: String
    /// The Unix socket path. Complexity is linear in the directory path length.
    public var socket: String { directory + "/service.sock" }

    /// Creates an endpoint in the current user’s private service directory.
    public static func makeForCurrentUser() throws -> Self {
        try Self(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".voyager").path)
    }

    /// Creates an endpoint after validating the directory and socket path length.
    init(directory: String) throws {
        self.directory = directory
        guard socket.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) else { throw Failure.unsafePath }
        if mkdir(directory, 0o700) != 0 && errno != EEXIST { throw Self.error() }
        guard try Self.check(directory, type: S_IFDIR, permissions: 0o700) else { throw Failure.unsafePath }
    }

    /// Returns the validated socket path or throws if the socket is absent.
    public func runningSocket() throws -> String {
        guard try hasValidSocket() else { throw Failure.notRunning }
        return socket
    }

    /// Returns whether a socket exists and throws on an unsafe path.
    func hasValidSocket() throws -> Bool {
        try Self.check(socket, type: S_IFSOCK, permissions: 0o600)
    }

    /// Returns whether the path exists and rejects unexpected ownership, type, or permissions.
    private static func check(_ path: String, type: mode_t, permissions: mode_t?) throws -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw error()
        }
        guard info.st_uid == geteuid(), info.st_mode & S_IFMT == type,
              permissions == nil || info.st_mode & 0o777 == permissions else { throw Failure.unsafePath }
        return true
    }

    /// Reserves a sibling path no longer than the public name, under the listener lock.
    func prepareListener() throws -> String {
        let path = directory + "/.listen.sock"
        if try Self.check(path, type: S_IFSOCK, permissions: nil), unlink(path) != 0 {
            throw Self.error()
        }
        return path
    }

    /// Makes the bound listener visible in one step after securing its permissions.
    func publishListener(at path: String) throws {
        guard try Self.check(path, type: S_IFSOCK, permissions: nil) else { throw Failure.unsafePath }
        guard fchmodat(AT_FDCWD, path, 0o600, AT_SYMLINK_NOFOLLOW) == 0 else { throw Self.error() }
        guard try Self.check(path, type: S_IFSOCK, permissions: 0o600) else { throw Failure.unsafePath }
        guard renamex_np(path, socket, UInt32(RENAME_EXCL)) == 0 else { throw Self.error() }
    }

    /// Opens a verified lock file and returns a descriptor that the caller must close.
    private func openLock() throws -> Int32 {
        let descriptor = open(directory + "/service.lock", O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw Self.error() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & 0o777 == 0o600, info.st_nlink == 1 else {
            close(descriptor)
            throw Failure.unsafePath
        }
        return descriptor
    }

    /// Returns whether a helper may attempt to take ownership. Only the exclusive lock grants ownership.
    func isOwnershipAvailable() throws -> Bool {
        let descriptor = try openLock()
        defer { close(descriptor) }
        if flock(descriptor, LOCK_SH | LOCK_NB) == 0 { return true }
        if errno == EWOULDBLOCK { return false }
        throw Self.error()
    }

    /// Runs the listener under the exclusive lock and removes its socket after normal shutdown.
    func withOwnership(operation: () async throws -> Void) async throws {
        try await withLockedDescriptor { _ in try await operation() }
    }

    /// Borrows the exclusive descriptor for the duration of the listener and its backend.
    func withLockedDescriptor(operation: (Int32) async throws -> Void) async throws {
        let descriptor = try openLock()
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw Failure.occupied }
            throw Self.error()
        }
        if try hasValidSocket(), unlink(socket) != 0 { throw Self.error() }
        try await operation(descriptor)
        if try hasValidSocket(), unlink(socket) != 0 { throw Self.error() }
    }

    /// Returns the current POSIX error.
    static func error() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
}
