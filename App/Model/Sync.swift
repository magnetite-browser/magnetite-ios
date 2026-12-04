import Foundation
import Observation
import UIKit

/// This device's place in a sync chain. It reads the chain's sidebar and
/// archive. Its changes to them show at once, marked `pending`, and the core
/// writes them into the chain with the next `exchange` (see the core's notes
/// on how, and on when a desktop is asked to make them).
@MainActor @Observable
final class Sync {
    private(set) var sidebar: Sidebar?
    /// The chain's closed tabs, newest first.
    private(set) var archive: [Archived] = []
    private(set) var server: String?
    private(set) var busy = false
    private(set) var lastError: String?
    private(set) var lastSync: Date?

    var joined: Bool { server != nil }

    @ObservationIgnored private let keychain = Keychain(service: "org.magnetitebrowser.ios.sync")
    @ObservationIgnored private let serverKey = "sync.server"
    /// Asked again when the app comes to the front after this long.
    @ObservationIgnored private let interval: TimeInterval = 5 * 60

    /// Where the core keeps the sidebar it last read.
    private var dir: String {
        URL.applicationSupportDirectory.appending(path: "sync").path(percentEncoded: false)
    }

    init() {
        guard let server = UserDefaults.standard.string(forKey: serverKey), keychain.read() != nil else {
            return
        }
        self.server = server
        sidebar = cached(dir: dir)
        archive = cachedArchive(dir: dir)
    }

    /// Join the chain of the 24 `words` on `server`. The caller reads it next.
    func join(server: String, words: String) async {
        busy = true
        lastError = nil
        do {
            let secret = try await Task.detached { try MagnetiteCore.join(server: server, words: words) }.value
            guard keychain.write(secret) else {
                throw SyncError.Storage(message: "The sync code could not be stored on this device.")
            }
            UserDefaults.standard.set(server, forKey: serverKey)
            self.server = server
            busy = false
        } catch {
            lastError = Self.text(of: error)
            busy = false
        }
    }

    /// Forget the code and the sidebar here. The chain and the other devices
    /// stay as they are.
    func leave() {
        generation += 1
        keychain.remove()
        UserDefaults.standard.removeObject(forKey: serverKey)
        forget(dir: dir)
        server = nil
        sidebar = nil
        archive = []
        lastError = nil
        lastSync = nil
    }

    func refresh() async {
        guard let server, let secret = keychain.read(), !busy else { return }
        busy = true
        defer { busy = false }
        let (dir, session) = (dir, generation)
        do {
            let (newer, closed) = try await Task.detached {
                let newer = try MagnetiteCore.refresh(server: server, secret: secret, dir: dir)
                return (newer, try MagnetiteCore.refreshArchive(server: server, secret: secret, dir: dir))
            }.value
            guard stillJoined(since: session) else { return }
            if let newer { sidebar = newer }
            archive = closed
            lastError = nil
            lastSync = .now
        } catch {
            lastError = Self.text(of: error)
        }
    }

    /// Joined, and the last sync is a while ago.
    var due: Bool {
        joined && lastSync.map { Date.now.timeIntervalSince($0) > interval } ?? true
    }

    static let sharesTabsKey = "sync.sharesTabs"
    /// Whether the chain's other devices see the tabs open here.
    var sharesTabs: Bool {
        UserDefaults.standard.object(forKey: Self.sharesTabsKey) as? Bool ?? true
    }

    /// This install, as the chain's other devices see it.
    private var device: Device {
        let key = "device.id"
        let id = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return Device(id: id, name: UIDevice.current.name)
    }

    /// Write the changes made here into the chain, and tell it which
    /// `tabs` are open here. Returns the ids of the tabs another device took
    /// over; none when it could not be asked.
    func exchange(_ tabs: [DeviceTab]) async -> [String] {
        guard let server, let secret = keychain.read() else { return [] }
        let (device, dir, session) = (device, dir, generation)
        do {
            let taken = try await Task.detached {
                try MagnetiteCore.exchange(server: server, secret: secret, device: device, tabs: tabs, dir: dir)
            }.value
            guard stillJoined(since: session) else { return [] }
            // What was written is no longer waiting.
            show()
            return taken
        } catch {
            lastError = Self.text(of: error)
            return []
        }
    }

    // MARK: Changes to the sidebar

    /// Pin `url` last in `space`'s pinned tree.
    func pin(_ url: URL, title: String, in space: Space) async {
        await change { try MagnetiteCore.pin(dir: $0, space: space.id, url: url.absoluteString, title: title) }
    }

    /// Make `url` a favorite of `space`'s profile.
    func addFavorite(_ url: URL, title: String, in space: Space) async {
        await change { try MagnetiteCore.addFavorite(dir: $0, space: space.id, url: url.absoluteString, title: title) }
    }

