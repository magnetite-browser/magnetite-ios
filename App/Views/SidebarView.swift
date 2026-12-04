import SwiftUI

/// The sidebar: a page per space, swiped through as on the desktop, with the
/// spaces' icons below to pick one. A space's page holds its favorites, the
/// pinned tree, the tabs open here and the Today tabs of the other devices.
/// The start page, and a sheet over a page.
///
/// Holding an item and moving it sorts it: a favorite among the
/// favorites, a pinned row in its tree and into a folder, a tab among the
/// open ones. Held and not moved, it shows what else can be done with it. In a
/// chain, "+" beside the spaces adds one. The change is written into the chain (`Sync`); until
/// then it shows with a mark that it waits.
struct SidebarView: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    /// Shown as a sheet over a page.
    var dismissable = false

    @State private var settingsShown = false
    @State private var library: Library?
    @State private var joinShown = false
    /// Folders folded shut, by id, in every space. Open is the usual state.
    @State private var folded: Set<String> = []
    @State private var newSpaceShown = false
    /// What is being renamed.
    @State private var naming: Naming?
    @State private var name = ""

    var body: some View {
        TabView(selection: Binding(get: { browser.space.id }, set: show)) {
            ForEach(browser.spaces, id: \.id) { space in
                SpacePage(space: space, dismissable: dismissable, folded: $folded, naming: $naming,
                          settings: { settingsShown = true }, show: { library = $0 },
                          join: { joinShown = true })
                    .tag(space.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background { SpaceTint(space: browser.space) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if browser.spaces.count > 1 || sync.joined {
                SpaceSwitcher { newSpaceShown = true }
            }
        }
        .sheet(isPresented: $settingsShown) { SettingsView() }
        .sheet(isPresented: $newSpaceShown) { NewSpaceSheet(shows: true) }
        .sheet(item: $library) { $0.view }
        .sheet(isPresented: $joinShown) { JoinView() }
        // A page came to the front (a link from another app): on a wide
        // screen the sidebar stays, so its sheets go, not to hide the page.
        .onChange(of: browser.front) { _, now in
            if now != nil {
                settingsShown = false
                joinShown = false
            }
        }
        .onChange(of: naming?.id) { name = naming?.title ?? "" }
        .alert("Rename", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }),
               presenting: naming) { item in
            TextField("Name", text: $name)
            Button("Rename") {
                let title = name.trimmingCharacters(in: .whitespaces)
                browser.change { await $0.rename(item.id, to: title) }
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your other devices show the change when they sync.")
        }
    }

    private func show(_ id: String) {
        if let space = browser.spaces.first(where: { $0.id == id }) { browser.show(space: space) }
    }
}

/// A soft wash of the space's colour from the top, as the desktop tints its
/// sidebar.
private struct SpaceTint: View {
    let space: Space
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(colors: [(space.tint ?? .accentColor).opacity(scheme == .dark ? 0.22 : 0.12), .clear],
                       startPoint: .top, endPoint: .init(x: 0.5, y: 0.45))
            .background(Color(.systemBackground))
            .ignoresSafeArea()
            .animation(.smooth, value: space.id)
    }
}

/// An item being renamed, with its name so far.
private struct Naming: Identifiable {
    let id: String
    let title: String
}

/// The spaces' icons, the one in front marked; a tap shows that space. In a
/// chain, "+" adds a space (`add`).
private struct SpaceSwitcher: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    let add: () -> Void

    var body: some View {
        // Too many spaces for the width: they scroll, the one in front in view.
        ViewThatFits(in: .horizontal) {
            row
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { row }
                    .onChange(of: browser.space.id, initial: true) { _, id in
                        withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
                    }
            }
        }
        .padding(4)
        .glass(in: Capsule())
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }

    private var row: some View {
        HStack(spacing: 2) {
            ForEach(browser.spaces, id: \.id) { space in
                let front = space.id == browser.space.id
                Button {
                    withAnimation(.smooth) { browser.show(space: space) }
                } label: {
                    SpaceIcon(space: space, size: 20)
                        .frame(width: 40, height: 36)
                        .background(front ? (space.tint ?? .accentColor).opacity(0.18) : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(space.title)
                .accessibilityAddTraits(front ? .isSelected : [])
                .id(space.id)
            }
            if sync.joined, sync.sidebar != nil {
                Button("New Space", systemImage: "plus", action: add)
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 36)
                    .contentShape(.capsule)
                    .buttonStyle(.plain)
            }
        }
    }
}

