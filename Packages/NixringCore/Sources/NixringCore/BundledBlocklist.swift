import Foundation

/// On-disk format of the bundled + remote blocklist files.
public struct BlocklistFile: Codable, Sendable {
    public var version: Int
    public var updated: String?
    public var entries: [BlocklistEntry]
    public init(version: Int = 1, updated: String? = nil, entries: [BlocklistEntry]) {
        self.version = version
        self.updated = updated
        self.entries = entries
    }
}

/// Loads and normalizes blocklist JSON (from the app bundle or a remote fetch).
public enum BundledBlocklist {

    public static let formatVersion = 2

    private struct List: Decodable {
        struct Item: Decodable {
            let e164: String
            let confirmed: Bool
        }
        let version: Int
        let entries: [Item]
    }

    /// An empty current list revokes the previous feed. Invalid or legacy responses do not.
    public static func reviewed(_ data: Data, source: EntrySource) -> [BlocklistEntry]? {
        guard let file = try? JSONDecoder().decode(List.self, from: data),
              file.version == formatVersion, file.entries.count <= Entitlement.maxGeneratedEntries else { return nil }
        var numbers = Set<String>()
        var items: [BlocklistEntry] = []
        for item in file.entries {
            guard item.confirmed, PhoneNumber.international(item.e164) == item.e164,
                  numbers.insert(item.e164).inserted else { return nil }
            items.append(BlocklistEntry(e164: item.e164, source: source))
        }
        return items
    }

    /// Decode raw JSON `Data` into entries, stamping every entry with `source`.
    public static func decode(_ data: Data, source: EntrySource = .bundled) -> [BlocklistEntry] {
        guard let file = try? JSONDecoder().decode(BlocklistFile.self, from: data) else { return [] }
        return file.entries.map { entry in
            var e = entry
            e.source = source
            // normalize on the way in so equality/Int64 conversion is consistent
            if let n = PhoneNumber.normalize(e.e164) { e.e164 = n }
            return e
        }
    }

    /// Load the blocklist that ships in a bundle (looks up `blocklist.json`).
    public static func loadBundled(from bundle: Bundle, resource: String = "blocklist", ext: String = "json") -> [BlocklistEntry] {
        guard let url = bundle.url(forResource: resource, withExtension: ext),
              let data = try? Data(contentsOf: url) else { return [] }
        return reviewed(data, source: .bundled) ?? []
    }
}
