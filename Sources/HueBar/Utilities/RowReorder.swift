import CoreGraphics

/// Geometry of one drag-to-reorder gesture over a vertical list of equally spaced rows.
///
/// The list is a snapshot from the start of the drag. `translation` is the vertical
/// distance the pointer has moved since then. Pinned rows always sort first, so a row
/// can only move among the rows that share its pinned state.
struct RowReorder: Equatable {
    let draggedId: String
    var translation: CGFloat = 0

    private let ids: [String]
    private let sourceIndex: Int
    /// Slots the dragged row can land on.
    private let slots: ClosedRange<Int>
    /// Distance between the tops of two neighboring rows.
    private let rowPitch: CGFloat

    /// Returns nil when the row is not in the list or the row height is not measured yet.
    init?(draggedId: String, ids: [String], pinnedIds: Set<String>, rowPitch: CGFloat) {
        guard rowPitch > 0, let sourceIndex = ids.firstIndex(of: draggedId) else { return nil }
        let pinnedCount = ids.count(where: pinnedIds.contains)
        self.draggedId = draggedId
        self.ids = ids
        self.sourceIndex = sourceIndex
        self.slots = pinnedIds.contains(draggedId) ? 0...(pinnedCount - 1) : pinnedCount...(ids.count - 1)
        self.rowPitch = rowPitch
    }

    /// The row whose slot the dragged row takes when released now, or nil when it stays in place.
    var destinationId: String? {
        targetIndex == sourceIndex ? nil : ids[targetIndex]
    }

    /// Vertical offset to draw a row with: the dragged row follows the pointer, and the
    /// rows between its origin and its slot shift by one row to make room.
    func offset(for id: String) -> CGFloat {
        guard let index = ids.firstIndex(of: id) else { return 0 }
        if index == sourceIndex { return clampedTranslation }
        if index > sourceIndex && index <= targetIndex { return -rowPitch }
        if index < sourceIndex && index >= targetIndex { return rowPitch }
        return 0
    }

    private var targetIndex: Int {
        sourceIndex + Int((clampedTranslation / rowPitch).rounded())
    }

    private var clampedTranslation: CGFloat {
        let lowest = CGFloat(slots.lowerBound - sourceIndex) * rowPitch
        let highest = CGFloat(slots.upperBound - sourceIndex) * rowPitch
        return min(max(translation, lowest), highest)
    }
}
