import Foundation
import BackCore

struct PortalBackup: Equatable {
    static let limit = 1_048_576
    let settings: Preferences
    // nil is the legacy settings-only format. An empty list deliberately clears the groups.
    let groups: [LaunchGroup]?

    var summary: String {
        guard let groups else { return "이전 백업 · 현재 앱 묶음 유지" }
        return "현재 앱 묶음을 백업의 \(groups.count)개로 교체"
    }

    func encoded() throws -> Data {
        let preferences = try settings.encoded()
        guard let groups else { return preferences }
        let object: [String: Any] = [
            "format": "Backstage/2",
            "settings": try JSONSerialization.jsonObject(with: preferences),
            "groups": try JSONSerialization.jsonObject(with: JSONEncoder().encode(groups))
        ]
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
        _ = try Self.decode(data)
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= limit,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Preferences.Invalid.format
        }
        if object["format"] == nil {
            return Self(settings: try Preferences.decode(data), groups: nil)
        }
        guard Set(object.keys) == ["format","settings","groups"],
              object["format"] as? String == "Backstage/2",
              let settings = object["settings"] as? [String: Any],
              let records = object["groups"] as? [[String: Any]],
              records.allSatisfy({ Set($0.keys) == ["id","name","members"] }) else {
            throw Preferences.Invalid.format
        }
        // JSONSerialization silently drops duplicate keys. Count object separators
        // outside strings, including when a group's display name contains punctuation.
        var inString = false, escaped = false, separators = 0
        for byte in data {
            if escaped { escaped = false }
            else if byte == 92 && inString { escaped = true }
            else if byte == 34 { inString.toggle() }
            else if !inString && byte == 58 { separators += 1 }
        }
        guard separators == 7 + records.count * 3 else { throw Preferences.Invalid.format }
        let value = try Preferences.decode(JSONSerialization.data(withJSONObject: settings))
        let groups = try JSONDecoder().decode([LaunchGroup].self, from: JSONSerialization.data(withJSONObject: records))
        guard LaunchGroup.validated(groups) == groups else { throw Preferences.Invalid.format }
        return Self(settings: value, groups: groups)
    }
}
