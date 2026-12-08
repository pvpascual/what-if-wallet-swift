import Foundation
import Testing
@testable import WhatIfWallet

/// CSV mapping / quoting, date utils and currency formatting (TRD Sections 7.1 and 11).
struct FormattingTests {
    @Test(arguments: [
        ("plain", "plain"),
        ("has,comma", "\"has,comma\""),
        ("say \"hi\"", "\"say \"\"hi\"\"\""),
        ("line\nbreak", "\"line\nbreak\""),
        ("carriage\rreturn", "\"carriage\rreturn\""),
        ("", ""),
    ])
    func csvEscaping(input: String, expected: String) {
        #expect(CSVExporter.escape(input) == expected)
    }

    @Test func csvNilBecomesEmptyField() {
        #expect(CSVExporter.escape(nil) == "")
    }

    @Test func csvHeaderMatchesSpecColumns() {
        let csv = CSVExporter.csv(for: [])
        #expect(csv == "id,symbol,assetName,scenarioType,inputAmount,inputQuantity,referenceDate,referencePrice,"
            + "targetPrice,currentPriceAtSave,computedValue,gainLossAbs,gainLossPct,cagrPct,isFavorite,notes,createdAt\r\n")
    }

    @Test func dayStringRoundTripsInUTC() throws {
        let date = try #require(DateUtils.date(fromDayString: "2015-01-02"))
        #expect(DateUtils.dayString(date) == "2015-01-02")
        #expect(DateUtils.startOfDayUTC(date) == date)
        #expect(date.timeIntervalSince1970 == 1_420_156_800)
    }

    @Test func weekendDetection() throws {
        let saturday = try #require(DateUtils.date(fromDayString: "2015-01-03"))
        let friday = try #require(DateUtils.date(fromDayString: "2015-01-02"))
        #expect(DateUtils.isWeekend(saturday))
        #expect(!DateUtils.isWeekend(friday))
        #expect(DateUtils.addingDays(-1, to: saturday) == friday)
    }

    @Test func localPickToUTCDayKeepsCalendarDay() throws {
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // 11 PM on Jan 1 in Los Angeles is already Jan 2 in UTC.
        let lateEvening = try #require(losAngeles.date(from: DateComponents(year: 2021, month: 1, day: 1, hour: 23)))
        #expect(DateUtils.dayString(DateUtils.utcDay(fromLocal: lateEvening, calendar: losAngeles)) == "2021-01-01")
    }

    @Test func parseDecimalHandlesLocales() {
        let us = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        #expect(CurrencyFormat.parseDecimal("1,234.5", locale: us) == 1_234.5)
        #expect(CurrencyFormat.parseDecimal("1.234,5", locale: de) == 1_234.5)
        #expect(CurrencyFormat.parseDecimal("$100", locale: us) == 100)
        #expect(CurrencyFormat.parseDecimal("", locale: us) == nil)
        #expect(CurrencyFormat.parseDecimal("abc", locale: us) == nil)
        #expect(CurrencyFormat.parseDecimal("1.2.3", locale: us) == nil)
    }

    @Test func decimalPlaces() {
        #expect(CurrencyFormat.hasAtMostDecimalPlaces(10.12, 2))
        #expect(!CurrencyFormat.hasAtMostDecimalPlaces(10.123, 2))
        #expect(CurrencyFormat.hasAtMostDecimalPlaces(0.00000001, 8))
        #expect(!CurrencyFormat.hasAtMostDecimalPlaces(0.000000001, 8))
        #expect(!CurrencyFormat.hasAtMostDecimalPlaces(0.123456789, 8))
        #expect(CurrencyFormat.hasAtMostDecimalPlaces(1_234_567.89, 2))
    }

    @Test func signedFormattingShowsSign() {
        #expect(CurrencyFormat.signedPercent(12.5).hasPrefix("+"))
        #expect(CurrencyFormat.signedPercent(-3).hasPrefix("-"))
        #expect(CurrencyFormat.signedMoney(42).hasPrefix("+"))
        #expect(CurrencyFormat.signedMoney(-42).hasPrefix("-"))
    }

    @Test func backupDatesDecodeTimestampsAndDateOnlyStrings() throws {
        #expect(BackupFile.parseDate("2026-09-06T18:32:00Z") != nil)
        #expect(BackupFile.parseDate("2026-09-06T18:32:00.123Z") != nil)
        let dateOnly = try #require(BackupFile.parseDate("2015-01-01"))
        #expect(DateUtils.dayString(dateOnly) == "2015-01-01")
        #expect(BackupFile.parseDate("not a date") == nil)
    }

    @Test func backupNudgeRules() {
        let now = Date.now
        let old = now.addingTimeInterval(-15 * 86_400).timeIntervalSince1970
        let recent = now.addingTimeInterval(-86_400).timeIntervalSince1970
        #expect(!AppSettings.shouldShowBackupNudge(scenarioCount: 0, lastBackupAt: nil, dismissedAt: nil, now: now))
        #expect(AppSettings.shouldShowBackupNudge(scenarioCount: 1, lastBackupAt: nil, dismissedAt: nil, now: now))
        #expect(AppSettings.shouldShowBackupNudge(scenarioCount: 1, lastBackupAt: old, dismissedAt: nil, now: now))
        #expect(!AppSettings.shouldShowBackupNudge(scenarioCount: 1, lastBackupAt: recent, dismissedAt: nil, now: now))
        #expect(!AppSettings.shouldShowBackupNudge(scenarioCount: 1, lastBackupAt: old, dismissedAt: recent, now: now))
    }

    @Test func seedTickersLoadAndMatch() {
        #expect(!SeedTickers.all.isEmpty)
        let matches = SeedTickers.matching("btc", type: nil)
        #expect(matches.first?.providerID == "bitcoin")
        #expect(SeedTickers.matching("apple", type: .crypto).isEmpty)
    }
}