/// One space's page of the sidebar.
private struct SpacePage: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    let space: Space
    let dismissable: Bool
    @Binding var folded: Set<String>
    @Binding var naming: Naming?
    let settings: () -> Void
    let show: (Library) -> Void
    let join: () -> Void

    /// What is being dragged, whether it is over the list, and the row it
    /// is over.
    @State private var dragged: Dragged?
    @State private var inside = false
    @State private var hovered: String?
    /// Where the rows stand in the list, by id.
    @State private var frames: [String: CGRect] = [:]
    /// The pinned rows and the favorites as a drag has them for now.
    @State private var shownPinned: [Row]?
    @State private var shownFavorites: [String]?
    @State private var newFolderShown = false
    /// The row that is carried, as it hangs at the finger.
    @State private var lift: Lift?
    @GestureState private var held = false
    /// The finger that carries a row, in the list's frame on screen.
    @State private var finger: CGPoint?
    /// The list's scroll view, to scroll it while a row is carried to its edge.
    @State private var scroller = Scroller()
    /// When a carried row last landed.
    @State private var landed = Date.distantPast

    private struct Lift {
        /// Its id as `frames` has it.
        let id: String
        let title: String
        /// None: a folder.
        let url: String?
        /// Where the row stood when it was lifted, and where in it the finger is.
        let frame: CGRect
        let grab: CGSize
        /// Its top left corner in the list, now.
        var at: CGPoint
        /// A favorite's tile, which goes sideways too; else a row.
        var tile = false
        /// The finger went somewhere: without, a hold is no drag.
        var moved = false
        /// Let go: on its way into the place it landed at.
        var landing = false
    }

    /// What is held, and whether its menu is up: what can be done with it.
    @State private var holding: Held?
    @State private var menu: Held?

    /// A favorite, a pinned page, a folder or a tab, as the finger holds it.
    private enum Held: Equatable {
        case favorite(Page), pinned(Page), folder(id: String, title: String, smart: Bool), tab(Tab)

        var dragged: Dragged {
            switch self {
            case let .favorite(page): .favorite(page.id)
            case let .pinned(page): .pinned(page.id)
            case let .folder(id, _, _): .pinned(id)
            case let .tab(tab): .tab(tab.id)
            }
        }

        /// Its id as `frames` has it.
        var id: String {
            switch self {
            case let .favorite(page), let .pinned(page): page.id
            case let .folder(id, _, _): id
            case let .tab(tab): tab.id.uuidString
            }
        }

        var title: String {
            switch self {
            case let .favorite(page), let .pinned(page): page.title
            case let .folder(_, title, _): title
            case let .tab(tab): tab.label
            }
        }

        /// None: a folder.
        var url: String? {
            switch self {
            case let .favorite(page), let .pinned(page): page.url
            case .folder: nil
            case let .tab(tab): tab.url.absoluteString
            }
        }

        var isFavorite: Bool {
            if case .favorite = self { true } else { false }
        }
    }

    private enum Dragged: Equatable {
        case favorite(String), pinned(String), tab(Tab.ID)
    }

    /// Items can be changed: the sidebar is a chain's, and one is here to
    /// change (not before the first is read).
    private var editable: Bool { sync.joined && sync.sidebar != nil }

    var body: some View {
        let open = browser.tabs(in: space)
        // The header stays above the list: in a sheet it is where the sheet
        // is dragged away, and a pull on the list below only syncs.
        VStack(spacing: 0) {
            header
            list(open)
        }
        .tint(space.tint)
        .sheet(isPresented: $newFolderShown) {
            NewFolderSheet(folders: space.pinned.folders) { title, parent in
                browser.change { await $0.newFolder(named: title, in: space.id, parent: parent) }
            }
        }
    }

    // MARK: Dragging

    /// An item is held: it lifts, and after a moment its menu comes up
    /// beside it, as the system's own does. Moved, the menu goes and the
    /// item hangs at the finger, as wide and as high as it stands in the
    /// list, while the others make room. Let go without a move, it stays
    /// lifted with its menu.
    ///
    /// Not the system's menu and drag: in this list its menu takes the
    /// finger, and a held row could not be moved up or down.
    private func hold(_ item: Held) -> some Gesture {
        LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("rows")))
            .updating($held) { value, held, _ in
                if case .second(true, _) = value { held = true }
            }
            .onChanged { value in
                guard case let .second(true, drag) = value, let frame = frames[item.id] else { return }
                if lift == nil || lift?.landing == true || holding != item {
                    let at = drag?.startLocation ?? CGPoint(x: frame.midX, y: frame.midY)
                    dragged = item.dragged
                    holding = item
                    menu = nil
                    inside = true
                    hovered = item.id
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    withAnimation(.smooth(duration: 0.15)) {
                        lift = Lift(id: item.id, title: item.title, url: item.url, frame: frame,
                                    grab: CGSize(width: at.x - frame.minX, height: at.y - frame.minY),
                                    at: frame.origin, tile: item.isFavorite)
                    }
                    // Still held where it was, a moment later: its menu.
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        if holding == item, lift?.moved == false {
                            withAnimation(.smooth(duration: 0.2)) { menu = item }
                        }
                    }
                }
                if let drag, let grab = lift?.grab {
                    if hypot(drag.translation.width, drag.translation.height) > 8, lift?.moved == false {
                        lift?.moved = true
                        withAnimation(.smooth(duration: 0.15)) { menu = nil }
                    }
                    guard lift?.moved == true else { return }
                    lift?.at = CGPoint(x: drag.location.x - grab.width, y: drag.location.y - grab.height)
                    // Where the finger is on screen: the list may scroll under it.
                    finger = CGPoint(x: drag.location.x, y: drag.location.y - (scroller.view?.contentOffset.y ?? 0))
                    carried(to: drag.location)
                }
            }
    }

    /// The finger let go, or the hold was taken away.
    private func released() {
        guard let lift else { return }
        // The finger comes up over a row: that is no tap on it.
        landed = Date()
        finger = nil
        if lift.moved {
            _ = dropped()
            holding = nil
            // It settles into the place the rows left open for it, and
            // only then is the row there itself again.
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                self.lift?.at = frames[lift.id]?.origin ?? lift.at
                self.lift?.landing = true
            }
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                if holding == nil, self.lift?.landing == true { self.lift = nil }
            }
        } else {
            // Not moved: it stays lifted, with its menu.
            dragged = nil
            inside = false
            hovered = nil
            withAnimation(.smooth(duration: 0.2)) { menu = holding }
        }
    }

    /// The menu goes, and what it was for stands in the list again.
    private func closeMenu() {
        holding = nil
        withAnimation(.smooth(duration: 0.2)) {
            menu = nil
            lift = nil
        }
    }

    /// What can be done with `item`.
    private func acts(for item: Held) -> [Act] {
        func rename(_ id: String, _ title: String) -> Act {
            Act(title: String(localized: "Rename…"), symbol: "pencil") { naming = Naming(id: id, title: title) }
        }
        /// The folders pinned row `id` can move to, last in each.
        func moves(_ id: String) -> [Act] {
            let rows = space.pinned
            let inside = Set(rows.subtree(of: id).map(\.item.id))
            let from = rows.parent(of: id)
            var acts: [Act] = []
            if from != nil {
                acts.append(Act(title: String(localized: "Move to Top Level"), symbol: "arrow.up.to.line") {
                    browser.change { await $0.movePinned(id, into: nil, before: nil) }
                })
            }
            for folder in rows.folders where !inside.contains(folder.id) && folder.id != from {
                acts.append(Act(title: String(localized: "Move to “\(folder.title)”"), symbol: "folder") {
                    browser.change { await $0.movePinned(id, into: folder.id, before: nil) }
                })
            }
            return acts
        }
        switch item {
        case let .favorite(page):
            return [rename(page.id, page.title),
                    Act(title: String(localized: "Remove from Favorites"), symbol: "star.slash", destructive: true) {
                        browser.change { await $0.remove(page.id) }
                    }]
        case let .pinned(page):
            return [rename(page.id, page.title)] + moves(page.id)
                + [Act(title: String(localized: "Unpin"), symbol: "pin.slash", destructive: true) {
                    browser.change { await $0.remove(page.id) }
                }]
        case let .folder(id, title, smart):
            // What a deleted folder holds stays pinned, where the folder was.
            let delete = Act(title: String(localized: "Delete Folder"), symbol: "trash", destructive: true) {
                browser.change { await $0.removeFolder(id) }
            }
            return [rename(id, title)] + moves(id) + (smart ? [] : [delete])
        case let .tab(tab):
            let web = ["http", "https"].contains(tab.url.scheme?.lowercased() ?? "")
            var acts = [Act(title: String(localized: "Duplicate Tab"), symbol: "plus.square.on.square") {
                browser.duplicate(tab)
            }]
            for other in browser.spaces where other.id != tab.space {
                acts.append(Act(title: String(localized: "Move to “\(other.title)”"), symbol: "arrow.right.square") {
                    browser.move(tab, to: other)
                })
            }
            acts.append(Act(title: String(localized: "Share"), symbol: "square.and.arrow.up", share: Links.shared(tab.url)))
            acts.append(Act(title: String(localized: "Copy Link"), symbol: "link") { Links.copy(tab.url) })
            if sync.joined, !browser.isPrivate(tab) {
                if editable, web, !space.pinned.contains(where: { $0.item.page?.url == tab.url.absoluteString }) {
                    acts.append(Act(title: String(localized: "Pin in “\(space.title)”"), symbol: "pin") {
                        browser.change { await $0.pin(tab.url, title: tab.title, in: space) }
                    })
                }
                acts.append(Act(title: String(localized: "Send to Desktop"), symbol: "laptopcomputer.and.arrow.down") {
                    withAnimation { browser.sendToDesktop(tab) }
                })
            }
            acts.append(Act(title: String(localized: "Close Tab"), symbol: "xmark", destructive: true) {
                withAnimation { browser.close(tab) }
            })
            return acts
        }
    }

    /// The menu of what is held, beside it: below, or above where there is
    /// no room below. A tap beside it sends it away.
    @ViewBuilder private var heldMenu: some View {
        if let menu, let lift {
            let acts = acts(for: menu)
            let width: CGFloat = 272
            let height = CGFloat(acts.count) * ActionPanel.rowHeight
            let view = scroller.view
            let inset = view?.adjustedContentInset ?? .zero
            let top = (view?.contentOffset.y ?? 0) + inset.top
            let bottom = view.map { $0.contentOffset.y + $0.bounds.height - inset.bottom } ?? .infinity
            let across = (view?.bounds.width ?? 360) - 36
            let below = lift.frame.maxY + 10
            let above = lift.frame.minY - 10 - height
            let up = below + height > bottom && above >= top
            let x = min(max(lift.tile ? lift.frame.midX - width / 2 : lift.frame.minX, 0), max(across - width, 0))
            Color.black.opacity(0.001)
                .padding(-3000)
                .onTapGesture(perform: closeMenu)
            ActionPanel(acts: acts, close: closeMenu)
                .frame(width: width)
                .offset(x: x, y: up ? above : below)
                .transition(.scale(scale: 0.85, anchor: up ? .bottom : .top).combined(with: .opacity))
        }
    }

    /// While a row is carried near the list's upper or lower edge, the list
    /// scrolls that way, faster the nearer the edge, and the row goes on
    /// over the rows that come in.
    private func scrollAtEdges() async {
        let edge: CGFloat = 72
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(16))
            guard let finger, let grab = lift?.grab, let view = scroller.view else { continue }
            let inset = view.adjustedContentInset
            let top = inset.top + edge
            let bottom = view.bounds.height - inset.bottom - edge
            var step: CGFloat = 0
            if finger.y < top { step = -min(1, (top - finger.y) / edge) * 12 }
            if finger.y > bottom { step = min(1, (finger.y - bottom) / edge) * 12 }
            let most = max(view.contentSize.height - view.bounds.height + inset.bottom, -inset.top)
            let to = min(max(view.contentOffset.y + step, -inset.top), most)
            guard step != 0, to != view.contentOffset.y else { continue }
            view.contentOffset.y = to
            let at = CGPoint(x: finger.x, y: finger.y + to)
            lift?.at.y = at.y - grab.height
            carried(to: at)
        }
    }

    /// The carried row, over the list where the finger has it.
    @ViewBuilder private var carriedRow: some View {
        if let lift, lift.tile, let url = lift.url {
            SiteMark(title: lift.title, url: url, size: 58)
                .scaleEffect(lift.landing ? 1 : 1.08)
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
                .offset(x: lift.at.x + (lift.frame.width - 58) / 2, y: lift.at.y)
                .allowsHitTesting(false)
                .transition(.opacity)
        } else if let lift {
            // As wide and as far in as the place it would land at.
            let place = frames[lift.id] ?? lift.frame
            Lifted(width: place.width + 16) {
                if let url = lift.url {
                    lifted(lift.title, url)
                } else {
                    Image(systemName: "folder").foregroundStyle(.tint).frame(width: 32)
                    Text(lift.title).lineLimit(1)
                }
            }
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            .scaleEffect(lift.landing ? 1 : 1.03)
            .offset(x: place.minX - 8, y: lift.at.y - 2)
            .animation(.smooth(duration: 0.2), value: place.minX)
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    /// A row that can be dragged over: where it stands in the list.
    private func tracked(_ id: String) -> some ViewModifier {
        Tracked(id: id, frames: $frames)
    }

    /// The drag is at `point` of the list. Over another row than before,
    /// what is carried takes that row's place, there and then: the list
    /// shows what a drop would leave. The chain hears of it at the drop.
    private func carried(to point: CGPoint) {
        guard let dragged else { return }
        inside = true
        let id = frames.first { $0.value.contains(point) }?.key
        guard id != hovered else { return }
        hovered = id
        guard let id else { return }
        switch dragged {
        case let .favorite(item):
            var ids = shownFavorites ?? space.favorites.map(\.id)
            guard item != id, let from = ids.firstIndex(of: item), let to = ids.firstIndex(of: id) else { return }
            ids.insert(ids.remove(at: from), at: to)
            shownFavorites = ids
        case let .pinned(item):
            let rows = shownPinned ?? space.pinned
            let place: (folder: String?, before: String?)?
            if id == Self.pinnedEnd {
                place = rows.last?.item.id == item && rows.last?.depth == 0 ? nil : (nil, nil)
            } else {
                place = rows.place(of: item, droppedOn: id)
            }
            guard let place else { return }
            withAnimation(.smooth(duration: 0.25)) {
                // Into a folder that is folded shut: it opens, to show it.
                if let folder = place.folder { folded.remove(folder) }
                shownPinned = rows.moving(item, into: place.folder, before: place.before)
            }
        case let .tab(item):
            guard let tab = browser.tabs.first(where: { $0.id == item }),
                  let target = browser.tabs.first(where: { $0.id.uuidString == id })
            else { return }
            withAnimation(.smooth(duration: 0.25)) { browser.move(tab, toPlaceOf: target) }
        }
    }

    /// Dropped: the chain is told where the row stands now.
    private func dropped() -> Bool {
        defer {
            dragged = nil
            inside = false
            hovered = nil
        }
        switch dragged {
        case let .favorite(item):
            guard let ids = shownFavorites, let at = ids.firstIndex(of: item) else { return true }
            // Before the favorite that follows it here; after the last one
            // here: before the one that follows that one among all.
            var before = ids.dropFirst(at + 1).first
            if before == nil, at > 0 {
                let all = (sync.sidebar?.favorites ?? []).map(\.page.id).filter { $0 != item }
                before = all.firstIndex(of: ids[at - 1]).flatMap { all.dropFirst($0 + 1).first }
            }
            browser.change { await $0.moveFavorite(item, before: before) }
        case let .pinned(item):
            guard let rows = shownPinned else { return true }
            let folder = rows.parent(of: item)
            let beside = rows.children(of: folder)
            let before = beside.firstIndex(of: item).flatMap { beside.dropFirst($0 + 1).first }
            browser.change { await $0.movePinned(item, into: folder, before: before) }
        case .tab, nil:
            return dragged != nil
        }
        // The rows shown give way to the chain's once it has the change, or
        // after a moment if it took none.
        Task {
            try? await Task.sleep(for: .seconds(3))
            shownPinned = nil
            shownFavorites = nil
        }
        return true
    }

    private static let pinnedEnd = "pinned.end"

    /// Everything the list shows in the order it shows it, by id.
    private func order(_ tabs: [Tab]) -> [String] {
        favoritesShown.map(\.id) + visible(shownPinned ?? space.pinned).map { "\($0.depth) \($0.item.id)" }
            + tabs.map(\.id.uuidString)
    }

    /// A page's row as it is carried: its mark, title and site.
    @ViewBuilder private func lifted(_ title: String, _ url: String) -> some View {
        SiteMark(title: title, url: url, size: 32)
        VStack(alignment: .leading, spacing: 1) {
            Text(title.isEmpty ? site(url) : title).lineLimit(1)
            Text(site(url)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func list(_ open: [Tab]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if sync.joined, let error = sync.lastError { failure(error) }
                if space.id == Browser.privateSpace.id {
                    privateNote
                } else if !sync.joined {
                    invitation
                }
                if !space.favorites.isEmpty { favorites }
                if !space.pinned.isEmpty { pinned }
                here(open)
                let sent = browser.sent.filter { $0.space == space.id }
                if !sent.isEmpty { self.sent(sent) }
                if !space.today.isEmpty {
                    Part("On your other devices") {
                        ForEach(space.today, id: \.id) { page in
                            PageRow(title: page.title, url: page.url) { browser.open(page) }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 24)
            // The rows glide to where they stand now, whenever their order
            // changes: under a carried row, and when the chain changed it.
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: order(open))
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    // Under the lifted item, so that stays what it is.
                    heldMenu
                    carriedRow
                }
            }
            .background { ScrollFinder(found: scroller) }
            .task(id: lift != nil) {
                if lift != nil { await scrollAtEdges() }
            }
            .coordinateSpace(.named("rows"))
            // The finger let go, or the hold was taken away: the row lands.
            .onChange(of: held) { _, now in
                if !now { released() }
            }
            // The chain has the change: its rows are the ones to show.
            .onChange(of: space.pinned) { shownPinned = nil }
            .onChange(of: space.favorites) { shownFavorites = nil }
        }
        .scrollIndicators(.hidden)
        .refreshable { await browser.syncNow() }
        // What scrolls away fades out below the header and above the spaces.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                SpaceIcon(space: space, size: 26)
                Text(space.title)
                    .font(.title.weight(.bold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if space.pending { Waiting() }
            }
            Spacer(minLength: 0)
            // Bookmarks, history and downloads, as the desktop's library
            // button has them.
            Menu {
                ForEach(Library.allCases) { place in
                    Button(place.title, systemImage: place.symbol) { show(place) }
                }
            } label: {
                Label("Library", systemImage: "books.vertical")
            }
            .labelStyle(.iconOnly)
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(width: 40, height: 40)
            .glass(in: Circle())
            // The settings: the app's, and this space's own among them.
            Button("Settings", systemImage: "gearshape", action: settings)
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
                .glass(in: Circle())
            if dismissable {
                Button("Done", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    .glass(in: Circle())
            }
        }
        .padding(.horizontal, 18)
        // In a sheet, clear of its grabber.
        .padding(.top, dismissable ? 30 : 14)
        .padding(.bottom, 10)
        .contentShape(.rect)
    }

    /// The space's favorites, in the order a drag has them for now.
    private var favoritesShown: [Page] {
        guard let ids = shownFavorites else { return space.favorites }
        let known = Dictionary(space.favorites.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { known[$0] }
    }

    private var favorites: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 16) {
            ForEach(favoritesShown, id: \.id) { page in
                Button {
                    // The finger that let a favorite go did not tap it.
                    guard lift == nil, Date().timeIntervalSince(landed) > 0.4 else { return }
                    browser.open(page)
                } label: {
                    VStack(spacing: 7) {
                        SiteMark(title: page.title, url: page.url, size: 58)
                            .overlay(alignment: .topTrailing) {
                                if page.pending { Waiting().offset(x: 6, y: -6) }
                            }
                        Text(page.title.isEmpty ? site(page.url) : page.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .opacity(lift?.id == page.id ? 0.3 : 1)
                .modifier(tracked(page.id))
                .simultaneousGesture(hold(.favorite(page)), including: editable ? .all : .subviews)
            }
        }
    }

    private var pinned: some View {
        Part("Pinned") {
            ForEach(visible(shownPinned ?? space.pinned), id: \.item.id) { row in
                Group {
                    switch row.item {
                    case let .folder(id, title, smart, pending):
                        FolderRow(title: title, smart: smart, open: !folded.contains(id), pending: pending) {
                            guard lift == nil, Date().timeIntervalSince(landed) > 0.4 else { return }
                            withAnimation(.smooth(duration: 0.25)) { folded.formSymmetricDifference([id]) }
                        }
                        .opacity(lift?.id == id ? 0.3 : 1)
                        .modifier(tracked(id))
                        .simultaneousGesture(hold(.folder(id: id, title: title, smart: smart)),
                                             including: editable ? .all : .subviews)
                    case let .page(page):
                        PageRow(title: page.title, url: page.url, pending: page.pending) {
                            browser.open(page)
                        }
                        .opacity(lift?.id == page.id ? 0.3 : 1)
                        .modifier(tracked(page.id))
                        .simultaneousGesture(hold(.pinned(page)), including: editable ? .all : .subviews)
                    }
                }
                .padding(.leading, CGFloat(min(row.depth, 6)) * 20)
            }
            // Below the last row: to the end of the tree, out of any folder.
            Color.clear
                .frame(height: 10)
                .contentShape(.rect)
                .modifier(tracked(Self.pinnedEnd))
        } trailing: {
            if editable {
                Button("New Folder", systemImage: "folder.badge.plus") { newFolderShown = true }
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.medium))
                    .frame(width: 32, height: 24, alignment: .trailing)
                    .contentShape(.rect)
            }
        }
    }

    /// The rows without those inside a folder that is folded shut.
    private func visible(_ rows: [Row]) -> [Row] {
        var shut: UInt32?
        return rows.filter { row in
            if let depth = shut {
                if row.depth > depth { return false }
                shut = nil
            }
            if case let .folder(id, _, _, _) = row.item, folded.contains(id) { shut = row.depth }
            return true
        }
    }

    private func here(_ tabs: [Tab]) -> some View {
        Part("Open here") {
            ForEach(tabs) { tab in
                PageRow(title: tab.label, url: tab.url.absoluteString, marked: tab.id == browser.front) {
                    browser.show(tab)
                } close: {
                    withAnimation { browser.close(tab) }
                }
                .opacity(lift?.id == tab.id.uuidString ? 0.3 : 1)
                .modifier(tracked(tab.id.uuidString))
                .simultaneousGesture(hold(.tab(tab)))
            }
            if tabs.isEmpty {
                Text("No tabs open in this space. Type an address below, or pick a page above.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        } trailing: {
            if tabs.count > 1 {
                Button("Close All", role: .destructive) {
                    withAnimation { browser.closeAll(in: space) }
                }
                .font(.footnote.weight(.medium))
            }
            Button("New Tab", systemImage: "plus") { browser.newTab(in: space) }
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .frame(width: 32, height: 24, alignment: .trailing)
                .contentShape(.rect)
        }
    }

    /// The last sync failed: what went wrong; a tap shows the settings,
    /// where it can be tried again.
    private func failure(_ error: String) -> some View {
        Button(action: settings) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Could Not Sync").font(.subheadline.weight(.semibold))
                    Text(error).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.1), in: .rect(cornerRadius: 16))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func sent(_ tabs: [Tab]) -> some View {
        Part("Sent to your desktop") {
            ForEach(tabs) { tab in
                PageRow(title: tab.label, url: tab.url.absoluteString) {
                    browser.takeBack(tab)
                } close: {
                    withAnimation { browser.forget(sent: tab) }
                }
            }
            Text("These wait for Magnetite on a computer to open them. Tap one to open it here again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    /// What the private space is, at its top.
    private var privateNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Private tabs", systemImage: "theatermasks")
                .font(.headline)
            Text("Pages opened here leave no history, and their cookies and logins are gone when Magnetite quits. Private tabs are not shown on your other devices, and not kept when the app ends.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 22))
    }

    private var invitation: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Your spaces from the desktop", systemImage: "arrow.triangle.2.circlepath")
                .font(.headline)
            Text("Join the sync chain of Magnetite on your computer to see its spaces, favorites and pinned tabs here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Join a Sync Chain", action: join)
                .buttonStyle(.borderedProminent)
                .padding(.top, 2)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 22))
    }
}

/// Holds the scroll view a list is in.
@MainActor private final class Scroller {
    weak var view: UIScrollView?
}

/// Finds the scroll view around it: SwiftUI's own cannot be told to scroll
/// by a few points at a time before iOS 18.
private struct ScrollFinder: UIViewRepresentable {
    let found: Scroller

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.found = found
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        var found: Scroller?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var above = superview
            while let view = above, !(view is UIScrollView) { above = view.superview }
            found?.view = above as? UIScrollView
        }
    }
}

/// A row while it is carried: as wide as it stands in the list, on a
/// ground of its own.
private struct Lifted<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) {
            content
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .frame(width: width)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
    }
}