    /// A new space after the others, with the desktop's default icon and
    /// colour unless others are given.
    func newSpace(named title: String, icon: String? = nil, accent: Accent? = nil) async {
        let before = Set(sidebar?.spaces.map(\.id) ?? [])
        await change { try MagnetiteCore.newSpace(dir: $0, title: title, icon: icon) }
        // The space this made, to give it its colour: the change after it.
        if let accent, let made = sidebar?.spaces.first(where: { !before.contains($0.id) }) {
            await setColor(accent, of: made.id)
        }
    }

    /// Name the space, folder, pinned page or favorite `item` `title`.
    func rename(_ item: String, to title: String) async {
        await change { try MagnetiteCore.rename(dir: $0, item: item, title: title) }
    }

    /// Give space `space` the icon `icon`, one of the desktop's (`SpaceIcon`);
    /// none: no icon of its own.
    func setIcon(_ icon: String?, of space: String) async {
        await change { try MagnetiteCore.setSpaceIcon(dir: $0, space: space, icon: icon) }
    }

    /// Give space `space` the colour `accent`; none: no colour of its own.
    func setColor(_ accent: Accent?, of space: String) async {
        await change { try MagnetiteCore.setSpaceColor(dir: $0, space: space, accent: accent) }
    }

    /// Put space `space` before space `before`; last without one.
    func moveSpace(_ space: String, before: String?) async {
        await change { try MagnetiteCore.moveSpace(dir: $0, space: space, before: before) }
    }

    /// Delete space `space`: its pinned and Today tabs go to the archive,
    /// its bookmarks go with it. The chain's last space stays.
    func removeSpace(_ space: String) async {
        await change { try MagnetiteCore.removeSpace(dir: $0, space: space) }
    }

    /// Put favorite `item` before favorite `before` among the favorites of
    /// all profiles; last without one.
    func moveFavorite(_ item: String, before: String?) async {
        await change { try MagnetiteCore.moveFavorite(dir: $0, item: item, before: before) }
    }

    /// A new folder named `title`, last in the pinned tree of `space`, or
    /// last in its folder `parent`.
    func newFolder(named title: String, in space: String, parent: String?) async {
        await change { try MagnetiteCore.newFolder(dir: $0, space: space, title: title, parent: parent) }
    }

    /// Put pinned tab or folder `item` into folder `folder` of its space
    /// (none: the top of the pinned tree), before `before` there; last
    /// without one.
    func movePinned(_ item: String, into folder: String?, before: String?) async {
        await change { try MagnetiteCore.movePinned(dir: $0, item: item, folder: folder, before: before) }
    }

    /// Remove folder `folder` of a pinned tree; what is in it stays where
    /// the folder was.
    func removeFolder(_ folder: String) async {
        await change { try MagnetiteCore.removeFolder(dir: $0, folder: folder) }
    }

    /// Save `url` as a bookmark of `space`, first of its bookmarks.
    func addBookmark(_ url: URL, title: String, in space: Space) async {
        await change { try MagnetiteCore.addBookmark(dir: $0, space: space.id, url: url.absoluteString, title: title) }
    }

    /// Remove bookmark `item`, for good.
    func removeBookmark(_ item: String) async {
        await change { try MagnetiteCore.removeBookmark(dir: $0, item: item) }
    }

    /// Unpin pinned page `item`, or remove favorite `item`. It goes to the
    /// archive.
    func remove(_ item: String) async {
        await change { try MagnetiteCore.remove(dir: $0, item: item) }
    }

    /// Bring archived tab `item` back as a Today tab of its space.
    func restore(_ item: String) async {
        await change { try MagnetiteCore.restore(dir: $0, item: item) }
    }

    /// Remove archived tab `item` from the archive for good.
    func forgetArchived(_ item: String) async {
        await change {
            _ = try MagnetiteCore.forgetArchived(dir: $0, item: item)
            return cached(dir: $0)
        }
    }

    /// A tab closed here goes to the chain's archive.
    func archiveClosed(id: String, space: String, url: String, title: String) async {
        await change {
            _ = try MagnetiteCore.archiveClosed(dir: $0, space: space, id: id, url: url, title: title)
            return cached(dir: $0)
        }
    }

    /// Show the sidebar and archive as the core keeps them now.
    private func show() {
        if let kept = cached(dir: dir) { sidebar = kept }
        archive = cachedArchive(dir: dir)
    }

    /// Goes up when the device leaves its chain: what a call started before
    /// brings back belongs to the chain left.
    @ObservationIgnored private var generation = 0

    /// Whether the device is still in the chain it was in at `session`. If
    /// it left meanwhile and is in none now, what the call wrote for the
    /// chain left goes again.
    private func stillJoined(since session: Int) -> Bool {
        if session == generation { return true }
        if !joined { forget(dir: dir) }
        return false
    }

