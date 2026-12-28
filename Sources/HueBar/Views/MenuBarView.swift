import SwiftUI

struct MenuBarView: View {
    @Bindable var bridgeManager: BridgeManager
    @Bindable var hotkeyManager: HotkeyManager
    @Bindable var sleepWakeManager: SleepWakeManager
    var onSignOut: () -> Void

    @State private var selectedRoom: Room?
    @State private var selectedZone: Zone?
    @State private var selectedClient: HueAPIClient?
    @State private var showSettings = false
    @State private var refreshTask: Task<Void, Never>?
    /// Rows can be dragged only in reorder mode, so a drag that misses a control never moves a room.
    @State private var isReordering = false
    /// The room or zone drag in progress. SwiftUI clears it when the gesture ends or is cancelled,
    /// so rows never keep the offsets of a drag that lost its row.
    @GestureState private var listDrag: ListDrag?
    /// Where each room or zone row is in the panel when no drag moves it, by bridge connection and row id.
    @State private var rowFrames: [ObjectIdentifier: [String: CGRect]] = [:]
    /// Height of pushed screens, and the most the room list may grow to.
    private static let panelHeight: CGFloat = 550
    /// Reserve header space synchronously, including the legacy divider.
    private static let headerHeight: CGFloat = 50
    /// Pointer travel that turns a press on a row into a drag, so that a click stays a click.
    private static let reorderDragThreshold: CGFloat = 6
    fileprivate static let reorderAnimation = Animation.snappy(duration: 0.2)

    /// Room list scroll area cap, so header + list never exceed `panelHeight`.
    private var maxListHeight: CGFloat {
        Self.panelHeight - Self.headerHeight
    }

    /// The primary bridge client (first connected bridge)
    private var primaryClient: HueAPIClient? {
        primaryBridge?.client
    }

    private var primaryBridge: BridgeConnection? {
        bridgeManager.bridges.first
    }

    /// Whether to show multi-bridge section headers
    private var hasMultipleBridges: Bool {
        bridgeManager.bridges.count > 1
    }

