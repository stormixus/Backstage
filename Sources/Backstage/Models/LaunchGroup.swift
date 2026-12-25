import Foundation

struct LaunchGroup: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var members: [String]

    static func validated(_ groups: [Self]) -> [Self] {
        let known = Product.catalog.filter { $0.bundleID != nil }.map(\.id)
        var names = Set<String>()
        var ids = Set<UUID>()
        return groups.compactMap { group -> Self? in
            let name = String(group.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
            let members = known.filter(group.members.contains)
            guard !name.isEmpty, !name.contains(where: \.isNewline), !members.isEmpty,
                  ids.insert(group.id).inserted, names.insert(name.lowercased()).inserted else { return nil }
            return Self(id: group.id, name: name, members: members)
        }
    }

    static func read(from defaults: UserDefaults) -> [Self] {
        guard let data = defaults.data(forKey: "BackstageLaunchGroups"),
              let groups = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return validated(groups)
    }

    // Kept outside backups: restoring a file must not turn on automatic launching.
    static let loginKey = "BackstageLoginGroup"

    static func readLoginID(from defaults: UserDefaults) -> UUID? {
        defaults.string(forKey: loginKey).flatMap(UUID.init(uuidString:))
    }
}
