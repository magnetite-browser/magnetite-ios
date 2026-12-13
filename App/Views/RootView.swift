import SwiftUI

/// On a narrow screen (iPhone, an iPad window beside another app): the page
/// in front, from the status bar down, with the bar floating over its
/// bottom, and the sidebar as the start page and as a sheet. On a wide one
/// (iPad): the sidebar beside the page, as on the desktop, with the bar
/// above the page.
struct RootView: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @Environment(StatusBar.self) private var statusBar
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.scenePhase) private var scenePhase
    /// Narrow: the sidebar sheet is up. Wide: the sidebar column is shown.
    @State private var sheetShown = false
    @State private var columnShown = true
    /// Narrow: the downloads, from the card over the bar.
    @State private var downloadsShown = false
    /// Narrow: how far a swipe along the bar has gone towards the next tab
    /// (`PhoneBar`), and the width of the page.
    @State private var slide: CGFloat = 0
    @State private var pageWidth: CGFloat = 0

    var body: some View {
        Group {
            if width == .regular { wide } else { narrow }
        }
        .onChange(of: sync.sidebar) { browser.settle() }
        // A swipe cut short by the other layout leaves no page aside.
        .onChange(of: width) { slide = 0 }
        .onChange(of: overDarkPage, initial: true) { statusBar.overDarkPage = overDarkPage }
        // Before the app leaves the screen: the page as it was left.
        .onChange(of: scenePhase) { if scenePhase == .inactive { browser.snapshot() } }
        .tint(browser.space.tint)
    }

    /// Whether the status bar is over a dark page; `nil`: over the app's own
    /// background.
    private var overDarkPage: Bool? {
        guard width != .regular, browser.frontTab != nil else { return nil }
        return page?.topColor?.isDark
    }

    private var page: WebPage? { browser.frontTab.map(browser.page(for:)) }


    private var narrow: some View {
        // The tab beside the one in front, while a swipe along the bar
        // brings it in; past the newest tab the start page comes, for a new one.
        let beside = slide == 0 ? nil : browser.neighbour(newer: slide < 0)
        let start = browser.frontTab == nil || (slide < 0 && beside == nil)
        // From one page to the next, with a gap between them.
        let step = pageWidth + 16
        // A ZStack, not a Group: a Group would give each of its views a bar
        // of its own, and switching between page and start page would lose
        // what the bar holds (the keyboard, the text typed). And the pages
        // by their tabs: the one that slid in stays the same view once it
        // is the one in front.
        return ZStack {
            if start {
                SidebarView()
                    .offset(x: browser.frontTab == nil ? 0 : (slide + 1) * step)
            }
            ForEach([browser.frontTab, beside].compactMap { $0 }) { tab in
                let page = browser.page(for: tab)
                PageView(page: page)
                    .id(tab.id)
                    // Under the bar, which keeps the end of the page clear,
                    // and under the keyboard, which the page makes room for itself.
                    .ignoresSafeArea(edges: .bottom)
                    .onAppear { page.keepClear(bottom: PhoneBar.height) }
                    // What is above the page: its top colour.
                    .background((page.topColor.map(Color.init(uiColor:)) ?? Color(.systemBackground)).ignoresSafeArea())
                    .offset(x: (tab.id == browser.front ? slide : slide + (slide < 0 ? 1 : -1)) * step)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The download card sits above the bar, not in it: the bar
            // measures itself to rise onto the keyboard, which then simply
            // covers the card.
            VStack(spacing: 0) {
                DownloadCard { downloadsShown = true }
                    .padding(.horizontal, 14)
                PhoneBar(page: page, sidebarShown: $sheetShown, slide: $slide)
            }
            .animation(.smooth(duration: 0.3), value: browser.downloads.recent)
        }
        .sheet(isPresented: $downloadsShown) { DownloadsView() }
        // The bar moves for the keyboard by itself; a page makes room itself.
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .sheet(isPresented: $sheetShown) {
            SidebarView(dismissable: true)
                .presentationDragIndicator(.visible)
                // "+" brings the keyboard while the sheet goes: it is the
                // bar's, and the sheet makes no room for it. Squeezed to
                // nothing, its pages would turn back to the first space.
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onChange(of: browser.front) { sheetShown = false }
        // The sidebar comes up over the page: its card shows it as it is now.
        .onChange(of: sheetShown) { if sheetShown { browser.snapshot() } }
    }

    private var wide: some View {
        // As on a narrow screen: the tab beside the one in front comes in
        // with a swipe along the address, within the page's own column.
        let beside = slide == 0 ? nil : browser.neighbour(newer: slide < 0)
        let start = browser.frontTab == nil || (slide < 0 && beside == nil)
        let step = pageWidth + 16
        return HStack(spacing: 0) {
            if columnShown {
                SidebarView()
                    .frame(width: 320)
                    .transition(.move(edge: .leading))
                Divider().ignoresSafeArea()
            }
            VStack(spacing: 0) {
                TopBar(page: page, sidebarShown: $columnShown, slide: $slide)
                ZStack {
                    if start {
                        ContentUnavailableView("No Tab Open", systemImage: "square.on.square.dashed",
                                               description: Text("Pick a page from the sidebar, or type an address above."))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .offset(x: browser.frontTab == nil ? 0 : (slide + 1) * step)
                    }
                    ForEach([browser.frontTab, beside].compactMap { $0 }) { tab in
                        PageView(page: browser.page(for: tab))
                            .id(tab.id)
                            .offset(x: (tab.id == browser.front ? slide : slide + (slide < 0 ? 1 : -1)) * step)
                    }
                        }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
                .clipped()
            }
        }
        .animation(.default, value: columnShown)
    }
}

/// A page, and what is shown when it cannot be loaded. How far it loaded
/// shows in the address field.
private struct PageView: View {
    let page: WebPage

    var body: some View {
        WebView(page: page)
            .ignoresSafeArea(.container, edges: .horizontal)
            .overlay {
                if let failure = page.failure {
                    ContentUnavailableView {
                        Label("This page cannot be opened", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(failure)
                    } actions: {
                        Button("Try again") { page.reload() }
                            .buttonStyle(.borderedProminent)
                    }
                    .background(.background)
                }
            }
    }
}
