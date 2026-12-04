import SwiftUI

/// A place in the settings: one of their pages.
enum SettingsPlace: Hashable {
    case general, links, search, blocking, spaces, space(String), favorites, bookmarks, sync, privacy, about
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
            ("Remove Trackers From Links", .links), ("Copied and Shared Links", .links), ("Links From Other Apps", .links),
            ("Search Engine", .search),
            ("Block Ads and Trackers", .blocking), ("Filter Lists", .blocking), ("Sites Without Blocking", .blocking),
            ("Spaces", .spaces), ("New Space", .spaces), ("Order of the Spaces", .spaces),
            ("Favorites", .favorites), ("New Favorite", .favorites), ("Order of the Favorites", .favorites),
            ("Bookmarks", .bookmarks), ("New Bookmark", .bookmarks),
            ("Sync Now", .sync), ("Sync Server", .sync), ("Show Tabs on Other Devices", .sync),
            ("Join a Sync Chain", .sync), ("Leave the Sync Chain", .sync),
            ("History", .privacy), ("Keep History", .privacy), ("Clear Website Data", .privacy),
            ("Cookies and Logins", .privacy),
            ("Version", .about), ("About Magnetite", .about),
        ]
        var all = fixed
            .filter { editable || ![.spaces, .favorites, .bookmarks].contains($0.1) }
            .map { Entry(title: String(localized: $0.0), place: $0.1) }
        if editable {
            all += (sync.sidebar?.spaces ?? []).map { Entry(title: $0.title, place: .space($0.id)) }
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
        case .links: LinkSettings()
        case .search: SearchSettings()
        case .blocking: Form { BlockingSection() }.navigationTitle(Self.title(of: place))
        case .spaces: SpacesSettings()
        case let .space(id): SpaceSettings(id: id)
        case .favorites: FavoritesSettings()
        case .bookmarks: BookmarksSettings()
        case .sync: SyncSettings()
        case .privacy: PrivacySettings()
        case .about: AboutSettings()
        }
    }

    static func title(of place: SettingsPlace) -> String {
        switch place {
        case .general: String(localized: "General")
        case .links: String(localized: "Links")
        case .search: String(localized: "Search")
        case .blocking: String(localized: "Content Blocking")
        case .spaces, .space: String(localized: "Spaces")
        case .favorites: String(localized: "Favorites")
        case .bookmarks: String(localized: "Bookmarks")
        case .sync: String(localized: "Sync")
        case .privacy: String(localized: "Data and Privacy")
        case .about: String(localized: "About")
        }
    }

    private static func symbol(of place: SettingsPlace) -> String {
        switch place {
        case .general: "gearshape"
        case .links: "link"
        case .search: "magnifyingglass"
        case .blocking: "shield"
        case .spaces, .space: "square.on.circle"
        case .favorites: "star"
        case .bookmarks: "bookmark"
        case .sync: "arrow.triangle.2.circlepath"
        case .privacy: "hand.raised"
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
                }
                .onMove(perform: move)
            } footer: {
                Text("Hold a space and drag it to where it should stand. Your other devices show the change when they sync.")
            }
        }
        .navigationTitle(SettingsView.title(of: .spaces))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Space", systemImage: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) { NewSpaceSheet() }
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
                    Text("Shows the spaces, favorites and pinned tabs of Magnetite on your computer.")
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
                Button("Clear Website Data…", role: .destructive) { clearing = true }
            } footer: {
                Text("Cookies, logins and caches of every space on this device.")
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
