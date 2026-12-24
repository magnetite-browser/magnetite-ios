import Observation
import UIKit
import WebKit

/// One tab's page: the web view and what the bars show of it.
@MainActor @Observable
final class WebPage: NSObject {
    let view: WKWebView
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var progress = 0.0
    private(set) var loading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    /// Why the page could not be loaded, while that is what is shown.
    private(set) var failure: String?
    /// The colour at the page's top edge: its `theme-color`, else its
    /// background. Fills what is above the page (the status bar).
    private(set) var topColor: UIColor?
    /// The reader scrolled down into the page: the narrow bar makes room.
    /// Scrolling up, reaching an end of the page or a tap brings it back.
    var reading = false
    /// Asks sites for their desktop pages. Kept for this tab until it closes.
    var desktopSite = false {
        didSet { if desktopSite != oldValue { view.reload() } }
    }

    /// Called when the address or title changed.
    @ObservationIgnored var changed: ((URL?, String) -> Void)?
    /// Called when the page went to an address: a page loaded, or the page
    /// changed its address itself. With the title it has then, if any.
    @ObservationIgnored var visited: ((URL, String) -> Void)?
    /// Called when the page named itself.
    @ObservationIgnored var named: ((URL, String) -> Void)?
    /// Called when the page, or the reader, wants `url` in a new tab; `true`:
    /// behind the one in front.
    @ObservationIgnored var opensTab: ((URL, Bool) -> Void)?
    /// How a link can go to the desktop; `nil`: it cannot (no chain).
    @ObservationIgnored var sendsToDesktop: ((URL) -> (() -> Void)?)?
    /// Called when the tab was opened only for a download, which it handed
    /// on: the empty tab goes.
    @ObservationIgnored var closes: (() -> Void)?
    /// Called when a page has loaded.
    @ObservationIgnored var loaded: (() -> Void)?
    /// What the page downloads is listed for the next start too; not for a
    /// private space's page.
    @ObservationIgnored var leavesTrace = true
    @ObservationIgnored private var watching: [NSKeyValueObservation] = []
    /// Gives the page its content rules (`use`).
    @ObservationIgnored private weak var blocker: ContentBlocker?
    /// Takes the files the page downloads.
    @ObservationIgnored private weak var downloads: Downloads?
    /// The content rules in use.
    @ObservationIgnored private var rules: WKContentRuleList?

    init(url: URL, store: WKWebsiteDataStore, blocker: ContentBlocker, downloads: Downloads) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = store
        config.allowsInlineMediaPlayback = true
        // Without Safari's tail, sites take the app for a page inside
        // another app and hold features back.
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        config.applicationNameForUserAgent = "Version/\(major).0 Mobile/15E148 Safari/604.1"
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.allowsBackForwardNavigationGestures = true
        view.isFindInteractionEnabled = true
        view.navigationDelegate = self
        view.uiDelegate = self
        #if DEBUG
        view.isInspectable = true
        #endif
        let pull = UIRefreshControl()
        pull.addTarget(self, action: #selector(pulled(_:)), for: .valueChanged)
        view.scrollView.refreshControl = pull
        watch()
        self.url = url
        self.blocker = blocker
        self.downloads = downloads
        // Not before the rules kept from the last start are there: a page
        // restored at start is blocked from its first request.
        blocker.whenReady { [weak self] in
            guard let self else { return }
            blocker.serve(self)
            use(blocker.rules(for: url))
            view.load(URLRequest(url: url))
        }
    }

    /// Block with `rules` from now on; `nil`: block nothing.
    func use(_ rules: WKContentRuleList?) {
        guard rules !== self.rules else { return }
        let controller = view.configuration.userContentController
        controller.removeAllContentRuleLists()
        if let rules { controller.add(rules) }
        self.rules = rules
    }

    func reload() {
        failure = nil
        if view.url == nil, let url {
            view.load(URLRequest(url: url))
        } else {
            view.reload()
        }
    }

