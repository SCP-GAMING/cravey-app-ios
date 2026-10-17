import Foundation

public enum TextLayout {
    public static func wrap(_ text: String, maxWidth: CGFloat, measure: (String) -> CGFloat) -> [String] {
        if text.isEmpty { return [] }
        if maxWidth <= 0 { return [text] }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out: [String] = []
        for paragraph in normalized.components(separatedBy: "\n") {
            if paragraph.isEmpty {
                out.append("")
                continue
            }
            var line = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: true) {
                let word = String(word)
                if line.isEmpty {
                    line = placeWord(word, maxWidth: maxWidth, measure: measure, out: &out)
                } else {
                    let candidate = line + " " + word
                    if measure(candidate) <= maxWidth {
                        line = candidate
                    } else {
                        out.append(line)
                        line = placeWord(word, maxWidth: maxWidth, measure: measure, out: &out)
                    }
                }
            }
            if !line.isEmpty { out.append(line) }
        }
        return out
    }

    public static func ellipsize(_ text: String, maxWidth: CGFloat, measure: (String) -> CGFloat) -> String {
        if text.isEmpty || maxWidth <= 0 || measure(text) <= maxWidth { return text }
        let ellipsis = "…"
        var end = text.count
        while end > 0 && measure(String(text.prefix(end)) + ellipsis) > maxWidth {
            end -= 1
        }
        return end == 0 ? ellipsis : String(text.prefix(end)) + ellipsis
    }

    public static func fieldLineCount(
        _ text: String,
        maxWidth: CGFloat,
        minLines: Int,
        measure: (String) -> CGFloat
    ) -> Int {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return minLines }
        return max(minLines, wrap(text, maxWidth: maxWidth, measure: measure).count)
    }

    private static func placeWord(
        _ word: String,
        maxWidth: CGFloat,
        measure: (String) -> CGFloat,
        out: inout [String]
    ) -> String {
        if measure(word) <= maxWidth { return word }
        return breakLongWord(word, maxWidth: maxWidth, measure: measure, out: &out)
    }

    private static func breakLongWord(
        _ word: String,
        maxWidth: CGFloat,
        measure: (String) -> CGFloat,
        out: inout [String]
    ) -> String {
        var current = ""
        for character in word {
            let next = current + String(character)
            if current.isEmpty || measure(next) <= maxWidth {
                current = next
            } else {
                out.append(current)
                current = String(character)
            }
        }
        return current
    }
}
