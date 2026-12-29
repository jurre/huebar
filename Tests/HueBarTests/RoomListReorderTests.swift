import AppKit
import SwiftUI
import Testing
@testable import HueBar

@Suite("Room list reordering", .serialized)
@MainActor
struct RoomListReorderTests {
    // Replacing a live HotkeyManager crashes in its deinit, so every test shares one.
    private static let hotkeyManager = HotkeyManager()

    @Test func draggingARoomOntoALowerRoomMovesItThere() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let livingRoom = try context.center(of: "Living room, on")
        let kitchen = try context.center(of: "Kitchen, off")

        // Act
        context.drag(from: livingRoom, to: kitchen)

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Bedroom", "Kitchen", "Living room"])
    }

    @Test func draggingARoomOntoAHigherRoomMovesItThere() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let kitchen = try context.center(of: "Kitchen, off")
        let livingRoom = try context.center(of: "Living room, on")

        // Act
        context.drag(from: kitchen, to: livingRoom)

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Kitchen", "Living room", "Bedroom"])
    }

    @Test func draggingACardEdgeReordersLikeDraggingItsName() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let livingRoom = try context.frame(of: "Living room, on")
        let bedroom = try context.frame(of: "Bedroom, off")
        // The card pads its content by 14pt, so 7pt left of the name is card background.
        let cardEdge = CGPoint(x: livingRoom.minX - 7, y: livingRoom.midY)

        // Act
        context.drag(from: cardEdge, to: CGPoint(x: cardEdge.x, y: bedroom.midY))

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Bedroom", "Living room", "Kitchen"])
    }

    @Test func draggingTheCardEdgeOfAnUnlitRoomReordersToo() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let bedroom = try context.frame(of: "Bedroom, off")
        let kitchen = try context.frame(of: "Kitchen, off")
        // Unlit rooms draw an interactive glass card, which handles presses on its own.
        let cardEdge = CGPoint(x: bedroom.minX - 7, y: bedroom.midY)

        // Act
        context.drag(from: cardEdge, to: CGPoint(x: cardEdge.x, y: kitchen.midY))

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Living room", "Kitchen", "Bedroom"])
    }

    @Test func draggingAZoneReordersTheZones() throws {
        // Arrange
        let context = try createTestContext(zones: ["Upstairs", "Downstairs"])
        defer { context.cleanUp() }
        let upstairs = try context.center(of: "Upstairs, off")
        let downstairs = try context.center(of: "Downstairs, off")

        // Act
        context.drag(from: upstairs, to: downstairs)

        // Assert
        #expect(context.client.zones.map(\.name) == ["Downstairs", "Upstairs"])
        #expect(context.client.rooms.map(\.name) == ["Living room", "Bedroom", "Kitchen"])
    }

    @Test func unpinnedRoomCannotBeDraggedAboveThePinnedRoom() throws {
        // Arrange
        let context = try createTestContext(pinned: "Living room")
        defer { context.cleanUp() }
        let kitchen = try context.center(of: "Kitchen, off")
        let livingRoom = try context.center(of: "Living room, on")
        let bedroom = try context.center(of: "Bedroom, off")

        // Act
        context.press(at: kitchen)
        context.move(from: kitchen, to: livingRoom)
        let heldKitchen = try context.center(of: "Kitchen, off")
        context.release(at: livingRoom)

        // Assert
        // The held row stops in the first slot below the pinned room, where Bedroom was.
        #expect(abs(heldKitchen.y - bedroom.y) < 2)
        #expect(context.client.rooms.map(\.name) == ["Living room", "Kitchen", "Bedroom"])
    }

    @Test func draggingARoomOfTheSecondBridgeReordersThatBridge() throws {
        // Arrange
        let context = try createTestContext(secondBridgeRooms: ["Garage", "Attic"])
        defer { context.cleanUp() }
        let secondClient = try #require(context.secondClient)
        let attic = try context.center(of: "Attic, off")
        let garage = try context.center(of: "Garage, off")

        // Act
        context.drag(from: attic, to: garage)

        // Assert
        #expect(secondClient.rooms.map(\.name) == ["Attic", "Garage"])
        #expect(context.client.rooms.map(\.name) == ["Living room", "Bedroom", "Kitchen"])
    }

    @Test func eachSectionReordersItsOwnRowsWhenTwoConnectionsShareRoomIds() throws {
        // Arrange
        // A bridge that is added by discovery and again by address has two connections,
        // and both list rooms with the same ids. The names differ here to tell the rows apart.
        let context = try createTestContext(
            rooms: ["Bedroom", "Kitchen", "Office"], secondBridgeRooms: ["Garage", "Attic"]
        )
        defer { context.cleanUp() }
        let secondClient = try #require(context.secondClient)
        secondClient.rooms = zip(secondClient.rooms, context.client.rooms).map { room, twin in
            Room(id: twin.id, metadata: room.metadata, services: room.services, children: room.children)
        }
        context.settle()

        // Act
        context.drag(from: try context.center(of: "Bedroom, off"), to: try context.center(of: "Kitchen, off"))
        context.settle()
        let bedroom = try context.center(of: "Bedroom, off")
        let garage = try context.center(of: "Garage, off")
        let attic = try context.center(of: "Attic, off")
        context.press(at: garage)
        context.move(from: garage, to: attic)
        context.settle()
        let bedroomDuringDrag = try context.center(of: "Bedroom, off")
        context.release(at: attic)

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Kitchen", "Bedroom", "Office"])
        #expect(secondClient.rooms.map(\.name) == ["Attic", "Garage"])
        // Garage has the id of Bedroom, and Bedroom is in the other section.
        #expect(abs(bedroomDuringDrag.y - bedroom.y) < 1)
    }

    @Test func rowsReturnToTheirSlotsWhenTheHeldRoomDisappears() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let kitchen = try context.center(of: "Kitchen, off")
        let bedroom = try context.center(of: "Bedroom, off")
        let rowPitch = try context.center(of: "Living room, on").y - bedroom.y
        context.press(at: kitchen)
        context.move(from: kitchen, to: bedroom)

        // Act
        // The bridge reports that the held room was deleted.
        context.client.rooms.removeAll { $0.name == "Kitchen" }
        context.settle()

        // Assert
        // The shorter list moves in the window, so compare Bedroom with the row above it.
        let gapAfter = try context.center(of: "Living room, on").y - context.center(of: "Bedroom, off").y
        context.release(at: bedroom)
        #expect(abs(gapAfter - rowPitch) < 2)
    }

    @Test func draggingARoomPastTallerRoomsDropsItOnTheRoomUnderThePointer() throws {
        // Arrange
        // A long name wraps, so its row is taller than the others.
        let context = try createTestContext(rooms: [
            "Living room", "West Main Reception Meeting Room", "East Main Reception Meeting Room", "Kitchen", "Office",
        ])
        defer { context.cleanUp() }
        let livingRoom = try context.center(of: "Living room, on")
        let kitchen = try context.center(of: "Kitchen, off")

        // Act
        context.drag(from: livingRoom, to: kitchen)

        // Assert
        #expect(context.client.rooms.map(\.name) == [
            "West Main Reception Meeting Room", "East Main Reception Meeting Room", "Kitchen", "Living room", "Office",
        ])
    }

    @Test func heldRoomStaysUnderThePointerWhenARoomAboveItDisappears() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let kitchen = try context.center(of: "Kitchen, off")
        let bedroom = try context.center(of: "Bedroom, off")
        context.press(at: kitchen)
        context.move(from: kitchen, to: bedroom)

        // Act
        // The bridge reports that the room above both was deleted.
        context.client.rooms.removeAll { $0.name == "Living room" }
        context.settle()

        // Assert
        let heldKitchen = try context.center(of: "Kitchen, off")
        context.release(at: bedroom)
        #expect(abs(heldKitchen.y - bedroom.y) < 3)
    }

    @Test func heldRoomStaysUnderThePointerWhenTheListScrolls() throws {
        // Arrange
        // Three rooms and three zones do not fit in the panel, so the list scrolls.
        let context = try createTestContext(zones: ["Upstairs", "Downstairs", "Garden"])
        defer { context.cleanUp() }
        let livingRoom = try context.center(of: "Living room, on")
        let bedroom = try context.center(of: "Bedroom, off")
        context.press(at: livingRoom)
        context.move(from: livingRoom, to: bedroom)

        // Act
        try context.scrollList(by: 40)
        context.settle()

        // Assert
        let heldLivingRoom = try context.center(of: "Living room, on")
        context.release(at: bedroom)
        #expect(abs(heldLivingRoom.y - bedroom.y) < 3)
    }

    @Test func releasedRoomDropsOnTheRoomUnderThePointerAfterARoomAboveItDisappears() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }
        let kitchen = try context.center(of: "Kitchen, off")
        let bedroom = try context.center(of: "Bedroom, off")
        // A quarter of the way back from Bedroom: still Bedroom's slot while Living room exists.
        let pointer = CGPoint(x: bedroom.x, y: bedroom.y + (kitchen.y - bedroom.y) * 0.25)
        context.press(at: kitchen)
        context.move(from: kitchen, to: pointer)

        // Act
        // The bridge reports that the room above both was deleted, and the rooms below it move up.
        context.client.rooms.removeAll { $0.name == "Living room" }
        context.settle()
        context.release(at: pointer)
        context.settle()

        // Assert
        // The pointer is now over Kitchen's own slot, so the release moves nothing.
        #expect(context.client.rooms.map(\.name) == ["Bedroom", "Kitchen"])
        let kitchenSlot = try context.center(of: "Kitchen, off")
        let bedroomSlot = try context.center(of: "Bedroom, off")
        #expect(abs(kitchenSlot.y - pointer.y) < abs(bedroomSlot.y - pointer.y))
    }

    @Test func draggingARoomOutsideReorderModeLeavesTheOrder() throws {
        // Arrange
        let context = try createTestContext(reordering: false)
        defer { context.cleanUp() }
        let livingRoom = try context.center(of: "Living room, on")
        let kitchen = try context.center(of: "Kitchen, off")

        // Act
        context.drag(from: livingRoom, to: kitchen)

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Living room", "Bedroom", "Kitchen"])
    }

    @Test func doneEndsReorderMode() throws {
        // Arrange
        let context = try createTestContext()
        defer { context.cleanUp() }

        // Act
        context.click(at: try context.center(of: "Done reordering"))
        context.settle()
        let livingRoom = try context.center(of: "Living room, on")
        let kitchen = try context.center(of: "Kitchen, off")
        context.drag(from: livingRoom, to: kitchen)

        // Assert
        #expect(throws: Never.self) { try context.frame(of: "Toggle Living room") }
        #expect(context.client.rooms.map(\.name) == ["Living room", "Bedroom", "Kitchen"])
    }

    @Test func clickingARoomStillOpensItsDetails() throws {
        // Arrange
        let context = try createTestContext(reordering: false)
        defer { context.cleanUp() }
        let bedroom = try context.center(of: "Bedroom, off")

        // Act
        context.click(at: bedroom)

        // Assert
        #expect(throws: Never.self) { try context.frame(of: "Back") }
        #expect(context.client.rooms.map(\.name) == ["Living room", "Bedroom", "Kitchen"])
    }

    @Test func draggingTheBrightnessSliderDownChangesBrightnessNotOrder() throws {
        // Arrange
        let context = try createTestContext(reordering: false)
        defer { context.cleanUp() }
        let slider = try context.frame(of: "Living room brightness")
        let kitchen = try context.center(of: "Kitchen, off")
        let start = CGPoint(x: slider.minX + slider.width * 0.25, y: slider.midY)

        // Act
        context.drag(from: start, to: CGPoint(x: start.x, y: kitchen.y))

        // Assert
        #expect(context.client.rooms.map(\.name) == ["Living room", "Bedroom", "Kitchen"])
        let brightness = try #require(context.client.groupedLight(for: livingRoomLightId)?.brightness)
        #expect(abs(brightness - 25) < 5)
    }

    // MARK: - Test context

    @MainActor
    private struct TestContext {
        let client: HueAPIClient
        let secondClient: HueAPIClient?
        let host: NSView
        let window: NSWindow
        let cleanUp: @MainActor () -> Void

        /// Center of the accessibility element with this label, in window coordinates.
        func center(of label: String) throws -> CGPoint {
            let frame = try frame(of: label)
            return CGPoint(x: frame.midX, y: frame.midY)
        }

        /// Frame of the accessibility element with this label, in window coordinates.
        func frame(of label: String) throws -> CGRect {
            let deadline = Date().addingTimeInterval(5)
            repeat {
                host.layoutSubtreeIfNeeded()
                let roots = host.accessibilityChildren() as? [NSObject] ?? []
                if let element = roots.lazy.compactMap({ Self.find(label, in: $0) }).first {
                    return window.convertFromScreen(element.accessibilityFrame())
                }
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            } while Date() < deadline
            throw MissingElement(label: label)
        }

        func click(at point: CGPoint) {
            send(.leftMouseDown, at: point)
            send(.leftMouseUp, at: point)
        }

        func drag(from start: CGPoint, to end: CGPoint) {
            press(at: start)
            move(from: start, to: end)
            release(at: end)
        }

        func press(at point: CGPoint) {
            send(.leftMouseDown, at: point)
        }

        func move(from start: CGPoint, to end: CGPoint) {
            let steps = 12
            for step in 1...steps {
                let progress = CGFloat(step) / CGFloat(steps)
                send(.leftMouseDragged, at: CGPoint(
                    x: start.x + (end.x - start.x) * progress,
                    y: start.y + (end.y - start.y) * progress
                ))
            }
        }

        func release(at point: CGPoint) {
            send(.leftMouseUp, at: point)
        }

        /// Scrolls the room list down, as the scroll wheel does.
        func scrollList(by distance: CGFloat) throws {
            guard let scrollView = Self.scrollView(in: host) else { throw MissingElement(label: "room list scroll view") }
            let clipView = scrollView.contentView
            let before = clipView.bounds.origin
            clipView.scroll(to: NSPoint(x: before.x, y: before.y + distance))
            scrollView.reflectScrolledClipView(clipView)
            // A list that fits in the window does not scroll, and the test would prove nothing.
            guard clipView.bounds.origin.y != before.y else { throw MissingElement(label: "scrollable room list") }
        }

        private static func scrollView(in view: NSView) -> NSScrollView? {
            if let scrollView = view as? NSScrollView { return scrollView }
            return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }

        /// Lets pending view updates and row animations finish.
        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        }

        private func send(_ type: NSEvent.EventType, at point: CGPoint) {
            guard let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
            ) else {
                Issue.record("Could not create a \(type) event")
                return
            }
            window.sendEvent(event)
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }

        private static func find(_ label: String, in element: NSObject) -> NSAccessibilityElementProtocol? {
            let object: AnyObject = element
            if object.responds(to: #selector(NSAccessibilityProtocol.accessibilityLabel)),
               object.accessibilityLabel?() == label,
               let match = element as? NSAccessibilityElementProtocol {
                return match
            }
            guard object.responds(to: #selector(NSAccessibilityProtocol.accessibilityChildren)) else { return nil }
            let children = object.accessibilityChildren?() as? [NSObject] ?? []
            return children.lazy.compactMap { find(label, in: $0) }.first
        }
    }

    private struct MissingElement: Error {
        let label: String
    }

    /// Never answers. A connected bridge refreshes when the list appears, and a failed refresh
    /// would remove its rooms from the list.
    private final class SilentURLProtocol: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {}
        override func stopLoading() {}
    }

    private let livingRoomLightId = "00000000-0000-0000-0000-0000000000a1"

    private func createTestContext(
        rooms: [String] = ["Living room", "Bedroom", "Kitchen"], zones: [String] = [], pinned: String? = nil,
        secondBridgeRooms: [String] = [], reordering: Bool = true
    ) throws -> TestContext {
        let enhancedUI = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        NSApplication.shared.accessibilitySetValue(true, forAttribute: enhancedUI)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SilentURLProtocol.self]
        let session = URLSession(configuration: configuration)

        let client = makeClient(rooms: rooms, zones: zones, session: session)
        if let pinned, let room = client.rooms.first(where: { $0.name == pinned }) {
            client.toggleRoomPin(room.id)
        }
        let bridge = BridgeConnection(id: "bridge", name: "Home", client: client)
        var bridges = [bridge]
        var secondClient: HueAPIClient?
        if secondBridgeRooms.isEmpty {
            // A connecting bridge shows its cached rooms and skips the refresh on appear.
            bridge.status = .connecting
        } else {
            let second = makeClient(rooms: secondBridgeRooms, zones: [], session: session)
            bridges.append(BridgeConnection(id: "second-bridge", name: "Garden", client: second))
            secondClient = second
            // Bridge sections list rooms only for connected bridges.
            bridges.forEach { $0.status = .connected }
        }

        let host = NSHostingView(rootView: MenuBarView(
            bridgeManager: BridgeManager(bridges: bridges),
            hotkeyManager: Self.hotkeyManager,
            sleepWakeManager: SleepWakeManager(),
            onSignOut: {}
        ))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 550),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        // SwiftUI ignores mouse events until the window is on screen, so park it out of sight.
        window.setFrameOrigin(NSPoint(x: -4000, y: -4000))
        window.orderFrontRegardless()
        let context = TestContext(client: client, secondClient: secondClient, host: host, window: window) {
            window.close()
            // The clients store order and pins in the standard defaults of the test process.
            for key in [
                RoomOrderManager.roomOrderKey, RoomOrderManager.zoneOrderKey,
                RoomOrderManager.PinCategory.rooms.key,
            ] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        if reordering {
            context.click(at: try context.center(of: "Reorder rooms and zones"))
            _ = try context.frame(of: "Done reordering")
            // Rows swap their toggles for handles with an animation; measure them after it ends.
            context.settle()
        }
        return context
    }

    private func makeClient(rooms: [String], zones: [String], session: URLSession) -> HueAPIClient {
        let client = HueAPIClient(bridgeIP: "127.0.0.1", applicationKey: "fixture", session: session)
        client.rooms = rooms.map { name in
            let lightId = name == "Living room" ? livingRoomLightId : UUID().uuidString
            return Room(
                id: UUID().uuidString, metadata: GroupMetadata(name: name, archetype: nil),
                services: [ResourceLink(rid: lightId, rtype: "grouped_light")], children: []
            )
        }
        client.zones = zones.map { name in
            Zone(
                id: UUID().uuidString, metadata: GroupMetadata(name: name, archetype: nil),
                services: [ResourceLink(rid: UUID().uuidString, rtype: "grouped_light")], children: []
            )
        }
        client.groupedLights = (client.rooms.compactMap(\.groupedLightId) + client.zones.compactMap(\.groupedLightId))
            .map { id in
                GroupedLight(
                    id: id, on: OnState(on: id == livingRoomLightId),
                    dimming: DimmingState(brightness: 80), colorTemperature: nil
                )
            }
        return client
    }
}
