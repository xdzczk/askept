import AsKeptCore
import Foundation
import Testing

struct PartialDateVector: Decodable {
    struct Accepted: Decodable {
        var text: String
        var precision: String
        var earliest: String
        var latest: String
        var timelineKey: [Int]
    }
    var accepted: [Accepted]
    var rejected: [String]
}

struct TimelineOrderVector: Decodable {
    var texts: [String]
    var expectedOrder: [String]
}

@Test func partialDatesKeepPrecisionAndBounds() throws {
    let vector = try SpecVectors.load("partial-dates.json", as: PartialDateVector.self)
    for row in vector.accepted {
        let date = try #require(PartialDate(isoText: row.text))
        #expect(date.isoText == row.text)
        #expect(date.precision.rawValue == row.precision, "\(row.text)")
        #expect(date.earliest.isoText == row.earliest, "\(row.text)")
        #expect(date.latest.isoText == row.latest, "\(row.text)")
        #expect(
            [date.timelineKey.year, date.timelineKey.month, date.timelineKey.day] == row.timelineKey,
            "\(row.text)"
        )

        let data = try JSONEncoder().encode(date)
        #expect(data == Data("\"\(row.text)\"".utf8))
        let decoded = try JSONDecoder().decode(PartialDate.self, from: data)
        #expect(decoded == date)
        #expect(decoded.precision == date.precision)
    }
    for text in vector.rejected {
        #expect(PartialDate(isoText: text) == nil, "\(text)")
    }
}

@Test func timelineOrderMatchesByteOrder() throws {
    let vector = try SpecVectors.load("timeline-order.json", as: TimelineOrderVector.self)
    var keyed: [(String, PartialDate.TimelineKey)] = []
    for text in vector.texts {
        let date = try #require(PartialDate(isoText: text))
        keyed.append((text, date.timelineKey))
    }
    let orderedByKey = keyed.sorted { $0.1 < $1.1 }.map(\.0)
    #expect(orderedByKey == vector.expectedOrder)
    #expect(utf8Sorted(vector.texts) == vector.expectedOrder)
}
