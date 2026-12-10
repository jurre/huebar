import Foundation
import Testing

@testable import HueBar

@Suite(.serialized)
@MainActor
struct RowReorderTests {
    // MARK: - Drop slot

    @Test(arguments: [
        (dragged: "living-room", pointerY: 85.0, destination: String?.none),
        (dragged: "living-room", pointerY: 87.0, destination: "bedroom"),
        (dragged: "living-room", pointerY: 240.0, destination: "kitchen"),
        (dragged: "living-room", pointerY: 299.0, destination: "kitchen"),
        (dragged: "living-room", pointerY: 301.0, destination: "office"),
        (dragged: "office", pointerY: 299.0, destination: "kitchen"),
        (dragged: "office", pointerY: 301.0, destination: nil),
    ])
    func rowTakesTheSlotNearestToThePointer(dragged: String, pointerY: Double, destination: String?) throws {
        // Arrange
        var reorder = try createTestContext(dragging: dragged).reorder

        // Act
        reorder.drag.pointerY = CGFloat(pointerY)

        // Assert
        #expect(reorder.destinationId == destination)
    }

    @Test func rowStopsAtTheEndsOfTheList() throws {
        // Arrange
        var down = try createTestContext(dragging: "kitchen").reorder
        var up = try createTestContext(dragging: "kitchen").reorder

        // Act
        down.drag.pointerY = 5000
        up.drag.pointerY = -5000

        // Assert
        #expect(down.destinationId == "hallway")
        #expect(down.offset(for: "kitchen") == 184)
        #expect(up.destinationId == "living-room")
        #expect(up.offset(for: "kitchen") == -184)
    }

    // MARK: - Pinned rows

    @Test func unpinnedRowCannotMoveAbovePinnedRows() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "office", pinned: ["living-room", "bedroom"]).reorder

        // Act
        reorder.drag.pointerY = 40

        // Assert
        #expect(reorder.destinationId == "kitchen")
        #expect(reorder.offset(for: "office") == -122)
        #expect(reorder.offset(for: "bedroom") == 0)
    }

    @Test func pinnedRowCannotMoveBelowPinnedRows() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "living-room", pinned: ["living-room", "bedroom"]).reorder

        // Act
        reorder.drag.pointerY = 440

        // Assert
        #expect(reorder.destinationId == "bedroom")
        #expect(reorder.offset(for: "living-room") == 92)
        #expect(reorder.offset(for: "kitchen") == 0)
    }

    // MARK: - Row offsets

    @Test func draggedRowKeepsThePointerWhereItTookTheRow() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "bedroom", grabOffset: 30).reorder

        // Act
        reorder.drag.pointerY = 250

        // Assert
        // Bedroom starts at 92, and the pointer stays 30 points below its top.
        #expect(reorder.offset(for: "bedroom") == 128)
    }

    @Test func rowsBetweenSourceAndSlotMoveUpByTheDraggedRowWhenDraggingDown() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "kitchen").reorder

        // Act
        reorder.drag.pointerY = 440

        // Assert
        #expect(reorder.offset(for: "living-room") == 0)
        #expect(reorder.offset(for: "bedroom") == 0)
        #expect(reorder.offset(for: "office") == -122)
        #expect(reorder.offset(for: "hallway") == -122)
    }

    @Test func rowsBetweenSourceAndSlotMoveDownByTheDraggedRowWhenDraggingUp() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "kitchen").reorder

        // Act
        reorder.drag.pointerY = 40

        // Assert
        #expect(reorder.offset(for: "living-room") == 122)
        #expect(reorder.offset(for: "bedroom") == 122)
        #expect(reorder.offset(for: "office") == 0)
        #expect(reorder.offset(for: "hallway") == 0)
    }

    @Test func rowsOfOtherListsDoNotMove() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "bedroom").reorder

        // Act
        reorder.drag.pointerY = 440

        // Assert
        #expect(reorder.offset(for: "upstairs-zone") == 0)
    }

    // MARK: - Drag start

    @Test func dragDoesNotStartBeforeAllRowsAreMeasured() {
        // Arrange
        let drag = RowDrag(rowId: "bedroom", grabOffset: 0, pointerY: 240)
        var measuredFrames = frames
        measuredFrames["kitchen"] = nil

        // Act
        let reorder = RowReorder(drag: drag, ids: roomIds, pinnedIds: [], frames: measuredFrames)

        // Assert
        #expect(reorder == nil)
    }

    @Test func dragDoesNotStartForRowOutsideTheList() {
        // Arrange
        let drag = RowDrag(rowId: "upstairs-zone", grabOffset: 0, pointerY: 240)

        // Act
        let reorder = RowReorder(drag: drag, ids: roomIds, pinnedIds: [], frames: frames)

        // Assert
        #expect(reorder == nil)
    }

    // MARK: - Drop

    @Test(arguments: [
        (dragged: "living-room", pointerY: 440.0, order: ["bedroom", "kitchen", "office", "hallway", "living-room"]),
        (dragged: "hallway", pointerY: 130.0, order: ["living-room", "hallway", "bedroom", "kitchen", "office"]),
        (dragged: "bedroom", pointerY: 240.0, order: ["living-room", "kitchen", "bedroom", "office", "hallway"]),
    ])
    func droppedRowLandsInItsSlot(dragged: String, pointerY: Double, order: [String]) throws {
        // Arrange
        let context = try createTestContext(dragging: dragged)
        defer { context.cleanUp() }
        var reorder = context.reorder
        var rooms = context.rooms
        reorder.drag.pointerY = CGFloat(pointerY)
        let destinationId = try #require(reorder.destinationId)

        // Act
        context.orderManager.moveRoom(fromId: dragged, toId: destinationId, rooms: &rooms)

        // Assert
        #expect(rooms.map(\.id) == order)
    }

    // MARK: - Test context

    private let roomIds = ["living-room", "bedroom", "kitchen", "office", "hallway"]
    /// Rows with 12 points between them. Kitchen is taller than the other rows.
    private let frames: [String: CGRect] = [
        "living-room": CGRect(x: 0, y: 0, width: 280, height: 80),
        "bedroom": CGRect(x: 0, y: 92, width: 280, height: 80),
        "kitchen": CGRect(x: 0, y: 184, width: 280, height: 110),
        "office": CGRect(x: 0, y: 306, width: 280, height: 80),
        "hallway": CGRect(x: 0, y: 398, width: 280, height: 80),
    ]

    private struct TestContext {
        /// A drag that has not moved the pointer yet.
        let reorder: RowReorder
        let rooms: [Room]
        let orderManager: RoomOrderManager
        let cleanUp: () -> Void
    }

    private func createTestContext(
        dragging draggedId: String, pinned: Set<String> = [], grabOffset: CGFloat = 0
    ) throws -> TestContext {
        let suiteName = "test-row-reorder"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let top = try #require(frames[draggedId]).minY
        let drag = RowDrag(rowId: draggedId, grabOffset: grabOffset, pointerY: top + grabOffset)
        let reorder = try #require(RowReorder(drag: drag, ids: roomIds, pinnedIds: pinned, frames: frames))
        let rooms = roomIds.map {
            Room(id: $0, metadata: GroupMetadata(name: $0, archetype: nil), services: [], children: [])
        }
        return TestContext(
            reorder: reorder,
            rooms: rooms,
            orderManager: RoomOrderManager(defaults: defaults),
            cleanUp: { defaults.removePersistentDomain(forName: suiteName) }
        )
    }
}