/// Notes where a row stands in the list (`rows`), for the drag to find
/// the row it is over.
private struct Tracked: ViewModifier {
    let id: String
    @Binding var frames: [String: CGRect]

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("rows")) } action: { frames[id] = $0 }
            .onDisappear { frames[id] = nil }
    }
}

/// A part of a space's page: a small heading, maybe with an action at its
/// end, over its rows.
private struct Part<Rows: View, Trailing: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let rows: Rows
    @ViewBuilder let trailing: Trailing

    init(_ title: LocalizedStringResource, @ViewBuilder rows: () -> Rows, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.rows = rows()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                // Verbatim: the capitals are only drawn, VoiceOver reads the
                // words as written (it spells a localized text out in capitals).
                Text(verbatim: String(localized: title))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                trailing
            }
            .padding(.bottom, 4)
            rows
        }
    }
}

extension Part where Trailing == EmptyView {
    init(_ title: LocalizedStringResource, @ViewBuilder rows: () -> Rows) {
        self.init(title, rows: rows, trailing: { EmptyView() })
    }
}

private func site(_ url: String) -> String {
    URL(string: url).map(Address.site(of:)) ?? url
}

/// A page in a list: its mark, title and site; with `close`, a button to
/// close it. `marked`: the tab on screen; `pending`: a change no desktop
/// made yet.
private struct PageRow: View {
    let title: String
    let url: String
    var marked = false
    var pending = false
    let open: () -> Void
    var close: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            // A tap, not a button: a button inside the row keeps the row
            // from being dragged.
            HStack(spacing: 12) {
                SiteMark(title: title, url: url, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title.isEmpty ? site(url) : title)
                            .lineLimit(1)
                            .fontWeight(marked ? .semibold : .regular)
                        if pending { Waiting() }
                    }
                    Text(site(url))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .onTapGesture(perform: open)
            if let close {
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
            }
        }
        .padding(.vertical, 6)
        // The tab on screen sits on a wash of the space's colour, which
        // reaches past the rows' edge.
        .padding(.horizontal, 8)
        .background(marked ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
        .padding(.horizontal, -8)
    }
}

