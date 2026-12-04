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
                .onDelete { at in
                    for id in at.map({ favorites[$0].page.id }) { browser.change { await $0.remove(id) } }
                }
            } footer: {
                if favorites.isEmpty {
                    Text("No favorites yet. Add one here, or from a page's menu.")
                } else {
                    Text("“Edit” sorts and removes the favorites; so does dragging one that is held. Swipe one to rename or remove it. A removed favorite goes to the archive. A space shows the favorites of its profile.")
                }
            }
        }
        .navigationTitle(SettingsView.title(of: .favorites))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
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

/// Settings → a space → Pinned Tabs: the space's pinned tree, to sort, to
/// put into folders, and to add folders to. A pinned tab opens from the
/// sidebar.
struct PinnedSettings: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    /// The space's id.
    let id: String

    @State private var adding = false
    @State private var renaming: Naming?
    @State private var name = ""

    private struct Naming: Identifiable {
        let id: String
        let title: String
    }

    private var space: Space? { sync.sidebar?.spaces.first { $0.id == id } }
    private var rows: [Row] { space?.pinned ?? [] }
    private var folders: [(id: String, title: String, depth: UInt32)] { rows.folders }

    var body: some View {
        List {
            Section {
                ForEach(rows, id: \.item.id) { row in
                    line(row)
                        .padding(.leading, CGFloat(min(row.depth, 6)) * 18)
                        .contextMenu { moveMenu(row) }
                        // A folder that fills itself goes on a desktop only.
                        .deleteDisabled(Self.smart(row))
                }
                .onMove(perform: move)
                .onDelete { at in
                    for row in at.map({ rows[$0] }) { remove(row) }
                }
                if rows.isEmpty {
                    Text("Nothing pinned").foregroundStyle(.secondary)
                }
            } footer: {
                Text("“Edit” sorts the rows, unpins tabs and deletes folders; so does dragging a row that is held, and swiping one. Dropped below a folder's name, a row goes into the folder. Holding it without dragging offers the folders to move it to. What a deleted folder held stays pinned. “+” adds a folder; a page's menu pins the page in front.")
            }
        }
        .navigationTitle(space.map { "Pinned in “\($0.title)”" } ?? SettingsView.title(of: .pinned(id)))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { EditButton() }
            ToolbarItem(placement: .primaryAction) {
                Button("New Folder", systemImage: "folder.badge.plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) {
            NewFolderSheet(folders: folders) { title, parent in
                browser.change { await $0.newFolder(named: title, in: id, parent: parent) }
            }
        }
        .onChange(of: renaming?.id) { name = renaming?.title ?? "" }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { item in
            TextField("Name", text: $name)
            Button("Rename") {
                let title = name.trimmingCharacters(in: .whitespaces)
                browser.change { await $0.rename(item.id, to: title) }
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private func line(_ row: Row) -> some View {
        switch row.item {
        case let .folder(id, title, smart, pending):
            HStack(spacing: 12) {
                Image(systemName: smart ? "sparkles.rectangle.stack" : "folder")
                    .foregroundStyle(.tint)
                    .frame(width: 30)
                Text(title).lineLimit(1)
                Spacer(minLength: 8)
                if pending { Image(systemName: "clock").font(.footnote).foregroundStyle(.secondary).accessibilityLabel("Waiting to sync") }
            }
            .swipeActions {
                if !smart { Button("Delete", role: .destructive) { remove(row) } }
                Button("Rename") { renaming = Naming(id: id, title: title) }
            }
        case let .page(page):
            PageLine(page: page)
                .swipeActions {
                    Button("Unpin", role: .destructive) { browser.change { await $0.remove(page.id) } }
                    Button("Rename") { renaming = Naming(id: page.id, title: page.title) }
                }
        }
    }

    private static func smart(_ row: Row) -> Bool {
        if case .folder(_, _, true, _) = row.item { true } else { false }
    }

    /// Unpin a tab, or delete a folder: what it held stays where it was.
    private func remove(_ row: Row) {
        let id = row.item.id
        if row.item.page != nil {
            browser.change { await $0.remove(id) }
        } else if !Self.smart(row) {
            browser.change { await $0.removeFolder(id) }
        }
    }

    /// Held: the folders the row can move to, last in each.
    @ViewBuilder private func moveMenu(_ row: Row) -> some View {
        let inside = Set(rows.subtree(of: row.item.id).map(\.item.id))
        let from = rows.parent(of: row.item.id)
        Menu("Move to", systemImage: "folder") {
            if from != nil {
                Button("Top Level", systemImage: "arrow.up.to.line") {
                    browser.change { await $0.movePinned(row.item.id, into: nil, before: nil) }
                }
            }
            ForEach(folders.filter { !inside.contains($0.id) && $0.id != from }, id: \.id) { folder in
                Button(folder.title, systemImage: "folder") {
                    browser.change { await $0.movePinned(row.item.id, into: folder.id, before: nil) }
                }
            }
        }
    }

    /// One row was dragged: it goes before the row that follows it now, into
    /// the folder that row is in. A folder takes what is inside it along.
    private func move(from: IndexSet, to: Int) {
        guard let at = from.first else { return }
        let moved = rows[at].item.id
        let taken = Set(rows.subtree(of: moved).map(\.item.id))
        // The rows that stay, and how many of them stand before the place.
        let rest = rows.filter { !taken.contains($0.item.id) }
        let place = rows[..<min(to, rows.count)].count { !taken.contains($0.item.id) }
        if place < rest.count {
            let next = rest[place].item.id
            let folder = rest.parent(of: next)
            browser.change { await $0.movePinned(moved, into: folder, before: next) }
        } else {
            browser.change { await $0.movePinned(moved, into: nil, before: nil) }
        }
    }
}

/// A sheet that asks for a new folder: its name, and the folder it goes into.
struct NewFolderSheet: View {
    @Environment(\.dismiss) private var dismiss
    let folders: [(id: String, title: String, depth: UInt32)]
    let add: (String, String?) -> Void

    @State private var name = ""
    @State private var parent = ""
    @FocusState private var typing: Bool

    private var title: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "folder").foregroundStyle(.tint)
                        TextField("Name", text: $name)
                            .focused($typing)
                            .submitLabel(.done)
                    }
                } footer: {
                    Text("It stands after what is pinned already. Your other devices show it when they sync.")
                }
                if !folders.isEmpty {
                    Section("In") {
                        Picker("In", selection: $parent) {
                            Label("Top Level", systemImage: "pin").tag("")
                            ForEach(folders, id: \.id) { folder in
                                Label(folder.title, systemImage: "folder")
                                    .padding(.leading, CGFloat(min(folder.depth, 6)) * 14)
                                    .tag(folder.id)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }
            }
            .navigationTitle("New Folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        add(title, parent.isEmpty ? nil : parent)
                        dismiss()
                    }
                    .disabled(title.isEmpty)
                }
            }
            .onAppear { typing = true }
        }
    }
}
