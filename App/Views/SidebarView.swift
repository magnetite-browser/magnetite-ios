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
    @State private var newSpaceShown = false
    @State private var spacesShown = false
    /// A new space was asked for in the list of spaces: once that is gone.
    @State private var wantsSpace = false
    /// What is being renamed.
    @State private var naming: Naming?
    @State private var name = ""

    var body: some View {
        TabView(selection: Binding(get: { browser.space.id }, set: show)) {
            ForEach(browser.spaces, id: \.id) { space in
                SpacePage(space: space, dismissable: dismissable, naming: $naming,
                          settings: { settingsShown = true }, spaces: { spacesShown = true }, show: { library = $0 },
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
        .sheet(isPresented: $spacesShown) {
            if wantsSpace {
                wantsSpace = false
                newSpaceShown = true
            }
        } content: {
            SpacesSheet { wantsSpace = true }
        }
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
        // Over a page only: once no page is in front the sheet is on its
        // way out, and its pages turn for no finger.
        guard !dismissable || browser.front != nil else { return }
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
                    HStack(spacing: 6) {
                        SpaceIcon(space: space, size: 20)
                        // The one in front says its name.
                        if front {
                            Text(space.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .padding(.horizontal, front ? 12 : 0)
                    .frame(minWidth: 40, minHeight: 36)
                        .background(front ? (space.tint ?? .accentColor).opacity(0.18) : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(space.title)
                .accessibilityAddTraits(front ? .isSelected : [])
                .accessibilityIdentifier("space.switch")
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
    @Binding var naming: Naming?
    let settings: () -> Void
    /// Show the list of spaces.
    let spaces: () -> Void
    let show: (Library) -> Void
    let join: () -> Void

    /// What is being dragged, whether it is over the list, and the row it
    /// is over.
    @State private var dragged: Dragged?
    @State private var inside = false
    @State private var hovered: String?
    @State private var atEdge = false
    /// The folder that takes what is carried, if it is let go now.
    @State private var takes: String?
    /// Where the rows stand in the list, by id.
    @State private var frames: [String: CGRect] = [:]
    /// The pinned rows and the favorites as a drag has them for now.
    @State private var shownPinned: [Row]?
    @State private var shownFavorites: [String]?
    @State private var newFolderShown = false
    /// The folder whose pages are shown, in a sheet.
    @State private var folderShown: Naming?
    /// The tabs of the other devices are listed, not only counted.
    @State private var othersShown = false
    /// The list is scrolled past what stands above the open tabs.
    @State private var amongTabs = false
    /// The list is scrolled past the pinned tiles, or among the tabs.
    @State private var pinsAway = false
    /// Where the open tabs' heading and the end of the pinned tiles stand
    /// in the list. Kept: the list takes away what is scrolled out of view.
    @State private var tabsStart: CGFloat?
    @State private var pinsEnd: CGFloat?
    /// The row that is carried, as it hangs at the finger.
    @State private var lift: Lift?
    /// The finger that carries a row, in the list's frame on screen.
    @State private var finger: CGPoint?
    /// The list's scroll view, to scroll it while a row is carried to its edge.
    @State private var scroller = Scroller()
    /// When a carried row last landed.
    @State private var landed = Date.distantPast

    private struct Lift {
        /// What it looks like while carried: a pinned tile (a folder's
        /// too), or a tab's card.
        enum Kind { case pin, card }

        /// Its id as `frames` has it.
        let id: String
        let title: String
        /// None: a folder.
        let url: String?
        /// Where the row stood when it was lifted, where in it the finger
        /// is, and where in the list the finger came down.
        let frame: CGRect
        let grab: CGSize
        let start: CGPoint
        /// Its top left corner in the list, now.
        var at: CGPoint
        var kind = Kind.pin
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
        case pinned(Page), folder(id: String, title: String, smart: Bool), tab(Tab)

        var dragged: Dragged {
            switch self {
            case let .pinned(page): .pinned(page.id)
            case let .folder(id, _, _): .pinned(id)
            case let .tab(tab): .tab(tab.id)
            }
        }

        /// Its id as `frames` has it.
        var id: String {
            switch self {
            case let .pinned(page): page.id
            case let .folder(id, _, _): id
            case let .tab(tab): tab.id.uuidString
            }
        }

        var title: String {
            switch self {
            case let .pinned(page): page.title
            case let .folder(_, title, _): title
            case let .tab(tab): tab.label
            }
        }

        /// None: a folder.
        var url: String? {
            switch self {
            case let .pinned(page): page.url
            case .folder: nil
            case let .tab(tab): tab.url.absoluteString
            }
        }

        var kind: Lift.Kind {
            switch self {
            case .pinned, .folder: .pin
            case .tab: .card
            }
        }
    }

    private enum Dragged: Equatable {
        case pinned(String), tab(Tab.ID)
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
            if !space.favorites.isEmpty { favorites }
            list(open)
        }
        .tint(space.tint)
        .sheet(item: $folderShown) { folder in
            FolderSheet(spaceID: space.id, path: [folder.id])
        }
        .sheet(isPresented: $newFolderShown) {
            NewFolderSheet(folders: space.pinned.folders) { title, parent in
                browser.change { await $0.newFolder(named: title, in: space.id, parent: parent) }
            }
        }
    }

    // MARK: Dragging

    /// The item at `point` of the list that can be held: a favorite, a
    /// pinned tile or a folder of a chain's sidebar, or a tab.
    private func item(at point: CGPoint) -> Held? {
        guard let id = frames.first(where: { $0.value.contains(point) })?.key else { return nil }
        if let tab = browser.tabs.first(where: { $0.id.uuidString == id }) { return .tab(tab) }
        guard editable else { return nil }
        switch space.pinned.first(where: { $0.item.id == id })?.item {
        case let .page(page): return .pinned(page)
        case let .folder(id, title, smart, _): return .folder(id: id, title: title, smart: smart)
        case nil: return nil
        }
    }

    /// The finger rests on the item at `point` (`Scroller`): it lifts, and
    /// after a moment its menu comes up beside it, as the system's own
    /// does. Moved, the menu goes and the item hangs at the finger, as wide
    /// and as high as it stands in the list, while the others make room.
    /// Let go without a move, it stays lifted with its menu.
    ///
    /// Not the system's menu and drag: in this list its menu takes the
    /// finger, and a held row could not be moved up or down. And not a
    /// gesture of the items' own: a swipe that began on one would not
    /// scroll the list.
    private func held(at point: CGPoint) {
        guard let item = item(at: point), let frame = frames[item.id] else { return }
        dragged = item.dragged
        holding = item
        menu = nil
        inside = true
        hovered = item.id
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.smooth(duration: 0.15)) {
            lift = Lift(id: item.id, title: item.title, url: item.url, frame: frame,
                        grab: CGSize(width: point.x - frame.minX, height: point.y - frame.minY),
                        start: point, at: frame.origin, kind: item.kind)
        }
        // Still held where it was, a moment later: its menu.
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if holding == item, lift?.moved == false {
                withAnimation(.smooth(duration: 0.2)) { menu = item }
            }
        }
    }

    /// The finger that holds an item is at `point` of the list now.
    private func held(movedTo point: CGPoint) {
        guard let lift, !lift.landing else { return }
        if hypot(point.x - lift.start.x, point.y - lift.start.y) > 8, !lift.moved {
            self.lift?.moved = true
            withAnimation(.smooth(duration: 0.15)) { menu = nil }
        }
        guard self.lift?.moved == true else { return }
        self.lift?.at = CGPoint(x: point.x - lift.grab.width, y: point.y - lift.grab.height)
        // Where the finger is on screen: the list may scroll under it.
        finger = CGPoint(x: point.x, y: point.y - (scroller.view?.contentOffset.y ?? 0))
        carried(to: point)
    }

    /// The finger let go, or the hold was taken away.
    private func released() {
        guard let lift, !lift.landing else { return }
        // The finger comes up over a row: that is no tap on it.
        landed = Date()
        finger = nil
        if lift.moved {
            // Into a folder: it goes to where the folder is.
            let into = takes.flatMap { frames[$0]?.origin }
            _ = dropped()
            holding = nil
            // It settles into the place the rows left open for it, and
            // only then is the row there itself again.
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                self.lift?.at = into ?? frames[lift.id]?.origin ?? lift.at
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
            let x = min(max(lift.frame.minX, 0), max(across - width, 0))
            Color.black.opacity(0.001)
                .padding(-3000)
                .onTapGesture(perform: closeMenu)
            ActionPanel(acts: acts, close: closeMenu)
                .frame(width: width)
                // With room neither below nor above (a card can be most of
                // the list's height): over the item's lower part.
                .offset(x: x, y: up ? above : min(below, max(bottom - 10 - height, top)))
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

    /// What is carried, over the list where the finger has it: as wide as
    /// it stood there.
    @ViewBuilder private var carriedRow: some View {
        if let lift {
            Group {
                switch lift.kind {
                case .pin:
                    PinTile(title: lift.title, url: lift.url)
                        .frame(width: lift.frame.width)
                case .card:
                    if let tab = browser.tabs.first(where: { $0.id.uuidString == lift.id }) {
                        TabCard(tab: tab, image: browser.snapshots.image(for: tab.id),
                                front: tab.id == browser.front, pinned: isPinned(tab)) {}
                            .frame(width: lift.frame.width, height: lift.frame.height)
                    }
                }
            }
            .scaleEffect(lift.landing ? 1 : 1.05)
            .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
            .offset(x: lift.at.x, y: lift.at.y)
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
        // At a tile's left edge: before it, also where the tile is a folder
        // that would else take what is carried.
        let edge = id.flatMap { frames[$0] }.map { point.x < $0.minX + $0.width * 0.22 } ?? false
        guard id != hovered || edge != atEdge else { return }
        hovered = id
        atEdge = edge
        guard let id else {
            takes = nil
            return
        }
        switch dragged {
        case let .pinned(item):
            let rows = shownPinned ?? space.pinned
            let place: (folder: String?, before: String?)?
            if id == Self.pinnedEnd {
                place = rows.last?.item.id == item && rows.last?.depth == 0 ? nil : (nil, nil)
            } else if edge, id != item, !rows.subtree(of: item).contains(where: { $0.item.id == id }) {
                place = (rows.parent(of: id), id)
            } else {
                place = rows.place(of: item, droppedOn: id)
            }
            guard let place else {
                takes = nil
                return
            }
            // Onto a folder: it takes the tile when the finger lets go. Not
            // before: the tile would leave the others, and they would move
            // away under the finger.
            if place.folder == id {
                takes = id
                return
            }
            takes = nil
            withAnimation(.smooth(duration: 0.25)) {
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
            takes = nil
        }
        switch dragged {
        case let .pinned(item):
            if let folder = takes {
                shownPinned = (shownPinned ?? space.pinned).moving(item, into: folder, before: nil)
                browser.change { await $0.movePinned(item, into: folder, before: nil) }
                break
            }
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
            // Not under another row that is carried by now: it would jump back.
            guard dragged == nil else { return }
            shownPinned = nil
        }
        return true
    }

    private static let pinnedEnd = "pinned.end"

    /// Everything the list shows in the order it shows it, by id.
    private func order(_ tabs: [Tab]) -> [String] {
(shownPinned ?? space.pinned).filter { $0.depth == 0 }.map(\.item.id) + tabs.map(\.id.uuidString)
            + (othersShown ? space.today.map(\.id) : [])
    }

    private static let top = "list.top"
    private static let tabs = "list.tabs"

    private func list(_ open: [Tab]) -> some View {
        // What a finger resting on the list does, with the space as it is now.
        scroller.holds = { item(at: $0) != nil }
        scroller.began = held(at:)
        scroller.moved = held(movedTo:)
        scroller.ended = released
        // Scrolled to where the open tabs begin: the list is among the
        // tabs, their heading held at its top edge. Scrolled past the
        // pinned tiles: they are out of view, and so is the way to them.
        let pinsEnd = space.pinned.isEmpty ? nil : pinsEnd
        let settle = {
            guard let view = scroller.view else { return }
            let offset = view.contentOffset.y + view.adjustedContentInset.top
            let among = tabsStart.map { offset > $0 - 1 } ?? false
            if among != amongTabs { amongTabs = among }
            let away = among || (pinsEnd.map { offset > $0 } ?? false)
            if away != pinsAway { pinsAway = away }
        }
        scroller.scrolled = { _ in settle() }
        let sent = browser.sent.filter { $0.space == space.id }
        return ScrollViewReader { proxy in
            ScrollView {
                // The open tabs last: only they grow without end, and what
                // stood below them would be out of reach. Their heading
                // stays in view while they scroll.
                LazyVStack(alignment: .leading, spacing: 26, pinnedViews: [.sectionHeaders]) {
                    Color.clear.frame(height: 0).id(Self.top)
                        // Not a part of its own: no gap for it.
                        .padding(.bottom, -26)
                    if sync.joined, let error = sync.lastError { failure(error) }
                    if space.id == Browser.privateSpace.id {
                        privateNote
                    } else if !sync.joined {
                        invitation
                    }
                    if !space.pinned.isEmpty { pinned(open: Set(open.compactMap(\.origin))) }
                    if !space.today.isEmpty { others }
                    if !sent.isEmpty { self.sent(sent) }
                    Color.clear.frame(height: 0)
                        // Not a part of its own: no gap for it.
                        .padding(.bottom, -26)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("rows")).minY } action: {
                            tabsStart = $0
                        }
                    here(open)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 24)
                // The rows glide to where they stand now, whenever their order
                // changes: under a carried row, and when the chain changed it.
                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: order(open))
                .overlay(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        // The menu above the lifted item: where it has room
                        // neither below nor above the item, it lies over it.
                        carriedRow
                        heldMenu
                    }
                }
                .background { ScrollFinder(found: scroller) }
                .task(id: lift != nil) {
                    if lift != nil { await scrollAtEdges() }
                }
                .coordinateSpace(.named("rows"))
                // The chain has the change: its rows are the ones to show.
                .onChange(of: space.pinned) { if dragged == nil { shownPinned = nil } }
                .onChange(of: space.favorites) { if dragged == nil { shownFavorites = nil } }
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
            // Among the tabs: the way back up to what is pinned.
            .overlay(alignment: .top) {
                if pinsAway, lift == nil, !space.pinned.isEmpty || !space.today.isEmpty {
                    Button {
                        withAnimation(.smooth) { proxy.scrollTo(Self.top, anchor: .top) }
                    } label: {
                        Label(space.pinned.isEmpty ? "Other Devices" : "Pinned", systemImage: "chevron.up")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .glass(in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("list.up")
                    .padding(.top, 52)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .animation(.smooth(duration: 0.2), value: amongTabs)
            .animation(.smooth(duration: 0.2), value: pinsAway)
            .onChange(of: tabsStart) { settle() }
            .onChange(of: pinsEnd) { settle() }
            // Over a page (the Tabs button): at the open tabs, the one on
            // screen in view. As the start page: from the top.
            .task {
                guard dismissable, space.id == browser.space.id, !open.isEmpty else { return }
                let front = browser.front.flatMap { id in open.firstIndex { $0.id == id } }
                // Twice: the first time the list has not measured what
                // stands above the tabs, and lands beside them.
                for _ in 0..<2 {
                    if let front, front >= 4 {
                        proxy.scrollTo(open[front].id, anchor: .center)
                    } else {
                        proxy.scrollTo(Self.tabs, anchor: .top)
                    }
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        }
    }

    /// The tabs of the other devices: how many, and listed at a tap. They
    /// stand above the open tabs, which may be many.
    private var others: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.smooth(duration: 0.25)) { othersShown.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "laptopcomputer.and.iphone")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                    Text("On Your Other Devices")
                        .font(.subheadline)
                    Text(verbatim: "\(space.today.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(othersShown ? 90 : 0))
                }
                .padding(.horizontal, 8)
                .frame(height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if othersShown {
                ForEach(space.today, id: \.id) { page in
                    Divider().padding(.leading, 44)
                    PageRow(title: page.title, url: page.url) { browser.open(page) }
                        .padding(.horizontal, 8)
                }
            }
        }
        .background(Color.tile, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.quaternary))
        .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
    }

    private var header: some View {
        HStack(spacing: 10) {
            // The space's name: a tap lists the spaces by name.
            Button(action: spaces) {
                HStack(spacing: 10) {
                    SpaceIcon(space: space, size: 26)
                    Text(space.title)
                        .font(.title.weight(.bold))
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.tertiary)
                    if space.pending { Waiting() }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows all spaces")
            .accessibilityIdentifier("space.title")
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

    /// The favorites, in one row that stays above the list: their marks,
    /// more of them a swipe along the row away. Held, one says its name and
    /// what can be done with it; carried onto another, it takes its place.
    private var favorites: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(favoritesShown, id: \.id) { page in
                    let name = page.title.isEmpty ? site(page.url) : page.title
                    Button {
                        browser.open(page)
                    } label: {
                        SiteMark(title: page.title, url: page.url, size: 48)
                            .overlay(alignment: .topTrailing) {
                                if page.pending { Waiting().offset(x: 5, y: -5) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .contextMenu {
                        Section(name) {
                            if editable {
                                Button("Rename…", systemImage: "pencil") {
                                    naming = Naming(id: page.id, title: page.title)
                                }
                                Button("Remove from Favorites", systemImage: "star.slash", role: .destructive) {
                                    browser.change { await $0.remove(page.id) }
                                }
                            }
                        }
                    }
                    .draggable(page.id)
                    .dropDestination(for: String.self) { ids, _ in
                        guard editable, let item = ids.first else { return false }
                        return moveFavorite(item, onto: page.id)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: favoritesShown.map(\.id))
        }
        .scrollIndicators(.hidden)
    }

    /// Favorite `item` was dropped on `target`: it takes that place, and
    /// the chain is told. False: nothing to move.
    private func moveFavorite(_ item: String, onto target: String) -> Bool {
        var ids = space.favorites.map(\.id)
        guard item != target, let from = ids.firstIndex(of: item), let to = ids.firstIndex(of: target) else { return false }
        ids.insert(ids.remove(at: from), at: to)
        shownFavorites = ids
        // Before the favorite that follows it here; after the last one
        // here: before the one that follows that one among all.
        var before = ids.dropFirst(to + 1).first
        if before == nil, to > 0 {
            let all = (sync.sidebar?.favorites ?? []).map(\.page.id).filter { $0 != item }
            before = all.firstIndex(of: ids[to - 1]).flatMap { all.dropFirst($0 + 1).first }
        }
        browser.change { await $0.moveFavorite(item, before: before) }
        // The row shown gives way to the chain's once it has the change, or
        // after a moment if it took none.
        Task {
            try? await Task.sleep(for: .seconds(3))
            shownFavorites = nil
        }
        return true
    }

    /// What is pinned at the top of the tree, as tiles two beside each
    /// other: a page, or a folder with the marks of what it holds; a tap
    /// shows that in a sheet (`FolderSheet`), as a phone's home screen and
    /// other browsers' tab groups open. A page that is open here is marked:
    /// its card is among the open tabs. Carried onto a folder, a tile goes
    /// into it.
    private func pinned(open: Set<String>) -> some View {
        let rows = shownPinned ?? space.pinned
        return Part("Pinned") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(rows.filter { $0.depth == 0 }, id: \.item.id) { row in
                    switch row.item {
                    case let .folder(id, title, smart, pending):
                        PinTile(title: title, url: nil, smart: smart, pending: pending,
                                holds: rows.subtree(of: id).compactMap(\.item.page),
                                // What is carried over it would go into it.
                                taking: takes == id)
                            .contentShape(.rect)
                            .onTapGesture {
                                guard lift == nil, Date().timeIntervalSince(landed) > 0.4 else { return }
                                folderShown = Naming(id: id, title: title)
                            }
                            .accessibilityElement()
                            .accessibilityLabel(title)
                            .accessibilityValue("\(rows.subtree(of: id).compactMap(\.item.page).count) pages")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("pinned.folder")
                            .opacity(lift?.id == id ? 0.3 : 1)
                            .modifier(tracked(id))
                    case let .page(page):
                        PinTile(title: page.title, url: page.url, open: open.contains(page.id), pending: page.pending)
                            .contentShape(.rect)
                            .onTapGesture {
                                guard lift == nil, Date().timeIntervalSince(landed) > 0.4 else { return }
                                browser.open(page)
                            }
                            .accessibilityElement()
                            .accessibilityLabel(page.title.isEmpty ? site(page.url) : page.title)
                            .accessibilityAddTraits(open.contains(page.id) ? [.isButton, .isSelected] : .isButton)
                            .accessibilityIdentifier("pinned.page")
                            .opacity(lift?.id == page.id ? 0.3 : 1)
                            .modifier(tracked(page.id))
                    }
                }
            }
            // Below the last tile: to the end of the tree, out of any folder.
            Color.clear
                .frame(height: 10)
                .contentShape(.rect)
                .modifier(tracked(Self.pinnedEnd))
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("rows")).minY } action: {
                    pinsEnd = $0
                }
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

    /// Whether `tab` shows a pinned page of this space.
    private func isPinned(_ tab: Tab) -> Bool {
        guard let origin = tab.origin else { return false }
        return space.pinned.contains { $0.item.id == origin }
    }

    /// The tabs open here as cards: a picture of the page, its name below.
    /// Their heading says how many, and stays in view above them.
    private func here(_ tabs: [Tab]) -> some View {
        Section {
            Group {
                if tabs.isEmpty {
                    Text("No tabs open in this space. Type an address below, or pick a page above.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 16) {
                        ForEach(tabs) { tab in
                            TabCard(tab: tab, image: browser.snapshots.image(for: tab.id),
                                    front: tab.id == browser.front, pinned: isPinned(tab)) {
                                // The finger that let a card go did not tap it.
                                guard lift == nil, Date().timeIntervalSince(landed) > 0.4 else { return }
                                browser.show(tab)
                            } close: {
                                withAnimation { browser.close(tab) }
                            }
                            // The carried card is this one, a little larger: nothing
                            // of it stays behind to show beside it.
                            .opacity(lift?.id == tab.id.uuidString ? 0 : 1)
                            .modifier(tracked(tab.id.uuidString))
                            .id(tab.id)
                        }
                    }
                }
            }
            // Right below its heading, not a part's gap away.
            .padding(.top, -20)
        } header: {
            PartHeading(title: "Open here", count: tabs.isEmpty ? nil : tabs.count) {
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
            .padding(.vertical, 8)
            .padding(.horizontal, 18)
            // A ground of its own only while it is held over the cards.
            .background(.bar.opacity(amongTabs ? 1 : 0))
            .padding(.horizontal, -18)
            .id(Self.tabs)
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

/// Holds the scroll view a list is in, and tells when a finger rests on
/// it: the list's items are held and moved through this, so a swipe that
/// begins on one scrolls the list as anywhere else.
@MainActor private final class Scroller: NSObject, UIGestureRecognizerDelegate {
    weak var view: UIScrollView? {
        didSet { if view !== oldValue { attach() } }
    }

    /// Whether something that can be held is at this point of the list.
    var holds: (CGPoint) -> Bool = { _ in false }
    /// A finger rested at this point; then where it is; then it let go.
    var began: (CGPoint) -> Void = { _ in }
    var moved: (CGPoint) -> Void = { _ in }
    var ended: () -> Void = {}
    /// How far down the list is scrolled, whenever that changes.
    var scrolled: (CGFloat) -> Void = { _ in }
    private var press: UILongPressGestureRecognizer?
    private var watching: NSKeyValueObservation?

    private func attach() {
        if let press { press.view?.removeGestureRecognizer(press) }
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
        press.minimumPressDuration = 0.3
        press.delegate = self
        view?.addGestureRecognizer(press)
        self.press = press
        watching = view?.observe(\.contentOffset) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.scrolled(view.contentOffset.y + view.adjustedContentInset.top) }
        }
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        holds(recognizer.location(in: view))
    }

    @objc private func pressed(_ press: UILongPressGestureRecognizer) {
        // In the list's own measure: it moves with what scrolls.
        let point = press.location(in: view)
        switch press.state {
        case .began:
            // What is carried goes where the finger goes: neither the list
            // nor the spaces' pages around it scroll under it.
            var above: UIView? = view
            while let view = above {
                if let pan = (view as? UIScrollView)?.panGestureRecognizer, pan.isEnabled {
                    pan.isEnabled = false
                    pan.isEnabled = true
                }
                above = view.superview
            }
            began(point)
        case .changed:
            moved(point)
        case .ended, .cancelled, .failed:
            ended()
        default:
            break
        }
    }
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

/// A pinned page or a folder as a tile: its mark and its name. A page
/// that is `open` has a tab here. A folder shows the marks of the first
/// pages it `holds` and how many there are; `taking`: what is carried
/// over it would go into it. `pending`: a change no desktop made yet.
private struct PinTile: View {
    let title: String
    /// None: a folder.
    let url: String?
    var smart = false
    var open = false
    var pending = false
    var holds: [Page] = []
    var taking = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 8) {
            if let url {
                SiteMark(title: title, url: url, size: 28)
            } else if smart || holds.isEmpty {
                Image(systemName: smart ? "sparkles.rectangle.stack" : "folder")
                    .foregroundStyle(.tint)
                    .frame(width: 28, height: 28)
            } else {
                // The first four pages inside, two by two.
                VStack(spacing: 2) {
                    ForEach(0..<2, id: \.self) { line in
                        HStack(spacing: 2) {
                            ForEach(0..<2, id: \.self) { column in
                                let at = line * 2 + column
                                if at < holds.count {
                                    SiteMark(title: holds[at].title, url: holds[at].url, size: 11)
                                } else {
                                    Color.clear.frame(width: 11, height: 11)
                                }
                            }
                        }
                    }
                }
                .frame(width: 28, height: 28)
                .background(.tint.opacity(0.14), in: .rect(cornerRadius: 8))
            }
            Text(title.isEmpty ? site(url ?? "") : title)
                .font(.subheadline)
                .lineLimit(1)
            if pending { Waiting() }
            Spacer(minLength: 0)
            if url == nil, !holds.isEmpty {
                Text(verbatim: "\(holds.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(taking ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(Color.tile), in: shape)
        .overlay(shape.strokeBorder(.quaternary))
        .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
        // A page that is open here, and a folder about to take what is
        // carried: in the space's colour.
        .overlay(shape.strokeBorder(.tint, lineWidth: taking ? 2 : 1.5).opacity((url != nil && open) || taking ? 1 : 0))
        .scaleEffect(taking ? 1.04 : 1)
        .animation(.smooth(duration: 0.15), value: taking)
    }
}

/// What a pinned folder holds, in a sheet over the space's page: its pages
/// and folders as tiles. A folder inside shows in the same sheet, with the
/// way back above its name. Held, a tile offers what can be done with it.
private struct FolderSheet: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    let spaceID: String
    /// The folders gone into, by id: the last one is shown.
    @State var path: [String]
    @State private var naming: Naming?
    @State private var name = ""

    private var space: Space? { browser.spaces.first { $0.id == spaceID } }
    private var editable: Bool { sync.joined && sync.sidebar != nil }

    var body: some View {
        let rows = space?.pinned ?? []
        Group {
            if let id = path.last, let row = rows.first(where: { $0.item.id == id }),
               case let .folder(_, title, smart, _) = row.item {
                let inside = rows.subtree(of: id).dropFirst().filter { $0.depth == row.depth + 1 }
                VStack(alignment: .leading, spacing: 14) {
                    if path.count > 1, let above = rows.first(where: { $0.item.id == path[path.count - 2] }),
                       case let .folder(_, parent, _, _) = above.item {
                        Button {
                            withAnimation(.smooth(duration: 0.2)) { _ = path.removeLast() }
                        } label: {
                            Label(parent, systemImage: "chevron.left").font(.subheadline)
                        }
                    }
                    HStack(spacing: 10) {
                        Image(systemName: smart ? "sparkles.rectangle.stack" : "folder")
                            .foregroundStyle(.tint)
                        Text(title)
                            .font(.title3.weight(.bold))
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: "\(inside.count)")
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if editable {
                            Menu {
                                Button("Rename…", systemImage: "pencil") { naming = Naming(id: id, title: title) }
                                moves(id, in: rows)
                                if !smart {
                                    // What a deleted folder holds stays pinned, where the folder was.
                                    Button("Delete Folder", systemImage: "trash", role: .destructive) {
                                        browser.change { await $0.removeFolder(id) }
                                    }
                                }
                            } label: {
                                Label("More", systemImage: "ellipsis")
                                    .labelStyle(.iconOnly)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 36, height: 36)
                                    .background(Color.tile, in: .circle)
                                    .overlay(Circle().strokeBorder(.quaternary))
                            }
                        }
                    }
                    if inside.isEmpty {
                        Text(smart ? "This folder fills itself on the desktop."
                            : "Nothing in this folder yet. Hold a pinned page and move it onto the folder.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                            ForEach(inside, id: \.item.id) { row in
                                tile(row, in: rows)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.horizontal, 18)
                .padding(.top, 28)
            } else {
                // The folder is gone (deleted here, or on another device).
                Color.clear.onAppear {
                    if path.count > 1 { path.removeLast() } else { dismiss() }
                }
            }
        }
        .tint(space?.tint)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // Its own ground: the page behind would show through its tiles.
        .presentationBackground(Color(.systemGroupedBackground))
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

    @ViewBuilder private func tile(_ row: Row, in rows: [Row]) -> some View {
        switch row.item {
        case let .folder(id, title, smart, pending):
            Button {
                withAnimation(.smooth(duration: 0.2)) { path.append(id) }
            } label: {
                PinTile(title: title, url: nil, smart: smart, pending: pending,
                        holds: rows.subtree(of: id).compactMap(\.item.page))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("folder.folder")
            .contextMenu {
                if editable {
                    Button("Rename…", systemImage: "pencil") { naming = Naming(id: id, title: title) }
                    moves(id, in: rows)
                    if !smart {
                        Button("Delete Folder", systemImage: "trash", role: .destructive) {
                            browser.change { await $0.removeFolder(id) }
                        }
                    }
                }
            }
        case let .page(page):
            Button {
                browser.open(page)
                dismiss()
            } label: {
                PinTile(title: page.title, url: page.url,
                        open: browser.tabs.contains { $0.origin == page.id }, pending: page.pending)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(page.title.isEmpty ? site(page.url) : page.title)
            .accessibilityIdentifier("folder.page")
            .contextMenu {
                if editable {
                    Button("Rename…", systemImage: "pencil") { naming = Naming(id: page.id, title: page.title) }
                    moves(page.id, in: rows)
                    Button("Unpin", systemImage: "pin.slash", role: .destructive) {
                        browser.change { await $0.remove(page.id) }
                    }
                }
            }
        }
    }

    /// Where pinned item `id` can move to: the top of the tree, and the
    /// other folders, last in each.
    @ViewBuilder private func moves(_ id: String, in rows: [Row]) -> some View {
        let inside = Set(rows.subtree(of: id).map(\.item.id))
        let from = rows.parent(of: id)
        if from != nil {
            Button("Move to Top Level", systemImage: "arrow.up.to.line") {
                browser.change { await $0.movePinned(id, into: nil, before: nil) }
            }
        }
        ForEach(rows.folders.filter { !inside.contains($0.id) && $0.id != from }, id: \.id) { folder in
            Button("Move to “\(folder.title)”", systemImage: "folder") {
                browser.change { await $0.movePinned(id, into: folder.id, before: nil) }
            }
        }
    }
}

/// A tab open here as a card: the picture of its page (`Snapshots`), or its
/// site's mark while there is none, with its name below. `front`: the tab
/// on screen; `pinned`: it shows a pinned page of its space. With `close`,
/// a button to close it.
private struct TabCard: View {
    let tab: Tab
    let image: UIImage?
    var front = false
    var pinned = false
    let open: () -> Void
    var close: (() -> Void)?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(spacing: 7) {
            Color.tile
                .aspectRatio(1 / Snapshots.shape, contentMode: .fit)
                .overlay(alignment: .top) {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        SiteMark(title: tab.label, url: tab.url.absoluteString, size: 48)
                            .frame(maxHeight: .infinity)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(front ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                                            lineWidth: front ? 2.5 : 1))
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                // A tap, not a button: a button would keep the card from
                // being dragged.
                .contentShape(shape)
                .onTapGesture(perform: open)
                .accessibilityElement()
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(front ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("tab.card")
                .overlay(alignment: .topLeading) {
                    if pinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(.tint, in: .circle)
                            .padding(7)
                            .accessibilityLabel("Pinned")
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let close {
                        Button("Close", systemImage: "xmark", action: close)
                            .labelStyle(.iconOnly)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(.black.opacity(0.5), in: .circle)
                            // On a dark page too.
                            .overlay(Circle().strokeBorder(.white.opacity(0.4)))
                            // Room around it to touch.
                            .padding(7)
                            .contentShape(.rect)
                    }
                }
            HStack(spacing: 5) {
                SiteMark(title: tab.label, url: tab.url.absoluteString, size: 16)
                Text(tab.label)
                    .font(.caption)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)
            .accessibilityHidden(true)
        }
    }
}

/// Notes where a row stands in the list (`rows`), for the drag to find
/// the row it is over.
private struct Tracked: ViewModifier {
    let id: String
    @Binding var frames: [String: CGRect]
    /// Where it stands, kept for when it comes back into view: a list
    /// that only builds what is in view takes it out and puts it back
    /// without its place having changed.
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("rows")) } action: {
                frame = $0
                frames[id] = $0
            }
            .onAppear { if let frame { frames[id] = frame } }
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
            PartHeading(title: title) { trailing }
                .padding(.bottom, 4)
            rows
        }
    }
}

/// The small heading of a part of a space's page, maybe with how many it
/// holds and with an action at its end.
private struct PartHeading<Trailing: View>: View {
    let title: LocalizedStringResource
    var count: Int?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack {
            // Verbatim: the capitals are only drawn, VoiceOver reads the
            // words as written (it spells a localized text out in capitals).
            Text(verbatim: String(localized: title))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text(verbatim: "\(count)")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            trailing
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

extension Color {
    /// The ground of a tile or a card on a space's page: white on the
    /// light page, a lighter grey on the dark one.
    static let tile = Color(.secondarySystemGroupedBackground)
}