/// One line of a held item's menu.
private struct Act: Identifiable {
    let id = UUID()
    let title: String
    let symbol: String
    var destructive = false
    /// A link to share, in place of `run`.
    var share: URL?
    var run: () -> Void = {}
}

/// The menu of a held item: its lines on glass, as the system draws a menu.
private struct ActionPanel: View {
    static let rowHeight: CGFloat = 46
    let acts: [Act]
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(acts.enumerated()), id: \.element.id) { index, act in
                if index > 0 { Divider().opacity(0.6) }
                if let url = act.share {
                    // Stays up while the system's sheet is asked for.
                    ShareLink(item: url) { line(act) }
                } else {
                    Button {
                        close()
                        act.run()
                    } label: {
                        line(act)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .glass(in: .rect(cornerRadius: 22), interactive: false)
        .shadow(color: .black.opacity(0.16), radius: 18, y: 6)
    }

    private func line(_ act: Act) -> some View {
        HStack(spacing: 12) {
            Text(act.title).lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            Image(systemName: act.symbol).frame(width: 24)
        }
        .foregroundStyle(act.destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
        .padding(.horizontal, 18)
        .frame(height: Self.rowHeight - 1)
        .contentShape(.rect)
    }
}

private struct FolderRow: View {
    let title: String
    let smart: Bool
    let open: Bool
    var pending = false
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: smart ? "sparkles.rectangle.stack" : (open ? "folder" : "folder.fill"))
                    .foregroundStyle(.tint)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title).lineLimit(1)
                        if pending { Waiting() }
                    }
                    if smart {
                        Text("Fills itself on the desktop")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if !smart {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 8)
    }
}

