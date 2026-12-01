import Foundation
import Testing
@testable import MoneyTracker

/// The fixed "today" every test reads, so results never depend on the run date.
let testToday = Day(year: 2026, month: 9, day: 29)

func day(_ month: Int, _ day: Int, year: Int = 2026) -> Day { Day(year: year, month: month, day: day) }

/// A file from `Fixtures/`: `finance-sample.json` is a made-up workbook
/// export; `sample-export.json` is an improve.me habit file, the wrong format.
func fixtureData(_ name: String) throws -> Data {
    final class Marker {}
    let url = try #require(Bundle(for: Marker.self).url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}
