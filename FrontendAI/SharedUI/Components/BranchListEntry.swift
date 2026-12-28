import Foundation

/// Shared by the history and persona lists. Input order determines sibling order.
struct BranchListEntry<Item: Identifiable>: Identifiable {
    let item: Item
    let depth: Int
    let childCount: Int
    let isExpanded: Bool
    var id: Item.ID { item.id }

    static func visible(
        in items: [Item], expanded: Set<UUID>,
        key: (Item) -> UUID?, parent: (Item) -> UUID?
    ) -> [Self] {
        let keys = Set(items.compactMap(key))
        let groups = Dictionary(grouping: items) { item -> UUID? in
            guard let id = parent(item), id != key(item), keys.contains(id) else { return nil }
            return id
        }
        var entries: [Self] = []
        var visited = Set<Item.ID>()
        for root in groups[nil] ?? [] {
            var stack = [(root, 0)]
            while let (item, depth) = stack.popLast() {
                guard visited.insert(item.id).inserted else { continue }
                let children = key(item).flatMap { groups[$0] } ?? []
                let isExpanded = key(item).map(expanded.contains) == true
                entries.append(Self(item: item, depth: depth,
                                    childCount: children.count, isExpanded: isExpanded))
                if isExpanded {
                    stack.append(contentsOf: children.reversed().map { ($0, depth + 1) })
                }
            }
        }
        return entries
    }
}