/// The mark of a change made here that no desktop of the chain made yet.
private struct Waiting: View {
    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(3)
            .background(.background, in: .circle)
            .accessibilityLabel("Waiting to sync")
    }
}

/// A site's mark: its icon if one is kept (`Favicons`), else the first
/// letter of its name in a colour of its own, on a light wash of it.
struct SiteMark: View {
    let title: String
    let url: String
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        if let icon = Favicons.shared.image(for: url) {
            Image(uiImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                // Icons are drawn for a light ground.
                .padding(size * 0.16)
                .frame(width: size, height: size)
                .background(.white, in: shape)
                .overlay(shape.strokeBorder(.quaternary))
        } else {
            let name = site(url)
            // The same site gets the same colour at every start.
            let hue = Double(name.unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) } % 360) / 360
            let dark = scheme == .dark
            Text((title.first ?? name.first).map { String($0).uppercased() } ?? "?")
                .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(hue: abs(hue), saturation: dark ? 0.35 : 0.55, brightness: dark ? 0.9 : 0.5))
                .frame(width: size, height: size)
                .background(Color(hue: abs(hue), saturation: dark ? 0.3 : 0.12, brightness: dark ? 0.28 : 0.97), in: shape)
                .overlay(shape.strokeBorder(.quaternary.opacity(0.6)))
        }
    }
}
