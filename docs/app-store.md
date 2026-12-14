# App Store listing

What Magnetite's page on the App Store says, and the answers given in App
Store Connect. Change it here first, then there.

## Listing (English)

- **Name:** Magnetite
- **Subtitle:** Your spaces, on your phone
- **Category:** Utilities, then Productivity
- **Price:** free, no in-app purchases
- **Countries:** all but France, which asks for a declaration of the app's
  encryption first
- **Pictures:** `scripts/screenshots.sh` takes them from the demo chain:
  six for the 6.9" iPhone, four for the 13" iPad, in the order of their
  names
- **Preview videos:** `scripts/preview.sh` records them, one for each of
  those two sizes
- **Keywords:** `browser,spaces,sidebar,tabs,ad blocker,tracker,privacy,private,sync,encrypted,open source,bookmarks`
- **Support URL:** https://magnetitebrowser.org
- **Marketing URL:** https://magnetitebrowser.org
- **Privacy policy URL:** https://magnetitebrowser.org/privacy/
- **Copyright:** StackForge UG (haftungsbeschränkt)

### Promotional text

A browser with spaces, blocked ads and trackers, and private tabs. It joins
the sync chain of Magnetite on your computer. No account, no telemetry, open
source.

### Description

Magnetite is an open-source browser with a sidebar instead of a tab strip:
spaces for the different parts of your day, favorites, and pinned tabs in
folders. This is Magnetite for iPhone and iPad.

THE PAGE FIRST
On an iPhone the page fills the screen, with one floating bar at the bottom.
It steps aside while you read and comes back with a tap. On an iPad the bar
sits above the page, beside the sidebar. Find on page, text size and the
desktop site are in the site's menu, at the start of the address.

SPACES, SWIPED THROUGH
The start page is your sidebar: each space with its favorites, pinned tabs
and the tabs open in it. Swipe from space to space, or pick one from the row
of icons. On an iPad the sidebar stays beside the page, as on the desktop.

ADS AND TRACKERS BLOCKED
Magnetite blocks ads and trackers with the same filter lists as on the
desktop, before they load. A site's menu turns blocking off for that site.
Links you copy or share, and links other apps open in Magnetite, lose their
tracking parameters. A signed link stays whole, and Settings turns this off.

HISTORY, BOOKMARKS, DOWNLOADS
The pages you visit are offered while you type, and kept on this device only,
for as long as you choose. The bookmarks of your spaces are a tap away, and
downloads land in the Files app.

SORTED BY HAND
Hold a favorite, a pinned tab or a folder and drag it where it belongs. Make
folders, sort your spaces and give each its icon and colour, in the sidebar
or in Settings.

TABS THAT TIDY THEMSELVES
In a sync chain, a tab you close goes to the chain's archive, and so does one
you have not looked at for a while, as on the desktop. Each of your devices
can bring it back. Private tabs leave nothing there, and neither does a
device that keeps its tabs to itself.

PRIVATE TABS
The private space leaves nothing behind: no history, and its cookies and
logins are gone when Magnetite quits. Its tabs are never shown on your other
devices.

YOUR SIDEBAR, WITH YOU
Join the sync chain of Magnetite on your computer and its spaces, favorites
and pinned tabs are here too, each space in its colour. Pin a page, add a
favorite or start a space here, and your other devices show it when they
sync. Your computer lists the tabs open here and can take one over; "Send
to Desktop" asks for that.

SYNC THAT ONLY YOU CAN READ
A sync chain is encrypted on your devices with a code of 24 words. The
server stores what it cannot read. Use Magnetite's server, or one you host
yourself. Sync is optional: without it, Magnetite is a plain, quiet browser.

NOTHING BEHIND YOUR BACK
No account. No telemetry. No advertising. Besides the pages you open and the
sync server you pick, the app contacts only the publishers of the filter
lists it blocks with.

OPEN SOURCE
The code is public under the EUPL-1.2: https://github.com/magnetite-browser

### What's new

0.3.2:

- A space's page made for a phone: the favorites in one row on top, pinned
  pages as tiles, a folder as a tile that opens in a sheet, and the tabs open
  here as cards with a picture of their page.
- Hold a favorite, a pinned tab, a folder or a tab's card and drag it where
  it belongs. Make and delete folders, sort your spaces, and give a space its
  icon and colour.
- Two sheets in the bar: "…" for the tab (share, pin, favorite, bookmark,
  copy, send to your computer, move to another space, duplicate), the address
  for the site (text size, kept for the site; blocking; the desktop site;
  find on page). Swipe along the bar to the next tab.
- The archive: in a sync chain, a tab you close goes to its archive, where
  each of your devices can bring it back, and so does a tab you have not
  looked at for 12 hours, or the time you set. Private tabs leave nothing
  there.
- Settings in sections, with a search: a page for each space, your favorites
  to sort, add and remove, your bookmarks to add and remove, and website data
  site by site.
- Links you copy or share, and links other apps open in Magnetite, lose their
  tracking parameters. A signed link stays whole, and Settings turns this
  off.

## Answers in App Store Connect

- **Age rating:** "Unrestricted Web Access": yes; everything else: none.
- **App privacy:** "Data Not Collected". The app sends nothing to us but a
  sync chain, and that only encrypted with a key that never leaves the
  user's devices; the server keeps no access logs. Pages the user opens go
  to their sites, not to us.
- **Sign-in:** none needed.
- **Notes for review:** the app is a browser built on WebKit and works
  without an account. Sync is optional; a chain is made by Magnetite on a
  computer, so the notes in App Store Connect carry the 24 words of a demo
  chain on Magnetite's server (not written here: anyone could change that
  chain), to join from the start page or Settings → Join a Sync Chain.
