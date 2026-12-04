import SwiftUI

/// A place in the settings: one of their pages.
enum SettingsPlace: Hashable {
    case general, tabs, links, search, blocking, spaces, space(String), pinned(String), favorites, bookmarks, sync,
         privacy, websiteData, about
}

/// The settings, as the system's own are laid out: a field to search them,
/// the space in front, and the sections in the groups and by the names the
/// desktop has them under, each a page of its own.
struct SettingsView: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Address.searchKey) private var search = Address.engines[0].template

    @State private var path: [SettingsPlace] = []
    @State private var query = ""

    /// The chain's spaces can be changed: there is a chain, and its sidebar is read.
    private var editable: Bool { sync.joined && sync.sidebar != nil }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    sections
                } else {
                    results
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("settings.done")
                }
            }
            // A page's own corner is for what the page adds ("+"): the
            // settings go from their first page, or with the sheet.
            .navigationDestination(for: SettingsPlace.self) { place in
                page(place)
            }
        }
    }

    // MARK: The sections

    @ViewBuilder private var sections: some View {
        // The space in front: what is changed most often.
        if editable, browser.space.id != Browser.privateSpace.id {
            Section {
                NavigationLink(value: SettingsPlace.space(browser.space.id)) {
                    HStack(spacing: 12) {
                        SpaceIcon(space: browser.space, size: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(browser.space.title).font(.headline)
                            Text("Name, icon and color of this space").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        Section {
            row(.general)
        }
        Section("Browsing") {
            row(.tabs)
            row(.links)
            row(.search, value: Address.engines.first { $0.template == search }?.label)
            row(.blocking, value: browser.blocker.enabled ? String(localized: "On") : String(localized: "Off"))
        }
        if editable {
            Section("Organization") {
                row(.spaces, value: "\(sync.sidebar?.spaces.count ?? 0)")
                row(.favorites, value: "\(sync.sidebar?.favorites.count ?? 0)")
                row(.bookmarks)
            }
        }
        Section("Services") {
            row(.sync, value: sync.server.map { URL(string: $0)?.host ?? $0 } ?? String(localized: "Off"))
        }
        Section("Advanced") {
            row(.privacy)
            row(.about)
        }
    }

    private func row(_ place: SettingsPlace, value: String? = nil) -> some View {
        NavigationLink(value: place) {
            LabeledContent {
                if let value { Text(value) }
            } label: {
                Label(Self.title(of: place), systemImage: Self.symbol(of: place))
            }
        }
    }

    // MARK: Search

    /// A setting the search finds, and the page it is on.
    private struct Entry: Identifiable {
        let title: String
        let place: SettingsPlace
        var id: String { title }
    }

    /// Every setting by its name, and every space of the chain by its own.
    private var entries: [Entry] {
        let fixed: [(LocalizedStringResource, SettingsPlace)] = [
            ("Default Browser", .general),
            ("Archive Tabs After", .tabs),
            ("Remove Trackers From Links", .links), ("Copied and Shared Links", .links), ("Links From Other Apps", .links),
            ("Search Engine", .search),
            ("Block Ads and Trackers", .blocking), ("Filter Lists", .blocking), ("Sites Without Blocking", .blocking),
            ("Spaces", .spaces), ("New Space", .spaces), ("Order of the Spaces", .spaces),
            ("Favorites", .favorites), ("New Favorite", .favorites), ("Order of the Favorites", .favorites),
            ("Bookmarks", .bookmarks), ("New Bookmark", .bookmarks),
            ("Sync Now", .sync), ("Sync Server", .sync), ("Show Tabs on Other Devices", .sync),
            ("Join a Sync Chain", .sync), ("Leave the Sync Chain", .sync),
            ("History", .privacy), ("Keep History", .privacy), ("Clear Website Data", .privacy),
            ("Cookies and Logins", .websiteData), ("Website Data", .websiteData),
            ("Version", .about), ("About Magnetite", .about),
        ]
        var all = fixed
            .filter { editable || ![.spaces, .favorites, .bookmarks].contains($0.1) }
            .map { Entry(title: String(localized: $0.0), place: $0.1) }
        if editable {
            all += (sync.sidebar?.spaces ?? []).map { Entry(title: $0.title, place: .space($0.id)) }
            // Of the space in front.
            if browser.space.id != Browser.privateSpace.id {
                all += [Entry(title: String(localized: "Pinned Tabs"), place: .pinned(browser.space.id)),
                        Entry(title: String(localized: "New Folder"), place: .pinned(browser.space.id))]
            }
        }
        return all
    }

    @ViewBuilder private var results: some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        let found = entries.filter { $0.title.localizedCaseInsensitiveContains(words) }
        if found.isEmpty {
            ContentUnavailableView.search(text: words)
        } else {
            ForEach(found) { entry in
                NavigationLink(value: entry.place) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                        Text(Self.title(of: entry.place)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: The pages

    @ViewBuilder private func page(_ place: SettingsPlace) -> some View {
        switch place {
        case .general: GeneralSettings()
        case .tabs: TabSettings()
        case .links: LinkSettings()
        case .search: SearchSettings()
        case .blocking: Form { BlockingSection() }.navigationTitle(Self.title(of: place))
        case .spaces: SpacesSettings()
        case let .space(id): SpaceSettings(id: id)
        case let .pinned(id): PinnedSettings(id: id)
        case .favorites: FavoritesSettings()
        case .bookmarks: BookmarksSettings()
        case .sync: SyncSettings()
        case .privacy: PrivacySettings()
        case .websiteData: WebsiteDataSettings()
        case .about: AboutSettings()
        }
    }

    static func title(of place: SettingsPlace) -> String {
        switch place {
        case .general: String(localized: "General")
        case .tabs: String(localized: "Tabs")
        case .links: String(localized: "Links")
        case .search: String(localized: "Search")
        case .blocking: String(localized: "Content Blocking")
        case .spaces, .space: String(localized: "Spaces")
        case .pinned: String(localized: "Pinned Tabs")
        case .favorites: String(localized: "Favorites")
        case .bookmarks: String(localized: "Bookmarks")
        case .sync: String(localized: "Sync")
        case .privacy: String(localized: "Data and Privacy")
        case .websiteData: String(localized: "Website Data")
        case .about: String(localized: "About")
        }
    }

    private static func symbol(of place: SettingsPlace) -> String {
        switch place {
        case .general: "gearshape"
        case .tabs: "square.on.square"
        case .links: "link"
        case .search: "magnifyingglass"
        case .blocking: "shield"
        case .spaces, .space: "square.on.circle"
        case .pinned: "pin"
        case .favorites: "star"
        case .bookmarks: "bookmark"
        case .sync: "arrow.triangle.2.circlepath"
        case .privacy: "hand.raised"
        case .websiteData: "externaldrive"
        case .about: "info.circle"
        }
    }
}

/// Settings → General.
private struct GeneralSettings: View {
    var body: some View {
        Form {
            Section {
                Button("Default Browser App…") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } footer: {
                Text("Opens Magnetite in the system's Settings, where “Default Browser App” makes it open the links of other apps.")
            }
        }
        .navigationTitle(SettingsView.title(of: .general))
    }
}

/// Settings → Tabs: when a tab that is not used is tidied away.
private struct TabSettings: View {
    @Environment(Sync.self) private var sync
    @AppStorage(Browser.archiveAfterKey) private var hours = Browser.archiveTimes[0]

    var body: some View {
        Form {
            Section {
                Picker("Archive Tabs After", selection: $hours) {
                    ForEach(Browser.archiveTimes, id: \.self) { hours in
                        Text(Self.time(hours)).tag(hours)
                    }
                }
            } footer: {
                if sync.joined {
                    Text("A tab that was not on screen for this long is closed and goes to the archive, where each of your devices can bring it back. Pinned tabs, favorites and private tabs are left where they are.")
                } else {
                    Text("A tab that was not on screen for this long is closed and goes to the archive of your sync chain. This device is in no chain: its tabs stay open.")
                }
            }
        }
        .navigationTitle(SettingsView.title(of: .tabs))
    }

    private static func time(_ hours: Int) -> LocalizedStringKey {
        switch hours {
        case 0: "Never"
        case 12: "12 Hours"
        case 24: "A Day"
        case 168: "A Week"
        case 720: "A Month"
        default: "\(hours) Hours"
        }
    }
}

/// Settings → Links: tracking parameters taken out of links.
private struct LinkSettings: View {
    @AppStorage(Links.copiedKey) private var copied = true
    @AppStorage(Links.openedKey) private var opened = true

    var body: some View {
        Form {
            Section {
                Toggle("Copied and Shared Links", isOn: $copied)
                Toggle("Links From Other Apps", isOn: $opened)
            } header: {
                Text("Remove Trackers From Links")
            } footer: {
                Text("Takes out the parts of an address that only say where you came from, such as utm_source and fbclid, as Magnetite does on your computer. A link from another app that is signed stays whole.")
            }
        }
        .navigationTitle(SettingsView.title(of: .links))
    }
}

/// Settings → Search.
private struct SearchSettings: View {
    @AppStorage(Address.searchKey) private var search = Address.engines[0].template

    var body: some View {
        Form {
            Section {
                Picker("Search Engine", selection: $search) {
                    ForEach(Address.engines, id: \.template) { engine in
                        Text(engine.label).tag(engine.template)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("Used when what you type in the address field is no address.")
            }
        }
        .navigationTitle(SettingsView.title(of: .search))
    }
}

/// Settings → Spaces: the chain's spaces, to sort, to add to, and each to
/// open for its own settings.
private struct SpacesSettings: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @State private var adding = false
    /// The space asked to be deleted, until that is confirmed.
    @State private var deleting: Space?

    private var spaces: [Space] { sync.sidebar?.spaces ?? [] }

    var body: some View {
        List {
            Section {
                ForEach(spaces, id: \.id) { space in
                    NavigationLink(value: SettingsPlace.space(space.id)) {
                        HStack(spacing: 12) {
                            SpaceIcon(space: space, size: 22)
                            Text(space.title)
                            if space.pending { Image(systemName: "clock").font(.footnote).foregroundStyle(.secondary).accessibilityLabel("Waiting to sync") }
                        }
                    }
                    // The chain's last space stays.
                    .deleteDisabled(spaces.count < 2)
                }
                .onMove(perform: move)
                // Swiped, or by "Edit": asked first, a space takes much along.
                .onDelete { at in deleting = at.first.map { spaces[$0] } }
            } footer: {
                Text("“Edit” sorts and deletes the spaces; so does dragging a space that is held, and swiping one. Your other devices show the change when they sync.")
            }
        }
        .navigationTitle(SettingsView.title(of: .spaces))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
            ToolbarItem(placement: .primaryAction) {
                Button("New Space", systemImage: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) { NewSpaceSheet() }
        .confirmationDialog(deleting.map { "Delete “\($0.title)”?" } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { space in
            Button("Delete Space", role: .destructive) { browser.delete(space) }
        } message: { _ in
            Text("Its pinned and open tabs go to the archive. Its bookmarks are deleted. This is so on all your devices.")
        }
    }

    /// One space was dragged: it goes before the one that follows it now.
    private func move(from: IndexSet, to: Int) {
        guard let at = from.first else { return }
        var ids = spaces.map(\.id)
        let moved = ids.remove(at: at)
        let place = to > at ? to - 1 : to
        let before = place < ids.count ? ids[place] : nil
        browser.change { await $0.moveSpace(moved, before: before) }
    }
}

/// Settings → Sync.
private struct SyncSettings: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @AppStorage(Sync.sharesTabsKey) private var sharesTabs = true
    @State private var joinShown = false
    @State private var leaving = false

    var body: some View {
        Form {
            if let server = sync.server {
                Section {
                    LabeledContent("Server", value: URL(string: server)?.host ?? server)
                    LabeledContent("Last sync") {
                        if sync.busy {
                            ProgressView()
                        } else if let last = sync.lastSync {
                            Text(last, style: .relative) + Text(" ago")
                        } else {
                            Text("Not yet")
                        }
                    }
                    Button("Sync Now") { Task { await browser.syncNow() } }
                        .disabled(sync.busy)
                } footer: {
                    if let error = sync.lastError { Text(error).foregroundStyle(.red) }
                }
                Section {
                    Toggle("Show Tabs on Other Devices", isOn: $sharesTabs)
                        .onChange(of: sharesTabs) { Task { await browser.shareTabs() } }
                } footer: {
                    Text("Your other devices can list the tabs open here and take one over. Tabs of private spaces are never listed.")
                }
                Section {
                    Button("Leave on This Device…", role: .destructive) { leaving = true }
                }
            } else {
                Section {
                    Button("Join a Sync Chain…") { joinShown = true }
                } footer: {
                    Text("Brings the spaces, favorites, pinned tabs and bookmarks of Magnetite on your computer to this device.")
                }
            }
        }
        .navigationTitle(SettingsView.title(of: .sync))
        .sheet(isPresented: $joinShown) { JoinView() }
        .confirmationDialog("Leave the sync chain on this device?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Leave", role: .destructive) { sync.leave() }
        } message: {
            Text("The chain and your other devices stay as they are. The tabs open here stay too.")
        }
    }
}

/// Settings → Data and Privacy: the history and what websites keep here.
private struct PrivacySettings: View {
    @Environment(Browser.self) private var browser
    @State private var clearing = false
    @State private var historyShown = false

    var body: some View {
        Form {
            Section {
                Picker("Keep History", selection: Binding(get: { browser.history.keepDays },
                                                          set: { browser.history.keep(days: $0) })) {
                    ForEach(BrowsingHistory.periods, id: \.self) { days in
                        Text(Self.period(days)).tag(days)
                    }
                }
                Button("Show History") { historyShown = true }
            } header: {
                Text("History")
            } footer: {
                Text("The pages you visit stay on this device and are never synced. Pages of private spaces are not kept.")
            }
            Section {
                NavigationLink(value: SettingsPlace.websiteData) { Text("Website Data") }
                Button("Clear Website Data…", role: .destructive) { clearing = true }
            } footer: {
                Text("Cookies, logins and caches of every space on this device. “Website Data” lists the sites that keep some, to clear one of them.")
            }
        }
        .navigationTitle(SettingsView.title(of: .privacy))
        .sheet(isPresented: $historyShown) { HistoryView() }
        .confirmationDialog("Clear website data of every space?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear", role: .destructive) {
                Task { await browser.clearWebsiteData() }
            }
        } message: {
            Text("You are signed out of the sites you use here.")
        }
    }

    private static func period(_ days: UInt32) -> LocalizedStringKey {
        switch days {
        case 0: "Don’t Keep"
        case 7: "A Week"
        case 30: "A Month"
        case 90: "Three Months"
        case 365: "A Year"
        default: "\(days) Days"
        }
    }
}

/// Settings → Data and Privacy → Website Data: the sites that keep
/// something on this device, to search and to clear one by one.
private struct WebsiteDataSettings: View {
    @Environment(Browser.self) private var browser
    /// None: still being read.
    @State private var sites: [String]?
    @State private var query = ""

    var body: some View {
        let words = query.trimmingCharacters(in: .whitespaces)
        let shown = (sites ?? []).filter { words.isEmpty || $0.localizedCaseInsensitiveContains(words) }
        List {
            if sites == nil {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if shown.isEmpty {
                Text(words.isEmpty ? "No site keeps anything here." : "No site of that name.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(shown, id: \.self) { site in
                        HStack(spacing: 12) {
                            SiteMark(title: site, url: "https://\(site)/", size: 30)
                            Text(site).lineLimit(1)
                        }
                        .swipeActions {
                            Button("Clear", role: .destructive) { clear(site) }
                        }
                    }
                } footer: {
                    Text("Swipe a site to clear its cookies, logins and caches, in every space. You are signed out of it then.")
                }
            }
        }
        .navigationTitle(SettingsView.title(of: .websiteData))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Sites")
        .task { sites = await browser.websiteData() }
    }

    private func clear(_ site: String) {
        sites?.removeAll { $0 == site }
        Task {
            await browser.clearWebsiteData(of: site)
            sites = await browser.websiteData()
        }
    }
}

/// Settings → About.
private struct AboutSettings: View {
    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            } footer: {
                Text("A free, open-source web browser. No account, no telemetry.")
            }
        }
        .navigationTitle(SettingsView.title(of: .about))
    }
}
