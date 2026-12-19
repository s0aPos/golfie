import Foundation

/// Columns the importer understands.
enum SimField: String, CaseIterable, Identifiable {
    case club, carry, total, offline, ballSpeed, clubSpeed, launch, spin, peak
    var id: String { rawValue }
    var label: String {
        switch self {
        case .club: "Club"
        case .carry: "Carry"
        case .total: "Total"
        case .offline: "Offline (L/R)"
        case .ballSpeed: "Ball speed"
        case .clubSpeed: "Club speed"
        case .launch: "Launch angle"
        case .spin: "Spin"
        case .peak: "Peak height"
        }
    }
    var required: Bool { self == .club || self == .carry || self == .offline }
    var isDistance: Bool { self == .carry || self == .total || self == .offline || self == .peak }
}

/// A CSV export reduced to a header row, an optional units row, and data rows.
struct SimTable {
    var headers: [String]
    var units: [String]
    var rows: [[String]]
    var source: String

    func unit(_ i: Int) -> String { i < units.count ? units[i] : "" }
}

/// One shot read from the file, distances in yards, offline + = right.
struct ParsedShot: Hashable {
    var club: String
    var carry: Double
    var offline: Double
    var total: Double?
    var ballSpeed: Double?
    var clubSpeed: Double?
    var launch: Double?
    var spin: Double?
    var peak: Double?
}

/// Reads launch-monitor CSV exports (Foresight, Uneekor, SkyTrak and similar) without a fixed schema:
/// finds the header row, auto-maps columns by name, and parses values like "12.3 L", "8R", "152.4 yds".
enum SimCSV {

    // MARK: Low-level CSV