    var body: some View {
        MenuPanel(maxHeight: Self.panelHeight) {
            if showSettings {
                SettingsView(
                    bridgeManager: bridgeManager,
                    hotkeyManager: hotkeyManager,
                    sleepWakeManager: sleepWakeManager,
                    onSignOut: onSignOut,
                    onBack: { withAnimation(.easeInOut(duration: 0.25)) { showSettings = false } }
                )
                .frame(height: Self.panelHeight)
                .transition(.move(edge: .trailing))
            } else if let room = selectedRoom, let client = selectedClient ?? primaryClient {
                RoomDetailView(
                    apiClient: client,
                    bridgeConnection: bridgeManager.bridges.first { $0.client === client },
                    target: .room(room),
                    onBack: { withAnimation(.easeInOut(duration: 0.25)) { selectedRoom = nil; selectedClient = nil } }
                )
                .frame(height: Self.panelHeight)
                .transition(.move(edge: .trailing))
            } else if let zone = selectedZone, let client = selectedClient ?? primaryClient {
                RoomDetailView(
                    apiClient: client,
                    bridgeConnection: bridgeManager.bridges.first { $0.client === client },
                    target: .zone(zone),
                    onBack: { withAnimation(.easeInOut(duration: 0.25)) { selectedZone = nil; selectedClient = nil } }
                )
                .frame(height: Self.panelHeight)
                .transition(.move(edge: .trailing))
            } else {
                roomListView
                    .transition(.move(edge: .leading))
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            guard refreshTask == nil else { return }
            refreshTask = Task {
                await bridgeManager.refreshAll()
                await MainActor.run {
                    refreshTask = nil
                }
            }
        }
    }

    // MARK: - Room List

    private var roomListView: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                if isReordering {
                    Text("Drag to reorder")
                        .font(.headline)
                    Spacer()
                    Button("Done") {
                        withAnimation(Self.reorderAnimation) { isReordering = false }
                    }
                    .keyboardShortcut(.defaultAction)
                    .hueGlassButtonStyle(fallback: .bordered)
                    .accessibilityLabel("Done reordering")
                } else {
                    Text("HueBar")
                        .font(.headline)
                    Spacer()
                    Button {
                        withAnimation(Self.reorderAnimation) { isReordering = true }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .hueGlassIconButtonStyle()
                    .help("Reorder rooms and zones")
                    .accessibilityLabel("Reorder rooms and zones")
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { showSettings = true }
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .hueGlassIconButtonStyle()
                    .accessibilityLabel("Settings")
                }
            }
            .padding(.horizontal)
            .frame(height: Self.headerHeight)
            .overlay(alignment: .bottom) {
                HeaderDivider()
            }

            // Content
            if hasMultipleBridges {
                multiBridgeContent
            } else {
                singleBridgeContent
            }
        }
        // The next time the panel opens, the rows are controls again.
        .onDisappear { isReordering = false }
    }

    // MARK: - Multi-Bridge Content

    @ViewBuilder
    private var multiBridgeContent: some View {
        if bridgeManager.isLoading && bridgeManager.bridges.allSatisfy({
            $0.client.rooms.isEmpty && $0.client.zones.isEmpty && $0.client.lastError == nil
        }) {
            loadingView
        } else {
            FittingScrollView(maxHeight: maxListHeight) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(bridgeManager.bridges) { bridge in
                        bridgeSection(bridge)
                    }
                }
                .padding(.vertical, 8)
                .hueGlassContainer(spacing: 12)
            }
            .hueScrollEdge()
        }
    }

    private func bridgeSection(_ bridge: BridgeConnection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(bridge.name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal)
                .padding(.top, 8)

            BridgeConnectionErrorView(bridge: bridge)

            switch bridge.status {
            case .disconnected, .connecting:
                ProgressView()
                    .padding(.horizontal)
            case .error:
                EmptyView()
            case .connected:
                if !bridge.client.rooms.isEmpty {
                    sectionHeader("Rooms", icon: "house")
                    ForEach(bridge.client.rooms) { room in
                        LightRowView(apiClient: bridge.client, name: room.name, archetype: room.metadata.archetype, groupedLightId: room.groupedLightId, groupId: room.id, isPinned: bridge.client.isRoomPinned(room.id), reorderGesture: roomReorderGesture(room, of: bridge.client)) {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                selectedClient = bridge.client
                                selectedRoom = room
                            }
                        }
                        .modifier(ReorderableRow(id: room.id, reorder: roomReorder(of: bridge.client), list: ObjectIdentifier(bridge.client), rowFrames: $rowFrames))
                        .contextMenu {
                            Button(bridge.client.isRoomPinned(room.id) ? "Unpin" : "Pin to Top") {
                                withAnimation { bridge.client.toggleRoomPin(room.id) }
                            }
                            Divider()
                            Button("Move Up") {
                                guard let idx = bridge.client.rooms.firstIndex(where: { $0.id == room.id }),
                                      idx > 0 else { return }
                                bridge.client.moveRoom(fromId: room.id, toId: bridge.client.rooms[idx - 1].id)
                            }
                            Button("Move to Top") {
                                bridge.client.moveRoomToTop(room.id)
                            }
                            Button("Move Down") {
                                guard let idx = bridge.client.rooms.firstIndex(where: { $0.id == room.id }),
                                      idx < bridge.client.rooms.count - 1 else { return }
                                bridge.client.moveRoom(fromId: room.id, toId: bridge.client.rooms[idx + 1].id)
                            }
                            Button("Move to Bottom") {
                                bridge.client.moveRoomToBottom(room.id)
                            }
                        }
                    }
                }

                if !bridge.client.zones.isEmpty {
                    sectionHeader("Zones", icon: "square.grid.2x2")
                    ForEach(bridge.client.zones) { zone in
                        LightRowView(apiClient: bridge.client, name: zone.name, archetype: zone.metadata.archetype, groupedLightId: zone.groupedLightId, groupId: zone.id, isPinned: bridge.client.isZonePinned(zone.id), reorderGesture: zoneReorderGesture(zone, of: bridge.client)) {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                selectedClient = bridge.client
                                selectedZone = zone
                            }
                        }
                        .modifier(ReorderableRow(id: zone.id, reorder: zoneReorder(of: bridge.client), list: ObjectIdentifier(bridge.client), rowFrames: $rowFrames))
                        .contextMenu {
                            Button(bridge.client.isZonePinned(zone.id) ? "Unpin" : "Pin to Top") {
                                withAnimation { bridge.client.toggleZonePin(zone.id) }
                            }
                            Divider()
                            Button("Move Up") {
                                guard let idx = bridge.client.zones.firstIndex(where: { $0.id == zone.id }),
                                      idx > 0 else { return }
                                bridge.client.moveZone(fromId: zone.id, toId: bridge.client.zones[idx - 1].id)
                            }
                            Button("Move to Top") {
                                bridge.client.moveZoneToTop(zone.id)
                            }
                            Button("Move Down") {
                                guard let idx = bridge.client.zones.firstIndex(where: { $0.id == zone.id }),
                                      idx < bridge.client.zones.count - 1 else { return }
                                bridge.client.moveZone(fromId: zone.id, toId: bridge.client.zones[idx + 1].id)
                            }
                            Button("Move to Bottom") {
                                bridge.client.moveZoneToBottom(zone.id)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Single-Bridge Content

    @ViewBuilder
    private var singleBridgeContent: some View {
        if let bridge = primaryBridge {
            let client = bridge.client
            if shouldShowInitialLoading(for: bridge) {
                loadingView
            } else {
                FittingScrollView(maxHeight: maxListHeight) {
                    VStack(alignment: .leading, spacing: 12) {
                        BridgeConnectionErrorView(bridge: bridge)

                        // Rooms
                        sectionHeader("Rooms", icon: "house")

                        ForEach(client.rooms) { room in
                            LightRowView(apiClient: client, name: room.name, archetype: room.metadata.archetype, groupedLightId: room.groupedLightId, groupId: room.id, isPinned: client.isRoomPinned(room.id), reorderGesture: roomReorderGesture(room, of: client)) {
                                withAnimation(.easeInOut(duration: 0.25)) { selectedRoom = room }
                            }
                            .modifier(ReorderableRow(id: room.id, reorder: roomReorder(of: client), list: ObjectIdentifier(client), rowFrames: $rowFrames))
                            .contextMenu {
                                Button(client.isRoomPinned(room.id) ? "Unpin" : "Pin to Top") {
                                    withAnimation { client.toggleRoomPin(room.id) }
                                }
                                Divider()
                                Button("Move Up") {
                                    guard let idx = client.rooms.firstIndex(where: { $0.id == room.id }),
                                          idx > 0 else { return }
                                    client.moveRoom(fromId: room.id, toId: client.rooms[idx - 1].id)
                                }
                                Button("Move to Top") {
                                    client.moveRoomToTop(room.id)
                                }
                                Button("Move Down") {
                                    guard let idx = client.rooms.firstIndex(where: { $0.id == room.id }),
                                          idx < client.rooms.count - 1 else { return }
                                    client.moveRoom(fromId: room.id, toId: client.rooms[idx + 1].id)
                                }
                                Button("Move to Bottom") {
                                    client.moveRoomToBottom(room.id)
                                }
                            }
                        }

                        // Zones
                        if !client.zones.isEmpty {
                            sectionHeader("Zones", icon: "square.grid.2x2")

                            ForEach(client.zones) { zone in
                                LightRowView(apiClient: client, name: zone.name, archetype: zone.metadata.archetype, groupedLightId: zone.groupedLightId, groupId: zone.id, isPinned: client.isZonePinned(zone.id), reorderGesture: zoneReorderGesture(zone, of: client)) {
                                    withAnimation(.easeInOut(duration: 0.25)) { selectedZone = zone }
                                }
                                .modifier(ReorderableRow(id: zone.id, reorder: zoneReorder(of: client), list: ObjectIdentifier(client), rowFrames: $rowFrames))
                                .contextMenu {
                                    Button(client.isZonePinned(zone.id) ? "Unpin" : "Pin to Top") {
                                        withAnimation { client.toggleZonePin(zone.id) }
                                    }
                                    Divider()
                                    Button("Move Up") {
                                        guard let idx = client.zones.firstIndex(where: { $0.id == zone.id }),
                                              idx > 0 else { return }
                                        client.moveZone(fromId: zone.id, toId: client.zones[idx - 1].id)
                                    }
                                    Button("Move to Top") {
                                        client.moveZoneToTop(zone.id)
                                    }
                                    Button("Move Down") {
                                        guard let idx = client.zones.firstIndex(where: { $0.id == zone.id }),
                                              idx < client.zones.count - 1 else { return }
                                        client.moveZone(fromId: zone.id, toId: client.zones[idx + 1].id)
                                    }
                                    Button("Move to Bottom") {
                                        client.moveZoneToBottom(zone.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .hueGlassContainer(spacing: 12)
                }
                .hueScrollEdge()
            }
        } else {
            loadingView
        }
    }

    private func shouldShowInitialLoading(for bridge: BridgeConnection) -> Bool {
        let client = bridge.client
        guard client.rooms.isEmpty && client.zones.isEmpty && client.lastError == nil else { return false }
        switch bridge.status {
        case .disconnected, .connecting:
            return true
        case .connected, .error:
            return client.isLoading
        }
    }

    // MARK: - Drag to Reorder

    private func roomReorder(of client: HueAPIClient) -> RowReorder? {
        rowReorder(of: activeDrag(of: client), of: client, in: client.rooms.map(\.id), pinnedIds: client.pinnedRoomIds)
    }

    private func zoneReorder(of client: HueAPIClient) -> RowReorder? {
        rowReorder(of: activeDrag(of: client), of: client, in: client.zones.map(\.id), pinnedIds: client.pinnedZoneIds)
    }

    private func activeDrag(of client: HueAPIClient) -> RowDrag? {
        listDrag?.client == ObjectIdentifier(client) ? listDrag?.drag : nil
    }

    private func roomReorderGesture(_ room: Room, of client: HueAPIClient) -> AnyGesture<DragGesture.Value>? {
        reorderGesture(for: room.id, of: client) { pointerY in
            let drag = RowDrag(rowId: room.id, grabOffset: 0, pointerY: pointerY)
            let reorder = rowReorder(of: drag, of: client, in: client.rooms.map(\.id), pinnedIds: client.pinnedRoomIds)
            guard let destinationId = reorder?.destinationId else { return }
            client.moveRoom(fromId: room.id, toId: destinationId)
        }
    }

    private func zoneReorderGesture(_ zone: Zone, of client: HueAPIClient) -> AnyGesture<DragGesture.Value>? {
        reorderGesture(for: zone.id, of: client) { pointerY in
            let drag = RowDrag(rowId: zone.id, grabOffset: 0, pointerY: pointerY)
            let reorder = rowReorder(of: drag, of: client, in: client.zones.map(\.id), pinnedIds: client.pinnedZoneIds)
            guard let destinationId = reorder?.destinationId else { return }
            client.moveZone(fromId: zone.id, toId: destinationId)
        }
    }

    private func rowReorder(
        of drag: RowDrag?, of client: HueAPIClient, in ids: [String], pinnedIds: Set<String>
    ) -> RowReorder? {
        guard let drag else { return nil }
        return RowReorder(drag: drag, ids: ids, pinnedIds: pinnedIds, frames: rowFrames[ObjectIdentifier(client)] ?? [:])
    }

    /// A plain `DragGesture`, because `MenuBarExtra` panels never deliver system drag-and-drop events.
    /// Nil outside reorder mode, so the row keeps only its own controls.
    private func reorderGesture(
        for id: String, of client: HueAPIClient, onDrop: @escaping (_ pointerY: CGFloat) -> Void
    ) -> AnyGesture<DragGesture.Value>? {
        guard isReordering else { return nil }
        let list = ObjectIdentifier(client)
        return AnyGesture(
            // The pointer and the row frames share the global space. A still pointer keeps its place
            // there when the list scrolls or changes under it, and the row frames follow the list.
            DragGesture(minimumDistance: Self.reorderDragThreshold, coordinateSpace: .global)
                .updating($listDrag) { value, listDrag, _ in
                    if listDrag?.client == list, listDrag?.drag.rowId == id {
                        listDrag?.drag.pointerY = value.location.y
                    } else if let frame = rowFrames[list]?[id] {
                        let grabOffset = value.startLocation.y - frame.minY
                        listDrag = ListDrag(
                            client: list, drag: RowDrag(rowId: id, grabOffset: grabOffset, pointerY: value.location.y)
                        )
                    }
                }
                .onEnded { value in
                    withAnimation(Self.reorderAnimation) { onDrop(value.location.y) }
                }
        )
    }

    // MARK: - Subviews

    private var loadingView: some View {
        ProgressView("Loading…")
            .frame(maxWidth: .infinity)
            .frame(height: 200)
    }

    private func sectionHeader(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal)
            .padding(.top, 4)
    }
}

/// A row drag and the bridge connection whose list holds the row. One bridge can have two
/// connections, and both then list rows with the same ids.
private struct ListDrag: Equatable {
    let client: ObjectIdentifier
    var drag: RowDrag
}

/// Draws a room or zone row where the drag in progress puts it, and measures the slot of the row.
private struct ReorderableRow: ViewModifier {
    let id: String
    /// The drag in progress in the list of this row, if any.
    let reorder: RowReorder?
    /// The bridge connection that owns the row.
    let list: ObjectIdentifier
    @Binding var rowFrames: [ObjectIdentifier: [String: CGRect]]

    func body(content: Content) -> some View {
        let isDragged = reorder?.drag.rowId == id
        let offset = reorder?.offset(for: id) ?? 0
        content
            .scaleEffect(isDragged ? 1.03 : 1)
            .animation(MenuBarView.reorderAnimation, value: isDragged)
            .offset(y: offset)
            // The dragged row follows the pointer exactly. The other rows slide to make room.
            .animation(isDragged ? nil : MenuBarView.reorderAnimation, value: offset)
            // Measured outside the offset, so the frame is the slot of the row, not where a drag draws it.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rowFrames[list, default: [:]][id] = $0 }
            .zIndex(isDragged ? 1 : 0)
    }
}

struct MenuPanel<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            content
        }
        .frame(width: 300)
        .frame(maxHeight: maxHeight)
        .clipped()
    }
}
