import Compression
import Foundation

public enum ZipError: Error, Equatable, Sendable { case notAZip, damaged, tooBig, unsupported }

/// Just enough zip to put a JSON file and pictures in one file, and to read one back safely.
/// Nothing in it is ever written to disk under the name it carries.
public enum Zip {
    static let limit = 600 * 1024 * 1024

    public static func make(_ files: [(name: String, data: Data)]) throws -> Data {
        var out = Data(), list = List()
        for file in files {
            let (head, body) = try list.add(file.name, file.data)
            guard out.count + head.count + body.count < limit else { throw ZipError.tooBig }
            out += head; out += body
        }
        return out + list.end
    }

    /// Writes one to a file, a piece at a time.
    struct Writer {
        private let file: FileHandle
        private var list = List()
        init(_ url: URL) throws { try Data().write(to: url); file = try FileHandle(forWritingTo: url) }
        mutating func add(_ name: String, _ data: Data) throws { let (head, body) = try list.add(name, data); try file.write(contentsOf: head); try file.write(contentsOf: body) }
        func finish() throws { try file.write(contentsOf: list.end); try file.close() }
    }

    /// What stands before each file, and the list of all of them that stands at the end.
    private struct List {
        private var offset = 0, count = 0, directory = Data()

        mutating func add(_ title: String, _ data: Data) throws -> (head: Data, body: Data) {
            let name = Data(title.utf8), crc = crc32(data)
            let isPicture = title.hasSuffix(".jpg") || title.hasSuffix(".png")
            let packed = isPicture ? nil : (try? (data as NSData).compressed(using: .zlib)) as Data?
            let body = packed.map { $0.count < data.count ? $0 : data } ?? data, method: UInt16 = body.count < data.count ? 8 : 0
            guard offset + body.count + directory.count < 4_000_000_000, count < 65_000 else { throw ZipError.tooBig }
            // Names are UTF-8. The date is fixed, so the same items always make the same file.
            var common = Data(); common.put(20 as UInt16); common.put(0x0800 as UInt16); common.put(method); common.put(0 as UInt16); common.put(0x5C21 as UInt16)
            common.put(crc); common.put(UInt32(body.count)); common.put(UInt32(data.count)); common.put(UInt16(name.count)); common.put(0 as UInt16)
            var head = Data(); head.put(0x04034B50 as UInt32); head += common; head += name
            directory.put(0x02014B50 as UInt32); directory.put(20 as UInt16); directory += common
            directory.put(0 as UInt16); directory.put(0 as UInt16); directory.put(0 as UInt16); directory.put(0 as UInt32); directory.put(UInt32(offset)); directory += name
            offset += head.count + body.count; count += 1
            return (head, body)
        }
        var end: Data {
            var out = directory
            out.put(0x06054B50 as UInt32); out.put(0 as UInt16); out.put(0 as UInt16); out.put(UInt16(count)); out.put(UInt16(count)); out.put(UInt32(directory.count)); out.put(UInt32(offset)); out.put(0 as UInt16)
            return out
        }
    }

