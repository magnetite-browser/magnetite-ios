import SwiftUI

/// Settings → Spaces → a space: its name, its icon and colour, and deleting
/// it. Each change is made as it is chosen and written into the chain
/// (`Sync`); the name when the keyboard is done with it, or the page goes.
struct SpaceSettings: View {
    @Environment(Browser.self) private var browser
    @Environment(Sync.self) private var sync
    @Environment(\.dismiss) private var dismiss
    /// The space's id: the space itself changes while this shows.
    let id: String

    @State private var name = ""
    @State private var deleting = false

    private var spaces: [Space] { sync.sidebar?.spaces ?? [] }
    private var space: Space? { spaces.first { $0.id == id } }

    var body: some View {
        Group {
            if let space {
                form(space)
            } else {
                ContentUnavailableView("This Space Is Gone", systemImage: "square.dashed",
                                       description: Text("It was deleted on another device."))
            }
        }
        .navigationTitle(space?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = space?.title ?? "" }
        .onDisappear(perform: rename)
    }

    private func form(_ space: Space) -> some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    SpaceIcon(space: space, size: 24)
                    TextField("Name", text: $name)
                        .submitLabel(.done)
                        .onSubmit(rename)
                }
            } footer: {
                Text("Your other devices show a change when they sync.")
            }
            Section {
                NavigationLink(value: SettingsPlace.pinned(id)) {
                    LabeledContent {
                        Text("\(space.pinned.count(where: { $0.item.page != nil }))")
                    } label: {
                        Label("Pinned Tabs", systemImage: "pin")
                    }
                }
            } footer: {
                Text("The space's pinned tabs and their folders, to sort.")
            }
            Section("Icon") {
                SpaceIconGrid(chosen: space.icon, tint: space.tint ?? .accentColor) { icon in
                    browser.change { await $0.setIcon(icon, of: id) }
                }
            }
            Section("Color") {
                SpaceColorGrid(chosen: space.accent) { accent in
                    browser.change { await $0.setColor(accent, of: id) }
                }
            }
            if spaces.count > 1 {
                Section {
                    Button("Delete Space…", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete “\(space.title)”?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete Space", role: .destructive) {
                                browser.delete(space)
                                dismiss()
                            }
                        } message: {
                            Text("Its pinned and open tabs go to the archive. Its bookmarks are deleted. This is so on all your devices.")
                        }
                }
            }
        }
    }

    /// The name typed, if it is one and another than the space has.
    private func rename() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard let space, !title.isEmpty, title != space.title else { return }
        browser.change { await $0.rename(id, to: title) }
    }
}

/// The icons a space can have, to pick one: the desktop's (`SpaceIcon`).
struct SpaceIconGrid: View {
    let chosen: String?
    let tint: Color
    let pick: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(SpaceIcon.choices, id: \.self) { icon in
                let on = SpaceIcon.symbol(for: chosen) == SpaceIcon.symbol(for: icon)
                Button {
                    pick(icon)
                } label: {
                    Image(systemName: SpaceIcon.symbol(for: icon) ?? "star")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(on ? tint : .secondary)
                        .frame(width: 44, height: 44)
                        .background(on ? tint.opacity(0.18) : .clear, in: .rect(cornerRadius: 12))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.capitalized)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// The colours a space can have, to pick one: those the desktop offers.
struct SpaceColorGrid: View {
    let chosen: Accent?
    let pick: (Accent) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
            ForEach(Self.colors, id: \.name) { color in
                let on = chosen.map { Self.same($0, color.accent) } ?? false
                Button {
                    pick(color.accent)
                } label: {
                    Circle()
                        .fill(Self.color(color.accent))
                        .frame(width: 30, height: 30)
                        .overlay { if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white) } }
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    static func color(_ accent: Accent) -> Color {
        Color(red: Double(accent.red), green: Double(accent.green), blue: Double(accent.blue))
    }

    private static func same(_ a: Accent, _ b: Accent) -> Bool {
        abs(a.red - b.red) < 0.01 && abs(a.green - b.green) < 0.01 && abs(a.blue - b.blue) < 0.01
    }

    private static func rgb(_ red: Float, _ green: Float, _ blue: Float) -> Accent {
        Accent(red: red / 255, green: green / 255, blue: blue / 255)
    }

    /// The colour a new space gets on the desktop.
    static let violet = Accent(red: 0.55, green: 0.5, blue: 1.0)

    /// The colours the desktop offers for a space: the one a new space
    /// gets, and the ten of `PROFILE_COLORS` in magnetite's core.
    static let colors: [(name: String, accent: Accent)] = [
        (String(localized: "Violet"), violet),
        (String(localized: "Blue"), rgb(77, 148, 255)),
        (String(localized: "Orange"), rgb(245, 150, 70)),
        (String(localized: "Green"), rgb(95, 196, 120)),
        (String(localized: "Pink"), rgb(235, 110, 170)),
        (String(localized: "Yellow"), rgb(235, 195, 70)),
        (String(localized: "Purple"), rgb(170, 120, 240)),
        (String(localized: "Teal"), rgb(45, 190, 170)),
        (String(localized: "Red"), rgb(240, 95, 95)),
        (String(localized: "Lime"), rgb(170, 205, 80)),
        (String(localized: "Gray"), rgb(150, 150, 165)),
    ]
}

/// A new space, asked for in a sheet: its name, and the icon and colour it
/// starts with (the desktop's star and violet, unless others are picked).
struct NewSpaceSheet: View {
    /// The new space comes to the front (asked for from the sidebar).
    var shows = false
    @Environment(Browser.self) private var browser
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = "star"
    @State private var accent = SpaceColorGrid.violet
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: SpaceIcon.symbol(for: icon) ?? "star")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(SpaceColorGrid.color(accent))
                            .frame(width: 24)
                        TextField("Name", text: $name)
                            .focused($typing)
                            .submitLabel(.done)
                            .onSubmit { typing = false }
                    }
                } footer: {
                    Text("It stands after the others. Your other devices show it when they sync.")
                }
                Section("Icon") {
                    SpaceIconGrid(chosen: icon, tint: SpaceColorGrid.color(accent)) { icon = $0 }
                }
                Section("Color") {
                    SpaceColorGrid(chosen: accent) { accent = $0 }
                }
            }
            .navigationTitle("New Space")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { typing = true }
        }
    }

    private func add() {
        let title = name.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        let (icon, accent, shows, browser) = (icon, accent, shows, browser)
        browser.change { sync in
            await sync.newSpace(named: title, icon: icon, accent: accent)
            // The chain's last one (the phone's private space comes after it).
            if shows, let new = sync.sidebar?.spaces.last { browser.show(space: new) }
        }
        dismiss()
    }
}
