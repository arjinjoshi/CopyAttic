/// Items picked to be pasted, in the order they were picked.
public struct PasteQueue: Equatable, Sendable {
    public private(set) var ids: [Int64] = []

    public init(_ ids: [Int64] = []) { self.ids = ids }

    public var isEmpty: Bool { ids.isEmpty }
    public var next: Int64? { ids.first }

    /// Adds an item to the end, or takes it out and closes the gap.
    public mutating func toggle(_ id: Int64) {
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids.append(id) }
    }

    /// The number shown on the item, starting at 1.
    public func position(of id: Int64) -> Int? { ids.firstIndex(of: id).map { $0 + 1 } }

    /// Drops the item that was just pasted and returns the one that follows it.
    public mutating func advance() -> Int64? {
        if !ids.isEmpty { ids.removeFirst() }
        return ids.first
    }

    public mutating func remove(_ id: Int64) { ids.removeAll { $0 == id } }
    public mutating func clear() { ids = [] }
}
