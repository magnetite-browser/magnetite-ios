import SwiftUI
import UIKit

// MARK: Narrow screens

/// The bar of a narrow screen, floating over the bottom of the page: back,
/// the address, the page's menu and the way to the sidebar. While the reader
/// scrolls down into a page it shrinks to the site's name.
struct PhoneBar: View {
    @Environment(Browser.self) private var browser
    /// The page in front, if a tab is.
    let page: WebPage?
    @Binding var sidebarShown: Bool
    /// How far a swipe along the bar has gone, as a share of the way to the
    /// next tab: below 0 towards the newer one. The page goes along (`RootView`).
    @Binding var slide: CGFloat

    @State private var text = ""
    @FocusState private var editing: Bool
    /// A copied link is there to offer while typing.
    @State private var copied = false
    /// Where the keyboard begins, in the window; `nil`: no keyboard. It is
    /// the address field's, a page's, or Find on Page's bar (which can stay
    /// up without keys).
    @State private var keyboardTop: CGFloat?
    /// Where the bar ends while it rests at the bottom, in the window.
    @State private var restingBottom: CGFloat = 0
    /// The window's top edge that content keeps clear of (the status bar).
    @State private var topInset: CGFloat = 0
    @State private var library: Library?
    /// The swipe along the bar, through the tabs.
    @State private var swipe = BarSwipe()
    /// A new tab's second try to take the keyboard (`type`).
    @State private var retry: Task<Void, Never>?

    /// The height the bar keeps clear at the page's bottom edge.
    static let height: CGFloat = 60

    private var small: Bool { page?.reading == true && !editing }

    var body: some View {
        VStack(spacing: 8) {
            // While typing: what the text could mean, just above the field.
            if editing {
                SuggestionList(text: text, maxHeight: room, copied: copied) {
                    stopTyping()
                    text = ""
                }
            }
            ZStack {
                if small, let page {
                    SiteLabel(page: page)
                        // The small bar is swiped as the whole one.
                        .modifier(Swiped(swipe: swipe, slide: $slide) { sidebarShown = true })
                        .transition(.blurReplace)
                } else {
                    full
                        .transition(.blurReplace)
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: small)
        .animation(.smooth(duration: 0.25), value: page?.canGoForward)
        .animation(.smooth(duration: 0.25), value: editing)
        .padding(.horizontal, 14)
        .padding(.vertical, small ? 2 : 8)
        .frame(maxWidth: .infinity)
        // Typing in the page or finding in it: the bar steps aside. It stays
        // in place, so that the address field can take the keyboard.
        .opacity(aside ? 0 : 1)
        .allowsHitTesting(!aside)
        .background { HardwareKeys(page: page, editing: $editing, cancel: stopTyping) { library = $0 } }
        .sheet(item: $library) { $0.view }
        // A page picked while typing ends the typing.
        .onChange(of: browser.front) { _, now in
            if now != nil { editing = false }
        }
        .onChange(of: browser.newTabs) { type() }
        .task(id: editing) { copied = editing ? await SuggestionList.linkCopied() : false }
        // The bar follows the keyboard by itself (the layout ignores it):
        // SwiftUI's own room for the keyboard stays too large after Find on
        // Page, whose bar leaves without a last keyboard notification.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { restingBottom = $0 }
        .offset(y: editing ? -lift : 0)
        .animation(.smooth(duration: 0.3), value: editing ? lift : 0)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
                  let window = UIApplication.shared.connectedScenes.lazy
                    .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
            else { return }
            let top = window.convert(end, from: window.screen.coordinateSpace).minY
            keyboardTop = top < window.bounds.maxY ? top : nil
            topInset = window.safeAreaInsets.top
            page?.watchFind { keyboardTop = nil }
        }
    }

    private var aside: Bool { keyboardTop != nil && !editing }

    /// Take the keyboard for a new tab's address. Asked from the sidebar's
    /// sheet, the field cannot take it before the sheet is gone: once more
    /// then.
    private func type() {
        editing = true
        retry?.cancel()
        retry = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled, browser.front == nil { editing = true }
        }
    }

