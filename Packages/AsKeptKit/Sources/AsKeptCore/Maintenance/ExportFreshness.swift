/// Whether Now should mention that a copy has not been made for a long time.
/// The comparison is a number of civil days. It does not read a clock.
public enum ExportFreshness {
    public static let quietDays = 90

    /// True when the newer of the last copy and the day the record was created is at least 90 days ago.
    /// A record created today, with no copy yet, does not qualify.
    public static func needsACopyReminder(lastExport: CivilDate?, recordCreated: CivilDate, today: CivilDate) -> Bool {
        let anchor = lastExport ?? recordCreated
        return today.dayNumber - anchor.dayNumber >= quietDays
    }
}
