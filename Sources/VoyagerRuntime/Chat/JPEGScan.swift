import Foundation
import JPEG

/// Checks entropy-coded blocks against the declared frame, without synthesizing missing rows.
/// ImageIO alone can report completion for a JPEG whose missing pixels were filled with gray.
struct JPEGScan: JPEG.Bytestream.Source {
    let data: Data
    private var offset = 0

    init(data: Data) { self.data = data }

    /// The decoder's source contract requires an owned array for each segment.
    mutating func read(count: Int) -> [UInt8]? {
        guard count >= 0, count <= data.count - offset else { return nil }
        defer { offset += count }
        if count == 1 { return [data[offset]] }
        return Array(data[offset..<(offset + count)])
    }

    private enum Failure: Error { case invalid }

    /// Scan validation uses every plane, including RGB and CMYK with non-JFIF keys.
    private struct Planes: JPEG.Format {
        let components: [JPEG.Component.Key]
        let precision: Int

        static func recognize(_ keys: Set<JPEG.Component.Key>, precision: Int) -> Self? {
            guard (1...4).contains(keys.count), precision == 8 else { return nil }
            return Self(components: keys.sorted(), precision: precision)
        }
    }

    /// Reads every scan using the fixed frame height, including progressive refinements.
    mutating func verify(width: Int, height: Int) throws {
        guard case .start = try segment().0 else { throw Failure.invalid }
        var next = try segment()
        var tables = [(JPEG.Marker, [UInt8])]()
        while true {
            if case .frame(let process) = next.0 {
                let frame = try JPEG.Header.Frame.parse(next.1, process: process)
                guard frame.size.x == width, frame.size.y == height else { throw Failure.invalid }
                try verify(frame: frame, tables: tables)
                return
            }
            switch next.0 {
            case .application, .comment: break
            case .huffman, .quantization, .interval: tables.append(next)
            default: throw Failure.invalid
            }
            next = try segment()
        }
    }

    private mutating func verify(frame: JPEG.Header.Frame, tables: [(JPEG.Marker, [UInt8])]) throws {
        var decoder = try JPEG.Context<Planes>(frame: frame)
        var restart: Int?
        var components = Set<JPEG.Component.Key>()
        var pending = tables[...]
        var next = try segment()
        while true {
            let (marker, bytes): (JPEG.Marker, [UInt8])
            if let table = pending.popFirst() {
                (marker, bytes) = table
            } else {
                (marker, bytes) = next
                if case .end = marker {
                    guard offset == data.count, components == Set(frame.components.keys) else { throw Failure.invalid }
                    return
                }
                if case .scan = marker {
                    let scan = try JPEG.Header.Scan.parse(bytes, process: frame.process)
                    var chunks = [[UInt8]]()
                    while true {
                        let (chunk, following) = try segment(prefix: true)
                        guard !chunk.isEmpty else { throw Failure.invalid }
                        chunks.append(chunk)
                        guard case .restart(let sequence) = following.0 else {
                            next = following
                            break
                        }
                        guard sequence == (chunks.count - 1) % 8 else { throw Failure.invalid }
                    }
                    if let restart {
                        try verifyRestarts(frame, scan: scan, interval: restart, count: chunks.count)
                    }
                    try decoder.push(scan: scan, ecss: chunks, extend: false)
                    if scan.band.contains(0) { components.formUnion(scan.components.map(\.ci)) }
                    continue
                }
                next = try segment()
            }
            switch marker {
            case .application, .comment: break
            case .interval:
                let interval = try JPEG.Header.RestartInterval.parse(bytes)
                restart = interval.interval
                decoder.push(interval: interval)
            case .quantization:
                let values = try JPEG.Table.parse(quantization: bytes)
                for value in values { try decoder.push(quanta: value) }
            case .huffman:
                let values = try JPEG.Table.parse(huffman: bytes)
                for value in values.dc { decoder.push(dc: value) }
                for value in values.ac { decoder.push(ac: value) }
            default: throw Failure.invalid
            }
        }
    }

    /// The decoder works in whole rows. Verify that no missing interval can leave rows unchecked.
    private func verifyRestarts(_ frame: JPEG.Header.Frame, scan: JPEG.Header.Scan,
                                interval: Int, count: Int) throws {
        let factors = frame.components.values.map(\.factor)
        guard let x = factors.map(\.x).max(), let y = factors.map(\.y).max(),
              let first = scan.components.first, let component = frame.components[first.ci],
              x > 0, y > 0, interval > 0 else { throw Failure.invalid }
        let single = scan.components.count == 1
        let columns = (frame.size.x * (single ? component.factor.x : 1) + 8 * x - 1) / (8 * x)
        let rows = (frame.size.y * (single ? component.factor.y : 1) + 8 * y - 1) / (8 * y)
        let blocks = columns * rows
        guard columns > 0, count == (blocks + interval - 1) / interval,
              count == 1 || interval.isMultiple(of: columns) else { throw Failure.invalid }
    }
}
