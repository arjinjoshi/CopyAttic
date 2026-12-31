import CopyAtticCore
import SwiftUI

struct HistoryView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            SearchBar(model: model)
            FilterBar(model: model)
            AccessBanner(model: model)
            ScreenshotBanner(model: model)
            Divider()
            if model.items.isEmpty {
                EmptyHistory(model: model)
            } else if model.isCompact {
                ItemList(model: model)
            } else {
                HStack(spacing: 0) {
                    ItemList(model: model).frame(width: 348)
                    Divider()
                    PreviewPane(model: model)
                }
            }
            Divider()
            Footer(model: model)
        }
        .background(Theme.wash)
        // Sits over the list, so it never covers the Copy button next to it.
        .overlay(alignment: .bottomLeading) { ToastView(model: model).frame(maxWidth: model.isCompact ? .infinity : 348) }
        .tint(Theme.accent)
    }
}

private struct SearchBar: View {
    @Bindable var model: AppModel
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.quiet)
            TextField("", text: $model.query, prompt: Text(model.isCompact ? "Search" : "Search everything you\u{2019}ve copied").foregroundStyle(Theme.faint))
                .accessibilityLabel("Search")
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($isFocused)
            if model.isPaused {
                Button { model.resume() } label: { Label(model.isCompact ? "Resume" : "Paused. Resume", systemImage: "play.fill") }
                    .buttonStyle(LampButtonStyle(height: 22))
            }
            MoreMenu(model: model)
        }
        .padding(.horizontal, 18)
        .frame(height: 54)
        .onAppear { isFocused = true }
        .onChange(of: model.openCount) { isFocused = true }
    }
}

private struct MoreMenu: View {
    let model: AppModel

    var body: some View {
        Menu {
            Button("Settings\u{2026}") { model.openSettings() }
            if model.isPaused {
                Button("Resume Saving Copies") { model.resume() }
            } else {
                Menu("Pause Saving Copies") {
                    Button("For 15 Minutes") { model.pause(for: 15 * 60) }
                    Button("For 1 Hour") { model.pause(for: 60 * 60) }
                    Button("Until I Resume") { model.pause(for: nil) }
                }
            }
            Divider()
            Button("Clear Screenshots\u{2026}", role: .destructive) { model.confirmClearScreenshots() }
                .disabled(model.stats.screenshotCount == 0)
            Button("Delete Everything\u{2026}", role: .destructive) { model.confirmDeleteAll() }
                .disabled(model.stats.itemCount == 0)
            Divider()
            Button("Quit CopyAttic") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 16))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .foregroundStyle(Theme.quiet)
        .accessibilityLabel("More")
    }
}

private struct FilterBar: View {
    @Bindable var model: AppModel
    @Namespace private var highlight

