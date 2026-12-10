import Foundation
import Testing

@testable import HueBar

@Suite(.serialized)
@MainActor
struct RowReorderTests {
    // MARK: - Drop slot

    @Test(arguments: [
        (dragged: "living-room", translation: 45.0, destination: String?.none),
        (dragged: "living-room", translation: 47.0, destination: "bedroom"),
        (dragged: "living-room", translation: 368.0, destination: "hallway"),
        (dragged: "office", translation: -47.0, destination: "kitchen"),
        (dragged: "office", translation: -45.0, destination: nil),
    ])
    func rowTakesTheSlotItWasDraggedMoreThanHalfwayInto(dragged: String, translation: Double, destination: String?) throws {
        // Arrange
        var reorder = try createTestContext(dragging: dragged).reorder

        // Act
        reorder.translation = CGFloat(translation)

        // Assert
        #expect(reorder.destinationId == destination)
    }

    @Test func rowStopsAtTheEndsOfTheList() throws {
        // Arrange
        var down = try createTestContext(dragging: "kitchen").reorder
        var up = try createTestContext(dragging: "kitchen").reorder

        // Act
        down.translation = 5000
        up.translation = -5000

        // Assert
        #expect(down.destinationId == "hallway")
        #expect(down.offset(for: "kitchen") == 2 * rowPitch)
        #expect(up.destinationId == "living-room")
        #expect(up.offset(for: "kitchen") == -2 * rowPitch)
    }

    // MARK: - Pinned rows

    @Test func unpinnedRowCannotMoveAbovePinnedRows() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "office", pinned: ["living-room", "bedroom"]).reorder

        // Act
        reorder.translation = -3 * rowPitch

        // Assert
        #expect(reorder.destinationId == "kitchen")
        #expect(reorder.offset(for: "office") == -rowPitch)
        #expect(reorder.offset(for: "bedroom") == 0)
    }

    @Test func pinnedRowCannotMoveBelowPinnedRows() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "living-room", pinned: ["living-room", "bedroom"]).reorder

        // Act
        reorder.translation = 3 * rowPitch

        // Assert
        #expect(reorder.destinationId == "bedroom")
        #expect(reorder.offset(for: "living-room") == rowPitch)
        #expect(reorder.offset(for: "kitchen") == 0)
    }

    // MARK: - Row offsets

    @Test func draggedRowFollowsThePointer() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "bedroom").reorder

        // Act
        reorder.translation = 130

        // Assert
        #expect(reorder.offset(for: "bedroom") == 130)
    }

    @Test func rowsBetweenSourceAndSlotMakeRoomWhenDraggingDown() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "bedroom").reorder

        // Act
        reorder.translation = 2 * rowPitch

        // Assert
        #expect(reorder.offset(for: "living-room") == 0)
        #expect(reorder.offset(for: "kitchen") == -rowPitch)
        #expect(reorder.offset(for: "office") == -rowPitch)
        #expect(reorder.offset(for: "hallway") == 0)
    }

    @Test func rowsBetweenSourceAndSlotMakeRoomWhenDraggingUp() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "office").reorder

        // Act
        reorder.translation = -2 * rowPitch

        // Assert
        #expect(reorder.offset(for: "living-room") == 0)
        #expect(reorder.offset(for: "bedroom") == rowPitch)
        #expect(reorder.offset(for: "kitchen") == rowPitch)
        #expect(reorder.offset(for: "hallway") == 0)
    }

    @Test func rowsOfOtherListsDoNotMove() throws {
        // Arrange
        var reorder = try createTestContext(dragging: "bedroom").reorder

        // Act
        reorder.translation = 2 * rowPitch

        // Assert
        #expect(reorder.offset(for: "upstairs-zone") == 0)
    }

    // MARK: - Drag start

    @Test func dragDoesNotStartBeforeRowHeightIsKnown() {
        // Act
        let reorder = RowReorder(draggedId: "bedroom", ids: roomIds, pinnedIds: [], rowPitch: 0)

        // Assert
        #expect(reorder == nil)
    }

    @Test func dragDoesNotStartForRowOutsideTheList() {
        // Act
        let reorder = RowReorder(draggedId: "upstairs-zone", ids: roomIds, pinnedIds: [], rowPitch: rowPitch)

        // Assert
        #expect(reorder == nil)
    }

    // MARK: - Drop

    @Test(arguments: [
        (dragged: "living-room", rows: 4.0, order: ["bedroom", "kitchen", "office", "hallway", "living-room"]),
        (dragged: "hallway", rows: -3.0, order: ["living-room", "hallway", "bedroom", "kitchen", "office"]),
        (dragged: "bedroom", rows: 1.0, order: ["living-room", "kitchen", "bedroom", "office", "hallway"]),
    ])
    func droppedRowLandsInItsSlot(dragged: String, rows: Double, order: [String]) throws {
        // Arrange
        let context = try createTestContext(dragging: dragged)
        defer { context.cleanUp() }
        var reorder = context.reorder
        var rooms = context.rooms
        reorder.translation = CGFloat(rows) * rowPitch
        let destinationId = try #require(reorder.destinationId)

        // Act
        context.orderManager.moveRoom(fromId: dragged, toId: destinationId, rooms: &rooms)

        // Assert
        #expect(rooms.map(\.id) == order)
    }

    // MARK: - Test context

    private let rowPitch: CGFloat = 92
    private let roomIds = ["living-room", "bedroom", "kitchen", "office", "hallway"]

    private struct TestContext {
        let reorder: RowReorder
        let rooms: [Room]
        let orderManager: RoomOrderManager
        let cleanUp: () -> Void
    }

    private func createTestContext(dragging draggedId: String, pinned: Set<String> = []) throws -> TestContext {
        let suiteName = "test-row-reorder"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        let reorder = try #require(
            RowReorder(draggedId: draggedId, ids: roomIds, pinnedIds: pinned, rowPitch: rowPitch)
        )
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
