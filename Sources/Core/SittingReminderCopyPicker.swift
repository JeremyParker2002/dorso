import Foundation

struct SittingReminderCopyPicker {
    static let messageKeys = (1...6).map { "sitting.reminder.message.\($0)" }

    private var previousIndex: Int?

    mutating func nextKey() -> String {
        let candidates = Self.messageKeys.indices.filter { $0 != previousIndex }
        let index = candidates.randomElement() ?? 0
        previousIndex = index
        return Self.messageKeys[index]
    }
}
