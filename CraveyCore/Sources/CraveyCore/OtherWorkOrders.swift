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
    private static let serial = #"([A-Za-z0-9]+(?:\s?[\-–—]\s?[A-Za-z0-9]+)*)"#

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
    ]
    private static let vinLabel = Pattern(#"\bvin\s*(?:number|no\.?|#)?"# + colon + serial, ignoreCase: true)
    private static let retailCustomer = Pattern(#"\bretail\s+customer\b(?!\s+initial)"# + colon + #"(.+)$"#, ignoreCase: true)
    private static let physicalAddress = Pattern(#"\bphysical\s+address"# + colon + #"(.+)$"#, ignoreCase: true)
    private static let physicalCity = Pattern(
        #"\bphysical\s+city(?:\s*,?\s*state)?(?:\s*,?\s*zip)?"# + colon + #"(.+)$"#, ignoreCase: true
    )
    private static let cellPhone = Pattern(#"\bcell\s+phone"# + colon + phonePattern, ignoreCase: true)
    private static let homePhone = Pattern(#"\bhome\s+phone"# + colon + phonePattern, ignoreCase: true)

    private static func franklin(_ rows: [String]) -> ScannedCustomer {
        let cell = first(rows, cellPhone)
        return ScannedCustomer(
            name: firstNameFirst(first(rows, retailCustomer)),
            address: first(rows, physicalAddress),
            cityState: CustomerScan.formatCityState(first(rows, physicalCity)),
            phone: phone(cell.isEmpty ? first(rows, homePhone) : cell),
            workOrder: lastFiveDigits(first(rows, vinLabel))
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
    private static let serviceContact = Pattern(
        #"\bservice\s+contact\b(?!\s*(?:number|info))"# + colon + #"(.*?)"# + claytonStop, ignoreCase: true
    )
    private static let accountName = Pattern(#"\baccount\s+name"# + colon + #"(.*?)"# + claytonStop, ignoreCase: true)
    private static let currentAddress = Pattern(#"\bcurrent\s+address"# + colon + #"(.*?)"# + claytonStop, ignoreCase: true)
    private static let serviceNumber = Pattern(#"\bservice\s+contact\s+number"# + colon + phonePattern, ignoreCase: true)
    private static let cellNumber = Pattern(
        #"\baccount\s+contact\s+number\s*\(\s*c\s*\)"# + colon + phonePattern, ignoreCase: true
    )
    private static let homeNumber = Pattern(
        #"\baccount\s+contact\s+number\s*\(\s*h\s*\)"# + colon + phonePattern, ignoreCase: true
    )

    private static func clayton(_ rows: [String]) -> ScannedCustomer {
        let (street, town) = splitStreetAndTown(first(rows, currentAddress))
        let fromBox = first(rows, serialNumber)
        let contact = first(rows, serviceContact)
        var number = first(rows, serviceNumber)
        if number.isEmpty { number = first(rows, cellNumber) }
        if number.isEmpty { number = first(rows, homeNumber) }
        return ScannedCustomer(
            name: firstNameFirst(contact.isEmpty ? first(rows, accountName) : contact),
            address: street,
            cityState: CustomerScan.formatCityState(town),
            phone: phone(number),
            workOrder: lastFiveDigits(fromBox.isEmpty ? first(rows, assetTag) : fromBox)
        )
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

    private static func first(_ rows: [String], _ label: Pattern) -> String {
        for row in rows {
            guard let groups = label.find(row), groups.count > 1 else { continue }
            let value = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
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
