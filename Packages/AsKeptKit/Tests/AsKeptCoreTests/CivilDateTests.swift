import AsKeptCore
import Foundation
import Testing

struct DayNumberVector: Decodable {
    struct Epoch: Decodable {
        var date: String
        var dayNumber: Int
    }
    struct Row: Decodable {
        var date: String
        var dayNumber: Int
    }
    var epoch: Epoch
    var roundTrips: [Row]
}

struct DayShiftVector: Decodable {
    struct Shift: Decodable {
        var date: String
        var days: Int
        var result: String?
    }
    var shifts: [Shift]
}

struct MonthEndVector: Decodable {
    struct Shift: Decodable {
        var date: String
        var months: Int?
        var years: Int?
        var result: String?
    }
    var shifts: [Shift]
}

struct LeapYearVector: Decodable {
    struct February29: Decodable {
        var year: Int
        var accepted: Bool
    }
    var february29: [February29]
    var rejected: [String]
}

struct MonthDayVector: Decodable {
    var accepted: [String]
    var rejected: [String]
}

@Test func civilDatesRoundTripThroughDayNumbers() throws {
    let vector = try SpecVectors.load("day-numbers.json", as: DayNumberVector.self)
    let epoch = try #require(CivilDate(isoText: vector.epoch.date))
    #expect(epoch.dayNumber == vector.epoch.dayNumber)

    var byNumber: [Int: String] = [:]
    for row in vector.roundTrips {
        let date = try #require(CivilDate(isoText: row.date))
        #expect(date.dayNumber == row.dayNumber, "\(row.date)")
        #expect(date.isoText == row.date)
        let restored = try #require(CivilDate(dayNumber: row.dayNumber))
        #expect(restored == date)
        byNumber[row.dayNumber] = row.date

        let data = try JSONEncoder().encode(date)
        let decoded = try JSONDecoder().decode(CivilDate.self, from: data)
        #expect(decoded == date)
        #expect(data == Data("\"\(row.date)\"".utf8))
    }

    let byDate = vector.roundTrips.sorted {
        let left = CivilDate(isoText: $0.date)!
        let right = CivilDate(isoText: $1.date)!
        return left < right
    }
    let byDayNumber = vector.roundTrips.sorted { $0.dayNumber < $1.dayNumber }
    #expect(byDate.map(\.date) == byDayNumber.map(\.date))

    for row in vector.roundTrips {
        guard let next = byNumber[row.dayNumber + 1] else { continue }
        let date = try #require(CivilDate(isoText: row.date))
        #expect(date.adding(days: 1)?.isoText == next, "\(row.date) plus one day")
    }
}

@Test func civilDateDayShiftsMatchTheVectors() throws {
    let vector = try SpecVectors.load("day-shifts.json", as: DayShiftVector.self)
    for shift in vector.shifts {
        let date = try #require(CivilDate(isoText: shift.date))
        #expect(date.adding(days: shift.days)?.isoText == shift.result, "\(shift.date) + \(shift.days) days")
    }
}

@Test func civilDateMonthAndYearShiftsMatchTheVectors() throws {
    let vector = try SpecVectors.load("month-end.json", as: MonthEndVector.self)
    for shift in vector.shifts {
        let date = try #require(CivilDate(isoText: shift.date))
        let result: CivilDate?
        if let months = shift.months {
            result = date.adding(months: months)
        } else if let years = shift.years {
            result = date.adding(years: years)
        } else {
            Issue.record("\(shift.date) names neither months nor years")
            continue
        }
        #expect(result?.isoText == shift.result, "\(shift.date)")
    }
}

@Test func leapYearsAndRejectedCivilDatesMatchTheVectors() throws {
    let vector = try SpecVectors.load("leap-years.json", as: LeapYearVector.self)
    for row in vector.february29 {
        let date = CivilDate(year: row.year, month: 2, day: 29)
        #expect((date != nil) == row.accepted, "February 29 \(row.year)")
    }
    for text in vector.rejected {
        #expect(CivilDate(isoText: text) == nil, "\(text)")
    }
}

@Test func monthDaysMatchTheVectors() throws {
    let vector = try SpecVectors.load("month-days.json", as: MonthDayVector.self)
    for text in vector.accepted {
        let value = try #require(MonthDay(isoText: text))
        #expect(value.isoText == text)
        let data = try JSONEncoder().encode(value)
        #expect(data == Data("\"\(text)\"".utf8))
        #expect(try JSONDecoder().decode(MonthDay.self, from: data) == value)
    }
    for text in vector.rejected {
        #expect(MonthDay(isoText: text) == nil, "\(text)")
    }
}