    var body: some View {
        HStack(spacing: model.isCompact ? 4 : 6) {
            ForEach(ClipFilter.allCases, id: \.self) { filter in
                let isOn = model.filter == filter
                Button { Motion.run(Motion.quick) { model.filter = filter } } label: {
                    Text(filter.label)
                        .font(.system(size: 12, weight: isOn ? .semibold : .regular))
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, model.isCompact ? 8 : 11).padding(.vertical, 4)
                        .foregroundStyle(isOn ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(Theme.quiet))
                        .background {
                            Capsule().fill(Color.primary.opacity(0.09))
                            // One highlight that slides from filter to filter.
                            if isOn { Capsule().fill(Theme.lamp).matchedGeometryEffect(id: "highlight", in: highlight) }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.bottom, 11)
    }
}

extension ClipFilter {
    var label: String {
        switch self {
        case .all: "All"
        case .screenshot: "Screenshots"
        case .text: "Text"
        case .link: "Links"
        case .image: "Images"
        case .file: "Files"
        case .pinned: "Pinned"
        }
    }
}

private struct AccessBanner: View {
    let model: AppModel

    var body: some View {
        if model.access == .denied || model.access == .asksEveryTime {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                Text(model.access == .denied
                    ? "macOS is blocking CopyAttic from the clipboard, so new copies aren\u{2019}t saved."
                    : "macOS asks you about every copy. Set CopyAttic to Allow under Paste from Other Apps to stop that.")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Button { SystemSettings.openClipboard() } label: {
                    Text("Open System Settings").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 22).background(Theme.ink, in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .foregroundStyle(Theme.ink)
            .background(Theme.lamp)
        }
    }
}

/// Shown above earlier screenshots when new ones can't be picked up.
private struct ScreenshotBanner: View {
    let model: AppModel

    var body: some View {
        if model.filter == .screenshot, !model.items.isEmpty, case .needsFolder(let folder) = model.screenshots {
            HStack(spacing: 10) {
                Image(systemName: "camera.viewfinder")
                Text("New screenshots aren\u{2019}t kept until CopyAttic may look in \u{201C}\(folder)\u{201D}.").font(.system(size: 12, weight: .medium))
                Spacer()
                Button { model.chooseScreenshotFolder(thenShow: true) } label: {
                    Text("Allow\u{2026}").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 22).background(Theme.ink, in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .foregroundStyle(Theme.ink)
            .background(Theme.lamp)
        }
    }
}

private struct ItemList: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.sections) { section in
                        Section {
                            ForEach(section.items) { item in
                                ItemRow(model: model, item: item, isSelected: model.selection == item.id,
                                        pick: model.picks.position(of: item.id), number: number(of: item))
                                    .id(item.id)
                                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                            removal: .scale(scale: 0.94).combined(with: .opacity)))
                                    .onAppear { if item.id == model.items.last?.id { model.loadMore() } }
                            }
                        } header: {
                            Text(section.id)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.quiet)
                                .padding(.horizontal, 10).padding(.top, 11).padding(.bottom, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 8)
            }
            .onChange(of: model.selection) { _, id in
                if HoverGuard.isKeyboard, let id { proxy.scrollTo(id) }
            }
            .onChange(of: model.openCount) { if let first = model.items.first { proxy.scrollTo(first.id, anchor: .bottom) } }
        }
    }

    /// The first nine items can be copied with ⌘1 to ⌘9.
    private func number(of item: ClipItem) -> Int? {
        model.items.prefix(9).firstIndex { $0.id == item.id }.map { $0 + 1 }
    }
}

/// Scrolling by keyboard slides rows under a still mouse. That must not count as pointing at them.
@MainActor
enum HoverGuard {
    static var isKeyboard = true
    private static var restingPlace = NSPoint.zero

    static func usedKeyboard() {
        isKeyboard = true
        restingPlace = NSEvent.mouseLocation
    }

    #if DEMO
    /// While a scene plays, the pointer of whoever is using the Mac must not change it.
    static var isOff = false
    #endif

    static func isRealHover() -> Bool {
        #if DEMO
        if isOff { return false }
        #endif
        if isKeyboard, NSEvent.mouseLocation == restingPlace { return false }
        isKeyboard = false
        return true
    }
}

private struct ItemRow: View {
    let model: AppModel
    let item: ClipItem
    let isSelected: Bool
    let pick: Int?
    let number: Int?