    /// The text size of the page, as a share of the site's own. It is the
    /// site's: kept for its pages (`SiteZoom`), in every tab.
    private(set) var zoom: CGFloat = 1

    /// Make the page's text larger (`steps` > 0) or smaller, by tenths.
    func zoom(by steps: Int) {
        zoom(to: min(max((zoom * 10).rounded() / 10 + CGFloat(steps) / 10, 0.5), 3))
    }

    func zoomReset() { zoom(to: 1) }

    private func zoom(to size: CGFloat) {
        zoom = size
        view.pageZoom = size
        // A private page's size is its own: nothing of it is kept.
        if leavesTrace { SiteZoom.keep(size, for: view.url) }
    }

    /// The page went to `url`: its site's size, unless this is a private
    /// page, which keeps the size it was given until it leaves the site.
    private func sized(for url: URL?) {
        let size = leavesTrace || url?.host != sizedHost ? SiteZoom.of(url) : zoom
        sizedHost = url?.host
        guard size != zoom || view.pageZoom != size else { return }
        zoom = size
        view.pageZoom = size
    }

    @ObservationIgnored private var sizedHost: String?

    func findOnPage() {
        view.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    @ObservationIgnored private var findWatch: Task<Void, Never>?

    /// Find on Page's bar is up: `ended` runs once it is gone. Closing the
    /// bar sends no last keyboard notification, so without this the app
    /// goes on making room for a bar that is not there.
    func watchFind(ended: @escaping @MainActor () -> Void) {
        guard findWatch == nil, view.findInteraction?.isFindNavigatorVisible == true else { return }
        findWatch = Task { [weak self] in
            while let self, self.view.findInteraction?.isFindNavigatorVisible == true {
                try? await Task.sleep(for: .milliseconds(300))
            }
            self?.findWatch = nil
            ended()
        }
    }

    /// Room for the bar floating over the page's bottom edge: the end of the
    /// page can be scrolled above it, and fixed parts of the page sit above it.
    func keepClear(bottom: CGFloat) {
        guard view.scrollView.contentInset.bottom != bottom else { return }
        view.scrollView.contentInset.bottom = bottom
        view.scrollView.verticalScrollIndicatorInsets.bottom = bottom
    }

    /// WebKit pauses a video, but not other sound, as the app leaves the
    /// screen. So the videos that can be heard are noted before …
    func notePlaying() {
        script("playing = [...document.querySelectorAll('video')].filter(v => !v.paused && !v.muted)")
    }

    /// … and play on after: at once, or when the pause comes a moment later.
    /// Only that one: a pause from the lock screen stays one.
    func playOn() {
        script("""
            for (const video of playing) {
                const play = () => { if (!video.ended) video.play().catch(() => {}) };
                if (video.paused) { play(); continue }
                video.addEventListener("pause", play, { once: true });
                setTimeout(() => video.removeEventListener("pause", play), 1000);
            }
            playing = []
            """)
    }

    /// Run `code` beside the page's own scripts, which do not see it.
    private func script(_ code: String) {
        view.evaluateJavaScript("var playing = globalThis.playing ?? []; \(code); null", in: nil, in: .defaultClient)
    }

    @objc private func pulled(_ control: UIRefreshControl) {
        reload()
        control.endRefreshing()
    }

    /// Mirror the web view's state; WebKit reports changes on the main thread.
    private func watch() {
        func on<Value>(_ path: KeyPath<WKWebView, Value>, _ set: @escaping (WebPage, WKWebView) -> Void) {
            watching.append(view.observe(path) { [weak self] view, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    set(self, view)
                }
            })
        }
        on(\.url) { page, view in
            if let url = view.url {
                page.url = url
                // Outside a load: the page changed its address itself. A load
                // counts once it commits.
                if !view.isLoading { page.visited?(url, page.title) }
            }
            page.changed?(page.url, page.title)
        }
        on(\.title) { page, view in
            page.title = view.title ?? ""
            if let url = page.url { page.named?(url, page.title) }
            page.changed?(page.url, page.title)
        }
        on(\.estimatedProgress) { $0.progress = $1.estimatedProgress }
        on(\.isLoading) { $0.loading = $1.isLoading }
        on(\.canGoBack) { $0.canGoBack = $1.canGoBack }
        on(\.canGoForward) { $0.canGoForward = $1.canGoForward }
        on(\.themeColor) { $0.topColor = $1.themeColor ?? $1.underPageBackgroundColor }
        on(\.underPageBackgroundColor) { $0.topColor = $1.themeColor ?? $1.underPageBackgroundColor }
        watching.append(view.scrollView.observe(\.contentOffset, options: [.old, .new]) { [weak self] scroll, change in
            MainActor.assumeIsolated {
                guard let self, let old = change.oldValue, let new = change.newValue else { return }
                self.scrolled(scroll, by: new.y - old.y)
            }
        })
    }