    /// The reader is done typing: no second try takes the keyboard back.
    private func stopTyping() {
        retry?.cancel()
        editing = false
    }

    /// How far the bar moves up to sit on the keyboard.
    private var lift: CGFloat {
        keyboardTop.map { max(0, restingBottom - $0) } ?? 0
    }

    /// The height between the status bar and the bar on the keyboard.
    private var room: CGFloat {
        max(120, restingBottom - lift - Self.height - topInset - 12)
    }

    private var full: some View {
        // Each glass shape for itself, not in a `GlassEffectContainer`:
        // shapes in one blend when they come close, and a menu's rows that
        // lie over the bar then take no touch.
        Group {
            HStack(spacing: 8) {
                if let page, !editing {
                    HistoryButton(page: page, forward: false)
                    // Only while there is a page to go forward to: the
                    // address has the room otherwise.
                    if page.canGoForward {
                        HistoryButton(page: page, forward: true)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                SwipedAddress(page: page, text: $text, editing: $editing, swipe: swipe)
                if editing {
                    RoundButton("Cancel", systemImage: "xmark") { stopTyping() }
                } else if let page {
                    PageMenu(page: page)
                    TabsButton { sidebarShown = true }
                }
            }
        }
        // Anywhere on the bar, its buttons too.
        .modifier(Swiped(swipe: swipe, slide: $slide, on: page != nil && !editing) { sidebarShown = true })
    }
}

/// A swipe along a bar, through the space's tabs: how far it has pulled the
/// address aside, and the room the address has there.
@MainActor @Observable
final class BarSwipe {
    var pull: CGFloat = 0
    /// The width the address has between the buttons.
    var slot: CGFloat = 0

    /// The way a swipe goes to the next tab: the address's room, also for
    /// the small bar, which has none of its own.
    var way: CGFloat { slot > 0 ? slot : 240 }

    /// The gap between the address and the next tab's during a swipe: wide,
    /// so the two read as two tabs.
    static let gap: CGFloat = 32

    /// How much of its room the address has given up. The gap travels with
    /// it: at the swipe's end the next one has the whole room.
    var shift: CGFloat {
        slot > 0 ? abs(pull) / slot * (slot + Self.gap) : 0
    }
}

/// The address of a bar that can be swiped (`Swiped`). During a swipe two
/// stand-ins take its place, each exactly as wide as its share of the
/// room, so nothing reaches over the buttons beside it: the address, whose
/// edge behind the finger comes along while the one ahead stays, and the
/// next tab's, which slides in from the other side into the room left.
/// Once the next one has three quarters of the room, the address is gone.
struct SwipedAddress: View {
    @Environment(Browser.self) private var browser
    let page: WebPage?
    @Binding var text: String
    var editing: FocusState<Bool>.Binding
    let swipe: BarSwipe

    var body: some View {
        let (pull, slot, shift) = (swipe.pull, swipe.slot, swipe.shift)
        let coming = max(shift - BarSwipe.gap, 0)
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { swipe.slot = $0 }
            .overlay {
                AddressField(page: page, text: $text, editing: editing, standsBack: pull != 0)
            }
            .overlay(alignment: pull < 0 ? .leading : .trailing) {
                if pull != 0, let url = page?.url, slot - shift > 44 {
                    standIn(Address.site(of: url), width: slot - shift)
                        .opacity(min(max((0.75 - coming / slot) / 0.15, 0), 1))
                }
            }
            .overlay(alignment: pull < 0 ? .trailing : .leading) {
                if let next, coming > 16 {
                    standIn(next, width: coming)
                }
            }
    }

    /// An address as the field shows it, `width` wide. Its name is not cut
    /// short with "…": it is there once it has the room.
    private func standIn(_ site: String, width: CGFloat) -> some View {
        Text(site)
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .opacity(min(max((width - 90) / 40, 0), 1))
            .frame(width: width, height: 44)
            .clipShape(Capsule())
            .glass(in: Capsule(), interactive: false)
            .accessibilityHidden(true)
    }

    /// What the swipe brings in: the site of the tab beside the one in
    /// front, to the left a new tab past the newest. `nil`: no tab that way.
    private var next: String? {
        guard swipe.pull != 0 else { return nil }
        if let tab = browser.neighbour(newer: swipe.pull < 0) { return Address.site(of: tab.url) }
        return swipe.pull < 0 ? String(localized: "New Tab") : nil
    }
}

/// Makes a bar, or a part of it, take the swipe through the space's tabs
/// as they lie in a row, the newest last: to the left shows the next newer
/// one, and past the newest a new tab; to the right the next older one.
/// The page goes along by `slide`, the share of the way gone. A swipe up
/// runs `up`. Not `on`: no swipe (typing, no page).
struct Swiped: ViewModifier {
    @Environment(Browser.self) private var browser
    let swipe: BarSwipe
    @Binding var slide: CGFloat
    var on = true
    var up: (() -> Void)?

    func body(content: Content) -> some View {
        // Before the buttons in the bar: a swipe that ends on the address
        // is not a tap on it.
        content.highPriorityGesture(drag, including: on ? .all : .subviews)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { drag in
                let across = min(max(drag.translation.width, -swipe.way), swipe.way)
                // No tab that way: the address only gives a little.
                pull(across > 0 && browser.neighbour(newer: false) == nil ? across / 5 : across)
            }
            .onEnded { drag in
                let (across, rise) = (drag.translation.width, -drag.translation.height)
                // A short quick swipe counts as a long slow one, but not a
                // mere twitch.
                let far = abs(across) > 56
                    || (abs(across) > 24 && abs(drag.predictedEndTranslation.width) > swipe.way / 2)
                let tab = browser.neighbour(newer: across < 0)
                guard far, abs(across) > 2 * abs(rise), tab != nil || across < 0 else {
                    withAnimation(.smooth(duration: 0.3)) { pull(0) }
                    if rise > 40, rise > 2 * abs(across) { up?() }
                    return
                }
                // The next one takes the whole room, then is the address.
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                let from = browser.frontTab
                withAnimation(.smooth(duration: 0.25)) {
                    pull(across < 0 ? -swipe.way : swipe.way)
                } completion: {
                    pull(0)
                    // Meanwhile another device may have taken one of the
                    // two tabs: then the one in front stays.
                    guard browser.front == from?.id else { return }
                    if let tab {
                        if let tab = browser.tabs.first(where: { $0.id == tab.id }) { browser.show(tab) }
                    } else {
                        // In the space of the tab swiped from, not the one
                        // the sidebar shows: past a private tab, a private one.
                        browser.newTab(in: from.flatMap { from in browser.spaces.first { $0.id == from.space } })
                    }
                }
            }
    }

    /// Pull the address `far` aside, and the page with it.
    private func pull(_ far: CGFloat) {
        swipe.pull = far
        slide = far / swipe.way
    }
}

/// The bar while reading: the site's name, small. A tap brings the bar back.
private struct SiteLabel: View {
    let page: WebPage

    var body: some View {
        Button {
            page.reading = false
        } label: {
            Text(page.url.map(Address.site(of:)) ?? "")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(height: 30)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glass(in: Capsule())
    }
}

/// The way to the sidebar: the number of tabs open in the space in front,
/// in its colour. Held, it offers a new tab and closing the one in front,
/// or all of the space.
private struct TabsButton: View {
    @Environment(Browser.self) private var browser
    let action: () -> Void

    var body: some View {
        let count = browser.tabs(in: browser.space).count
        // The space's colour by name: the menu's own tint is the text's.
        let colour = browser.space.tint ?? Color.accentColor
        Menu {
            Button("New Tab", systemImage: "plus") { browser.newTab() }
            Button("New Private Tab", systemImage: "theatermasks") { browser.newTab(in: Browser.privateSpace) }
            Section {
                if let tab = browser.frontTab {
                    Button("Close Tab", systemImage: "xmark", role: .destructive) { browser.close(tab) }
                        .tint(.red)
                }
                if count > 1 {
                    Button("Close All \(count) Tabs", systemImage: "xmark.square", role: .destructive) {
                        browser.closeAll(in: browser.space)
                    }
                    .tint(.red)
                }
            }
        } label: {
            Text(count < 100 ? "\(count)" : "99+")
                .font(.system(size: count < 10 ? 13 : 10, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(colour)
                .frame(width: 22, height: 22)
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(colour, lineWidth: 2))
        } primaryAction: {
            action()
        }
        .menuIcons()
        .buttonStyle(BarButtonStyle())
        .glass(in: Circle())
        .accessibilityLabel("Tabs")
        .accessibilityValue("\(count)")
    }
}

// MARK: Wide screens

/// The bar above the page on a wide screen (iPad), beside the sidebar
/// column, which its first button shows and hides.
struct TopBar: View {
    @Environment(Browser.self) private var browser
    let page: WebPage?
    @Binding var sidebarShown: Bool
    /// How far a swipe along the address has gone towards the next tab; the
    /// page goes along (`RootView`).
    @Binding var slide: CGFloat

    @State private var text = ""
    @FocusState private var editing: Bool
    /// A copied link is there to offer while typing.
    @State private var copied = false
    @State private var library: Library?
    @State private var swipe = BarSwipe()

    var body: some View {
        HStack(spacing: 6) {
            RoundButton("Sidebar", systemImage: "sidebar.left") { sidebarShown.toggle() }
                .keyboardShortcut("s", modifiers: .command)
            if let page {
                HistoryButton(page: page, forward: false)
                HistoryButton(page: page, forward: true)
            }
            // The address is swiped through the tabs, as a phone's bar is.
            SwipedAddress(page: page, text: $text, editing: $editing, swipe: swipe)
                .modifier(Swiped(swipe: swipe, slide: $slide, on: page != nil && !editing))
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            if let page {
                PageMenu(page: page)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
        // While typing: what the text could mean, over the page below.
        .overlay(alignment: .top) {
            if editing {
                SuggestionList(text: text, maxHeight: 420, copied: copied) {
                    editing = false
                    text = ""
                }
                .frame(maxWidth: 560)
                .offset(y: 62)
            }
        }
        // The download that runs, over the page's top right.
        .overlay(alignment: .topTrailing) {
            if !editing {
                DownloadCard { library = .downloads }
                    .frame(maxWidth: 320)
                    .padding(.trailing, 10)
                    .offset(y: 62)
            }
        }
        .animation(.smooth(duration: 0.3), value: browser.downloads.recent)
        .zIndex(1)
        .background { HardwareKeys(page: page, editing: $editing, cancel: { editing = false }) { library = $0 } }
        .sheet(item: $library) { $0.view }
        // A page picked in the sidebar while typing ends the typing; New Tab
        // (no page in front) keeps it.
        .onChange(of: browser.front) { _, now in
            if now != nil { editing = false }
        }
        .onChange(of: browser.newTabs) { editing = true }
        .task(id: editing) { copied = editing ? await SuggestionList.linkCopied() : false }
    }
}

// MARK: Shared

/// The address of the page in front: its site while browsing, between the
/// site's menu and a button to reload it (or stop it loading), a text field
/// while typing. A tap starts typing, with the address selected so that
/// what is typed replaces it. Held, it offers to copy the address, and to go
/// to what was copied, if anything is.
struct AddressField: View {
    @Environment(Browser.self) private var browser
    let page: WebPage?
    @Binding var text: String
    var editing: FocusState<Bool>.Binding
    /// Stand-ins show in its place (a swipe along `PhoneBar`): nothing of
    /// it is seen, but it is there and goes on taking the touch.
    var standsBack = false
    /// Something is copied that could be pasted: text or a link.
    @State private var pasteable = false
    private var typing: Bool { editing.wrappedValue || page == nil }

    var body: some View {
        HStack(spacing: 8) {
            if typing {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
            }
            if let page, !typing {
                SiteMenu(page: page)
            }
            TextField("Search or enter address", text: $text)
                .focused(editing)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit {
                    browser.go(text)
                    text = ""
                }
                // While not typing, the field shows the site in its place.
                .opacity(typing ? 1 : 0)
                .overlay {
                    if let page, !typing {
                        Menu {
                            // Whatever it is: an address is gone to, other
                            // text searched for. The system asks before the
                            // app reads what another app copied.
                            if pasteable {
                                Button("Paste and Go", systemImage: "doc.on.clipboard") {
                                    if let copied = UIPasteboard.general.string { browser.go(copied) }
                                }
                            }
                            if let url = page.url {
                                Button("Copy Link", systemImage: "link") { Links.copy(url) }
                            }
                        } label: {
                            site(of: page)
                        } primaryAction: {
                            editing.wrappedValue = true
                        }
                        .menuIcons()
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit the address")
                        .accessibilityIdentifier("address")
                    }
                }
            if let page, !typing {
                // One place for both: stop while the page loads, else reload.
                // As large to touch as the site's menu at the other end: a
                // finger that misses it would start typing.
                Group {
                    if page.loading {
                        Button { page.view.stopLoading() } label: { edge("Stop", "xmark") }
                    } else {
                        Button { page.reload() } label: { edge("Reload", "arrow.clockwise") }
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("reload")
            } else if editing.wrappedValue, !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") {
                    text = ""
                    // The tap may take the keyboard from the field.
                    editing.wrappedValue = true
                }
                    .foregroundStyle(.secondary)
            }
        }
        .labelStyle(.iconOnly)
        .font(.callout)
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .clipShape(Capsule())
        .overlay(alignment: .bottom) {
            if let page, page.loading { progress(page.progress) }
        }
        // Not quite gone: a view that is takes no touches, and the swipe
        // that began on it would end there and then. The glass does not
        // fade with its view: it is taken away.
        .opacity(standsBack ? 0.01 : 1)
        .glass(in: Capsule(), shown: !standsBack)
        // What is copied changes here, or in another app while this one is
        // not in front. Asking whether there is something does not read it.
        .onAppear(perform: lookForCopy)
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in lookForCopy() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            lookForCopy()
        }
        .onChange(of: editing.wrappedValue) { _, now in
            guard now else { return }
            text = page?.url?.absoluteString ?? ""
            // Select it once the field took the keyboard.
            Task { @MainActor in
                UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
            }
        }
    }

    /// The icon of a button at the field's end, with room around it to touch.
    private func edge(_ title: LocalizedStringKey, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .frame(width: 28, height: 44)
            .contentShape(.rect)
    }

    private func lookForCopy() {
        // Text, which a web link also is. Not any address: a copied file
        // has one, and there is nowhere to go with it.
        pasteable = UIPasteboard.general.hasStrings
    }

    /// The site's name; a private tab and a page without https say so.
    private func site(of page: WebPage) -> some View {
        HStack(spacing: 4) {
            if browser.frontTab.map(browser.isPrivate) == true {
                Image(systemName: "theatermasks.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Private")
            }
            if page.url?.scheme == "http" {
                Image(systemName: "lock.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Not secure")
            }
            Text(page.url.map(Address.site(of:)) ?? "")
                .fontWeight(.medium)
                .lineLimit(1)
        }
        // Its stand-in shows the name meanwhile; the button stays.
        .opacity(standsBack ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
    }

    private func progress(_ share: Double) -> some View {
        GeometryReader { space in
            Capsule()
                .fill(.tint)
                .frame(width: max(8, space.size.width * share), height: 2.5)
        }
        .frame(height: 2.5)
        .padding(.horizontal, 20)
        .padding(.bottom, 1)
        .allowsHitTesting(false)
        .animation(.linear(duration: 0.2), value: share)
    }
}

/// What belongs to the site in front, at the start of its address: how
/// its pages are shown (text size, the desktop's pages, with or without
/// ads) and finding in the page.
private struct SiteMenu: View {
    @Environment(Browser.self) private var browser
    let page: WebPage

    /// Whether the site's ads are blocked; `nil`: blocking is off, or the
    /// page is no web page.
    private var blocked: Bool? {
        guard browser.blocker.enabled, let url = page.url, ["http", "https"].contains(url.scheme ?? "") else {
            return nil
        }
        return !browser.blocker.isAllowed(url)
    }

    var body: some View {
        Menu {
            // The page's text size, in a menu of its own, which stays open
            // while the size changes step by step.
            Menu {
                Button("Larger", systemImage: "textformat.size.larger") { page.zoom(by: 1) }
                    .disabled(page.zoom >= 3)
                    .menuActionDismissBehavior(.disabled)
                Button("Smaller", systemImage: "textformat.size.smaller") { page.zoom(by: -1) }
                    .disabled(page.zoom <= 0.5)
                    .menuActionDismissBehavior(.disabled)
                Button("Actual Size", systemImage: "arrow.counterclockwise") { page.zoomReset() }
                    .disabled(page.zoom == 1)
            } label: {
                Label("Text Size: \(Int((page.zoom * 100).rounded())) %", systemImage: "textformat.size")
            }
            // Buttons that say what they do, not toggles: one toggle sets
            // every row in by a column for its check mark.
            Section {
                Button(page.desktopSite ? "Mobile Site" : "Desktop Site",
                       systemImage: page.desktopSite ? "iphone" : "desktopcomputer") {
                    page.desktopSite.toggle()
                }
                if let blocked, let url = page.url {
                    // For the whole site, in every tab; the page loads again.
                    Button(blocked ? "Allow Ads Here" : "Block Ads Here",
                           systemImage: blocked ? "shield.slash" : "shield") {
                        browser.blocker.allow(Address.site(of: url), blocked)
                        page.reload()
                    }
                }
            }
            Button("Find on Page", systemImage: "doc.text.magnifyingglass") { page.findOnPage() }
        } label: {
            // Sliders, for settings: a shield or a lock here would read as
            // the state of the connection.
            Label("Site Settings", systemImage: "slider.horizontal.3")
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 44)
                .contentShape(.rect)
        }
        .menuIcons()
        .buttonStyle(.plain)
    }
}

/// What can be done with the tab in front: a new one beside it, sharing
/// its page, keeping the page in the chain, closing it. What belongs to
/// the site is in `SiteMenu`; with both in one menu, a phone would not show
/// it whole (some 500 points; a longer one scrolls and opens at its far end).
struct PageMenu: View {
    @Environment(Browser.self) private var browser
    let page: WebPage

    var body: some View {
        Menu {
            Section {
                Button("New Tab", systemImage: "plus") { browser.newTab() }
                Button("New Private Tab", systemImage: "theatermasks") { browser.newTab(in: Browser.privateSpace) }
                if let tab = browser.frontTab {
                    Button("Duplicate Tab", systemImage: "plus.square.on.square") { browser.duplicate(tab) }
                }
            }
            // A pinned page or favorite that went elsewhere: its own page again.
            if let tab = browser.frontTab, let home = browser.origin(of: tab, showing: page.url),
               let url = URL(string: home.url) {
                Section {
                    Button("Back to “\(home.title.isEmpty ? Address.site(of: url) : home.title)”",
                           systemImage: "arrow.uturn.backward") { browser.load(url) }
                }
            }
            if let url = page.url {
                Section {
                    ShareLink(item: Links.shared(url)) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button("Copy Link", systemImage: "link") { Links.copy(url) }
                }
            }
            if let tab = browser.frontTab, browser.sync.joined, !browser.isPrivate(tab) {
                Section {
                    if let url = page.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                       browser.sync.sidebar != nil, let space = browser.spaces.first(where: { $0.id == tab.space }) {
                        // In the tab's space (`Sync`). A page that is pinned
                        // or a favorite already can stop being one here.
                        if let pin = space.pinned.lazy.compactMap(\.item.page).first(where: { $0.url == url.absoluteString }) {
                            Button("Unpin from “\(space.title)”", systemImage: "pin.slash") {
                                browser.change { await $0.remove(pin.id) }
                            }
                        } else {
                            Button("Pin in “\(space.title)”", systemImage: "pin") {
                                browser.change { await $0.pin(url, title: page.title, in: space) }
                            }
                        }
                        if let favorite = space.favorites.first(where: { $0.url == url.absoluteString }) {
                            Button("Remove from Favorites", systemImage: "star.slash") {
                                browser.change { await $0.remove(favorite.id) }
                            }
                        } else {
                            Button("Add to Favorites", systemImage: "star") {
                                browser.change { await $0.addFavorite(url, title: page.title, in: space) }
                            }
                        }
                        // A bookmark is saved once per space; taken out again in the library or in Settings.
                        if !space.bookmarks.contains(where: { $0.item.page?.url == url.absoluteString }) {
                            Button("Add to Bookmarks", systemImage: "bookmark") {
                                browser.change { await $0.addBookmark(url, title: page.title, in: space) }
                            }
                        }
                    }
                    Button("Send to Desktop", systemImage: "laptopcomputer.and.arrow.down") {
                        browser.sendToDesktop(tab)
                    }
                }
            }
            if let tab = browser.frontTab {
                Section {
                    MoveMenu(tab: tab)
                    Button("Close Tab", systemImage: "xmark", role: .destructive) { browser.close(tab) }
                        .tint(.red)
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .menuIcons()
        .buttonStyle(BarButtonStyle())
        .glass(in: Circle())
    }
}

/// In a menu of a tab: move it to another space.
struct MoveMenu: View {
    @Environment(Browser.self) private var browser
    let tab: Tab

    var body: some View {
        Menu("Move to", systemImage: "arrow.right.square") {
            ForEach(browser.spaces.filter { $0.id != tab.space }, id: \.id) { space in
                Button {
                    browser.move(tab, to: space)
                } label: {
                    // Its icon as the sidebar draws it, where it is a symbol.
                    if let symbol = SpaceIcon.symbol(for: space.icon) {
                        Label(space.title, systemImage: symbol)
                    } else {
                        Text(space.title)
                    }
                }
            }
        }
    }
}

extension View {
    /// A menu's icons in the colour of its text. They would take the
    /// space's colour, and a light one (the private space's grey) hardly
    /// shows on the menu's glass over a light page.
    func menuIcons() -> some View { tint(.primary) }
}

/// Keys of a hardware keyboard that have no button of their own.
private struct HardwareKeys: View {
    @Environment(Browser.self) private var browser
    let page: WebPage?
    var editing: FocusState<Bool>.Binding
    /// Ends the typing (Escape).
    let cancel: () -> Void
    let show: (Library) -> Void

    var body: some View {
        Group {
            Button("Open Address") { editing.wrappedValue = true }
                .keyboardShortcut("l", modifiers: .command)
            Button("New Tab") { browser.newTab() }
                .keyboardShortcut("t", modifiers: .command)
            Button("New Private Tab") { browser.newTab(in: Browser.privateSpace) }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("History") { show(.history) }
                .keyboardShortcut("y", modifiers: .command)
            Button("Downloads") { show(.downloads) }
                .keyboardShortcut("l", modifiers: [.command, .option])
            if let tab = browser.frontTab {
                Button("Close Tab") { browser.close(tab) }
                    .keyboardShortcut("w", modifiers: .command)
            }
            // Through the space's tabs as the sidebar lists them, and
            // straight to one of the first eight; 9 is the last.
            Button("Next Tab") { step(1) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Tab") { step(-1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            ForEach(1..<10) { number in
                Button("Tab \(number)") {
                    let row = browser.tabs(in: browser.space)
                    if let tab = number == 9 ? row.last : row.dropFirst(number - 1).first { browser.show(tab) }
                }
                .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: .command)
            }
            if let page {
                Button("Reload") { page.reload() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Find on Page") { page.findOnPage() }
                    .keyboardShortcut("f", modifiers: .command)
                if editing.wrappedValue {
                    Button("Cancel", action: cancel)
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("Back") { page.view.goBack() }
                        .keyboardShortcut("[", modifiers: .command)
                    Button("Forward") { page.view.goForward() }
                        .keyboardShortcut("]", modifiers: .command)
                }
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    /// The tab `by` rows below the one in front (above: negative), around
    /// the ends; the first one with none in front.
    private func step(_ by: Int) {
        let row = browser.tabs(in: browser.space)
        guard !row.isEmpty else { return }
        let at = row.firstIndex { $0.id == browser.front }.map { ($0 + by + row.count) % row.count } ?? 0
        browser.show(row[at])
    }
}

/// Back, or forward, in the page's own history. Held, it lists the pages
/// that way, the nearest first, to go several steps at once.
private struct HistoryButton: View {
    let page: WebPage
    let forward: Bool

    var body: some View {
        // The list is WebKit's and tells nobody when it changes: the
        // address does.
        let _ = page.url
        let list = page.view.backForwardList
        let pages = forward ? list.forwardList : list.backList.reversed()
        Menu {
            ForEach(Array(pages.prefix(12).enumerated()), id: \.offset) { _, item in
                Button {
                    page.view.go(to: item)
                } label: {
                    Text(item.title.flatMap { $0.isEmpty ? nil : $0 } ?? Address.site(of: item.url))
                    Text(Address.site(of: item.url))
                }
            }
        } label: {
            Label(forward ? LocalizedStringKey("Forward") : "Back",
                  systemImage: forward ? "chevron.forward" : "chevron.backward")
                .labelStyle(.iconOnly)
        } primaryAction: {
            if forward { page.view.goForward() } else { page.view.goBack() }
        }
        .menuIcons()
        .buttonStyle(BarButtonStyle())
        .glass(in: Circle())
        .disabled(!(forward ? page.canGoForward : page.canGoBack))
    }
}

/// A round button of a bar: an icon on glass.
private struct RoundButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    init(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(BarButtonStyle())
            .glass(in: Circle())
    }
}

/// An icon button of a bar: 44 points square, dimmed while it does nothing.
private struct BarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(enabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Glass on iOS 26 and later, a material with a soft shadow before.
/// `interactive` glass answers a touch (buttons), the other does not (panels).
/// Not `shown`: the view without it, and the same view still.
private struct Glass<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    var shown = true

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(shown ? .regular.interactive(interactive) : .identity, in: shape)
        } else {
            content
                .background(.regularMaterial.opacity(shown ? 1 : 0), in: shape)
                .overlay(shape.stroke(.separator.opacity(shown ? 0.5 : 0), lineWidth: 0.5))
                .shadow(color: .black.opacity(shown ? 0.12 : 0), radius: 10, y: 3)
        }
    }
}

extension View {
    func glass(in shape: some Shape, interactive: Bool = true, shown: Bool = true) -> some View {
        modifier(Glass(shape: shape, interactive: interactive, shown: shown))
    }
}

extension UIColor {
    /// Whether text on this colour reads better light.
    var isDark: Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard resolvedColor(with: .current).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return false
        }
        return 0.299 * red + 0.587 * green + 0.114 * blue < 0.5
    }
}

