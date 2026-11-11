import Foundation

/// How well one address from a lookup agrees with what the technician typed. Best first.
public enum TownMatch: Int, Comparable, Sendable {
    /// In the right city and state, and the house number matches. Safe to navigate to.
    case exact = 0
    /// In the right city and state on the right street, but this house number was not found.
    case street = 1
    /// In the right city and state, but the street was not found there.
    case townOnly = 2
    /// Not in the typed city and state. A maps app would be sent to the wrong town.
    case elsewhere = 3

    public static func < (lhs: TownMatch, rhs: TownMatch) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Checks a looked-up address against the typed street and City and state, so
/// "486 Sheppard Ave" in Claxton, GA never turns into a Sheppard Ave in another town.
/// Works on the address text the lookup returned, for example
/// "486 Sheppard Ave, Quitman, GA 31639, USA" or
/// "486, Sheppard Avenue, Quitman, Brooks County, Georgia, 31639, United States".
/// The rules match the Android app's TownCheck.
public enum TownCheck {
    private static let leadingNumber = Pattern(#"^\s*(\d+)"#)
    private static let houseNumber = Pattern(#"^\s*\d+[A-Za-z]?\s+"#)
    private static let unitTail = Pattern(#"[,\s]+(apt|unit|lot|ste|suite|#)\.?\s*#?\s*\w+\s*$"#, ignoreCase: true)
    private static let notWord = Pattern(#"[^a-z0-9]+"#)

    public static func rate(street: String, cityState: String, placeAddress: String) -> TownMatch {
        let (city, state) = splitCityState(cityState)
        if city.isEmpty { return .elsewhere }
        let pieces = placeAddress.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cityMatches(city, pieces) || !stateMatches(state, pieces) { return .elsewhere }
        guard let number = leadingNumber.find(street)?[1] else { return .exact }
        if Pattern("(^|\\D)\(number)(\\D|$)").contains(placeAddress) { return .exact }
        return streetMatches(street, city, pieces) ? .street : .townOnly
    }

    /// True when the part of the looked-up address before the town names the typed street.
    /// "Ave" and "Avenue" count as the same, and so do "N" and "North".
    private static func streetMatches(_ street: String, _ city: String, _ pieces: [String]) -> Bool {
        let named = unitTail.replacing(houseNumber.replacing(street, with: ""), with: "")
        let wanted = streetWords(named)
        if wanted.isEmpty { return false }
        let town = squash(city)
        guard let townAt = pieces.firstIndex(where: { piece in
            let have = squash(piece)
            return have == town || have == "cityof\(town)" || have == "townof\(town)"
        }), townAt > 0 else { return false }
        let have = Set(pieces.prefix(townAt).flatMap(streetWords))
        return wanted.allSatisfy(have.contains)
    }

    /// The words that name a street, without "Ave", "Road", "N", and the like.
    private static func streetWords(_ text: String) -> [String] {
        notWord.split(text.lowercased()).filter { !$0.isEmpty && !streetFiller.contains($0) }
    }

    private static let streetFiller: Set<String> = [
        "ave", "avenue", "st", "street", "rd", "road", "dr", "drive", "ln", "lane", "hwy", "highway",
        "blvd", "boulevard", "ct", "court", "cir", "circle", "way", "pl", "place", "trl", "trail",
        "pkwy", "parkway", "ter", "terrace", "loop", "run", "path",
        "n", "s", "e", "w", "ne", "nw", "se", "sw", "north", "south", "east", "west",
        "northeast", "northwest", "southeast", "southwest",
        "apt", "unit", "lot", "ste", "suite",
    ]

    /// The best rating among several lookup results, with the index of the first result that earned it.
    public static func best(street: String, cityState: String, placeAddresses: [String]) -> (match: TownMatch, index: Int)? {
        var winner: (match: TownMatch, index: Int)?
        for (index, address) in placeAddresses.enumerated() {
            let rating = rate(street: street, cityState: cityState, placeAddress: address)
            if winner == nil || rating < winner!.match { winner = (rating, index) }
        }
        return winner
    }

    /// "Claxton, GA" gives ("Claxton", "GA"). "Claxton Ga" works too. A missing state gives "".
    public static func splitCityState(_ value: String) -> (city: String, state: String) {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix(",") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comma = text.lastIndex(of: ",") {
            return (
                String(text[..<comma]).trimmingCharacters(in: .whitespacesAndNewlines),
                String(text[text.index(after: comma)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        if let space = text.lastIndex(of: " "), space > text.startIndex {
            let tail = String(text[text.index(after: space)...])
            if tail.count == 2 && tail.allSatisfy(\.isLetter) {
                return (String(text[..<space]).trimmingCharacters(in: .whitespacesAndNewlines), tail)
            }
        }
        return (text, "")
    }

    private static func cityMatches(_ city: String, _ pieces: [String]) -> Bool {
        let wanted = squash(city)
        return pieces.contains { piece in
            let have = squash(piece)
            return have == wanted || have == "cityof\(wanted)" || have == "townof\(wanted)"
        }
    }

    private static func stateMatches(_ state: String, _ pieces: [String]) -> Bool {
        if state.isEmpty { return true }
        guard let abbreviation = abbreviationOf(state), let name = states[abbreviation] else {
            return pieces.contains { squash($0) == squash(state) }
        }
        let withZip = Pattern("^\(abbreviation)(\\s+\\d{5}(-\\d{4})?)?$", ignoreCase: true)
        return pieces.contains { piece in squash(piece) == squash(name) || withZip.matches(piece) }
    }

    public static func isStateAbbreviation(_ value: String) -> Bool {
        states[value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()] != nil
    }

    private static func abbreviationOf(_ state: String) -> String? {
        let upper = state.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if states[upper] != nil { return upper }
        return states.first { squash($0.value) == squash(state) }?.key
    }

    private static func squash(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static let states: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas",
        "CA": "California", "CO": "Colorado", "CT": "Connecticut", "DE": "Delaware",
        "DC": "District of Columbia", "FL": "Florida", "GA": "Georgia", "HI": "Hawaii",
        "ID": "Idaho", "IL": "Illinois", "IN": "Indiana", "IA": "Iowa",
        "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine",
        "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota",
        "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska",
        "NV": "Nevada", "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico",
        "NY": "New York", "NC": "North Carolina", "ND": "North Dakota", "OH": "Ohio",
        "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "RI": "Rhode Island",
        "SC": "South Carolina", "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas",
        "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington",
        "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming",
    ]
}
