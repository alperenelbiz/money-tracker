import Foundation

/// Amounts are kuruş in an `Int64` everywhere; text is only the edge.
/// Doubles drift (0,1 + 0,2 = 0,30000000000000004); whole kuruş cannot.
nonisolated enum Money {
    /// Reads what a person types: "1.234,56", "1234,5", "150", "12.50",
    /// "1.500 TL". Comma is the decimal mark; dots group thousands unless a
    /// single dot has one or two digits after it. nil for anything else,
    /// negative amounts and more than two decimals included.
    static func parse(_ text: String) -> Int64? {
        var body = text
            .replacingOccurrences(of: "TL", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "₺", with: "")
            .filter { !$0.isWhitespace }
        guard !body.isEmpty else { return nil }
        var fraction = ""
        if let comma = body.lastIndex(of: ",") {
            fraction = String(body[body.index(after: comma)...])
            body = String(body[..<comma])
            guard groupsAreThousands(body) else { return nil }
            body = body.replacingOccurrences(of: ".", with: "")
        } else if body.filter({ $0 == "." }).count == 1, let dot = body.firstIndex(of: "."),
                  (1...2).contains(body.distance(from: dot, to: body.endIndex) - 1) {
            fraction = String(body[body.index(after: dot)...])
            body = String(body[..<dot])
        } else if body.contains(".") {
            guard groupsAreThousands(body) else { return nil }
            body = body.replacingOccurrences(of: ".", with: "")
        }
        guard fraction.count <= 2, fraction.allSatisfy(\.isASCIIDigit),
              !body.isEmpty || !fraction.isEmpty, body.allSatisfy(\.isASCIIDigit),
              let whole = Int64(body.isEmpty ? "0" : body)
        else { return nil }
        let cents = Int64(fraction.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0
        let (scaled, overflow) = whole.multipliedReportingOverflow(by: 100)
        guard !overflow else { return nil }
        let (total, overflowAgain) = scaled.addingReportingOverflow(cents)
        guard !overflowAgain else { return nil }
        return total
    }

    /// "1.234" or "1.234.567": dots every three digits from the right.
    private static func groupsAreThousands(_ text: String) -> Bool {
        let groups = text.split(separator: ".", omittingEmptySubsequences: false)
        guard groups.count > 1 else { return true }
        return !groups[0].isEmpty && groups[0].count <= 3 && groups.dropFirst().allSatisfy { $0.count == 3 }
    }

    /// A number from the system's number pad, to the nearest kuruş. nil for
    /// anything negative, not finite or too large.
    static func kurus(_ value: Double) -> Int64? {
        guard value.isFinite, value >= 0, value < 1e15 else { return nil }
        return Int64((value * 100).rounded())
    }

    /// "1.234,56 TL"; `unit: false` drops the "TL".
    static func format(_ kurus: Int64, unit: Bool = true) -> String {
        let negative = kurus < 0
        let magnitude = kurus.magnitude
        let whole = String(magnitude / 100)
        var grouped = ""
        for (index, character) in whole.enumerated() {
            if index > 0 && (whole.count - index) % 3 == 0 { grouped.append(".") }
            grouped.append(character)
        }
        let text = "\(negative ? "−" : "")\(grouped),\(String(format: "%02d", Int(magnitude % 100)))"
        return unit ? "\(text) TL" : text
    }

    /// A result with its direction: "+1.234,56 TL", "−1.234,56 TL", "0,00 TL".
    static func signed(_ kurus: Int64, unit: Bool = true) -> String {
        kurus > 0 ? "+\(format(kurus, unit: unit))" : format(kurus, unit: unit)
    }

    /// The form's field shows what it will save: "1234,5" for 123450.
    static func editable(_ kurus: Int64) -> String {
        let whole = kurus / 100, cents = kurus % 100
        return cents == 0 ? "\(whole)" : "\(whole),\(String(format: "%02d", Int(cents)))"
    }
}

nonisolated private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
