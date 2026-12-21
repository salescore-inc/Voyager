import ActorSystemCore
import NIOCore
import Synchronization

/// A connection carries frames for exactly one actor system and one peer.
final class ActorSocket: ActorTransport {
    static let transport = ActorTransportID("voyager.uds.v1")
    static let peer = ActorEndpoint("peer")

    let incoming: AsyncThrowingStream<ActorInboundFrame, any Error>
    private let continuation: AsyncThrowingStream<ActorInboundFrame, any Error>.Continuation
    private let writer: NIOAsyncChannelOutboundWriter<ByteBuffer>
    private let codec: ActorFrameCodec
    private let limit: Int
    private let active = Mutex(false)

    init(_ writer: NIOAsyncChannelOutboundWriter<ByteBuffer>, configuration: ActorSystemConfiguration) {
        self.writer = writer
        codec = ActorFrameCodec(configuration: configuration)
        limit = configuration.maximumFrameBytes
        (incoming, continuation) = AsyncThrowingStream.makeStream(
            bufferingPolicy: .bufferingOldest(configuration.maximumInFlightCalls)
        )
    }

    func start() async throws {
        try active.withLock {
            guard !$0 else { throw ActorSystemError.alreadyStarted }
            $0 = true
        }
    }

    func send(_ frame: ActorFrame, to endpoint: ActorEndpoint) async throws {
        guard endpoint == Self.peer, active.withLock({ $0 }) else { throw ActorSystemError.transportClosed }
        let bytes = try codec.encode(frame)
        guard let length = UInt32(exactly: bytes.count), bytes.count <= limit else {
            throw ActorSystemError.encodingFailed
        }
        var buffer = ByteBufferAllocator().buffer(capacity: bytes.count + 4)
        buffer.writeInteger(length)
        // The writer must own the complete frame after the codec's scoped borrow ends.
        _ = bytes.withRawSpan { span in
            buffer.writeBytes(span)
        }
        try await writer.write(buffer)
    }

    func receive(_ input: NIOAsyncChannelInboundStream<ByteBuffer>) async throws {
        defer { active.withLock { $0 = false } }
        var buffer = ByteBuffer()
        do {
            for try await var chunk in input {
                buffer.writeBuffer(&chunk)
                while let length = buffer.getInteger(at: buffer.readerIndex, as: UInt32.self) {
                    let count = Int(length)
                    guard (ActorFrameCodec.minimumFrameBytes...limit).contains(count) else {
                        throw ActorSystemError.decodingFailed
                    }
                    guard buffer.readableBytes >= count + 4 else { break }
                    buffer.moveReaderIndex(forwardBy: 4)
                    // Core can retain this frame after the NIO receive buffer is recycled.
                    guard let bytes = buffer.readBytes(length: count) else { throw ActorSystemError.decodingFailed }
                    let frame = try codec.decode(ActorByteBuffer(bytes))
                    let message = ActorInboundFrame(frame: frame, transport: Self.transport, replyEndpoint: Self.peer)
                    switch continuation.yield(message) {
                    case .enqueued: break
                    case .dropped: throw ActorSystemError.overloaded
                    case .terminated: return
                    @unknown default: throw ActorSystemError.transportClosed
                    }
                }
                if buffer.readableBytes == 0 { buffer.clear() }
                else if buffer.readerIndex > 0 { buffer.discardReadBytes() }
            }
            guard buffer.readableBytes == 0 else { throw ActorSystemError.decodingFailed }
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
            throw error
        }
    }

    func shutdown() async {
        active.withLock { $0 = false }
        continuation.finish()
        writer.finish()
    }
}
