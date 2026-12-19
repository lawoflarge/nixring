import Foundation
import NixringCore

/// A public file contains no user data. A successful empty file clears an older list.
enum RemoteBlocklist {
    static let url = URL(string: "https://nixring.vercel.app/blocklist.json")!
    static func fetch() async -> [BlocklistEntry]? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpShouldHandleCookies = false
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200, http.url == url else { return nil }
            return BundledBlocklist.reviewed(data, source: .remote)
        } catch {
            return nil
        }
    }
}
