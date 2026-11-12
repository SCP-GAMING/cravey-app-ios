import Foundation

/// Work orders from the other builders Cravey works for. Each one is a table of "Label: value"
/// boxes, so a value is the text right after its label on the same printed row. The Cavco
/// repair order is read by `CustomerScan` itself. The rules match the Android app's OtherWorkOrders.
///
/// Franklin "Authorization" page: the job number is in **VIN Number** ("ALFHJ-405-18448-ABC" is
/// job 18448), not "Work Order #". The customer is Retail Customer (printed last name first),
/// Physical Address, Physical City, and Cell Phone, or Home Phone when there is no cell. The
/// retailer and Ship To boxes on the left are the dealer and are never taken.
///
/// Clayton work order: the job number is the last five digits of **Serial Number**
/// ("SOU020813ALAB" is job 20813), not the "WO-" number, the Case #, or the Model Number. The
/// customer is the Service Contact (Account Name when that is blank), Current Address
/// ("street; city, ST zip"), and the Service Contact Number, then the (C) number, then the (H)
/// number. The Home Center boxes are the dealer and are never taken.
public enum OtherWorkOrders {
    private static let colon = #"\s*[:.;]?\s*"#
    private static let phonePattern = #"(\(?\d{3}\)?[ .\-]?\d{3}[ .\-]?\d{4})"#
    private static let serial = #"(\S*[A-Za-z0-9](?:\s?[\-–—]\s?[A-Za-z0-9]+)*)"#

    /// Nil when the page is neither a Franklin nor a Clayton work order.
    public static func parse(_ rows: [String]) -> ScannedCustomer? {
        let clean = rows.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if countMatching(clean, franklinSigns) >= 2 { return franklin(clean) }
        if countMatching(clean, claytonSigns) >= 2 { return clayton(clean) }
        return nil
    }

    private static func countMatching(_ rows: [String], _ signs: [Pattern]) -> Int {
        signs.filter { sign in rows.contains { sign.contains($0) } }.count
    }

    // MARK: Franklin

