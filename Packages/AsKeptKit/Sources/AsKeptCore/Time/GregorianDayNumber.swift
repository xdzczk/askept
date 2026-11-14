/// Day count for the proleptic Gregorian calendar.
///
/// Day 0 is 1970-01-01. The conversion is Howard Hinnant's public-domain
/// `days_from_civil` / `civil_from_days` algorithm. For years 1...9999 every
/// division in it has a non-negative dividend, so Swift's truncating division
/// matches the original C.
enum GregorianDayNumber {
    static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        var y = year
        let m = month
        if m <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    static func components(dayNumber z0: Int) -> (year: Int, month: Int, day: Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        var y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        if m <= 2 { y += 1 }
        return (y, m, d)
    }
}
