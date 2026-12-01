import Foundation
import Testing
@testable import MoneyTracker

struct MoneyTests {
    @Test func readsTurkishAmounts() {
        #expect(Money.parse("1.234,56") == 123456)
        #expect(Money.parse("1234,5") == 123450)
        #expect(Money.parse("150") == 15000)
        #expect(Money.parse("0,99") == 99)
        #expect(Money.parse(",5") == 50)
        #expect(Money.parse("1.500 TL") == 150000)
        #expect(Money.parse(" 2 500 ₺") == 250000)
        #expect(Money.parse("1.234.567,8") == 123456780)
    }

    @Test func aSingleDotWithCentsIsTheDecimalMark() {
        #expect(Money.parse("12.50") == 1250)
        #expect(Money.parse("12.5") == 1250)
        #expect(Money.parse("1.500") == 150000)
    }

    @Test func refusesWhatIsNotAnAmount() {
        #expect(Money.parse("") == nil)
        #expect(Money.parse("abc") == nil)
        #expect(Money.parse("-5") == nil)
        #expect(Money.parse("1,234") == nil)
        #expect(Money.parse("12.34.5") == nil)
        #expect(Money.parse("1,2,3") == nil)
        #expect(Money.parse("99999999999999999999") == nil)
        #expect(Money.parse("92233720368547758,07") == Int64.max)
        #expect(Money.parse("92233720368547758,99") == nil, "the kuruş overflow too")
    }

    @Test func formatsWithThousandsAndKurus() {
        #expect(Money.format(123456) == "1.234,56 TL")
        #expect(Money.format(5) == "0,05 TL")
        #expect(Money.format(12345678) == "123.456,78 TL")
        #expect(Money.format(-100043) == "−1.000,43 TL")
        #expect(Money.format(100000, unit: false) == "1.000,00")
        #expect(Money.signed(123456) == "+1.234,56 TL")
        #expect(Money.signed(-123456) == "−1.234,56 TL")
        #expect(Money.signed(0, unit: false) == "0,00")
        #expect(Money.editable(123450) == "1234,50")
        #expect(Money.editable(15000) == "150")
    }

    @Test func kurusSumsDoNotDrift() {
        // As doubles, 0.1 + 0.2 is 0.30000000000000004.
        let parts = ["0,1", "0,2", "1000,10", "2000,20", "0,70"]
        #expect(parts.compactMap(Money.parse).reduce(0, +) == 300130)
    }

    @Test func numberPadValuesRoundToTheKurus() {
        #expect(Money.kurus(150) == 15000)
        #expect(Money.kurus(0.1 + 0.2) == 30)
        #expect(Money.kurus(1234.567) == 123457)
        #expect(Money.kurus(-1) == nil)
        #expect(Money.kurus(.infinity) == nil)
    }
}
