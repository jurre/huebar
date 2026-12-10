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
    /// The room or zone drag in progress. SwiftUI clears it when the gesture ends or is cancelled,
    /// so rows never keep the offsets of a drag that lost its row.
    @GestureState private var reorder: RowReorder?
    /// Height of one room or zone row. All rows have the same height.
    @State private var rowHeight: CGFloat = 0
    /// Height of pushed screens, and the most the room list may grow to.
    private static let panelHeight: CGFloat = 550
    /// Reserve header space synchronously, including the legacy divider.
    private static let headerHeight: CGFloat = 50
    /// Gap between rows of the single-bridge list.
    private static let rowSpacing: CGFloat = 12
    /// Gap between rows of one bridge section.
    private static let bridgeSectionRowSpacing: CGFloat = 8
    /// Pointer travel that turns a press on a row into a drag, so that a click stays a click.
    private static let reorderDragThreshold: CGFloat = 6
    fileprivate static let reorderAnimation = Animation.snappy(duration: 0.2)
    private static let listCoordinateSpace = "roomList"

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
                Text("HueBar")
                    .font(.headline)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { showSettings = true }
                } label: {
                    Image(systemName: "gearshape")
                }
                .hueGlassIconButtonStyle()
                .accessibilityLabel("Settings")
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
                .coordinateSpace(.named(Self.listCoordinateSpace))
                .hueGlassContainer(spacing: 12)
            }
            .hueScrollEdge()
        }
    }

    private func bridgeSection(_ bridge: BridgeConnection) -> some View {
        VStack(alignment: .leading, spacing: Self.bridgeSectionRowSpacing) {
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
                        LightRowView(apiClient: bridge.client, name: room.name, archetype: room.metadata.archetype, groupedLightId: room.groupedLightId, groupId: room.id, isPinned: bridge.client.isRoomPinned(room.id), reorderGesture: roomReorderGesture(room, of: bridge.client, rowSpacing: Self.bridgeSectionRowSpacing)) {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                selectedClient = bridge.client
                                selectedRoom = room
                            }
                        }
                        .modifier(ReorderableRow(id: room.id, reorder: reorder, rowHeight: $rowHeight))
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
                        LightRowView(apiClient: bridge.client, name: zone.name, archetype: zone.metadata.archetype, groupedLightId: zone.groupedLightId, groupId: zone.id, isPinned: bridge.client.isZonePinned(zone.id), reorderGesture: zoneReorderGesture(zone, of: bridge.client, rowSpacing: Self.bridgeSectionRowSpacing)) {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                selectedClient = bridge.client
                                selectedZone = zone
                            }
                        }
                        .modifier(ReorderableRow(id: zone.id, reorder: reorder, rowHeight: $rowHeight))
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
                    VStack(alignment: .leading, spacing: Self.rowSpacing) {
                        BridgeConnectionErrorView(bridge: bridge)

                        // Rooms
                        sectionHeader("Rooms", icon: "house")

                        ForEach(client.rooms) { room in
                            LightRowView(apiClient: client, name: room.name, archetype: room.metadata.archetype, groupedLightId: room.groupedLightId, groupId: room.id, isPinned: client.isRoomPinned(room.id), reorderGesture: roomReorderGesture(room, of: client, rowSpacing: Self.rowSpacing)) {
                                withAnimation(.easeInOut(duration: 0.25)) { selectedRoom = room }
                            }
                            .modifier(ReorderableRow(id: room.id, reorder: reorder, rowHeight: $rowHeight))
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
                                LightRowView(apiClient: client, name: zone.name, archetype: zone.metadata.archetype, groupedLightId: zone.groupedLightId, groupId: zone.id, isPinned: client.isZonePinned(zone.id), reorderGesture: zoneReorderGesture(zone, of: client, rowSpacing: Self.rowSpacing)) {
                                    withAnimation(.easeInOut(duration: 0.25)) { selectedZone = zone }
                                }
                                .modifier(ReorderableRow(id: zone.id, reorder: reorder, rowHeight: $rowHeight))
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
                    .coordinateSpace(.named(Self.listCoordinateSpace))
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

    private func roomReorderGesture(
        _ room: Room, of client: HueAPIClient, rowSpacing: CGFloat
    ) -> AnyGesture<DragGesture.Value> {
        reorderGesture(
            for: room.id, in: client.rooms.map(\.id), pinnedIds: client.pinnedRoomIds, rowSpacing: rowSpacing
        ) { client.moveRoom(fromId: $0, toId: $1) }
    }

    private func zoneReorderGesture(
        _ zone: Zone, of client: HueAPIClient, rowSpacing: CGFloat
    ) -> AnyGesture<DragGesture.Value> {
        reorderGesture(
            for: zone.id, in: client.zones.map(\.id), pinnedIds: client.pinnedZoneIds, rowSpacing: rowSpacing
        ) { client.moveZone(fromId: $0, toId: $1) }
    }

    /// A plain `DragGesture`, because `MenuBarExtra` panels never deliver system drag-and-drop events.
    private func reorderGesture(
        for id: String, in ids: [String], pinnedIds: Set<String>, rowSpacing: CGFloat,
        onMove: @escaping (_ fromId: String, _ toId: String) -> Void
    ) -> AnyGesture<DragGesture.Value> {
        func rowReorder(movedBy translation: CGFloat) -> RowReorder? {
            var reorder = RowReorder(
                draggedId: id, ids: ids, pinnedIds: pinnedIds, rowPitch: rowHeight + rowSpacing
            )
            reorder?.translation = translation
            return reorder
        }
        return AnyGesture(
            // The list space stays in place while the dragged row moves under the pointer.
            DragGesture(minimumDistance: Self.reorderDragThreshold, coordinateSpace: .named(Self.listCoordinateSpace))
                .updating($reorder) { value, reorder, _ in
                    if reorder?.draggedId == id {
                        reorder?.translation = value.translation.height
                    } else {
                        reorder = rowReorder(movedBy: value.translation.height)
                    }
                }
                .onEnded { value in
                    guard let destinationId = rowReorder(movedBy: value.translation.height)?.destinationId else { return }
                    withAnimation(Self.reorderAnimation) { onMove(id, destinationId) }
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

/// Draws a room or zone row where the drag in progress puts it, and measures the row height.
private struct ReorderableRow: ViewModifier {
    let id: String
    let reorder: RowReorder?
    @Binding var rowHeight: CGFloat

    func body(content: Content) -> some View {
        let isDragged = reorder?.draggedId == id
        let offset = reorder?.offset(for: id) ?? 0
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
            .scaleEffect(isDragged ? 1.03 : 1)
            .animation(MenuBarView.reorderAnimation, value: isDragged)
            .offset(y: offset)
            // The dragged row follows the pointer exactly. The other rows slide to make room.
            .animation(isDragged ? nil : MenuBarView.reorderAnimation, value: offset)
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