    var body: some View {
        HStack(spacing: 11) {
            Leading(item: item, isWide: model.filter == .screenshot)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                Text(detail).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 4)
            if item.isPinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Theme.accent)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
            trailing
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(isSelected ? Theme.lamp.opacity(model.copiedID == item.id ? 0.55 : 0.28) : .clear, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onContinuousHover { phase in
            if case .active = phase, model.selection != item.id, HoverGuard.isRealHover() { model.selection = item.id }
        }
        .onTapGesture {
            if NSEvent.modifierFlags.contains(.command) || NSEvent.modifierFlags.contains(.shift) || !model.picks.isEmpty {
                Motion.run(Motion.quick) { model.picks.toggle(item.id) }
            } else {
                model.use(item.id, plainText: NSEvent.modifierFlags.contains(.option))
            }
        }
        .contextMenu {
            Button("Copy") { model.use(item.id) }
            Button(item.kind == .image ? "Copy Words in Image" : "Copy as Plain Text") { model.use(item.id, plainText: true) }
            Button(pick == nil ? "Pick for Pasting" : "Unpick") { model.picks.toggle(item.id) }
            Divider()
            Button(item.isPinned ? "Unpin" : "Pin") { model.togglePin(item.id) }
            Button("Delete", role: .destructive) { model.delete(item.id) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(title), \(detail)\(item.isPinned ? ", pinned" : "")")
        .accessibilityHint("Copies this item")
        .accessibilityAction { model.use(item.id) }
    }

    @ViewBuilder private var trailing: some View {
        if model.copiedID == item.id {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(Theme.accent).frame(width: 20)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
        } else if let pick {
            Text("\(pick)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Theme.ink)
                .frame(width: 20, height: 20).background(Theme.lamp, in: .circle)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
        } else if !model.picks.isEmpty {
            Circle().strokeBorder(.tertiary, lineWidth: 1.5).frame(width: 20, height: 20)
        } else if isSelected {
            Image(systemName: "doc.on.doc").font(.system(size: 13)).foregroundStyle(Theme.accent).frame(width: 20)
        } else if let number {
            Text("\u{2318}\(number)").font(.system(size: 11, design: .rounded)).foregroundStyle(Theme.faint)
        }
    }

    private var title: String {
        if item.isScreenshot { return item.imageText.flatMap(TextTools.heading) ?? item.title }
        if item.kind == .image { return item.imageText?.split(separator: "\n").first.map(String.init) ?? item.title }
        let line = item.title.split(whereSeparator: \.isNewline).first.map(String.init) ?? item.title
        // The site and page matter in a narrow row. The full address is in the preview.
        return item.kind == .link ? line.replacing(/^https?:\/\/(www\.)?/.ignoresCase(), with: "") : line
    }

    private var detail: String {
        var parts = [item.sourceName, Format.time(item.copiedAt)].compactMap { $0 }
        // In the screenshots tab the picture takes that room.
        if item.kind == .image, !item.isScreenshot { parts.append("\(item.width) \u{00D7} \(item.height)") }
        return parts.joined(separator: "  \u{00B7}  ")
    }
}

private struct Leading: View {
    let item: ClipItem
    /// Screenshots are told apart by their picture, so in their own tab it gets more room.
    let isWide: Bool
    private var width: Double { isWide ? 58 : 34 }

    var body: some View {
        Group {
            if let data = item.thumbnail, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: width, height: isWide ? 38 : 34, alignment: .top).clipShape(.rect(cornerRadius: 7))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.12)) }
            } else if item.kind == .file {
                Image(nsImage: Icons.file(for: item)).resizable().frame(width: 32, height: 32)
            } else if let color = TextTools.hexColor(in: item.title) {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                    .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.15)) }
                    .frame(width: 32, height: 32)
            } else if let icon = Icons.app(item.sourceID) {
                Image(nsImage: icon).resizable().frame(width: 32, height: 32)
            } else {
                Image(systemName: item.kind == .link ? "link" : "text.alignleft")
                    .font(.system(size: 14)).foregroundStyle(Theme.quiet)
                    .frame(width: 32, height: 32).background(.quaternary, in: .rect(cornerRadius: 7))
            }
        }
        .frame(width: width)
        .accessibilityHidden(true)
    }
}

