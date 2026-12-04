import AppKit
import XCTest

@testable import DorsoCore

/// Exercises MenuBarManager's update paths without a window server by
/// building the menu via makeMenu() instead of setup().
@MainActor
final class MenuBarManagerHeadlessTests: XCTestCase {
    private func invoke(_ item: NSMenuItem) {
        guard let action = item.action, let target = item.target as? NSObject else {
            XCTFail("Menu item has no action or target")
            return
        }
        _ = target.perform(action, with: item)
    }

    private enum ItemIndex {
        static let status = 0
        static let enabled = 2
        static let resume = 3
        static let pause = 4
        static let desk = 5
        static let sitting = 6
        static let recalibrate = 7
    }

    func testUpdatesBeforeMenuExistsAreSafeNoOps() {
        let manager = MenuBarManager()
        manager.updateStatus(text: "ignored", icon: .good)
        manager.updateEnabledState(false)
        manager.updateRecalibrateEnabled(false)
        manager.updatePauseState(canPause: false, isTimedPause: true)
        manager.updateDeskEnabled(false)
        manager.updateShortcut(enabled: true, shortcut: .defaultShortcut)
        manager.updateSittingStatus(
            SittingDisplayState(
                isEnabled: true, presence: .unknown, canCount: false, cycleSeconds: 0,
                secondsUntilReminder: 2700, todaySeconds: 0, todayRestCount: 0, reminderDue: false))
    }

    func testSittingMenuShowsProgressAndActions() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        let sittingMenu = menu.items[ItemIndex.sitting].submenu!
        manager.updateSittingStatus(
            SittingDisplayState(
                isEnabled: true, presence: .present, canCount: true, cycleSeconds: 900,
                secondsUntilReminder: 1800, todaySeconds: 3600, todayLongestContinuousSeconds: 1800,
                todayRestCount: 2, reminderDue: false))

        XCTAssertTrue(sittingMenu.items[0].title.contains("00:15:00"))
        XCTAssertTrue(sittingMenu.items[1].title.contains("00:30:00"))
        XCTAssertTrue(sittingMenu.items[2].title.contains("01:00:00"))
        XCTAssertTrue(sittingMenu.items[3].title.contains("00:30:00"))
        XCTAssertTrue(sittingMenu.items[4].title.contains("2"))
        XCTAssertEqual(sittingMenu.items[5].title, L("sitting.menu.status.present"))
        XCTAssertEqual(sittingMenu.items[8].title, L("sitting.menu.startRest"))

        manager.updateSittingStatus(
            SittingDisplayState(
                isEnabled: true, isResting: true, presence: .present, canCount: true,
                cycleSeconds: 900, secondsUntilReminder: 1800, todaySeconds: 3600,
                todayRestCount: 2, reminderDue: false))
        XCTAssertEqual(sittingMenu.items[5].title, L("sitting.menu.status.resting"))
        XCTAssertEqual(sittingMenu.items[8].title, L("sitting.menu.endRest"))

        manager.updateSittingStatus(
            SittingDisplayState(
                isEnabled: true, isResting: true, restTargetRemainingSeconds: 125,
                presence: .present, canCount: true, cycleSeconds: 900,
                secondsUntilReminder: 1800, todaySeconds: 3600,
                todayRestCount: 2, reminderDue: false))
        XCTAssertEqual(sittingMenu.items[5].title, L("sitting.restTarget.remaining", "00:02:05"))
        manager.updateSittingStatus(
            SittingDisplayState(
                isEnabled: true, isResting: true, restTargetRemainingSeconds: 0,
                presence: .present, canCount: true, cycleSeconds: 900,
                secondsUntilReminder: 1800, todaySeconds: 3600,
                todayRestCount: 2, reminderDue: false))
        XCTAssertEqual(sittingMenu.items[5].title, L("sitting.restTarget.complete"))