    /// Keep a change until it is written and show the sidebar and archive
    /// with it.
    private func change(_ make: @escaping @Sendable (String) throws -> Sidebar?) async {
        let (dir, session) = (dir, generation)
        do {
            let shown = try await Task.detached(operation: { try make(dir) }).value
            guard stillJoined(since: session) else { return }
            if let shown { sidebar = shown }
            archive = cachedArchive(dir: dir)
        } catch {
            lastError = Self.text(of: error)
        }
    }

    private static func text(of error: Error) -> String {
        guard let error = error as? SyncError else { return error.localizedDescription }
        let message = switch error {
        case let .NotACode(message), let .Address(message), let .NoChain(message), let .Empty(message),
             let .Server(message), let .Unreadable(message), let .Storage(message): message
        }
        return message.prefix(1).uppercased() + message.dropFirst() + "."
    }
}

/// The core's functions under a name, where a method of the same name is
/// in scope.
enum MagnetiteCore {
    static func join(server: String, words: String) throws -> String {
        try Magnetite.join(server: server, words: words)
    }

    static func refresh(server: String, secret: String, dir: String) throws -> Sidebar? {
        try Magnetite.refresh(server: server, secret: secret, dir: dir)
    }

    static func refreshArchive(server: String, secret: String, dir: String) throws -> [Archived] {
        try Magnetite.refreshArchive(server: server, secret: secret, dir: dir)
    }

    static func restore(dir: String, item: String) throws -> Sidebar? {
        try Magnetite.restore(dir: dir, item: item)
    }

    static func forgetArchived(dir: String, item: String) throws -> [Archived] {
        try Magnetite.forgetArchived(dir: dir, item: item)
    }

    static func archiveClosed(dir: String, space: String, id: String, url: String, title: String) throws -> [Archived] {
        try Magnetite.archiveClosed(dir: dir, space: space, id: id, url: url, title: title)
    }

    static func exchange(server: String, secret: String, device: Device, tabs: [DeviceTab], dir: String) throws -> [String] {
        try Magnetite.exchange(server: server, secret: secret, device: device, tabs: tabs, dir: dir)
    }

    static func pin(dir: String, space: String, url: String, title: String) throws -> Sidebar? {
        try Magnetite.pin(dir: dir, space: space, url: url, title: title)
    }

    static func addFavorite(dir: String, space: String, url: String, title: String) throws -> Sidebar? {
        try Magnetite.addFavorite(dir: dir, space: space, url: url, title: title)
    }

    static func newSpace(dir: String, title: String, icon: String?) throws -> Sidebar? {
        try Magnetite.newSpace(dir: dir, title: title, icon: icon)
    }

    static func rename(dir: String, item: String, title: String) throws -> Sidebar? {
        try Magnetite.rename(dir: dir, item: item, title: title)
    }

    static func remove(dir: String, item: String) throws -> Sidebar? {
        try Magnetite.remove(dir: dir, item: item)
    }

    static func moveFavorite(dir: String, item: String, before: String?) throws -> Sidebar? {
        try Magnetite.moveFavorite(dir: dir, item: item, before: before)
    }

    static func newFolder(dir: String, space: String, title: String, parent: String?) throws -> Sidebar? {
        try Magnetite.newFolder(dir: dir, space: space, title: title, parent: parent)
    }

    static func movePinned(dir: String, item: String, folder: String?, before: String?) throws -> Sidebar? {
        try Magnetite.movePinned(dir: dir, item: item, folder: folder, before: before)
    }

    static func removeFolder(dir: String, folder: String) throws -> Sidebar? {
        try Magnetite.removeFolder(dir: dir, folder: folder)
    }

    static func addBookmark(dir: String, space: String, url: String, title: String) throws -> Sidebar? {
        try Magnetite.addBookmark(dir: dir, space: space, url: url, title: title)
    }

    static func removeBookmark(dir: String, item: String) throws -> Sidebar? {
        try Magnetite.removeBookmark(dir: dir, item: item)
    }

    static func setSpaceIcon(dir: String, space: String, icon: String?) throws -> Sidebar? {
        try Magnetite.setSpaceIcon(dir: dir, space: space, icon: icon)
    }

    static func setSpaceColor(dir: String, space: String, accent: Accent?) throws -> Sidebar? {
        try Magnetite.setSpaceColor(dir: dir, space: space, accent: accent)
    }

    static func moveSpace(dir: String, space: String, before: String?) throws -> Sidebar? {
        try Magnetite.moveSpace(dir: dir, space: space, before: before)
    }

    static func removeSpace(dir: String, space: String) throws -> Sidebar? {
        try Magnetite.removeSpace(dir: dir, space: space)
    }
}
