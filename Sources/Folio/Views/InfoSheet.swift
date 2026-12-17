import SwiftUI
import FolioCore

/// The Get Info panel (⌘I or right-click → Get Info).
struct InfoSheet: View {
    @EnvironmentObject private var model: BrowserModel
    let item: FileItem

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    section("General") {
                        row("Kind", info?.kind ?? item.kind)
                        if item.isDirectory || info?.isDirectory == true {
                            folderSizeRow
                        } else {
                            row("Size", byteString(info?.size ?? item.size ?? 0))
                        }
                        row("Where", item.url.deletingLastPathComponent().path, selectable: true)
                        if let destination = info?.symlinkDestination {
                            row("Link destination", destination, selectable: true)
                        }
                    }

                    section("Dates") {
                        row("Created", FileFormat.date(info?.created))
                        row("Modified", FileFormat.date(info?.modified))
                    }

                    section("Ownership & Permissions") {
                        row("Owner", info?.owner ?? "--")
                        row("Group", info?.group ?? "--")
                        row("Permissions", info?.permissions ?? "--")
                        row("Access", accessDescription)
                    }
                }
                .padding(18)
            }
            Divider()
            HStack(spacing: 10) {
                Button("Copy Path") {
                    model.copyPath(of: item.url)
                }
                .folioGlassButton()
                Button("Reveal in Finder") {
                    model.revealInFinder(url: item.url)
                }
                .folioGlassButton()
                Spacer()
                Button("Done") {
                    model.dismissInfo()
                }
                .keyboardShortcut(.defaultAction)
                .folioProminentButton()
            }
            .padding(16)
        }
        .frame(width: 500, height: 500)
        .onExitCommand {
            model.dismissInfo()
        }
        .onDisappear {
            model.infoSheetDidDisappear()
        }
    }

    private var info: FileInfo? { model.infoDetails }

    private var header: some View {
        HStack(alignment: .center, spacing: 15) {
            Image(nsImage: IconProvider.shared.icon(for: item, size: 68))
                .resizable()
                .interpolation(.high)
                .frame(width: 68, height: 68)
                .shadow(color: .black.opacity(0.16), radius: 5, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(2)
                    .textSelection(.enabled)
                Text(info?.kind ?? item.kind)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(item.url.path)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
            if model.isLoadingInfo {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.accentColor)
            }
        }
        .padding(20)
    }

    @ViewBuilder
    private var folderSizeRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Size")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            if let summary = model.infoSummary {
                Text(folderSummaryText(summary))
                    .font(.system(size: 12))
                    .textSelection(.enabled)
            } else if model.isLoadingInfo {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Calculating…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("--")
                    .font(.system(size: 12))
            }
            Spacer(minLength: 0)
        }
    }

    private var accessDescription: String {
        guard let info else { return "--" }
        var parts: [String] = []
        if info.isReadable { parts.append("Readable") }
        if info.isWritable { parts.append("Writable") }
        if info.isExecutable { parts.append("Executable") }
        return parts.isEmpty ? "No access" : parts.joined(separator: ", ")
    }

    private func folderSummaryText(_ summary: FolderSummary) -> String {
        let files = summary.fileCount == 1 ? "1 file" : "\(summary.fileCount) files"
        let folders = summary.folderCount == 1 ? "1 folder" : "\(summary.folderCount) folders"
        return "\(byteString(summary.totalBytes)) (\(files), \(folders))"
    }

    private func byteString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func row(_ label: String, _ value: String, selectable: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 110, alignment: .leading)
            Group {
                if selectable {
                    Text(value).textSelection(.enabled)
                } else {
                    Text(value)
                }
            }
            .font(.system(size: 12))
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .kerning(0.7)
            content()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }
}
