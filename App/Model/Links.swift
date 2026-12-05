import Foundation
import UIKit

/// Links without their tracking parameters (`utm_source`, `fbclid` and the
/// like), as the desktop takes them out: when a link is copied or shared,
/// and when one comes in from another app. Each can be turned off in
/// Settings → Links. The rules are the core's, the desktop's own.
enum Links {
    static let copiedKey = "links.cleanCopied"
    static let openedKey = "links.cleanOpened"

    private static func on(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    /// `url` as it is copied or shared.
    static func shared(_ url: URL) -> URL {
        guard on(copiedKey) else { return url }
        return URL(string: cleanLink(url: url.absoluteString)) ?? url
    }

    /// `url` as it is opened when another app hands it over: one with a
    /// signature stays whole.
    static func opened(_ url: URL) -> URL {
        guard on(openedKey) else { return url }
        return URL(string: cleanOpenedLink(url: url.absoluteString)) ?? url
    }

    /// Put `url` on the clipboard, as `shared` gives it.
    static func copy(_ url: URL) {
        UIPasteboard.general.url = shared(url)
    }
}
