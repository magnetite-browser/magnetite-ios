import SwiftUI

/// A new favorite or bookmark, asked for in a sheet of its own as the
/// system's apps ask for one: its address, a name if wanted, and for a
/// bookmark the space it goes to (`spaces`: those to choose from). "Add" is
/// there once the address is one.
struct NewPageSheet: View {
    let title: LocalizedStringKey
    /// The spaces to choose from; none: the page goes to `space` as it is.
    var spaces: [Space] = []
    /// What is said under the fields.
    var note: LocalizedStringKey?
    @State var space: String
    let add: (URL, String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address, prompt: Text("example.com"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($typing)
                        .submitLabel(.done)
                        .onSubmit(save)
                    TextField("Name", text: $name, prompt: Text("Name (optional)"))
                        .submitLabel(.done)
                        .onSubmit(save)
                } footer: {
                    if let note { Text(note) }
                }
                if spaces.count > 1 {
                    Section("Space") {
                        Picker("Space", selection: $space) {
                            ForEach(spaces, id: \.id) { space in
                                Label {
                                    Text(space.title)
                                } icon: {
                                    SpaceIcon(space: space, size: 18)
                                }
                                .tag(space.id)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save)
                        .disabled(Address.address(in: address) == nil)
                }
            }
            .onAppear { typing = true }
        }
    }

    private func save() {
        guard let url = Address.address(in: address) else { return }
        add(url, name.trimmingCharacters(in: .whitespaces), space)
        dismiss()
    }
}

/// A page in a list of the settings: its icon, its name and its site.
private struct PageLine: View {
    let page: Page

    var body: some View {
        let site = URL(string: page.url).map(Address.site(of:)) ?? page.url
        HStack(spacing: 12) {
            SiteMark(title: page.title, url: page.url, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title.isEmpty ? site : page.title).lineLimit(1)
                Text(site).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if page.pending { Image(systemName: "clock").font(.footnote).foregroundStyle(.secondary).accessibilityLabel("Waiting to sync") }
        }
    }
}

/// Settings → Favorites: the favorites of all profiles in the one order
/// they have, to sort, rename, remove and add to. A space shows those of
/// its own profile.
struct FavoritesSettings: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @State private var adding = false
    @State private var renaming: Page?
    @State private var name = ""

    private var favorites: [ListedFavorite] { sync.sidebar?.favorites ?? [] }
    /// The space a new favorite is made in: the one in front, if it is the chain's.
    private var space: Space? {
        let spaces = sync.sidebar?.spaces ?? []
        return spaces.first { $0.id == browser.space.id } ?? spaces.first
    }

    var body: some View {
        // Each names its profile once there is more than one to tell apart.
        let named = Set(favorites.map(\.profile)).count > 1
        List {
            Section {
                ForEach(favorites, id: \.page.id) { favorite in
                    HStack(spacing: 8) {
                        PageLine(page: favorite.page)
                        if named { tag(favorite) }
                    }
                    .swipeActions {
                        Button("Remove", role: .destructive) { browser.change { await $0.remove(favorite.page.id) } }
                        Button("Rename") {
                            name = favorite.page.title
                            renaming = favorite.page
                        }
                    }
                }
                .onMove(perform: move)
            } footer: {
                if favorites.isEmpty {
                    Text("No favorites yet. Add one here, or from a page's menu.")
                } else {
                    Text("Hold a favorite and drag it to where it should stand; swipe one to rename or remove it. A removed favorite goes to the archive. A space shows the favorites of its profile.")
                }
            }
        }
        .navigationTitle(SettingsView.title(of: .favorites))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Favorite", systemImage: "plus") { adding = true }
                    .disabled(space == nil)
            }
        }
        .sheet(isPresented: $adding) {
            if let space {
                NewPageSheet(title: "New Favorite",
                             note: "It runs in the profile of “\(space.title)”, and stands last among the favorites.",
                             space: space.id) { url, title, _ in
                    browser.change { await $0.addFavorite(url, title: title.isEmpty ? Address.site(of: url) : title, in: space) }
                }
            }
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { page in
            TextField("Name", text: $name)
            Button("Rename") {
                let title = name.trimmingCharacters(in: .whitespaces)
                browser.change { await $0.rename(page.id, to: title) }
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
    }

    /// The profile a favorite runs in, in the profile's colour.
    private func tag(_ favorite: ListedFavorite) -> some View {
        let color = favorite.accent.map(SpaceColorGrid.color) ?? Color.secondary
        return Text(favorite.profile)
            .font(.footnote)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: .capsule)
            .foregroundStyle(color)
    }

    /// One favorite was dragged: it goes before the one that follows it now.
    private func move(from: IndexSet, to: Int) {
        guard let at = from.first else { return }
        var ids = favorites.map(\.page.id)
        let moved = ids.remove(at: at)
        let place = to > at ? to - 1 : to
        let before = place < ids.count ? ids[place] : nil
        browser.change { await $0.moveFavorite(moved, before: before) }
    }

}

/// Settings → Bookmarks: the bookmarks of each space of the chain, to add to
/// and to take out of. A bookmark opens from the library.
struct BookmarksSettings: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @State private var adding = false

    var body: some View {
        List {
            ForEach(sync.sidebar?.spaces ?? [], id: \.id) { space in
                Section {
                    ForEach(Array(space.bookmarks.enumerated()), id: \.offset) { _, row in
                        line(row)
                    }
                    if space.bookmarks.isEmpty {
                        Text("No bookmarks").foregroundStyle(.secondary)
                    }
                } header: {
                    HStack(spacing: 8) {
                        SpaceIcon(space: space, size: 16)
                        Text(space.title)
                    }
                }
            }
            Section {} footer: {
                Text("Swipe a bookmark to remove it; it is gone for good then, on all your devices. “+” adds one by its address, and a page's menu the page in front.")
            }
        }
        .navigationTitle(SettingsView.title(of: .bookmarks))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New Bookmark", systemImage: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) {
            // Into the space in front, unless another is picked.
            let spaces = sync.sidebar?.spaces ?? []
            let front = spaces.first { $0.id == browser.space.id } ?? spaces.first
            if let front {
                NewPageSheet(title: "New Bookmark", spaces: spaces, space: front.id) { url, title, to in
                    guard let space = spaces.first(where: { $0.id == to }) else { return }
                    browser.change { await $0.addBookmark(url, title: title.isEmpty ? Address.site(of: url) : title, in: space) }
                }
            }
        }
    }

    /// One row of a space's bookmarks: a folder's name, or a bookmark to swipe away.
    @ViewBuilder private func line(_ row: Row) -> some View {
        let indent = CGFloat(row.depth) * 16
        switch row.item {
        case let .folder(_, title, _, _):
            Label(title, systemImage: "folder")
                .foregroundStyle(.secondary)
                .padding(.leading, indent)
        case let .page(page):
            PageLine(page: page)
                .padding(.leading, indent)
                .swipeActions {
                    Button("Remove", role: .destructive) { browser.change { await $0.removeBookmark(page.id) } }
                }
        }
    }
}
