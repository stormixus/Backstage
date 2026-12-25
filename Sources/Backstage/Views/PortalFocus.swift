enum PortalFocus: Hashable {
    case search, filter, detail(String), action(String)

    func replacement(before: [String], after: [String]) -> Self? {
        switch self {
        case .search, .filter: return nil
        case .detail(let id), .action(let id):
            guard let index = before.firstIndex(of: id), !after.contains(id) else { return nil }
            return after.isEmpty ? .search : .detail(after[min(index, after.count - 1)])
        }
    }
}
