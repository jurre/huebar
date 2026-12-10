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

    @Test func clickingARoomStillOpensItsDetails() throws {
        // Arrange
        let context = try createTestContext()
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
        let context = try createTestContext()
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
            let steps = 12
            send(.leftMouseDown, at: start)
            for step in 1...steps {
                let progress = CGFloat(step) / CGFloat(steps)
                send(.leftMouseDragged, at: CGPoint(
                    x: start.x + (end.x - start.x) * progress,
                    y: start.y + (end.y - start.y) * progress
                ))
            }
            send(.leftMouseUp, at: end)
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

    private let livingRoomLightId = "00000000-0000-0000-0000-0000000000a1"

    private func createTestContext() throws -> TestContext {
        let enhancedUI = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        NSApplication.shared.accessibilitySetValue(true, forAttribute: enhancedUI)

        let client = HueAPIClient(
            bridgeIP: "127.0.0.1", applicationKey: "fixture",
            session: URLSession(configuration: .ephemeral)
        )
        let lightIds = ["Living room": livingRoomLightId, "Bedroom": UUID().uuidString, "Kitchen": UUID().uuidString]
        client.rooms = ["Living room", "Bedroom", "Kitchen"].map { name in
            Room(
                id: UUID().uuidString, metadata: GroupMetadata(name: name, archetype: nil),
                services: [ResourceLink(rid: lightIds[name] ?? "", rtype: "grouped_light")], children: []
            )
        }
        client.groupedLights = client.rooms.compactMap(\.groupedLightId).map { id in
            GroupedLight(
                id: id, on: OnState(on: id == livingRoomLightId),
                dimming: DimmingState(brightness: 80), colorTemperature: nil
            )
        }
        let bridge = BridgeConnection(id: "bridge", name: "Home", client: client)
        // A connecting bridge shows its cached rooms and skips the refresh on appear.
        bridge.status = .connecting

        let host = NSHostingView(rootView: MenuBarView(
            bridgeManager: BridgeManager(bridges: [bridge]),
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
        return TestContext(client: client, host: host, window: window) {
            window.close()
            // The client stores a custom order in the standard defaults of the test process.
            UserDefaults.standard.removeObject(forKey: RoomOrderManager.roomOrderKey)
        }
    }
}