private struct EmptyHistory: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: Icons.menuBar()).resizable().renderingMode(.template).frame(width: 54, height: 54).foregroundStyle(Theme.faint)
            Text(title).font(.system(size: 16, weight: .semibold))
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
            if model.filter == .screenshot, model.query.isEmpty {
                switch model.screenshots {
                case .needsFolder:
                    Button { model.chooseScreenshotFolder(thenShow: true) } label: { Text("Allow\u{2026}").frame(width: 120) }
                        .buttonStyle(LampButtonStyle(height: 30)).padding(.top, 8)
                case .off:
                    Button { model.setSavesScreenshots(true) } label: { Text("Save Screenshots").frame(width: 150) }
                        .buttonStyle(LampButtonStyle(height: 30)).padding(.top, 8)
                case .on: EmptyView()
                }
            }
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        if !model.query.isEmpty { return "No copies match \u{201C}\(model.query)\u{201D}" }
        if model.filter == .screenshot {
            return switch model.screenshots {
            case .off: "Screenshots aren\u{2019}t being saved"
            case .needsFolder: "Keep your screenshots here"
            case .on: "No screenshots yet"
            }
        }
        return model.filter == .all ? "Your attic is empty" : "No \(model.filter == .pinned ? "pinned items" : model.filter.label.lowercased()) yet"
    }

    private var detail: String {
        if !model.query.isEmpty { return "Try fewer words, or press Esc to clear the search." }
        if model.filter == .screenshot {
            return switch model.screenshots {
            case .off: "Switch it on to keep new ones here."
            case .needsFolder(let folder): "Your Mac saves them in \u{201C}\(folder)\u{201D}. Let CopyAttic look in that folder, and new ones show up here."
            case .on: "Take one with \u{21E7}\u{2318}3 or \u{21E7}\u{2318}4. It shows up here when its small preview goes away."
            }
        }
        if model.filter == .pinned { return "Press \u{2318}P on an item to keep it here for good." }
        return "Copy something with \u{2318}C and it will show up here."
    }
}

private struct Footer: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            if model.items.isEmpty {
                Spacer()
                Text(count).foregroundStyle(Theme.quiet)
            } else if model.picks.isEmpty {
                hint("\u{21A9}", model.preferences.pastesOnClick ? "Paste" : "Copy")
                if !model.isCompact {
                    hint("\u{2325}\u{21A9}", "Plain text")
                    hint("\u{21E7}\u{21A9}", "Pick several")
                }
                hint("\u{2318}P", "Pin")
                hint("\u{2318}\u{232B}", "Delete")
                Spacer()
                Text(count).foregroundStyle(Theme.quiet)
            } else {
                Text("\(model.picks.ids.count) picked").fontWeight(.semibold)
                Button("Clear") { model.picks.clear() }.buttonStyle(.link)
                Spacer()
                Button("Paste One by One") { model.startOneByOne() }.buttonStyle(GlassButtonStyle(height: 22))
                    .help("Each \u{2318}V pastes the next item, in the order you picked them")
                Button("Copy Together") { model.usePicksTogether() }.buttonStyle(LampButtonStyle(height: 22))
                    .help("Joins them into one copy, in the order you picked them")
            }
        }
        .font(.system(size: 11.5))
        .lineLimit(1)
        .controlSize(.small)
        .padding(.horizontal, 16)
        .frame(height: 38)
    }

    private var count: String {
        let screenshots = model.stats.screenshotCount
        return model.filter == .screenshot ? Format.count(screenshots, "screenshot", "screenshots")
            : Format.count(model.stats.itemCount - screenshots, "item", "items")
    }

    private func hint(_ keys: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            KeyCap(label: keys)
            Text(label).foregroundStyle(Theme.quiet)
        }
    }
}

private struct ToastView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = model.toast {
                HStack(spacing: 12) {
                    Text(toast.message)
                    if toast.offersUndo {
                        Button("Undo") { model.undoDelete() }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Theme.lamp)
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Theme.ink, in: .rect(cornerRadius: 17))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                .padding(.horizontal, 14).padding(.bottom, 50)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .id(toast.id)
            }
        }
        .animation(.snappy(duration: 0.25), value: model.toast)
    }
}