    private static let franklinSigns = [
        Pattern(#"\bvin\s*(?:number|no\b|#)"#, ignoreCase: true),
        Pattern(#"\bretail\s+customer\b(?!\s+initial)"#, ignoreCase: true),
        Pattern(#"\bphysical\s+address\b"#, ignoreCase: true),
        Pattern(#"\bphysical\s+city\b"#, ignoreCase: true),
        // The boxes on the dealer's side, for a photo where the phone missed the ones above.
        Pattern(#"\bfranklin\b"#, ignoreCase: true),
        Pattern(#"\bship\s+to\s+street\b"#, ignoreCase: true),
        Pattern(#"\bdate\s+of\s+mfg\b"#, ignoreCase: true),
        Pattern(#"\bcell\s+phone\b"#, ignoreCase: true),
    ]
    private static let vinLabel = Pattern(#"\bvin\s*(?:number|no\.?|#)?"# + colon + serial, ignoreCase: true)
    private static let vinShape = Pattern(#"\b([A-Za-z]{3,6}\s?-\s?\d{2,4}\s?-\s?\d{4,6}(?:\s?-\s?[A-Za-z]{1,4})?)\b"#)
    private static let retailCustomer = Pattern(#"\bretail\s+customer\b(?!\s+initial)"# + colon + #"(.+)$"#, ignoreCase: true)
    private static let physicalAddress = Pattern(#"\bphysical\s+address"# + colon + #"(.+)$"#, ignoreCase: true)
    private static let physicalCity = Pattern(
        #"\bphysical\s+city(?:\s*,?\s*state)?(?:\s*,?\s*zip)?"# + colon + #"(.+)$"#, ignoreCase: true
    )
    private static let cellPhone = Pattern(#"\bcell\s+phone"# + colon + #"(.*)$"#, ignoreCase: true)
    private static let homePhone = Pattern(#"\bhome\s+phone"# + colon + #"(.*)$"#, ignoreCase: true)
    private static let townAtEnd = Pattern(#"([A-Za-z][A-Za-z .'\-]*,\s*[A-Za-z]{2}\s+\d{5}(?:-\d{4})?)\s*$"#)
    private static let shipTo = Pattern(#"\bship\s+to\b"#, ignoreCase: true)
    private static let dateTime = Pattern(
        #"\d{1,2}/\d{1,2}/\d{2,4}(?:\s+\d{1,2}:\d{2}(?::\d{2})?(?:\s*[AP]M\b)?)?"#, ignoreCase: true
    )
    private static let streetAtEnd = Pattern(#"(\d{1,6}\s+[A-Za-z][A-Za-z0-9 .'#\-]*)$"#)
    private static let lastFirstAtEnd = Pattern(#"([A-Za-z][A-Za-z'\-]+\s*,\s*[A-Za-z][A-Za-z .'\-]*)$"#)

    /// The labelled boxes are used when the phone read them. When a label was missed, the page's
    /// shape fills in: the customer's town is the first "City, ST ZIP" that is not the Ship To
    /// row, the street is the row above it, and the name is the row above that.
    private static func franklin(_ rows: [String]) -> ScannedCustomer {
        var cityAt = rows.firstIndex { !value($0, physicalCity).isEmpty }
        var city = cityAt.map { value(rows[$0], physicalCity) } ?? ""
        if city.isEmpty {
            cityAt = rows.firstIndex { !shipTo.contains($0) && townAtEnd.contains($0) }
            if let cityAt { city = value(rows[cityAt], townAtEnd) }
        }
        var addressAt = rows.firstIndex { !value($0, physicalAddress).isEmpty }
        var address = addressAt.map { value(rows[$0], physicalAddress) } ?? ""
        if address.isEmpty, let cityAt, cityAt > 0 {
            let above = dateTime.replacing(rows[cityAt - 1], with: " ").trimmingCharacters(in: .whitespaces)
            address = value(above, streetAtEnd)
            addressAt = address.isEmpty ? nil : cityAt - 1
        }
        var name = first(rows, retailCustomer)
        if name.isEmpty, let addressAt, addressAt > 0 {
            name = value(rows[addressAt - 1], lastFirstAtEnd)
        }
        var vin = first(rows, vinLabel)
        if vin.isEmpty { vin = first(rows, vinShape) }
        var number = phoneAfter(rows, cellPhone)
        if number.isEmpty { number = phoneAfter(rows, homePhone) }
        return ScannedCustomer(
            name: firstNameFirst(name),
            address: address.trimmingCharacters(in: .whitespaces),
            cityState: CustomerScan.formatCityState(city),
            phone: phone(number),
            workOrder: lastFiveDigits(vin)
        )
    }

    /// "ADAMS, Autumn" becomes "Autumn Adams". A name with no comma is kept as printed.
    public static func firstNameFirst(_ printed: String) -> String {
        let parts = printed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let ordered = parts.count == 2 ? "\(parts[1]) \(parts[0])" : printed.trimmingCharacters(in: .whitespacesAndNewlines)
        return ordered.split(separator: " ").map { piece -> String in
            let word = String(piece)
            let letters = word.filter(\.isLetter)
            if letters.count > 1 && letters.allSatisfy(\.isUppercase) {
                let lower = word.lowercased()
                return lower.prefix(1).uppercased() + lower.dropFirst()
            }
            return word
        }.joined(separator: " ")
    }

    // MARK: Clayton

    private static let claytonSigns = [
        Pattern(#"\baccount\s+name\b"#, ignoreCase: true),
        Pattern(#"\bcurrent\s+address\b"#, ignoreCase: true),
        Pattern(#"\bservice\s+contact\b"#, ignoreCase: true),
        Pattern(#"\baccount\s+contact\s+number\b"#, ignoreCase: true),
        Pattern(#"\bhome\s+building\s+facility\b"#, ignoreCase: true),
    ]

    /// Where a value stops when another box follows it on the same printed row.
    private static let claytonStop =
        #"(?=\s*\b(?:service\s+contact|account\s+contact|account\s+name|current\s+address|home\s+center|"# +
        #"manufactured|sold\s+date|performed|created|sla\s+start|print\s+date|subject)\b|$)"#
    private static let serialNumber = Pattern(#"\bserial\s*(?:number|no\.?|#)"# + colon + serial, ignoreCase: true)
    private static let assetTag = Pattern(#"\basset"# + colon + serial, ignoreCase: true)
    // A label can lose its last letters to a fold, a stamp, or a pen mark, so a short form still counts.
    private static let serviceContact = Pattern(
        #"\bservice\s+conta\w*+(?!\s*(?:number|info))"# + colon + #"(.*?)"# + claytonStop, ignoreCase: true
    )
    private static let accountName = Pattern(#"\baccount\s+name"# + colon + #"(.*?)"# + claytonStop, ignoreCase: true)
    private static let currentAddress = Pattern(
        #"\bcurrent\b(?:\s+addr\w*+)?"# + colon + #"(.*?)"# + claytonStop, ignoreCase: true
    )
    private static let streetAndTown = Pattern(
        #"(\d{1,6}\s+[A-Za-z][^;:]*[;:]\s*[A-Za-z][A-Za-z .'\-]*,\s*[A-Za-z]{2}\s+\d{5}(?:-\d{4})?)"#
    )
    private static let homeCenter = Pattern(#"\bhome\s+center\b"#, ignoreCase: true)
    private static let serviceNumber = Pattern(#"\bservice\s+contact\s+number"# + colon + #"(.*)$"#, ignoreCase: true)
    private static let cellNumber = Pattern(
        #"\baccount\s+contact\s+number\s*\(\s*c\s*\)"# + colon + #"(.*)$"#, ignoreCase: true
    )
    private static let homeNumber = Pattern(
        #"\baccount\s+contact\s+number\s*\(\s*h\s*\)"# + colon + #"(.*)$"#, ignoreCase: true
    )

    private static func clayton(_ rows: [String]) -> ScannedCustomer {
        var printed = first(rows, currentAddress)
        if printed.isEmpty {
            // The label was missed. The customer's is the "street; town" row that isn't the Home Center's.
            printed = first(rows.filter { !homeCenter.contains($0) }, streetAndTown)
        }
        let (street, town) = splitStreetAndTown(printed)
        let contact = first(rows, serviceContact)
        var number = phoneAfter(rows, serviceNumber)
        if number.isEmpty { number = phoneAfter(rows, cellNumber) }
        if number.isEmpty { number = phoneAfter(rows, homeNumber) }
        return ScannedCustomer(
            name: firstNameFirst(contact.isEmpty ? first(rows, accountName) : contact),
            address: street,
            cityState: CustomerScan.formatCityState(town),
            phone: phone(number),
            workOrder: claytonJobNumber(rows)
        )
    }

    // A Clayton serial is letters, six digits, then letters: SOU020813ALAB.
    // The phone sometimes reads a zero in the digits as the letter O.
    private static let claytonSerial = Pattern(#"(?<![A-Za-z0-9])[A-Za-z]{2,4}([0-9Oo]{6})[A-Za-z]{2,5}(?![A-Za-z0-9])"#)
    private static let serialRest = Pattern(#"\bserial\s*(?:number|no\.?|#)"# + colon + #"(.*)$"#, ignoreCase: true)
    private static let assetRest = Pattern(#"\basset"# + colon + #"(.*)$"#, ignoreCase: true)

    /// The serial is printed twice: in the Serial Number box and after "Asset:" at the top of the
    /// page. A copy that has the full shape is trusted first, wherever it is, so one misread or
    /// split character in the box does not give a short number. Only when no copy has the full
    /// shape is the longest run of digits used.
    public static func claytonJobNumber(_ rows: [String]) -> String {
        let copies = [first(rows, serialRest), first(rows, assetRest)].filter { !$0.isEmpty }
        // Each copy as read, and with its first gap closed in case the serial was split in two.
        var tries: [String] = []
        for copy in copies {
            tries.append(copy)
            if let gap = copy.rangeOfCharacter(from: .whitespaces) {
                let rest = copy[gap.upperBound...].drop(while: { $0 == " " || $0 == "\t" })
                tries.append(String(copy[..<gap.lowerBound]) + rest)
            }
        }
        tries += rows
        for text in tries {
            guard let groups = claytonSerial.find(text), groups.count > 1 else { continue }
            let digits = groups[1].replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "o", with: "0")
            return String(digits.suffix(5))
        }
        let runs = [first(rows, serialNumber), first(rows, assetTag)].map(longestDigitRun)
        return lastFiveDigits(runs.max(by: { $0.count < $1.count }) ?? "")
    }

    private static func longestDigitRun(_ text: String) -> String {
        let all = digitRuns.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let found = all.compactMap { Range($0.range, in: text).map { String(text[$0]) } }
        return found.max(by: { $0.count < $1.count }) ?? ""
    }

    /// "129 Wheat Road; Alamo, GA 30411" is the street, then the town.
    public static func splitStreetAndTown(_ printed: String) -> (street: String, town: String) {
        let text = printed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return ("", "") }
        func cut(at index: String.Index) -> (String, String) {
            (
                String(text[..<index]).trimmingCharacters(in: .whitespaces),
                String(text[text.index(after: index)...]).trimmingCharacters(in: .whitespaces)
            )
        }
        // The phone sometimes reads the semicolon as a colon.
        if let mark = text.firstIndex(where: { $0 == ";" || $0 == ":" }), mark != text.startIndex {
            return cut(at: mark)
        }
        if let lastComma = text.lastIndex(of: ","),
           let before = text[..<lastComma].lastIndex(of: ","), before != text.startIndex {
            return cut(at: before)
        }
        return (text, "")
    }

    // MARK: Shared

    private static let digitRuns = try! NSRegularExpression(pattern: #"\d+"#)

    /// The job number from a VIN or serial: the last run of digits, and only its last five when
    /// it is longer. Letters after it are dropped. Fewer than three digits is not a job number.
    public static func lastFiveDigits(_ serial: String) -> String {
        let all = digitRuns.matches(in: serial, range: NSRange(serial.startIndex..., in: serial))
        guard let last = all.last, let range = Range(last.range, in: serial) else { return "" }
        let run = String(serial[range])
        if run.count < 3 { return "" }
        return String(run.suffix(5))
    }

    private static func value(_ row: String, _ label: Pattern) -> String {
        guard let groups = label.find(row), groups.count > 1 else { return "" }
        return groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func first(_ rows: [String], _ label: Pattern) -> String {
        for row in rows {
            let found = value(row, label)
            if !found.isEmpty { return found }
        }
        return ""
    }

    private static let phoneFirst = Pattern("^" + phonePattern)
    private static let phoneOnly = Pattern("^" + phonePattern + "$")

    /// The number in a phone box. `label` ends by capturing the rest of its row. The number has to
    /// come straight after the label, so a blank box never borrows the next box's number. When the
    /// label ends its row, the number may have been read as the row below.
    private static func phoneAfter(_ rows: [String], _ label: Pattern) -> String {
        for (index, row) in rows.enumerated() {
            guard let groups = label.find(row), groups.count > 1 else { continue }
            let rest = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if let hit = phoneFirst.find(rest) { return hit[1] }
            if rest.isEmpty, rows.indices.contains(index + 1),
               let hit = phoneOnly.find(rows[index + 1].trimmingCharacters(in: .whitespaces)) {
                return hit[1]
            }
        }
        return ""
    }

    /// Ten bare digits are shown as 478-304-2317. Anything already punctuated is kept.
    private static func phone(_ found: String) -> String {
        let text = PhoneNumbers.filterTyped(found).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count == 10 && text.allSatisfy(\.isNumber) {
            return "\(text.prefix(3))-\(text.dropFirst(3).prefix(3))-\(text.suffix(4))"
        }
        return text
    }
}