    public static func isZip(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B, 0x03, 0x04]) }

    /// Everything in it at once. Too much is refused before anything is unpacked.
    public static func read(_ data: Data) throws -> [String: Data] {
        let zip = try Archive(data)
        guard zip.size <= limit else { throw ZipError.tooBig }
        var files: [String: Data] = [:]
        for name in zip.names { files[name] = try zip.file(name) }
        return files
    }

    /// Only the list of what is inside is read at first, and each file when it is asked for. A folder full of photos
    /// would otherwise have to fit into memory whole.
    public struct Archive: Sendable {
        private struct Place: Sendable { var offset, packed, size: Int; var isPacked: Bool; var crc: UInt32 }
        private let data: Data
        private var places: [String: Place] = [:]
        public private(set) var names: [String] = []
        /// How much all of it is, unpacked.
        public private(set) var size = 0

        public init(_ data: Data) throws {
            guard isZip(data) else { throw ZipError.notAZip }
            self.data = data
            guard data.count >= 22 else { throw ZipError.damaged }
            // The end record is last, before a comment of up to 65535 bytes.
            let tail = max(data.count - 22 - 65535, 0), last = Self.bytes(data, tail, data.count)
            guard let end = stride(from: last.count - 22, through: 0, by: -1).first(where: { last.u32($0) == 0x06054B50 }),
                  let count = last.u16(end + 10), let start = last.u32(end + 16), Int(start) <= tail + end else { throw ZipError.damaged }
            let b = Self.bytes(data, Int(start), tail + end)
            var at = 0
            for _ in 0..<count {
                guard b.u32(at) == 0x02014B50, let flags = b.u16(at + 8), let method = b.u16(at + 10), let crc = b.u32(at + 16), var packed = b.u32(at + 20), var size = b.u32(at + 24),
                      let nameLength = b.u16(at + 28), let extra = b.u16(at + 30), let comment = b.u16(at + 32), var offset = b.u32(at + 42),
                      at + 46 + Int(nameLength) <= b.count else { throw ZipError.damaged }
                let name = String(decoding: b[(at + 46)..<(at + 46 + Int(nameLength))], as: UTF8.self)
                // Some programs write sizes in the longer form even for small files. The real ones are then in the extra field.
                if [packed, size, offset].contains(.max) {
                    var x = at + 46 + Int(nameLength)
                    let last = x + Int(extra)
                    while x + 4 <= last, let id = b.u16(x), let length = b.u16(x + 2), id != 1 { x += 4 + Int(length) }
                    x += 4
                    func long(_ v: inout UInt32) throws { if v == .max { guard x + 8 <= last, let low = b.u32(x), b.u32(x + 4) == 0 else { throw ZipError.unsupported }; v = low; x += 8 } }
                    try long(&size); try long(&packed); try long(&offset)
                }
                at += 46 + Int(nameLength) + Int(extra) + Int(comment)
                if name.hasSuffix("/") || name.hasPrefix("__MACOSX") { continue }
                guard flags & 1 == 0, method == 0 || method == 8 else { throw ZipError.unsupported }
                if places.updateValue(Place(offset: Int(offset), packed: Int(packed), size: Int(size), isPacked: method == 8, crc: crc), forKey: name) == nil { names.append(name) }
                self.size += Int(size)
            }
        }

        public func contains(_ name: String) -> Bool { places[name] != nil }
        public func size(of name: String) -> Int { places[name]?.size ?? 0 }

        public func file(_ name: String) throws -> Data? {
            guard let p = places[name] else { return nil }
            guard p.size <= limit else { throw ZipError.tooBig }
            let head = Self.bytes(data, p.offset, min(p.offset + 30, data.count))
            guard head.u32(0) == 0x04034B50, let n = head.u16(26), let e = head.u16(28) else { throw ZipError.damaged }
            let from = p.offset + 30 + Int(n) + Int(e)
            guard from + p.packed <= data.count else { throw ZipError.damaged }
            let body = Data(data[(data.startIndex + from)..<(data.startIndex + from + p.packed)])
            guard let plain = p.isPacked ? inflate(body, to: p.size) : (p.packed == p.size ? body : nil), crc32(plain) == p.crc else { throw ZipError.damaged }
            return plain
        }

        private static func bytes(_ data: Data, _ from: Int, _ to: Int) -> [UInt8] { from < to ? [UInt8](data[(data.startIndex + from)..<(data.startIndex + to)]) : [] }
    }

    /// Never makes more than the size the file promised, so a small file can't fill the phone.
    private static func inflate(_ data: Data, to size: Int) -> Data? {
        guard size > 0 else { return Data() }
        var out = Data(count: size + 1)
        let made = out.withUnsafeMutableBytes { o in data.withUnsafeBytes { i -> Int in
            guard let o = o.bindMemory(to: UInt8.self).baseAddress, let i = i.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(o, size + 1, i, data.count, nil, COMPRESSION_ZLIB)
        } }
        return made == size ? out.prefix(size) : nil
    }

    private static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }
    static func crc32(_ data: Data) -> UInt32 {
        ~data.withUnsafeBytes { raw in raw.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }
    }
}

private extension Data {
    mutating func put(_ v: UInt16) { append(UInt8(v & 255)); append(UInt8(v >> 8)) }
    mutating func put(_ v: UInt32) { put(UInt16(v & 0xFFFF)); put(UInt16(v >> 16)) }
}
extension [UInt8] {
    func u16(_ i: Int) -> UInt16? { i >= 0 && i + 2 <= count ? UInt16(self[i]) | UInt16(self[i + 1]) << 8 : nil }
    func u32(_ i: Int) -> UInt32? { u16(i).flatMap { low in u16(i + 2).map { UInt32(low) | UInt32($0) << 16 } } }
}
