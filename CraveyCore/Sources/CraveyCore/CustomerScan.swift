import Foundation

/// A small wrapper so the patterns below read the same as the Android app's.
struct Pattern {
    private let regex: NSRegularExpression
    private let whole: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false) {
        let options: NSRegularExpression.Options = ignoreCase ? [.caseInsensitive] : []
        // These patterns are fixed text in this file, so a bad one is a typo caught by the tests.
        regex = try! NSRegularExpression(pattern: pattern, options: options)
        whole = try! NSRegularExpression(pattern: "\\A(?:" + pattern + ")\\z", options: options)
    }

    private func groups(_ result: NSTextCheckingResult, in text: String) -> [String] {
        (0..<result.numberOfRanges).map { index in
            guard let range = Range(result.range(at: index), in: text) else { return "" }
            return String(text[range])
        }
    }

    private func span(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    /// The first match anywhere in the text. Index 0 is the whole match, then each group.
    func find(_ text: String) -> [String]? {
        regex.firstMatch(in: text, range: span(text)).map { groups($0, in: text) }
    }

    /// Where the first match starts and ends, counted in characters.
    func findRange(_ text: String) -> Range<Int>? {
        guard let result = regex.firstMatch(in: text, range: span(text)),
              let range = Range(result.range, in: text) else { return nil }
        let start = text.distance(from: text.startIndex, to: range.lowerBound)
        let end = text.distance(from: text.startIndex, to: range.upperBound)
        return start..<end
    }

    /// A match that covers the whole text, or nil.
    func matchEntire(_ text: String) -> [String]? {
        whole.firstMatch(in: text, range: span(text)).map { groups($0, in: text) }
    }

    func matches(_ text: String) -> Bool { matchEntire(text) != nil }

    func contains(_ text: String) -> Bool { regex.firstMatch(in: text, range: span(text)) != nil }

    func replacing(_ text: String, with replacement: String) -> String {
        regex.stringByReplacingMatches(in: text, range: span(text), withTemplate: replacement)
    }

    func split(_ text: String) -> [String] {
        var parts: [String] = []
        var cursor = text.startIndex
        for result in regex.matches(in: text, range: span(text)) {
            guard let range = Range(result.range, in: text) else { continue }
            parts.append(String(text[cursor..<range.lowerBound]))
            cursor = range.upperBound
        }
        parts.append(String(text[cursor...]))
        return parts
    }
}

/// One line of text the phone read from a photo, with its place in the picture (pixels, top-left origin).
public struct OcrLine: Equatable, Sendable {
    public var text: String
    public var left: Int
    public var top: Int
    public var right: Int
    public var bottom: Int

    public init(text: String, left: Int, top: Int, right: Int, bottom: Int) {
        self.text = text
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    public var centerY: Int { (top + bottom) / 2 }
    public var height: Int { bottom - top }

    /// Apple's text reader measures a line from the photo's bottom-left corner, in fractions of
    /// the photo. This turns that into pixels from the top-left, which is what the rules here use.
    public static func fromBottomLeftFractions(
        text: String, minX: Double, minY: Double, maxX: Double, maxY: Double, imageWidth: Double, imageHeight: Double
    ) -> OcrLine {
        OcrLine(
            text: text,
            left: Int(minX * imageWidth),
            top: Int((1 - maxY) * imageHeight),
            right: Int(maxX * imageWidth),
            bottom: Int((1 - minY) * imageHeight)
        )
    }
}

/// The four customer boxes on the Job page, plus the job number. Anything not found stays blank.
public struct ScannedCustomer: Equatable, Sendable {
    public var name: String
    public var address: String
    public var cityState: String
    public var phone: String
    /// The job number Cravey goes by: the end of the Serial # without its letter. Blank if no serial was read.
    public var workOrder: String

    public init(name: String = "", address: String = "", cityState: String = "", phone: String = "", workOrder: String = "") {
        self.name = name
        self.address = address
        self.cityState = cityState
        self.phone = phone
        self.workOrder = workOrder
    }

    public var hasCustomer: Bool {
        !name.isEmpty || !address.isEmpty || !cityState.isEmpty || !phone.isEmpty
    }

