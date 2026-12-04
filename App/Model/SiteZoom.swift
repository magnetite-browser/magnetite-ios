import Foundation

/// The text size chosen for a site, kept for its pages in every tab and
/// for the next start, as the desktop keeps a site's zoom.
enum SiteZoom {
    private static let key = "zoom.sites"

    /// The size for the pages of `url`'s site; 1: the site's own.
    static func of(_ url: URL?) -> CGFloat {
        guard let url, let host = url.host?.lowercased() else { return 1 }
        let sizes = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        return CGFloat(sizes[host] ?? 1)
    }

    /// Keep `zoom` for the site of `url`; the site's own size is not kept.
    static func keep(_ zoom: CGFloat, for url: URL?) {
        guard let host = url?.host?.lowercased() else { return }
        var sizes = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        sizes[host] = zoom == 1 ? nil : Double(zoom)
        UserDefaults.standard.set(sizes, forKey: key)
    }
}
