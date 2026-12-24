import CryptoKit
import Foundation
import Observation
import UIKit
import WebKit

/// A tab open on this device. Tabs are not synced: the chain's sidebar is
/// what the desktop wrote, and a tab opened from it lives here only.
struct Tab: Identifiable, Codable, Equatable {
    var id = UUID()
    /// The space it was opened in; its pages use that space's profile.
    var space: String
    var url: URL
    var title = ""
    /// The sidebar item it was opened from, so that item shows it again.
    var origin: String?
    /// When it was last on screen; none: not since this was kept.
    var used: Date?

    /// What a row shows: the page's title, or its site while it has none.
    var label: String { title.isEmpty ? Address.site(of: url) : title }
}

/// The tabs of this device, the space in front, and the pages behind them.
@MainActor @Observable
final class Browser {
    let sync = Sync()
    let history = BrowsingHistory()
    let blocker = ContentBlocker()
    let downloads = Downloads()
    let snapshots = Snapshots()
    private(set) var tabs: [Tab] = []
    /// Tabs sent to the desktop that no desktop has opened yet.
    private(set) var sent: [Tab] = []
    /// The tab on screen; none: the sidebar is the start page.
    private(set) var front: Tab.ID? {
        // The page that leaves the screen: as it looked last.
        willSet { if front != newValue { snapshot() } }
        didSet {
            guard front != oldValue else { return }
            // The tab that left the screen was in use until now.
            if let left = tabs.firstIndex(where: { $0.id == oldValue }) { tabs[left].used = Date() }
            cameToFront()
        }
    }
    private(set) var spaceID: String


    /// The pages loaded right now, by tab. A tab without one loads when shown.
    @ObservationIgnored private var pages: [Tab.ID: WebPage] = [:]
    /// Data stores of private profiles: they live as long as the app runs.
    @ObservationIgnored private var privateStores: [String: WKWebsiteDataStore] = [:]
    @ObservationIgnored private var memoryWarning: NSObjectProtocol?
    /// The tabs that were on screen since the app started. A page loaded
    /// ahead of its turn (`loadAhead`) is no visit before its tab is one.
    @ObservationIgnored private var seen: Set<Tab.ID> = []
    @ObservationIgnored private var ahead: Task<Void, Never>?

    /// The space of a device that is in no chain.
    static let home = Space(id: "home", title: "Home", icon: "home", accent: nil, profileId: "home",
                            ephemeral: false, favorites: [], pinned: [], today: [], bookmarks: [], pending: false)

    /// This phone's private space, after the others, as the desktop has one:
    /// its pages keep no history, their cookies and logins go when the app
    /// ends, its tabs are neither listed for other devices nor kept for the
    /// next start. It is not the chain's: nothing in it syncs.
    static let privateSpace = Space(id: "phone-private", title: String(localized: "Private"), icon: "mask",
                                    accent: Accent(red: 0.62, green: 0.62, blue: 0.68), profileId: "phone-private",
                                    ephemeral: true, favorites: [], pinned: [], today: [], bookmarks: [],
                                    pending: false)

    private struct Saved: Codable {
        var tabs: [Tab]
        var front: Tab.ID?
        var space: String
        var sent: [Tab]?
    }

    private static let file = URL.applicationSupportDirectory.appending(path: "tabs.json")

