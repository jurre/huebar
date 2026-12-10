import CoreGraphics

/// A row drag as its gesture reports it, in the coordinate space of the row frames.
struct RowDrag: Equatable {
    let rowId: String
    /// Distance from the top of the row to the point where the pointer took it.
    let grabOffset: CGFloat
    var pointerY: CGFloat
}

/// Geometry of one drag-to-reorder gesture over a vertical list of rows.
///
/// It reads the list as it is now, not as it was when the drag started. Thus a list that
/// changes during a drag cannot put the row in a slot that the pointer is not over.
/// Pinned rows always sort first, so a row can only move among the rows that share its
/// pinned state.
struct RowReorder {
    var drag: RowDrag

    /// The rows that the dragged row can change places with, itself included, from top to bottom.
    private let ids: [String]
    /// Where each of those rows is when no drag moves it.
    private let frames: [CGRect]
    private let sourceIndex: Int

    /// Returns nil when the row is not in the list or a row is not measured yet.
    init?(drag: RowDrag, ids: [String], pinnedIds: Set<String>, frames: [String: CGRect]) {
        let isPinned = pinnedIds.contains(drag.rowId)
        let movableIds = ids.filter { pinnedIds.contains($0) == isPinned }
        let movableFrames = movableIds.compactMap { frames[$0] }
        guard let sourceIndex = movableIds.firstIndex(of: drag.rowId),
              movableFrames.count == movableIds.count else { return nil }
        self.drag = drag
        self.ids = movableIds
        self.frames = movableFrames
        self.sourceIndex = sourceIndex
    }

    /// The row whose slot the dragged row takes when released now, or nil when it stays in place.
    var destinationId: String? {
        targetIndex == sourceIndex ? nil : ids[targetIndex]
    }

    /// Vertical offset to draw a row with: the dragged row follows the pointer, and the
    /// rows between its origin and its slot move by its height to make room.
    func offset(for id: String) -> CGFloat {
        guard let index = ids.firstIndex(of: id) else { return 0 }
        let source = frames[sourceIndex]
        if index == sourceIndex {
            let highest = frames[0].minY - source.minY
            let lowest = frames[frames.count - 1].maxY - source.maxY
            return min(max(drag.pointerY - drag.grabOffset - source.minY, highest), lowest)
        }
        if index > sourceIndex && index <= targetIndex { return source.minY - frames[sourceIndex + 1].minY }
        if index < sourceIndex && index >= targetIndex { return source.maxY - frames[sourceIndex - 1].maxY }
        return 0
    }

    /// The slot nearest to the pointer.
    private var targetIndex: Int {
        frames.indices.min { distanceFromPointer(to: frames[$0]) < distanceFromPointer(to: frames[$1]) } ?? sourceIndex
    }

    private func distanceFromPointer(to frame: CGRect) -> CGFloat {
        max(frame.minY - drag.pointerY, drag.pointerY - frame.maxY, 0)
    }
}
