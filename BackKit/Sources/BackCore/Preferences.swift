import Foundation

public struct Preferences: Codable, Equatable, Sendable {
    public static let bindings = ["Clipback", "Folderback", "Snapback 영역", "Snapback 창", "Snapback 전체", "Snapback 녹화", "Snapback OCR"]
    public var schema = 1
    public var announce = true
    public var refreshSeconds = 10
    public var shortcuts = ["⇧⌘V", "⌥⌘J", "⌃⇧⌘4", "⌃⇧⌘5", "⌃⇧⌘3", "⌃⇧⌘6", "⌃⇧⌘2"]
    public init() {}

    public enum Invalid: LocalizedError {
        case format, shortcut
        public var errorDescription: String? {
            switch self {
            case .format: "지원하지 않는 형식, 버전 또는 설정값입니다."
            case .shortcut: "보조 키(⌃⌥⇧⌘)와 영문자 또는 숫자 하나를 조합하세요."
            }
        }
    }

    public static func normalized(_ raw: String) throws -> String {
        let mods = "⌃⌥⇧⌘"
        let input = raw.trimmingCharacters(in: .whitespaces).uppercased()
        let prefix = input.dropLast()
        guard (2...5).contains(input.count), let key = input.last, key.isASCII,
              key.isLetter || key.isNumber, prefix.allSatisfy(mods.contains),
              Set(prefix).count == prefix.count else { throw Invalid.shortcut }
        return mods.filter(prefix.contains) + String(key)
    }

    public static func decode(_ data: Data) throws -> Self {
        // The schema is flat and none of its allowed strings contain colons.
        // Count separators before JSONDecoder can silently collapse duplicate keys.
        guard data.count <= 16384, data.filter({ $0 == 58 }).count == 4,
              let json = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              Set(json.keys) == ["schema", "announce", "refreshSeconds", "shortcuts"],
              var value = try? JSONDecoder().decode(Self.self, from: data),
              value.schema == 1, [5,10,30,60].contains(value.refreshSeconds),
              value.shortcuts.count == bindings.count else { throw Invalid.format }
        value.shortcuts = try value.shortcuts.map(normalized)
        return value
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(Self.decode(encoder.encode(self)))
    }

    public var conflicts: [String] {
        let groups = Dictionary(grouping: shortcuts.indices, by: { shortcuts[$0] })
        return groups.keys.sorted().compactMap { key in
            guard let indices = groups[key], indices.count > 1 else { return nil }
            return key + "  " + indices.map { Self.bindings[$0] }.joined(separator: " · ")
        }
    }
}
