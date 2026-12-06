import Foundation
import Testing
@testable import AsKept

@Test func recordNamesFollowTheReadersLocale() {
    let english = Locale(identifier: "en")
    #expect(RecordOrder.ascending("Ābele", "Zebra", locale: english))
    #expect(RecordOrder.ascending("Room 2", "Room 10", locale: english))
    #expect(RecordOrder.ascending("apple", "Zebra", locale: english))

    let latvian = Locale(identifier: "lv")
    #expect(RecordOrder.ascending("Ābele", "Zebra", locale: latvian))
    #expect(RecordOrder.ascending("Čaula", "Zāle", locale: latvian))
}
