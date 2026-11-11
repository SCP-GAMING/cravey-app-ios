import Foundation

/// A stored (uncompressed) zip. iOS and macOS open it, and the writer needs no extra library.
public enum ZipArchive {
    public static func zip(folder: URL, to dest: URL) throws {
        var isDir: ObjCBool = false
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
            throw ZipError.missingFolder
        }
        try fileManager.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: dest.path) {
            try fileManager.removeItem(at: dest)
        }
        let rootName = folder.lastPathComponent
        // The phone can hand back the same folder as /var/... or /private/var/..., so both
        // sides are resolved before one is cut off the front of the other.
        let folderPath = folder.resolvingSymlinksInPath().path
        var entries: [(name: String, data: Data, isDirectory: Bool, modified: Date)] = []
        if let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: []
        ) {
            for case let url as URL in enumerator {
                let base = url.lastPathComponent
                if base == ".DS_Store" || base.hasPrefix("._") { continue }
                if base.hasSuffix(".tmp") { continue }
                let filePath = url.resolvingSymlinksInPath().path
                guard filePath.hasPrefix(folderPath + "/") else { continue }
                let relativeCheck = String(filePath.dropFirst(folderPath.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if relativeCheck == JobImportRules.archiveDir || relativeCheck.hasPrefix(JobImportRules.archiveDir + "/") {
                    continue
                }
                let values = try url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                let relative = String(filePath.dropFirst(folderPath.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if relative.isEmpty { continue }
                let name = rootName + "/" + relative + ((values.isDirectory ?? false) ? "/" : "")
                let data = (values.isDirectory ?? false) ? Data() : (try Data(contentsOf: url))
                entries.append((name, data, values.isDirectory ?? false, values.contentModificationDate ?? Date()))
            }
        }
        let rootEntry = rootName + "/"
        if !entries.contains(where: { $0.name == rootEntry }) {
            entries.insert((rootEntry, Data(), true, Date()), at: 0)
        }
        entries.sort { $0.name < $1.name }

        var archive = Data()
        var central = Data()
        var written = 0
        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let crc = entry.isDirectory ? 0 : crc32(entry.data)
            let size = UInt32(entry.data.count)
            let (time, date) = dosTime(entry.modified)
            let offset = UInt32(archive.count)
            archive.append(localHeader(
                name: nameData, crc: crc, size: size, time: time, date: date
            ))
            archive.append(entry.data)
            central.append(centralHeader(
                name: nameData, crc: crc, size: size, time: time, date: date, offset: offset
            ))
            written += 1
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.append(endRecord(
            count: UInt16(written),
            centralSize: UInt32(central.count),
            centralOffset: centralOffset
        ))
        try archive.write(to: dest, options: .atomic)
    }

    private static func localHeader(name: Data, crc: UInt32, size: UInt32, time: UInt16, date: UInt16) -> Data {
        var data = Data()
        data.appendU32(0x0403_4b50)
        data.appendU16(20)
        data.appendU16(0)
        data.appendU16(0)
        data.appendU16(time)
        data.appendU16(date)
        data.appendU32(crc)
        data.appendU32(size)
        data.appendU32(size)
        data.appendU16(UInt16(name.count))
        data.appendU16(0)
        data.append(name)
        return data
    }

    private static func centralHeader(
        name: Data, crc: UInt32, size: UInt32, time: UInt16, date: UInt16, offset: UInt32
    ) -> Data {
        var data = Data()
        data.appendU32(0x0201_4b50)
        data.appendU16(20)
        data.appendU16(20)
        data.appendU16(0)
        data.appendU16(0)
        data.appendU16(time)
        data.appendU16(date)
        data.appendU32(crc)
        data.appendU32(size)
        data.appendU32(size)
        data.appendU16(UInt16(name.count))
        data.appendU16(0)
        data.appendU16(0)
        data.appendU16(0)
        data.appendU16(0)
        data.appendU32(0)
        data.appendU32(offset)
        data.append(name)
        return data
    }

    private static func endRecord(count: UInt16, centralSize: UInt32, centralOffset: UInt32) -> Data {
        var data = Data()
        data.appendU32(0x0605_4b50)
        data.appendU16(0)
        data.appendU16(0)
        data.appendU16(count)
        data.appendU16(count)
        data.appendU32(centralSize)
        data.appendU32(centralOffset)
        data.appendU16(0)
        return data
    }

    private static func dosTime(_ date: Date) -> (UInt16, UInt16) {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = UInt16(max(0, (parts.year ?? 1980) - 1980))
        let dosDate = (year << 9) | (UInt16(parts.month ?? 1) << 5) | UInt16(parts.day ?? 1)
        let dosTime = (UInt16(parts.hour ?? 0) << 11) | (UInt16(parts.minute ?? 0) << 5) | (UInt16(parts.second ?? 0) / 2)
        return (dosTime, dosDate)
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xff)
            crc = (crc >> 8) ^ table[index]
        }
        return crc ^ 0xffff_ffff
    }

    private static let table: [UInt32] = {
        (0..<256).map { index in
            var crc = UInt32(index)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (0xedb8_8320 ^ (crc >> 1)) : (crc >> 1)
            }
            return crc
        }
    }()
}

public enum ZipError: LocalizedError {
    case missingFolder
    public var errorDescription: String? { "The job folder is missing." }
}

private extension Data {
    mutating func appendU16(_ value: UInt16) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    mutating func appendU32(_ value: UInt32) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
