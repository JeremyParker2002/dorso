import XCTest

@testable import DorsoCore

final class SittingReminderCopyPickerTests: XCTestCase {
    func testPicksKnownMessagesWithoutImmediateRepeat() {
        var picker = SittingReminderCopyPicker()
        var previous: String?

        for _ in 0..<100 {
            let key = picker.nextKey()
            XCTAssertTrue(SittingReminderCopyPicker.messageKeys.contains(key))
            XCTAssertNotEqual(key, previous)
            previous = key
        }
    }
}
