import Foundation

/// A pinned tree as the core lists it: its rows depth first, each with how
/// deep it stands. What the sidebar and the settings ask of it to move a
/// row.
extension Array where Element == Row {
    /// The folder that holds `id`; none: it is at the top.
    func parent(of id: String) -> String? {
        guard let at = firstIndex(where: { $0.item.id == id }), self[at].depth > 0 else { return nil }
        return self[..<at].last { $0.depth < self[at].depth }?.item.id
    }

    /// The row of `id` and, for a folder, the rows inside it.
    func subtree(of id: String) -> [Row] {
        guard let at = firstIndex(where: { $0.item.id == id }) else { return [] }
        return [self[at]] + self[(at + 1)...].prefix { $0.depth > self[at].depth }
    }

    /// What `folder` holds itself, in order; none: the top of the tree.
    func children(of folder: String?) -> [String] {
        map(\.item.id).filter { parent(of: $0) == folder }
    }

    /// The folders something can go into: not those that fill themselves.
    var folders: [(id: String, title: String, depth: UInt32)] {
        compactMap { row in
            if case let .folder(id, title, false, _) = row.item { (id, title, row.depth) } else { nil }
        }
    }

    /// The tree with `item`, and what it holds, moved into `folder` (none:
    /// the top), before `before` there; last without one. As the core moves it.
    func moving(_ item: String, into folder: String?, before: String?) -> [Row] {
        let taken = subtree(of: item)
        guard let top = taken.first else { return self }
        let ids = Set(taken.map(\.item.id))
        var rest = filter { !ids.contains($0.item.id) }
        let depth = folder.flatMap { id in rest.first { $0.item.id == id }?.depth }.map { $0 + 1 } ?? 0
        let moved = taken.map { Row(depth: $0.depth - top.depth + depth, item: $0.item) }
        let at: Int
        if let before, let found = rest.firstIndex(where: { $0.item.id == before }) {
            at = found
        } else if let folder, let found = rest.firstIndex(where: { $0.item.id == folder }) {
            at = found + rest.subtree(of: folder).count
        } else {
            at = rest.count
        }
        rest.insert(contentsOf: moved, at: at)
        return rest
    }

    /// Where `item` goes when it is dropped on the row of `target`: into a
    /// folder, last; else to the place of `target`, which makes room (it
    /// moves down, or up if `item` came from above it in the same folder).
    /// None: it cannot go there (onto itself, or a folder into itself).
    func place(of item: String, droppedOn target: String) -> (folder: String?, before: String?)? {
        guard item != target, !subtree(of: item).contains(where: { $0.item.id == target }),
              let row = first(where: { $0.item.id == target })
        else { return nil }
        if case .folder(_, _, false, _) = row.item {
            // Onto the folder it is in: out of it, before it. Else into it.
            return parent(of: item) == target ? (parent(of: target), target) : (target, nil)
        }
        let folder = parent(of: target)
        let beside = children(of: folder)
        if let from = beside.firstIndex(of: item), let to = beside.firstIndex(of: target), from < to {
            return (folder, beside.dropFirst(to + 1).first)
        }
        return (folder, target)
    }
}