    static func rows(_ text: String) -> [[String]] {
        let clean = text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let firstLines = clean.split(separator: "\n", omittingEmptySubsequences: true).prefix(10).joined(separator: "\n")
        let delimiter: Character = [",", ";", "\t"].max { a, b in
            firstLines.filter { $0 == a }.count < firstLines.filter { $0 == b }.count
        } ?? ","

        var out: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(clean)
        chars.append("\n")
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else { field.append(c) }
            } else if c == "\"" {
                inQuotes = true
            } else if c == delimiter {
                row.append(field.trimmingCharacters(in: .whitespaces)); field = ""
            } else if c == "\n" {
                row.append(field.trimmingCharacters(in: .whitespaces)); field = ""
                if row.contains(where: { !$0.isEmpty }) { out.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        return out
    }

    // MARK: Table detection

    static func read(_ text: String, fileName: String = "") -> SimTable? {
        let all = rows(text)
        guard !all.isEmpty else { return nil }
        // Header = first row (within the first 15) that has both a club column and a carry column.
        guard let hIdx = all.prefix(15).firstIndex(where: { r in
            let m = detectMapping(headers: r)
            return m[.club] != nil && m[.carry] != nil
        }) else { return nil }
        let headers = all[hIdx]
        var dataStart = hIdx + 1
        var units: [String] = []
        if dataStart < all.count, looksLikeUnitsRow(all[dataStart]) {
            units = all[dataStart]
            dataStart += 1
        }
        return SimTable(headers: headers, units: units, rows: Array(all.dropFirst(dataStart)),
                        source: detectSource(text: all.prefix(hIdx + 1).flatMap { $0 }.joined(separator: " "), fileName: fileName))
    }

    static func looksLikeUnitsRow(_ r: [String]) -> Bool {
        let unitWords: Set<String> = ["yds", "yd", "yards", "m", "meters", "metres", "mph", "km/h", "kph", "m/s", "deg", "°", "rpm", "ft", "feet", "s", "%", ""]
        let nonEmpty = r.filter { !$0.isEmpty }
        guard !nonEmpty.isEmpty else { return false }
        let hits = r.filter { unitWords.contains(strip($0).lowercased()) }.count
        return Double(hits) / Double(r.count) >= 0.6 && nonEmpty.allSatisfy { number($0) == nil }
    }

    static func detectSource(text: String, fileName: String) -> String {
        let s = (text + " " + fileName).lowercased()
        if s.contains("foresight") || s.contains("fsx") || s.contains("gcquad") || s.contains("gc3") { return "Foresight" }
        if s.contains("uneekor") || s.contains("eye mini") || s.contains("eyexo") || s.contains("refine") { return "Uneekor" }
        if s.contains("skytrak") { return "SkyTrak" }
        return "Launch monitor"
    }

    // MARK: Column mapping

    /// Lowercased header with bracketed units and punctuation removed: "Carry (yds)" → "carry".
    static func normalize(_ h: String) -> String {
        var s = h.lowercased()
        s = s.replacingOccurrences(of: "\\([^)]*\\)|\\[[^]]*\\]", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func has(_ s: String, _ words: [String]) -> Bool { words.contains { s.contains($0) } }

    static func detectMapping(headers: [String]) -> [SimField: Int] {
        let n = headers.map(normalize)
        var map: [SimField: Int] = [:]
        func pick(_ f: SimField, exact: [String], contains: [String] = [], excluding: [String] = []) {
            if let i = n.firstIndex(where: { exact.contains($0) }) { map[f] = i; return }
            if !contains.isEmpty, let i = n.firstIndex(where: { has($0, contains) && !has($0, excluding) }) { map[f] = i }
        }
        pick(.club, exact: ["club", "club type", "club name", "clubname", "club model", "clubs"],
             contains: ["club"], excluding: ["speed", "path", "face", "head", "angle", "attack", "loft"])
        pick(.carry, exact: ["carry", "carry distance", "carry dist", "carry yds", "carry yards", "carry m"],
             contains: ["carry"], excluding: ["side", "offline", "lateral", "dev", "height", "apex", "curve"])
        pick(.total, exact: ["total", "total distance", "total dist", "run total", "total yds"],
             contains: ["total"], excluding: ["side", "spin", "offline", "lateral", "dev", "deviation"])
        pick(.offline, exact: ["offline", "side", "lateral", "carry side", "side carry", "offline carry", "carry offline",
                               "deviation", "carry deviation", "carry lateral", "lateral carry", "side distance", "carry offline distance"],
             contains: ["offline", "side", "lateral", "deviation"], excluding: ["spin", "angle", "total"])
        if map[.offline] == nil {
            pick(.offline, exact: [], contains: ["offline", "side", "lateral", "deviation"], excluding: ["spin", "angle"])
        }
        pick(.ballSpeed, exact: ["ball speed", "ballspeed", "speed ball"], contains: ["ball speed", "ballspeed"])
        pick(.clubSpeed, exact: ["club speed", "clubspeed", "clubhead speed", "club head speed", "head speed"],
             contains: ["club speed", "clubhead speed", "club head speed", "head speed"])
        pick(.launch, exact: ["launch", "launch angle", "vla", "vertical launch", "launch v", "launch angle vertical"],
             contains: ["launch angle", "vla", "vertical launch"], excluding: ["horizontal", "hla", "direction"])
        pick(.spin, exact: ["spin", "total spin", "backspin", "back spin", "spin rate"],
             contains: ["total spin", "backspin", "back spin", "spin rate"], excluding: ["axis", "side"])
        pick(.peak, exact: ["peak", "height", "peak height", "apex", "max height", "apex height"],
             contains: ["peak height", "apex", "max height"])
        // A column can only feed one field.
        if let c = map[.carry], map[.total] == c { map[.total] = nil }
        if let c = map[.carry], map[.offline] == c { map[.offline] = nil }
        return map
    }

    /// True when the carry column is labelled in metres.
    static func detectMeters(_ t: SimTable, _ map: [SimField: Int]) -> Bool {
        guard let i = map[.carry] else { return false }
        let h = t.headers[i].lowercased()
        if h.contains("(m)") || h.contains("[m]") || h.contains(" m)") || h.contains("meter") || h.contains("metre") { return true }
        let u = strip(t.unit(i)).lowercased()
        return u == "m" || u == "meters" || u == "metres"
    }

    // MARK: Values

    private static func strip(_ s: String) -> String {
        s.trimmingCharacters(in: CharacterSet(charactersIn: " ()[]"))
    }

    /// Parses "152.4", "152.4 yds", "-3.2", "1,234", "12,5" (decimal comma).
    static func number(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s == "-" || s == "—" || s.lowercased() == "n/a" { return nil }
        if s.contains(","), !s.contains(".") {
            // "12,5" decimal comma vs "1,234" thousands: three digits after the comma means thousands.
            let parts = s.split(separator: ",")
            s = parts.count == 2 && parts[1].count == 3 ? parts.joined() : s.replacingOccurrences(of: ",", with: ".")
        } else {
            s = s.replacingOccurrences(of: ",", with: "")
        }
        guard let r = s.range(of: "[-+]?[0-9]*\\.?[0-9]+", options: .regularExpression) else { return nil }
        return Double(s[r])
    }

    /// Offline value with optional L/R marker. Left is negative.
    static func lateral(_ raw: String) -> Double? {
        guard let v = number(raw) else { return nil }
        let letters = raw.uppercased().filter(\.isLetter)
        if letters.hasPrefix("L") || letters.hasSuffix("L") || letters.contains("LEFT") { return -abs(v) }
        if letters.hasPrefix("R") || letters.hasSuffix("R") || letters.contains("RIGHT") { return abs(v) }
        return v
    }

    static func isSummaryRow(_ club: String) -> Bool {
        let c = club.lowercased()
        return ["average", "avg", "mean", "std", "dev", "consistency", "min", "max", "median", "total", "session"].contains { c.hasPrefix($0) }
    }

    // MARK: Extraction

    static let metersToYards = 1.0936133

    static func extract(_ t: SimTable, mapping m: [SimField: Int], meters: Bool, flipLR: Bool) -> (shots: [ParsedShot], skipped: Int) {
        guard let ci = m[.club], let ki = m[.carry], let oi = m[.offline] else { return ([], t.rows.count) }
        let k = meters ? metersToYards : 1
        func cell(_ r: [String], _ f: SimField) -> String? { m[f].flatMap { $0 < r.count ? r[$0] : nil } }
        var shots: [ParsedShot] = []
        var skipped = 0
        for r in t.rows {
            guard ci < r.count, ki < r.count, oi < r.count else { skipped += 1; continue }
            let clubRaw = r[ci]
            guard !clubRaw.isEmpty, !isSummaryRow(clubRaw),
                  let carry = number(r[ki]), carry > 0,
                  var off = lateral(r[oi]) else { skipped += 1; continue }
            if flipLR { off = -off }
            shots.append(ParsedShot(
                club: normalizeClub(clubRaw),
                carry: carry * k,
                offline: off * k,
                total: cell(r, .total).flatMap(number).map { $0 * k },
                ballSpeed: cell(r, .ballSpeed).flatMap(number),
                clubSpeed: cell(r, .clubSpeed).flatMap(number),
                launch: cell(r, .launch).flatMap(number),
                spin: cell(r, .spin).flatMap(number),
                peak: cell(r, .peak).flatMap(number).map { $0 * k }))
        }
        return (shots, skipped)
    }

    // MARK: Club names

    private static func grab(_ s: String, _ pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "^" + pattern + "$"),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        for g in 1..<m.numberOfRanges {
            if let r = Range(m.range(at: g), in: s) { return String(s[r]) }
        }
        return ""
    }

    /// Maps the many spellings sims use ("7i", "I7", "7-Iron", "DR", "3W", "4H", "Pitching Wedge", "56°") onto Golfie's bag names.
    static func normalizeClub(_ raw: String) -> String {
        let s = raw.lowercased().replacingOccurrences(of: "[^a-z0-9°]", with: "", options: .regularExpression)
        if ["dr", "d", "drv", "1w", "w1"].contains(s) || s.hasPrefix("driver") { return "Driver" }
        if s == "pt" || s.hasPrefix("putter") { return "Putter" }
        if ["pw", "p", "pitchingwedge", "pitching", "wp"].contains(s) { return "PW" }
        if ["gw", "aw", "uw", "gapwedge", "approachwedge", "gap", "approach", "wa", "wg"].contains(s) { return "GW" }
        if ["sw", "sandwedge", "sand", "ws"].contains(s) { return "SW" }
        if ["lw", "lobwedge", "lob", "wl"].contains(s) { return "LW" }
        if let n = grab(s, "([1-9]|1[01])(?:w|wood|fw|fairway)") ?? grab(s, "(?:w|wood|fw)([1-9]|1[01])") { return "\(n) Wood" }
        if let n = grab(s, "([1-9])(?:h|hy|hyb|hybrid|u|ut|utility)") ?? grab(s, "(?:h|hy|hybrid|u|ut)([1-9])") { return "\(n) Hybrid" }
        if let n = grab(s, "([1-9])(?:i|iron)") ?? grab(s, "(?:i|iron)([1-9])") { return "\(n) Iron" }
        if let n = grab(s, "([4-6][0-9])(?:°|deg|degree)?(?:w|wedge)?") ?? grab(s, "(?:w|wedge)([4-6][0-9])°?") { return "\(n)° Wedge" }
        return raw.trimmingCharacters(in: .whitespaces).capitalized
    }

    /// Bag order for display: Driver → woods → hybrids → irons → wedges → anything else.
    static func sortKey(_ club: String) -> Double {
        if let i = ClubNames.defaultBag.firstIndex(of: club) {
            if club.hasSuffix("Wood") || club.hasSuffix("Hybrid") || club.hasSuffix("Iron") { /* fall through to numeric */ } else {
                return club == "Driver" ? 0 : 400 + Double(i)
            }
        }
        let n = Double(club.split(separator: " ").first.flatMap { Int($0.filter(\.isNumber)) } ?? 0)
        if club.hasSuffix("Wood") { return 100 + n }
        if club.hasSuffix("Hybrid") { return 200 + n }
        if club.hasSuffix("Iron") { return 300 + n }
        if club.hasSuffix("Wedge") { return 409.5 + n / 100 }   // between PW and GW
        return 900
    }
}

/// Standard bag names, used to sort sim clubs in bag order.
enum ClubNames {
    static let defaultBag = ["Driver", "3 Wood", "5 Wood", "4 Hybrid", "5 Iron", "6 Iron", "7 Iron",
                             "8 Iron", "9 Iron", "PW", "GW", "SW", "LW", "Putter"]
}
