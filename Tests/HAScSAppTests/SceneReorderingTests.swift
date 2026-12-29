import Foundation
import XCTest
import HAScSCore
@testable import HAScS

private final class TestCredentials: CredentialStorage {
    var value: Configuration?
    func read() throws -> Configuration? { value }
    func save(_ configuration: Configuration) throws { value = configuration }
}

private actor SceneTransport: HTTPTransport {
    private var requests: [URLRequest] = []
    let sceneCount: Int
    let unavailable: Set<String>

    init(sceneCount: Int = 3, unavailable: Set<String> = ["charlie"]) {
        self.sceneCount = sceneCount
        self.unavailable = unavailable
    }
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let names = ["charlie", "alpha", "beta", "delta", "echo", "foxtrot", "golf", "hotel", "india"]
        let objects: [[String: Any]] = request.httpMethod == "GET" ? names.prefix(sceneCount).map { name in
            ["entity_id": "scene.\(name)", "state": unavailable.contains(name) ? "unavailable" : "unknown", "attributes": [:]]
        } : []
        return (try JSONSerialization.data(withJSONObject: objects),
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    func captured() -> [URLRequest] { requests }
}

@MainActor
final class SceneReorderingTests: XCTestCase {
    private func fixture(sceneCount: Int = 3, unavailable: Set<String> = ["charlie"]) throws -> (SceneStore, UserDefaults, String, SceneTransport) {
        let suite = "io.bobuk.HAScS.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set([String: Int](), forKey: "sceneAssignments.v1")
        let storage = TestCredentials()
        storage.value = try Configuration(baseURL: XCTUnwrap(URL(string: "https://mock.invalid")), token: "fake")
        let repository = ConfigurationRepository(storage: storage, defaults: defaults) {
            XCTFail("Must not read legacy credentials")
            throw ConfigurationError.notFound
        }
        let transport = SceneTransport(sceneCount: sceneCount, unavailable: unavailable)
        return (SceneStore(defaults: defaults, configuration: repository, transport: transport), defaults, suite, transport)
    }

    func testSavePersistsAndRestoresAcrossStoreAndFetchOrder() async throws {
        let (store, defaults, suite, transport) = try fixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        store.beginReordering()
        XCTAssertTrue(store.moveScene("scene.beta", toPosition: 0))
        XCTAssertEqual(store.slots.map(\.id), ["scene.beta", "scene.alpha", "scene.charlie"])
        XCTAssertEqual(store.slots.map(\.number), [1, 2, 3])
        XCTAssertEqual(store.selectedNumber, 1)
        XCTAssertEqual(defaults.dictionary(forKey: "sceneAssignments.v1") as? [String: Int],
                       ["scene.alpha": 1, "scene.beta": 2, "scene.charlie": 3]) // draft only
        store.finishReordering(save: true)
        XCTAssertFalse(store.isReordering)
        let restored = SceneStore(defaults: defaults, configuration: store.configuration, transport: transport)
        await restored.refresh()
        XCTAssertEqual(restored.slots, store.slots)
        let activated = await restored.activate(number: 1)
        XCTAssertTrue(activated)
        let requests = await transport.captured()
        let post = try XCTUnwrap(requests.last)
        XCTAssertEqual(post.httpMethod, "POST")
        let body = try XCTUnwrap(post.httpBody)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: body), ["entity_id": "scene.beta"])
    }

    func testEditingBlocksActivationAndRefresh() async throws {
        let (store, defaults, suite, transport) = try fixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        store.beginReordering()
        for number in 1...9 {
            let activated = await store.activate(number: number)
            XCTAssertFalse(activated)
        }
        await store.refresh()
        let requests = await transport.captured()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.httpMethod, "GET")
        XCTAssertTrue(store.isReordering)
    }

    func testCancelAndClosingDiscardDraftWithoutSaving() async throws {
        let (store, defaults, suite, _) = try fixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        let original = store.slots
        let saved = defaults.dictionary(forKey: "sceneAssignments.v1") as? [String: Int]
        for closeInsteadOfCancel in [false, true] {
            store.beginReordering()
            store.moveScene("scene.charlie", toPosition: 0)
            if closeInsteadOfCancel { store.resetTransientState() }
            else { store.finishReordering(save: false) }
            XCTAssertFalse(store.isReordering)
            XCTAssertEqual(store.slots, original)
            XCTAssertEqual(defaults.dictionary(forKey: "sceneAssignments.v1") as? [String: Int], saved)
        }
    }

    func testKeyboardMovesUnavailableScenesAndStopsAtEdges() async throws {
        let (store, defaults, suite, _) = try fixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        XCTAssertFalse(store.moveScene("scene.beta", toPosition: 0)) // not in edit mode
        store.beginReordering()
        store.selectForReordering(3) // unavailable scenes can still be moved
        store.moveSelectedScene(.up)
        let atStart = store.slots
        store.moveSelectedScene(.left)
        XCTAssertEqual(store.slots, atStart)
        XCTAssertEqual(store.slots.first?.id, "scene.charlie")
        XCTAssertEqual(store.selectedNumber, 1)
        XCTAssertFalse(store.moveScene("scene.foreign", toPosition: 0))
        XCTAssertFalse(store.moveScene("scene.alpha", toPosition: 99))
        store.moveSelection(.right)
        XCTAssertEqual(store.selectedNumber, 2)
        store.finishReordering(save: true)
        XCTAssertEqual(store.selectedNumber, 2)
    }

    func testSelectionNavigatesRowsAndRetainsColumnWithoutSendingRequests() async throws {
        let (store, defaults, suite, transport) = try fixture(sceneCount: 9, unavailable: [])
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        store.moveSelection(.right) // 1 -> 2
        store.moveSelection(.down) // 2 -> 5
        XCTAssertEqual(store.selectedNumber, 5)
        store.moveSelection(.down) // 5 -> 8
        store.moveSelection(.down) // 8 -> 9, short final row
        XCTAssertEqual(store.selectedNumber, 9)
        store.moveSelection(.down) // bottom edge
        XCTAssertEqual(store.selectedNumber, 9)
        store.moveSelection(.up) // remember column 3
        XCTAssertEqual(store.selectedNumber, 8)
        store.moveSelection(.left) // reset to column 2
        store.moveSelection(.up) // 7 -> 4
        store.moveSelection(.up) // 4 -> 1, wide first tile
        XCTAssertEqual(store.selectedNumber, 1)
        store.moveSelection(.up) // top edge
        store.moveSelection(.down) // return to column 2
        XCTAssertEqual(store.selectedNumber, 4)
        let requests = await transport.captured()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.httpMethod, "GET")
    }

    func testShiftVerticalMovesKeepSelectedSceneAndCanBeUndone() async throws {
        let (store, defaults, suite, transport) = try fixture(sceneCount: 9, unavailable: [])
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        let original = store.slots
        store.beginReordering()
        store.selectForReordering(4)
        let selectedID = store.slots[3].id
        store.moveSelectedScene(.up)
        XCTAssertEqual(store.selectedNumber, 1)
        XCTAssertEqual(store.slots[0].id, selectedID)
        store.moveSelectedScene(.down)
        XCTAssertEqual(store.selectedNumber, 4)
        XCTAssertEqual(store.slots, original)
        store.moveSelectedScene(.down)
        XCTAssertEqual(store.selectedNumber, 7)
        XCTAssertEqual(store.slots[6].id, selectedID)
        store.finishReordering(save: false)
        XCTAssertEqual(store.slots, original)
        let requests = await transport.captured()
        XCTAssertEqual(requests.count, 1)
    }

    func testNormalNavigationSkipsUnavailableButEditingIncludesThem() async throws {
        let (store, defaults, suite, _) = try fixture(sceneCount: 9)
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        store.moveSelection(.down) // scene 3 is unavailable; nearest available is 4
        XCTAssertEqual(store.selectedNumber, 4)
        store.beginReordering()
        store.selectForReordering(1)
        store.moveSelection(.down)
        XCTAssertEqual(store.selectedNumber, 3)
    }

    func testDropMovesOneSceneToTheTargetWithoutActivation() async throws {
        let (store, defaults, suite, transport) = try fixture(sceneCount: 9)
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        let original = store.slots
        XCTAssertFalse(store.dropScenes([original[4].id], on: original[0].id)) // not in edit mode
        store.beginReordering()
        XCTAssertFalse(store.dropScenes([], on: original[0].id))
        XCTAssertFalse(store.dropScenes([original[4].id, original[5].id], on: original[0].id))
        XCTAssertFalse(store.dropScenes(["scene.foreign"], on: original[0].id))
        XCTAssertFalse(store.dropScenes([original[4].id], on: "scene.foreign"))
        XCTAssertEqual(store.slots, original)
        XCTAssertTrue(store.dropScenes([original[2].id], on: original[0].id)) // an unavailable scene
        XCTAssertFalse(original[2].scene.isAvailable)
        XCTAssertEqual(store.slots.map(\.id), [2, 0, 1, 3, 4, 5, 6, 7, 8].map { original[$0].id })
        XCTAssertEqual(store.slots.map(\.number), Array(1...9))
        XCTAssertEqual(store.selectedNumber, 1)
        store.finishReordering(save: true)
        // The first scene cannot run, so the normal selection goes to the next one.
        XCTAssertEqual(store.selectedNumber, 2)
        let requests = await transport.captured()
        XCTAssertEqual(requests.map(\.httpMethod), ["GET"])
    }

    func testUnavailableSceneCanBeSelectedOnlyWhileReordering() async throws {
        let (store, defaults, suite, transport) = try fixture(sceneCount: 9)
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        let unavailable = try XCTUnwrap(store.slots.first { !$0.scene.isAvailable }?.number)
        store.selectForReordering(unavailable)
        XCTAssertNotEqual(store.selectedNumber, unavailable)
        let activated = await store.activate(number: unavailable)
        XCTAssertFalse(activated)
        store.beginReordering()
        store.selectForReordering(unavailable)
        XCTAssertEqual(store.selectedNumber, unavailable)
        store.finishReordering(save: false)
        XCTAssertEqual(store.selectedNumber, 1)
        let requests = await transport.captured()
        XCTAssertEqual(requests.map(\.httpMethod), ["GET"])
    }

    func testConfigurationChangeDiscardsEditingState() async throws {
        let (store, defaults, suite, _) = try fixture()
        defer { defaults.removePersistentDomain(forName: suite) }
        await store.refresh()
        store.beginReordering()
        store.moveScene("scene.beta", toPosition: 0)
        store.invalidateConfiguration()
        XCTAssertFalse(store.isReordering)
        XCTAssertTrue(store.slots.isEmpty)
        await store.refresh()
        XCTAssertEqual(store.slots.first?.id, "scene.alpha")
    }
}
