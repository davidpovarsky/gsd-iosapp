import Foundation
import Observation
import SwiftUI
import TaskVisualizationKit
import XCTest
@testable import GSDWorkspaceCalendarConsumer

@MainActor
final class GSDWorkspaceCalendarPreferencesTests: XCTestCase {
    func testCalendarSurvivesFreshStoreAndKeepsExistingPresentation() throws {
        let (defaults, name) = fixture()
        defer { defaults.removePersistentDomain(forName: name) }
        let scope = GSDTaskWorkspacePresentationScope(account: .guest, rootTaskIDs: ["task-b", "task-a"])
        let expected = presentation()
        let first = GSDTaskWorkspacePresentationStore(defaults: defaults)
        XCTAssertTrue(first.save(expected, for: scope))
        XCTAssertEqual(first.state(for: scope), expected)

        let reopened = GSDTaskWorkspacePresentationStore(defaults: defaults)
        reopened.load(scope)
        XCTAssertEqual(reopened.state(for: scope), expected)
        let anotherAccount = GSDTaskWorkspacePresentationScope(account: .account("another"), rootTaskIDs: scope.rootTaskIDs)
        let anotherSelection = GSDTaskWorkspacePresentationScope(account: .guest, rootTaskIDs: [])
        reopened.load(anotherAccount)
        reopened.load(anotherSelection)
        XCTAssertEqual(reopened.state(for: anotherAccount), .init())
        XCTAssertEqual(reopened.state(for: anotherSelection), .init())
    }

    func testCalendarSharesLiveBindingsAndRejectsStaleIdentityWrite() async {
        let (defaults, name) = fixture()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = GSDTaskWorkspacePresentationStore(defaults: defaults)
        let identity = CalendarFixtureIdentity()
        let inline = GSDTaskWorkspacePresentationSession(store: store)
        let expanded = GSDTaskWorkspacePresentationSession(store: store)
        for view in [inline, expanded] {
            view.connect(identityOwner: ObjectIdentifier(identity), rootTaskIDs: nil) { identity.account }
        }
        let original = presentation()
        inline.binding.wrappedValue = original
        XCTAssertEqual(expanded.binding.wrappedValue.calendarPresentation, original.calendarPresentation)
        let expired = expanded.binding
        identity.account = .account("second-account")
        expired.wrappedValue = .init()
        let guest = GSDTaskWorkspacePresentationScope(account: .guest, rootTaskIDs: nil)
        XCTAssertEqual(store.state(for: guest), original)

        await Task.yield()
        let second = GSDTaskWorkspacePresentationScope(account: .account("second-account"), rootTaskIDs: nil)
        XCTAssertEqual(inline.binding.wrappedValue, .init())
        var next = original
        next.calendarPresentation.span = .month
        inline.binding.wrappedValue = next
        XCTAssertEqual(expanded.binding.wrappedValue.calendarPresentation, next.calendarPresentation)
        XCTAssertEqual(store.state(for: guest), original)
        XCTAssertEqual(store.state(for: second), next)
        inline.disconnect()
        expanded.disconnect()
    }

    func testLegacyRecordDefaultsAndInvalidCalendarDatesAreNormalized() {
        let (defaults, name) = fixture()
        defer { defaults.removePersistentDomain(forName: name) }
        let scope = GSDTaskWorkspacePresentationScope(account: .guest, rootTaskIDs: nil)
        let legacy = #"{"version":1,"state":{"collapsedLaneIDs":["legacy-lane"],"timelineViewport":{"zoom":3}}}"#
        defaults.set(Data(legacy.utf8), forKey: scope.storageKey)
        let store = GSDTaskWorkspacePresentationStore(defaults: defaults)
        store.load(scope)
        XCTAssertEqual(store.state(for: scope).calendarPresentation, .init())
        XCTAssertEqual(store.state(for: scope).collapsedLaneIDs, ["legacy-lane"])
        XCTAssertEqual(store.state(for: scope).timelineViewport.zoom, 3)
        var unsafe = presentation()
        unsafe.calendarPresentation.visibleDate = Date(timeIntervalSinceReferenceDate: .nan)
        unsafe.calendarPresentation.selectedDate = Date.distantFuture.addingTimeInterval(1)
        XCTAssertTrue(store.save(unsafe, for: scope))
        let retained = store.state(for: scope).calendarPresentation
        XCTAssertEqual(retained.displayMode, .calendar)
        XCTAssertEqual(retained.span, .week)
        XCTAssertNil(retained.visibleDate)
        XCTAssertNil(retained.selectedDate)
    }

    private func fixture() -> (UserDefaults, String) {
        let name = "GSDWorkspaceCalendarFixture-" + UUID().uuidString
        return (UserDefaults(suiteName: name)!, name)
    }

    private func presentation() -> TaskWorkspacePresentationState {
        let visible = Date(timeIntervalSince1970: 1_800_000_000)
        return .init(collapsedLaneIDs: ["hidden-lane"],
                     timelineViewport: .init(zoom: 2, centerDate: visible),
                     calendarPresentation: .init(displayMode: .calendar, span: .week,
                         visibleDate: visible, selectedDate: visible.addingTimeInterval(86_400)))
    }
}

@MainActor @Observable
private final class CalendarFixtureIdentity {
    var account: GSDTaskWorkspacePresentationAccount? = .guest
}