    init() {
        let saved = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        // A tab kept before its last use was: unused from now on.
        tabs = (saved?.tabs ?? []).map { tab in
            var tab = tab
            tab.used = tab.used ?? Date()
            return tab
        }
        sent = saved?.sent ?? []
        front = saved?.front
        spaceID = saved?.space ?? Self.home.id
        settle()
        cameToFront()
        snapshots.keepOnly(Set(tabs.map(\.id)))
        memoryWarning = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.unloadHidden() }
        }
    }

    // MARK: Spaces

    var spaces: [Space] { (sync.sidebar?.spaces ?? [Self.home]) + [Self.privateSpace] }

    /// Whether `tab` is in this phone's private space.
    func isPrivate(_ tab: Tab) -> Bool { tab.space == Self.privateSpace.id }
    var space: Space { spaces.first { $0.id == spaceID } ?? spaces[0] }
    var frontTab: Tab? { tabs.first { $0.id == front } }

    func tabs(in space: Space) -> [Tab] { tabs.filter { $0.space == space.id } }

    /// A tab is on screen. If its page was loaded ahead, this is its visit;
    /// and the pages of the tabs beside it load now, a moment later, so a
    /// swipe along the bar brings in a page and not an empty one. They stay
    /// loaded as any page does: until memory runs short (`unloadHidden`).
    private func cameToFront() {
        ahead?.cancel()
        guard let tab = frontTab else { return }
        if let i = tabs.firstIndex(where: { $0.id == tab.id }) { tabs[i].used = Date() }
        // Only an address the page committed: one still on its way is
        // recorded as it commits (`page(for:)`), or not, if it fails.
        if seen.insert(tab.id).inserted, let page = pages[tab.id], page.leavesTrace,
           let url = page.view.backForwardList.currentItem?.url, ["http", "https"].contains(url.scheme ?? "") {
            history.visit(url, title: page.title)
        }
        ahead = Task { [weak self] in
            // The page in front first.
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled, front == tab.id else { return }
            for beside in [neighbour(newer: true), neighbour(newer: false)].compactMap({ $0 }) {
                _ = page(for: beside)
            }
        }
    }

    func show(space: Space) {
        spaceID = space.id
        save()
    }

    /// After the sidebar changed: tabs of a space that is gone, open or
    /// sent, move to the first one, and the space in front is one that
    /// exists.
    func settle() {
        let known = Set(spaces.map(\.id))
        let first = spaces[0].id
        for i in tabs.indices where !known.contains(tabs[i].space) {
            tabs[i].space = first
            pages[tabs[i].id] = nil
        }
        for i in sent.indices where !known.contains(sent[i].space) {
            sent[i].space = first
        }
        if !known.contains(spaceID) { spaceID = first }
        if frontTab == nil { front = nil }
        save()
    }

    // MARK: Tabs

    /// Open `url` in a new tab of `space` (the one in front) and show it.
    /// With `inBackground`, the tab opens behind the one in front.
    func open(_ url: URL, origin: String? = nil, inBackground: Bool = false, in space: Space? = nil) {
        let tab = Tab(space: (space ?? self.space).id, url: url, origin: origin, used: Date())
        tabs.insert(tab, at: 0)
        if !inBackground {
            front = tab.id
            spaceID = tab.space
        }
        save()
    }

    /// Show the tab of sidebar item `page`, opening one if there is none.
    func open(_ page: Page) {
        if let tab = tabs.first(where: { $0.origin == page.id && $0.space == space.id }) {
            show(tab)
        } else if let url = URL(string: page.url) {
            open(url, origin: page.id)
        }
    }

    /// Go to what the address field holds: in the tab in front, else a new one.
    func go(_ text: String) {
        Address.url(for: text).map(load)
    }

    /// Load `url` in the tab in front, else in a new one.
    func load(_ url: URL) {
        if let tab = frontTab {
            page(for: tab).view.load(URLRequest(url: url))
        } else {
            open(url)
        }
    }

    func show(_ tab: Tab) {
        spaceID = tab.space
        front = tab.id
        save()
    }

    /// Back to the sidebar; the tab stays open.
    func showSidebar() {
        front = nil
        save()
    }

    /// How often a new tab was asked for. The bar on screen watches it and
    /// takes the keyboard for the address.
    private(set) var newTabs = 0

    /// A new tab: the start page of `space` (the one in front), typing an
    /// address. The tab itself opens with the address.
    func newTab(in space: Space? = nil) {
        if let space { spaceID = space.id }
        front = nil
        newTabs += 1
        save()
    }

    /// The tab beside the one in front, among those of its space: the one
    /// opened after it (`newer`) or before it. None at that end of the row.
    func neighbour(newer: Bool) -> Tab? {
        guard let tab = frontTab else { return nil }
        // Newest first, as the sidebar lists them.
        let row = tabs.filter { $0.space == tab.space }
        guard let i = row.firstIndex(of: tab) else { return nil }
        let next = newer ? i - 1 : i + 1
        return row.indices.contains(next) ? row[next] : nil
    }

    /// Move `tab` to `space`. Its page loads again there, with that space's
    /// cookies and logins; the sidebar item it was opened from stays behind.
    func move(_ tab: Tab, to space: Space) {
        guard let i = tabs.firstIndex(where: { $0.id == tab.id }), tabs[i].space != space.id else { return }
        tabs[i].space = space.id
        tabs[i].origin = nil
        pages[tab.id] = nil
        // Its page loads again there: no picture of it as it was, which a
        // private space must not leave in the caches either.
        snapshots.forget(tab.id)
        // The tab on screen stays on screen, in its new space.
        if front == tab.id { spaceID = space.id }
        save()
        Task { await shareTabs() }
    }

    /// Put `tab` at the place of `target` in the row of their space; the
    /// tabs between them make room.
    func move(_ tab: Tab, toPlaceOf target: Tab) {
        guard tab.id != target.id, tab.space == target.space,
              let from = tabs.firstIndex(where: { $0.id == tab.id }),
              let to = tabs.firstIndex(where: { $0.id == target.id })
        else { return }
        tabs.insert(tabs.remove(at: from), at: to)
        save()
    }

    /// Open the page of `tab` once more, in a tab beside it, and show that.
    func duplicate(_ tab: Tab) {
        guard let i = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        let copy = Tab(space: tab.space, url: tabs[i].url, title: tabs[i].title, used: Date())
        tabs.insert(copy, at: i)
        show(copy)
    }

    /// Close `tab`. With `archived` it goes to the chain's archive, where
    /// every device can bring it back; not when it only moves elsewhere.
    func close(_ tab: Tab, archived: Bool = true) {
        if archived { archive(tab) }
        tabs.removeAll { $0.id == tab.id }
        pages[tab.id] = nil
        if front == tab.id { front = nil }
        snapshots.forget(tab.id)
        save()
    }

    /// A record of `tab` in the chain's archive. None for a private tab or
    /// one of a space that keeps nothing, none while Settings keeps the open
    /// tabs from the other devices, and none for a tab that shows a sidebar
    /// item: the item stays. None either for a page that is no web page:
    /// the tab keeps the last web address it had, so its loaded page says.
    private func archive(_ tab: Tab) {
        guard leavesRecord(tab) else { return }
        change { await $0.archiveClosed(id: tab.id.uuidString, space: tab.space, url: tab.url.absoluteString, title: tab.title) }
    }

    /// Whether closing `tab` leaves a record in the chain's archive (`archive`).
    private func leavesRecord(_ tab: Tab) -> Bool {
        guard sync.joined, sync.sharesTabs, tab.origin == nil, !isPrivate(tab),
              let space = sync.sidebar?.spaces.first(where: { $0.id == tab.space }), !space.ephemeral
        else { return false }
        return ["http", "https"].contains((pages[tab.id]?.url ?? tab.url).scheme?.lowercased() ?? "")
    }

    /// Delete `space` from the chain, as a desktop does: its pinned and
    /// Today tabs go to the chain's archive, and so do the tabs open in it
    /// here, before it goes; its bookmarks go with it. Another space shows.
    func delete(_ space: Space) {
        let open = tabs(in: space)
        let recorded = open.filter(leavesRecord)
        change { sync in
            // In this order: a closed tab is archived for a space the chain has.
            for tab in recorded {
                await sync.archiveClosed(id: tab.id.uuidString, space: tab.space, url: tab.url.absoluteString, title: tab.title)
            }
            await sync.removeSpace(space.id)
        }
        for tab in open { close(tab, archived: false) }
        if spaceID == space.id, let next = spaces.first(where: { $0.id != space.id }) { spaceID = next.id }
        save()
    }

    func closeAll(in space: Space) {
        for tab in tabs(in: space) { close(tab) }
    }

    // MARK: Tidying

    static let archiveAfterKey = "tabs.archiveAfterHours"
    /// After how long unused a tab is archived, in hours, as the desktop
    /// offers it; 0: never.
    static let archiveTimes = [12, 24, 168, 720, 0]

    private var archiveAfterHours: Int {
        UserDefaults.standard.object(forKey: Self.archiveAfterKey) as? Int ?? Self.archiveTimes[0]
    }

    /// Close the tabs that were not on screen for the time set in Settings,
    /// as the desktop archives its Today tabs. Only those that go to the
    /// chain's archive (`leavesRecord`), where they can be brought back: a
    /// tab that would be gone for good stays, and so does the one in front
    /// and one that shows a sidebar item.
    func archiveUnused() {
        let hours = archiveAfterHours
        guard hours > 0 else { return }
        let limit = Date().addingTimeInterval(-Double(hours) * 3600)
        for tab in tabs where tab.id != front && (tab.used ?? .distantFuture) < limit && leavesRecord(tab) {
            close(tab)
        }
    }

    /// The pinned page or favorite `tab` was opened from, if the page in
    /// the tab is another by now: where "Back to …" goes.
    func origin(of tab: Tab, showing url: URL?) -> Page? {
        guard let id = tab.origin, let space = spaces.first(where: { $0.id == tab.space }),
              let item = space.pinned.lazy.compactMap(\.item.page).first(where: { $0.id == id })
                ?? space.favorites.first(where: { $0.id == id }),
              let home = URL(string: item.url)
        else { return nil }
        func plain(_ url: URL) -> String {
            let text = url.absoluteString
            return text.hasSuffix("/") ? String(text.dropLast()) : text
        }
        return url.map(plain) == plain(home) ? nil : item
    }

    // MARK: Other devices

    /// Hand `url` to the desktop without opening it here, as a tab of
    /// `space`: the space of the page it came from, not the one in front.
    func sendToDesktop(_ url: URL, from space: Space) {
        sent.insert(Tab(space: space.id, url: url), at: 0)
        save()
        Task { await shareTabs() }
    }

    /// Hand `tab` to the desktop: it closes here and waits in `sent` until a
    /// desktop opened it.
    func sendToDesktop(_ tab: Tab) {
        close(tab, archived: false)
        sent.insert(tab, at: 0)
        save()
        Task { await shareTabs() }
    }

    /// Open a sent tab here again.
    func takeBack(_ tab: Tab) {
        forget(sent: tab)
        var tab = tab
        tab.used = Date()
        tabs.insert(tab, at: 0)
        show(tab)
    }

    func forget(sent tab: Tab) {
        sent.removeAll { $0.id == tab.id }
        save()
    }

    /// Make a change to the chain's sidebar or archive (`Sync`), then write
    /// it into the chain at once.
    func change(_ change: @escaping @MainActor (Sync) async -> Void) {
        Task {
            await change(sync)
            await shareTabs()
        }
    }

    /// Read the chain's sidebar, then tell the chain about the tabs here.
    func syncNow() async {
        await sync.refresh()
        settle()
        await shareTabs()
    }

    func syncIfDue() {
        if sync.due { Task { await syncNow() } }
    }

    /// List the tabs open here in the chain, and close those another device
    /// took over. Tabs of private spaces are never listed.
    func shareTabs() async {
        guard sync.joined else { return }
        // Twice at most: after closing what was taken, the list is sent
        // again without it, so the other device can forget the handover.
        for _ in 0..<2 {
            let taken = Set(await sync.exchange(sync.sharesTabs ? listed() : listed(sentOnly: true)))
            if taken.isEmpty { return }
            for tab in tabs where taken.contains(tab.id.uuidString) { close(tab, archived: false) }
            sent.removeAll { taken.contains($0.id.uuidString) }
            save()
        }
    }

    private func listed(sentOnly: Bool = false) -> [DeviceTab] {
        let known = Dictionary(uniqueKeysWithValues: (sync.sidebar?.spaces ?? []).map { ($0.id, $0) })
        func entry(_ tab: Tab, later: Bool) -> DeviceTab? {
            if isPrivate(tab) || known[tab.space]?.ephemeral == true { return nil }
            return DeviceTab(id: tab.id.uuidString, url: tab.url.absoluteString, title: tab.title,
                             space: known[tab.space]?.id, later: later)
        }
        let open = sentOnly ? [] : tabs.compactMap { entry($0, later: false) }
        return sent.compactMap { entry($0, later: true) } + open
    }

    // MARK: Pages

    /// The page of `tab`, loaded now if it was not.
    func page(for tab: Tab) -> WebPage {
        if let page = pages[tab.id] { return page }
        let space = spaces.first { $0.id == tab.space } ?? spaces[0]
        let page = WebPage(url: tab.url, store: store(for: space), blocker: blocker, downloads: downloads)
        let id = tab.id
        page.changed = { [weak self] url, title in self?.note(id, url: url, title: title) }
        // In the page's own space, whatever space is in front: a private
        // page's links stay private.
        page.opensTab = { [weak self] url, inBackground in self?.open(url, inBackground: inBackground, in: space) }
        page.leavesTrace = !space.ephemeral
        // Loaded, and a moment later drawn: its picture for the tab's card.
        page.loaded = { [weak self] in
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, self.front == id else { return }
                self.snapshot()
            }
        }
        page.closes = { [weak self] in
            if let self, let tab = tabs.first(where: { $0.id == id }) { close(tab) }
        }
        page.sendsToDesktop = { [weak self] url in
            guard let self, sync.joined, !isPrivate(tab) else { return nil }
            return { self.sendToDesktop(url, from: space) }
        }
        // Private spaces leave no history, as on the desktop.
        if !space.ephemeral {
            // Not for a page loaded ahead, until its tab was on screen.
            page.visited = { [weak self] in
                if let self, seen.contains(id) { history.visit($0, title: $1) }
            }
            page.named = { [weak self] in
                if let self, seen.contains(id) { history.name($0, title: $1) }
            }
        }
        pages[id] = page
        return page
    }

    private func note(_ id: Tab.ID, url: URL?, title: String) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        let before = tabs[i]
        if let url, ["http", "https"].contains(url.scheme ?? "") { tabs[i].url = url }
        tabs[i].title = title
        if tabs[i] != before { save() }
    }

    /// Cookies and logins of a space: one store per profile, so spaces with
    /// the same profile share them, as on the desktop.
    private func store(for space: Space) -> WKWebsiteDataStore {
        if space.ephemeral {
            if let store = privateStores[space.profileId] { return store }
            let store = WKWebsiteDataStore.nonPersistent()
            privateStores[space.profileId] = store
            return store
        }
        return WKWebsiteDataStore(forIdentifier: Self.storeID(of: space.profileId))
    }

    /// The store's name must be a UUID; a profile's id usually is one.
    private static func storeID(of profile: String) -> UUID {
        if let id = UUID(uuidString: profile) { return id }
        let hash = Array(SHA256.hash(data: Data(profile.utf8)).prefix(16))
        return UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                           hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }

    /// The stores of every profile here, one each.
    private var stores: [WKWebsiteDataStore] {
        Set(spaces.map(\.profileId)).compactMap { id in
            spaces.first { $0.profileId == id }.map(store(for:))
        }
    }

    /// Erase cookies, logins and caches of every space.
    func clearWebsiteData() async {
        for store in stores {
            await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
        for page in pages.values { page.view.reload() }
    }

    /// The sites that keep something here, in any space, by name.
    func websiteData() async -> [String] {
        var sites: Set<String> = []
        for store in stores {
            let records = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
            sites.formUnion(records.map(\.displayName))
        }
        return sites.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Erase what `site` keeps here, in every space; its pages load again.
    func clearWebsiteData(of site: String) async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        for store in stores {
            let records = await store.dataRecords(ofTypes: types).filter { $0.displayName == site }
            if !records.isEmpty { await store.removeData(ofTypes: types, for: records) }
        }
        for page in pages.values where page.url?.host?.hasSuffix(site) == true { page.view.reload() }
    }

    /// Under memory pressure only the page on screen and those playing sound
    /// or video stay loaded, and none loads ahead.
    private func unloadHidden() {
        ahead?.cancel()
        snapshots.unload()
        for (id, page) in pages where id != front {
            Task {
                guard await page.view.requestMediaPlaybackState() != .playing else { return }
                // Meanwhile it may have come to the front, or loaded anew.
                if id != front, pages[id] === page { pages[id] = nil }
            }
        }
    }

    /// The app may be about to leave the screen: every page notes the videos
    /// it is playing.
    func notePlaying() {
        for page in pages.values { page.notePlaying() }
    }

    /// The app left the screen: those videos go on, heard but not seen.
    func playOn() {
        for page in pages.values { page.playOn() }
    }

    /// A picture of the page on screen, for its tab's card in the sidebar.
    func snapshot() {
        guard let tab = frontTab, let page = pages[tab.id] else { return }
        snapshots.take(of: page, for: tab.id, kept: !isPrivate(tab) && page.leavesTrace)
    }

    private func save() {
        // Private tabs are not kept for the next start.
        let kept = tabs.filter { !isPrivate($0) }
        let saved = Saved(tabs: kept, front: kept.contains { $0.id == front } ? front : nil,
                          space: spaceID == Self.privateSpace.id ? spaces[0].id : spaceID, sent: sent)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? data.write(to: Self.file, options: .atomic)
    }
}
