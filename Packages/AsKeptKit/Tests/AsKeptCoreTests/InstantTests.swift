import AsKeptCore
import Foundation
import Testing

struct TimeZoneVector: Decodable {
    struct Case: Decodable {
        var instant: String
        var milliseconds: Int64
        var timeZone: String
        var civilDate: String?
    }
    var cases: [Case]
    var rejectedInstants: [String]
}

@Test func instantsMatchTheTimeZoneVectors() throws {
    let vector = try SpecVectors.load("time-zones.json", as: TimeZoneVector.self)
    for row in vector.cases {
        let instant = try #require(Instant(isoText: row.instant))
        #expect(instant.millisecondsSinceUnixEpoch == row.milliseconds, "\(row.instant)")
        #expect(instant.isoText == row.instant)
        let fromCount = try #require(Instant(millisecondsSinceUnixEpoch: row.milliseconds))
        #expect(fromCount == instant)

        let data = try JSONEncoder().encode(instant)
        #expect(data == Data("\"\(row.instant)\"".utf8))
        #expect(try JSONDecoder().decode(Instant.self, from: data) == instant)

        let clock: any Clock = FixedClock(instant)
        #expect(clock.now() == instant)

        #expect(instant.civilDate(inTimeZone: row.timeZone)?.isoText == row.civilDate, "\(row.instant) in \(row.timeZone)")
    }
    for text in vector.rejectedInstants {
        #expect(Instant(isoText: text) == nil, "\(text)")
    }
}