    public var isEmpty: Bool { !hasCustomer && workOrder.isEmpty }
}

/// Reads the customer block of a printed work order: the lines under "Owner Information:"
/// (name, street, city / state / zip) and the Phone(H) number. Phone(C), Phone(W), and Email
/// are ignored. Everything here works on text that is already on the phone. Nothing is sent
/// anywhere. The rules match the Android app's CustomerScan.
public enum CustomerScan {
    private static let ownerLabel = Pattern(#"^owner\s*\S*nform\S*\s*:?\s*(.*)$"#, ignoreCase: true)
    private static let homePhoneLabel = Pattern(#"^phone\s*\(\s*h\s*\)\s*:?\s*(.*)$"#, ignoreCase: true)
    private static let anyLabel = Pattern(#"^(phone\s*\(|e-?mail\b|responsibility)"#, ignoreCase: true)
    private static let zipTail = Pattern(#"[\s,]*\b\d{5}(?:-\d{4})?\s*$"#)
    private static let countryTail = Pattern(#"[\s,]*\b(?:USA|US|United States)\s*$"#, ignoreCase: true)
    private static let stateTail = Pattern(#"^(.*?)[,.\s]+([A-Za-z]{2})$"#)
    private static let stateZipTail = Pattern(#"\b[A-Za-z]{2}\s+\d{5}(?:-\d{4})?\s*$"#)
    private static let ownerAnywhere = Pattern(#"owner\s*\S*nform\S*"#, ignoreCase: true)
    private static let spaces = Pattern(#"\s+"#)
    private static let dashes = Pattern(#"[\-–—]"#)
    private static let serialLabel = Pattern(
        #"serial\s*(?:#|no\.?|num\.?|number)?\s*[:.;]?\s*([A-Za-z0-9]+(?:\s*[\-–—]\s*[A-Za-z0-9]+)+)"#,
        ignoreCase: true
    )
    private static let serialShape = Pattern(
        #"\b[A-Za-z]{2,4}\d{2,4}[A-Za-z]{2}\d{2}\s*[\-–—]\s*\d{3,7}[A-Za-z]{0,3}\b"#
    )
    private static let cityStateZipRow = Pattern(
        #"^([A-Za-z][A-Za-z .'\-]*?)\s*,\s*([A-Za-z]{2})\.?(?:\s+\d{5}(?:-\d{4})?)?$"#
    )
    private static let hasZip = Pattern(#"\d{5}(?:-\d{4})?$"#)
    private static let streetStart = Pattern(#"^(\d|P\.?\s?O\.?\s*Box\b)"#, ignoreCase: true)
    private static let phoneRow = Pattern(#"^\D*?(\(?\d{3}\)?[ .\-]?\d{3}[ .\-]?\d{4})\D*$"#)
    private static let otherPhoneLabel = Pattern(#"^phone\s*\(\s*[cw]\s*\)"#, ignoreCase: true)
    private static let nameRow = Pattern(#"^[A-Za-z][A-Za-z .,'&\-]*$"#)

    public static func parse(_ lines: [OcrLine]) -> ScannedCustomer {
        let upright = parseUpright(lines)
        guard looksSideways(lines) else { return upright }
        // A page photographed on its side. Read it both ways round and keep the fuller answer.
        var best = upright
        for readsUpward in [true, false] {
            let found = parseUpright(turned(lines, readsUpward: readsUpward))
            if score(found) > score(best) { best = found }
        }
        return best
    }

    private static func parseUpright(_ lines: [OcrLine]) -> ScannedCustomer {
        let everything = rows(lines)
        // Franklin and Clayton pages have their own labels. Cavco and loose pages follow.
        if let other = OtherWorkOrders.parse(everything) { return other }
        var customer = parseRows(ownerColumn(lines).map(rows) ?? everything)
        customer.workOrder = serialWorkOrder(everything)
        return customer
    }

    private static func score(_ found: ScannedCustomer) -> Int {
        [found.name, found.address, found.cityState, found.phone, found.workOrder].filter { !$0.isEmpty }.count
    }

    /// True when most lines of text are taller than they are wide, which means the page is on its side.
    private static func looksSideways(_ lines: [OcrLine]) -> Bool {
        let worded = lines.filter { $0.text.trimmingCharacters(in: .whitespaces).count >= 4 }
        if worded.count < 3 { return false }
        return worded.filter { $0.height > ($0.right - $0.left) }.count * 2 > worded.count
    }

    /// The same lines as if the photo had been turned upright. `readsUpward` is text running bottom to top.
    private static func turned(_ lines: [OcrLine], readsUpward: Bool) -> [OcrLine] {
        lines.map { line in
            readsUpward
                ? OcrLine(text: line.text, left: -line.bottom, top: line.left, right: -line.top, bottom: line.right)
                : OcrLine(text: line.text, left: line.top, top: -line.right, right: line.bottom, bottom: -line.left)
        }
    }

    /// On a photo of the whole page, Owner Information is the right-hand column, beside Plant,
    /// Dealer, and Ship To. Only the text under that label and in its column is the customer.
    /// Without this the dealer's name and town would be read as part of the same rows.
    /// Nil when the label isn't in the photo.
    private static func ownerColumn(_ lines: [OcrLine]) -> [OcrLine]? {
        guard let labelAt = lines.firstIndex(where: { ownerAnywhere.contains($0.text) }) else { return nil }
        let labelLine = lines[labelAt]
        guard let match = ownerAnywhere.findRange(labelLine.text) else { return nil }
        let length = max(labelLine.text.count, 1)
        let lineWidth = max(labelLine.right - labelLine.left, 1)
        let labelLeft = labelLine.left + lineWidth * match.lowerBound / length
        let labelWidth = max(lineWidth * (match.upperBound - match.lowerBound) / length, 1)
        var label = labelLine
        label.text = String(labelLine.text.dropFirst(match.lowerBound))
        label.left = labelLeft
        // A tilted photo shifts lower rows sideways, so allow one label-width of drift. The next
        // column over starts about two label-widths away.
        let floor = Double(labelLine.centerY) + Double(labelLine.height) * 0.4
        let below = lines.enumerated().filter { index, line in
            index != labelAt && Double(line.centerY) > floor && line.left >= labelLeft - labelWidth
        }.map(\.element)
        return [label] + below
    }

    /// The number the job goes by. It is not the "Work Order Number" on the page. It is the last
    /// part of the Serial #, after the dash, without the letter on the end:
    /// "CAV260GA26-72123A" gives "72123". A home built in two halves ("-72123AB") gives the same.
    public static func serialWorkOrder(_ rows: [String]) -> String {
        for row in rows {
            guard let serial = serialLabel.find(row)?[1] else { continue }
            let number = numberFromSerial(serial)
            if !number.isEmpty { return number }
        }
        // The label was cut off or misread, but something on the page is shaped like a serial.
        for row in rows {
            guard let serial = serialShape.find(row)?[0] else { continue }
            let number = numberFromSerial(serial)
            if !number.isEmpty { return number }
        }
        return ""
    }

    public static func numberFromSerial(_ serial: String) -> String {
        let trimmed = serial.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = (dashes.split(trimmed).last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = String(tail.prefix { $0.isASCII && $0.isNumber })
        let letters = tail.dropFirst(digits.count)
        if !(3...7).contains(digits.count) { return "" }
        if letters.count > 3 || letters.contains(where: { !$0.isLetter }) { return "" }
        return digits
    }

    /// Joins pieces that sit on the same printed row, left to right, so a label and its value
    /// read as one row even when the phone splits them apart.
    public static func rows(_ lines: [OcrLine]) -> [String] {
        let sorted = lines
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .enumerated()
            .sorted { left, right in
                // Lines at the same height keep the order they came in.
                left.element.centerY != right.element.centerY
                    ? left.element.centerY < right.element.centerY
                    : left.offset < right.offset
            }
            .map(\.element)
        var groups: [[OcrLine]] = []
        for line in sorted {
            if let anchor = groups.last?.first,
               Double(abs(line.centerY - anchor.centerY)) <= Double(max(anchor.height, line.height)) * 0.6 {
                groups[groups.count - 1].append(line)
            } else {
                groups.append([line])
            }
        }
        return groups.map { group in
            let joined = group.enumerated()
                .sorted { $0.element.left != $1.element.left ? $0.element.left < $1.element.left : $0.offset < $1.offset }
                .map { $0.element.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .joined(separator: " ")
            return spaces.replacing(joined, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public static func parseRows(_ rows: [String]) -> ScannedCustomer {
        let clean = rows.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let block = ownerBlock(clean)
        // No "Owner Information" label: an email printout, a text message, a handwritten note.
        if block.isEmpty { return looseParse(clean) }
        let (street, cityRow) = splitAddress(Array(block.dropFirst()))
        return ScannedCustomer(
            name: block.first ?? "",
            address: street,
            cityState: formatCityState(cityRow),
            phone: homePhoneNumber(clean)
        )
    }

    /// For photos with no "Owner Information" label. Finds the "City, ST ZIP" row, takes the
    /// row above it as the street and the row above that as the name when it looks like one,
    /// and takes the first phone number on its own row.
    private static func looseParse(_ rows: [String]) -> ScannedCustomer {
        func row(_ index: Int) -> String { rows.indices.contains(index) ? rows[index] : "" }
        let cityAt = cityRowIndex(rows)
        var name = ""
        var street = ""
        var cityState = ""
        if cityAt >= 0 {
            cityState = formatCityState(rows[cityAt])
            let above = row(cityAt - 1)
            let twoAbove = row(cityAt - 2)
            let threeAbove = row(cityAt - 3)
            if streetStart.contains(above) {
                street = above
                if looksLikeName(twoAbove) { name = twoAbove }
            } else if streetStart.contains(twoAbove) && above.count <= 12 {
                // "Apt 3" or "Lot 12" on its own row between the street and the town.
                street = "\(twoAbove), \(above)"
                if looksLikeName(threeAbove) { name = threeAbove }
            }
        }
        let phoneRows = cityAt >= 0 ? Array(rows.dropFirst(cityAt + 1)) + Array(rows.prefix(cityAt + 1)) : rows
        let labeled = homePhoneNumber(rows)
        return ScannedCustomer(
            name: name,
            address: street,
            cityState: cityState,
            phone: labeled.isEmpty ? anyPhone(phoneRows) : labeled
        )
    }

    /// The row that reads "City, ST" or "City, ST ZIP" with a real state. A ZIP makes it the favorite.
    private static func cityRowIndex(_ rows: [String]) -> Int {
        let candidates = rows.indices.filter { index in
            guard let match = cityStateZipRow.matchEntire(rows[index]) else { return false }
            return TownCheck.isStateAbbreviation(match[2])
        }
        if let withZip = candidates.first(where: { hasZip.contains(rows[$0]) }) { return withZip }
        if let afterStreet = candidates.first(where: { $0 > 0 && streetStart.contains(rows[$0 - 1]) }) { return afterStreet }
        return -1
    }

    private static func looksLikeName(_ row: String) -> Bool {
        if row.isEmpty || !nameRow.matches(row) { return false }
        let words = row.split(separator: " ").filter { !$0.isEmpty }
        if !(1...5).contains(words.count) { return false }
        // A sentence from the page is mostly lower case. A name has capitals.
        return words.filter { $0.first?.isUppercase == true }.count * 2 >= words.count
    }

    private static func anyPhone(_ rows: [String]) -> String {
        for row in rows {
            if otherPhoneLabel.contains(row) { continue }
            guard let digits = phoneRow.matchEntire(row)?[1] else { continue }
            return PhoneNumbers.filterTyped(digits).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    /// The rows between "Owner Information:" and the first phone / email label.
    private static func ownerBlock(_ rows: [String]) -> [String] {
        guard let at = rows.firstIndex(where: { ownerLabel.matches($0) }) else { return [] }
        let sameRow = (ownerLabel.matchEntire(rows[at])?[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let following = rows.dropFirst(at + 1).prefix { !anyLabel.contains($0) }
        return ([sameRow] + following).filter { !$0.isEmpty }
    }

    /// Street text and the raw city / state / zip row, from the rows after the name.
    private static func splitAddress(_ rows: [String]) -> (String, String) {
        guard let last = rows.last else { return ("", "") }
        if rows.count == 1 && last.filter({ $0 == "," }).count >= 2 {
            let commas = last.indices.filter { last[$0] == "," }
            let cut = commas[commas.count - 2]
            return (
                String(last[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines),
                String(last[last.index(after: cut)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        if looksLikeCityRow(last) {
            return (rows.dropLast().joined(separator: ", "), last)
        }
        return (rows.joined(separator: ", "), "")
    }

    private static func looksLikeCityRow(_ row: String) -> Bool {
        if row.first?.isNumber == true { return false }
        return row.contains(",") || stateZipTail.contains(row)
    }

    private static let edgeCommas = CharacterSet(charactersIn: ",").union(.whitespacesAndNewlines)
    private static let edgeCommasAndDots = CharacterSet(charactersIn: ",.").union(.whitespacesAndNewlines)

    /// "Douglas, GA 31533" and "Douglas GA" both become "Douglas, GA". The zip is not kept.
    public static func formatCityState(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "" }
        text = zipTail.replacing(text, with: "")
        text = countryTail.replacing(text, with: "")
        text = trimEnd(text, edgeCommas)
        guard let match = stateTail.find(text) else { return text }
        let city = trimEnd(match[1], edgeCommasAndDots)
        let state = match[2].uppercased()
        return city.isEmpty ? text : "\(city), \(state)"
    }

    /// Trims the listed characters off the end only, then any spaces off both ends.
    private static func trimEnd(_ text: String, _ set: CharacterSet) -> String {
        var scalars = Array(text.unicodeScalars)
        while let last = scalars.last, set.contains(last) { scalars.removeLast() }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Phone(H) number, whether it came on the label's row or the row right after it.
    private static func homePhoneNumber(_ rows: [String]) -> String {
        guard let at = rows.firstIndex(where: { homePhoneLabel.matches($0) }) else { return "" }
        var value = (homePhoneLabel.matchEntire(rows[at])?[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty, rows.indices.contains(at + 1) {
            let next = rows[at + 1]
            if !next.isEmpty && !anyLabel.contains(next) { value = next }
        }
        let filtered = PhoneNumbers.filterTyped(value).trimmingCharacters(in: .whitespacesAndNewlines)
        return filtered.filter(\.isNumber).count >= PhoneNumbers.minDigits ? filtered : ""
    }
}