        var confirmed = false
        var snoozed: TimeInterval?
        manager.onSittingConfirmRest = { confirmed = true }
        manager.onSittingSnooze = { snoozed = $0 }
        invoke(sittingMenu.items[8])
        invoke(sittingMenu.items[9])
        XCTAssertTrue(confirmed)
        XCTAssertEqual(snoozed, 5 * 60)
    }

    func testSittingMenuHandlesInvalidDurationWithoutCrashing() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        let sittingMenu = menu.items[ItemIndex.sitting].submenu!
        manager.updateSittingStatus(
            SittingDisplayState(
                isEnabled: true, presence: .unknown, canCount: false,
                cycleSeconds: 1e300, secondsUntilReminder: .infinity,
                todaySeconds: -.infinity, todayRestCount: 0, reminderDue: false))

        for item in sittingMenu.items.prefix(3) {
            XCTAssertTrue(item.title.contains("--:--:--"))
        }
    }

    func testUpdateStatusSetsStatusMenuItemTitle() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()

        manager.updateStatus(text: "Monitoring posture", icon: .good)

        XCTAssertEqual(menu.items[ItemIndex.status].title, "Monitoring posture")
    }

    func testUpdateEnabledStateTogglesMenuItemState() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()

        manager.updateEnabledState(false)
        XCTAssertEqual(menu.items[ItemIndex.enabled].state, .off)

        manager.updateEnabledState(true)
        XCTAssertEqual(menu.items[ItemIndex.enabled].state, .on)
    }

    func testUpdateRecalibrateEnabledTogglesItem() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()

        manager.updateRecalibrateEnabled(false)
        XCTAssertFalse(menu.items[ItemIndex.recalibrate].isEnabled)

        manager.updateRecalibrateEnabled(true)
        XCTAssertTrue(menu.items[ItemIndex.recalibrate].isEnabled)
    }

    func testPauseSubmenuOffersEachDuration() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()

        let durations = menu.items[ItemIndex.pause].submenu?.items.compactMap { $0.representedObject as? TimeInterval }
        XCTAssertEqual(durations, MenuBarManager.pauseDurations)
    }

    func testPauseMenuInvokesCallbackWithDuration() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        var received: TimeInterval?
        manager.onPause = { received = $0 }

        let submenu = menu.items[ItemIndex.pause].submenu!
        invoke(submenu.items[1])

        XCTAssertEqual(received, MenuBarManager.pauseDurations[1])
    }

    func testUpdatePauseStateTogglesPauseAndResumeItems() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        XCTAssertTrue(menu.items[ItemIndex.resume].isHidden)

        manager.updatePauseState(canPause: true, isTimedPause: true)
        XCTAssertTrue(menu.items[ItemIndex.pause].isEnabled)
        XCTAssertFalse(menu.items[ItemIndex.resume].isHidden)

        manager.updatePauseState(canPause: false, isTimedPause: false)
        XCTAssertFalse(menu.items[ItemIndex.pause].isEnabled)
        XCTAssertTrue(menu.items[ItemIndex.resume].isHidden)
    }

    func testDeskMenuHiddenWithFewerThanTwoDesks() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        manager.desksProvider = { ([(id: "a", name: "Home")], "a") }

        manager.refreshDesks()

        XCTAssertTrue(menu.items[ItemIndex.desk].isHidden)
    }

    func testDeskMenuListsDesksWithActiveChecked() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        manager.desksProvider = { ([(id: "a", name: "Home"), (id: "b", name: "Uni")], "b") }

        manager.refreshDesks()

        XCTAssertFalse(menu.items[ItemIndex.desk].isHidden)
        let items = menu.items[ItemIndex.desk].submenu!.items
        XCTAssertEqual(items.prefix(2).map(\.title), ["Home", "Uni"])
        XCTAssertEqual(items.prefix(2).map(\.state), [.off, .on])
        XCTAssertEqual(items.last?.title, L("menu.manageDesks"))
    }

    func testOpeningMenuRefreshesDesks() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        manager.desksProvider = { ([(id: "a", name: "Home"), (id: "b", name: "Uni")], "a") }

        manager.menuNeedsUpdate(menu)

        XCTAssertFalse(menu.items[ItemIndex.desk].isHidden)
    }

    func testSelectingDeskInvokesCallbackWithID() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        manager.desksProvider = { ([(id: "a", name: "Home"), (id: "b", name: "Uni")], "a") }
        manager.refreshDesks()
        var selected: String?
        manager.onSelectDesk = { selected = $0 }

        invoke(menu.items[ItemIndex.desk].submenu!.items[1])

        XCTAssertEqual(selected, "b")
    }

    func testDeskMenuDisabledWhileCalibrating() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()

        manager.updateDeskEnabled(false)
        XCTAssertFalse(menu.items[ItemIndex.desk].isEnabled)

        manager.updateDeskEnabled(true)
        XCTAssertTrue(menu.items[ItemIndex.desk].isEnabled)
    }

    func testUpdateShortcutAppliesAndClearsKeyEquivalent() {
        let manager = MenuBarManager()
        let menu = manager.makeMenu()
        let shortcut = KeyboardShortcut.defaultShortcut

        manager.updateShortcut(enabled: true, shortcut: shortcut)
        XCTAssertEqual(menu.items[ItemIndex.enabled].keyEquivalent, shortcut.keyCharacter)
        XCTAssertEqual(menu.items[ItemIndex.enabled].keyEquivalentModifierMask, shortcut.modifiers)

        manager.updateShortcut(enabled: false, shortcut: shortcut)
        XCTAssertEqual(menu.items[ItemIndex.enabled].keyEquivalent, "")
        XCTAssertEqual(menu.items[ItemIndex.enabled].keyEquivalentModifierMask, [])
    }

    func testEveryMenuBarIconResolvesToAnImage() {
        for icon in MenuBarIcon.allCases {
            XCTAssertNotNil(icon.image, "No image for \(icon)")
        }
    }

    func testEveryMenuBarIconTypeMapsToMatchingMenuBarIcon() {
        XCTAssertEqual(MenuBarIconType.good.menuBarIcon, .good)
        XCTAssertEqual(MenuBarIconType.bad.menuBarIcon, .bad)
        XCTAssertEqual(MenuBarIconType.away.menuBarIcon, .away)
        XCTAssertEqual(MenuBarIconType.paused.menuBarIcon, .paused)
        XCTAssertEqual(MenuBarIconType.calibrating.menuBarIcon, .calibrating)
    }
}