    /// How far the reader scrolled in one direction, so far.
    @ObservationIgnored private var travel: CGFloat = 0

    /// Only the reader's own scrolling counts, not a page that scrolls itself.
    /// Movement adds up while it keeps its direction, so a slow scroll
    /// counts as much as a quick one.
    private func scrolled(_ scroll: UIScrollView, by delta: CGFloat) {
        guard scroll.isTracking || scroll.isDecelerating, delta != 0 else { return }
        let top = scroll.contentOffset.y + scroll.adjustedContentInset.top
        let bottom = scroll.contentSize.height + scroll.adjustedContentInset.bottom
            - scroll.contentOffset.y - scroll.bounds.height
        if top < 24 || bottom < 2 {
            travel = 0
            if reading { reading = false }
            return
        }
        travel = (travel.sign == delta.sign ? travel : 0) + delta
        if travel > 4, !reading {
            reading = true
            travel = 0
        } else if travel < -8, reading {
            reading = false
            travel = 0
        }
    }
}

extension WebPage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = desktopSite ? .desktop : .mobile
        // A link with `download`.
        if action.shouldPerformDownload { return (.download, preferences) }
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return (.allow, preferences) }
        // The rules of the site the page goes to (none where it is allowed),
        // for a page that loads in this view: not a link to a new window
        // (no target frame), which opens as a tab of its own.
        if ["http", "https"].contains(scheme), action.targetFrame?.isMainFrame == true {
            use(blocker?.rules(for: url))
        }
        if ["http", "https", "about", "blob", "data"].contains(scheme) { return (.allow, preferences) }
        // Mail, phone, app links: the system's business, and only when the
        // page itself goes there, not one of its frames.
        if action.targetFrame?.isMainFrame ?? true {
            await UIApplication.shared.open(url)
        }
        return (.cancel, preferences)
    }

    /// What the web view cannot show, or what the site sends as an
    /// attachment, is downloaded.
    func webView(_ webView: WKWebView,
                 decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let attachment = disposition?.lowercased().hasPrefix("attachment") ?? false
        return response.isForMainFrame && (attachment || !response.canShowMIMEType) ? .download : .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        handOn(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        handOn(download)
    }

    private func handOn(_ download: WKDownload) {
        downloads?.adopt(download, from: view, listed: leavesTrace)
        // No new page: the one in view keeps its rules.
        use(blocker?.rules(for: view.url))
        // A tab that never showed a page was opened for the download.
        if view.backForwardList.currentItem == nil { closes?() }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        failure = nil
        // A new page starts with the whole bar.
        reading = false
        sized(for: webView.url)
        // The title is still the last page's; the new one names itself later.
        if let url = webView.url { visited?(url, "") }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Favicons.shared.pageLoaded(in: webView)
        loaded?()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // The page in view stays: so do its rules.
        use(blocker?.rules(for: webView.url))
        let error = error as NSError
        // Stopped by the user, or handed to another app.
        let harmless = (error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled)
            || (error.domain == "WebKitErrorDomain" && error.code == 102)
        if !harmless { failure = error.localizedDescription }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failure = "This page stopped working."
    }
}

