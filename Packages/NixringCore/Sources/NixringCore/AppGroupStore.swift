import Foundation

/// Reads/writes the single JSON state file shared between the app and both extensions.
/// Uses the App Group container by default; a custom container URL can be injected for tests.
public final class AppGroupStore {
    public static let defaultFileName = "nixring-data.json"

    private let fileURL: URL?
    public let groupID: String?

    /// Real app / extension use.
    public init(groupID: String, fileName: String = AppGroupStore.defaultFileName) {
        self.groupID = groupID
        self.fileURL = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appendingPathComponent(fileName)
    }

    /// Testing / custom location.
    public init(containerURL: URL, fileName: String = AppGroupStore.defaultFileName) {
        self.groupID = nil
        self.fileURL = containerURL.appendingPathComponent(fileName)
    }

    /// False when the App Group container is unavailable (mis-provisioned entitlement).
    public var isAvailable: Bool { fileURL != nil }

    private static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
    private static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    /// A fresh installation is empty. A locked or corrupt file must never be treated
    /// as a fresh installation and then overwritten by a toggle or purchase refresh.
    public func read() throws -> NixringData {
        guard let url = fileURL else { throw CocoaError(.fileReadNoPermission) }
        let bytes: Data
        do {
            bytes = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return .empty
        }
        var value = try Self.makeDecoder().decode(NixringData.self, from: bytes)
        // Legacy installations saved only a Boolean. Do not infer a subscription
        // deadline while the host app has not yet verified the current receipt.
        if value.settings.proUntil == nil { value.settings.isPro = false }
        if value.remoteVersion != BundledBlocklist.formatVersion {
            value.cachedRemote.removeAll()
            value.stats.lastUpdated = nil
            value.remoteVersion = BundledBlocklist.formatVersion
        }
        if value.smsRules.keywords == SmsRules.legacyKeywords {
            value.smsRules.keywords = SmsRules.defaultKeywords
        }
        return value
    }

    public func load() -> NixringData {
        (try? read()) ?? .empty
    }

    @discardableResult
    public func save(_ value: NixringData) -> Bool {
        guard let url = fileURL, let data = try? Self.makeEncoder().encode(value) else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Load, mutate, save, and return the new value.
    @discardableResult
    public func update(_ transform: (inout NixringData) -> Void) -> NixringData {
        guard var d = try? read() else { return .empty }
        transform(&d)
        save(d)
        return d
    }

    // MARK: - Counters (separate file, extension-owned)

    private var countersURL: URL? { fileURL?.deletingLastPathComponent().appendingPathComponent("nixring-counters.json") }

    public func loadCounters() -> NixringCounters {
        guard let url = countersURL, let data = try? Data(contentsOf: url) else { return .zero }
        return (try? Self.makeDecoder().decode(NixringCounters.self, from: data)) ?? .zero
    }

    @discardableResult
    public func saveCounters(_ value: NixringCounters) -> Bool {
        guard let url = countersURL, let data = try? Self.makeEncoder().encode(value) else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch { return false }
    }

    /// Record one filtered message. `now` is injectable for tests.
    public func bumpTextsFiltered(promotion: Bool, now: Date = Date()) {
        var c = loadCounters()
        if promotion { c.textsPromotion += 1 } else { c.textsFiltered += 1 }
        c.lastFiltered = now
        saveCounters(c)
    }
}
