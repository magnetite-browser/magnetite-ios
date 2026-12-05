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
            Section("Icon") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                    ForEach(SpaceIcon.choices, id: \.self) { icon in
                        let chosen = SpaceIcon.symbol(for: space.icon) == SpaceIcon.symbol(for: icon)
                        Button {
                            browser.change { await $0.setIcon(icon, of: id) }
                        } label: {
                            Image(systemName: SpaceIcon.symbol(for: icon) ?? "star")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(chosen ? (space.tint ?? .accentColor) : .secondary)
                                .frame(width: 44, height: 44)
                                .background(chosen ? (space.tint ?? .accentColor).opacity(0.18) : .clear, in: .rect(cornerRadius: 12))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(icon.capitalized)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Color") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                    ForEach(Self.colors, id: \.name) { color in
                        let chosen = space.accent.map { Self.same($0, color.accent) } ?? false
                        Button {
                            browser.change { await $0.setColor(color.accent, of: id) }
                        } label: {
                            Circle()
                                .fill(Color(red: Double(color.accent.red), green: Double(color.accent.green), blue: Double(color.accent.blue)))
                                .frame(width: 30, height: 30)
                                .overlay { if chosen { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white) } }
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(color.name)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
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

    private static func same(_ a: Accent, _ b: Accent) -> Bool {
        abs(a.red - b.red) < 0.01 && abs(a.green - b.green) < 0.01 && abs(a.blue - b.blue) < 0.01
    }

    private static func rgb(_ red: Float, _ green: Float, _ blue: Float) -> Accent {
        Accent(red: red / 255, green: green / 255, blue: blue / 255)
    }

    /// The colours the desktop offers for a space: the one a new space
    /// gets, and the ten of `PROFILE_COLORS` in magnetite's core.
    private static let colors: [(name: String, accent: Accent)] = [
        (String(localized: "Violet"), Accent(red: 0.55, green: 0.5, blue: 1.0)),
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
