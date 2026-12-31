import CopyAtticCore
import SwiftUI

struct PreviewPane: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let item = model.selectedItem {
                content(for: item).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(model.preview?.itemID)
                    .transition(.opacity)
                    .animation(Motion.isReduced ? nil : .easeOut(duration: 0.12), value: model.preview?.itemID)
                Divider().padding(.horizontal, 16)
                details(for: item)
                actions(for: item)
            } else {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func content(for item: ClipItem) -> some View {
        // Keeps the last preview on screen until the next is ready, so moving through the list never flickers.
        switch model.preview?.content {
        case .text(let text, let shownOnly):
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let color = TextTools.hexColor(in: text) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)) }
                            .frame(height: 150)
                    }
                    Text(text).font(.system(size: 13)).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading)
                    if let shownOnly {
                        Text("Showing the first \(shownOnly.formatted()) of \(item.characterCount.formatted()) characters. Copying takes all of it.")
                            .font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    }
                }
                .padding(18)
            }
        case .image(let image):
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .clipShape(.rect(cornerRadius: 8)).padding(18)
                .accessibilityLabel(item.imageText.map { "Image with the words \($0)" } ?? "Image")
        case .files(let files):
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(files) { file in
                        HStack(spacing: 12) {
                            Image(nsImage: file.icon).resizable().frame(width: 40, height: 40).opacity(file.isMissing ? 0.4 : 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                Text(file.isMissing ? "Moved or deleted" : file.folder)
                                    .font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                                    .foregroundStyle(file.isMissing ? AnyShapeStyle(.red) : AnyShapeStyle(Theme.quiet))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
        case nil: Color.clear
        }
    }

    private func details(for item: ClipItem) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
            row(item.isScreenshot ? "Taken in" : "Copied from", item.sourceName ?? "Unknown app")
            // Copying a screenshot from here counts as well, and starts its time again.
            row(item.isScreenshot && item.copyCount == 1 ? "Taken" : "Copied", item.copiedAt.formatted(date: .abbreviated, time: .shortened)
                + (item.copyCount > 1 ? "  \u{00B7}  \(item.copyCount) times" : ""))
            row("Size", size(of: item))
            row("Deletes itself", Format.expiry(of: item, model.retention(for: item)))
        }
        .font(.system(size: 11.5))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 11)
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(Theme.quiet)
            Text(value).lineLimit(1)
        }
    }

    private func size(of item: ClipItem) -> String {
        switch item.kind {
        case .text, .link:
            Format.count(item.characterCount, "character", "characters") + (item.isRich ? ", with styles" : "")
        case .image: "\(item.width) \u{00D7} \(item.height), \(Format.size(Int64(item.byteCount)))"
        case .file: Format.count(item.fileCount, "file", "files")
        }
    }

    private func actions(for item: ClipItem) -> some View {
        HStack(spacing: 8) {
            Button { model.use(item.id) } label: {
                Label(model.preferences.pastesOnClick ? "Paste" : "Copy", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
            }
            .buttonStyle(LampButtonStyle())
            if item.kind != .image || item.imageText?.isEmpty == false {
                Button { model.use(item.id, plainText: true) } label: {
                    Label(item.kind == .image ? "Copy Words" : "Plain Text", systemImage: "textformat").frame(maxWidth: .infinity)
                }
                .buttonStyle(GlassButtonStyle())
            }
            Button { model.togglePin(item.id) } label: { Image(systemName: item.isPinned ? "pin.slash" : "pin").contentTransition(.symbolEffect(.replace)) }
                .help(item.isPinned ? "Unpin" : "Pin, so it is never deleted by age").accessibilityLabel(item.isPinned ? "Unpin" : "Pin")
                .buttonStyle(GlassButtonStyle())
            Button { model.delete(item.id) } label: { Image(systemName: "trash") }
                .help("Delete").accessibilityLabel("Delete").buttonStyle(GlassButtonStyle())
        }
        .controlSize(.large)
        .padding(.horizontal, 18).padding(.bottom, 14)
    }
}
