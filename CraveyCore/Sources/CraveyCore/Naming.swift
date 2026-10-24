import Foundation

public enum WorkOrderNames {
    private static let illegal = try! NSRegularExpression(pattern: "[\\\\/:*?\"<>|\\p{Cc}]")

    public static func key(_ raw: String) -> String? { sanitize(raw) }

    public static func sanitize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        var name = replaceIllegal(trimmed)
        name = name.replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
        name = trimEdges(name)
        if name.isEmpty || name == "." || name == ".." { return nil }
        if name.count > 64 {
            name = trimEdges(String(name.prefix(64)))
        }
        return name.isEmpty ? nil : name
    }

    public static func safeFileName(_ raw: String, fallback: String) -> String {
        let afterSlash = raw.components(separatedBy: "/").last ?? raw
        let base = (afterSlash.components(separatedBy: "\\").last ?? afterSlash)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var cleaned = replaceIllegal(base)
        cleaned = cleaned.replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
        cleaned = trimEdges(cleaned)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." { return fallback }
        return String(cleaned.prefix(120))
    }

    private static func replaceIllegal(_ text: String) -> String {
        let range = NSRange(text.startIndex..., in: text)
        return illegal.stringByReplacingMatches(in: text, range: range, withTemplate: "_")
    }

    private static func trimEdges(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " ._"))
    }
}

private let mediaExtensions: Set<String> = [
    "jpg", "jpeg", "png", "webp", "heic", "heif", "gif",
    "mp4", "mov", "m4v", "3gp", "pdf",
]

public func renamedFileName(originalName: String, requested: String) -> String? {
    let extensionPart: String
    if let dot = originalName.lastIndex(of: "."), originalName.distance(from: originalName.startIndex, to: dot) > 0 {
        extensionPart = String(originalName[dot...])
    } else {
        extensionPart = ""
    }
    var stem = requested.trimmingCharacters(in: .whitespacesAndNewlines)
    if !extensionPart.isEmpty, stem.lowercased().hasSuffix(extensionPart.lowercased()) {
        stem = String(stem.dropLast(extensionPart.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let cleaned = WorkOrderNames.safeFileName(stem, fallback: "")
    if cleaned.isEmpty { return nil }
    let typedExt = cleaned.contains(".") ? String(cleaned.split(separator: ".").last ?? "") : ""
    let originalExt = extensionPart.hasPrefix(".") ? String(extensionPart.dropFirst()) : extensionPart
    let dropTypedExt = !typedExt.isEmpty && cleaned.contains(".")
        && (typedExt.lowercased() == originalExt.lowercased() || mediaExtensions.contains(typedExt.lowercased()))
    let stemSource = dropTypedExt ? String(cleaned[..<cleaned.lastIndex(of: ".")!]) : cleaned
    let finalStem = stemSource.trimmingCharacters(in: CharacterSet(charactersIn: " ._"))
    if finalStem.isEmpty || finalStem == "." || finalStem == ".." { return nil }
    return String(finalStem.prefix(80)) + extensionPart
}

/// Job-folder name for a compressed video. A stem that is already labeled is left alone.
public func compressedVideoStem(_ stem: String) -> String {
    let base = stem.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmed = base.isEmpty ? "video" : base
    if trimmed.hasSuffix("_compressed") { return trimmed }
    return trimmed + "_compressed"
}

public func pageNumberLabel(page: Int, total: Int) -> String {
    let current = max(1, page)
    let pages = max(current, total)
    return "Page \(current) of \(pages)"
}

public func matchesWorkOrderQuery(workOrder: String, folderName: String, query: String) -> Bool {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if needle.isEmpty { return true }
    return workOrder.range(of: needle, options: .caseInsensitive) != nil
        || folderName.range(of: needle, options: .caseInsensitive) != nil
}

public func appendSpoken(current: String, spoken: String) -> String {
    let words = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
    if words.isEmpty { return current }
    if current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return words }
    return current.trimmingCharacters(in: .whitespacesAndNewlines) + " " + words
}

public func copySummary(saved: Int, failed: Int, singular: String) -> String {
    let plural = singular.hasSuffix("s") ? singular : singular + "s"
    let savedLabel = saved == 1 ? singular : plural
    if saved > 0 && failed == 0 { return "Saved \(saved) \(savedLabel) into this job folder." }
    if saved > 0 { return "Saved \(saved) \(savedLabel). \(failed) could not be saved." }
    if failed > 0 { return "Couldn't save the selected \(plural)." }
    return "No files were selected."
}

public func sharedMime(_ types: [String]) -> String {
    let unique = Set(types.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    if unique.count == 1 { return unique.first! }
    if unique.isEmpty { return "*/*" }
    let prefixes = Set(unique.map { $0.split(separator: "/").first.map(String.init) ?? "" })
    if prefixes.count == 1, let prefix = prefixes.first, !prefix.isEmpty {
        return "\(prefix)/*"
    }
    return "*/*"
}