extension WebPage: WKUIDelegate {
    /// A link that asks for a new window opens as a new tab.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            opensTab?(url, false)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        await withCheckedContinuation { done in
            let alert = dialog(message, from: frame)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume() })
            show(alert) { done.resume() }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { done in
            let alert = dialog(message, from: frame)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in done.resume(returning: true) })
            show(alert) { done.resume(returning: false) }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        await withCheckedContinuation { done in
            let alert = dialog(prompt, from: frame)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                done.resume(returning: alert?.textFields?.first?.text ?? "")
            })
            show(alert) { done.resume(returning: nil) }
        }
    }

    /// Holding a link: open it in a new tab, behind, or on the desktop; copy
    /// or share it without its tracking parameters (`Links`), in place of
    /// WebKit's own items for that; then the rest of what WebKit offers,
    /// without its reading list, which is Safari's.
    func webView(_ webView: WKWebView, contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
                 completionHandler: @escaping (UIContextMenuConfiguration?) -> Void) {
        guard let url = elementInfo.linkURL, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            // An image, a mail address: what WebKit offers for it.
            return completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) {
                UIMenu(children: $0)
            })
        }
        let send = sendsToDesktop?(url) ?? nil
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] offered in
            var ours = [
                UIAction(title: String(localized: "Open in New Tab"), image: UIImage(systemName: "plus.square.on.square")) { _ in
                    self?.opensTab?(url, false)
                },
                UIAction(title: String(localized: "Open in Background"), image: UIImage(systemName: "square.on.square")) { _ in
                    self?.opensTab?(url, true)
                },
            ]
            if let send {
                ours.append(UIAction(title: String(localized: "Send to Desktop"),
                                     image: UIImage(systemName: "laptopcomputer.and.arrow.down")) { _ in send() })
            }
            let passing = [
                UIAction(title: String(localized: "Copy Link"), image: UIImage(systemName: "link")) { _ in
                    Links.copy(url)
                },
                UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { _ in
                    self?.share(Links.shared(url))
                },
            ]
            let theirs = offered.filter { item in
                let id = (item as? UIAction)?.identifier.rawValue ?? ""
                return !["ReadingList", "Copy", "Share"].contains { id.contains($0) }
            }
            return UIMenu(children: [UIMenu(options: .displayInline, children: ours),
                                     UIMenu(options: .displayInline, children: passing)] + theirs)
        })
    }

    /// A tap on the link's preview opens it here.
    func webView(_ webView: WKWebView, contextMenuForElement elementInfo: WKContextMenuElementInfo,
                 willCommitWithAnimator animator: UIContextMenuInteractionCommitAnimating) {
        guard let url = elementInfo.linkURL else { return }
        animator.addCompletion { webView.load(URLRequest(url: url)) }
    }

    /// The dialog says which site speaks, so a page cannot pass for the app.
    private func dialog(_ message: String, from frame: WKFrameInfo) -> UIAlertController {
        UIAlertController(title: frame.securityOrigin.host, message: message, preferredStyle: .alert)
    }

    /// Show `alert` over whatever is on screen; `otherwise` runs when
    /// nothing can show it, so the page always gets its answer.
    private func show(_ alert: UIAlertController, otherwise: () -> Void) {
        guard let top else { return otherwise() }
        top.present(alert, animated: true)
    }

    /// The system's share sheet for `url`, over whatever is on screen.
    private func share(_ url: URL) {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // On an iPad it points at the page.
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        top?.present(sheet, animated: true)
    }

    /// The view controller on top of the page's window.
    private var top: UIViewController? {
        var top = view.window?.rootViewController
        while let over = top?.presentedViewController { top = over }
        return top
    }
}
