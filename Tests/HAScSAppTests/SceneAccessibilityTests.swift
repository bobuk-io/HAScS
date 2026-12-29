import AppKit
import XCTest
import HAScSCore
@testable import HAScS

/// What VoiceOver gets from the hosted panel, and what its actions do.
@MainActor final class SceneAccessibilityTests: XCTestCase {
    private func fixture(_ state: SceneFocusPreset.State, _ count: SceneFocusPreset.Count = .nine) async throws -> SceneFocusFixture {
        try await SceneFocusFixture(SceneFocusPreset(count: count, state: state, theme: .light))
    }

    func testTilesNameTheirSceneNumberAndAvailability() async throws {
        for count in SceneFocusPreset.Count.allCases {
            let fixture = try await fixture(.unavailableOrdinary, count)
            defer { fixture.close() }
            let tiles = try fixture.tiles()
            XCTAssertEqual(tiles.map(\.label), fixture.store.slots.map {
                $0.scene.isAvailable ? L("\($0.scene.name), scene \($0.number)") : L("\($0.scene.name), scene \($0.number), unavailable")
            })
            XCTAssertEqual(tiles.filter { !$0.isEnabled }.compactMap(\.number), [4])
            XCTAssertTrue(tiles.allSatisfy { $0.help == L("Run scene") })
        }
    }

    func testSelectedStateFollowsTheStore() async throws {
        let fixture = try await fixture(.idleFirst)
        defer { fixture.close() }
        for (direction, expected) in [(SceneGridDirection.right, 2), (.down, 5), (.down, 8), (.down, 9), (.up, 8)] {
            fixture.store.moveSelection(direction)
            fixture.settle()
            XCTAssertEqual(try fixture.tiles().filter(\.isSelected).compactMap(\.number), [expected])
        }
        XCTAssertEqual(fixture.session.transport.posts.count, 0)
    }

    /// The outline is decoration: the tiles are the only elements of the grid.
    func testOutlineAddsNoElement() async throws {
        var labels: [[String]] = []
        for state in [SceneFocusPreset.State.idleFirst, .idleOrdinary] {
            let fixture = try await fixture(state)
            defer { fixture.close() }
            labels.append(SceneTileElement.all(in: fixture.host).map(\.label))
        }
        XCTAssertEqual(labels[0], labels[1])
    }

    func testReorderActionsMoveTheSceneAndItsSelectionWithoutActivation() async throws {
        let fixture = try await fixture(.reorderUnavailableOrdinary)
        defer { fixture.close() }
        let original = fixture.store.slots.map(\.id), moved = original[3]
        let earlier = L("Move earlier"), later = L("Move later")
        XCTAssertTrue(try fixture.tiles().allSatisfy { $0.isEnabled && Set($0.actions.map(\.name)).isSuperset(of: [earlier, later]) })

        try fixture.tile(4).perform(earlier)
        fixture.settle()
        XCTAssertEqual(fixture.store.slots[2].id, moved)
        XCTAssertEqual(fixture.store.selectedNumber, 3)
        XCTAssertTrue(try fixture.tile(3).isSelected)
        XCTAssertTrue(try fixture.tile(3).label.hasSuffix(L("\("Reading"), scene \(3), unavailable")))

        try fixture.tile(3).perform(later)
        fixture.settle()
        XCTAssertEqual(fixture.store.slots.map(\.id), original)
        XCTAssertEqual(fixture.store.selectedNumber, 4)

        // The ends stay where they are.
        try fixture.tile(1).perform(earlier)
        try fixture.tile(9).perform(later)
        XCTAssertEqual(fixture.store.slots.map(\.id), original)
        XCTAssertEqual(fixture.session.transport.posts.count, 0)
        XCTAssertTrue(fixture.store.isReordering)
    }

    func testPressSelectsWhileReorderingAndNeverActivates() async throws {
        let fixture = try await fixture(.reorderUnavailableFirst)
        defer { fixture.close() }
        for number in [6, 1] {
            try fixture.tile(number).press()
            fixture.settle()
            XCTAssertEqual(fixture.store.selectedNumber, number)
            XCTAssertEqual(try fixture.tiles().filter(\.isSelected).compactMap(\.number), [number])
        }
        XCTAssertEqual(fixture.session.transport.posts.count, 0)
    }

    func testPressActivatesOnlyAnAvailableSceneOnce() async throws {
        let fixture = try await fixture(.unavailableOrdinary)
        defer { fixture.close() }
        try fixture.tile(4).press()
        fixture.settle()
        XCTAssertEqual(fixture.session.transport.posts.count, 0)
        try fixture.tile(5).press()
        for _ in 0..<100 where fixture.store.successName == nil { try await Task.sleep(for: .milliseconds(10)) }
        let posts = fixture.session.transport.posts
        XCTAssertEqual(posts.count, 1)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: XCTUnwrap(posts.first?.httpBody)),
                       ["entity_id": fixture.store.slots[4].id])
    }

    /// The confirmation speaks about the request, and no tile says that its scene is on.
    func testConfirmationIsAboutTheRequestNotTheDevices() async throws {
        let fixture = try await fixture(.successOrdinary)
        defer { fixture.close() }
        let labels = SceneTileElement.all(in: fixture.host).flatMap { [$0.label, $0.value("accessibilityValue") as? String ?? ""] }
        XCTAssertTrue(labels.contains { $0.contains(L("Activation request sent")) }, "\(labels)")
        XCTAssertEqual(try fixture.tile(4).label, L("\("Reading"), scene \(4)"))
        XCTAssertEqual(fixture.session.transport.posts.count, 1)
    }
}
